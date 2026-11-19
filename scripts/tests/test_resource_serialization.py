"""Exercise converter failures without running WolvenKit on game resources."""
from pathlib import Path
import json
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'serialize-resources.ps1'


class ResourceSerializationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='phe-resource-export-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / 'source'
        self.source.mkdir()
        self.output = self.root / 'output'
        self.output.mkdir()
        self.calls = self.root / 'calls.jsonl'

    def convert(self, mode='valid'):
        stub = self.root / 'converter.ps1'
        log = str(self.calls).replace("'", "''")
        stub.write_text("""param([Parameter(ValueFromRemainingArguments = $true)][string[]] $Arguments)
if ($Arguments[0] -ne 'cr2w' -or -not (Test-Path -LiteralPath $Arguments[1] -PathType Leaf)) {
    throw 'Converter must receive one resource file.'
}
Add-Content -LiteralPath 'LOG_PATH' -Value ($Arguments | ConvertTo-Json -Compress)
$directory = $Arguments[[Array]::IndexOf($Arguments, '--outpath') + 1]
$path = Join-Path $directory ((Split-Path -Leaf $Arguments[1]) + '.json')
BODY
""".replace('LOG_PATH', log).replace('BODY', {
            'valid': "Set-Content -LiteralPath $path -Value '{\"Data\":{\"RootChunk\":{\"actors\":[]}}}'; exit 0",
            'missing': 'exit 0',
            'empty': "Set-Content -LiteralPath $path -Value '' -NoNewline; exit 0",
            'malformed': "Set-Content -LiteralPath $path -Value '{'; exit 0",
            'no_root': "Set-Content -LiteralPath $path -Value '{}'; exit 0",
            'failed': "Set-Content -LiteralPath $path -Value '{\"Data\":{\"RootChunk\":{}}}'; exit 7",
        }[mode]), encoding='utf-8')
        return subprocess.run([shutil.which('pwsh') or 'pwsh', '-NoProfile', '-File', str(SCRIPT),
                               '-SourceDirectory', str(self.source), '-OutputDirectory', str(self.output),
                               '-WolvenKitScript', str(stub)], capture_output=True, text=True, timeout=30)

    def test_separate_resources_are_exported_with_their_relative_paths(self):
        for name in ('scene/panam.scene', 'speech/panam.anims', 'speech/silence.wem'):
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'fixture')
        result = self.convert()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = [json.loads(line) for line in self.calls.read_text(encoding='utf-8-sig').splitlines()]
        self.assertEqual({Path(args[1]).suffix for args in calls}, {'.scene', '.anims'})
        self.assertEqual(len(calls), 2)
        for name in ('scene/panam.scene.json', 'speech/panam.anims.json'):
            self.assertIn('RootChunk', json.loads((self.output / name).read_text(encoding='utf-8-sig'))['Data'])
        self.assertFalse((self.output / 'speech/silence.wem.json').exists())

    def test_success_exit_with_missing_empty_or_invalid_output_is_rejected(self):
        (self.source / 'panam.scene').write_bytes(b'fixture')
        for mode in ('missing', 'empty', 'malformed', 'no_root'):
            with self.subTest(mode=mode):
                # A valid file left by a previous run must never mask a failure.
                (self.output / 'panam.scene.json').write_text('{"Data":{"RootChunk":{}}}', encoding='utf-8')
                result = self.convert(mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('panam.scene', result.stderr)

    def test_failed_converter_is_rejected_even_with_a_valid_output_file(self):
        (self.source / 'panam.scene').write_bytes(b'fixture')
        result = self.convert('failed')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('failed to serialize panam.scene', result.stderr)


if __name__ == '__main__':
    unittest.main(verbosity=2)
