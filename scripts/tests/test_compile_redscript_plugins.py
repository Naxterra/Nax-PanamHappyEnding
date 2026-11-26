import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT_PATH = Path(__file__).resolve().parents[1] / "compile-redscript.ps1"


def _write_file(path: Path, text: str = "// test\n") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def _run_plugin_filter(game_dir: Path, game_version: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [
            "pwsh",
            "-NoProfile",
            "-File",
            str(SCRIPT_PATH),
            "-GameDirectory",
            str(game_dir),
            "-GameVersionOverride",
            game_version,
            "-PrintPluginPathsOnly",
        ],
        capture_output=True,
        text=True,
        check=False,
    )


class CompileRedscriptPluginFilterTests(unittest.TestCase):
    """Tests RedFunctions version-marker selection in compile-redscript.ps1."""

    def test_game_250_selects_only_2_50_redfunctions_marker_and_keeps_other_plugins(self) -> None:
        """Selects only RedFunctions 2_50 alongside other plugin scripts for Cyberpunk 2.5."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            rf_231 = root / "red4ext/plugins/RedFunctions/scripts/game/2_31/RedFunctions_Game231.reds"
            rf_250 = root / "red4ext/plugins/RedFunctions/scripts/game/2_50/RedFunctions_Game250.reds"
            codeware = root / "red4ext/plugins/Codeware/Scripts/Codeware.reds"
            _write_file(rf_231)
            _write_file(rf_250)
            _write_file(codeware)

            res = _run_plugin_filter(root, "2.5")
            self.assertEqual(res.returncode, 0, res.stderr or res.stdout)
            lines = {Path(line.strip()).resolve() for line in res.stdout.splitlines() if line.strip()}
            self.assertEqual(lines, {rf_250.resolve(), codeware.resolve()})

    def test_game_231_selects_only_2_31_redfunctions_marker_and_keeps_other_plugins(self) -> None:
        """Selects only RedFunctions 2_31 alongside other plugin scripts for Cyberpunk 2.31."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            rf_231 = root / "red4ext/plugins/RedFunctions/scripts/game/2_31/RedFunctions_Game231.reds"
            rf_250 = root / "red4ext/plugins/RedFunctions/scripts/game/2_50/RedFunctions_Game250.reds"
            archivexl = root / "red4ext/plugins/ArchiveXL/Scripts/ArchiveXL.reds"
            _write_file(rf_231)
            _write_file(rf_250)
            _write_file(archivexl)

            res = _run_plugin_filter(root, "2.31")
            self.assertEqual(res.returncode, 0, res.stderr or res.stdout)
            lines = {Path(line.strip()).resolve() for line in res.stdout.splitlines() if line.strip()}
            self.assertEqual(lines, {rf_231.resolve(), archivexl.resolve()})

    def test_missing_redfunctions_plugin_keeps_all_other_plugin_scripts(self) -> None:
        """Keeps all plugin scripts when RedFunctions is absent."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archivexl = root / "red4ext/plugins/ArchiveXL/Scripts/ArchiveXL.reds"
            tweakxl = root / "red4ext/plugins/TweakXL/Scripts/TweakXL.reds"
            _write_file(archivexl)
            _write_file(tweakxl)

            res = _run_plugin_filter(root, "2.5")
            self.assertEqual(res.returncode, 0, res.stderr or res.stdout)
            lines = {Path(line.strip()).resolve() for line in res.stdout.splitlines() if line.strip()}
            self.assertEqual(lines, {archivexl.resolve(), tweakxl.resolve()})

    def test_unmatched_game_version_with_multiple_redfunctions_markers_fails_clearly(self) -> None:
        """Fails explicitly instead of mixing markers when the game version has no RedFunctions folder."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_file(root / "red4ext/plugins/RedFunctions/scripts/game/2_31/RedFunctions_Game231.reds")
            _write_file(root / "red4ext/plugins/RedFunctions/scripts/game/2_50/RedFunctions_Game250.reds")

            res = _run_plugin_filter(root, "2.99")
            self.assertNotEqual(res.returncode, 0)
            combined = res.stdout + res.stderr
            self.assertIn("2.99", combined)

    def test_blank_exe_product_version_fails_with_clear_parse_error(self) -> None:
        """Fails with a clear version-parse message when Cyberpunk2077.exe has no ProductVersion metadata."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_file(root / "bin/x64/Cyberpunk2077.exe", "")
            _write_file(root / "red4ext/plugins/RedFunctions/scripts/game/2_31/RedFunctions_Game231.reds")
            _write_file(root / "red4ext/plugins/RedFunctions/scripts/game/2_50/RedFunctions_Game250.reds")

            res = subprocess.run(
                [
                    "pwsh",
                    "-NoProfile",
                    "-File",
                    str(SCRIPT_PATH),
                    "-GameDirectory",
                    str(root),
                    "-PrintPluginPathsOnly",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(res.returncode, 0)
            combined = res.stdout + res.stderr
            self.assertIn("Unable to parse game version", combined)
            self.assertNotIn("null-valued expression", combined)


if __name__ == "__main__":
    unittest.main()
