"""Check shipped journal/audio joins and the curated automatic dialogue data."""
import importlib.util
import json
from pathlib import Path
import re
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / 'panam-happy-ending'
spec = importlib.util.spec_from_file_location('voice_bank', ROOT / 'scripts/build-voice-bank.py')
voice = importlib.util.module_from_spec(spec)
spec.loader.exec_module(voice)


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def walk(value):
    if isinstance(value, dict):
        yield value
        for item in value.values():
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)


class ActivityResourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.selection = load(PROJECT / 'source/voice/selection.json')
        cls.epilogue = load(PROJECT / 'source/epilogue/epilogue.json')

    def test_every_activity_objective_is_in_the_generated_journal_and_localization(self):
        journal = load(PROJECT / '_build/journal/panam_happy_ending.journal.json')
        local = load(PROJECT / '_build/journal/panam_happy_ending.en-us.json')
        localized = {entry['primaryKey']: entry for entry in local['Data']['RootChunk']['root']['Data']['entries']}
        for activity in self.epilogue['activity_quests']:
            quests = [row for row in walk(journal) if row.get('$type') == 'gameJournalQuest' and row.get('id') == activity['id']]
            self.assertEqual(len(quests), 1, activity['id'])
            phases = [row for row in walk(quests[0]) if row.get('$type') == 'gameJournalQuestPhase']
            self.assertEqual([row['id'] for row in phases], ['together'])
            objectives = [row for row in walk(phases[0]) if row.get('$type') == 'gameJournalQuestObjective']
            self.assertCountEqual([row['id'] for row in objectives], [row['id'] for row in activity['objectives']])
            texts = {row['id']: row['text'] for row in activity['objectives']}
            for objective in objectives:
                key = objective['description']['value'].removeprefix('LocKey#')
                self.assertEqual(localized[key]['femaleVariant'], texts[objective['id']])

    def test_delivered_story_and_raid_lines_are_addressable_with_the_correct_speaker(self):
        records = voice.selected_lines(self.selection, voice.load(ROOT / 'research/voice/panam_vo_catalog.json'),
                                       voice.load(ROOT / 'research/voice/v_vo_catalog.json'))
        by_id = {row['string_id']: row for row in records}
        code = (PROJECT / 'source/resources/r6/scripts/PanamHappyEnding/PHEVoiceBank.reds').read_text(encoding='utf-8-sig')
        self.assertEqual([row['string_id'] for row in self.selection['categories']['tower_catchup']],
                         ['phe_new_p20', 'phe_new_p21', 'phe_new_v20', 'phe_new_p22'])
        for ident in ('phe_new_p20', 'phe_new_p21', 'phe_new_v20', 'phe_new_p22', 'phe_new_p38', 'phe_new_v30'):
            self.assertIn(ident, by_id)
            self.assertEqual(by_id[ident]['speaker'], 'v' if '_v' in ident else 'panam')
            self.assertIn('"' + ident + '"', code)
            audio = PROJECT / ('source/resources/r6/audioware/PanamHappyEnding/phe_vo_' + ident + '.ogg')
            self.assertTrue(audio.is_file(), ident)
        for category in ('home_evening', 'raid_prepare', 'quest_arrival'):
            native = [row for row in self.selection['categories'][category] if not row['string_id'].startswith('phe_new_')]
            self.assertTrue(native, category + ' has no voice-pack-off fallback')

    def test_delivery_and_concern_texts_join_the_generated_phone_and_localization(self):
        journal = load(PROJECT / '_build/journal/panam_happy_ending.journal.json')
        local = load(PROJECT / '_build/journal/panam_happy_ending.en-us.json')
        localized = {row['primaryKey']: row for row in local['Data']['RootChunk']['root']['Data']['entries']}
        for conversation in self.epilogue['life_conversations']:
            matches = [row for row in walk(journal) if row.get('$type') == 'gameJournalPhoneConversation'
                       and row.get('id') == conversation['id']]
            self.assertEqual(len(matches), 1, conversation['id'])
            messages = [row for row in walk(matches[0]) if row.get('$type') == 'gameJournalPhoneMessage']
            expected = {row['id']: row['text'] for row in conversation['messages']}
            self.assertEqual(set(expected), {conversation['id'] + '_' + str(i) for i in range(1, 5)})
            self.assertEqual({row['id'] for row in messages}, set(expected))
            for message in messages:
                key = message['text']['value'].removeprefix('LocKey#')
                self.assertEqual(localized[key]['femaleVariant'], expected[message['id']])

    def test_unmatched_lines_are_retained_without_being_automatic_reactions(self):
        retired = {
            'dir_storm': {'1711479453297463300', '1896559854225600528', '2259535803757993992'},
            'gift_food': {'1896559853269299216'},
            'gift_drink': {'2259536241056129032'},
            'celebrate': {'1854813602862407680'},
            'married': {'1790828210897080320', '1790833509292888064', '1790833304711516160', '1824067975555706880', '1708295620414722048'},
            'worried': {'1804024147639930880'},
            'morning_talk_1': {'1539042075245015040', '1692119838952648704'},
            'combat_bark': {'2248159134246674440', '1796536126265081860'},
            'kill_by_v': {'2248159134129233928'},
            'combat_end': {'2248159130421469192'},
        }
        retained = {row['string_id'] for row in self.selection['categories']['retained_context_only']}
        for category, ids in retired.items():
            selected = {row['string_id'] for row in self.selection['categories'][category]}
            self.assertFalse(selected & ids, category)
            self.assertTrue(ids <= retained, category)
        day = {row['string_id'] for row in self.selection['categories']['married_combat_end_day']}
        self.assertNotIn('phe_new_p34', day)

    def test_active_in_person_categories_exclude_finalboards_holocalls_and_roadhouse_shouts(self):
        panam_catalog = {row['string_id']: row for row in voice.load(ROOT / 'research/voice/panam_vo_catalog.json')}
        for category, entries in self.selection['categories'].items():
            if category == 'retained_context_only':
                continue
            for entry in entries:
                if entry.get('speaker') == 'v':
                    continue
                record = panam_catalog.get(entry['string_id'], {})
                subtitle = str(record.get('subtitle_file', '')).lower()
                self.assertNotIn('finalboards/fb_panam', subtitle, (category, entry['string_id']))
                self.assertNotIn('holocalls', subtitle, (category, entry['string_id']))
                self.assertNotIn('q104_01a_roadhouse_meeting', subtitle, (category, entry['string_id']))

    def test_before_we_go_choices_require_complete_voice_and_keep_reply_context(self):
        design = load(PROJECT / 'source/voice/before-we-go.json')
        categories = design['categories']
        self.assertEqual([line['speaker'] for line in categories['before_we_go_quiet']],
                         ['v', 'panam', 'v', 'panam'])
        head_out = categories['before_we_go_lead']
        fallback = categories['before_we_go_follow_v']
        self.assertEqual(head_out[0], fallback[0])
        self.assertNotEqual(head_out[1]['string_id'], fallback[1]['string_id'])
        self.assertNotIn('Come on', fallback[1]['text'])

        lines = [line for group in categories.values() for line in group]
        withheld = {line['string_id']: {**line, 'release_status': 'draft'} for line in lines}
        with patch.object(voice, 'pack_catalog', return_value=withheld):
            self.assertEqual(voice.selected_lines(design, [], []), [])
        released = categories.keys() & self.selection['categories'].keys()
        if released:
            for name in ('before_we_go_open', 'before_we_go_quiet', 'before_we_go_follow_v'):
                self.assertIn(name, released)
            for name in released:
                self.assertEqual([line['string_id'] for line in self.selection['categories'][name]],
                                 [line['string_id'] for line in categories[name]])

        preview = {ident: {**line, 'release_status': 'approved'} for ident, line in withheld.items()}
        with patch.object(voice, 'pack_catalog', return_value=preview):
            selected = voice.selected_lines(design, [], [])
        anchors = voice.resume_anchors(design, {line['string_id'] for line in selected})
        self.assertEqual(
            [(reply, anchor) for category, reply, anchor in anchors if category == 'before_we_go_quiet'],
            [(categories['before_we_go_quiet'][index]['string_id'],
              categories['before_we_go_quiet'][index - 1]['string_id']) for index in (1, 3)])

    def test_new_dialogue_keeps_distinct_aligned_resource_ids(self):
        lines = load(PROJECT / 'source/partner-presentation/lines.json')
        by_id = {row['string_id']: row for row in lines}
        for category in ('home_evening', 'raid_prepare', 'quest_arrival', 'tower_catchup'):
            for entry in self.selection['categories'][category]:
                if entry.get('speaker') == 'v':
                    continue
                self.assertIn(entry['string_id'], by_id)
        ids = {int(row['ruid']) for row in lines}
        self.assertEqual(len(ids), len(lines))
        self.assertFalse(ids & {value + 4 for value in ids})
        self.assertTrue(all(re.fullmatch(r'[fm]_[0-9A-F]{16}', row['name']) for row in lines))


if __name__ == '__main__':
    unittest.main()
