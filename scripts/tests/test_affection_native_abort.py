"""Interpret actual scene sockets, cuts and tier/handback operations.

The model deliberately retains Tier3 on a hard cut, as reproduced in game.
It verifies resource control flow, not the engine's animation/camera execution.
"""

import copy
import importlib.util
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
SPEC = importlib.util.spec_from_file_location('affection', ROOT / 'scripts/prepare-affection-scene.py')
B = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(B)
GENERATED_ONLY = '--generated-only' in sys.argv
if GENERATED_ONLY:
    sys.argv.remove('--generated-only')


class SceneExecution:
    def __init__(self, document, kind):
        self.root = document['Data']['RootChunk']
        self.nodes = {i: node['Data'] for i, node in B.scene_nodes(self.root).items()}
        self.facts = {B.FACT_REQUEST: kind, B.FACT_GO: 1, B.FACT_ABORT: 0}
        self.sections, self.pauses, self.queue = set(), set(), []
        self.visited, self.cuts, self.events = [], [], []
        self.tier = 'Tier1_FullGameplay'
        self.clipping = 'Normal'
        self.black = False
        self.exit = None
        self.queue.append((B.N_START, 0, 0))
        self.drain()

    def output(self, node_id, name=0, ordinal=0):
        for socket in self.nodes[node_id].get('outputSockets', []):
            if (socket['stamp']['name'], socket['stamp']['ordinal']) == (name, ordinal):
                self.queue.extend((d['nodeId']['id'], d['isockStamp']['name'], d['isockStamp']['ordinal'])
                                  for d in socket['destinations'])

    def matches(self, quest):
        condition = quest['condition']['Data']['type']['Data']
        assert condition['comparisonType'] == 'Equal'
        return self.facts[condition['factName']] == condition['value']

    def cut(self, target):
        self.cuts.append(target)
        self.sections.discard(target)
        self.pauses.discard(target)
        self.queue = [item for item in self.queue if item[0] != target]

    def drain(self):
        budget = 200
        while self.queue and self.exit is None:
            budget -= 1
            assert budget > 0, 'scene control flow did not settle'
            node_id, name, ordinal = self.queue.pop(0)
            node = self.nodes[node_id]
            kind = node['$type']
            if (kind == 'scnSectionNode' and (name, ordinal) == (1, 0)) or (
                    kind == 'scnQuestNode' and (name, ordinal) == (0, 0)):
                self.cut(node_id)
                continue
            self.visited.append(node_id)
            if kind == 'scnSectionNode':
                assert (name, ordinal) == (0, 0)
                self.sections.add(node_id)
            elif kind == 'scnQuestNode':
                assert (name, ordinal) == (0, 1)
                quest = node['questNode']['Data']
                if quest['$type'] == 'questPauseConditionNodeDefinition':
                    if self.matches(quest):
                        self.output(node_id)
                    else:
                        self.pauses.add(node_id)
                elif quest['$type'] == 'questConditionNodeDefinition':
                    self.output(node_id, ordinal=0 if self.matches(quest) else 1)
                else:
                    if quest['$type'] == 'questSceneManagerNodeDefinition':
                        operation = quest['type']['Data']
                        if operation['$type'] == 'questCameraClippingPlane_NodeType':
                            self.clipping = operation['preset']
                        else:
                            assert operation['$type'] == 'questSetTier_NodeType'
                            self.tier = operation['tier']
                    elif quest['$type'] == 'questFactsDBManagerNodeDefinition':
                        setter = quest['type']['Data']
                        self.facts[setter['factName']] = setter['value']
                    else:
                        assert quest['$type'] == 'questRenderFxManagerNodeDefinition'
                        self.black = not bool(quest['type']['Data']['fadeIn'])
                    self.output(node_id)
            elif kind == 'scnCutControlNode':
                # Native cuts are applied before the node continues on its normal output.
                for socket in node['outputSockets']:
                    if socket['stamp']['name'] == 1:
                        for d in socket['destinations']:
                            target = self.nodes[d['nodeId']['id']]
                            expected = (1, 0) if target['$type'] == 'scnSectionNode' else (0, 0)
                            assert (d['isockStamp']['name'], d['isockStamp']['ordinal']) == expected
                            self.cut(d['nodeId']['id'])
                self.output(node_id)
            elif kind == 'scnEndNode':
                self.exit = next(e['name']['$value'] for e in self.root['exitPoints']
                                 if e['nodeId']['id'] == node_id)
                self.sections.clear()
                self.pauses.clear()
                self.queue.clear()
            else:
                assert kind in ('scnStartNode', 'scnHubNode')
                self.output(node_id)

    def finish(self, section):
        assert section in self.sections, 'cannot finish a cut or inactive section'
        self.sections.remove(section)
        self.events.extend(e['Data']['$type'] for e in self.nodes[section]['events'])
        self.output(section)
        self.drain()

    def abort(self):
        self.facts[B.FACT_ABORT] = 1
        for node_id in list(self.pauses):
            if self.matches(self.nodes[node_id]['questNode']['Data']):
                self.pauses.remove(node_id)
                self.output(node_id)
        self.drain()


class NativeAbortTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.docs = [('generated', B.build_scene(str(ROOT / 'research/scenes')))]
        path = ROOT / 'panam-happy-ending/_build/affection/roundtrip/phe_affection.scene.json'
        if path.exists() and not GENERATED_ONLY:
            cls.docs.append(('serialized', json.loads(path.read_text(encoding='utf-8-sig'))))

    def test_each_real_abort_runs_handback_and_tier1_before_its_distinct_exit(self):
        for label, document in self.docs:
            for kind, section in enumerate((B.N_KISS, B.N_HUG, B.N_GREET, B.N_HOLD), 1):
                with self.subTest(resource=label, kind=kind):
                    scene = SceneExecution(document, kind)
                    self.assertEqual(scene.tier, 'Tier3_LimitedGameplay')
                    self.assertIn(section, scene.sections)
                    scene.abort()
                    self.assertIn(section, scene.cuts)
                    self.assertNotIn(section, scene.sections)
                    self.assertIn(B.N_ABORT_SECTION, scene.sections)
                    self.assertIsNone(scene.exit, 'the scene must retain ownership through its handback')
                    scene.finish(B.N_ABORT_SECTION)
                    self.assertEqual(scene.tier, 'Tier1_FullGameplay')
                    self.assertEqual(scene.exit, B.ABORT_EXIT_NAME)
                    for event in ('scnGameplayTransitionEvent', 'scneventsSetAnimFeatureEvent', 'scnUnmountEvent'):
                        self.assertIn(event, scene.events)

    def test_normal_completion_cuts_the_native_abort_watcher(self):
        for label, document in self.docs:
            for kind, section in enumerate((B.N_KISS, B.N_HUG, B.N_GREET, B.N_HOLD), 1):
                with self.subTest(resource=label, kind=kind):
                    scene = SceneExecution(document, kind)
                    watcher = B.ABORT_ROUTES[section][2]
                    self.assertIn(watcher, scene.pauses)
                    scene.finish(section)
                    self.assertIn(watcher, scene.cuts)
                    self.assertEqual(scene.tier, 'Tier1_FullGameplay')
                    self.assertEqual(scene.exit, B.EXIT_NAME)
                    self.assertNotIn(B.N_ABORT_SECTION, scene.visited)

    def test_private_time_reveals_and_hands_back_before_success(self):
        for label, document in self.docs:
            with self.subTest(resource=label):
                scene = SceneExecution(document, 6)
                self.assertIn(B.N_PRIVATE_KISS, scene.sections)
                scene.finish(B.N_PRIVATE_KISS)
                self.assertTrue(scene.black)
                self.assertEqual(scene.facts[B.FACT_PRIVATE_BLACK], 1)
                self.assertIn(B.N_PRIVATE_HOLD, scene.sections)
                self.assertIsNone(scene.exit)
                scene.finish(B.N_PRIVATE_HOLD)
                self.assertFalse(scene.black)
                self.assertEqual(scene.facts[B.FACT_PRIVATE_BLACK], 0)
                self.assertIn(B.N_PRIVATE_RETURN, scene.sections)
                scene.finish(B.N_PRIVATE_RETURN)
                self.assertEqual(scene.exit, B.EXIT_NAME)
                self.assertEqual(scene.tier, 'Tier1_FullGameplay')
                self.assertIn('scnUnmountEvent', scene.events)

    def test_private_abort_at_each_beat_reveals_without_success(self):
        for label, document in self.docs:
            for stop_at in (B.N_PRIVATE_KISS, B.N_PRIVATE_HOLD, B.N_PRIVATE_RETURN):
                with self.subTest(resource=label, beat=stop_at):
                    scene = SceneExecution(document, 6)
                    for beat in (B.N_PRIVATE_KISS, B.N_PRIVATE_HOLD):
                        if beat == stop_at: break
                        scene.finish(beat)
                    self.assertIn(stop_at, scene.sections)
                    scene.abort()
                    self.assertFalse(scene.black)
                    self.assertEqual(scene.facts[B.FACT_PRIVATE_BLACK], 0)
                    self.assertIn(stop_at, scene.cuts)
                    self.assertIn(B.N_ABORT_SECTION, scene.sections)
                    scene.finish(B.N_ABORT_SECTION)
                    self.assertEqual(scene.exit, B.ABORT_EXIT_NAME)
                    self.assertEqual(scene.tier, 'Tier1_FullGameplay')

    def test_missing_abort_tier1_reproduces_sticky_tier_regression(self):
        # A counterexample demonstrates that merely ending/cutting the scene is
        # insufficient, which the former fact/fade-only tests could not detect.
        broken = copy.deepcopy(self.docs[0][1])
        node = B.scene_nodes(broken['Data']['RootChunk'])[B.N_ABORT_TIER1]['Data']
        node['questNode']['Data']['type']['Data']['tier'] = 'Tier3_LimitedGameplay'
        scene = SceneExecution(broken, 2)
        scene.abort()
        scene.finish(B.N_ABORT_SECTION)
        self.assertEqual(scene.exit, B.ABORT_EXIT_NAME)
        self.assertEqual(scene.tier, 'Tier3_LimitedGameplay')
        with self.assertRaises(B.BuildError):
            B.validate_scene(broken, B.animation_catalog(str(ROOT / 'research/scenes')))

    def test_probe_never_enters_a_limited_tier_or_paired_section(self):
        for label, document in self.docs:
            with self.subTest(resource=label):
                scene = SceneExecution(document, 5)
                self.assertEqual(scene.exit, B.EXIT_NAME)
                self.assertEqual(scene.tier, 'Tier1_FullGameplay')
                self.assertFalse(set(B.ABORT_ROUTES) & set(scene.visited))
                self.assertFalse(scene.events)

    def test_native_kiss_reference_brackets_its_close_hands_with_very_near_and_normal(self):
        native = B.load(str(ROOT / 'research/scenes/sq027_09_new_camp_wakeup.scene.json'))['Data']['RootChunk']
        nodes = B.scene_nodes(native)
        operation = lambda n: nodes[n]['Data']['questNode']['Data']['type']['Data']
        self.assertEqual(operation(1493), {'$type': 'questCameraClippingPlane_NodeType', 'preset': 'VeryNear'})
        self.assertEqual(operation(1495), {'$type': 'questCameraClippingPlane_NodeType', 'preset': 'Normal'})
        outgoing = lambda n: {d['nodeId']['id'] for s in nodes[n]['Data']['outputSockets'] for d in s['destinations']}
        self.assertIn(1493, outgoing(596))
        self.assertEqual(outgoing(1493), {2422})
        self.assertIn(600, outgoing(2422))
        self.assertIn(1495, outgoing(600))

    def test_kiss_normal_return_restores_clipping_after_native_handback(self):
        for label, document in self.docs:
            with self.subTest(resource=label):
                scene = SceneExecution(document, 1)
                self.assertEqual(scene.clipping, 'VeryNear')
                self.assertLess(scene.visited.index(B.N_KISS_CLIP_NEAR), scene.visited.index(B.N_KISS_TIER3))
                scene.finish(B.N_KISS)
                self.assertEqual(scene.clipping, 'Normal')
                self.assertEqual(scene.exit, B.EXIT_NAME)
                self.assertEqual(scene.tier, 'Tier1_FullGameplay')
                self.assertLess(scene.visited.index(B.N_KISS_TIER1), scene.visited.index(B.N_KISS_CLIP_NORMAL))

    def test_private_kiss_releases_close_clipping_before_dark_interval(self):
        for label, document in self.docs:
            with self.subTest(resource=label):
                scene = SceneExecution(document, 6)
                self.assertEqual(scene.clipping, 'VeryNear')
                scene.finish(B.N_PRIVATE_KISS)
                self.assertEqual(scene.clipping, 'Normal')
                self.assertIn(B.N_PRIVATE_HOLD, scene.sections)
                scene.finish(B.N_PRIVATE_HOLD)
                scene.finish(B.N_PRIVATE_RETURN)
                self.assertEqual(scene.clipping, 'Normal')
                self.assertEqual(scene.exit, B.EXIT_NAME)

    def test_own_abort_and_restored_owned_abort_reset_kiss_clipping_without_success(self):
        for label, document in self.docs:
            for kind in (1, 6):
                for restored in (False, True):
                    with self.subTest(resource=label, kind=kind, restored=restored):
                        scene = SceneExecution(document, kind)
                        if restored: scene = copy.deepcopy(scene)
                        scene.abort()
                        # Its still-owned handback can retain VeryNear until
                        # Tier1, then reset before acknowledging its abort exit.
                        self.assertIn(B.N_ABORT_SECTION, scene.sections)
                        scene.finish(B.N_ABORT_SECTION)
                        self.assertEqual(scene.clipping, 'Normal')
                        self.assertEqual(scene.exit, B.ABORT_EXIT_NAME)
                        self.assertLess(scene.visited.index(B.N_ABORT_TIER1), scene.visited.index(B.N_ABORT_CLIP_NORMAL))

    def test_non_kiss_paths_and_foreign_native_interrupt_cleanup_do_not_write_clipping(self):
        for label, document in self.docs:
            for kind, section in ((2, B.N_HUG), (3, B.N_GREET), (4, B.N_HOLD)):
                for abort in (False, True):
                    with self.subTest(resource=label, kind=kind, abort=abort):
                        scene = SceneExecution(document, kind)
                        scene.clipping = 'unrelated_preset'
                        if abort:
                            scene.abort(); scene.finish(B.N_ABORT_SECTION)
                        else:
                            scene.finish(section)
                        self.assertEqual(scene.clipping, 'unrelated_preset')
        # Native Default INT/RET can already belong to an incoming scene. Its
        # phase cleanup must not globally impose our camera setting there.
        # Actual engine cut/detach unwinding remains a native acceptance check.
        phase = B.build_phase(str(ROOT / 'research/scenes'))
        self.assertNotIn('questCameraClippingPlane_NodeType', json.dumps(phase))

    def test_missing_kiss_reset_reproduces_preset_leak_and_fails_validation(self):
        broken = copy.deepcopy(self.docs[0][1])
        node = B.scene_nodes(broken['Data']['RootChunk'])[B.N_KISS_CLIP_NORMAL]['Data']
        node['questNode']['Data']['type']['Data']['preset'] = 'VeryNear'
        scene = SceneExecution(broken, 1)
        scene.finish(B.N_KISS)
        self.assertEqual(scene.exit, B.EXIT_NAME)
        self.assertEqual(scene.clipping, 'VeryNear')
        with self.assertRaises(B.BuildError):
            B.validate_scene(broken, B.animation_catalog(str(ROOT / 'research/scenes')))


if __name__ == '__main__':
    unittest.main(verbosity=2)
