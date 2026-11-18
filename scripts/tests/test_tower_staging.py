"""Run the production staging coordinator's scalar control flow.

Native navigation, actor acquisition, and visual contact require game acceptance.
These checks prove that native command completion cannot itself grant the scene.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import math
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body
from test_shared_job_reactions import run
from test_tower_arrival_geometry import Vec

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHETowerStaging.reds').read_text(encoding='utf-8-sig')


def point(x=0, y=0, z=0):
    return NS(X=x, Y=y, Z=z)


def distance(a, b):
    return math.sqrt((a.X-b.X)**2 + (a.Y-b.Y)**2 + (a.Z-b.Z)**2)


class Stage:
    def __init__(self):
        self.m_armed = False
        self.m_actor = None
        self.m_entryBefore = self.m_completedBefore = self.m_failedBefore = 0
        self.m_playerOrigin = self.m_retryOrigin = point()
        self.m_retryBlocked = False
        self.m_stableTicks = 0
        self.m_position = point()
        self.m_yaw = 0
        self.m_closeInvalidSince = 0.0
        self.m_kissStepStarted = 0.0
        self.m_kissStepOrigin = point()
        self.m_kissStepFallback = False
        self.now=100.0
        self.m_entryWaitSince=0.0
        self.m_entryWaitNotified=False
        self.m_kissArmsPending=None
        self.m_kissArmChecksRemaining=0
        self.facts = dict(phe_tower_reunion_started=1, phe_tower_reunion_scene_done=0,
                          phe_tower_scene_entered_count=7, phe_epilogue_active=1,
                          phe_tower_stage_completed_count=3, phe_tower_stage_failed_count=2)
        self.actor_id = 101
        self.actor_present = self.attached = self.in_scene = self.config = self.in_camp = self.clear = True
        self.dead = self.combat = self.mounted = False
        self.external = self.ending = ''
        self.facing = True
        self.kiss_clear, self.step_clear = True, False
        self.player_position, self.actor_position, self.yaw = point(), point(0, 1.5), 0
        self.aborts, self.logs, self.hints, self.geometry_samples = [], 0, 0, 0
        self.actor = NS(GetEntityID=lambda:self.actor_id, GetWorldPosition=lambda:self.actor_position,
                        GetWorldOrientation=lambda:self.yaw, IsAttached=lambda:self.attached, IsDead=lambda:self.dead)
        self.player = NS(GetWorldPosition=lambda:self.player_position, IsAttached=lambda:True,
                         IsDead=lambda:self.dead, IsInCombat=lambda:self.combat)
        self.bindings = {
            'Vector4':NS(Distance=distance), 'AbsF':abs, 'StrLen':len, 'AngleNormalize180':lambda x:x,
            'Quaternion':NS(ToEulerAngles=lambda yaw:NS(Yaw=yaw)),
            'PHEPartner':NS(NativeCampPanam=lambda game:self.actor if self.actor_present else None),
            'PHEConfig':NS(Get=lambda game:NS(towerArrival=self.config)),
            'PHEStandaloneCompanion':NS(Get=lambda game:NS(NativeEndingReason=lambda:self.ending)),
            'PHECompanion':NS(Get=lambda game:NS(ExternalActivityReason=lambda:self.external)),
            'ScriptedPuppet':NS(IsDefeated=lambda actor:self.dead),
            'NPCPuppet':NS(IsInCombat=lambda actor:self.combat),
            'GetMountedVehicle':lambda actor:object() if self.mounted else None,
            'PHETowerArrival':NS(InCampArea=lambda player,actor:self.in_camp),
            'GameInstance':NS(GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda ident:self.in_scene)),GetSimTime=lambda g:self.now),
            'EngineTime':NS(ToFloat=lambda x:x),
            'ToString':str, 'FloatToStringPrec':lambda x,digits:f'{x:.{digits}f}',
            'PHEDeps':NS(Notify=lambda *a:setattr(self,'hints',self.hints+1)),
            'PHELog':NS(Info=lambda *a:setattr(self,'logs',self.logs+1)),
        }

    def GetGameInstance(self): return None
    def Fact(self, name): return self.facts.get(name, 0)
    def FacesPlayer(self, player, actor): return self.facing
    def SetFact(self, name, value): self.facts[name] = value
    def ArrivalGate(self):
        def geometry(player, actor):
            self.geometry_samples += 1
            return self.clear
        return NS(ConversationSpaceIsClear=geometry,
                  KissSpaceIsClear=lambda player, actor:self.kiss_clear,
                  KissStepIsClear=lambda player, actor:self.step_clear)
    def ApproachHint(self): self.hints += 1
    def ReadyLog(self): self.logs += 1
    def Abort(self, reason):
        self.aborts.append(reason)
        self.SetFact('phe_tower_stage_abort', 1)
        self.SetFact('phe_tower_stage_ready', 0)
        self.m_stableTicks = 0
    def Completed(self, actor): return self.run('Completed', actor=actor)
    def StageReceiptComplete(self): return self.run('StageReceiptComplete')
    def RestoreMissingKissArms(self, player): self.run('RestoreMissingKissArms', player=player)
    def CheckKissArmsAttachment(self, player): self.run('CheckKissArmsAttachment', player=player)
    def run(self, name, **bindings):
        return run(SOURCE, name, self, dict(self.bindings, **bindings))
    def arm(self): self.run('Arm', player=self.player, actor=self.actor)
    def check(self): self.run('Check', player=self.player)
    def enter(self): self.facts['phe_tower_scene_entered_count'] += 1
    def move_done(self): self.facts['phe_tower_stage_move_done'] = 1
    def complete(self): self.facts['phe_tower_stage_completed_count'] += 1


class KissArmsStage(Stage):
    def __init__(self):
        super().__init__()
        self.tier = 4
        self.player.IsReplacer = lambda: False
        self.player.GetEntityID = lambda: 1
        self.player.GetPlayerStateMachineBlackboard = lambda: NS(GetInt=lambda _: self.tier)
        self.occupied = set()
        self.pending = set()
        self.equip_pending = False
        self.arm_cyberware = ('cyberware', 1)
        self.saved_arm = ('holstered', 2)
        self.held = True
        self.attachments = []
        self.accept_attachment = False
        self.attached_item = None
        self.arm_messages = []

        def add_attachment(player, slot, item):
            self.attachments.append((slot, item))
            return self.accept_attachment

        transaction = NS(
            IsSlotEmpty=lambda player, slot: slot not in self.occupied,
            IsSlotSpawningAnyItem=lambda player, slot: slot in self.pending,
            GetItemInSlot=lambda player, slot: self.attached_item,
            HasItem=lambda player, item: self.held,
            AddItemToSlot=add_attachment,
        )
        equipment = NS(
            IsEquipPending=lambda: self.equip_pending,
            GetActiveItem=lambda area: self.arm_cyberware,
            GetItemInEquipSlot=lambda area, index: self.saved_arm if area == 'right' else ('fists', 0),
        )
        self.bindings['GameInstance'].GetTransactionSystem = lambda _: transaction
        self.bindings.update(
            EquipmentSystem=NS(GetData=lambda player: equipment),
            ItemID=NS(IsValid=lambda item: item is not None, GetTDBID=lambda item: item[0]),
            gamedataEquipmentArea=NS(ArmsCW='arms', BaseFists='fists', RightArm='right'),
            TweakDBInterface=NS(GetWeaponItemRecord=lambda item: NS(
                HolsteredItem=lambda: NS(GetID=lambda: self.representations[item]))),
            GetAllBlackboardDefs=lambda: NS(PlayerStateMachine=NS(SceneTier='tier')),
            PHELog=NS(Info=lambda game, category, message: self.arm_messages.append(message)),
        )
        self.representations = {'fists': 'plain', 'cyberware': 'holstered'}
        self.arm()
        self.enter()
        self.complete()


class TowerStagingTests(unittest.TestCase):
    def test_selected_tower_kiss_reattaches_the_exact_saved_item_once_even_if_refused(self):
        s = KissArmsStage()
        s.check()
        self.assertEqual(s.attachments, [])
        s.SetFact('phe_tower_kiss_arms_check', 1)
        s.check()
        s.check()
        self.assertEqual(s.attachments, [('AttachmentSlots.RightArm', s.saved_arm)])

    def test_kiss_arms_check_waits_for_an_empty_slot_and_never_replaces_other_gear(self):
        for field, value in (
            ('tier', 1), ('in_scene', False), ('actor_id', 102),
            ('occupied', {'AttachmentSlots.RightArm'}),
            ('pending', {'AttachmentSlots.RightArm'}),
            ('occupied', {'AttachmentSlots.WeaponLeft'}),
            ('pending', {'AttachmentSlots.WeaponRight'}),
            ('equip_pending', True), ('held', False), ('saved_arm', ('custom', 2)),
        ):
            with self.subTest(field=field, value=value):
                s = KissArmsStage()
                s.SetFact('phe_tower_kiss_arms_check', 1)
                setattr(s, field, value)
                s.check()
                self.assertEqual(s.attachments, [])

    def test_kiss_arms_check_accepts_existing_base_fists_and_clears_stale_request(self):
        s = KissArmsStage()
        s.arm_cyberware = None
        s.saved_arm = ('plain', 3)
        s.SetFact('phe_tower_kiss_arms_check', 1)
        s.run('OnRestored')
        s.check()
        self.assertEqual(s.attachments, [])
        s.SetFact('phe_tower_kiss_arms_check', 1)
        s.check()
        self.assertEqual(s.attachments, [('AttachmentSlots.RightArm', s.saved_arm)])

    def test_accepted_reattachment_is_observed_after_spawn_and_matches_the_exact_item(self):
        for correct_item in (True, False):
            with self.subTest(correct_item=correct_item):
                s = KissArmsStage()
                s.accept_attachment = True
                s.SetFact('phe_tower_kiss_arms_check', 1)
                s.check()
                self.assertEqual(s.arm_messages, [])
                s.pending.add('AttachmentSlots.RightArm')
                s.check()
                self.assertEqual(s.arm_messages, [])
                s.pending.clear()
                item = s.saved_arm if correct_item else ('holstered', 99)
                s.attached_item = NS(GetItemID=lambda:item)
                s.check()
                if not correct_item:
                    self.assertEqual(s.arm_messages, [])
                    s.player.IsAttached = lambda: False
                    s.check()
                self.assertEqual(len(s.arm_messages), 1)
                self.assertIn('observed' if correct_item else 'could not confirm', s.arm_messages[0])
                s.check()
                self.assertEqual(len(s.attachments), 1)
                self.assertEqual(len(s.arm_messages), 1)

    def test_facing_uses_the_direction_from_panam_to_v(self):
        class VectorMath(Vec):
            def __init__(self, x, y, z, w):
                super().__init__(x, y, z)

            Length = staticmethod(Vec.length)
            Normalize = staticmethod(lambda v: v * (1 / v.length()))
            Dot = staticmethod(lambda a, b: a.X * b.X + a.Y * b.Y + a.Z * b.Z)

        player = NS(GetWorldPosition=lambda: Vec(1.5, 0, 0))
        for degrees, expected in ((0, True), (39, True), (41, False), (180, False)):
            angle = math.radians(degrees)
            npc = NS(GetWorldPosition=lambda: Vec(),
                     GetWorldForward=lambda: Vec(math.cos(angle), math.sin(angle), 0))
            with self.subTest(degrees=degrees):
                self.assertEqual(run(SOURCE, 'FacesPlayer', None,
                                     dict(player=player, actor=npc, Vector4=VectorMath)), expected)

    def test_close_route_requires_native_request_and_current_clearance_after_selection(self):
        s = Stage()
        s.arm()
        s.SetFact('phe_tower_stage_route', 1)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_route'), 1)
        s.enter()
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_route'), 2)
        self.assertEqual(s.Fact('phe_tower_stage_move_done'), 0)
        s.check()
        s.clear = False
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.clear = True
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)

    def test_walk_route_preserves_the_native_move_receipt_requirement(self):
        s = Stage()
        s.arm()
        s.enter()
        s.SetFact('phe_tower_stage_route', 1)
        s.actor_position = point(0, 5)
        s.clear = False
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_route'), 3)
        s.actor_position = point(0, 1.5)
        s.clear = True
        s.check()
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.move_done()
        s.check()
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)

    def test_blocked_pair_retries_after_a_safe_step_and_checks_the_actual_pose(self):
        s = Stage()
        s.kiss_clear, s.step_clear = False, True
        s.arm()
        s.enter()
        s.SetFact('phe_tower_stage_route', 1)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_route'), 4)
        s.check()
        s.move_done()
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.actor_position = point(0, .85)
        s.kiss_clear = True
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.kiss_clear = False
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.kiss_clear = True
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)

    def test_stalled_optional_step_returns_to_conversation_without_a_move_receipt(self):
        s = Stage()
        s.kiss_clear, s.step_clear = False, True
        s.arm()
        s.enter()
        s.SetFact('phe_tower_stage_route', 1)
        s.check()
        s.check()
        s.now += 3.99
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.now += .02
        logs_before = s.logs
        s.check()
        s.check()
        self.assertEqual(s.logs, logs_before + 2)
        self.assertEqual(s.Fact('phe_tower_stage_move_done'), 0)
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)
        self.assertFalse(s.kiss_clear)

    def test_blocked_short_step_does_not_move_the_actor(self):
        s = Stage()
        s.kiss_clear = False
        s.arm()
        s.enter()
        s.SetFact('phe_tower_stage_route', 1)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_route'), 2)

    def test_close_route_requires_facing_and_distance_margin(self):
        for facing, distance_to_player, expected in ((False, 1.5, 3), (True, 1.66, 3), (True, 1.65, 2)):
            with self.subTest(facing=facing, distance=distance_to_player):
                s = Stage()
                s.arm()
                s.enter()
                s.SetFact('phe_tower_stage_route', 1)
                s.facing = facing
                s.actor_position = point(0, distance_to_player)
                s.check()
                self.assertEqual(s.Fact('phe_tower_stage_route'), expected)

    def test_close_route_lost_clearance_aborts_after_grace_period(self):
        s = Stage()
        s.arm()
        s.enter()
        s.SetFact('phe_tower_stage_route', 1)
        s.check()
        s.actor_position = point(0, 2.1)
        s.check()
        s.now += 1.9
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_abort'), 0)
        s.now += 0.2
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_abort'), 1)
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)

    def test_delayed_native_entry_notifies_once_and_retains_one_queued_scene(self):
        s=Stage();s.arm();original=dict(s.facts)
        s.now+=9.9;s.check();self.assertEqual(s.hints,0)
        s.now+=.1;s.check();self.assertEqual(s.hints,1)
        for _ in range(3):s.now+=10;s.check()
        self.assertEqual(s.hints,1);self.assertEqual(s.facts,original)
        self.assertTrue(s.m_armed)
        s.enter();s.move_done();s.check();s.check();s.complete()
        self.assertTrue(s.Completed(s.actor))

    def test_completed_conversation_approach_keeps_unsafe_optional_kiss_hidden(self):
        from test_tower_kiss_gate import Gate
        s=Stage(); s.arm(); s.enter(); s.move_done(); s.check(); s.check(); s.complete()
        self.assertTrue(s.Completed(s.actor))
        gate=Gate(); gate.arm(); gate.staged=s.Completed(s.actor); gate.clear=False; gate.enter()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'],0)
        self.assertEqual(s.Fact('phe_tower_stage_ready'),1)
        self.assertEqual(s.Fact('phe_tower_stage_abort'),0)

    def test_queued_scene_and_command_out_do_not_authorize_before_acquisition(self):
        s=Stage(); s.arm(); s.move_done(); s.check()
        self.assertEqual(s.geometry_samples, 0)
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        self.assertFalse(s.Completed(s.actor))

    def test_acquired_scene_waits_for_native_command_out_and_two_stable_clear_samples(self):
        s=Stage(); s.arm(); s.enter(); s.check()
        self.assertEqual(s.geometry_samples, 0)
        s.move_done(); s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)
        self.assertFalse(s.Completed(s.actor))
        s.complete()
        self.assertTrue(s.Completed(s.actor))

    def test_command_out_with_collision_wrong_floor_or_distance_never_authorizes(self):
        for bad in ('geometry','floor','distance'):
            with self.subTest(bad=bad):
                s=Stage(); s.arm(); s.enter(); s.move_done()
                if bad=='geometry': s.clear=False
                if bad=='floor': s.actor_position=point(0,1.5,0.6)
                if bad=='distance': s.actor_position=point(0,2.1)
                for _ in range(5): s.check()
                self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
                self.assertFalse(s.Completed(s.actor))

    def test_moving_or_turning_actor_restarts_stability(self):
        for bad in ('position','yaw'):
            s=Stage(); s.arm(); s.enter(); s.move_done(); s.check()
            if bad=='position': s.actor_position=point(0,1.6)
            else: s.yaw=3
            s.check()
            self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
            s.check()
            self.assertEqual(s.Fact('phe_tower_stage_ready'), 1)

    def test_identity_context_or_entry_drift_requests_only_owned_abort(self):
        for bad in ('id','missing','scene','combat','mount','camp','external','ending','entry','moved'):
            with self.subTest(bad=bad):
                s=Stage(); s.arm(); s.enter()
                if bad=='id': s.actor_id+=1
                elif bad=='missing': s.actor_present=False
                elif bad=='scene': s.in_scene=False
                elif bad=='combat': s.combat=True
                elif bad=='mount': s.mounted=True
                elif bad=='camp': s.in_camp=False
                elif bad=='external': s.external='foreign call'
                elif bad=='ending': s.ending='native ending'
                elif bad=='entry': s.enter()
                else: s.player_position=point(8.1)
                before=dict(s.facts); s.check()
                self.assertEqual(s.Fact('phe_tower_stage_abort'), 1)
                self.assertFalse(s.Completed(s.actor))
                for key,value in before.items():
                    if key not in ('phe_tower_stage_abort','phe_tower_stage_ready'):
                        self.assertEqual(s.facts[key], value)

    def test_native_interrupt_does_not_interpret_foreign_actor_pose_or_award(self):
        s=Stage(); s.arm(); s.enter(); s.move_done(); s.check(); s.check()
        s.facts['phe_epilogue_active']=0
        s.actor_id+=1; s.player_position=point(10); s.check()
        self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)
        self.assertEqual(s.Fact('phe_tower_stage_abort'), 0)
        self.assertEqual(s.aborts, [])

    def test_v_can_meet_panam_halfway_during_the_native_walk(self):
        s=Stage(); s.arm(); s.enter()
        s.player_position=point(3)
        s.actor_position=point(3,1.5)
        s.check()
        self.assertEqual(s.aborts, [])
        s.move_done(); s.check(); s.check(); s.complete()
        self.assertTrue(s.Completed(s.actor))

    def test_approach_area_boundary_never_substitutes_for_close_arrival(self):
        for displacement, aborted in ((2.1,False),(8.0,False),(8.001,True)):
            with self.subTest(displacement=displacement):
                s=Stage(); s.arm(); s.enter(); s.move_done()
                s.player_position=point(displacement)
                s.check(); s.check()
                self.assertEqual(bool(s.aborts), aborted)
                self.assertEqual(s.Fact('phe_tower_stage_ready'), 0)

    def test_completed_graph_receipt_survives_interrupt_without_reapproach(self):
        s=Stage(); s.arm(); s.enter(); s.move_done(); s.check(); s.check(); s.complete()
        s.facts['phe_epilogue_active']=0; s.check()
        s.facts['phe_epilogue_active']=1
        s.player_position=point(3); s.clear=False; s.check()
        self.assertTrue(s.Completed(s.actor))
        self.assertEqual(s.aborts, [])

    def test_failed_scene_requires_reposition_before_another_attempt(self):
        s=Stage(); s.arm(); s.enter()
        s.facts['phe_tower_stage_failed_count']+=1; s.check()
        self.assertFalse(s.m_armed)
        self.assertEqual(s.hints, 1)
        self.assertFalse(s.run('CanArm', player=s.player))
        s.player_position=point(2)
        self.assertTrue(s.run('CanArm', player=s.player))

    def test_restore_rechecks_pending_readiness_but_preserves_completed_provenance(self):
        for complete in (False,True):
            s=Stage(); s.arm(); s.enter(); s.move_done(); s.check(); s.check()
            if complete: s.complete()
            s.run('OnRestored')
            self.assertEqual(s.m_stableTicks, 0)
            self.assertEqual(s.Fact('phe_tower_stage_ready'), 1 if complete else 0)
            self.assertEqual(s.Completed(s.actor), complete)


if __name__=='__main__': unittest.main(verbosity=2)
