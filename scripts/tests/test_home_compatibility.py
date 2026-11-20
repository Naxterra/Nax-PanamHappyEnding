"""Guard-level H10 and conversation reservation checks, not native scene tests.

Read actual Redscript predicates with explicit mocked native state. Native
unique-name resolution, simultaneous scene arbitration and clothing/movement
remain engine acceptance checks; no game or foreign state is altered here.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import binding_expression, evaluate, function_body, guards_for

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'


def source(name):
    return (DEPOT / name).read_text(encoding='utf-8-sig')


def expression(body):
    return re.findall(r'\breturn\s+([^;]+);', body)[-1]


class Actor:
    def __init__(self, id, *, z=123.0, combat=False, dead=False, attached=True, record='Character.invisible_npc'):
        self.id, self.z, self.combat, self.dead, self.attached = id, z, combat, dead, attached
        self.record = record
    def GetEntityID(self): return self.id
    def GetWorldPosition(self): return NS(Z=self.z)
    def IsAttached(self): return self.attached
    def IsDead(self): return self.dead
    def IsInCombat(self): return self.combat
    def GetRecordID(self): return self.record


class HomeCompatibilityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.companion = source('PHECompanion.reds')
        cls.provider = source('PHEStandaloneCompanion.reds')
        cls.voice = source('PHEVoice.reds')
        cls.presenter = source('PHEPartnerPresentation.reds')
        cls.partner = source('PHEPartner.reds')

    def test_home_membership_reads_exact_native_room_without_district_or_foreign_writes(self):
        area = source('PHEHomeArea.reds')
        activity = function_body(source('PHEActivities.reds'), 'AtHome')
        self.assertIn('room.Contains(player)', activity)
        self.assertNotIn('GetCurrentDistrict', activity)
        room = function_body(area, 'ReadRoom')
        self.assertIn('this.m_token.IsLoaded()', room)
        self.assertIn('setup.GetGlobalNodeID()', room)
        self.assertIn('matches != 1', room)
        contains = function_body(area, 'Contains')
        self.assertIn('this.RoomBoundary(player, points, height)', contains)
        self.assertIn('PHEHomeArea.ContainsPolygon(player.GetWorldPosition(), points, height)', contains)
        check = function_body(area, 'RoomBoundary')
        self.assertIn('CreateNodeRef("#mq000_tr_vs_apartment")', check)
        self.assertIn('GameInstance.GetNodeTransform(player.GetGame(), reference, transform)', check)
        self.assertIn('this.m_outline.points', check)
        self.assertIn('this.m_outline.height * scale.Z', check)
        for mutation in ('SetFact(', 'SetFactStr(', 'SetTransform(', 'SetPosition(',
                         'SetScale(', 'StopScene(', 'Teleport(', 'EnableEntity(', 'DisableEntity('):
            self.assertNotIn(mutation, area)

    def test_home_room_rejects_missing_instance_loading_and_invalid_geometry(self):
        body = function_body(source('PHEHomeArea.reds'), 'RoomBoundary')
        guards = [path[0] for path in guards_for(body, 'return false;')]
        for changes, rejected in [({}, False), ({'attached':False}, True),
                ({'transform':False}, True), ({'resource':False}, True),
                ({'tilt':.01}, True), ({'up':-.999}, True),
                ({'scale':0.0}, True), ({'scale':-1.0}, True),
                ({'count':2}, True), ({'count':65}, True)]:
            f=dict(attached=True,transform=True,resource=True,tilt=0.0,up=1.0,scale=1.0,count=6)
            f.update(changes)
            player=NS(IsAttached=lambda:f['attached'],GetGame=lambda:'game',GetEntityID=lambda:1)
            receiver=NS(ReadRoom=lambda ref:f['resource'])
            bindings=dict(player=player,reference='room',transform=object(),count=f['count'],
                          up=NS(X=f['tilt'],Y=0.0,Z=f['up']),
                          scale=NS(X=f['scale'],Y=f['scale'],Z=f['scale']),AbsF=abs,
                          GameInstance=NS(GetNodeTransform=lambda *a:f['transform']))
            with self.subTest(changes=changes):
                self.assertEqual(any(evaluate(g,receiver,bindings) for g in guards),rejected)

    def home_context(self, **changes):
        flags = dict(home=True, standalone=True, compatibility=True, dead=False,
                     combat=False, mounted=False, menu=False, bd=False, external='',
                     ending='', tier=2, board=True, phone=True, phone_active=False, allow_native_call=False,
                     ui_board=True, bd_board=True, player_scene=True, player_dialogue=False,
                     player_workspot=False, intro=0, sit=0, holo=0, johnny=True,
                     johnny_dead=False, johnny_combat=False, johnny_scene=True,
                     johnny_dialogue=False, johnny_workspot=True, johnny_mounted=False,
                     distance=5.0, height=0.0, count=2, flying=0, loading=0)
        flags.update(changes)
        player = Actor(1, combat=flags['combat'], dead=flags['dead'])
        johnny = Actor(1001, z=123.0 + flags['height'], combat=flags['johnny_combat'], dead=flags['johnny_dead'])
        johnny = johnny if flags['johnny'] else None
        owner = NS(UsesStandalone=lambda:flags['standalone'], NativeEndingReason=lambda:flags['ending'])
        receiver = NS(InMenu=lambda:flags['menu'], InBraindance=lambda:flags['bd'],
                      ExternalModActivityReason=lambda:flags['external'])
        scenes = NS(IsEntityInScene=lambda id:flags['player_scene'] if id==1 else flags['johnny_scene'],
                    IsEntityInDialogue=lambda id:flags['player_dialogue'] if id==1 else flags['johnny_dialogue'])
        workspots = NS(IsActorInWorkspot=lambda a:flags['player_workspot'] if a is player else flags['johnny_workspot'])
        board = NS(GetInt=lambda field:flags['tier']) if flags['board'] else None
        defs = NS(PlayerStateMachine=NS(SceneTier='tier'), UI_System='ui', Braindance='bd')
        bindings = dict(player=player, game='game', owner=owner, board=board, scenes=scenes,
                        workspots=workspots, position=player.GetWorldPosition(), johnny=johnny,
                        johnnyPosition=johnny.GetWorldPosition() if johnny else None,
                        q=NS(GetFact=lambda key:dict(johnny_default_first_time_intro_active=flags['intro'],
                             johnny_default_sit_active=flags['sit'], holo_setup_started=flags['holo'],
                             av_toy_flying=flags['flying'], av_toy_loading=flags['loading'])[key]),
                        phone=NS(IsPhoneCallActive=lambda:flags['phone_active']) if flags['phone'] else None,
                        allowNativeCall=flags['allow_native_call'],
                        blackboards=NS(Get=lambda key:object() if flags[key+'_board'] else None),
                        nearby=[object()]*flags['count'], PHEActivities=NS(AtHome=lambda p:flags['home']),
                        PHEConfig=NS(Get=lambda g:NS(activityCompatibility=flags['compatibility'])),
                        GetMountedVehicle=lambda a:object() if flags['mounted'] and a is player or flags['johnny_mounted'] and a is johnny else None,
                        GetAllBlackboardDefs=lambda:defs, Vector4=NS(Distance=lambda *a:flags['distance']),
                        NPCPuppet=NS(IsInCombat=lambda a:a.combat), ScriptedPuppet=NS(IsDefeated=lambda a:False),
                        AbsF=abs, StrLen=len, ArraySize=len)
        return receiver, bindings

    def test_home_exception_rejects_unknown_or_active_native_context(self):
        body = function_body(self.companion, 'HomeAmbientGameplay').split('for actor in nearby {')[0]
        rejections = [c for path in guards_for(body, 'return false;') for c in path]
        cases = [({}, False), ({'home':False}, True), ({'standalone':False}, True),
                 ({'compatibility':False}, True), ({'dead':True}, True), ({'combat':True}, True),
                 ({'mounted':True}, True), ({'menu':True}, True), ({'bd':True}, True),
                 ({'external':'phone'}, True), ({'ending':'ending'}, True), ({'tier':1}, True),
                 ({'tier':3}, True), ({'board':False}, True), ({'phone':False}, True),
                 ({'phone_active':True}, True), ({'phone_active':True,'allow_native_call':True}, False),
                 ({'phone_active':True,'allow_native_call':True,'external':'another Panam date is active'}, True),
                 ({'phone_active':True,'allow_native_call':True,'player_dialogue':True}, True),
                 ({'ui_board':False}, True), ({'bd_board':False}, True),
                 ({'player_scene':False}, True), ({'player_dialogue':True}, True),
                 ({'player_workspot':True}, True), ({'intro':1}, True), ({'sit':1}, True), ({'holo':1}, True),
                 ({'flying':1}, True), ({'loading':99}, True), ({'flying':-1}, True), ({'loading':-1}, True),
                 ({'johnny':False}, True), ({'johnny_combat':True}, True),
                 ({'johnny_scene':False}, True), ({'johnny_dialogue':True}, True),
                 ({'johnny_workspot':False}, True), ({'johnny_mounted':True}, True),
                 ({'distance':20.01}, True), ({'height':2.01}, True),
                 ({'count':0}, True), ({'count':65}, True)]
        for changes, refused in cases:
            with self.subTest(changes=changes):
                receiver, bindings = self.home_context(**changes)
                self.assertEqual(any(evaluate(c, receiver, bindings) for c in rejections), refused)

    def test_exact_default_actor_identity_is_required_before_exception(self):
        resolver = function_body(self.companion, 'NativeHomeJohnny')
        self.assertIn('reference.dynamicEntityUniqueName = n"a_johnny_default_Johnny";', resolver)
        self.assertIn('GetFixedEntityIdsFromEntityReference(reference,', resolver)
        self.assertIn('ArraySize(ids) != 1', resolver)
        self.assertIn('actor.GetRecordID() != t"Character.Silverhand"', resolver)
        self.assertNotRegex(resolver, r'\b\d{4,}')  # Runtime ownership cannot use a fixed example ID.
        body = function_body(self.companion, 'HomeAmbientGameplay')
        self.assertIn('return observedJohnny;', body)
        self.assertIn('if !IsDefined(actor) || !actor.IsAttached() { return false; }', body)
        self.assertLess(body.index('if !IsDefined(johnny)'), body.index('let johnnyPosition = johnny.GetWorldPosition();'))
        self.assertNotRegex(body, r'\)\.[XYZW]\b')

    def test_home_foreign_scene_and_dialogue_are_rejected_without_own_lease(self):
        body = function_body(self.companion, 'HomeAmbientGameplay')
        own_guard = re.search(r'else if\s+([^\{]+)\{', body)[1]
        foreign_guard = re.search(r'if\s+(scenes.IsEntityInDialogue\(id\)[^{]+)\{ return false;', body)[1]
        for owned, sleigh, dialogue, scene, combat, rejected in [
                (False, False, False, False, False, False), (False, False, True, False, False, True),
                (False, False, False, True, False, True), (False, False, False, False, True, True),
                (True, False, True, True, False, False), (False, True, False, True, False, False)]:
            actor=Actor(7, combat=combat)
            bindings=dict(game='game', actor=actor, id=7,
                          PHEPartnerPresentation=NS(Get=lambda g:NS(OwnsHomePerformance=lambda a:owned)),
                          scenes=NS(IsEntityInDialogue=lambda id:dialogue, IsEntityInScene=lambda id:scene),
                          NPCPuppet=NS(IsInCombat=lambda a:a.combat))
            receiver=NS(IdleHomeSleigh=lambda a:sleigh)
            self.assertEqual(evaluate(own_guard, receiver, bindings) and evaluate(foreign_guard, bindings=bindings), rejected)

    def test_sleigh_exception_requires_exact_loaded_identity_and_idle_state(self):
        body=function_body(self.companion, 'IdleHomeSleigh')
        self.assertIn('reference.dynamicEntityUniqueName = n"invis_sleigh_h10";', body)
        self.assertIn('GetFixedEntityIdsFromEntityReference(reference, game, ids)', body)
        self.assertNotRegex(body, r'\b\d{4,}')
        guards=[c for path in guards_for(body, 'return false;') for c in path]
        for changes, rejected in [({}, False), ({'record':'Character.Panam'}, True),
                ({'attached':False}, True), ({'dead':True}, True), ({'combat':True}, True),
                ({'defeated':True}, True), ({'mounted':True}, True), ({'dialogue':True}, True),
                ({'workspot':True}, True), ({'scene':False}, True), ({'flying':1}, True),
                ({'loading':99}, True), ({'loading':-1}, True), ({'id':8}, True),
                ({'ids':[]}, True), ({'ids':[7,8]}, True), ({'quests':False}, True), ({'scenes':False}, True),
                ({'workspots':False}, True)]:
            f=dict(record='Character.invisible_npc',attached=True,dead=False,combat=False,
                   defeated=False,mounted=False,dialogue=False,workspot=False,scene=True,
                   flying=0,loading=0,id=7,ids=[7],quests=True,scenes=True,workspots=True)
            f.update(changes); actor=Actor(f['id'],record=f['record'],attached=f['attached'],dead=f['dead'],combat=f['combat'])
            bindings=dict(actor=actor, game='game', ids=f['ids'], ArraySize=len,
                          q=NS(GetFact=lambda key:f['flying'] if key=='av_toy_flying' else f['loading']) if f['quests'] else None,
                          scenes=NS(IsEntityInScene=lambda id:f['scene'],IsEntityInDialogue=lambda id:f['dialogue']) if f['scenes'] else None,
                          workspots=NS(IsActorInWorkspot=lambda a:f['workspot']) if f['workspots'] else None,
                          GetMountedVehicle=lambda a:object() if f['mounted'] else None,
                          ScriptedPuppet=NS(IsDefeated=lambda a:f['defeated']),NPCPuppet=NS(IsInCombat=lambda a:a.combat))
            with self.subTest(changes=changes):
                self.assertEqual(any(evaluate(c, bindings=bindings) for c in guards), rejected)
        actor=Actor(7)
        for original, expected in [(actor,True),(Actor(7),False),(None,False)]:
            self.assertEqual(evaluate(expression(body),bindings=dict(original=original,actor=actor)),expected)

    def test_performance_ownership_needs_actual_lease_and_original_reference(self):
        body = function_body(self.presenter, 'OwnsHomePerformance')
        for changes, expected in [({}, True), ({'phase':0}, False), ({'phase':4}, False),
                                  ({'recover':True}, False), ({'handle':False}, False),
                                  ({'same':False}, False), ({'tagged':False}, False), ({'lease':False}, False)]:
            flags=dict(phase=2, recover=False, handle=True, same=True, tagged=True, lease=True)
            flags.update(changes);actor=Actor(101)
            receiver=NS(m_phase=flags['phase'], m_recover=flags['recover'], m_id=101,
                        m_handle=object() if flags['handle'] else None, GetGameInstance=lambda:'game')
            bindings=dict(actor=actor, original=actor if flags['same'] else Actor(101),
                          GameInstance=NS(GetDynamicEntitySystem=lambda:NS(IsTagged=lambda *a:flags['tagged'])),
                          PHEStandaloneCompanion=NS(Get=lambda g:NS(HasLease=lambda *a:flags['lease'])))
            self.assertEqual(evaluate(expression(body), receiver, bindings), expected)
        lease = function_body(self.provider, 'HasLease')
        self.assertIn('Equals(actor, original)', lease)
        self.assertIn('Equals(owner, this.m_borrowOwner)', lease)

    def test_spawn_speech_start_and_steps_share_the_same_home_gate(self):
        self.assertIn('HomeAmbientGameplay(player)', function_body(self.provider, 'Free'))
        self.assertIn('HomeAmbientGameplay(player, true)', function_body(self.provider, 'YieldToActivity'))
        self.assertIn('HomeAmbientGameplay(player)', function_body(self.voice, 'WantsAmbientPresentation'))
        self.assertIn('HomeAmbientGameplay(player)', function_body(self.presenter, 'Safe'))
        self.assertIn('this.Safe(player, this.m_actor)', function_body(self.presenter, 'Step'))
        self.assertIn('QuietReason(player, this.m_request)', function_body(self.presenter, 'Step'))
        self.assertIn('this.CancelIfPlaybackBlocked(request)', function_body(self.voice, 'CheckPlayback'))
        self.assertIn('QuietReason(player, this.m_request)', function_body(self.voice, 'PlaybackBlockReason'))
        self.assertIn('HomeAmbientGameplay(player)', function_body(self.partner, 'OutOfCombat'))
        affection=source('PHEAffection.reds')
        self.assertNotIn('HomeAmbientGameplay', affection)

    def test_tier2_stealth_requires_positive_home_proof_at_each_gate(self):
        for tier, combat, home, expected in [(1,2,False,True),(2,3,False,False),(2,3,True,True),(3,3,False,False)]:
            state=NS(GetInt=lambda field:tier if field=='tier' else combat)
            defs=NS(PlayerStateMachine=NS(SceneTier='tier',Combat='combat'))
            companion=NS(HomeAmbientGameplay=lambda p:home,QuietReason=lambda *a:'')
            receiver=NS(GetGameInstance=lambda:'game')
            bindings=dict(board=state,state=state,home=home,player=Actor(1),actor=Actor(101),reservation=None,
                          GetAllBlackboardDefs=lambda:defs,EnumInt=lambda value:value,
                          gamePSMCombat=NS(OutOfCombat=2),StrLen=len,
                          PHECompanion=NS(Get=lambda g:companion),
                          GameInstance=NS(GetWorkspotSystem=lambda g:NS(IsActorInWorkspot=lambda a:False)),
                          VehicleComponent=NS(IsMountedToVehicle=lambda *a:False))
            for filename,method in [(self.provider,'Free'),(self.presenter,'Safe')]:
                with self.subTest(tier=tier,combat=combat,home=home,method=method):
                    self.assertEqual(evaluate(expression(function_body(filename,method)),receiver,bindings),expected)
            self.assertEqual(evaluate(expression(function_body(self.voice,'WantsAmbientPresentation')),receiver,bindings),expected)
            self.assertEqual(evaluate(expression(function_body(self.partner,'OutOfCombat')),receiver,bindings),expected)

    def home_life_free(self, **changes):
        flags = dict(player=True, dead=False, combat=False, partner=True,
                     board=True, tier=1, home=False, quiet='')
        flags.update(changes)
        player = NS(IsDead=lambda:flags['dead'], IsInCombat=lambda:flags['combat']) if flags['player'] else None
        board = NS(GetInt=lambda field:flags['tier']) if flags['board'] else None
        if player:
            player.GetPlayerStateMachineBlackboard = lambda:board
        companion = NS(HomeAmbientGameplay=lambda p:flags['home'], QuietReason=lambda p:flags['quiet'])
        receiver = NS(GetGameInstance=lambda:'game')
        bindings = dict(player=player, board=board, companion=companion,
                        PHEPartner=NS(IsPartner=lambda game:flags['partner']), StrLen=len,
                        GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier')))
        body = function_body(source('PHEHomeLife.reds'), 'Free')
        for path in guards_for(body, 'return false;'):
            if all(evaluate(guard, receiver, bindings) for guard in path):
                return False
        return evaluate(expression(body), receiver, bindings)

    def test_home_supplies_accept_only_proven_idle_home_or_normal_gameplay(self):
        # Ordinary H10 is tier2; a generic tier2/native scene is not enough.
        for changes, expected in [({}, True), ({'tier':2}, False),
                ({'tier':2, 'home':True}, True), ({'tier':3}, False),
                ({'tier':0}, False), ({'board':False}, False),
                ({'player':False}, False), ({'dead':True}, False),
                ({'combat':True}, False), ({'partner':False}, False),
                ({'tier':2, 'home':True, 'quiet':'native Panam visit'}, False),
                ({'quiet':'phone call'}, False)]:
            with self.subTest(changes=changes):
                self.assertEqual(self.home_life_free(**changes), expected)

    def test_home_supply_exception_preserves_provider_and_delivery_receipt_guards(self):
        life = source('PHEHomeLife.reds')
        ready = function_body(life, 'DeliveryReady')
        for guard in ('ProvidersFresh()', '!this.m_giftProvider', 'config.apartmentGifts',
                      'config.gifts', 'config.partnerTexts', 'this.Free(player)',
                      '!PHERelationship.Get', 'stash.IsPlayerStash()'):
            self.assertIn(guard, ready)
        grant = function_body(life, 'OnStashOpened')
        self.assertLess(grant.index('data.storageObject.GetEntityID()'), grant.index('.GiveItem('))
        self.assertLess(grant.index('.GiveItem('), grant.index('this.m_gifts += 1'))
        free = function_body(life, 'Free')
        for mutation in ('SetFact(', 'SetCurrentRole(', 'StopScene(', 'GiveItem('):
            self.assertNotIn(mutation, free)

    def test_home_checks_do_not_release_or_change_foreign_state(self):
        for method in ('NativeHomeJohnny','IdleHomeSleigh','HomeAmbientGameplay'):
            body=function_body(self.companion,method)
            for mutation in ('SetFact(', 'SetFactStr(', 'StopWorkspot(', 'StopScene(',
                             'SetCurrentRole(', 'EnableEntity(', 'DisableEntity(', 'DeleteEntity('):
                self.assertNotIn(mutation,body)

    def test_conversation_plan_reserves_original_speaker_across_line_gap(self):
        body=function_body(self.partner, 'ReservesConversationActor')
        for changes, expected in [({}, True), ({'lines':[]}, False), ({'same':False}, False),
                                  ({'attached':False}, False), ({'dead':True}, False),
                                  ({'combat':True}, False), ({'distance':10.1}, False), ({'kind':''}, False)]:
            flags=dict(lines=['remaining'],same=True,attached=True,dead=False,combat=False,distance=6.0,kind='morning')
            flags.update(changes);actor=Actor(101,attached=flags['attached'],dead=flags['dead'],combat=flags['combat'])
            receiver=NS(IsTalking=lambda:len(flags['lines'])>0,m_talkKind=flags['kind'])
            bindings=dict(actor=actor,original=actor if flags['same'] else Actor(101),player=Actor(1),
                          IsNameValid=bool,ScriptedPuppet=NS(IsDefeated=lambda a:False),
                          NPCPuppet=NS(IsInCombat=lambda a:a.combat),Vector4=NS(Distance=lambda *a:flags['distance']))
            self.assertEqual(evaluate(expression(body),receiver,bindings),expected)
        self.assertNotIn('m_lineStarted', body)

    def test_resident_only_yield_cannot_steal_reserved_actor_but_dialogue_can(self):
        body=function_body(self.provider, 'YieldToActivity')
        foreign=binding_expression(body,'foreign')
        for nearby, close, conversation, dialogue, expected in [
                (False,False,False,False,False), (True,False,False,False,True),
                (True,False,True,False,False), (True,False,True,True,True),
                (True,True,True,False,True), (True,True,True,True,True)]:
            receiver=NS(ForeignPanamNear=lambda p,r:close if r<=12 else nearby,ResidentRadius=lambda:80.0,
                        ForeignPanamDialogueNear=lambda *a:dialogue)
            self.assertEqual(evaluate(foreign,receiver,dict(player=object(),conversation=conversation,commitment=False,gathering=False)),expected)
        busy=binding_expression(body,'busy')
        for story,reserved,external,tier,home,expected in [
                (False,False,'',1,False,False),(False,False,'',2,True,False),
                (False,False,'',2,False,True),(True,False,'',2,True,True),
                (False,True,'',2,True,True),(False,False,'another Panam date is active',2,True,True),
                (False,False,'',3,True,True)]:
            receiver=NS(StoryPending=lambda:story,GetGameInstance=lambda:'game')
            bindings=dict(reserved=reserved,player=Actor(1),board=NS(GetInt=lambda key:tier),
                          GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier')),
                          GameInstance=NS(GetSceneSystem=lambda g:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda id:True))),
                          PHECompanion=NS(Get=lambda g:NS(HomeAmbientGameplay=lambda p,allow_native_call:home,ExternalModActivityReason=lambda:external)),StrLen=len)
            self.assertEqual(evaluate(busy,receiver,bindings),expected)


if __name__=='__main__':
    unittest.main()
