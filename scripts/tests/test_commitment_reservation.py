"""Read actual commitment/provider guards; native following and playback remain engine checks."""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parent))
from redscript_guards import binding_expression, block_after, evaluate, function_body, guards_for

ROOT=Path(__file__).resolve().parents[2]
DEPOT=ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'

def returned(body):return re.findall(r'\breturn\s+([^;]+);',body)[-1]

class Actor:
    def __init__(self,id,z=180.45,attached=True,dead=False,combat=False):
        self.id,self.position,self.attached,self.dead,self.combat=id,NS(Z=z),attached,dead,combat
    def GetEntityID(self):return self.id
    def GetWorldPosition(self):return self.position
    def IsAttached(self):return self.attached
    def IsDead(self):return self.dead
    def IsInCombat(self):return self.combat

class CommitmentReservationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.epilogue=(DEPOT/'PHEEpilogue.reds').read_text(encoding='utf-8-sig')
        cls.provider=(DEPOT/'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')

    def test_gathering_and_line_gaps_need_earned_context_and_same_owned_actor(self):
        body=function_body(self.epilogue,'ReservesCommitmentJourney')
        context=function_body(self.epilogue,'CommitmentJourneyReady')
        paths=guards_for(body,'return false;')
        context_paths=guards_for(context,'return false;')
        cases=[({},True),({'stage':2},False),({'stage':5},False),({'done':0},False),({'handoff':1},False),
               ({'stage':3,'minute':1199},False),({'stage':3,'minute':1200},True),
               ({'stage':3,'minute':239},True),({'stage':3,'minute':240},False),
               ({'active':1},False),({'married':1},False),({'finished':1},False),({'config':False},False),
               ({'partner':False},False),({'actor':False},False),({'same':False},False),({'owns':False},False),
               ({'attached':False},False),({'dead':True},False),({'combat':True},False),
               ({'playerCombat':True},False),({'meeting':25.01},False),({'distance':25.01},False),
               ({'mode':2},False),({'enabled':False},False),({'tier':2},False),({'boardCombat':3},False),
               ({'playerMount':True},False),({'actorMount':True},False),({'playerWorkspot':True},False),
               ({'actorWorkspot':True},False),({'playerDialogue':True},False),({'actorDialogue':True},False),
               ({'quiet':True},False),({'lineStarted':False,'progress':0},True),
               ({'lineStarted':True,'progress':12},True),({'lineStarted':False,'progress':22},True)]
        for changes,expected in cases:
            f=dict(stage=4,done=1,handoff=0,active=0,married=0,finished=0,config=True,partner=True,actor=True,
                   same=True,owns=True,attached=True,dead=False,combat=False,playerCombat=False,meeting=25.0,
                   distance=10.0,mode=1,enabled=True,tier=1,boardCombat=2,playerMount=False,actorMount=False,
                   playerWorkspot=False,actorWorkspot=False,playerDialogue=False,actorDialogue=False,quiet=False,
                   lineStarted=False,progress=0,minute=1200)
            f.update(changes)
            player=Actor(1,combat=f['playerCombat']);actor=Actor(101,attached=f['attached'],dead=f['dead'],combat=f['combat']) if f['actor'] else None
            meeting=object();facts=dict(phe_epilogue_stage=f['stage'],phe_tower_reunion_scene_done=f['done'],
                phe_tower_native_actor_handoff=f['handoff'],phe_epilogue_active=f['active'],phe_married=f['married'],
                phe_shared_epilogue_done=f['finished'],phe_commitment_fire=f['progress'])
            owner=NS(Enabled=lambda:f['enabled'],Mode=lambda:f['mode'],Owns=lambda id:f['owns'])
            original=actor if f['same'] else Actor(101)
            receiver=NS(Fact=lambda n:facts[n],MustStayQuiet=lambda *a:f['quiet'])
            defs=NS(PlayerStateMachine=NS(SceneTier='tier',Combat='boardCombat'))
            bindings=dict(game='game',player=player,actor=actor,original=original,owner=owner,request=0,
                stage=f['stage'],hour=f['minute']//60,
                PHEConfig=NS(Get=lambda g:NS(epilogue=f['config'])),PHEPartner=NS(IsPartner=lambda g:f['partner'],MeetingPosition=lambda:meeting),
                ScriptedPuppet=NS(IsDefeated=lambda a:False),NPCPuppet=NS(IsInCombat=lambda a:a.combat),
                Vector4=NS(Distance=lambda a,b:f['meeting'] if b is meeting else f['distance']),
                state=NS(GetInt=lambda n:f[n]),scenes=NS(IsEntityInDialogue=lambda id:f['playerDialogue'] if id==1 else f['actorDialogue']),
                workspots=NS(IsActorInWorkspot=lambda a:f['playerWorkspot'] if a is player else f['actorWorkspot']),
                GetMountedVehicle=lambda a:object() if (f['playerMount'] if a is player else f['actorMount']) else None,
                GetAllBlackboardDefs=lambda:defs,EnumInt=lambda n:n,gamePSMCombat=NS(OutOfCombat=2))
            bindings['GameInstance']=NS(GetWorkspotSystem=lambda g:bindings['workspots'],
                GetSceneSystem=lambda g:NS(GetScriptInterface=lambda:bindings['scenes']))
            context_refused=any(all(evaluate(c,receiver,bindings) for c in path) for path in context_paths)
            context_ready=False if context_refused else evaluate(returned(context),receiver,bindings)
            receiver.CommitmentJourneyReady=lambda *a:context_ready
            with self.subTest(changes=changes):
                refused=any(all(evaluate(c,receiver,bindings) for c in path) for path in paths)
                self.assertEqual(False if refused else evaluate(returned(body),receiver,bindings),expected)
        self.assertIn('let original = owner.Actor();',body)
        self.assertNotIn('m_talk',body)

    def test_wait_restore_and_other_native_owners_never_receive_commitment_exception(self):
        body=function_body(self.provider,'KeepsCommitmentActor')
        rejection=guards_for(body,'return false;')[0][0]
        for changed in ({},{'m_borrowed':True},{'m_suspended':True},{'m_resumeRequested':True},
                        {'m_waitRestorePending':True},{'m_waitRestoreIssued':True},{'m_waitRestoreFailed':True},
                        {'m_waitAction':object()},{'story':True},{'scene':True},{'inScene':True},{'mount':True},
                        {'owns':False},{'mode':2},{'reserved':True}):
            f=dict(m_borrowed=False,m_suspended=False,m_resumeRequested=False,m_waitRestorePending=False,
                   m_waitRestoreIssued=False,m_waitRestoreFailed=False,m_waitAction=None,story=False,scene=False,
                   inScene=False,mount=False,owns=True,mode=1,journey=True,reserved=False)
            f.update(changed)
            receiver=NS(**{k:v for k,v in f.items() if k.startswith('m_')},Enabled=lambda:True,Mode=lambda:f['mode'],
                Owns=lambda id:f['owns'],StoryPending=lambda:f['story'],ScenePending=lambda:f['scene'],
                InScene=lambda a:f['inScene'],MountBusy=lambda a:f['mount'],GetGameInstance=lambda:'game')
            bindings=dict(actor=Actor(101),player=Actor(1),NPCPuppet=NS(IsInCombat=lambda a:a.combat),
                ScriptedPuppet=NS(IsDefeated=lambda a:False),GetMountedVehicle=lambda a:None,
                PHEActivities=NS(Get=lambda g:NS(ReservesNativeActor=lambda:f['reserved'])),
                GameInstance=NS(GetWorkspotSystem=lambda g:NS(IsActorInWorkspot=lambda a:False)))
            with self.subTest(changed=changed):self.assertEqual(evaluate(rejection,receiver,bindings),bool(changed))
        self.assertNotIn('m_yielded',body,'a former proximity-only yield may recover on the original free actor')
        self.assertIn('OnlyIdleCampResidentNear',body)

    def test_suspended_original_registration_keeps_native_anchor_guards_and_timed_identity_receipt(self):
        resume=function_body(self.provider,'ResumesCommitmentActor')
        for changed in ({},{'mode':2},{'suspended':False},{'requested':True},{'borrowed':True},
                        {'waiting':True},{'issued':True},{'failed':True},{'action':object()},
                        {'scene':True},{'story':True},{'voice':True},{'reserved':True},{'journey':False},{'resident':False}):
            f=dict(mode=1,suspended=True,requested=False,borrowed=False,waiting=False,issued=False,failed=False,
                   action=None,scene=False,story=False,voice=False,reserved=False,journey=True,resident=True)
            f.update(changed)
            receiver=NS(Enabled=lambda:True,Mode=lambda:f['mode'],m_suspended=f['suspended'],m_resumeRequested=f['requested'],
                m_borrowed=f['borrowed'],m_waitRestorePending=f['waiting'],m_waitRestoreIssued=f['issued'],
                m_waitRestoreFailed=f['failed'],m_waitAction=f['action'],ScenePending=lambda:f['scene'],
                StoryPending=lambda:f['story'],GetGameInstance=lambda:'game',ResidentRadius=lambda:80,
                OnlyIdleCampResidentNear=lambda *a:f['resident'])
            bindings=dict(player=Actor(1),PHEVoice=NS(Get=lambda g:NS(IsBusy=lambda:f['voice'])),
                PHEActivities=NS(Get=lambda g:NS(ReservesNativeActor=lambda:f['reserved'])),
                PHEEpilogue=NS(Get=lambda g:NS(CommitmentJourneyReady=lambda p:f['journey'])))
            with self.subTest(changed=changed):self.assertEqual(evaluate(returned(resume),receiver,bindings),not bool(changed))
        receipt=function_body(self.provider,'IsCommitmentReturnActor')
        actor=Actor(101)
        for same,id,current,now,expected in [(True,101,101,44.9,True),(True,101,101,45,True),
                                             (True,101,101,45.01,False),(False,101,101,20,False),
                                             (True,0,101,20,False),(True,202,101,20,False),(True,101,202,20,False)]:
            receiver=NS(m_commitmentResumeID=id,m_id=current,m_commitmentResumeDeadline=45,Now=lambda:now)
            bindings=dict(actor=actor,original=actor if same else Actor(101),EntityID=NS(IsDefined=lambda id:id!=0))
            self.assertEqual(evaluate(returned(receipt),receiver,bindings),expected)
        process=function_body(self.provider,'ProcessSuspension')
        pending=process[process.index('// A delayed/refused native enable'):process.index('    if this.m_resumeRequested {')]
        revoke=guards_for(pending,'this.ClearCommitmentReturn();')[0][0]
        for changed in ({},{'now':45.01},{'id':202},{'mode':2},{'borrowed':True},{'waiting':True},
                        {'scene':True},{'story':True},{'voice':True},{'reserved':True},{'journey':False},{'resident':False}):
            f=dict(now=44,id=101,mode=1,borrowed=False,waiting=False,scene=False,story=False,voice=False,reserved=False,journey=True,resident=True)
            f.update(changed)
            receiver=NS(m_commitmentResumeID=f['id'],m_suspendedID=101,m_commitmentResumeDeadline=45,
                Now=lambda:f['now'],Mode=lambda:f['mode'],m_borrowed=f['borrowed'],m_waitRestorePending=f['waiting'],
                m_waitRestoreIssued=False,m_waitRestoreFailed=False,m_waitAction=None,ScenePending=lambda:f['scene'],
                StoryPending=lambda:f['story'],GetGameInstance=lambda:'game',ResidentRadius=lambda:80,
                OnlyIdleCampResidentNear=lambda *a:f['resident'])
            bindings=dict(player=Actor(1),EntityID=NS(IsDefined=lambda id:id!=0),
                PHEVoice=NS(Get=lambda g:NS(IsBusy=lambda:f['voice'])),
                PHEActivities=NS(Get=lambda g:NS(ReservesNativeActor=lambda:f['reserved'])),
                PHEEpilogue=NS(Get=lambda g:NS(CommitmentJourneyReady=lambda p:f['journey'])))
            with self.subTest(pending=changed):self.assertEqual(evaluate(revoke,receiver,bindings),bool(changed))
        reserve=process.index('let commitment = this.ResumesCommitmentActor(player);')
        for proof in ('ArraySize(ids) != 1','NotEquals(ids[0], this.m_suspendedID)','!entities.IsManaged(this.m_suspendedID)',
                      'entities.IsSpawned(this.m_suspendedID)','entities.IsSpawning(this.m_suspendedID)',
                      'IsEntityInScene(this.m_suspendedID)'):
            self.assertLess(process.index(proof),reserve)
        self.assertLess(process.index('!this.BehindCamera(this.m_nativeAnchor)'),process.index('entities.EnableEntity(this.m_suspendedID)'))
        self.assertIn('this.m_commitmentResumeID = this.m_suspendedID;',process)
        self.assertIn('this.m_commitmentResumeDeadline = this.Now() + 45.0;',process)
        self.assertLess(process.index('this.Now() > this.m_commitmentResumeDeadline'),
                        process.index('if !IsDefined(actor) || entities.IsSpawning(this.m_suspendedID)'))
        self.assertIn('normal asynchronous recovery pending',process)
        self.assertIn('NotEquals(this.m_nativeAnchorID, this.m_suspendedID)',process)
        self.assertNotRegex(process,r'CreateEntity|Teleport|spec.position|SetWorldPosition')
        keeper=function_body(self.provider,'KeepsCommitmentActor')
        self.assertIn('if near { this.ClearCommitmentReturn(); }',keeper)
        self.assertIn('this.IsCommitmentReturnActor(actor) && epilogue.CommitmentJourneyReady(player)',keeper)
        self.assertIn('this.ClearCommitmentReturn();',function_body(self.provider,'OnPlayerDetach'))

    def test_only_the_exact_distant_idle_native_camp_resident_is_excepted(self):
        body=function_body(self.provider,'OnlyIdleCampResidentNear')
        loop=block_after(body,'for other in nearby')
        rejections=guards_for(loop,'return false;')
        observed=guards_for(loop,'foundResident = true;')[0]
        resident=Actor(91);player=Actor(1);receiver=NS(m_id=101)
        for actors,expected in [([],False),([Actor(101)],False),([resident],True),([resident,Actor(101)],True),
                                ([resident,Actor(92)],False),([Actor(91)],False),([None],False),
                                ([Actor(91,attached=False)],False)]:
            found=False;rejected=False
            for other in actors:
                bindings=dict(other=other,resident=resident,position=player.position,
                              otherPosition=other.position if other else None,AbsF=abs)
                if any(all(evaluate(c,receiver,bindings) for c in path) for path in rejections):rejected=True;break
                if all(evaluate(c,receiver,bindings) for c in observed):found=True
            self.assertEqual(False if rejected else evaluate(returned(body),bindings={'foundResident':found}),expected)
        self.assertIn('!PHEPartner.NativeCampReunionReady(game)',body)
        self.assertIn('Vector4.Distance(position, residentPosition) <= 12.0',body)
        self.assertIn('PHETowerArrival.CampAreaRadius()',body)

    def test_distant_reservation_never_overrides_close_actor_dialogue_or_other_busy_priority(self):
        body=function_body(self.provider,'YieldToActivity')
        condition=binding_expression(body,'foreign')
        for commitment,gathering,close,dialogue,expected in [
                (False,False,False,False,True), (True,False,False,False,False),
                (True,False,True,False,True), (True,False,False,True,True),
                (False,True,False,False,False), (False,True,True,False,True),
                (False,True,False,True,True)]:
            receiver=NS(ForeignPanamNear=lambda p,r:close if r<=12 else True,ResidentRadius=lambda:80,
                        ForeignPanamDialogueNear=lambda *a:dialogue)
            self.assertEqual(evaluate(condition,receiver,{'player':Actor(1),'conversation':False,'commitment':commitment,'gathering':gathering}),expected)
        busy=binding_expression(body,'busy')
        self.assertNotIn('commitment',busy,'phone, date, story and scene priority remain independent')
        for method in ('Spawn','NativeCampReturnBlocked','FinishNativeCampReturn'):
            self.assertNotIn('KeepsCommitmentActor',function_body(self.provider,method))
        for source,method in ((self.provider,'KeepsCommitmentActor'),(self.provider,'OnlyIdleCampResidentNear'),
                              (self.epilogue,'ReservesCommitmentJourney')):
            self.assertNotRegex(function_body(source,method),r'SetFact|Teleport|SetWorldPosition|CreateEntity|DeleteEntity|DisableEntity|EnableEntity')

if __name__=='__main__':unittest.main()
