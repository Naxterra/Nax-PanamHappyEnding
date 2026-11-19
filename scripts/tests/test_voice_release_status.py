"""Exercise release gating through the real bank generator and its output files."""
from pathlib import Path
from types import SimpleNamespace
import importlib.util
import json
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('voice_builder', ROOT / 'scripts/build-voice-bank.py')
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class VoiceReleaseTests(unittest.TestCase):
    def fixture(self, root):
        pack = root / 'pack'
        pack.mkdir()
        lines = []
        for suffix, status in [('old', 'established'), ('yes', 'approved'), ('draft', 'draft'), ('bad', 'rejected'), ('unset', None)]:
            ident = 'phe_new_' + suffix
            line = dict(string_id=ident, speaker='panam', file_f=ident+'.ogg', file_m=ident+'.ogg',
                        file_differs_by_v_gender=False, text_f=suffix, text_m=suffix)
            if status is not None:
                line['release_status'] = status
            lines.append(line)
            # Deliberately no file for excluded takes: they must never be read/copied.
            if status in {'established', 'approved'}:
                (pack / (ident+'.ogg')).write_bytes(b'fixture audio '+suffix.encode())
        (pack / 'pack.json').write_text(json.dumps(dict(lines=lines)))
        selection = dict(test_line='phe_new_old', variant_test_line='phe_new_yes', categories={
            'mixed': [dict(string_id=line['string_id']) for line in lines],
            'excluded_only': [dict(string_id='phe_new_bad'), dict(string_id='phe_new_draft')],
        })
        (root / 'selection.json').write_text(json.dumps(selection))
        (root / 'catalog.json').write_text('[]')
        (root / 'ogg').mkdir()
        args = SimpleNamespace(selection=root/'selection.json', catalog=root/'catalog.json', v_catalog=root/'catalog.json',
                               ogg_dir=root/'ogg', bank_dir=root/'bank', reds_out=root/'bank.reds')
        return pack, lines, selection, args

    def test_excluded_takes_never_reach_audio_manifest_or_runtime_categories(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            pack, _, _, args = self.fixture(root)
            with patch.object(builder, 'PACK_DIR', pack):
                self.assertEqual(builder.command_generate(args), 0)
            self.assertEqual({p.name for p in args.bank_dir.iterdir()}, {
                'phe_vo_phe_new_old.ogg', 'phe_vo_phe_new_yes.ogg', 'PanamHappyEnding.yaml'})
            for path in (args.reds_out, args.bank_dir/'PanamHappyEnding.yaml'):
                text = path.read_text()
                self.assertNotIn('phe_new_bad', text)
                self.assertNotIn('phe_new_draft', text)
                self.assertNotIn('phe_new_unset', text)
                self.assertIn('phe_new_old', text)
                self.assertIn('phe_new_yes', text)
            # Missing category assets must deactivate an encounter, not leave dangling IDs.
            reds = args.reds_out.read_text()
            branch = reds.split('if Equals(name, n"excluded_only") {', 1)[1].split('}', 1)[0]
            self.assertNotIn('ArrayPush', branch)

    def test_unknown_status_fails_before_existing_outputs_change(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            pack, lines, _, args = self.fixture(root)
            lines[0]['release_status'] = 'appproved'
            (pack/'pack.json').write_text(json.dumps(dict(lines=lines)))
            args.bank_dir.mkdir()
            (args.bank_dir/'sentinel').write_bytes(b'keep')
            args.reds_out.write_bytes(b'keep table')
            with patch.object(builder, 'PACK_DIR', pack), self.assertRaisesRegex(SystemExit, 'unknown release status'):
                builder.command_generate(args)
            self.assertEqual((args.bank_dir/'sentinel').read_bytes(), b'keep')
            self.assertEqual(args.reds_out.read_bytes(), b'keep table')

    def test_original_invitation_does_not_release_unapproved_reply_recordings(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            pack, _, selection, args = self.fixture(root)
            ident = '1683550880178003968'
            native = dict(string_id=ident, file_f=r'base\localization\en-us\vo\panam_native_invite.wem',
                          file_m=r'base\localization\en-us\vo\panam_native_invite.wem',
                          file_differs_by_v_gender=False, text_f='V, do you have a moment?',
                          text_m='V, do you have a moment?')
            args.catalog.write_text(json.dumps([native]))
            source = args.ogg_dir / 'panam_native_invite.ogg'
            source.write_bytes(b'original recording fixture')
            selection['categories'].update(
                roadside_invite=[dict(string_id=ident, text=native['text_f'])],
                roadside_routes=[dict(string_id='phe_new_draft'), dict(string_id='phe_new_bad')])
            args.selection.write_text(json.dumps(selection))
            with patch.object(builder, 'PACK_DIR', pack):
                self.assertEqual(builder.command_generate(args), 0)
            self.assertEqual((args.bank_dir / ('phe_vo_' + ident + '.ogg')).read_bytes(), source.read_bytes())
            table = args.reds_out.read_text()
            invitation = table.split('if Equals(name, n"roadside_invite") {', 1)[1].split('}', 1)[0]
            replies = table.split('if Equals(name, n"roadside_routes") {', 1)[1].split('}', 1)[0]
            self.assertIn('"' + ident + '"', invitation)
            self.assertNotIn('ArrayPush', replies)
            for blocked in ('phe_new_draft', 'phe_new_bad'):
                self.assertNotIn(blocked, table)
                self.assertFalse((args.bank_dir / ('phe_vo_' + blocked + '.ogg')).exists())

    def test_rebuild_preserves_the_independent_call_bank_and_removes_stale_owned_audio(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            pack, _, _, args = self.fixture(root)
            args.bank_dir.mkdir()
            sidecars = {'MitchHappyCall.yaml': b'call manifest', 'phe_mitch_tower_03.ogg': b'call recording'}
            for name, data in sidecars.items():
                (args.bank_dir/name).write_bytes(data)
            (args.bank_dir/'phe_vo_removed.ogg').write_bytes(b'stale owned recording')
            with patch.object(builder, 'PACK_DIR', pack):
                self.assertEqual(builder.command_generate(args), 0)
            for name, data in sidecars.items():
                self.assertEqual((args.bank_dir/name).read_bytes(), data)
            self.assertFalse((args.bank_dir/'phe_vo_removed.ogg').exists())

    def test_current_exclusions_are_absent_from_the_shipping_bank(self):
        pack = builder.pack_catalog()
        excluded = {key for key, line in pack.items() if line.get('release_status', 'draft') in {'draft', 'rejected'}}
        self.assertTrue(excluded, 'Expected explicitly quarantined takes')
        bank = ROOT / 'panam-happy-ending/source/resources/r6/audioware/PanamHappyEnding'
        table = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEVoiceBank.reds').read_text()
        manifest = (bank/'PanamHappyEnding.yaml').read_text()
        for ident in excluded:
            self.assertTrue(ident not in table, f'{ident} still occurs in the shipping table')
            self.assertTrue(ident not in manifest, f'{ident} still occurs in the shipping manifest')
            self.assertFalse((bank/(builder.ENTRY_PREFIX+ident+'.ogg')).exists())


if __name__ == '__main__':
    unittest.main()
