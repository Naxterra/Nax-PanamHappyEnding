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
        self.flags=NS(tier=2,home=True,dialogue=False,scene=False,workspot=False,native='',position=0)
        self.failures=[];self.released=[];self.applied=[];self.logs=[]
        self.ai=NS(GetUpdateTickCount=lambda:5)
        self.actor=NS(GetEntityID=lambda:101,IsAttached=lambda:True,IsDead=lambda:False,
                      GetAIControllerComponent=lambda:self.ai,GetWorldPosition=lambda:self.flags.position,
                      GetWorldOrientation=lambda:0)
        self.player=NS(GetEntityID=lambda:1,IsDead=lambda:False,IsInCombat=lambda:False,
                       GetPlayerStateMachineBlackboard=lambda:NS(GetInt=lambda key:self.flags.tier))
        self.receiver=NS(m_waitRestorePending=True,m_waitRestoreFailed=False,m_waitEligible=True,
                         m_waitRestoreIssued=False,m_suspended=False,m_borrowed=False,
                         m_waitActionActor=None,m_waitID=101,m_waitPosition=0,m_waitOrientation=0,
                         m_waitActionEpoch=0,m_epoch=7,m_waitRootMatched=True,m_waitResumeAt=99.0,m_waitResumeTick=2,
                         GetGameInstance=lambda:'game',Enabled=lambda:True,Mode=lambda:2,Now=lambda:101,
                         ScenePending=lambda:False,StoryPending=lambda:False,Actor=lambda:self.actor,
                         InScene=lambda actor:self.flags.scene,MountBusy=lambda actor:False,
                         Free=lambda player:True,BehindCamera=lambda point:False,
                         ApplyRole=lambda:self.applied.append(2),ReleaseWaitAction=self.released.append,
                         CancelWaitRestore=lambda:self.failures.append('unexpected cancellation'))
        self.receiver.FailWaitRestore=lambda reason:self.fail(reason)
        self.bindings=dict(player=self.player,AbsF=abs,StrLen=len,EntityID=NS(ToDebugString=str),AngleNormalize180=lambda x:x,
            PHEConfig=NS(Get=lambda game:NS(preserveCompanionPosition=True)),
            PHECompanion=NS(Get=lambda game:NS(HomeAmbientGameplay=lambda player:self.flags.home,
                ExternalActivityReason=lambda:'',NativePanamActivityReason=lambda player:self.flags.native)),
            Quaternion=NS(ToEulerAngles=lambda x:NS(Yaw=0,Pitch=0,Roll=0)),
            Vector4=NS(Distance=lambda a,b:abs(a-b)),
            ScriptedPuppet=NS(IsDefeated=lambda actor:False),NPCPuppet=NS(IsInCombat=lambda actor:False),
            GetMountedVehicle=lambda actor:None,
            GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier')),
            GameInstance=NS(GetDynamicEntitySystem=lambda:NS(IsManaged=lambda id:True,IsSpawned=lambda id:True,
                                                             IsTagged=lambda *a:False),
                GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(IsEntityInDialogue=lambda id:self.flags.dialogue)),
                GetWorkspotSystem=lambda game:NS(IsActorInWorkspot=lambda actor:self.flags.workspot),
                GetCameraSystem=lambda game:NS(IsInCameraFrustum=lambda *a:True)),
            PHELog=NS(Info=lambda *args:self.logs.append(args)))

    def fail(self,reason):
        self.failures.append(reason)
        self.receiver.m_waitRestorePending=False
        self.receiver.m_waitRestoreFailed=True

    def restore(self):run(SOURCE,'TryRestoreWaiting',self.receiver,self.bindings)

    def test_matching_pose_retains_wait_when_h10_idle_ambient_tier_is_two(self):
        self.restore()
        self.assertEqual(self.failures,[])
        self.assertFalse(self.receiver.m_waitRestorePending)
        self.assertFalse(self.receiver.m_waitRestoreFailed)
        self.assertEqual(self.released,[False]);self.assertEqual(self.applied,[2])
        self.assertEqual(self.receiver.m_waitID,101)
        self.assertEqual(self.receiver.m_waitPosition,0)

    def test_unknown_home_or_actual_dialogue_scene_workspot_still_refuses(self):
        for key,value in [('home',False),('dialogue',True),('scene',True),
                          ('workspot',True),('native','another native Panam activity'),('tier',3)]:
            with self.subTest(key=key,value=value):
                self.setUp();setattr(self.flags,key,value);self.restore()
                self.assertEqual(len(self.failures),1)
                self.assertTrue(self.receiver.m_waitRestoreFailed)
                self.assertEqual(self.released,[]);self.assertEqual(self.applied,[])
                self.assertEqual(self.receiver.m_waitID,101)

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
