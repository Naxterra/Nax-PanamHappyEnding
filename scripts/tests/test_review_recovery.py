"""Exercise review-reported retirement, submission and ownership transitions.

These run production control flow with native interfaces stubbed. They do not
certify game animation, save storage or real asynchronous scene arbitration.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_camp_morning_resume as morning_tests
import test_dialogue_source_lifecycle as voice_tests
import test_tower_arrival_geometry as arrival_tests
import test_tower_staging as staging_tests
import test_companion_wait_home as wait_tests
from redscript_guards import block_after, function_body
from test_shared_job_reactions import Actor, run

PARTNER = morning_tests.PARTNER
VOICE = voice_tests.VOICE


class ReviewRecoveryTests(unittest.TestCase):
    def retirement(self):
        case = morning_tests.SavedMorningTests()
        case.setUp(); case.prepare(); case.receiver.CheckpointCampMorningLine()
        case.receiver.m_talk = []
        flags = NS(ready=True, managed=False, spawning=False, spawned=False, live=False,
                   scene=False, inspection=True, system=True, candidate=Actor(202), available=True, talking=False, resolved=True)
        calls = []
        case.receiver.IsTalking = lambda: flags.talking
        case.receiver.ReadyToTalk = lambda actor: flags.available
        case.receiver.ClearWake = lambda: calls.append('wake cleared')
        case.receiver.Log = lambda text: calls.append(text)
        registry = NS(IsReady=lambda: flags.ready, IsManaged=lambda ident: flags.managed,
                      IsSpawning=lambda ident: flags.spawning, IsSpawned=lambda ident: flags.spawned)
        case.bindings.update(GameInstance=NS(GetDynamicEntitySystem=lambda: registry,
            GetSceneSystem=lambda game: NS(GetScriptInterface=lambda:
                NS(IsEntityInScene=lambda ident: flags.scene) if flags.inspection else None) if flags.system else None,
            FindEntityByID=lambda game,ident: (case.actor if flags.live else None) if ident==101 else (flags.candidate if flags.resolved else None)),
            ScriptedPuppet=NS(IsDefeated=lambda actor:actor.defeated),
            PHEDeps=NS(FindPanam=lambda state: flags.candidate, Notify=lambda game,text: calls.append(text)))
        return case, flags, calls

    def test_retired_original_with_ready_replacement_closes_once_without_inheriting_credit(self):
        case, flags, calls = self.retirement()
        self.assertTrue(run(PARTNER, 'CloseRetiredCampMorning', case.receiver, case.bindings))
        self.assertEqual(case.closed, ['inactive'])
        self.assertEqual(case.receiver.m_campMorningDay, 0)
        self.assertEqual(case.receiver.m_campMorningPlan, [])
        self.assertEqual(case.finished, [])
        self.assertIn('wake cleared', calls)
        self.assertTrue(any('original actor was retired' in text for text in calls))
        self.assertTrue(any('Another evening together' in text for text in calls))
        self.assertFalse(run(PARTNER, 'CloseRetiredCampMorning', case.receiver, case.bindings))
        # Reconciliation happens before gathering can reject the old actor ID.
        tick = function_body(PARTNER, 'TickMorning')
        self.assertLess(tick.index('this.CloseRetiredCampMorning()'), tick.index('this.PrepareCampArrival('))

    def test_temporary_original_or_unknown_context_retains_checkpoint(self):
        for key, value in [('managed', True), ('spawning', True), ('spawned', True), ('live', True),
                           ('scene', True), ('ready', False), ('inspection', False), ('system', False),
                           ('candidate', None), ('candidate', Actor(101)), ('resolved', False), ('talking', True)]:
            with self.subTest(key=key):
                case, flags, calls = self.retirement(); setattr(flags, key, value)
                self.assertFalse(run(PARTNER, 'CloseRetiredCampMorning', case.receiver, case.bindings))
                self.assertEqual(case.closed, [])
                self.assertEqual(case.receiver.m_campMorningActor, 101)
                self.assertEqual(case.receiver.m_campMorningCursor, 1)
                self.assertEqual(calls, [])

    def test_native_or_unknown_original_never_becomes_retired_from_streaming_alone(self):
        case, flags, calls = self.retirement()
        case.receiver.m_campMorningProvider = False
        self.assertFalse(run(PARTNER, 'CloseRetiredCampMorning', case.receiver, case.bindings))
        self.assertEqual(case.closed, [])
        run(PARTNER, 'MarkOwnedCampMorningRetired', case.receiver, dict(case.bindings,actor=202))
        self.assertFalse(case.receiver.m_campMorningProvider)
        run(PARTNER, 'MarkOwnedCampMorningRetired', case.receiver, dict(case.bindings,actor=101))
        self.assertTrue(case.receiver.m_campMorningProvider)
        # A different yielded-but-attached companion need not be ready to speak
        # before a positively retired original's own appointment can close.
        flags.available = False
        self.assertTrue(run(PARTNER, 'CloseRetiredCampMorning', case.receiver, case.bindings))

    def test_unusable_saved_plan_also_clears_earned_wake_without_starting_fresh_talk(self):
        case = morning_tests.SavedMorningTests(); case.setUp(); case.prepare()
        case.receiver.m_pendingWake = True
        case.pack = False
        self.assertFalse(case.prepare())
        self.assertFalse(case.receiver.m_pendingWake)
        self.assertEqual(case.closed, ['inactive'])
        self.assertEqual(case.finished, [])

    def test_registration_distinguishes_exact_provider_from_streamable_native_resident(self):
        for provider_matches in (True, False):
            case = morning_tests.SavedMorningTests(); case.setUp()
            case.bindings['PHEDeps'] = NS(HasNightCityAllies=lambda:True,
                FindPanam=lambda state:case.actor if provider_matches else Actor(202))
            self.assertTrue(case.prepare())
            self.assertEqual(case.receiver.m_campMorningProvider, provider_matches)

    def test_field_line_refusal_counts_only_outcomes_not_already_reported(self):
        source = (morning_tests.DEPOT/'PHECompanion.reds').read_text(encoding='utf-8-sig')
        for previous, current, outcome, expected in [(42,43,-1,0),(42,42,-1,1),(42,43,0,1)]:
            reports = []
            receiver = NS(OnLineOutcome=lambda *args:reports.append(args))
            bindings = dict(voice=NS(CurrentRequest=lambda:current,OutcomeOf=lambda request:outcome),
                            previousRequest=previous,category='greet')
            run(source,'RecordRejectedFieldLine',receiver,bindings)
            self.assertEqual(len(reports),expected)

    def test_delayed_owned_deletion_confirms_legacy_receipt_after_tags_disappear(self):
        flags = NS(ready=False, managed=True)
        marks = []
        partner = NS(m_campMorningDay=70, m_campMorningActor=101, m_campMorningProvider=False)
        def mark(ident):
            marks.append(ident)
            run(PARTNER,'MarkOwnedCampMorningRetired',partner,dict(actor=ident))
        receiver = NS(m_retiringID=101,m_suspended=False,GetGameInstance=lambda:'game',
                      CancelWaitRestore=lambda:None)
        registry = NS(IsReady=lambda:flags.ready,IsManaged=lambda ident:flags.managed,GetTaggedIDs=lambda tag:[])
        # EntityID is both a native value constructor and a static API.
        class ID:
            def __new__(cls): return 0
            IsDefined = staticmethod(bool)
        bindings = dict(EntityID=ID,ArraySize=len,
            GameInstance=NS(GetDynamicEntitySystem=lambda:registry),
            PHEPartner=NS(Get=lambda game:NS(MarkOwnedCampMorningRetired=mark)))
        receiver.ConfirmRetiredActor=lambda:run(wait_tests.SOURCE,'ConfirmRetiredActor',receiver,bindings)
        receiver.ConfirmRetiredActor()
        self.assertEqual(marks,[]);self.assertEqual(receiver.m_retiringID,101)
        flags.ready=True
        # The old tagged actor already disappeared, but its registration has
        # not yet completed deletion. No retirement is invented at this point.
        run(wait_tests.SOURCE,'DeleteOwnedWhenFree',receiver,bindings)
        self.assertEqual(marks,[]);self.assertFalse(partner.m_campMorningProvider)
        flags.managed=False
        run(wait_tests.SOURCE,'DeleteOwnedWhenFree',receiver,bindings)
        self.assertEqual(marks,[101]);self.assertTrue(partner.m_campMorningProvider)
        self.assertEqual(receiver.m_retiringID,0)
        run(wait_tests.SOURCE,'DeleteOwnedWhenFree',receiver,bindings)
        self.assertEqual(marks,[101])
        self.assertIn('private persistent let m_retiringID: EntityID;',wait_tests.SOURCE)

    def test_yielded_candidate_cannot_start_but_can_resume_after_controller_release(self):
        for yielded in (True, False):
            receiver = NS(GetGameInstance=lambda: 'game')
            bindings = dict(panam=Actor(101), PHEVoice=NS(AvailablePanam=lambda game,actor: True),
                PHEStandaloneCompanion=NS(Get=lambda game: NS(DefersPartnerTalk=lambda ident: yielded)),
                PHEConfig=NS(Get=lambda game: NS(partnerPresentation=True)),
                PHEPartnerPresentation=NS(Get=lambda game: NS(Supports=lambda actor: False)))
            self.assertFalse(run(PARTNER, 'ReadyToTalk', receiver, dict(bindings, keepFollowing=False)))
            self.assertEqual(run(PARTNER, 'ReadyToTalk', receiver, dict(bindings, keepFollowing=True)), not yielded)

    def test_refused_wake_start_does_not_consume_pending_wake(self):
        actor = Actor(101); actor.GetWorldPosition = lambda: 0
        player = NS(GetWorldPosition=lambda: 0)
        starts = []
        receiver = NS(m_wakeTogether=True, m_talk=[], m_wakeAtMinute=69*1440+480,
            m_wakeUntil=200, m_wakeSpeaker=actor, m_pendingWakeActor=101, OutOfCombat=lambda player: True,
            GetGameInstance=lambda: 'game', GameMinute=lambda: 69*1440+480, Hour=lambda: 8,
            Today=lambda: 69, Cold=lambda: False, MorningCompleted=lambda day: False,
            Now=lambda: 100, ReadyToTalk=lambda actor: True, Fact=lambda key: 70,
            MorningPlan=lambda count: ['p1'], StartTalk=lambda *args: starts.append(args))
        owner = NS(PrepareH10Wake=lambda *args: True, Actor=lambda: actor)
        in_h10, can_see, home_wake = True, False, False
        receiver.m_h10WakeBlockedLogged = False
        waiting_for_look = False
        receiver.WaitForH10WakeLook = lambda panam: waiting_for_look
        traces = []
        bindings = dict(player=player, ArraySize=len, StrLen=len,
            PHECompanion=NS(Get=lambda game: NS(QuietReason=lambda player: '')),
            PHEStandaloneCompanion=NS(Get=lambda game: owner),
            PHEActivities=NS(AtHome=lambda player: in_h10,
                             Get=lambda game: NS(HasH10BedWake=lambda *args: home_wake)),
            PHEHomeArea=NS(Get=lambda game: NS(WakeRoomBlockReason=lambda *args: '' if can_see else 'wall')),
            PHELog=NS(Trace=lambda *args: traces.append(args[-1])),
            PHEPartner=NS(MeetingPosition=lambda: 0), Vector4=NS(Distance=lambda a,b: abs(a-b)))
        # This fixture fixes the already-earned wake day/hour. The scalar
        # harness does not implement REDscript integer division/modulo.
        wake_source = PARTNER.replace('(this.m_wakeAtMinute % 1440) / 60', '8')
        wake_source = wake_source.replace('this.m_wakeAtMinute / 1440', '69')
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(starts, [], 'placement must settle before the first morning line')
        self.assertTrue(receiver.m_wakeTogether)
        owner.PrepareH10Wake = lambda *args: False
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(starts, [], 'failed placement cannot start speech through a wall')
        self.assertTrue(receiver.m_wakeTogether)
        self.assertEqual(receiver.m_wakeUntil, 200)
        can_see = True
        waiting_for_look = True
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(starts, [], 'the first line waits while the original H10 speaker is off to the side')
        waiting_for_look = False
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 1)
        can_see = False
        in_h10, home_wake = False, True
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 1, 'a saved H10 wake waits when V steps outside the room')
        self.assertEqual(traces, ['H10 morning dialogue waiting: wall.'])
        home_wake = False
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 2, 'other morning locations retain their existing admission')
        self.assertTrue(receiver.m_wakeTogether)
        in_h10, can_see, waiting_for_look = True, True, True
        receiver.Now = lambda: 192
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 3, 'an eligible wake starts inside the final eight real seconds')
        receiver.Now = lambda: 100
        receiver.Hour = lambda: 11
        receiver.GameMinute = lambda: 69 * 1440 + 11 * 60 + 58
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 3, 'the look grace stays available before the final game minute')
        receiver.GameMinute = lambda: 69 * 1440 + 11 * 60 + 59
        run(wake_source, 'TickWake', receiver, bindings)
        self.assertEqual(len(starts), 4, 'an eligible wake starts in the last game minute before noon')

    def voice(self):
        case = voice_tests.VoiceLifecycleTests(); case.setUp()
        case.receiver.m_handle = None
        case.receiver.IsBusy = lambda: False
        case.receiver.WantsAmbientPresentation = lambda *args: False
        case.bindings['PHEConfig'] = NS(Get=lambda game: NS(packLines=True, subtitles=False, partnerPresentation=False))
        case.bindings['PHECompanion'].Get = lambda game: NS(QuietReason=lambda *args: '')
        case.bindings['PHEDeps'].HasAudioware = lambda: True
        case.bindings['PHEDeps'].IsPanam = lambda actor: False
        case.bindings['PHEDeps'].Duration = lambda *args: 5.0
        case.bindings['PHEVoice'].IsMaleV = lambda game: True
        case.bindings['PHEVoice'].IsConversation = lambda category: True
        case.bindings['PHEVoiceBank'] = NS(Ids=lambda: ['v1'], HasMaleVRecording=lambda: [False],
            TextsMaleV=lambda: ['V reply'], TextsFemaleV=lambda: ['V reply'], EntryPrefix=lambda: 'phe_vo_')
        case.bindings['PHEVoice'].Entry = lambda string_id, male: run(VOICE, 'Entry', None,
            dict(case.bindings, stringId=string_id, useMaleRecording=male))
        case.bindings['PHEPartnerPresentationBank'] = NS(Index=lambda stringId: 0)
        case.bindings['ArrayFindFirst'] = lambda values,item: values.index(item) if item in values else -1
        return case

    def test_say_returns_actual_audio_submission_not_a_cancelled_or_missing_handle(self):
        for outcome, expected in [('accepted', True), ('not_ready', False), ('no_handle', False)]:
            with self.subTest(outcome=outcome):
                case = self.voice()
                if outcome == 'not_ready': case.receiver.PlaybackBlockReason = lambda: 'source unavailable'
                if outcome == 'no_handle': case.handle = None
                # The fixture uses male V. The harness does not parse ternaries.
                voice_source = VOICE.replace('maleV ? textsMaleV[index] : textsFemaleV[index]', 'textsMaleV[index]')
                result = run(voice_source, 'Say', case.receiver,
                    dict(case.bindings, speaker=case.player, stringId='v1', category='partner_morning', keepFollowing=False))
                self.assertEqual(result, expected)
                self.assertEqual(len(case.scheduled), int(expected))
                self.assertEqual(case.outcomes, {} if expected else {43: -1})
                self.assertFalse(case.receiver.m_confirmed)

    def test_recording_preflight_asks_audioware_for_the_same_v_variant(self):
        case = self.voice()
        requested = []
        case.bindings['PHEVoiceBank'].HasMaleVRecording = lambda: [True]
        def duration(game, entry):
            requested.append(entry)
            return 1.0 if entry.endswith('_m') else 0.0
        case.bindings['PHEDeps'].Duration = duration
        args = dict(case.bindings, game='game', stringId='v1')
        self.assertTrue(run(VOICE, 'HasRecording', None, args))
        self.assertFalse(run(VOICE, 'HasRecording', None, dict(args, stringId='unknown')))
        self.assertEqual(requested, ['phe_vo_v1_m'])

    def test_completed_tower_receipt_cannot_be_retroactively_aborted_by_later_release(self):
        for context in ('scene', 'combat', 'mounted', 'external', 'missing', 'replacement'):
            with self.subTest(context=context):
                stage = staging_tests.Stage(); stage.arm(); stage.enter(); stage.move_done()
                stage.check(); stage.check(); stage.complete()
                if context == 'scene': stage.in_scene = False
                elif context == 'external': stage.external = 'a later phone call'
                elif context == 'missing': stage.actor_present = False
                elif context == 'replacement': stage.actor_id = 202
                else: setattr(stage, context, True)
                stage.check()
                self.assertEqual(stage.aborts, [])
                self.assertEqual(stage.Fact('phe_tower_stage_abort'), 0)
                self.assertEqual(stage.Fact('phe_tower_stage_completed_count'), 4)

    def test_partner_quiet_refusal_retains_line_but_genuine_submission_failure_drops(self):
        body = function_body(PARTNER, 'SpeakTalk')
        # Execute the real refused-submission branch; this scalar harness does
        # not implement else. The accepted Say path is covered separately.
        failure = block_after(body[body.rfind('if voice.Say('):], 'else')
        branch = 'func Submission() -> Void {' + failure + '}'
        for quiet, expected in [('', 1), ('native call', 0)]:
            drops = []
            receiver = NS(m_talkKind='morning', m_lineStarted=False, DropTalk=drops.append)
            bindings = dict(speaker=Actor(101), line='p1', StringToName=str, NameToString=str, StrLen=len,
                player=Actor(1),
                preemption=NS(QuietReason=lambda player: quiet))
            run(branch, 'Submission', receiver, bindings)
            self.assertEqual(len(drops), expected)
            self.assertFalse(receiver.m_lineStarted)

    def test_wait_cancellation_stops_only_active_action_on_attached_original_epoch(self):
        for status, attached, epoch, expected in [('active', True, 7, 1), ('active', True, 8, 0),
                                                  ('active', False, 7, 0), ('complete', True, 7, 0)]:
            stops = []
            receiver = NS(m_waitAction=NS(GetStatus=lambda: status, Stop=lambda: stops.append(True)),
                m_waitActionActor=NS(IsAttached=lambda: attached), m_waitActionEpoch=epoch, m_epoch=7)
            bindings = dict(cancel=True, gameEActionStatus=NS(STATUS_BOUND='bound', STATUS_READY='ready', STATUS_PROGRESS='active'))
            receiver.WaitActionActive = lambda: run(wait_tests.SOURCE, 'WaitActionActive', receiver, bindings)
            run(wait_tests.SOURCE, 'ReleaseWaitAction', receiver, bindings)
            self.assertEqual(len(stops), expected)
            self.assertIsNone(receiver.m_waitAction)

    def test_free_prewarm_cannot_satisfy_new_native_scene_dwell(self):
        case = arrival_tests.TowerArrivalGeometryTests()
        case.setUpClass()
        flags, player, resident, facts, gate, bindings = case.arrival_context()
        flags.distance = 8.5
        for _ in range(3): run(case.gate, 'Check', gate, bindings)
        self.assertEqual(gate.m_closeTicks, 3)
        flags.ownedScene = True; flags.distance = 1.5
        for tick in range(3):
            run(case.gate, 'Check', gate, bindings)
            self.assertEqual(flags.arms, int(tick == 2))


if __name__ == '__main__': unittest.main(verbosity=2)
