"""Execute restored Wait recognition in the verified ambient-home context.

Geometry and corrective native movement remain live-engine checks. A matching
saved pose needs no movement; a visible mismatched pose must stay untouched.
"""
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parent))
from test_shared_job_reactions import run

ROOT=Path(__file__).resolve().parents[2]
SOURCE=(ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')


class HomeWaitTests(unittest.TestCase):
    def setUp(self):
        self.flags=NS(tier=2,home=True,dialogue=False,scene=False,workspot=False,native='',position=0,
                      phone=False,external='',
                      now=101.0,ticks=5,board=True,system=True,inspection=True,dead=False,defeated=False,
                      combat=False,mounted=False,pending=False,visible=True)
        self.failures=[];self.released=[];self.applied=[];self.logs=[];self.actions=[]
        self.ai=NS(GetUpdateTickCount=lambda:self.flags.ticks)
        self.actor=NS(GetEntityID=lambda:101,IsAttached=lambda:True,IsDead=lambda:self.flags.dead,
                      GetAIControllerComponent=lambda:self.ai,GetWorldPosition=lambda:self.flags.position,
                      GetWorldOrientation=lambda:0)
        self.player=NS(GetEntityID=lambda:1,IsDead=lambda:False,IsInCombat=lambda:self.flags.combat,
                       GetPlayerStateMachineBlackboard=lambda:NS(GetInt=lambda key:self.flags.tier) if self.flags.board else None)
        self.receiver=NS(m_waitRestorePending=True,m_waitRestoreFailed=False,m_waitEligible=True,
                         m_waitRestoreIssued=False,m_suspended=False,m_borrowed=False,
                         m_waitActionActor=None,m_waitID=101,m_waitPosition=0,m_waitOrientation=0,
                         m_waitActionEpoch=0,m_epoch=7,m_waitRootMatched=True,m_waitResumeAt=99.0,m_waitResumeTick=2,
                         m_waitRecoveryDeadline=0.0,m_waitActionDeadline=0.0,m_waitAction=None,m_mode=2,m_yielded=False,
                         GetGameInstance=lambda:'game',Enabled=lambda:True,Mode=lambda:self.receiver.m_mode,Now=lambda:self.flags.now,
                         ScenePending=lambda:self.flags.pending,StoryPending=lambda:False,Actor=lambda:self.actor,
                         InScene=lambda actor:self.flags.scene,MountBusy=lambda actor:False,
                         Free=lambda player:True,BehindCamera=lambda point:False,
                         ApplyRole=lambda:self.applied.append(2),ReleaseWaitAction=self.released.append,
                         State=lambda text:self.logs.append(text),SetMode=lambda mode:setattr(self.receiver,'m_mode',mode))
        self.receiver.FailWaitRestore=lambda reason:self.fail(reason)
        self.receiver.WaitRestoreContextUnavailable=lambda reason:run(SOURCE,'WaitRestoreContextUnavailable',self.receiver,dict(self.bindings,reason=reason))
        self.receiver.CancelWaitRestore=lambda:run(SOURCE,'CancelWaitRestore',self.receiver,self.bindings)
        self.bindings=dict(player=self.player,AbsF=abs,StrLen=len,EntityID=NS(ToDebugString=str),AngleNormalize180=lambda x:x,
            PHEConfig=NS(Get=lambda game:NS(preserveCompanionPosition=True)),
            PHECompanion=NS(Get=lambda game:NS(HomeAmbientGameplay=lambda player,allow_native_call=False:
                self.flags.home and (allow_native_call or not self.flags.phone),
                ExternalActivityReason=lambda:'a phone call is active' if self.flags.phone else self.flags.external,
                ExternalModActivityReason=lambda:self.flags.external,
                NativePanamActivityReason=lambda player:self.flags.native)),
            Quaternion=NS(ToEulerAngles=lambda x:NS(Yaw=0,Pitch=0,Roll=0)),
            Vector4=NS(Distance=lambda a,b:abs(a-b)),
            ScriptedPuppet=NS(IsDefeated=lambda actor:self.flags.defeated),NPCPuppet=NS(IsInCombat=lambda actor:self.flags.combat),
            GetMountedVehicle=lambda actor:object() if self.flags.mounted else None,
            PHEPartner=NS(IsPartner=lambda game:True),
            gameEActionStatus=NS(STATUS_FAILURE='failure',STATUS_INVALID='invalid',STATUS_COMPLETE='complete'),
            ActionTeleportScriptProxy=lambda:self.actions.append('created'),
            GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier')),
            GameInstance=NS(GetDynamicEntitySystem=lambda:NS(IsManaged=lambda id:True,IsSpawned=lambda id:True,
                                                             IsTagged=lambda *a:False),
                GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(IsEntityInDialogue=lambda id:self.flags.dialogue) if self.flags.inspection else None) if self.flags.system else None,
                GetWorkspotSystem=lambda game:NS(IsActorInWorkspot=lambda actor:self.flags.workspot),
                GetCameraSystem=lambda game:NS(IsInCameraFrustum=lambda *a:self.flags.visible)),
            PHELog=NS(Info=lambda *args:self.logs.append(args),Warn=lambda *args:self.logs.append(args)),
            PHEDeps=NS(Notify=lambda *args:self.logs.append(args)))

    def fail(self,reason):
        self.failures.append(reason)
        run(SOURCE,'FailWaitRestore',self.receiver,dict(self.bindings,reason=reason))

    def restore(self):run(SOURCE,'TryRestoreWaiting',self.receiver,self.bindings)

    def test_matching_pose_retains_wait_when_h10_idle_ambient_tier_is_two(self):
        self.restore()
        self.assertEqual(self.failures,[])
        self.assertFalse(self.receiver.m_waitRestorePending)
        self.assertFalse(self.receiver.m_waitRestoreFailed)
        self.assertEqual(self.released,[False]);self.assertEqual(self.applied,[2])
        self.assertEqual(self.receiver.m_waitID,101)
        self.assertEqual(self.receiver.m_waitPosition,0)

    def test_unissued_restore_waits_for_unknown_or_busy_context_without_movement(self):
        for key,value in [('home',False),('dialogue',True),('scene',True),
                          ('workspot',True),('native','another native Panam activity'),('tier',3),
                          ('board',False),('system',False),('inspection',False),('mounted',True),
                          ('combat',True),('pending',True)]:
            with self.subTest(key=key,value=value):
                self.setUp();setattr(self.flags,key,value);self.restore()
                self.assertEqual(self.failures,[])
                self.assertTrue(self.receiver.m_waitRestorePending)
                self.assertFalse(self.receiver.m_waitRestoreFailed)
                self.assertEqual(self.released,[]);self.assertEqual(self.applied,[])
                self.assertEqual((self.receiver.m_waitID,self.receiver.m_waitPosition,self.receiver.m_mode),(101,0,2))
                self.assertEqual((self.receiver.m_waitResumeAt,self.receiver.m_waitResumeTick,self.receiver.m_waitRecoveryDeadline),(0,0,0))
                self.assertEqual(self.actions,[])

    def test_issued_action_losing_context_is_cancelled_and_failed(self):
        for key,value in [('home',False),('dialogue',True),('scene',True),('workspot',True),
                          ('native','native activity'),('external','another Panam date is active'),
                          ('board',False),('system',False),
                          ('inspection',False),('mounted',True),('combat',True),('pending',True)]:
            with self.subTest(key=key,value=value):
                self.setUp();self.receiver.m_waitRestoreIssued=True;self.receiver.m_waitAction=object()
                setattr(self.flags,key,value);self.restore()
                self.assertEqual(len(self.failures),1)
                self.assertEqual(self.released,[True])
                self.assertTrue(self.receiver.m_waitRestoreFailed)
                self.assertFalse(self.receiver.m_waitRestorePending)
                self.assertFalse(self.receiver.m_waitRestoreIssued)
                self.assertEqual((self.receiver.m_waitID,self.receiver.m_waitPosition),(101,0))

    def test_native_call_keeps_the_issued_wait_restore_alive(self):
        self.receiver.m_waitRestoreIssued=True
        self.receiver.m_waitAction=NS(GetStatus=lambda:'complete')
        self.flags.phone=True
        self.restore()
        self.assertEqual(self.failures,[])
        self.assertEqual(self.released,[False])
        self.assertFalse(self.receiver.m_waitRestorePending)
        self.assertEqual((self.receiver.m_waitID,self.receiver.m_waitPosition,self.receiver.m_mode),(101,0,2))

    def test_native_loading_then_transient_home_unknown_then_ready_preserves_wait(self):
        self.flags.tier=0;self.flags.home=False
        self.receiver.m_waitResumeAt=0;self.receiver.m_waitResumeTick=0
        self.restore();self.assertTrue(self.receiver.m_waitRestorePending)
        self.flags.tier=2;self.flags.now=102;self.restore()
        self.assertEqual(self.failures,[]);self.assertTrue(self.receiver.m_waitRestorePending)
        self.flags.home=True;self.flags.now=103;self.restore()
        self.assertTrue(self.receiver.m_waitRestorePending)
        self.flags.now=104;self.flags.ticks=7;self.restore()
        self.assertFalse(self.receiver.m_waitRestorePending)
        self.assertEqual(self.receiver.m_mode,2);self.assertEqual(self.applied,[2])
        self.assertEqual(self.actions,[])

    def test_long_native_defer_gives_fresh_confirmation_before_free_fallback(self):
        self.flags.home=False
        for now in (101,140,180):
            self.flags.now=now;self.restore()
            run(SOURCE,'RecoverWaitingIntent',self.receiver,dict(self.bindings,actor=self.actor))
            self.assertEqual(self.receiver.m_waitRecoveryDeadline,now+30)
            self.assertEqual(self.receiver.m_mode,2)
        self.flags.home=True;self.flags.now=181;self.restore()
        run(SOURCE,'RecoverWaitingIntent',self.receiver,dict(self.bindings,actor=self.actor))
        self.assertTrue(self.receiver.m_waitRestorePending);self.assertEqual(self.receiver.m_mode,2)
        self.flags.now=182;self.flags.ticks=7;self.restore()
        self.assertFalse(self.receiver.m_waitRestorePending);self.assertEqual(self.receiver.m_mode,2)
        self.assertEqual(self.applied,[2]);self.assertEqual(self.actions,[])

    def test_explicit_follow_and_dismiss_remain_available_while_deferred(self):
        for action,mode in [('Call',1),('Dismiss',3)]:
            self.setUp();self.flags.home=False;self.restore()
            self.assertTrue(run(SOURCE,action,self.receiver,self.bindings))
            self.assertEqual(self.receiver.m_mode,mode)
            self.assertFalse(self.receiver.m_waitRestorePending)
            self.assertFalse(self.receiver.m_waitEligible)

    def test_safe_but_visible_mismatch_still_uses_the_bounded_free_fallback(self):
        self.flags.position=5
        self.restore()
        run(SOURCE,'RecoverWaitingIntent',self.receiver,dict(self.bindings,actor=self.actor))
        self.assertEqual(self.receiver.m_waitRecoveryDeadline,131)
        self.flags.now=132;self.restore()
        run(SOURCE,'RecoverWaitingIntent',self.receiver,dict(self.bindings,actor=self.actor))
        self.assertFalse(self.receiver.m_waitRestorePending)
        self.assertEqual(self.receiver.m_mode,1)
        self.assertEqual(self.actions,[])

    def test_genuine_death_or_defeat_is_not_treated_as_postload_uncertainty(self):
        for key in ('dead','defeated'):
            self.setUp();setattr(self.flags,key,True);self.restore()
            self.assertEqual(len(self.failures),1);self.assertTrue(self.receiver.m_waitRestoreFailed)
            self.assertEqual(self.released,[True]);self.assertEqual(self.actions,[])

    def test_issued_action_keeps_its_five_second_deadline(self):
        self.receiver.m_waitRestoreIssued=True
        self.receiver.m_waitAction=NS(GetStatus=lambda:'pending')
        self.flags.visible=False;self.receiver.BehindCamera=lambda point:True
        self.restore();self.assertEqual(self.receiver.m_waitActionDeadline,106)
        self.flags.now=105;self.restore();self.assertEqual(self.failures,[])
        self.flags.now=106;self.restore()
        self.assertEqual(len(self.failures),1);self.assertEqual(self.released,[True])

    def test_visible_mismatch_does_not_issue_a_corrective_home_teleport(self):
        self.flags.position=5
        self.restore()
        self.assertEqual(self.failures,[])
        self.assertTrue(self.receiver.m_waitRestorePending)
        self.assertFalse(self.receiver.m_waitRestoreIssued)
        self.assertEqual(self.applied,[])

    def test_loading_pose_waits_for_gameplay_and_tier_one_remains_supported(self):
        self.flags.tier=0;self.flags.home=False;self.restore()
        self.assertTrue(self.receiver.m_waitRestorePending);self.assertEqual(self.applied,[])
        self.flags.tier=1;self.restore()
        self.assertFalse(self.receiver.m_waitRestorePending);self.assertEqual(self.applied,[2])

    def test_home_permission_does_not_accept_another_actor_id(self):
        self.actor.GetEntityID=lambda:102
        self.restore()
        self.assertEqual(len(self.failures),1)
        self.assertTrue(self.receiver.m_waitRestoreFailed)
        self.assertEqual(self.applied,[])


if __name__=='__main__':unittest.main()
