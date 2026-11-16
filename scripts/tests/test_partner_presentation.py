"""Structural and duration checks; visible lip sync still requires the game."""
import importlib.util
import json
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('presentation', ROOT / 'scripts/prepare-partner-presentation.py')
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)


class PresentationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lines = p.a.load(str(p.SOURCE / 'lines.json'))
        cls.scene = p.a.load(str(p.OUT / 'phe_partner_dialogue.scene.json'))

    def test_native_scene_owns_only_panam_without_camera_or_placement(self):
        p.validate_scene(self.scene, self.lines)

    def test_standing_dialogue_faces_cover_the_selected_panam_recordings(self):
        selection = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text(encoding='utf-8'))
        catalog = {x['string_id']: x for x in self.lines}
        bank = ROOT / 'panam-happy-ending/source/resources/r6/audioware/PanamHappyEnding'
        for category in ('commitment', 'epilogue_leave', 'epilogue_road', 'epilogue_welcome',
                         'partner_job_gig', 'partner_job_ncpd', 'partner_job_story',
                         'greeting', 'morning', 'night', 'reunion',
                         'married_morning', 'married_night', 'married_reunion', 'cold',
                         'home_evening', 'raid_prepare', 'quest_arrival', 'tower_catchup'):
            for entry in selection['categories'][category]:
                if entry.get('speaker') == 'v':
                    continue
                ident = entry['string_id']
                self.assertIn(ident, catalog)
                # Male V uses the dedicated recording when present. Read its
                # actual Vorbis sample rate and final granule, independently
                # of the facial generator's frame count.
                # Legacy structured talks target male V. Newly extended rows
                # explicitly declare female timing and validate both takes.
                genders = ('female', 'male') if 'female_duration' in catalog[ident] else ('male',)
                for gender in genders:
                    audio = bank / ('phe_vo_' + ident + ('_m' if gender == 'male' else '') + '.ogg')
                    if not audio.exists():
                        audio = bank / ('phe_vo_' + ident + '.ogg')
                    padding = p.variant(catalog[ident], gender, 'duration') - self.ogg_duration(audio)
                    self.assertGreaterEqual(padding, -0.00001, (ident, gender))
                    self.assertLessEqual(padding, 2/30 + 0.00001, (ident, gender))

    def ogg_duration(self, audio):
        data = audio.read_bytes()
        at, sample_rate, granule = 0, None, 0
        while at < len(data):
            self.assertEqual(data[at:at+4], b'OggS')
            segments = data[at+26]
            body = at + 27 + segments
            if data[body:body+7] == b'\x01vorbis':
                sample_rate = struct.unpack_from('<I', data, body+12)[0]
            value = struct.unpack_from('<Q', data, at+6)[0]
            if value != 0xFFFFFFFFFFFFFFFF:
                granule = max(granule, value)
            at = body + sum(data[at+27:body])
        self.assertIsNotNone(sample_rate)
        return granule / sample_rate

    def test_all_resource_joins_use_distinct_aligned_ids(self):
        ids = {int(x['ruid']) for x in self.lines}
        self.assertEqual(len(ids), len(self.lines))
        self.assertTrue(all(x & 3 == 0 for x in ids))
        self.assertFalse(ids & {x + 4 for x in ids})
        scene_lines = self.scene['Data']['RootChunk']['screenplayStore']['lines'][-len(ids):]
        for source, target in zip(self.lines, scene_lines):
            self.assertEqual(source['ruid'], target['locstringId']['ruid'])
            self.assertEqual(p.variant(source, 'female', 'name'), target['femaleLipsyncAnimationName']['$value'])
            self.assertEqual(p.variant(source, 'male', 'name'), target['maleLipsyncAnimationName']['$value'])

    def test_native_screenplay_references_index_the_exact_line_table(self):
        root = self.scene['Data']['RootChunk']
        lines = root['screenplayStore']['lines']
        for index, line in enumerate(lines):
            self.assertEqual(line['itemId']['id'] >> 8, index)
        for node in root['sceneGraph']['Data']['graph']:
            for event in node.get('Data', {}).get('events', []):
                data = event['Data']
                if data['$type'] != 'scnDialogLineEvent':
                    continue
                value = data['screenplayLineId']['id']
                self.assertLess(value >> 8, len(lines))
                self.assertEqual(lines[value >> 8]['itemId']['id'], value)

    def test_silent_native_audio_has_exact_bounded_duration(self):
        for line in self.lines:
            for gender in ('female', 'male'):
                path = p.ARCHIVE / Path(p.LOCAL + '\\vo\\panam_' + p.variant(line, gender, 'name').lower() + '.wem')
                data = path.read_bytes()
                self.assertEqual((data[:4], data[8:16], data[36:40]), (b'RIFF', b'WAVEfmt ', b'data'))
                self.assertEqual(struct.unpack_from('<HHIIHH', data, 20), (1, 1, 16000, 32000, 2, 16))
                length = struct.unpack_from('<I', data, 40)[0]
                self.assertEqual(len(data) - 44, length)
                self.assertLessEqual(abs(length / 32000 - p.variant(line, gender, 'duration')), 1 / 16000)
                self.assertFalse(any(data[44:]))

    def test_packaged_facial_clips_match_panam_rig_and_line_durations(self):
        data = p.a.load(str(p.OUT / 'roundtrip/panam.anims.json'))['Data']['RootChunk']
        self.assertEqual(data['rig']['DepotPath']['$value'],
                         r'base\characters\main_npc\panam\h0_001_wa_c__panam\h0_001_wa_c__panam_skeleton.rig')
        animations = [x['Data']['animation']['Data'] for x in data['animations']]
        names = {p.variant(line, gender, 'name') for line in self.lines for gender in ('female', 'male')}
        by_name = {x['name']['$value']: x for x in animations}
        self.assertEqual(len(by_name), len(animations))
        native = p.a.load(str(p.SOURCE / 'native-clips.json'))
        self.assertEqual(set(by_name), names | set(native))
        original = p.a.load(str(ROOT / 'research/scenes/panam_default.scene.json'))['Data']['RootChunk']
        retained = {x['femaleLipsyncAnimationName']['$value'] for x in original['screenplayStore']['lines'] if x['speaker']['id'] in (0, 1)}
        self.assertTrue(retained <= set(native))
        for line in self.lines:
            for gender in ('female', 'male'):
                animation = by_name[p.variant(line, gender, 'name')]
                self.assertEqual(animation['animationType'], 'AdditiveFromRefPose')
                buffer = animation['animBuffer']['Data']
                self.assertEqual((buffer['numJoints'], buffer['numTracks']), (344, 414))
                self.assertGreater(buffer['numTrackKeys'], 0)
                self.assertLess(abs(p.variant(line, gender, 'duration') - animation['duration'] - 1 / 30), 0.00001)

    def test_gender_variants_join_audio_subtitles_and_facial_names(self):
        vo = p.a.load(str(p.OUT / 'partner_voiceover.json.json'))['Data']['RootChunk']['root']['Data']['entries']
        subs = p.a.load(str(p.OUT / 'partner_subtitles.json.json'))['Data']['RootChunk']['root']['Data']['entries']
        for line, audio, subtitle in zip(self.lines, vo, subs):
            self.assertEqual(line['ruid'], audio['stringId'])
            self.assertEqual(line['ruid'], subtitle['stringId'])
            for gender in ('female', 'male'):
                self.assertEqual(subtitle[gender + 'Variant'], p.variant(line, gender, 'text'))
                self.assertEqual(audio[gender + 'ResPath']['DepotPath']['$value'],
                                 p.LOCAL + '\\vo\\panam_' + p.variant(line, gender, 'name').lower() + '.wem')
            self.assertGreaterEqual(line['duration'], max(p.variant(line, g, 'duration') for g in ('female', 'male')))

    def test_phase_has_one_cleanup_loop_and_no_player_presentation(self):
        d = p.a.load(str(p.OUT / 'phe_partner_dialogue.questphase.json'))
        nodes, edges = p.a.phase_graph(d)
        self.assertNotIn('Fade', json.dumps(d))
        self.assertNotIn('Tier', json.dumps(d))
        self.assertIn((12, 'Out', 1, 'In'), edges)
        self.assertIn((5, 'CutSource', 3, 'CutDestination'), edges)
        self.assertEqual(nodes[21]['condition']['Data']['type']['Data']['value'], 1)

    def test_every_native_resource_roundtrips_without_semantic_changes(self):
        for built in p.OUT.glob('*.json'):
            original = p.a.load(str(built))
            readback = p.a.load(str(p.OUT / 'roundtrip' / built.name))
            # Native serialization can renumber handle IDs and represent floats as float32.
            if built.name.endswith('.questphase.json'):
                self.assertEqual(p.a.phase_graph(original)[1], p.a.phase_graph(readback)[1])
                # Cyclic quest sockets cannot be recursively inlined.
                p.a.renumber_handles(original)
                p.a.renumber_handles(readback)
                left, right = p.a.float32(original['Data']), p.a.float32(readback['Data'])
            else:
                left = p.a.float32(p.a.inline_handles(original)['Data'])
                right = p.a.float32(p.a.inline_handles(readback)['Data'])
            difference = p.a.first_difference(left, right, built.name)
            self.assertFalse(difference, difference)


if __name__ == '__main__':
    unittest.main()
