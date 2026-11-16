"""Check the shipped date resources against native side effects and real joins."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / 'panam-happy-ending'
spec = importlib.util.spec_from_file_location('outings', ROOT / 'scripts/prepare-outings.py')
outings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(outings)


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


class OutingResourceTests(unittest.TestCase):
    def test_practice_prop_cannot_write_the_native_shooting_quest(self):
        native = load(ROOT / 'research/outings/cct_dtn_guns_01_target.ent.json')
        self.assertTrue(any(n.get('$type') == 'FactsDeviceOperation' for n in outings.walk(native)),
                        'negative control must contain the native quest-write operation')
        generated = outings.sanitize(native)
        packed = load(PROJECT / '_build/outings/roundtrip/practice_target.ent.json')
        for label, doc in [('authored', generated), ('serialized', packed)]:
            with self.subTest(resource=label):
                nodes = list(outings.walk(doc))
                self.assertFalse(any(n.get('$type') in ('FactsDeviceOperation', 'SFactOperationData', 'HitOperationsTrigger') for n in nodes))
                devices = [n for n in nodes if n.get('$type') == 'GenericDevice']
                self.assertTrue(devices)
                self.assertTrue(all(n['killRewardDisabled'] == 1 and n['durabilityType'] == 'INVULNERABLE' for n in devices))
                controllers = [n for n in nodes if n.get('$type') == 'GenericDeviceControllerPS']
                self.assertEqual(len(controllers), 1)
                controller = controllers[0]
                self.assertEqual(controller['deviceOperationsSetup']['Data']['operations'], [])
                self.assertEqual(controller['deviceOperationsSetup']['Data']['triggers'], [])
                self.assertEqual((controller['blockSecurityWakeUp'], controller['disableQuickHacks']), (1, 1))

    def test_each_owned_plan_has_its_own_complete_journal_objectives(self):
        journal = load(PROJECT / '_build/journal/panam_happy_ending.journal.json')
        for kind in ('out_beach', 'out_bar', 'out_range', 'private'):
            quests = [n for n in outings.walk(journal) if n.get('$type') == 'gameJournalQuest' and n.get('id') == 'phe_' + kind]
            self.assertEqual(len(quests), 1, kind)
            objectives = [n['id'] for n in outings.walk(quests[0]) if n.get('$type') == 'gameJournalQuestObjective']
            self.assertCountEqual(objectives, ['arrive', 'share', 'finish'])

    def test_all_date_dialogue_is_shipped_with_native_presentation(self):
        selection = load(PROJECT / 'source/voice/selection.json')['categories']
        index = load(PROJECT / 'source/partner-presentation/lines.json')
        # Schema is checked below against the actual table, so missing facial
        # support cannot silently turn a new date into unanimated raw audio.
        ids = {n.get('string_id') for n in outings.walk(index) if 'string_id' in n}
        for category in ('date_beach_arrival', 'date_bar_arrival', 'date_range_arrival', 'date_finish', 'private_invite', 'private_after'):
            rows = selection[category]
            self.assertTrue(any(not row['string_id'].startswith('phe_new_') for row in rows), category)
            for row in rows:
                ident = row['string_id']
                self.assertTrue((PROJECT / ('source/resources/r6/audioware/PanamHappyEnding/phe_vo_' + ident + '.ogg')).is_file(), ident)
                if row.get('speaker') != 'v':
                    self.assertIn(ident, ids, ident)


if __name__ == '__main__':
    unittest.main(verbosity=2)
