"""Check camp geometry and journal joins without claiming native actor playback."""
import json
import math
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / "panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding"


def vector_return(file, method):
    text = (SCRIPTS / file).read_text(encoding="utf-8-sig")
    found = re.search(r"func\s+" + method + r"\(\)\s*->\s*Vector4\s*\{\s*return new Vector4\(([^)]+)\)", text)
    if not found:
        raise AssertionError(f"Missing camp geometry: {method}")
    return tuple(float(value.strip()) for value in found[1].split(","))[:3]


class CampMeetingTests(unittest.TestCase):
    def test_resident_at_original_marker_does_not_block_quiet_meeting_area(self):
        meeting = vector_return("PHEPartner.reds", "MeetingPosition")
        resident = vector_return("PHETowerArrival.reds", "MarkerPosition")
        source = (SCRIPTS / "PHECompanion.reds").read_text(encoding="utf-8-sig")
        found = re.search(r"func NativePanamActivityRadius\(\) -> Float\s*\{\s*return ([0-9.]+);", source)
        self.assertIsNotNone(found)
        radius = float(found[1])
        # V can stand anywhere in the five-metre meeting area. Its closest
        # edge must stay outside the resident's local exclusion radius.
        self.assertGreater(math.dist(meeting[:2], resident[:2]) - 5.0, radius)

    def test_evening_morning_and_commitment_pins_lead_to_scripted_meeting(self):
        meeting = vector_return("PHEPartner.reds", "MeetingPosition")
        marker = vector_return("PHETowerArrival.reds", "MarkerPosition")
        path = ROOT / "panam-happy-ending/source/epilogue/epilogue.json"
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        checked = []
        for section in ("quest", "partner_quest"):
            for objective in data[section]["objectives"]:
                if "markerOffset" not in objective:
                    continue
                offset = objective["markerOffset"]
                pin = (marker[0] + offset[0], marker[1] + offset[1])
                self.assertLess(math.dist(pin, meeting[:2]), 0.01, objective["id"])
                checked.append(objective["id"])
        self.assertCountEqual(checked, ["campfire", "meet_panam_quiet", "evening_at_camp", "morning_after"])


if __name__ == "__main__":
    unittest.main()
