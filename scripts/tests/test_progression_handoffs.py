"""Exercise actual handoff guards with bounded scalar/API stubs.

These are source-predicate and call-order checks, not a Redscript interpreter,
native AI/save test, or proof of visible facial playback. Enclosing guards do
not imply preceding returns; those returns and mutation order are checked
separately. PHE_HANDOFF_SOURCE_REV reads an immutable Git version in memory
for negative controls and never replaces production files.
"""
import os
from pathlib import Path
import re
import subprocess
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, binding_expression, evaluate, function_body, guards_for

ROOT = Path(__file__).resolve().parents[2]
DEPOT = 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/'


def source(name):
    revision = os.environ.get('PHE_HANDOFF_SOURCE_REV')
    if revision:
        return subprocess.check_output(['git', 'show', revision + ':' + DEPOT + name],
                                       cwd=ROOT, text=True, encoding='utf-8')
    return (ROOT / DEPOT / name).read_text(encoding='utf-8-sig')


def return_expression(body):
    return re.findall(r'\breturn\s+([^;]+);', body)[-1]


def guard_containing(body, statement, fragment):
    found = [condition for path in guards_for(body, statement)
             for condition in path if fragment in condition]
    if len(found) != 1:
        raise AssertionError('Expected one actual guard containing ' + fragment)
    return found[0]


def assignments(body):
    return set(re.findall(r'\bthis\.(\w+)\s*=(?!=)', body))


class WaitState:
    def __init__(self, **changes):
        self.m_waitRestorePending = True
        self.m_waitRestoreIssued = self.m_waitRestoreFailed = False
        self.m_waitAction = None
        self.m_waitEligible = True
        self.m_waitID = self.m_nativeAnchorID = 101
        self.m_nativeAnchorKnown = True
        self.m_borrowed = self.m_suspended = False
        self.m_yielded = False
        self.m_depart = None
        self.mode, self.story, self.scene, self.mount = 2, True, False, False
        self.__dict__.update(changes)

    def Mode(self): return self.mode
    def StoryPending(self): return self.story
    def ScenePending(self): return self.scene
    def InScene(self, actor): return self.scene
    def MountBusy(self, actor): return self.mount
    def GetGameInstance(self): return 'game'


class ProgressionHandoffTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.provider = source('PHEStandaloneCompanion.reds')
        cls.voice = source('PHEVoice.reds')
        cls.partner = source('PHEPartner.reds')
        cls.ending = source('PHEEndingBridge.reds')
        cls.companion = source('PHECompanion.reds')

    def test_native_call_pauses_speech_without_releasing_the_follower_role(self):
        external = function_body(self.companion, 'ExternalActivityReason')
        phone_guard = guard_containing(external, 'return "a phone call is active";', 'IsPhoneCallActive')
        mod_activity = (function_body(self.companion, 'ExternalModActivityReason')
                        if 'func ExternalModActivityReason(' in self.companion else external)
        date_guard = guard_containing(mod_activity, 'return "another Panam date is active";', 'm_externalDate')
        busy = binding_expression(function_body(self.provider, 'YieldToActivity'), 'busy')
        for phone, date, story, reserved, tier, expected in [
            (False, False, False, False, 1, False),
            (True, False, False, False, 1, False),
            (True, True, False, False, 1, True),
            (True, False, True, False, 1, True),
            (True, False, False, True, 1, True),
            (True, False, False, False, 3, True),
        ]:
            with self.subTest(phone=phone, date=date, story=story, reserved=reserved, tier=tier):
                date_active = evaluate(date_guard, NS(m_externalDate=date), {
                    'age': 0.1, 'PHEConfig': NS(Get=lambda game: NS(activityCompatibility=True)),
                    'game': 'game',
                })
                reason = 'another Panam date is active' if date_active else ''
                speech_paused = evaluate(phone_guard, bindings={
                    'phone': NS(IsPhoneCallActive=lambda: phone),
                })
                companion = NS(
                    ExternalActivityReason=lambda: 'a phone call is active' if speech_paused else reason,
                    ExternalModActivityReason=lambda: reason,
                )
                receiver = NS(StoryPending=lambda: story, GetGameInstance=lambda: 'game')
                bindings = {
                    'board': NS(GetInt=lambda key: tier), 'reserved': reserved,
                    'GetAllBlackboardDefs': lambda: NS(PlayerStateMachine=NS(SceneTier='tier')),
                    'PHECompanion': NS(Get=lambda game: companion), 'StrLen': len,
                }
                self.assertEqual(speech_paused, phone)
                self.assertEqual(evaluate(busy, receiver, bindings), expected)

    def test_earned_continuation_cannot_start_inside_active_native_tower(self):
        body=function_body(self.ending,'CanContinue')
        guard=guard_containing(body,'return false;','NativeEndingReason')
        for reason,blocked in (('',False),('native Tower ending',True),('native ending point of no return',True)):
            provider=NS(Get=lambda game:NS(NativeEndingReason=lambda:reason))
            self.assertEqual(evaluate(guard,bindings={'game':'game','PHEStandaloneCompanion':provider,'StrLen':len}),blocked)

    def test_wait_restore_block_runs_after_story_and_activity_yield(self):
        tick = function_body(self.provider, 'Tick')
        guard = guard_containing(tick, 'return;', 'this.m_waitRestorePending')
        for changes, blocked in [({}, True), ({'story':False}, True),
                                 ({'m_waitRestoreIssued':True}, True),
                                 ({'m_waitAction':object()}, True),
                                 ({'m_waitRestoreFailed':True}, True),
                                 ({'m_waitRestorePending':False, 'story':False}, False)]:
            with self.subTest(changes=changes):
                self.assertEqual(evaluate(guard, WaitState(**changes)), blocked)
        self.assertLess(tick.index('this.TryRestoreWaiting(player);'), tick.index(guard))
        self.assertLess(tick.index('this.ProcessSuspension(player)'), tick.index(guard))
        self.assertLess(tick.index('this.YieldToActivity(player, actor)'), tick.index(guard))

    def suspension_context(self, state, **changes):
        flags = dict(visible=False, voice=False, combat=False, workspot=False,
                     preserve=True, coordination=True, dead=False, defeated=False,
                     mounted=False)
        flags.update(changes)
        actor = NS(GetEntityID=lambda:101, IsDead=lambda:flags['dead'])
        player = NS(IsInCombat=lambda:flags['combat'])
        bindings = {
            'actor':actor, 'player':player,
            'PHEConfig':NS(Get=lambda game:NS(preserveCompanionPosition=flags['preserve'],
                                              nativeActorCoordination=flags['coordination'])),
            'PHEVoice':NS(Get=lambda game:NS(IsBusy=lambda:flags['voice'])),
            'NPCPuppet':NS(IsInCombat=lambda value:flags['combat']),
            'ScriptedPuppet':NS(IsDefeated=lambda value:flags['defeated']),
            'GetMountedVehicle':lambda value:object() if flags['mounted'] else None,
            'GameInstance':NS(
                GetWorkspotSystem=lambda game:NS(IsActorInWorkspot=lambda value:flags['workspot']),
                GetCameraSystem=lambda game:NS(IsInCameraFrustum=lambda *args:flags['visible']))}
        body = function_body(self.provider, 'Suspend')
        bindings['waiting'] = evaluate(binding_expression(body, 'waiting'), state, bindings)
        # The baseline has no exception, allowing the same case to expose it.
        bindings['deferredStoryWait'] = (evaluate(binding_expression(body, 'deferredStoryWait'), state, bindings)
                                          if 'let deferredStoryWait' in body else False)
        return body, bindings

    def test_suspend_accepts_only_safe_exact_unissued_story_wait(self):
        cases = [({}, {}, False), ({'story':False}, {}, True),
                 ({'m_waitRestoreIssued':True}, {}, True),
                 ({'m_waitRestoreFailed':True}, {}, False),
                 ({'m_waitAction':object()}, {}, True),
                 ({'m_waitID':202}, {}, True), ({'m_nativeAnchorID':202}, {}, True),
                 ({'m_nativeAnchorKnown':False}, {}, True), ({'m_waitEligible':False}, {}, True),
                 ({'m_borrowed':True}, {}, True), ({'scene':True}, {}, True),
                 ({'mode':3}, {}, True), ({}, {'visible':True}, True),
                 ({}, {'voice':True}, True), ({}, {'combat':True}, True),
                 ({}, {'workspot':True}, True), ({}, {'preserve':False}, True),
                 ({}, {'coordination':False}, True), ({}, {'mounted':True}, True),
                 ({}, {'dead':True}, True), ({}, {'defeated':True}, True)]
        for changes, flags, rejected in cases:
            with self.subTest(state=changes, flags=flags):
                state = WaitState(**changes)
                body, bindings = self.suspension_context(state, **flags)
                guard = guard_containing(body, 'return;', 'nativeActorCoordination')
                self.assertEqual(evaluate(guard, state, bindings), rejected)

    def test_unrestored_pose_is_rejected_before_saved_position_writes(self):
        body = function_body(self.provider, 'CapturePosition')
        guard = guard_containing(body, 'return;', 'm_waitRestorePending')
        state = WaitState()
        _, bindings = self.suspension_context(state)
        self.assertTrue(evaluate(guard, state, bindings))
        self.assertLess(body.index(guard), body.index('this.m_waitPosition ='))
        suspend = function_body(self.provider, 'Suspend')
        self.assertLess(suspend.index('this.CapturePosition(actor);'), suspend.index('this.m_suspended = true;'))
        self.assertLess(suspend.index('this.m_suspended = true;'), suspend.index('this.RearmWaitingReceipt();'))
        self.assertLess(suspend.index('this.RearmWaitingReceipt();'), suspend.index('this.m_waitRestorePending = false;'))
        self.assertLess(suspend.index('this.m_waitRestorePending = false;'), suspend.index('DisableEntity('))
        for statement in ('this.RearmWaitingReceipt();', 'this.m_waitRestorePending = false;'):
            self.assertEqual(guards_for(suspend, statement), [['deferredStoryWait']])

    def test_deferred_cleanup_preserves_the_independent_wait_receipt(self):
        persistent_receipt = {'m_waitID', 'm_waitPosition', 'm_waitOrientation', 'm_waitEligible'}
        for name in ('Suspend', 'RearmWaitingReceipt'):
            self.assertFalse(assignments(function_body(self.provider, name)) & persistent_receipt, name)
        rearm = function_body(self.provider, 'RearmWaitingReceipt')
        for field in ('m_waitRestoreIssued', 'm_waitRestoreFailed', 'm_waitActionActor',
                      'm_waitActionDeadline', 'm_waitRootMatched', 'm_waitResumeAt', 'm_waitResumeTick'):
            self.assertIn(field, assignments(rearm))

    def test_native_resume_rearms_only_original_wait_before_snapshots_or_hold(self):
        resumed = block_after(function_body(self.provider, 'ProcessSuspension'), 'if this.m_resumeRequested')
        # The preceding Follow-only return receipt has its own if/else. Keep
        # this guard evaluation scoped to the independent saved-Wait branch.
        wait_resume = resumed[resumed.index('if this.Mode() == 2'):]
        guard = guard_containing(wait_resume, 'this.RearmWaitingReceipt();', 'this.Mode()')
        for changes, expected in [({}, True), ({'mode':1}, False),
                                  ({'m_waitEligible':False}, False), ({'m_waitID':202}, False)]:
            state = WaitState(m_suspendedID=101, **changes)
            self.assertEqual(evaluate(guard, state), expected)
        self.assertLess(resumed.index('this.RearmWaitingReceipt();'), resumed.index('return this.m_waitRestorePending;'))
        self.assertNotIn('this.CapturePosition(', resumed)
        self.assertNotIn('this.ApplyRole(', resumed)
        tick = function_body(self.provider, 'Tick')
        self.assertLess(tick.index('if this.ProcessSuspension(player) { return; }'), tick.index('this.CapturePosition(actor);'))
        self.assertLess(tick.index('if this.ProcessSuspension(player) { return; }'), tick.index('this.ApplyRole();'))

    def test_loading_a_suspended_actor_does_not_start_a_wait_move(self):
        restored = function_body(self.provider, 'OnRestored')
        expression = re.search(r'this\.m_waitRestorePending\s*=([^;]+);', restored)[1]
        for eligible, suspended, pending in ((True, True, False), (True, False, True), (False, False, False)):
            self.assertEqual(evaluate(expression, NS(m_waitEligible=eligible, m_suspended=suspended)), pending)

    def voice_bindings(self, *, moving=False, enabled=True, standalone=True):
        api = NS()
        api.IsConversation = lambda category:evaluate(
            return_expression(function_body(self.voice, 'IsConversation')),
            bindings={'category':category, 'name':category, 'StrBeginsWith':str.startswith})
        api.IsStationaryFieldPresentation = lambda category:evaluate(
            return_expression(function_body(self.voice, 'IsStationaryFieldPresentation')), bindings={'category':category})
        api.IsAmbientPresentation = lambda category:evaluate(
            return_expression(function_body(self.voice, 'IsAmbientPresentation')), bindings={'category':category, 'PHEVoice':api})
        return {'game':'game', 'player':NS(IsInCombat=lambda:False), 'panam':object(), 'keepFollowing':False,
                'PHEVoice':api, 'PHEConfig':NS(Get=lambda game:NS(partnerPresentation=enabled)),
                'PHEStandaloneCompanion':NS(Get=lambda game:NS(UsesStandalone=lambda:standalone)),
                'PHEMotionSpeech':NS(Moving=lambda *args:moving), 'NPCPuppet':NS(IsInCombat=lambda actor:False),
                'GetAllBlackboardDefs':lambda:NS(PlayerStateMachine=NS(SceneTier='tier'))}

    def test_stationary_reactions_use_the_facial_field_route(self):
        say = function_body(self.voice, 'Say')
        guard = guard_containing(say,
            'PHEMotionSpeech.Get(game).Begin(panam, indexPresentation, this.m_request, duration)',
            'PHEConfig.Get(game).partnerPresentation')
        for category, moving, enabled, standalone, index, expected in [
                ('after_fight', False, True, True, 1, True), ('panam_hurt', False, True, True, 1, True),
                ('job_done', False, True, True, 1, True), ('quiet_moment', False, True, True, 1, False),
                ('greeting', False, True, True, 1, False), ('greeting', True, True, True, 1, True),
                ('partner_evening', False, True, True, 1, False), ('after_fight', False, False, True, 1, False),
                ('after_fight', False, True, False, 1, False), ('after_fight', False, True, True, 0, False)]:
            with self.subTest(category=category, moving=moving, enabled=enabled, standalone=standalone, index=index):
                bindings = self.voice_bindings(moving=moving, enabled=enabled, standalone=standalone)
                bindings.update(category=category, indexPresentation=index)
                self.assertEqual(evaluate(guard, bindings=bindings), expected)

    def test_following_dialogue_leaves_the_companion_out_of_presentation_scenes(self):
        say = function_body(self.voice, 'Say')
        staged_dialogue = guard_containing(say,
            'PHEPartnerPresentation.Get(game).Begin(source as ScriptedPuppet, indexPresentation, this.m_request, duration)',
            'PHEConfig.Get(game).partnerPresentation')
        field_speech = guard_containing(say,
            'PHEMotionSpeech.Get(game).Begin(panam, indexPresentation, this.m_request, duration)',
            'PHEConfig.Get(game).partnerPresentation')
        for keep_following in (False, True):
            bindings = self.voice_bindings(moving=True)
            bindings.update(category='partner_before_we_go', indexPresentation=1, keepFollowing=keep_following,
                            ambient=False, PHEDeps=NS(IsPanam=lambda _: True),
                            PHEPartnerPresentation=NS(Get=lambda game: NS(Supports=lambda _: True)))
            self.assertEqual(evaluate(staged_dialogue.replace('source as ScriptedPuppet', 'panam'),
                bindings=bindings), not keep_following)
            bindings['category'] = 'after_fight'
            self.assertEqual(evaluate(field_speech, bindings=bindings), not keep_following)
        self.assertIn('return this.StartAudio(source);', say)

    def test_quiet_ambient_intent_survives_before_dwell(self):
        body = function_body(self.voice, 'WantsAmbientPresentation')
        refusal = guard_containing(body, 'return false;', 'partnerPresentation')
        for category in ('greeting', 'quiet_moment', 'dir_city', 'married'):
            bindings = self.voice_bindings()
            bindings.update(category=category, actor=object(), state=NS(GetInt=lambda key:1))
            receiver = NS(GetGameInstance=lambda:'game', AmbientPresentationReady=lambda *args:False)
            self.assertFalse(evaluate(refusal, receiver, bindings))
            self.assertTrue(evaluate(return_expression(body), receiver, bindings), category)
        say = function_body(self.voice, 'Say')
        guard = guard_containing(say, 'return false;', 'ambient && !this.AmbientPresentationReady')
        self.assertTrue(evaluate(guard, receiver, dict(bindings, ambient=True, panam=object())))
        self.assertLess(say.index(guard), say.index('PHEMotionSpeech.Get(game).Begin('))

    def test_continue_retires_pending_appointments_before_start(self):
        body = function_body(self.ending, 'Continue')
        call = 'PHEPartner.Get(this.GetGameInstance()).PrepareTowerContinuation()'
        self.assertIn(call, body, 'Continue must retire pending checkpoint appointments')
        guard = guard_containing(body, 'return false;', 'PrepareTowerContinuation')
        for prepared in (False, True):
            self.assertEqual(evaluate(guard, NS(GetGameInstance=lambda:'game'),
                {'PHEPartner':NS(Get=lambda game:NS(PrepareTowerContinuation=lambda:prepared))}), not prepared)
        self.assertLess(body.index('if !this.CanContinue()'), body.index(call))
        self.assertLess(body.index(call), body.index('SetFact(n"phe_tower_continue", 1)'))

    def appointment_body(self):
        self.assertIn('func PrepareTowerContinuation(', self.partner,
                      'Tower continuation requires penalty-free appointment retirement')
        return function_body(self.partner, 'PrepareTowerContinuation')

    def test_active_talk_cannot_be_retired_and_only_pending_appointments_close(self):
        body = self.appointment_body()
        guard = guard_containing(body, 'return false;', 'this.IsTalking()')
        self.assertTrue(evaluate(guard, NS(IsTalking=lambda:True)))
        self.assertFalse(evaluate(guard, NS(IsTalking=lambda:False)))
        self.assertLess(body.index(guard), body.index('this.CloseInvitation('))
        invitation = guard_containing(body, 'this.CloseInvitation(', 'phe_evening_invite_day')
        for day in (0, 21):
            self.assertEqual(evaluate(invitation, NS(Fact=lambda name:day)), day > 0)
        self.assertIn('this.ClearWake();', body)
        protected = {'phe_morning_completed_day', 'phe_mornings_together', 'phe_evenings_together',
                     'phe_married', 'sq027_panam_lover', 'q203_done', 'q307_done'}
        for name in ('PrepareTowerContinuation', 'CloseInvitation', 'CloseMorning', 'ClearWake'):
            called = function_body(self.partner, name)
            self.assertNotIn('OnMissedInvitation(', called)
            writes = set(re.findall(r'SetFactValue\(n"([^"]+)"', called))
            self.assertLessEqual(writes, {'phe_evening_invite_day', 'phe_evening_invite_grudge',
                                         'phe_morning_after_day'}, name)
            self.assertFalse(writes & protected, (name, writes & protected))
            self.assertFalse(any(fact.startswith('phe_grudge_') for fact in writes))

    def test_completed_morning_receipt_controls_retired_objective_state(self):
        body = self.appointment_body()
        call = re.search(r'this\.CloseMorning\(([^?]+)\?\s*([^:;]+):\s*([^;]+)\);', body)
        self.assertIsNotNone(call)
        guard = guard_containing(body, 'this.CloseMorning(', 'morning > 0')
        self.assertFalse(evaluate(guard, bindings={'morning':0}))
        self.assertTrue(evaluate(guard, bindings={'morning':21}))
        completed = return_expression(function_body(self.partner, 'MorningCompleted'))
        for receipt, expected in ((0, 'Inactive'), (20, 'Inactive'), (21, 'Succeeded'), (22, 'Succeeded')):
            receiver = NS(Fact=lambda name:receipt)
            receiver.MorningCompleted = lambda day:evaluate(completed, receiver, {'day':day})
            bindings = {'morning':21, 'gameJournalEntryState':NS(Succeeded='Succeeded', Inactive='Inactive')}
            selected = call[2] if evaluate(call[1], receiver, bindings) else call[3]
            self.assertEqual(evaluate(selected, receiver, bindings), expected)


if __name__ == '__main__':
    unittest.main(verbosity=2)
