"""Check date journal and voice joins, including retired-save compatibility."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / 'panam-happy-ending'


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def walk(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


class OutingResourceTests(unittest.TestCase):
    def test_each_owned_plan_has_its_own_complete_journal_objectives(self):
        journal = load(PROJECT / '_build/journal/panam_happy_ending.journal.json')
        # Retain the retired descriptor so old active objectives can be hidden.
        for kind in ('out_beach', 'out_bar', 'out_range', 'private'):
            quests = [n for n in walk(journal) if n.get('$type') == 'gameJournalQuest'
                      and n.get('id') == 'phe_' + kind]
            self.assertEqual(len(quests), 1, kind)
            objectives = [n['id'] for n in walk(quests[0])
                          if n.get('$type') == 'gameJournalQuestObjective']
            self.assertCountEqual(objectives, ['arrive', 'share', 'finish'])

    def test_all_date_dialogue_is_shipped_with_native_presentation(self):
        selection = load(PROJECT / 'source/voice/selection.json')['categories']
        index = load(PROJECT / 'source/partner-presentation/lines.json')
        ids = {n.get('string_id') for n in walk(index) if 'string_id' in n}
        for category in ('date_beach_arrival', 'date_bar_arrival', 'date_finish',
                         'private_invite', 'private_after'):
            rows = selection[category]
            self.assertTrue(any(not row['string_id'].startswith('phe_new_') for row in rows), category)
            for row in rows:
                ident = row['string_id']
                self.assertTrue((PROJECT / ('source/resources/r6/audioware/PanamHappyEnding/phe_vo_'
                                             + ident + '.ogg')).is_file(), ident)
                if row.get('speaker') != 'v':
                    self.assertIn(ident, ids, ident)

    def test_retired_practice_target_is_not_shipped_or_rebuilt(self):
        self.assertFalse((PROJECT / 'source/archive/panam_happy_ending/entities/practice_target.ent').exists())
        self.assertFalse((ROOT / 'scripts/prepare-outings.py').exists())
        self.assertFalse((ROOT / 'scripts/prepare-outings.ps1').exists())
        outings = (PROJECT / 'source/resources/r6/scripts/PanamHappyEnding/PHEOutings.reds').read_text()
        self.assertNotIn('@wrapMethod(Device)', outings)
        self.assertNotIn('out_range', outings)


if __name__ == '__main__':
    unittest.main(verbosity=2)
