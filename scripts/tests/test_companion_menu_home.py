"""Execute gaze-menu context guards without altering native interaction hubs."""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parent))
from redscript_guards import block_after, evaluate, function_body, guards_for, binding_expression
from test_shared_job_reactions import run

ROOT=Path(__file__).resolve().parents[2]
SOURCE=(ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHECompanionMenu.reds').read_text(encoding='utf-8-sig')
PARTNER=(ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEPartner.reds').read_text(encoding='utf-8-sig')


class HomeMenuTests(unittest.TestCase):
    def setUp(self):
        self.flags=NS(tier=2,combat=3,home=True,quiet='',gaze=101,scene=False,commitment=False,talking=False)
        self.actor=NS(GetEntityID=lambda:101,IsDead=lambda:False,GetWorldPosition=lambda:2)
        self.board=NS(GetInt=lambda key:self.flags.tier if key=='tier' else self.flags.combat)
        self.player=NS(GetEntityID=lambda:1,GetWorldPosition=lambda:0,GetPlayerStateMachineBlackboard=lambda:self.board)
        self.receiver=NS(GetGameInstance=lambda:'game')
        self.bindings=dict(player=self.player,
            GetPlayer=lambda game:self.player,
            PHEEpilogue=NS(Get=lambda game:NS(ReservesCommitmentControls=lambda player:self.flags.commitment)),
            PHEPartner=NS(Get=lambda game:NS(IsTalking=lambda:self.flags.talking)),
            PHEStandaloneCompanion=NS(Get=lambda game:NS(Actor=lambda:self.actor,Enabled=lambda:True,Mode=lambda:1)),
            PHEActivities=NS(Get=lambda game:NS(ReservesNativeActor=lambda:False)),
            PHECompanion=NS(Get=lambda game:NS(QuietReason=lambda player:self.flags.quiet,
                                              HomeAmbientGameplay=lambda player:self.flags.home)),
            Vector4=NS(Distance=lambda a,b:abs(a-b)),ScriptedPuppet=NS(IsDefeated=lambda actor:False),
            NPCPuppet=NS(IsInCombat=lambda actor:False),GetMountedVehicle=lambda actor:None,
            GetAllBlackboardDefs=lambda:NS(PlayerStateMachine=NS(SceneTier='tier',Combat='combat')),
            EnumInt=lambda v:v,gamePSMCombat=NS(OutOfCombat=2),StrLen=len,
            GameInstance=NS(GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda id:self.flags.scene)),
                GetTargetingSystem=lambda game:NS(GetLookAtObject=lambda *a:NS(GetEntityID=lambda:self.flags.gaze))))
        self.receiver.LookingAtCompanion=lambda:run(SOURCE,'LookingAtCompanion',self.receiver,self.bindings)

    def focused(self):return run(SOURCE,'Focused',self.receiver,self.bindings)
    def scene_ready(self):return run(SOURCE,'SceneControlsReady',self.receiver,self.bindings)

    def test_verified_home_opens_gaze_controls_and_matches_public_scene_context(self):
        self.assertTrue(self.focused());self.assertTrue(self.scene_ready())
        self.flags.tier=1;self.flags.combat=2;self.flags.home=False
        self.assertTrue(self.focused());self.assertTrue(self.scene_ready())

    def test_home_does_not_override_gaze_native_owners_calls_or_commitment(self):
        for key,value in [('home',False),('tier',3),('gaze',102),('scene',True),
                          ('quiet','native phone or dialogue'),('commitment',True),('talking',True)]:
            with self.subTest(key=key,value=value):
                self.setUp();setattr(self.flags,key,value);self.assertFalse(self.focused())

    def test_scene_context_requires_exact_home_proof_or_normal_free_gameplay(self):
        for tier,combat,home,expected in [(2,3,True,True),(2,2,False,False),(3,2,True,False),
                                          (0,2,True,False),(1,2,False,True),(1,3,True,False)]:
            self.flags.tier=tier;self.flags.combat=combat;self.flags.home=home
            self.assertEqual(self.scene_ready(),expected)

    def test_verified_home_keeps_supported_affection_private_and_home_controls(self):
        body=function_body(SOURCE,'Actions')
        bindings=dict(self.bindings,
            config=NS(sceneAffection=True,handHolding=True),
            PHERelationship=NS(Get=lambda game:NS(RefusesAffection=lambda:False)),
            activities=NS(Active=lambda:False,CanHome=lambda player:True,CanPrivate=lambda player:True,
                          CanConfirmPrivate=lambda:True))
        for home,expected in [(True,True),(False,False)]:
            self.flags.home=home;bindings['sceneGameplay']=self.scene_ready()
            for action in (3,4,5,6,14,15):
                paths=guards_for(body,'ArrayPush(actions, '+str(action)+');')
                self.assertEqual(any(all(evaluate(c,self.receiver,bindings) for c in path) for path in paths),expected)
        paths=guards_for(body,'ArrayPush(actions, 7);')
        self.assertTrue(any(all(evaluate(c,self.receiver,bindings) for c in path) for path in paths))
        self.assertEqual(binding_expression(body,'actions'),'[0, 1, 2]')
        # Every input dispatch rechecks current actions, not the prior visible row.
        handle=function_body(SOURCE,'Handle')
        self.assertLess(handle.index('let allowed = this.Actions();'),handle.index('provider.QueueAffection'))

    def test_expired_roadside_choice_is_reported_without_dispatching_another_action(self):
        changed=block_after(function_body(SOURCE,'Handle'),'if !ArrayContains(allowed, index)')
        source='func RejectStaleChoice() -> Bool {'+changed+'}'
        events=[]
        self.receiver.Hide=lambda:events.append('hide')
        bindings=dict(consumer=object(),
            ArrayClear=lambda values:values.clear(),
            PHEDeps=NS(Notify=lambda game,text:events.append(text)),
            ListenerActionConsumer=NS(Consume=lambda consumer:events.append('consume')),
            EngineTime=NS(ToFloat=float), GameInstance=NS(GetSimTime=lambda game: 100))
        self.receiver.m_actions=[21,22,23]
        self.receiver.FinishChoice=lambda consumer:run(SOURCE,'FinishChoice',self.receiver,dict(bindings,consumer=consumer))
        self.assertFalse(run(source,'RejectStaleChoice',self.receiver,dict(bindings,index=7)))
        self.assertEqual(events,[])
        self.assertTrue(run(source,'RejectStaleChoice',self.receiver,dict(bindings,index=22)))
        self.assertEqual(events,['That conversation is unavailable.','consume','hide'])
        self.assertEqual(self.receiver.m_reopenAt,101.0)

    def test_expiry_withdraws_the_page_until_actual_gaze_leaves(self):
        self.receiver.m_actions=[21,22,23]
        self.receiver.m_waitForLookAway=False
        self.receiver.m_replyPageSeen=False
        def ready(looking,waiting,actions):
            return run(SOURCE,'ChoicePageReady',self.receiver,dict(
                looking=looking,waiting=waiting,actions=actions,
                ArrayContains=lambda values,value:value in values))
        self.assertTrue(ready(True,True,[21,22,23]))
        # Native UI or unavailable voice may hide rows while the window remains
        # open. They must neither latch expiry nor substitute Follow.
        self.assertFalse(ready(True,True,[]))
        self.assertFalse(self.receiver.m_waitForLookAway)
        self.assertFalse(ready(True,True,[0,1,2,3]))
        self.assertFalse(self.receiver.m_waitForLookAway)
        self.assertTrue(ready(True,True,[21,22,23]))
        self.assertFalse(ready(True,True,[]))
        self.assertFalse(ready(True,False,[]))
        self.assertTrue(self.receiver.m_waitForLookAway)
        # Tick has withdrawn its rows. More time, ordinary actions or a native
        # interruption cannot rearm a choice while the same actor remains targeted.
        self.receiver.m_actions=[]
        self.assertFalse(ready(True,False,[]))
        self.assertFalse(ready(True,False,[0,1,2,3]))
        self.assertFalse(ready(False,False,[]))
        self.assertFalse(self.receiver.m_waitForLookAway)
        self.assertTrue(ready(True,False,[0,1,2,3]))
        self.assertTrue(ready(True,True,[26,27,28,0,1,2]))
        self.assertFalse(ready(True,True,[0,1,2]))
        self.assertFalse(ready(True,False,[0,1,2]))

    def test_late_apply_before_tick_is_consumed_without_follow_or_other_dispatch(self):
        self.receiver.m_shown=True
        self.receiver.m_waitForLookAway=False
        self.receiver.m_replyPageSeen=True
        self.receiver.m_actions=[21,22,23]
        self.receiver.m_index=0
        self.receiver.NativeFree=lambda:True
        self.receiver.Focused=lambda:True
        self.receiver.LookingAtCompanion=lambda:True
        self.receiver.Actions=lambda:[0,1,2,3]
        self.receiver.WaitingForReply=lambda:False
        self.receiver.Board=lambda:NS(GetInt=lambda key:99)
        events=[]
        self.receiver.Hide=lambda:events.append('hide')
        bindings=dict(action=object(),consumer=object(),
            ArrayContains=lambda values,value:value in values,ArrayClear=lambda values:values.clear(),
            ListenerAction=NS(GetType=lambda action:'pressed',GetName=lambda action:'ChoiceApply'),
            gameinputActionType=NS(BUTTON_PRESSED='pressed'),
            PHEPartner=NS(Get=lambda game:NS(WaitingForRoadsideChoice=lambda:False)),
            PHECompanionMenu=NS(HubID=lambda:99),
            GetAllBlackboardDefs=lambda:NS(UIInteractions=NS(ActiveChoiceHubID='hub')),
            PHEDeps=NS(Notify=lambda game,text:events.append(text)),
            ListenerActionConsumer=NS(Consume=lambda consumer:events.append('consume')),
            EngineTime=NS(ToFloat=float),GameInstance=NS(GetSimTime=lambda game:100))
        self.receiver.ChoicePageReady=lambda looking,waiting,actions:run(SOURCE,'ChoicePageReady',self.receiver,
            dict(bindings,looking=looking,waiting=waiting,actions=actions))
        self.receiver.FinishChoice=lambda consumer:run(SOURCE,'FinishChoice',self.receiver,dict(bindings,consumer=consumer))
        self.assertTrue(run(SOURCE,'Handle',self.receiver,bindings))
        self.assertEqual(events,['That conversation is unavailable.','consume','hide'])
        self.assertTrue(self.receiver.m_waitForLookAway)
        self.assertEqual(self.receiver.m_actions,[])
        for name in ('ChoiceScrollUp','ChoiceScrollDown'):
            with self.subTest(name=name):
                events.clear()
                self.receiver.m_actions=[21,22,23]
                self.receiver.m_replyPageSeen=True
                self.receiver.m_waitForLookAway=False
                self.receiver.m_reopenAt=0.0
                bindings['ListenerAction'].GetName=lambda action:name
                self.assertTrue(run(SOURCE,'Handle',self.receiver,bindings))
                self.assertEqual(events,['consume','hide'])
                self.assertTrue(self.receiver.m_waitForLookAway)
                self.assertEqual(self.receiver.m_reopenAt,0.0)
        # Apply during a brief interruption must retain the seen-page marker.
        # Otherwise expiry before the rows return could expose Follow again.
        events.clear()
        self.receiver.m_actions=[21,22,23]
        self.receiver.m_replyPageSeen=True
        self.receiver.m_waitForLookAway=False
        self.receiver.m_reopenAt=0.0
        bindings['ListenerAction'].GetName=lambda action:'ChoiceApply'
        self.receiver.WaitingForReply=lambda:True
        self.assertTrue(run(SOURCE,'Handle',self.receiver,bindings))
        self.assertEqual(events,['consume','hide'])
        self.assertTrue(self.receiver.m_replyPageSeen)
        self.assertFalse(self.receiver.m_waitForLookAway)
        self.assertEqual(self.receiver.m_reopenAt,0.0)
        self.assertFalse(self.receiver.ChoicePageReady(True,False,[]))
        self.assertTrue(self.receiver.m_waitForLookAway)
        # The tick path must check the old page before overwriting its identity.
        tick=function_body(SOURCE,'Tick')
        self.assertLess(tick.index('this.ChoicePageReady('),tick.index('this.m_actions = actions;'))
        handle=function_body(SOURCE,'Handle')
        self.assertLess(handle.index('this.ChoicePageReady('),handle.index('this.m_index = ('))

    def test_before_we_go_does_not_turn_an_expired_reply_into_follow(self):
        self.receiver.m_waitForLookAway = False
        self.receiver.m_replyPageSeen = False

        def ready(waiting, actions, looking=True):
            return run(SOURCE, 'ChoicePageReady', self.receiver, dict(
                looking=looking, waiting=waiting, actions=actions,
                ArrayContains=lambda values, value: value in values))

        self.assertTrue(ready(True, [24, 25]))
        self.assertFalse(ready(True, []))  # A foreign interaction briefly hides the options.
        self.assertTrue(ready(True, [24, 25]))
        self.assertFalse(ready(False, [0, 1, 2]))  # The choice expires while V is still looking.
        self.assertFalse(ready(False, [], looking=False))
        self.assertTrue(ready(False, [0, 1, 2]))

    def test_ordinary_menu_changes_do_not_require_an_extra_gaze(self):
        self.receiver.m_actions=[0,1,2,3,4,5]
        self.receiver.m_waitForLookAway=False
        self.receiver.m_replyPageSeen=False
        self.assertTrue(run(SOURCE,'ChoicePageReady',self.receiver,dict(
            looking=True,waiting=False,actions=[0,1,2],
            ArrayContains=lambda values,value:value in values)))

    def test_pending_job_keeps_the_same_commands_when_speech_is_temporarily_blocked(self):
        self.receiver.SceneControlsReady = lambda player: True
        partner = NS(WaitingForRoadsideChoice=lambda: False, WaitingForOweChoice=lambda: False,
                     HasJobReplyPage=lambda player: True, CanChooseJobReply=lambda player, actor: False)
        bindings = dict(GetPlayer=lambda game: object(), PHEConfig=NS(Get=lambda game: NS()),
                        PHEActivities=NS(Get=lambda game: NS(WaitingForBeforeWeGoChoice=lambda: False)),
                        PHEPartner=NS(Get=lambda game: partner),
                        PHEStandaloneCompanion=NS(Get=lambda game: NS(Actor=lambda: object())))
        self.assertEqual(run(SOURCE, 'Actions', self.receiver, bindings), [26, 27, 28, 0, 1, 2])
        partner.CanChooseJobReply = lambda player, actor: True
        self.assertEqual(run(SOURCE, 'Actions', self.receiver, bindings), [26, 27, 28, 0, 1, 2])

    def test_waiting_checks_the_deadline_before_the_partner_tick_clears_its_flag(self):
        state=NS(m_roadsideChoices=True,m_roadsideUntil=125.0,Now=lambda:125.0)
        self.assertTrue(run(PARTNER,'WaitingForRoadsideChoice',state,{}))
        state.Now=lambda:125.001
        self.assertFalse(run(PARTNER,'WaitingForRoadsideChoice',state,{}))
        state.Now=lambda:124.999
        self.assertTrue(run(PARTNER,'WaitingForRoadsideChoice',state,{}))
        state.m_roadsideChoices=False
        self.assertFalse(run(PARTNER,'WaitingForRoadsideChoice',state,{}))

    def test_foreign_native_hub_interaction_and_loot_keep_priority(self):
        body=function_body(SOURCE,'NativeFree')
        returned=re.findall(r'\breturn\s+([^;]+);',body)[-1]
        for active,hubs,button,loot,expected in [(-1,0,False,False,True),(99,0,False,False,True),
                                                (7,0,False,False,False),(-1,1,False,False,False),
                                                (-1,0,True,False,False),(-1,0,False,True,False)]:
            bindings=dict(active=active,bb=NS(GetInt=lambda key:active),data=NS(choiceHubs=[0]*hubs),
                          button=NS(active=button,choices=[0]),loot=NS(isActive=loot),
                          PHECompanionMenu=NS(HubID=lambda:99),ArraySize=len,
                          GetAllBlackboardDefs=lambda:NS(UIInteractions=NS(ActiveChoiceHubID='hub')))
            self.assertEqual(evaluate(returned,self.receiver,bindings),expected)


if __name__=='__main__':unittest.main()
