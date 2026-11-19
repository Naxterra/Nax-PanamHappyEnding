"""Execute actual voice lifecycle guards with explicit native actor stubs.

Playback onset remains Audioware's positive playhead receipt. These checks
exercise source loss/onset preemption and the original conversation actor;
they do not claim audible completion or visible facial animation in game.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, function_body, guards_for, evaluate
from test_shared_job_reactions import Actor, run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
VOICE = (DEPOT / 'PHEVoice.reds').read_text(encoding='utf-8-sig')
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
PRESENTATION = (DEPOT / 'PHEPartnerPresentation.reds').read_text(encoding='utf-8-sig')
COMPANION = (DEPOT / 'PHECompanion.reds').read_text(encoding='utf-8-sig')


class VoiceLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.player = Actor(1)
        self.actor = Actor(101)
        self.source = self.actor
        self.resolved = self.actor
        self.player_resolved = self.player
        self.pack = True
        self.quiet = ''
        self.now = 101.0
        self.position = .5
        self.started, self.stopped, self.scheduled = [], [], []
        self.cancelled_presentations, self.cancelled_motion = [], []
        self.outcomes, self.reported, self.logs = {}, [], []
        self.handle = object()
        self.receiver = NS(
            m_request=42, m_pendingPresentation=True, m_source=self.actor, m_sourceID=101,
            m_uiInterruptedRequest=0,
            m_handle=self.handle, m_confirmed=False, m_entry='phe_vo_test', m_stringId='p1',
            m_reason='partner_morning', m_category='partner_morning', m_duration=5.0, m_text='An authored line.',
            m_startedAt=100.0, m_busyUntil=105.6, m_confirmedCount=0, m_failedCount=0,
            m_lastResult='', GetGameInstance=lambda:'game', Now=lambda:self.now,
            HideSubtitle=lambda:None, ReleaseLookAt=lambda:None, FaceV=lambda *args:None,
            ShowSubtitle=lambda *args:None)
        self.presenter = NS(Cancel=lambda request:self.cancelled_presentations.append(request),
                            AllowsVoice=lambda request:True, LogPlayhead=lambda *args:None)
        self.motion = NS(Cancel=lambda request:self.cancelled_motion.append(request),
                         AllowsVoice=lambda request:False)
        self.bindings = dict(
            GetPlayer=lambda game:self.player_resolved,
            GameInstance=NS(FindEntityByID=lambda game, ident:self.resolve(ident)),
            ScriptedPuppet=NS(IsDefeated=lambda actor:actor.defeated),
            PHEConfig=NS(Get=lambda game:NS(packLines=self.pack, subtitles=False)),
            PHECompanion=NS(Get=lambda game:NS(QuietReason=lambda player, request:self.quiet),
                            IsMenuOrPhoneReason=lambda reason:run(COMPANION,'IsMenuOrPhoneReason',None,{'reason':reason})),
            PHEPartnerPresentation=NS(Get=lambda game:self.presenter),
            PHEMotionSpeech=NS(Get=lambda game:self.motion),
            PHEDeps=NS(StopLine=lambda handle:self.stopped.append(handle), Position=lambda handle:self.position,
                       StartLine=self.start_line, HasAudioware=lambda:True),
            PHELog=NS(Info=lambda *args:self.logs.append(args), Warn=lambda *args:self.logs.append(args),
                      Trace=lambda *args:self.logs.append(args)),
            StrLen=len, StringToName=lambda value:value, NameToString=lambda value:value,
            IntToString=str, FloatToStringPrec=lambda value, places:f'{value:.{places}f}', MaxF=max)
        self.bindings['PHEVoice'] = NS(
            SpeakerAvailable=lambda game, source:run(VOICE,'SpeakerAvailable',None,dict(self.bindings,game=game,source=source)),
            IsPackLine=lambda value:value.startswith('phe_new_'))
        self.bindings['PHEVoice'].RequiresPackLines = lambda value:run(
            VOICE,'RequiresPackLines',None,dict(self.bindings,stringId=value))
        self.bindings['PHEPartner'] = NS(AwaitingTowerReunion=lambda game:False)
        self.receiver.PlaybackBlockReason = lambda:run(VOICE,'PlaybackBlockReason',self.receiver,self.bindings)
        self.receiver.CancelIfPlaybackBlocked = lambda request:run(
            VOICE,'CancelIfPlaybackBlocked',self.receiver,dict(self.bindings,request=request))
        self.receiver.Cancel = lambda request, invalidateConfirmed=False, retryAfterUI=False:run(
            VOICE,'Cancel',self.receiver,
            dict(self.bindings,request=request,invalidateConfirmed=invalidateConfirmed,retryAfterUI=retryAfterUI))
        self.receiver.StartAudio = lambda source:run(VOICE,'StartAudio',self.receiver,dict(self.bindings,source=source))
        self.receiver.ScheduleCheck = lambda *args:self.scheduled.append(args)
        self.receiver.StoreOutcome = lambda request,value:self.outcomes.__setitem__(request,value)
        self.receiver.ReportOutcome = self.report

    def resolve(self, identity):
        return self.player_resolved if identity==1 else self.resolved

    def report(self, result):
        self.reported.append(result)
        self.outcomes[self.receiver.m_request] = 1 if result else -1

    def start_line(self, source, entry):
        self.started.append((source,entry))
        return self.handle

    def check(self, request=42):
        return run(VOICE,'CheckPlayback',self.receiver,dict(self.bindings,request=request,attempt=1))

    def onset(self, request=42, actor=None):
        return run(VOICE,'StartPresentedLine',self.receiver,
                   dict(self.bindings,request=request,actor=self.actor if actor is None else actor))

    def invalidate(self, kind):
        if kind=='detached':self.actor.attached=False
        elif kind=='dead':self.actor.dead=True
        elif kind=='defeated':self.actor.defeated=True
        elif kind=='missing':self.receiver.m_source=None
        elif kind=='replaced':self.resolved=Actor(101)
        elif kind=='identity':self.actor.identity=102
        elif kind=='player_detached':self.player.attached=False
        elif kind=='player_dead':self.player.dead=True
        elif kind=='player_missing':self.player_resolved=None
        elif kind=='quiet':self.quiet='a native incoming call'
        elif kind=='pack_disabled':self.receiver.m_stringId='phe_new_p1';self.pack=False
        else:raise ValueError(kind)

    def test_only_original_live_source_can_reach_native_audio_start(self):
        self.onset()
        self.assertEqual(self.started,[(self.actor,'phe_vo_test')])
        self.assertFalse(self.receiver.m_pendingPresentation)
        self.assertEqual(self.outcomes,{})

    def test_detach_replacement_death_preemption_and_pack_change_cancel_before_onset(self):
        for kind in ('detached','dead','defeated','missing','replaced','identity',
                     'player_detached','player_dead','player_missing','quiet','pack_disabled'):
            with self.subTest(kind=kind):
                self.setUp();self.invalidate(kind);self.onset()
                self.assertEqual(self.started,[])
                self.assertEqual(self.outcomes,{42:-1})
                self.assertFalse(self.receiver.m_pendingPresentation)

    def test_native_ui_retries_only_an_interrupted_casual_request(self):
        for reason in ("a menu is open", "a phone call is active"):
            with self.subTest(reason=reason):
                self.setUp()
                self.receiver.m_category = "partner_casual_chat"
                self.receiver.m_pendingPresentation = False
                self.check()
                self.assertEqual(self.outcomes, {42: 1})
                self.quiet = reason
                self.check()
                self.quiet = ""
                self.assertEqual(self.outcomes, {42: -1})
                self.assertTrue(run(VOICE, "RetryAfterNativeUI", self.receiver, {"request": 42}))
                self.assertFalse(run(VOICE, "RetryAfterNativeUI", self.receiver, {"request": 43}))
                self.check()
                self.assertEqual(self.stopped, [self.handle])
                self.assertEqual(self.reported, [True])

        self.setUp()
        self.receiver.m_category = "partner_casual_chat"
        self.quiet = "another Panam date is active"
        self.onset()
        self.assertEqual(self.outcomes, {42: -1})
        self.assertFalse(run(VOICE, "RetryAfterNativeUI", self.receiver, {"request": 42}))

    def test_native_presentation_can_release_a_finished_line_without_restarting_it(self):
        for offset, should_retry in ((5.0, True), (5.49, True), (5.5, False), (5.8, False), (6.1, False)):
            with self.subTest(offset=offset):
                self.setUp()
                self.receiver.m_category = "partner_casual_chat"
                self.receiver.m_pendingPresentation = False
                original_busy_end = self.receiver.m_busyUntil
                self.check()  # At t=101 the confirmed playhead is 0.5 s into a 5 s line.
                self.assertEqual(self.receiver.m_confirmedEndAt, 105.5)
                self.assertGreater(self.receiver.m_busyUntil, original_busy_end)
                self.now = self.receiver.m_startedAt + offset
                self.receiver.Cancel(42, True, True)
                self.assertEqual(self.outcomes, {42: -1 if should_retry else 1})
                self.assertEqual(run(VOICE, "RetryAfterNativeUI", self.receiver, {"request": 42}), should_retry)
                self.assertEqual(self.stopped, [self.handle])

    def test_stale_or_wrong_actor_onset_cannot_start_or_cancel_current_line(self):
        for request,actor in ((41,self.actor),(42,Actor(101))):
            self.onset(request,actor)
            self.assertEqual(self.started,[])
            self.assertEqual(self.outcomes,{})
            self.assertTrue(self.receiver.m_pendingPresentation)

    def test_confirmed_audio_source_loss_invalidates_without_repeating_onset_reward(self):
        self.receiver.m_pendingPresentation=False
        self.check()
        self.assertEqual(self.outcomes,{42:1})
        self.assertEqual(self.reported,[True])
        self.invalidate('detached')
        self.check()
        self.assertEqual(self.outcomes,{42:-1})
        self.assertEqual(self.reported,[True])
        self.assertEqual(self.stopped,[self.handle])
        self.assertIsNone(self.receiver.m_handle)

    def test_active_source_guards_cancel_but_later_changes_do_not_revoke_a_finished_line(self):
        for kind in ('dead','defeated','replaced','identity','player_dead','quiet','pack_disabled'):
            with self.subTest(kind=kind):
                self.setUp();self.receiver.m_confirmed=True;self.now=104
                self.outcomes[42]=1;self.invalidate(kind);self.check()
                self.assertEqual(self.outcomes[42],-1)
                self.assertEqual(self.reported,[])
        self.setUp();self.receiver.m_confirmed=True;self.now=110;self.outcomes[42]=1
        self.invalidate('detached')
        self.check()
        self.assertEqual(self.outcomes[42],1)
        self.assertIsNone(self.receiver.m_handle)

    def test_stale_playback_callback_cannot_invalidate_new_request(self):
        self.invalidate('dead');self.check(41)
        self.assertEqual(self.stopped,[])
        self.assertEqual(self.outcomes,{})

    def test_unconfirmed_line_still_requires_real_positive_audioware_playhead(self):
        self.position=0;self.check()
        self.assertEqual(self.reported,[])
        self.assertFalse(self.receiver.m_confirmed)
        self.assertEqual(self.scheduled,[(.3,2)])
        self.position=.01;self.check()
        self.assertEqual(self.reported,[True])
        self.assertTrue(self.receiver.m_confirmed)

    def test_disabled_pack_line_refuses_dispatch_before_request_state_changes(self):
        self.pack=False
        self.bindings['PHECompanion']=NS(Get=lambda game:NS(QuietReason=lambda *args:''))
        before=dict(vars(self.receiver))
        self.assertFalse(run(VOICE,'Say',self.receiver,
                             dict(self.bindings,speaker=self.actor,stringId='phe_new_p1',category='partner_morning')))
        self.assertEqual(vars(self.receiver),before)
        self.assertEqual(self.started,[])


class ConversationActorTests(unittest.TestCase):
    def test_v_reply_requires_original_panam_before_line_cursor_or_reward(self):
        actor=Actor(101)
        resolved=actor
        receiver=NS(m_talkSpeaker=actor,m_talkActor=101,GetGameInstance=lambda:'game')
        bindings=dict(ScriptedPuppet=NS(IsDefeated=lambda value:value.defeated),
                      GameInstance=NS(FindEntityByID=lambda game, ident:resolved))
        valid=lambda:run(PARTNER,'TalkActorAvailable',receiver,bindings)
        self.assertTrue(valid())
        for kind in ('detached','dead','defeated','wrong_id','replacement','missing'):
            with self.subTest(kind=kind):
                actor.attached=True;actor.dead=False;actor.defeated=False
                receiver.m_talkSpeaker=actor;receiver.m_talkActor=101;resolved=actor
                if kind=='detached':actor.attached=False
                elif kind=='dead':actor.dead=True
                elif kind=='defeated':actor.defeated=True
                elif kind=='wrong_id':receiver.m_talkActor=202
                elif kind=='replacement':resolved=Actor(101)
                else:receiver.m_talkSpeaker=None
                self.assertFalse(valid())
        speak=function_body(PARTNER,'SpeakTalk')
        guard=speak.index('if !this.TalkActorAvailable()')
        self.assertLess(speak.index('this.PauseCampMorning(voice)'),guard)
        for later in ('if voice.IsBusy()', 'if voice.OutcomeOf(this.m_lineRequest) <= 0',
                      'this.CheckpointCampMorningLine()', 'this.FinishTalk()'):
            self.assertLess(guard,speak.index(later))
        rejection=block_after(speak,'if !this.TalkActorAvailable()')
        self.assertIn('this.DropTalk(',rejection)
        self.assertIn('return;',rejection)
        self.assertNotIn('FinishTalk',rejection)

    def test_native_presentation_cannot_acquire_detached_or_dead_player_and_actor(self):
        safe=function_body(PRESENTATION,'Safe')
        guard=guards_for(safe,'return false')[0][0]
        player,actor=Actor(1),Actor(101)
        player.GetWorldPosition=lambda:0;actor.GetWorldPosition=lambda:1
        bindings=dict(player=player,actor=actor,ScriptedPuppet=NS(IsDefeated=lambda value:value.defeated),
                      NPCPuppet=NS(IsInCombat=lambda value:False),Vector4=NS(Distance=lambda a,b:abs(a-b)))
        self.assertFalse(evaluate(guard,bindings=bindings))
        for entity in (player,actor):
            for field in ('attached','dead'):
                with self.subTest(entity=entity.identity,field=field):
                    original=getattr(entity,field);setattr(entity,field,field=='dead')
                    self.assertTrue(evaluate(guard,bindings=bindings))
                    setattr(entity,field,original)


if __name__=='__main__':unittest.main(verbosity=2)
