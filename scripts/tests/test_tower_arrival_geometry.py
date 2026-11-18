"""Source-driven Tower arrival/geometry guards; not native navmesh or UI tests."""
from dataclasses import dataclass
from pathlib import Path
import math
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import binding_expression, block_after, evaluate, function_body, guards_for
from test_shared_job_reactions import run

ROOT=Path(__file__).resolve().parents[2]
DEPOT=ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'


def returned(body): return re.findall(r'\breturn\s+([^;]+);',body)[-1]


@dataclass
class Vec:
    X:float=0.0
    Y:float=0.0
    Z:float=0.0
    def __add__(self,b):return Vec(self.X+b.X,self.Y+b.Y,self.Z+b.Z)
    def __sub__(self,b):return Vec(self.X-b.X,self.Y-b.Y,self.Z-b.Z)
    def __mul__(self,k):return Vec(self.X*k,self.Y*k,self.Z*k)
    def __truediv__(self,k):return Vec(self.X/k,self.Y/k,self.Z/k)
    def length(self):return math.sqrt(self.X**2+self.Y**2+self.Z**2)


def actor(id=91,position=None,yaw=0.0):
    point=position or Vec(10,0,1)
    angle=math.radians(yaw)
    return NS(GetEntityID=lambda:id,GetWorldPosition=lambda:point,
              GetWorldRight=lambda:Vec(math.cos(angle),math.sin(angle),0),
              GetWorldForward=lambda:Vec(-math.sin(angle),math.cos(angle),0),
              GetWorldUp=lambda:Vec(0,0,1),GetWorldOrientation=lambda:NS(Yaw=yaw),
              IsAttached=lambda:True,IsDead=lambda:False)


class TowerArrivalGeometryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source=(DEPOT/'PHETowerArrival.reds').read_text(encoding='utf-8-sig')
        cls.gate=cls.source.split('public class PHETowerArrivalGate',1)[1]
        cls.companion=(DEPOT/'PHECompanion.reds').read_text(encoding='utf-8-sig')

    def test_arrival_follows_resident_with_area_floor_and_stable_pose_guards(self):
        check=function_body(self.gate,'Check')
        self.assertIn('Vector4.Distance(playerPosition, residentPosition)',check)
        self.assertIn('!PHETowerArrival.ApproachIsClear(player, actor)',function_body(self.source,'PermitsIdleCampActor'))
        self.assertEqual(binding_expression(check,'playerPosition'),'player.GetWorldPosition()')
        self.assertEqual(binding_expression(check,'residentPosition'),'resident.GetWorldPosition()')
        self.assertLess(check.index('if !IsDefined(resident)'),check.index('let residentPosition = resident.GetWorldPosition();'))
        self.assertNotRegex(self.source,r'\)\.[XYZW]\b')
        self.assertIn('!PHETowerArrival.InCampArea(player, resident)',check)
        self.assertIn('QuietReason(player, 0, new EntityID(), resident.GetEntityID())',check)
        stable=function_body(self.gate,'ObserveStableResident')
        reset=next(path[0] for path in guards_for(stable,'this.m_closeTicks = 0;') if 'm_residentSceneKnown' in path[0])
        for id,distance,yaw,expected in [(91,0,0,False),(92,0,0,True),(91,.101,0,True),
                                         (91,0,2.01,True),(91,.1,2,False)]:
            receiver=NS(m_resident=91,m_residentPosition=Vec(),m_residentYaw=0,m_residentSceneKnown=True,m_residentInScene=False)
            bindings=dict(actor=actor(id),position=Vec(distance,0,0),orientation=NS(Yaw=yaw),inScene=False,
                          Vector4=NS(Distance=lambda a,b:(a-b).length()),AbsF=abs,
                          AngleNormalize180=lambda angle:(angle+180)%360-180)
            self.assertEqual(evaluate(reset,receiver,bindings),expected)
        self.assertLess(check.index('this.ObserveApproachingResident(player, resident);'),check.index('if distance > PHETowerArrival.ArrivalRadius()'))
        self.assertLess(check.index('this.ObserveApproachingResident(player, resident);'),check.index('if this.m_closeTicks < 3'))
        self.assertLess(check.index('if this.m_closeTicks < 3'),check.index('SetFact(n"phe_tower_reunion_arrived", 1)'))
        area=function_body(self.source.split('public class PHETowerArrivalGate',1)[0],'InCampArea')
        for player_distance,actor_distance,expected in [(0,38.6,True),(90,90,True),(90.1,0,False),(0,90.1,False)]:
            bindings=dict(player=NS(GetWorldPosition=lambda:player_distance),actor=NS(GetWorldPosition=lambda:actor_distance),
                          Vector4=NS(Distance=lambda a,b:abs(a-b)),
                          PHETowerArrival=NS(MarkerPosition=lambda:0,CampAreaRadius=lambda:90))
            self.assertEqual(evaluate(returned(area),bindings=bindings),expected)

    def test_kiss_destination_uses_the_full_native_panam_frame(self):
        expr=returned(function_body(self.gate,'KissDestination'))
        pose_expr=returned(function_body(self.gate,'KissDestinationFrom'))
        receiver=NS(KissDestinationFrom=lambda position,right,forward,up:evaluate(
            pose_expr,bindings=dict(position=position,right=right,forward=forward,up=up)))
        for yaw in (0,90,180,-45):
            npc=actor(position=Vec(1700,2200,180),yaw=yaw)
            result=evaluate(expr,receiver,bindings={'actor':npc})
            local=result-npc.GetWorldPosition()
            dot=lambda a,b:a.X*b.X+a.Y*b.Y+a.Z*b.Z
            self.assertAlmostEqual(dot(local,npc.GetWorldRight()),-.00537109375)
            self.assertAlmostEqual(dot(local,npc.GetWorldForward()),.55078125)
            self.assertAlmostEqual(dot(local,npc.GetWorldUp()),.00836181641)

    def test_short_kiss_step_checks_the_predicted_native_stop_and_facing(self):
        support_helper=function_body(self.gate,'KissStepSupport')
        prefer_solid=guards_for(support_helper,'return solid;')[0][0]
        for terrain,solid,expected in ((1.0,1.06,True),(1.06,1.0,False),(None,1.0,True),
                                       (1.0,None,False),(None,None,False)):
            with self.subTest(terrain=terrain,solid=solid):
                self.assertEqual(evaluate(prefer_solid,bindings=dict(
                    hasTerrain=terrain is not None, hasSolid=solid is not None,
                    terrain=NS(position=Vec(0,0,terrain)), solid=NS(position=Vec(0,0,solid)))),expected)

        projection=returned(function_body(self.gate,'KissDestinationFrom'))
        step_distance=evaluate(returned(function_body(self.source,'KissStepDistance')))
        for ground,navigation_delta,wall,vehicle_clear,expected in (
            (1.07,.11,False,True,True),(1.12001,.1,False,True,False),
            (None,.1,False,True,False),(1.07,.1501,False,True,False),
            (1.07,.11,True,True,False),(1.07,.11,False,False,False),
        ):
            with self.subTest(ground=ground,navigation=navigation_delta,wall=wall,vehicle_clear=vehicle_clear):
                npc=actor(position=Vec(10,10,1))
                player=actor(id=1,position=Vec(11.5,10,1))
                proof=[]
                nav=NS(FindPointInSphereForCharacter=lambda point,*args:NS(
                    status='OK',point=point+Vec(0,0,navigation_delta)),
                    FindWallInLineForCharacter=lambda *args:NS(status='OK',isHit=wall))
                def paired_space(player,player_pos,npc_pos,target):
                    proof.append((npc_pos,target))
                    return True
                receiver=NS(
                    GetGameInstance=lambda:None,
                    KissStepSupport=lambda spatial,point:NS(position=Vec(0,0,ground)) if ground is not None else None,
                    KissDestinationFrom=lambda position,right,forward,up:evaluate(
                        projection,bindings=dict(position=position,right=right,forward=forward,up=up)),
                    KissPoseIsClear=paired_space,
                )
                class VectorMath(Vec):
                    def __init__(self,x,y,z,w):
                        super().__init__(x,y,z)
                    Length=staticmethod(Vec.length)
                    Normalize=staticmethod(lambda v:v/v.length())
                    Distance=staticmethod(lambda a,b:(a-b).length())
                bindings=dict(
                    player=player,actor=npc,Vector4=VectorMath,AbsF=abs,
                    PHETowerArrival=NS(KissStepDistance=lambda:step_distance,
                                       ApproachLegIsClear=lambda *a:vehicle_clear),
                    GameInstance=NS(GetAINavigationSystem=lambda g:nav,GetSpatialQueriesSystem=lambda g:object()),
                    worldNavigationRequestStatus=NS(OK='OK'),TraceResult=NS(IsValid=lambda trace:trace is not None),
                )
                self.assertEqual(run(self.gate,'KissStepIsClear',receiver,bindings),expected)
                if expected:
                    stop,target=proof[0]
                    self.assertAlmostEqual(stop.X,10.65)
                    self.assertAlmostEqual(stop.Z,1.07)
                    self.assertAlmostEqual(target.X-stop.X,.55078125)
                    self.assertAlmostEqual(target.Y-stop.Y,.00537109375)
                else:
                    self.assertEqual(proof,[])

    def test_idle_camp_permission_preserves_phone_menu_dialogue_and_pending_gates(self):
        source=self.source.split('public class PHETowerArrivalGate',1)[0]
        body=function_body(source,'PermitsIdleCampActor').split('for other in nearby {')[0]
        paths=guards_for(body,'return false;')
        for change,expected in [({},True),({'started':0},False),({'watch':0},False),({'arrived':1},False),
                                ({'done':1},False),({'holo':1},False),({'enabled':False},False),
                                ({'id':92},False),({'resident':False},False),({'ready':False},False),
                                ({'area':False},False),({'distance':3.51},True),({'distance':8.0},True),
                                ({'distance':8.01},False),({'height':2.0},True),({'approach':False},False),
                                ({'admission':False},False),
                                ({'tier':2},False),({'tier':2,'idle':True},True),
                                ({'tier':2,'idle':True,'playerScene':False},False),({'tier':3,'idle':True},False),
                                ({'tier':2,'idle':True,'dialogue':True},False),
                                ({'tier':2,'idle':True,'call':True},False),
                                ({'tier':2,'idle':True,'external':'date'},False),
                                ({'combat':1},False),({'mounted':True},False),
                                ({'reservation':True},False),({'ending':'native ending'},False),
                                ({'external':'call setup'},False),({'phone':False},False),({'call':True},False),
                                ({'menu':True},False),({'bd':True},False),({'dialogue':True},False),
                                ({'workspot':True},False),({'count':0},False),({'count':65},False)]:
            flags=dict(started=1,watch=1,arrived=0,done=0,holo=0,enabled=True,id=91,resident=True,ready=True,
                       area=True,distance=3.0,height=0.0,tier=1,combat=2,mounted=False,reservation=False,
                       ending='',external='',phone=True,call=False,menu=False,bd=False,dialogue=False,workspot=False,count=2,approach=True,admission=True,
                       idle=False,playerScene=True)
            flags.update(change);player=actor(1,Vec());player.IsInCombat=lambda:False
            resident=actor(91,Vec(0,0,flags['height'])) if flags['resident'] else None
            facts=dict(phe_tower_reunion_started=flags['started'],phe_tower_reunion_arrival_watch=flags['watch'],
                       phe_tower_reunion_arrived=flags['arrived'],phe_tower_reunion_scene_done=flags['done'],holo_setup_started=flags['holo'])
            defs=NS(PlayerStateMachine=NS(SceneTier='tier',Combat='combat'),UI_System=NS(IsInMenu='menu'),Braindance=NS(IsActive='bd'))
            bindings=dict(game='game',player=player,id=flags['id'],actor=resident,
                          playerPosition=player.GetWorldPosition(),actorPosition=resident.GetWorldPosition() if resident else None,
                          q=NS(GetFact=lambda n:facts[n]),
                          EntityID=NS(IsDefined=lambda id:id!=0),PHEConfig=NS(Get=lambda g:NS(towerArrival=flags['enabled'])),
                          GetMountedVehicle=lambda p:object() if flags['mounted'] else None,
                          PHEActivities=NS(ReservesNativeActor=lambda:flags['reservation'],Get=lambda g:NS(ReservesNativeActor=lambda:flags['reservation'])),
                          PHEStandaloneCompanion=NS(Get=lambda g:NS(NativeEndingReason=lambda:flags['ending'])),
                          PHECompanion=NS(Get=lambda g:NS(ExternalActivityReason=lambda:flags['external'])),
                          PHEPartner=NS(NativeCampReunionReady=lambda g:flags['ready']),
                          PHETowerArrival=NS(InCampArea=lambda *a:flags['area'],ArrivalRadius=lambda:8.0,
                                             NativeSceneAdmissionIsClear=lambda *a:flags['admission'],
                                             ApproachIsClear=lambda *a:flags['approach'],IdleDefaultWorkspot=lambda a:flags['idle']),
                          Vector4=NS(Distance=lambda *a:flags['distance']),AbsF=abs,StrLen=len,
                          tier=flags['tier'],board=NS(GetInt=lambda n:flags[n]),ui=NS(GetBool=lambda key:flags['menu']),
                          bd=NS(GetBool=lambda key:flags['bd']),phone=NS(IsPhoneCallActive=lambda:flags['call']) if flags['phone'] else None,
                          scenes=NS(IsEntityInDialogue=lambda id:flags['dialogue'],IsEntityInScene=lambda id:flags['playerScene']),GetAllBlackboardDefs=lambda:defs,
                          EnumInt=lambda x:x,gamePSMCombat=NS(OutOfCombat=2),ArraySize=len,nearby=[object()]*flags['count'],
                          GameInstance=NS(GetWorkspotSystem=lambda g:NS(IsActorInWorkspot=lambda p:flags['workspot'])))
            with self.subTest(change=change):
                rejected=any(all(evaluate(c,bindings=bindings) for c in path) for path in paths)
                self.assertEqual(not rejected,expected)

    def arrival_context(self):
        flags=NS(distance=12.0,tier=1,quiet='',permit=True,ready=True,released=True,area=True,
                 ownedScene=False,scenesKnown=True,systemKnown=True,hints=[],arms=0,height=0.0)
        player=actor(1,Vec())
        resident=actor(91,Vec(0,0,0))
        resident.GetWorldPosition=lambda:Vec(0,0,flags.height)
        facts=dict(phe_tower_reunion_started=1,phe_tower_reunion_arrival_watch=1,
                   phe_tower_reunion_arrived=0,phe_tower_reunion_scene_done=0)
        quests=NS(GetFact=lambda key:facts.get(key,0),SetFact=lambda key,value:facts.__setitem__(key,value))
        board=NS(GetInt=lambda key:flags.tier if key=='tier' else 0)
        player.GetPlayerStateMachineBlackboard=lambda:board
        gate=NS(m_closeTicks=0,m_closeApproachHinted=False,m_resident=0,m_residentPosition=Vec(),m_residentYaw=0,m_lastHint=0.0,
                m_residentSceneKnown=False,m_residentInScene=False,
                GetGameInstance=lambda:'game',ClearPin=lambda:None,SetCampAnchor=lambda v:None,
                PinResident=lambda *a:None,UpdateKissSpace=lambda p:None,ArmKissGate=lambda a:None)
        bindings=dict(player=player,resident=resident,game='game',EntityID=lambda:0,
            PHEPartner=NS(NativeCampPanam=lambda g:resident,NativeCampReunionReady=lambda g:flags.ready,
                          PreservePendingTowerHandoff=lambda g:None),
            PHEConfig=NS(Get=lambda g:NS(towerArrival=True)),
            PHETowerStaging=NS(Get=lambda g:NS(Check=lambda p:None,CanArm=lambda p:True,
                Arm=lambda *a:setattr(flags,'arms',flags.arms+1))),
            PHETowerArrival=NS(MarkerPosition=lambda:Vec(),CampAreaRadius=lambda:90,
                               ArrivalRadius=lambda:8,CloseArrivalRadius=lambda:2,InCampArea=lambda *a:flags.area,
                               ApproachIsClear=lambda *a:True,
                               PermitsIdleCampActor=lambda *a:flags.permit),
            Vector4=NS(Distance=lambda a,b:flags.distance if a is player.GetWorldPosition() else (a-b).length()),
            GameInstance=NS(GetQuestsSystem=lambda g:quests,GetWorkspotSystem=lambda g:NS(IsActorInWorkspot=lambda p:False),
                            GetSimTime=lambda g:100,
                            GetSceneSystem=lambda g:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda id:flags.ownedScene)
                                                     if flags.scenesKnown else None) if flags.systemKnown else None),
            PHEActivities=NS(Get=lambda g:NS(ReservesNativeActor=lambda:False)),
            GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier',Combat='combat')),
            EnumInt=lambda v:v,gamePSMCombat=NS(OutOfCombat=0),GetMountedVehicle=lambda p:None,
            PHECompanion=NS(Get=lambda g:NS(QuietReason=lambda *a:flags.quiet if flags.permit else 'unready native camp handoff')),
            PHEStandaloneCompanion=NS(Get=lambda g:NS(NativeStoryActorReleased=lambda:flags.released)),
            EngineTime=NS(ToFloat=lambda x:x),AbsF=abs,AngleNormalize180=lambda x:(x+180)%360-180,
            Quaternion=NS(ToEulerAngles=lambda x:x),StrLen=len,FloatToStringPrec=lambda *a:'8',
            PHEDeps=NS(Notify=lambda g,text:flags.hints.append(text)),PHELog=NS(Info=lambda *a:None))
        bindings['PHETowerArrival'].NativeSceneAdmissionIsClear=lambda g,p,a:run(
            self.source,'NativeSceneAdmissionIsClear',None,dict(bindings,game=g,player=p,actor=a))
        gate.ObserveStableResident=lambda npc:run(self.gate,'ObserveStableResident',gate,dict(bindings,actor=npc))
        gate.ObserveApproachingResident=lambda p,npc:run(self.gate,'ObserveApproachingResident',gate,dict(bindings,player=p,actor=npc))
        return flags,player,resident,facts,gate,bindings

    def test_idle_default_command_unknown_ready_and_foreign_transitions(self):
        body=function_body(self.source,'IdleDefaultWorkspot')
        rejection=guards_for(body,'return false;')
        expression=returned(body)
        # Post-load unknown and queued handles cannot permit admission. A
        # positively executing default command can, until it is replaced.
        cases=[(False,0,None,0,False),(True,1,None,0,False),
               (True,1,'queued',11466136968312877505,False),
               (True,1,'executing',11466136968312877505,True),
               (True,2,'executing',11466136968312877505,False),
               (True,1,'executing',11466136968312877504,False),
               (True,1,'finished',11466136968312877505,False)]
        for known,count,state,path in [c[:4] for c in cases]:
            controller=NS(GetActiveCommandsCount=lambda:count,GetCommandState=lambda c:state) if known else None
            command=NS(sceneInstanceId=NS(sceneId=NS(resPathHash=path))) if state else None
            bindings=dict(controller=controller,command=command,AICommandState=NS(Executing='executing'))
            rejected=any(all(evaluate(c,bindings=bindings) for c in path) for path in rejection)
            actual=not rejected and evaluate(expression,bindings=bindings)
            expected=next(c[4] for c in cases if c[:4]==(known,count,state,path))
            self.assertEqual(actual,expected)
        self.assertIn('as scnUseSceneWorkspotCommand',body)
        for forbidden in ('CancelCommand','StopExecuting','SetFact','SendCommand','Teleport'):
            self.assertNotIn(forbidden,body)

    def test_verified_idle_tier2_admission_still_requires_fresh_close_dwell(self):
        flags,player,resident,facts,gate,bindings=self.arrival_context()
        flags.ownedScene=True;flags.tier=2;flags.distance=1.5
        for _ in range(2):
            run(self.gate,'Check',gate,bindings)
            self.assertEqual(flags.arms,0)
        run(self.gate,'Check',gate,bindings)
        self.assertEqual(flags.arms,1)

    def test_tier2_waiver_requires_the_exact_explicit_arrival_scope(self):
        body=function_body(self.companion,'QuietReasonFor')
        guard=next(path[0] for path in guards_for(body,'return "a dialogue scene owns V (scene tier " + IntToString(tier) + ")";'))
        for identity,permitted,blocked in [(0,True,True),(91,True,False)]:
            receiver=NS(GetGameInstance=lambda:'game',HomeAmbientGameplay=lambda p:False)
            bindings=dict(tier=2,nativeCamp=identity,player=actor(1),EntityID=NS(IsDefined=lambda id:id!=0),
                GameInstance=NS(GetSceneSystem=lambda g:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda id:True))),
                PHETowerArrival=NS(PermitsIdleCampActor=lambda *a:permitted))
            self.assertEqual(evaluate(guard,receiver,bindings),blocked)
        wrapper=function_body(self.companion,'QuietReason')
        for identity,permitted in [(0,True),(91,False),(91,True),(92,False)]:
            calls=[];receiver=NS(GetGameInstance=lambda:'game',QuietReasonFor=lambda *a:calls.append(a) or '')
            bindings=dict(player=actor(1),nativeCamp=identity,presentationRequest=0,presentationReservation=0,
                EntityID=NS(IsDefined=lambda id:id!=0),PHETowerArrival=NS(PermitsIdleCampActor=lambda *a:permitted))
            result=run(self.companion,'QuietReason',receiver,bindings)
            self.assertEqual(bool(result),identity!=0 and not permitted)
            self.assertEqual(len(calls),int(identity==0 or permitted))

    def test_native_scene_owned_actor_requires_actual_close_floor_before_arm(self):
        for distance,height,known,expected in [(7,0,True,False),(2.001,0,True,False),
                                             (2,0,True,True),(1.5,.5,True,True),
                                             (1.5,.501,True,False),(1.5,0,False,False)]:
            with self.subTest(distance=distance,height=height,known=known):
                flags,player,resident,facts,gate,bindings=self.arrival_context()
                flags.ownedScene=True;flags.scenesKnown=known
                flags.distance=distance;flags.height=height
                for _ in range(4):run(self.gate,'Check',gate,bindings)
                self.assertEqual(facts['phe_tower_reunion_arrived'],int(expected))
                self.assertEqual(flags.arms,int(expected))
                self.assertEqual(facts.get('phe_tower_native_actor_handoff',0),int(expected))
                # The admission helper queries ownership; it never releases it.
                helper=function_body(self.source,'NativeSceneAdmissionIsClear')
                for forbidden in ('SetFact','CancelCommand','StopExecuting','SendCommand','Teleport','Spawn'):
                    self.assertNotIn(forbidden,helper)

    def test_owned_scene_waits_for_close_dwell_and_hint_does_not_repeat(self):
        flags,player,resident,facts,gate,bindings=self.arrival_context()
        flags.ownedScene=True;flags.distance=7
        for _ in range(10):run(self.gate,'Check',gate,bindings)
        self.assertEqual(flags.arms,0)
        self.assertEqual(len(flags.hints),1)
        self.assertIn('Come closer',flags.hints[0])
        # A long stationary pose at7m does not replace fresh close checks.
        flags.distance=2
        for tick in range(2):
            run(self.gate,'Check',gate,bindings)
            self.assertEqual(flags.arms,0)
        run(self.gate,'Check',gate,bindings)
        self.assertEqual(flags.arms,1)
        self.assertEqual(len(flags.hints),1)

    def test_owned_or_unknown_distant_pose_does_not_prewarm_close_arrival(self):
        for system_known,scenes_known in [(True,True),(True,False),(False,False)]:
            with self.subTest(system=system_known,inspection=scenes_known):
                flags,player,resident,facts,gate,bindings=self.arrival_context()
                flags.ownedScene=True;flags.systemKnown=system_known;flags.scenesKnown=scenes_known
                for _ in range(3):
                    run(self.gate,'Check',gate,bindings)
                    self.assertEqual(gate.m_closeTicks,0)
                flags.distance=2
                if not system_known or not scenes_known:
                    run(self.gate,'Check',gate,bindings)
                    self.assertEqual(flags.arms,0)
                    self.assertEqual(gate.m_closeTicks,0)
                    flags.systemKnown=True;flags.scenesKnown=True
                for _ in range(2):
                    run(self.gate,'Check',gate,bindings)
                    self.assertEqual(flags.arms,0)
                run(self.gate,'Check',gate,bindings)
                self.assertEqual(flags.arms,1)

    def test_close_owned_actor_still_needs_all_existing_context_guards(self):
        for change in ({'tier':2,'permit':False},{'quiet':'foreign dialogue'},{'permit':False},
                       {'released':False},{'ready':False},{'area':False}):
            with self.subTest(change=change):
                flags,player,resident,facts,gate,bindings=self.arrival_context()
                flags.ownedScene=True;flags.distance=1.5
                for key,value in change.items():setattr(flags,key,value)
                for _ in range(4):run(self.gate,'Check',gate,bindings)
                self.assertEqual(flags.arms,0)
                self.assertEqual(facts['phe_tower_reunion_arrived'],0)

    def test_walking_approach_accumulates_pose_before_strict_tier1_admission(self):
        flags,player,resident,facts,gate,bindings=self.arrival_context()
        for distance,expected_ticks,arrived in [(12,1,0),(11,2,0),(8,0,1)]:
            flags.distance=distance
            run(self.gate,'Check',gate,bindings)
            self.assertEqual(gate.m_closeTicks,expected_ticks)
            self.assertEqual(facts['phe_tower_reunion_arrived'],arrived)
        # Already admitted before V reaches the ambient approach range.
        flags.distance=6
        run(self.gate,'Check',gate,bindings)
        self.assertEqual(facts['phe_tower_reunion_arrived'],1)
        self.assertEqual(gate.m_closeTicks,0)

    def test_early_arrival_still_refuses_native_and_gameplay_owners(self):
        for changes in ({'tier':2,'permit':False},{'quiet':'foreign dialogue'},{'permit':False},
                        {'released':False},{'ready':False},{'area':False}):
            with self.subTest(changes=changes):
                flags,player,resident,facts,gate,bindings=self.arrival_context()
                for distance in (12,11):
                    flags.distance=distance
                    run(self.gate,'Check',gate,bindings)
                for key,value in changes.items():setattr(flags,key,value)
                flags.distance=8
                run(self.gate,'Check',gate,bindings)
                self.assertEqual(facts['phe_tower_reunion_arrived'],0)
                self.assertEqual(gate.m_closeTicks,0)

    def test_moving_resident_restarts_pose_dwell_and_never_widens_kiss_radius(self):
        flags,player,resident,facts,gate,bindings=self.arrival_context()
        for distance,npc_x in [(12,0),(11,0),(8,.11),(8,.22),(8,.33)]:
            flags.distance=distance
            resident.GetWorldPosition=lambda x=npc_x:Vec(x,0,0)
            run(self.gate,'Check',gate,bindings)
            self.assertEqual(facts['phe_tower_reunion_arrived'],0)
        self.assertEqual(gate.m_closeTicks,1)
        for _ in range(2):run(self.gate,'Check',gate,bindings)
        self.assertEqual(facts['phe_tower_reunion_arrived'],1)
        radius=function_body(self.source.split('public class PHETowerArrivalGate',1)[0],'Radius')
        self.assertEqual(evaluate(returned(radius)),3.5)
        self.assertIn('> PHETowerArrival.Radius()',function_body(self.gate,'KissSpaceIsClear'))

    def test_camp_scope_needs_positive_resident_and_rejects_other_dialogue(self):
        source=self.source.split('public class PHETowerArrivalGate',1)[0]
        body=function_body(source,'PermitsIdleCampActor')
        loop=block_after(body,'for other in nearby')
        observed_guard=guards_for(loop,'observedResident = true;')[0][0]
        rejections=guards_for(loop,'return false;')
        for ids,dialogues,expected in [([],set(),False),([92],set(),False),([91],set(),True),
                                      ([91,92],{92},False),([91],{91},False)]:
            observed=False;rejected=False
            player=actor(1,Vec())
            for id in ids:
                other=actor(id,Vec())
                bindings=dict(id=91,other=other,player=player,playerPosition=player.GetWorldPosition(),
                              otherPosition=other.GetWorldPosition(),AbsF=abs,
                              scenes=NS(IsEntityInDialogue=lambda value:value in dialogues))
                if any(all(evaluate(c,bindings=bindings) for c in path) for path in rejections):
                    rejected=True;break
                if evaluate(observed_guard,bindings=bindings):observed=True
            self.assertEqual(False if rejected else evaluate(returned(body),bindings={'observedResident':observed}),expected)

    def geometry_context(self,**changes):
        flags=dict(camp=True,present=True,attached=True,distance=2.0,height=0.0,nav=True,
                   ground_status='OK',ground_delta=Vec(),wall=True,wall_status='OK',hit=False,
                   corridor=True,pair=True,transition=2.0,actor_z=1.0,target_height=.00836181641)
        flags.update(changes)
        player=actor(1,Vec(10,flags['transition'],flags['actor_z']+flags['height']))
        npc=actor(91,Vec(10,0,flags['actor_z'])) if flags['present'] else None
        if npc:npc.IsAttached=lambda:flags['attached']
        target=Vec(10,0,flags['actor_z']+flags['target_height'])
        ground=NS(status=flags['ground_status'],point=target+flags['ground_delta'])
        wall=NS(status=flags['wall_status'],isHit=flags['hit']) if flags['wall'] else None
        receiver=NS(GetGameInstance=lambda:'game',KissDestination=lambda a:target,
                    ClearBodyBox=lambda g,a,b,width:flags['pair'] if width==.55 else flags['corridor'])
        bindings=dict(player=player,actor=npc,playerPosition=player.GetWorldPosition(),
                      actorPosition=npc.GetWorldPosition() if npc else None,target=target,game='game',ground=ground,wall=wall,
                      navigation=NS(IsPointOnNavmesh=lambda *a:flags['nav']),
                      PHETowerArrival=NS(InCampArea=lambda *a:flags['camp'],Radius=lambda:3.5),
                      Vector4=NS(Distance=lambda a,b:flags['distance'] if b is not target and a is not target else (a-b).length()),
                      worldNavigationRequestStatus=NS(OK='OK'),AbsF=abs,MinF=min)
        bindings['actorFloorOffset']=evaluate(binding_expression(function_body(self.gate,'KissPoseIsClear'),
                                                                'actorFloorOffset'),receiver,bindings) if npc else 0.0
        return flags,receiver,bindings

    def test_authored_origin_rise_does_not_tighten_the_target_ground_bound(self):
        body=function_body(self.gate,'KissPoseIsClear')
        paths=guards_for(body,'return false;')
        # Captured native standing pose: both feet match physical terrain, but
        # the navmesh is .10672 m above Panam and .09836 m above V's paired origin.
        actual=dict(actor_z=180.09329223633,target_height=180.10165405273-180.09329223633,
                    ground_delta=Vec(0,0,180.20001220703-180.10165405273))
        for changes,expected in [(actual,True),
                                 ({**actual,'ground_delta':Vec(0,0,.10001)},False),
                                 ({'target_height':.03,'ground_delta':Vec(0,0,.09)},False),
                                 ({'ground_delta':Vec(0,0,-.11)},False),
                                 ({**actual,'nav':False},False),
                                 ({**actual,'ground_status':'Pending'},False),
                                 ({**actual,'hit':True},False),
                                 ({**actual,'corridor':False},False),
                                 ({**actual,'pair':False},False)]:
            with self.subTest(changes=changes):
                _,receiver,bindings=self.geometry_context(**changes)
                self.assertLessEqual(bindings['actorFloorOffset'],.00836181641)
                rejected=any(all(evaluate(c,receiver,bindings) for c in path) for path in paths)
                self.assertEqual(False if rejected else evaluate(returned(body),receiver,bindings),expected)

    def test_clearance_rejects_unknown_lower_floor_wall_and_body_obstructions(self):
        body=function_body(self.gate,'KissPoseIsClear')
        admission=function_body(self.gate,'KissSpaceIsClear')
        paths=guards_for(admission,'return false;')+guards_for(body,'return false;')
        for changes,expected in [({},True),({'camp':False},False),({'present':False},False),
                                 ({'attached':False},False),({'distance':3.51},False),({'height':.51},False),({'nav':False},False),
                                 ({'ground_status':'Pending'},False),({'ground_status':'FAILED'},False),
                                 ({'ground_delta':Vec(0,0,-.11)},False),
                                 ({'ground_delta':Vec(.16,0,0)},False),({'wall':False},False),
                                 ({'wall_status':'FAILED'},False),({'hit':True},False),
                                 ({'corridor':False},False),({'pair':False},False)]:
            with self.subTest(changes=changes):
                flags,receiver,bindings=self.geometry_context(**changes)
                rejected=any(all(evaluate(condition,receiver,bindings) for condition in path) for path in paths)
                result=False if rejected else evaluate(returned(body),receiver,bindings)
                self.assertEqual(result,expected)
        for forbidden in ('QuietReason','IsEntityInDialogue','NativeCampReunionReady','IsActorInWorkspot'):
            self.assertNotIn(forbidden,body,'our existing queued scene must not invalidate purely geometric evidence')
        self.assertNotIn('IsDefined(ground)',body,'native point results are values, with strict status evidence')

    def test_both_static_and_vehicle_groups_must_clear(self):
        expr=returned(function_body(self.gate,'ClearBodyBox'))
        for static,vehicle,expected in [(False,False,True),(True,False,False),(False,True,False),(True,True,False)]:
            bindings=dict(spatial=NS(Overlap=lambda d,c,a,group,t:static if group=='Static' else vehicle),
                          dimensions=None,center=None,angle=None,trace=None)
            self.assertEqual(evaluate(expr,bindings=bindings),expected)

    def test_latched_gate_updates_after_arrival_but_never_mutates_completed_reunion(self):
        check=function_body(self.gate,'Check')
        self.assertLess(check.index('this.UpdateKissSpace(player);'),check.index('quests.GetFact(n"phe_tower_reunion_arrived") > 0'))
        body=function_body(self.gate,'UpdateKissSpace')
        pending_expr=binding_expression(body,'pending')
        for started,done,watch,arrived,pending in [(0,0,1,0,False),(1,0,1,0,True),
                                                 (1,0,0,1,True),(1,1,1,1,False),(1,0,0,0,False)]:
            facts=dict(phe_tower_reunion_started=started,phe_tower_reunion_scene_done=done,
                       phe_tower_reunion_arrival_watch=watch,phe_tower_reunion_arrived=arrived)
            self.assertEqual(evaluate(pending_expr,bindings={'q':NS(GetFact=lambda n:facts[n])}),pending)
        # Execute the shipped lifecycle through the source-driven native stub:
        # one confirmed entry sample, a stable choice during animation, then
        # completion resets only our private guard without sampling geometry.
        from test_tower_kiss_gate import Gate
        gate=Gate();gate.arm();gate.enter()
        self.assertEqual(gate.geometry_samples,1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'],1)
        gate.clear=False;gate.update()
        self.assertEqual(gate.geometry_samples,1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'],1)
        gate.facts['phe_tower_reunion_scene_done']=1
        completed=dict(gate.facts);gate.update()
        self.assertEqual(gate.geometry_samples,1)
        self.assertEqual(gate.m_kissGateState,0)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'],0)
        self.assertEqual({key:value for key,value in gate.facts.items() if key!='phe_tower_kiss_space_clear'},
                         {key:value for key,value in completed.items() if key!='phe_tower_kiss_space_clear'})
        mutators='\n'.join(function_body(self.gate,method)
                           for method in ('UpdateKissSpace','ArmKissGate','ResetKissGate','SetKissClear'))
        self.assertEqual(re.findall(r'SetFact\(n"([^"]+)"',mutators),['phe_tower_kiss_space_clear'])
        for method in ('OnPlayerDetach','OnDetach','OnRestored'):
            self.assertIn('this.UpdateKissSpace(null);',function_body(self.gate,method))

    def test_dynamic_pin_owns_only_its_id_and_obsolete_anchor_is_hidden(self):
        pin=function_body(self.gate,'PinResident')
        self.assertIn('RegisterMappin(data, position)',pin)
        self.assertIn('data.debugCaption = "Panam: Tower reunion";',pin)
        self.assertNotIn('this.SetCampAnchor(true)',pin,'known resident uses directional fallback if registration fails')
        clear=function_body(self.gate,'ClearPin')
        self.assertIn('UnregisterMappin(this.m_pin)',clear)
        for method in ('OnPlayerDetach','OnDetach'):
            self.assertIn('this.ClearPin();',function_body(self.gate,method))
        check=function_body(self.gate,'Check')
        anchor_paths=guards_for(check,'this.SetCampAnchor(true);')
        self.assertEqual(len(anchor_paths),1)
        self.assertIn('!IsDefined(resident)',anchor_paths[0][0])
        self.assertIn('PHETowerArrival.AnchorPath()',function_body(self.gate,'SetCampAnchor'))

    def test_anchor_reads_actual_quest_state_and_feature_off_retains_pending_guidance(self):
        anchor=function_body(self.gate,'SetCampAnchor')
        self.assertIn('journal.GetEntryState(entry)',anchor)
        self.assertNotIn('m_anchorKnown',anchor)
        guard=guards_for(anchor,'return;')[-1][0]
        for current,expected in [('Inactive',True),('Active',False),('Inactive',True),('Active',False)]:
            self.assertEqual(evaluate(guard,bindings={'journal':NS(GetEntryState=lambda e:current),
                                                     'entry':object(),'state':'Inactive'}),expected)
        watching=returned(function_body(self.gate,'WatchingArrival'))
        for changes,expected in [({},True),({'phe_tower_reunion_started':0},False),
                                 ({'phe_tower_reunion_arrival_watch':0},False),
                                 ({'phe_tower_reunion_arrived':1},False),({'phe_tower_reunion_scene_done':1},False)]:
            facts=dict(phe_tower_reunion_started=1,phe_tower_reunion_arrival_watch=1,
                       phe_tower_reunion_arrived=0,phe_tower_reunion_scene_done=0)
            facts.update(changes)
            self.assertEqual(evaluate(watching,bindings={'q':NS(GetFact=lambda n:facts[n])}),expected)
        check=function_body(self.gate,'Check')
        off=check[check.index('if !PHEConfig.Get(game).towerArrival'):check.index('let quests:')]
        self.assertIn('this.SetCampAnchor(this.WatchingArrival());',off)

    def test_ordinary_exempt_ordinary_activity_cache_never_leaks_waiver(self):
        body=function_body(self.companion,'NativePanamActivityReasonFor')
        read_guard=guards_for(body,'return this.m_nativePanamReason;')[0][0]
        reset_guard=guards_for(body,'this.m_nativePanamReason = "";')[0][0]
        busy_guards=guards_for(body,'return "Panam is in a nearby native activity";')[0]
        write_guards=guards_for(body,'this.m_nativePanamReason = "Panam is in a nearby native activity";')[0]
        state=NS(m_nativePanamCheckAt=0.0,m_nativePanamReason='')
        npc=actor(91);now=1.0
        def poll(id,permitted):
            if not permitted:id=0
            scoped=evaluate(binding_expression(body,'scoped'),bindings={'nativeCamp':id,'EntityID':NS(IsDefined=lambda id:id!=0)})
            bindings=dict(scoped=scoped,now=now,permitted=permitted,nativeCamp=id,actor=npc,
                          actorPosition=npc.GetWorldPosition(),position=npc.GetWorldPosition(),
                          provider=NS(Owns=lambda id:False),game='game',AbsF=abs,
                          GameInstance=NS(GetSceneSystem=lambda g:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda id:True)),
                                          GetWorkspotSystem=lambda g:NS(IsActorInWorkspot=lambda a:True)))
            if evaluate(read_guard,state,bindings):return state.m_nativePanamReason
            if evaluate(reset_guard,state,bindings):state.m_nativePanamReason='';state.m_nativePanamCheckAt=now+.25
            if all(evaluate(c,state,bindings) for c in busy_guards):
                if all(evaluate(c,state,bindings) for c in write_guards):state.m_nativePanamReason='busy'
                return 'busy'
            return ''
        self.assertEqual(poll(0,False),'busy')
        self.assertEqual(poll(91,True),'')
        self.assertEqual(state.m_nativePanamReason,'busy')
        self.assertEqual(poll(0,False),'busy')
        self.assertEqual(poll(123,False),'busy')
        self.assertEqual(state.m_nativePanamCheckAt,1.25)
        self.assertIn('PHETowerArrival.PermitsIdleCampActor(this.GetGameInstance(), player, nativeCamp)',function_body(self.companion,'NativePanamActivityReason'))
        self.assertIn('this.NativePanamActivityReasonFor(player, nativeCamp)',function_body(self.companion,'QuietReasonFor'))


class TowerConversationGeometryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source=(DEPOT/'PHETowerArrival.reds').read_text(encoding='utf-8-sig')

    def check(self, **changes):
        flags=NS(distance=1.5,height=0.0,attached=True,dead=False,camp=True,
                 navigation=True,spatial=True,wall=False,status='ok',blocked='')
        for name,value in changes.items(): setattr(flags,name,value)
        player=NS(GetWorldPosition=lambda:Vec(0,flags.distance,flags.height),IsAttached=lambda:flags.attached,
                  IsDead=lambda:flags.dead)
        resident=NS(GetWorldPosition=lambda:Vec(),IsAttached=lambda:True,IsDead=lambda:False)
        rays=[]
        def ray(start,end,group,trace):
            rays.append((start,end,group))
            return group==flags.blocked
        navigation=NS(FindWallInLineForCharacter=lambda *args:NS(status=flags.status,isHit=flags.wall))
        spatial=NS(SyncRaycastByCollisionGroup=ray)
        result=run(self.source,'ConversationSpaceIsClear',NS(GetGameInstance=lambda:'game'),dict(
            player=player,actor=resident,AbsF=abs,Vector4=NS(Distance=lambda a,b:(a-b).length()),
            PHETowerArrival=NS(InCampArea=lambda p,a:flags.camp),worldNavigationRequestStatus=NS(OK='ok'),
            GameInstance=NS(GetAINavigationSystem=lambda game:navigation if flags.navigation else None,
                            GetSpatialQueriesSystem=lambda game:spatial if flags.spatial else None)))
        return result,rays

    def test_reassurance_has_close_unblocked_conversation_space_without_pair_placement(self):
        result,rays=self.check()
        self.assertTrue(result)
        self.assertEqual([row[2] for row in rays],['Static','Vehicle'])
        self.assertTrue(all(row[0].Z==1.5 and row[1].Z==1.5 for row in rays))
        body=function_body(self.source,'ConversationSpaceIsClear')
        self.assertNotRegex(body,r'KissDestination|KissSpaceIsClear|ClearBodyBox|Teleport|SetFact')

    def test_actual_walls_vehicles_unsafe_distance_and_unknown_context_still_refuse(self):
        for changes in ({'distance':2.001},{'height':.501},{'attached':False},
                        {'dead':True},{'camp':False},{'navigation':False},{'spatial':False},
                        {'wall':True},{'status':'unknown'},{'blocked':'Static'},{'blocked':'Vehicle'}):
            with self.subTest(changes=changes):self.assertFalse(self.check(**changes)[0])


if __name__=='__main__':unittest.main()
