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
GENERATED_ONLY = '--generated-only' in sys.argv
if GENERATED_ONLY:
    sys.argv.remove('--generated-only')


class AffectionPhaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        research = ROOT / "research/scenes"
        if not (research / "default_dialogs.questphase.json").exists():
            raise AssertionError("The vanilla scene exports required by the build are unavailable, so nothing could be checked")
        cls.documents = [("generated", AFFECTION.build_phase(str(research)))]
        roundtrip = ROOT / "panam-happy-ending/_build/affection/roundtrip/phe_affection.questphase.json"
        if roundtrip.exists() and not GENERATED_ONLY:
            cls.documents.append(("serialized", json.loads(roundtrip.read_text(encoding="utf-8-sig"))))

    def follow(self, document, output, facts, terminal=True):
        """Deliver a terminal scene/abort event and execute its actual cleanup connections."""
        nodes, edges = AFFECTION.phase_graph(document)
        # After go an interruption leaves the incoming quest's fade alone, before go it fades in.
        expected_fades = 0 if output == (3, "Default INT") and facts.get(AFFECTION.FACT_GO, 0) == 1 and not facts.get(AFFECTION.FACT_PRIVATE_BLACK, 0) else 1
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
        if not terminal:
            self.assertFalse(rearmed, "post-go abort must wait for the native handback")
            self.assertEqual(fades, 0)
            self.assertNotIn(3, cuts, "the active native scene must not be hard-cut before Tier1")
            self.assertEqual(facts[AFFECTION.FACT_RUNNING], 1)
            return cuts
        self.assertTrue(rearmed, "next affection request must be armed again")
        self.assertEqual(fades, expected_fades,
                         "an interruption after go must leave the incoming scene's fade alone, and one before go must fade in")
        for flag in (AFFECTION.FACT_REQUEST, AFFECTION.FACT_RUNNING, AFFECTION.FACT_GO, AFFECTION.FACT_ABORT):
            self.assertEqual(facts[flag], 0, f"{flag} must be reset")
        self.assertIn(4, cuts, "the abort watcher must not survive cleanup")
        return cuts

    def initial_facts(self):
        return {AFFECTION.FACT_REQUEST: 1, AFFECTION.FACT_GO: 1,
                AFFECTION.FACT_RUNNING: 1, AFFECTION.FACT_ABORT: 0, AFFECTION.FACT_DONE: 17}

    def test_normal_exit_counts_once_and_cleans_up(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 18)

    def test_normal_exit_reveals_without_companion_return_acknowledgement(self):
        # A missing NCA handle must never keep presentation black. The return fact can remain
        # pending or clear; neither outcome may add a wait or tier predicate before the fade-in.
        for name, document in self.documents:
            for pending in (0, 1):
                with self.subTest(graph=name, return_pending=pending):
                    facts = self.initial_facts()
                    facts['phe_affection_return'] = pending
                    self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
                    self.assertEqual(facts['phe_affection_return'], pending)

    def test_abort_before_go_cuts_scene_without_counting_completion(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_GO] = 0
                facts[AFFECTION.FACT_ABORT] = 1
                cuts = self.follow(document, (4, "Out"), facts)
                self.assertIn(3, cuts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_probe_abort_can_cut_without_tier_recovery(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts.update({AFFECTION.FACT_REQUEST: 5, AFFECTION.FACT_ABORT: 1})
                self.assertIn(3, self.follow(document, (4, "Out"), facts))
                self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_post_go_abort_waits_for_native_exit_without_counting_completion(self):
        for name, document in self.documents:
            for kind in (1, 2, 3, 4):
                with self.subTest(graph=name, kind=kind):
                    facts = self.initial_facts()
                    facts.update({AFFECTION.FACT_REQUEST: kind, AFFECTION.FACT_ABORT: 1})
                    self.follow(document, (4, "Out"), facts, terminal=False)
                    self.assertEqual(facts[AFFECTION.FACT_GO], 1)
                    self.assertEqual(facts[AFFECTION.FACT_REQUEST], kind)
                    self.follow(document, (3, AFFECTION.ABORT_EXIT_NAME), facts)
                    self.assertEqual(facts[AFFECTION.FACT_DONE], 17)

    def test_abort_at_natural_exit_does_not_count_completion(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_ABORT] = 1
                self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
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

    def test_private_black_interruption_reveals_without_counting_success(self):
        for name, document in self.documents:
            for black in (0, 1):
                with self.subTest(graph=name, private_black=black):
                    facts = self.initial_facts()
                    facts.update({AFFECTION.FACT_REQUEST: 6, AFFECTION.FACT_PRIVATE_BLACK: black})
                    self.follow(document, (3, "Default INT"), facts)
                    self.assertEqual(facts[AFFECTION.FACT_DONE], 17)
                    self.assertEqual(facts[AFFECTION.FACT_PRIVATE_BLACK], 0)
                    nodes, _ = AFFECTION.phase_graph(document)
                    self.assertFalse(any(n['$type'] == 'questSceneManagerNodeDefinition' for n in nodes.values()),
                                     'an incoming story scene retains its tier')

    def test_interruption_reported_after_an_abort_does_not_clean_up_twice(self):
        for name, document in self.documents:
            with self.subTest(graph=name):
                facts = self.initial_facts()
                facts[AFFECTION.FACT_ABORT] = 1
                self.follow(document, (3, AFFECTION.ABORT_EXIT_NAME), facts)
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
                self.follow(document, (3, AFFECTION.ABORT_EXIT_NAME), facts)
                facts.update({AFFECTION.FACT_REQUEST: 2, AFFECTION.FACT_RUNNING: 1, AFFECTION.FACT_GO: 1})
                self.follow(document, (3, AFFECTION.EXIT_NAME), facts)
                self.assertEqual(facts[AFFECTION.FACT_DONE], 18)


if __name__ == "__main__":
    unittest.main(verbosity=2)
