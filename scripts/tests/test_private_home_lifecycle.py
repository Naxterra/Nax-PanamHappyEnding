"""Exercise own home/private lifecycle branches with explicit native stubs.

These checks execute the shipped bounded methods and guards, not engine save
serialization, native scene playback, bed animations or external-provider AI.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, evaluate, function_body, guards_for
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
ACTIVITIES = (DEPOT / 'PHEActivities.reds').read_text(encoding='utf-8-sig')
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
AFFECTION = (DEPOT / 'PHEAffection.reds').read_text(encoding='utf-8-sig')


class MorningAbandonmentTests(unittest.TestCase):
    def setUp(self):
        self.journal = []
        self.cancelled_talks = []
        self.receiver = NS(m_kind='home', m_phase=4, m_wakeDay=70, m_nativeMorningArmed=False, m_sequence=8)
        self.receiver.GetGameInstance = lambda: 'game'
        self.receiver.Active = lambda: self.receiver.m_phase > 0
        self.receiver.EndJournal = lambda success: self.journal.append((self.receiver.m_kind, success))
        self.receiver.Clear = self.clear
        self.receiver.Log = lambda text: None
        self.bindings = dict(PHEPartner=NS(Get=lambda game: NS(CancelActivityTalk=self.cancelled_talks.append)))
        self.receiver.Cancel = lambda: run(ACTIVITIES, 'Cancel', self.receiver, self.bindings)

    def clear(self):
        self.receiver.m_kind = ''
        self.receiver.m_phase = 0

    def abandon(self, day=70):
        run(ACTIVITIES, 'OnMorningAbandoned', self.receiver, dict(self.bindings, day=day))

    def test_only_matching_unheard_home_morning_is_cancelled_without_reward(self):
        self.abandon()
        self.assertEqual((self.receiver.m_kind, self.receiver.m_phase), ('', 0))
        self.assertEqual(self.journal, [('home', False)])
        self.assertEqual(self.cancelled_talks, [8])
        self.abandon()
        self.assertEqual(self.journal, [('home', False)])
        body = function_body(ACTIVITIES, 'OnMorningAbandoned')
        self.assertNotRegex(body, r'OnMorningTogether|Set\(|SetFact|Borrow|Release|Spawn|Teleport')

    def test_foreign_day_other_plan_and_native_sleep_owner_remain_untouched(self):
        for changes, day in [({'m_kind': 'raid'}, 70), ({'m_kind': 'private'}, 70),
                             ({'m_phase': 3}, 70), ({'m_phase': 0}, 70),
                             ({}, 69), ({}, 71), ({'m_wakeDay': 0}, 0),
                             ({'m_nativeMorningArmed': True}, 70)]:
            with self.subTest(changes=changes, day=day):
                self.setUp()
                for field, value in changes.items(): setattr(self.receiver, field, value)
                self.abandon(day)
                self.assertEqual(self.journal, [])
                self.assertEqual(self.cancelled_talks, [])

    def test_abandon_wake_clears_only_transient_wake_before_matching_callback(self):
        calls = []
        receiver = NS(GetGameInstance=lambda: 'game', m_pendingWake=True, m_pendingWakeActor=101,
                      m_pendingWakeMinute=69 * 1440 + 660, m_wakeTogether=True, m_wakeSpeaker=object(),
                      m_wakeUntil=120.0)
        receiver.ClearWake = lambda: run(PARTNER, 'ClearWake', receiver, dict(EntityID=lambda: 0))
        activity = NS(OnMorningAbandoned=lambda day: calls.append((day, receiver.m_pendingWake)))
        run(PARTNER, 'AbandonWake', receiver, dict(day=70, PHEActivities=NS(Get=lambda game: activity)))
        self.assertEqual(calls, [(70, False)])
        self.assertFalse(receiver.m_wakeTogether)
        self.assertIsNone(receiver.m_wakeSpeaker)
        self.assertEqual(receiver.m_pendingWakeActor, 0)

    def test_failed_noncamp_morning_and_grace_expiry_notify_but_success_never_abandons(self):
        drop = function_body(PARTNER, 'DropTalk')
        self.assertLess(drop.index('let talkDay = this.m_talkDay;'), drop.index('this.m_talkDay = 0;'))
        marker = 'else if Equals(kind, n"morning")'
        failed = block_after(drop[drop.rindex(marker):], marker)
        self.assertIn('this.AbandonWake(talkDay);', failed)
        camp = block_after(drop, 'else if Equals(kind, n"morning") && campMorning')
        self.assertIn('this.ClearWake();', camp)
        self.assertNotIn('AbandonWake', camp)
        finish = function_body(PARTNER, 'FinishTalk')
        self.assertNotIn('AbandonWake', finish)
        self.assertLess(finish.index('this.ClearWake();'), finish.index('.OnMorningCompleted(completedDay)'))
        wake = function_body(PARTNER, 'TickWake')
        self.assertEqual(wake.count('this.AbandonWake(this.m_wakeAtMinute / 1440 + 1);'), 2)
        expiry = block_after(wake, 'if this.Now() > this.m_wakeUntil')
        self.assertIn('this.AbandonWake', expiry)
        self.assertLess(wake.index('if busy {'), wake.index('if this.Now() > this.m_wakeUntil'))
        # Busy native scenes cannot consume the free-gameplay grace.
        self.assertIn('this.m_wakeUntil = 0.0; return;', wake)
        expiry_guard = guards_for(wake, 'this.AbandonWake(this.m_wakeAtMinute / 1440 + 1);')[-1][-1]
        for now, expected in [(119.9, False), (120.0, False), (120.1, True)]:
            self.assertEqual(evaluate(expiry_guard, NS(Now=lambda: now, m_wakeUntil=120.0)), expected)


class PrivateLifecycleTests(unittest.TestCase):
    def test_confirmation_and_queued_authorization_recheck_deadline_and_feature_switches(self):
        for method, phase in [('CanConfirmPrivate', 51), ('PrivateAuthorized', 52)]:
            predicate = re.findall(r'\breturn\s+([^;]+);', function_body(ACTIVITIES, method))[-1]
            for changes, expected in [({}, True), ({'minute': 501}, False), ({'minute': 500}, True),
                    ({'private': False}, False), ({'scenes': False}, False), ({'kind': 'home'}, False),
                    ({'phase': 53}, False), ({'consent': False}, method == 'CanConfirmPrivate'),
                    ({'actor': 202}, method == 'CanConfirmPrivate'), ({'talk': True}, method == 'PrivateAuthorized')]:
                flags = dict(minute=499, private=True, scenes=True, kind='private', phase=phase,
                             consent=True, actor=101, talk=False)
                flags.update(changes)
                receiver = NS(m_kind=flags['kind'], m_phase=flags['phase'], m_talkActive=flags['talk'],
                              m_privateConsent=flags['consent'], m_untilMinute=500, m_actor=101,
                              Minute=lambda: flags['minute'], GetGameInstance=lambda: 'game')
                bindings = dict(actor=flags['actor'], PHEConfig=NS(Get=lambda game: NS(
                    privateMoments=flags['private'], sceneAffection=flags['scenes'])))
                with self.subTest(method=method, changes=changes):
                    self.assertEqual(evaluate(predicate, receiver, bindings), expected)
        confirm = function_body(ACTIVITIES, 'ConfirmPrivate')
        self.assertLess(confirm.index('!this.CanConfirmPrivate()'), confirm.index('this.m_privateConsent = true;'))
        refusal = function_body(AFFECTION, 'Refusal')
        self.assertIn('.PrivateAuthorized(panam.GetEntityID())', refusal)

    def test_restore_revokes_fresh_choice_but_preserves_completed_return_and_unheard_cursor(self):
        for phase, expected in [(50, 50), (51, 51), (52, 51), (53, 53)]:
            receiver = NS(m_kind='private', m_phase=phase, m_privateConsent=True, m_privateReturned=phase == 53,
                          m_cursor=3, m_resumeHome=True, m_savedHomeDay=70, m_savedHomeActor=101, Now=lambda: 10.0)
            opt_in=[]
            receiver.GetGameInstance=lambda: 'game'
            run(ACTIVITIES, 'OnRestored', receiver, dict(NewMappinID=lambda value: value, EntityID=lambda: 0,
                PHEFacts=NS(SetIntimacyOptIn=lambda game,value:opt_in.append(value))))
            with self.subTest(phase=phase):
                self.assertEqual(receiver.m_phase, expected)
                self.assertFalse(receiver.m_privateConsent)
                self.assertEqual(receiver.m_privateReturned, phase == 53)
                self.assertEqual(receiver.m_cursor, 3)
                self.assertEqual((receiver.m_savedHomeDay, receiver.m_savedHomeActor), (70, 101))
                self.assertEqual(opt_in, [False] if phase == 52 else [])
        restored = function_body(ACTIVITIES, 'OnRestored')
        self.assertNotRegex(restored, r'AbortPrivate|SetFact|SetIntimacySceneActive|Borrow|Release|Teleport')

    def test_private_cancel_or_finish_can_resume_same_home_receipt_without_awarding_again(self):
        for resume in (False, True):
            receiver = NS(m_resumeHome=resume, m_kind='private', m_phase=53, m_cursor=3,
                          m_savedHomeActor=101, m_savedHomeDay=70, m_sequence=8,
                          ClearPin=lambda: None, ClearRetiredPracticeTargets=lambda: None,
                          Now=lambda: 100.0, Hint=lambda text: None)
            run(ACTIVITIES, 'Clear', receiver, dict(EntityID=lambda: 0))
            with self.subTest(resume=resume):
                self.assertEqual((receiver.m_kind, receiver.m_phase), ('home', 3) if resume else ('', 0))
                self.assertFalse(receiver.m_resumeHome)
                self.assertFalse(receiver.m_privateConsent)
                self.assertFalse(receiver.m_nativeBedArmed)
                self.assertFalse(receiver.m_nativeMorningArmed)
                if resume:
                    self.assertEqual((receiver.m_actor, receiver.m_day, receiver.m_sequence), (101, 70, 9))
        clear = function_body(ACTIVITIES, 'Clear')
        self.assertNotRegex(clear, r'OnEveningTogether|Set\(|SetFact|Borrow|Release|Spawn|Teleport')


if __name__ == '__main__':
    unittest.main()
