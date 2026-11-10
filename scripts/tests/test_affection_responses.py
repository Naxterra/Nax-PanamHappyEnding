"""Check response plans against recorded speakers, words and shipped audio.

These are content/build contracts, not a claim of in-game dialogue playback.
"""

import hashlib
import importlib.util
import json
from pathlib import Path
import re
import sys
import unittest


ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
SPEC = importlib.util.spec_from_file_location("voice_builder", ROOT / "scripts/build-voice-bank.py")
BUILDER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BUILDER)

PLANS = {
    "affection_response_love": [
        ("phe_new_v10", "v", "Love you, Panam."),
        ("phe_new_p19", "panam", "Mmm. I love you too."),
    ],
    "affection_response_tease": [
        ("phe_new_p11", "panam", "I love you. Don't let it go to your head."),
    ],
    "affection_response_mine": [
        ("phe_new_p12", "panam", "Still can't believe you're mine."),
    ],
    "affection_response_needed": [
        ("4158114185706450944", "panam", "You have no idea how much I needed that."),
    ],
    "affection_response_together": [
        ("1817194727429951488", "panam", "I don't know what I would do without you."),
    ],
}


class AffectionResponseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.selection = BUILDER.load(ROOT / "panam-happy-ending/source/voice/selection.json")
        cls.categories = cls.selection["categories"]
        cls.resolved = {
            row["string_id"]: row
            for row in BUILDER.selected_lines(
                {"categories": {name: cls.categories[name] for name in PLANS}},
                BUILDER.load(ROOT / "research/voice/panam_vo_catalog.json"),
                BUILDER.load(ROOT / "research/voice/v_vo_catalog.json"),
            )
        }

    def test_post_scene_plans_have_complete_words_and_correct_speaker_order(self):
        for name, expected in PLANS.items():
            with self.subTest(plan=name):
                actual = [(row["string_id"], row.get("speaker", "panam"), row["text"])
                          for row in self.categories[name]]
                self.assertEqual(actual, expected)
                for identifier, speaker, text in actual:
                    recording = self.resolved[identifier]
                    self.assertEqual(recording["speaker"], speaker)
                    self.assertEqual(recording["text_f"], text)
                    self.assertEqual(recording["text_m"], text)

    def test_disabling_pack_leaves_two_complete_native_responses(self):
        native = [name for name in PLANS if not any(
            row["string_id"].startswith("phe_new_") for row in self.categories[name])]
        self.assertEqual(native, ["affection_response_needed", "affection_response_together"])
        for name in native:
            self.assertEqual(len(self.categories[name]), 1)
            self.assertEqual(self.categories[name][0].get("speaker", "panam"), "panam")
        for index in range(1, 7):
            self.assertTrue(self.categories[f"affection_talk_{index}"], "retain legacy categories")

    def test_generated_emitter_flags_agree_with_recorded_speakers(self):
        text = (ROOT / "panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEVoiceBank.reds").read_text(encoding="utf-8")
        def values(name):
            body = re.search(r"func " + name + r"\(\).*?\{(.*?)\n  \}", text, re.S)
            self.assertIsNotNone(body)
            return re.findall(r"ArrayPush\(values, (.*?)\);", body.group(1))
        ids, speakers = values("Ids"), values("SpokenByV")
        self.assertEqual(len(ids), len(speakers))
        for identifier, row in self.resolved.items():
            index = ids.index(json.dumps(identifier))
            self.assertEqual(speakers[index], "true" if row["speaker"] == "v" else "false")

    def test_shipped_audio_is_the_selected_recording_for_each_v_gender(self):
        bank = ROOT / "panam-happy-ending/source/resources/r6/audioware/PanamHappyEnding"
        for identifier, row in self.resolved.items():
            variants = [("", row["file_f"])]
            if row["file_differs_by_v_gender"]:
                variants.append(("_m", row["file_m"]))
            for suffix, depot in variants:
                with self.subTest(line=identifier, variant=suffix):
                    source = (BUILDER.PACK_DIR / depot if row.get("pack") else
                              ROOT / "_work/voice/ogg" / (BUILDER.stem(depot) + ".ogg"))
                    shipped = bank / ("phe_vo_" + identifier + suffix + ".ogg")
                    self.assertTrue(source.is_file(), str(source))
                    self.assertTrue(shipped.is_file(), str(shipped))
                    self.assertEqual(hashlib.sha256(shipped.read_bytes()).digest(),
                                     hashlib.sha256(source.read_bytes()).digest())


if __name__ == "__main__":
    unittest.main()
