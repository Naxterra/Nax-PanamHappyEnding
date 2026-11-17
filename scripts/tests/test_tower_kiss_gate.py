"""Exercise the shipped Tower gate lifecycle with primitive native stubs.

Geometry and scene acquisition themselves remain native acceptance checks.
These tests execute the actual gate's scalar control flow to verify when it
samples geometry and which actor/entry provenance permits a frozen result.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body
from test_date_recovery import run_scalar

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHETowerArrival.reds').read_text(encoding='utf-8-sig')


class Gate:
    def __init__(self):
        self.m_kissGateState, self.m_kissEntryBefore, self.m_kissClear = 0, 0, 0
        self.m_kissActor = None
        self.m_kissRestoreCheck = False
        self.facts = {'phe_tower_reunion_started':1, 'phe_tower_reunion_scene_done':0,
                      'phe_tower_reunion_arrival_watch':1, 'phe_tower_reunion_arrived':0,
                      'phe_tower_native_actor_handoff':0, 'phe_tower_scene_entered_count':7,
                      'phe_epilogue_active':1}
        self.actor_id, self.attached, self.dead = 101, True, False
        self.player, self.player_dead, self.actor_present = object(), False, True
        self.in_scene, self.config, self.clear = True, True, True
        self.staged = True
        self.geometry_samples, self.resets = 0, 0
        self.actor = NS(GetEntityID=lambda:self.actor_id, IsAttached=lambda:self.attached, IsDead=lambda:self.dead)
        self.player = NS(IsDead=lambda:self.player_dead)
        self.bindings = {
            'GameInstance':NS(GetQuestsSystem=lambda game:NS(GetFact=lambda name:self.facts.get(name,0)),
                              GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(IsEntityInScene=lambda ident:self.in_scene))),
            'PHEConfig':NS(Get=lambda game:NS(towerArrival=self.config)),
            'PHEPartner':NS(NativeCampPanam=lambda game:self.actor if self.actor_present else None),
            'PHETowerStaging':NS(Get=lambda game:NS(Completed=lambda actor:self.staged)),
        }

    def GetGameInstance(self): return None
    def SetKissClear(self, value): self.facts['phe_tower_kiss_space_clear'] = value
    def ResetKissGate(self):
        self.resets += 1
        self.m_kissGateState, self.m_kissClear, self.m_kissEntryBefore, self.m_kissActor = 0, 0, 0, None
        self.m_kissRestoreCheck = False
        self.SetKissClear(0)
    def KissSpaceIsClear(self, player, actor):
        self.geometry_samples += 1
        return self.clear
    def arm(self):
        run_scalar(function_body(SOURCE, 'ArmKissGate'), self, dict(self.bindings, actor=self.actor))
        self.facts.update(phe_tower_reunion_arrived=1, phe_tower_native_actor_handoff=1)
    def update(self):
        run_scalar(function_body(SOURCE, 'UpdateKissSpace'), self, dict(self.bindings, player=self.player))
    def enter(self): self.facts['phe_tower_scene_entered_count'] += 1; self.update()
    def restored(self):
        # Execute the actual restoration assignment, not an assumed model of it.
        body = function_body(SOURCE, 'OnRestored')
        assignment = re.search(r'this\.m_kissRestoreCheck\s*=[^;]+;', body)[0]
        run_scalar(assignment, self)


class TowerKissGateTests(unittest.TestCase):
    def test_acquired_entry_cannot_sample_before_native_walk_is_acknowledged(self):
        gate = Gate(); gate.staged = False; gate.arm(); gate.enter()
        self.assertEqual(gate.geometry_samples, 0)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        gate.staged = True; gate.update()
        self.assertEqual(gate.geometry_samples, 1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)

    def test_queue_never_reuses_clearance_before_actual_native_entry(self):
        gate = Gate(); gate.arm(); gate.update()
        self.assertEqual(gate.geometry_samples, 0)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        gate.clear = False  # Queued actor/anchor moved to blocked space.
        gate.enter()
        self.assertEqual(gate.geometry_samples, 1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)

    def test_active_scene_keeps_choice_stable_when_animation_changes_geometry(self):
        gate = Gate(); gate.arm(); gate.enter()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)
        gate.clear = False
        for _ in range(10): gate.update()
        self.assertEqual(gate.geometry_samples, 1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)

    def test_failed_entry_clearance_cannot_later_turn_true_during_animation(self):
        gate = Gate(); gate.clear = False; gate.arm(); gate.enter()
        gate.clear = True; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        self.assertEqual(gate.geometry_samples, 1)

    def test_a_different_resident_or_entry_cycle_cannot_reuse_the_gate(self):
        for change in ('actor', 'receipt'):
            gate = Gate(); gate.arm(); gate.enter()
            if change == 'actor': gate.actor_id += 1
            else: gate.facts['phe_tower_scene_entered_count'] += 1
            gate.update()
            self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
            self.assertEqual(gate.m_kissGateState, 0)

    def test_native_scene_ownership_is_required_before_geometry_is_sampled(self):
        gate = Gate(); gate.arm(); gate.in_scene = False; gate.enter()
        self.assertEqual(gate.geometry_samples, 0)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        gate.in_scene = True; gate.update()
        self.assertEqual(gate.geometry_samples, 1)
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)

    def test_native_interrupt_return_keeps_same_result_without_resampling(self):
        gate = Gate(); gate.arm(); gate.enter()
        gate.facts['phe_epilogue_active'] = 0
        gate.in_scene = True  # Same resident can now be in a foreign scene.
        gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        gate.facts['phe_epilogue_active'] = 1
        gate.clear = False; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)
        self.assertEqual(gate.geometry_samples, 1)

    def test_restored_metadata_requires_fresh_actor_and_scene_validation(self):
        original = Gate(); original.arm(); original.enter()
        persisted = re.findall(r'private persistent let (m_kiss\w+):', SOURCE)
        self.assertCountEqual(persisted, ['m_kissGateState','m_kissActor','m_kissEntryBefore','m_kissClear'])
        gate = Gate(); gate.facts = dict(original.facts)
        for name in persisted: setattr(gate, name, getattr(original, name))
        gate.restored()
        gate.actor_present = False; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        self.assertTrue(gate.m_kissRestoreCheck)
        gate.actor_present = True; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 1)
        self.assertEqual(gate.geometry_samples, 1)
        self.assertFalse(gate.m_kissRestoreCheck)

    def test_restored_true_gate_downgrades_once_when_current_space_is_blocked(self):
        gate = Gate(); gate.arm(); gate.enter(); gate.restored()
        gate.clear = False; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        self.assertEqual(gate.geometry_samples, 2)
        gate.clear = True; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        self.assertEqual(gate.geometry_samples, 2)

    def test_restored_false_gate_never_promotes_even_when_space_became_clear(self):
        gate = Gate(); gate.clear = False; gate.arm(); gate.enter(); gate.restored()
        gate.clear = True; gate.update()
        self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
        self.assertEqual(gate.geometry_samples, 1)

    def test_first_entry_sampling_does_not_duplicate_a_pending_restore_check(self):
        gate = Gate(); gate.arm(); gate.m_kissRestoreCheck = True; gate.enter()
        self.assertEqual(gate.geometry_samples, 1)
        self.assertFalse(gate.m_kissRestoreCheck)

    def test_completion_cancellation_and_disabled_feature_clear_only_private_guard(self):
        for change in ('done', 'cancel', 'disabled'):
            gate = Gate(); gate.arm(); gate.enter()
            if change == 'done': gate.facts['phe_tower_reunion_scene_done'] = 1
            elif change == 'cancel': gate.facts['phe_tower_reunion_started'] = 0
            else: gate.config = False
            before = dict(gate.facts); gate.update()
            self.assertEqual(gate.facts['phe_tower_kiss_space_clear'], 0)
            self.assertEqual(gate.m_kissGateState, 0)
            for name in before:
                if name != 'phe_tower_kiss_space_clear': self.assertEqual(gate.facts[name], before[name])

    def test_arrival_arms_only_after_free_context_and_three_stable_checks(self):
        check = function_body(SOURCE.split('public class PHETowerArrivalGate', 1)[1], 'Check')
        self.assertLess(check.index('if this.m_closeTicks < 3 { return; }'), check.index('this.ArmKissGate(resident);'))
        self.assertLess(check.index('this.ArmKissGate(resident);'), check.index('quests.SetFact(n"phe_tower_reunion_arrived", 1);'))


if __name__ == '__main__':
    unittest.main(verbosity=2)
