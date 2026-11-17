"""Run the owned vehicle command receipt/recovery branches with engine stubs.

Actual boarding, animation cancellation and vehicle AI need native acceptance.
"""
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parent))
from test_shared_job_reactions import run
from redscript_guards import function_body

ROOT=Path(__file__).resolve().parents[2]
SOURCE=(ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')


class VehicleLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.now=100.0
        self.flags=NS(mode=1,enabled=True,boarding=True,scene=False,pending=False,combat=False,
                      tier=1,workspot=False,managed=True,known=True,state=2,current=201,mounted=None,speed=0)
        self.cancelled=[];self.released=[];self.messages=[]
        self.ai=NS(GetCommandState=lambda command:self.flags.state,CancelCommand=self.cancelled.append)
        self.vehicleAI=NS(ReleaseSeatReservedBy=lambda identity:self.released.append((201,identity)))
        self.vehicle=NS(GetEntityID=lambda:201,GetAIComponent=lambda:self.vehicleAI,
                        GetCurrentSpeed=lambda:self.flags.speed)
        self.actor=NS(GetEntityID=lambda:101,IsAttached=lambda:True,IsDead=lambda:False,
                      GetAIControllerComponent=lambda:self.ai)
        self.player=NS(IsDead=lambda:False,IsInCombat=lambda:self.flags.combat,
                       GetPlayerStateMachineBlackboard=lambda:NS(GetInt=lambda key:self.flags.tier))
        self.command=object()
        self.receiver=NS(GetGameInstance=lambda:'game',Now=lambda:self.now,Mode=lambda:self.flags.mode,
                         Enabled=lambda:self.flags.enabled,Owns=lambda identity:self.flags.managed,
                         InScene=lambda actor:self.flags.scene,ScenePending=lambda:self.flags.pending,
                         State=self.messages.append,m_mount=None,m_borrowed=False,m_roleMode=1,m_nextVehicle=0)
        self.bindings=dict(actor=self.actor,player=self.player,vehicle=self.vehicle,command=self.command,boarding=True,
            EntityID=lambda:0,AbsF=abs,ScriptedPuppet=NS(IsDefeated=lambda actor:False),
            NPCPuppet=NS(IsInCombat=lambda actor:self.flags.combat),
            GetMountedVehicle=lambda actor:self.mounted(actor),
            PHEConfig=NS(Get=lambda game:NS(vehicleBoarding=self.flags.boarding)),
            GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier')),
            AICommandState=NS(Enqueued=1,Executing=2),
            GameInstance=NS(GetDynamicEntitySystem=lambda:NS(IsReady=lambda:True,IsManaged=lambda identity:self.flags.managed),
                            FindEntityByID=lambda game,identity:self.vehicle if self.flags.known else None,
                            GetWorkspotSystem=lambda game:NS(IsActorInWorkspot=lambda actor:self.flags.workspot)))
        self.receiver.ClearMountReceipt=lambda:run(SOURCE,'ClearMountReceipt',self.receiver,self.bindings)
        self.track()

    def mounted(self, actor):
        identity=self.flags.current if actor is self.player else self.flags.mounted
        if identity is None:return None
        if identity==201:return self.vehicle
        return NS(GetEntityID=lambda:identity,GetCurrentSpeed=lambda:0)

    def track(self, boarding=True):
        run(SOURCE,'TrackMount',self.receiver,dict(self.bindings,boarding=boarding))

    def service(self):run(SOURCE,'ServiceMountCommand',self.receiver,self.bindings)

    def test_accepted_command_keeps_exact_receipt_until_bounded_recovery(self):
        self.assertIs(self.receiver.m_mountActor,self.actor)
        self.assertEqual((self.receiver.m_mountID,self.receiver.m_mountVehicle,self.receiver.m_mountDeadline),(101,201,120))
        self.now=119;self.service();self.assertEqual(self.cancelled,[])
        self.now=120;self.service()
        self.assertEqual(self.cancelled,[self.command]);self.assertEqual(self.released,[(201,101)])
        self.assertIsNone(self.receiver.m_mount);self.assertEqual(self.receiver.m_nextVehicle,125)
        self.service();self.assertEqual(self.cancelled,[self.command])

    def test_changed_boarding_target_config_or_intent_releases_only_old_request(self):
        for key,value in [('current',202),('current',None),('boarding',False),('enabled',False),('mode',3)]:
            with self.subTest(key=key,value=value):
                self.setUp();setattr(self.flags,key,value);self.service()
                self.assertEqual(self.cancelled,[self.command]);self.assertEqual(self.released,[(201,101)])
                self.assertEqual(self.flags.mode,value if key=='mode' else 1)

    def test_native_owners_unknown_context_combat_and_motion_defer_cancellation(self):
        for key,value in [('scene',True),('pending',True),('combat',True),('tier',0),('tier',3),
                          ('workspot',True),('managed',False),('mounted',201)]:
            with self.subTest(key=key,value=value):
                self.setUp();self.now=200;setattr(self.flags,key,value)
                if key=='mounted':self.flags.speed=1
                self.service()
                self.assertEqual(self.cancelled,[]);self.assertEqual(self.released,[])
                self.assertIs(self.receiver.m_mount,self.command)
        self.setUp();self.receiver.m_borrowed=True;self.now=200;self.service()
        self.assertEqual(self.cancelled,[])

    def test_unresolved_vehicle_cannot_hold_the_exact_owned_command_forever(self):
        self.flags.known=False;self.now=119;self.service()
        self.assertEqual(self.cancelled,[]);self.assertIs(self.receiver.m_mount,self.command)
        self.now=120;self.service()
        self.assertEqual(self.cancelled,[self.command]);self.assertEqual(self.released,[])
        self.assertIsNone(self.receiver.m_mount)

    def test_long_shared_ride_does_not_cancel_or_unseat_its_passenger(self):
        self.flags.mounted=201;self.now=500;self.service()
        self.assertEqual(self.cancelled,[]);self.assertEqual(self.released,[])
        self.assertIs(self.receiver.m_mount,self.command)

    def test_replacement_actor_never_inherits_cancel_or_seat_authority(self):
        replacement=NS(GetEntityID=lambda:102)
        self.bindings['actor']=replacement;self.now=500;self.service()
        self.assertEqual(self.cancelled,[]);self.assertEqual(self.released,[])
        self.assertIsNone(self.receiver.m_mount)

    def test_unmount_is_not_cancelled_merely_because_v_switched_cars(self):
        self.track(boarding=False);self.flags.current=202
        self.service();self.assertEqual(self.cancelled,[])
        self.now=120;self.service()
        self.assertEqual(self.cancelled,[self.command]);self.assertEqual(self.released,[])

    def test_terminal_command_clears_receipt_without_cancelling_again(self):
        self.flags.state=3;self.service()
        self.assertEqual(self.cancelled,[]);self.assertEqual(self.released,[(201,101)])
        self.assertIsNone(self.receiver.m_mount)

    def test_tick_services_receipt_before_disable_dismiss_and_story_early_returns(self):
        tick=function_body(SOURCE,'Tick')
        service=tick.index('this.ServiceMountCommand(player, this.Actor());')
        for later in ('if !this.Enabled()', 'if this.ProcessSuspension(player)', 'if this.Mode() == 3', 'if this.StoryPending()'):
            self.assertLess(service,tick.index(later))
        self.assertIn('this.ClearMountReceipt();',function_body(SOURCE,'OnRestored'))
        self.assertIn('this.ClearMountReceipt();',function_body(SOURCE,'StopCommands'))


if __name__=='__main__':unittest.main()
