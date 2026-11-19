"""Structural and duration checks; visible lip sync still requires the game."""
import importlib.util
import hashlib
import json
import math
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('presentation', ROOT / 'scripts/prepare-partner-presentation.py')
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)
voice_spec = importlib.util.spec_from_file_location('presentation_voice_selection', ROOT / 'scripts/build-voice-bank.py')
voices = importlib.util.module_from_spec(voice_spec)
voice_spec.loader.exec_module(voices)


class PresentationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lines = p.a.load(str(p.SOURCE / 'lines.json'))
        cls.scene = p.a.load(str(p.OUT / 'phe_partner_dialogue.scene.json'))

    def test_native_scene_owns_only_panam_without_camera_or_placement(self):
        p.validate_scene(self.scene, self.lines)

    def test_moving_scene_has_only_exact_facial_lines_and_no_body_or_player_events(self):
        scene = p.a.load(str(p.OUT / 'phe_motion_speech.scene.json'))
        root = scene['Data']['RootChunk']
        self.assertEqual(root['sceneCategoryTag'], 'voiceset')
        actor = root['actors'][0]
        self.assertEqual(actor['acquisitionPlan'], 'findInWorld')
        self.assertEqual(actor['bodyCinematicAnimSets'], [])
        self.assertEqual(actor['findActorInWorldParams']['actorRef']['names'][0]['$value'],
                         'phe_motion_speech_actor')
        reached = p.a.reachable_nodes(root)
        index = p.a.scene_nodes(root)
        spoken = []
        for ident in reached:
            node = index[ident]['Data']
            for event in node.get('events', []):
                self.assertEqual(event['Data']['$type'], 'scnDialogLineEvent')
                spoken.append(event['Data']['screenplayLineId']['id'])
            serialized = json.dumps(node)
            for forbidden in ('questSetTier', 'questSetFade', 'scnCamera', 'scnPlayerSettingsEvent'):
                self.assertNotIn(forbidden, serialized)
        self.assertCountEqual(spoken, [row['itemId']['id'] for row in root['screenplayStore']['lines'][-len(self.lines):]])
        phase = p.a.load(str(p.OUT / 'phe_motion_speech.questphase.json'))
        nodes, edges = p.a.phase_graph(phase)
        self.assertIn((5, 'CutSource', 3, 'CutDestination'), edges)
        self.assertNotIn('phe_presentation_', json.dumps(phase))
        self.assertNotIn('phe_partner_dialogue', json.dumps(phase))
        lipmap = p.a.load(str(p.OUT / 'partner.lipmap.json'))['Data']['RootChunk']
        self.assertEqual(len(lipmap['scenePaths']), len(lipmap['sceneEntries']))
        self.assertIn(p.fnv(p.SCENE.replace('phe_partner_dialogue', 'phe_motion_speech')), lipmap['scenePaths'])

    def test_faces_cover_all_selected_panam_recordings(self):
        selection = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text(encoding='utf-8'))
        released = {line['string_id'] for line in voices.selected_lines(
            selection, voices.load(ROOT / 'research/voice/panam_vo_catalog.json'),
            voices.load(ROOT / 'research/voice/v_vo_catalog.json'))}
        catalog = {x['string_id']: x for x in self.lines}
        bank = ROOT / 'panam-happy-ending/source/resources/r6/audioware/PanamHappyEnding'
        for category in selection['categories']:
            for entry in selection['categories'][category]:
                if entry.get('speaker') == 'v':
                    continue
                ident = entry['string_id']
                if ident not in released:
                    # Quarantined takes retain authoring metadata, but must not
                    # become required audio just to validate the facial bank.
                    self.assertFalse((bank / ('phe_vo_' + ident + '.ogg')).exists())
                    continue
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
        manifest = p.a.load(str(p.SOURCE / 'silent-wems.json'))
        expected_names = set()
        for line in self.lines:
            for gender in ('female', 'male'):
                path = p.ARCHIVE / Path(p.LOCAL + '\\vo\\panam_' + p.variant(line, gender, 'name').lower() + '.wem')
                expected_names.add(path.name)
                data = path.read_bytes()
                # Independently parse the encoded clock, not the generator's
                # helper. The previous 44-byte PCM WAV header is not a WEM.
                self.assertEqual((data[:4], data[8:12]), (b'RIFF', b'WAVE'))
                self.assertEqual(struct.unpack_from('<I', data, 4)[0] + 8, len(data))
                offset, chunks = 12, {}
                while offset + 8 <= len(data):
                    name, size = struct.unpack_from('<4sI', data, offset)
                    self.assertLessEqual(offset + 8 + size, len(data))
                    chunks[name] = data[offset + 8:offset + 8 + size]
                    if name == b'data':
                        # Native WEM ends exactly at data, including odd sizes.
                        # A WAV-style pad makes WolvenKit's WEM decoder fail.
                        self.assertEqual(offset + 8 + size, len(data))
                    offset += 8 + size + (size & 1)
                fmt = chunks[b'fmt ']
                self.assertEqual(len(fmt), 0x42)
                self.assertEqual(struct.unpack_from('<HHI', fmt), (0xFFFF, 1, 24000))
                samples = struct.unpack_from('<I', fmt, 0x18)[0]
                self.assertEqual(samples, math.ceil(p.variant(line, gender, 'duration') * 24000))
                self.assertLessEqual(abs(samples / 24000 - p.variant(line, gender, 'duration')), 1 / 24000)
                self.assertGreater(len(chunks[b'data']), 0)
                record = manifest['files'][path.name]
                self.assertEqual(record['samples'], samples)
                self.assertEqual(record['sha256'], hashlib.sha256(data).hexdigest())
        self.assertEqual(set(manifest['files']), expected_names)

    def test_odd_and_even_native_containers_survive_encoder_normalization(self):
        kinds = set()
        for path in (p.ARCHIVE / Path(p.LOCAL + r'\vo')).glob('*.wem'):
            data = path.read_bytes()
            # All preceding native chunks are even-sized, so file parity is
            # the terminal data parity. Exercise real encoded packet streams.
            odd = len(data) & 1
            kinds.add(odd)
            self.assertEqual(p.native_wem_container(data), data)
            if odd:
                padded = bytearray(data + b'\0')
                struct.pack_into('<I', padded, 4, len(padded) - 8)
                with self.assertRaisesRegex(ValueError, 'unpadded'):
                    p.wem_info(padded)
                normalized = p.native_wem_container(padded)
                self.assertEqual(normalized, data)
                self.assertEqual(p.wem_info(normalized), p.wem_info(data))
        self.assertEqual(kinds, {0, 1})

    def test_renamed_pcm_wave_is_rejected_as_a_native_voice_resource(self):
        samples = bytes(16000 * 2)
        fmt = struct.pack('<HHIIHH', 1, 1, 16000, 32000, 2, 16)
        body = b'fmt ' + struct.pack('<I', len(fmt)) + fmt + b'data' + struct.pack('<I', len(samples)) + samples
        old_placeholder = b'RIFF' + struct.pack('<I', len(body) + 4) + b'WAVE' + body
        with self.assertRaisesRegex(ValueError, 'Wwise Vorbis'):
            p.wem_info(old_placeholder)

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
        mitch=ROOT/'panam-happy-ending/source/mitch-call/lines.json'
        extra=len(json.loads(mitch.read_text())) if mitch.is_file() else 0
        self.assertEqual(len(vo), len(self.lines)+extra)
        self.assertEqual(len(subs), len(self.lines)+extra)
        for line, audio, subtitle in zip(self.lines, vo, subs):
            self.assertEqual(line['ruid'], audio['stringId'])
            self.assertEqual(line['ruid'], subtitle['stringId'])
            for gender in ('female', 'male'):
                self.assertEqual(subtitle[gender + 'Variant'], p.variant(line, gender, 'text'))
                self.assertEqual(audio[gender + 'ResPath']['DepotPath']['$value'],
                                 p.LOCAL + '\\vo\\panam_' + p.variant(line, gender, 'name').lower() + '.wem')
            self.assertGreaterEqual(line['duration'], max(p.variant(line, g, 'duration') for g in ('female', 'male')))

    def test_mitch_localization_joins_only_its_native_speaker_and_exact_new_lines(self):
        source=ROOT/'panam-happy-ending/source/mitch-call/lines.json'
        if not source.is_file():return
        lines=json.loads(source.read_text())
        vo=p.a.load(str(p.OUT/'partner_voiceover.json.json'))['Data']['RootChunk']['root']['Data']['entries']
        subs=p.a.load(str(p.OUT/'partner_subtitles.json.json'))['Data']['RootChunk']['root']['Data']['entries']
        by_vo={x['stringId']:x for x in vo};by_sub={x['stringId']:x for x in subs}
        mapping=p.a.load(str(p.OUT/'partner.lipmap.json'))['Data']['RootChunk']
        self.assertNotIn(p.fnv(r'ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch.scene'),mapping['scenePaths'])
        for row in lines:
            self.assertEqual(by_sub[row['ruid']]['femaleVariant'],row['text'])
            self.assertEqual(by_sub[row['ruid']]['maleVariant'],row['text'])
            for gender in ('female','male'):
                audio=by_vo[row['ruid']][gender+'ResPath']['DepotPath']['$value']
                self.assertEqual(audio,r'panam_happy_ending\localization\en-us\mitch\vo\mitch_'+row['name'].lower()+'.wem')
                info=p.wem_info((p.ARCHIVE/audio).read_bytes())
                self.assertLess(abs(info['samples']/info['sample_rate']-row['duration']),1/24000+.000001)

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
