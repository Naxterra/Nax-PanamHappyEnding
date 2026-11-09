"""Exercise lifecycle paths in the generated and serialized affection quest graphs.

These checks interpret graph connections and fact operations. They do not run the game's scene,
camera, navigation, or companion systems.
"""

import importlib.util
import json
from pathlib import Path
import sys
import unittest


ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
SPEC = importlib.util.spec_from_file_location("affection", ROOT / "scripts/prepare-affection-scene.py")
AFFECTION = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AFFECTION)


class AffectionPhaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        research = ROOT / "research/scenes"
        if not (research / "default_dialogs.questphase.json").exists():
            raise AssertionError("The vanilla scene exports required by the build are unavailable, so nothing could be checked")
        cls.documents = [("generated", AFFECTION.build_phase(str(research)))]
        roundtrip = ROOT / "panam-happy-ending/_build/affection/roundtrip/phe_affection.questphase.json"
        if roundtrip.exists():
            cls.documents.append(("serialized", json.loads(roundtrip.read_text(encoding="utf-8-sig"))))

    def follow(self, document, output, facts, return_tier='Tier1_FullGameplay'):
        """Deliver a terminal scene/abort event and execute its actual cleanup connections."""
        nodes, edges = AFFECTION.phase_graph(document)
        # After go an interruption leaves the incoming quest's fade alone, before go it fades in.
        expected_fades = 0 if output == (3, "Default INT") and facts.get(AFFECTION.FACT_GO, 0) == 1 else 1
        if return_tier != 'Tier1_FullGameplay':
            expected_fades = 0
        events = [output]
        cuts = set()
        rearmed = False
        fades = 0
        steps = 0
        while events:
            source, socket = events.pop(0)
            for _, _, target, target_socket in sorted(e for e in edges if e[:2] == (source, socket)):
                steps += 1
                self.assertLess(steps, 100, "cleanup must finish instead of looping")
                if target_socket == "CutDestination":
                    cuts.add(target)
                    continue
                node = nodes[target]
                kind = node["$type"]
                if kind == "questPauseConditionNodeDefinition":
                    if target == 14:
                        self.assertEqual(facts[AFFECTION.FACT_RUNNING], 0,
                                         'release the scene before waiting for the companion')
                        self.assertEqual(facts[AFFECTION.FACT_REQUEST], 0)
                        events.append((target, 'Out'))
                        continue
                    condition = node["condition"]["Data"]["type"]["Data"]
                    self.assertEqual(condition["factName"], AFFECTION.FACT_REQUEST)
                    self.assertEqual(facts[AFFECTION.FACT_REQUEST], 0)
                    rearmed = True
                elif kind == "questFactsDBManagerNodeDefinition":
                    setter = node["type"]["Data"]
                    fact = setter["factName"]
                    facts[fact] = setter["value"] if setter["setExactValue"] else facts.get(fact, 0) + setter["value"]
                    events.append((target, "Out"))
                elif kind == "questCutControlNodeDefinition":
                    events.extend(((target, "CutSource"), (target, "Out")))
                elif kind == "questLogicalHubNodeDefinition":
                    events.append((target, "Out1"))
                elif kind == "questConditionNodeDefinition":
                    if target == 26:
                        condition = node['condition']['Data']['type']['Data']
                        self.assertEqual(condition['$type'], 'questSceneTier_ConditionType')
                        holds = return_tier == condition['tier']
                        events.append((target, 'True' if holds else 'False'))
                        continue
                    condition = node["condition"]["Data"]["type"]["Data"]
                    holds = facts.get(condition["factName"], 0) == condition["value"]
                    self.assertEqual(condition["comparisonType"], "Equal")
                    events.append((target, "True" if holds else "False"))
                elif kind == "questRenderFxManagerNodeDefinition":
                    self.assertEqual(node["type"]["Data"]["fadeIn"], 1)
                    fades += 1
                    events.append((target, "Out"))
                else:
                    self.fail(f"Unexpected node in terminal cleanup: {kind}")
        self.assertTrue(rearmed, "next affection request must be armed again")
        self.assertEqual(fades, expected_fades,
                         "an interruption after go must leave the incoming scene's fade alone, and one before go must fade in")
        for flag in (AFFECTION.FACT_REQUEST, AFFECTION.FACT_RUNNING, AFFECTION.FACT_GO, AFFECTION.FACT_ABORT):
            self.assertEqual(facts[flag], 0, f"{flag} must be reset")
        self.assertIn(4, cuts, "the abort watcher must not survive cleanup")
        return cuts

    def test_return_reveal_is_bounded_and_waits_for_companion(self):
        for name, document in self.documents:
            nodes, edges = AFFECTION.phase_graph(document)
            with self.subTest(graph=name):
                condition = nodes[14]['condition']['Data']
                self.assertEqual(condition['operation'], 'OR')
                ready, timeout = [c['Data'] for c in condition['conditions']]
                self.assertEqual(ready['type']['Data']['factName'], AFFECTION.FACT_RETURN)
                delay = timeout['type']['Data']
                self.assertEqual(delay['seconds'] * 1000 + delay['miliseconds'], 5000)
                self.assertIn((14, 'Out', 26, 'In'), edges)
                self.assertIn((26, 'True', 8, 'In'), edges)
                self.assertNotIn((16, 'Out', 14, 'In'), edges)

    def test_story_taking_v_during_return_keeps_its_fade(self):
        for name, document in self.documents:
            for tier in ('Tier2_StagedGameplay', 'Tier3_LimitedGameplay', 'Tier4_FPPCinematic', 'Tier5_Cinematic'):
                with self.subTest(graph=name, incoming_tier=tier):
                    self.follow(document, (3, AFFECTION.EXIT_NAME), self.initial_facts(), return_tier=tier)

    def initial_facts(self):
        return {AFFECTION.FACT_REQUEST: 1, AFFECTION.FACT_GO: 1,
                AFFECTION.FACT_RUNNING: 1, AFFECTION.FACT_ABORT: 0, AFFECTION.FACT_DONE: 17}

    def test_normal_exit_counts_once_and_cleans_up(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 18)

    def test_abort_cuts_scene_without_counting_completion(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_ABORT] = 1
                cuts = self.follow(document, (4, "Out"), facts)
                self.assertIn(3, cuts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_interruption_cuts_scene_without_counting_completion(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                cuts = self.follow(document, (3, "Default INT"), facts)
                self.assertIn(3, cuts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_interruption_before_go_fades_the_screen_back_in(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_GO] = 0
                cuts = self.follow(document, (3, "Default INT"), facts)
                self.assertIn(3, cuts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_interruption_reported_after_an_abort_does_not_clean_up_twice(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_ABORT] = 1
                self.follow(document, (4, "Out"), facts)
                nodes, edges = AFFECTION.phase_graph(document)
                guard = [e for e in edges if e[:2] == (3, "Default INT")]
                self.assertEqual(len(guard), 1)
                node = nodes[guard[0][2]]
                self.assertEqual(node["$type"], "questConditionNodeDefinition")
                condition = node["condition"]["Data"]["type"]["Data"]
                self.assertNotEqual(facts.get(condition["factName"], 0), condition["value"],
                                    "after an abort the interruption guard must stop a second cleanup")
                self.assertFalse([e for e in edges if e[:2] == (guard[0][2], "False")],
                                 "the guard's False output must lead nowhere")

    def test_aborted_attempt_can_be_followed_by_success(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_ABORT] = 1
                self.follow(document, (4, "Out"), facts)
                facts.update({AFFECTION.FACT_REQUEST: 2, AFFECTION.FACT_RUNNING: 1, AFFECTION.FACT_GO: 1})
                self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 18)


if __name__ == "__main__":
    unittest.main(verbosity=2)
