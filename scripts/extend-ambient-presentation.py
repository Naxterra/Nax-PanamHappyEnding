"""Stage missing facial clips from the existing voice bank.

Requires the separately installed lipsync animator and extracted native Panam
templates. This never generates voice or writes to the game installation.
The default covers ambient categories; --all-categories covers every selected
Panam line, while retaining existing clips and excluding V's replies.
"""
import argparse
import copy
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "panam-happy-ending"
CATEGORIES = ("greeting", "morning", "night", "reunion", "married_morning", "married_night", "married_reunion", "cold",
              "home_evening", "raid_prepare", "quest_arrival", "tower_catchup",
              "quiet_moment", "dir_city", "stealth_start", "dir_badlands",
              "dir_tease", "dir_camp", "dir_tired", "dir_nudge", "married")


class CliWolvenKit:
    """Invoke the machine-wide WolvenKit CLI and .NET ModTools when pythonnet is unavailable."""

    def __init__(self, game_dir: Path):
        self.game_dir = Path(game_dir)
        self.wkit = ROOT / "scripts/wkit.ps1"

    def read(self, path: str):
        src = Path(path).resolve()
        with tempfile.TemporaryDirectory(dir=src.parent, prefix=".wkit_read_") as tmp:
            out_dir = Path(tmp)
            subprocess.run(
                ["pwsh", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(self.wkit),
                 "cr2w", str(src), "--serialize", "--outpath", str(out_dir), "--verbosity", "Minimal"],
                check=True,
            )
            serialized = out_dir / (src.name + ".json")
            return json.loads(serialized.read_text(encoding="utf-8-sig"))

    def write(self, doc, path: str):
        dst = Path(path).resolve()
        dst.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=dst.parent, prefix=".wkit_write_") as tmp:
            tmp_dir = Path(tmp)
            src_json = tmp_dir / (dst.name + ".json")
            src_json.write_text(json.dumps(doc, indent=2), encoding="utf-8")
            subprocess.run(
                ["pwsh", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(self.wkit),
                 "cr2w", str(src_json), "--deserialize", "--outpath", str(tmp_dir), "--verbosity", "Minimal"],
                check=True,
            )
            os.replace(tmp_dir / dst.name, dst)

    def import_glb(self, glb_path: str, anims_in: str, anims_out: str, keep: bool = True):
        glb_file = Path(glb_path).resolve()
        in_file = Path(anims_in).resolve()
        out_file = Path(anims_out).resolve()
        out_file.parent.mkdir(parents=True, exist_ok=True)
        ps = r'''
param([string]$GlbPath, [string]$AnimsIn, [string]$AnimsOut, [string]$GameDirectory)
$ErrorActionPreference = 'Stop'
$tool = Get-Command cp77tools -ErrorAction Stop
$store = Join-Path (Split-Path -Parent $tool.Source) '.store\wolvenkit.cli'
$library = Get-ChildItem -LiteralPath $store -Recurse -File -Filter WolvenKit.Modkit.dll | Sort-Object FullName | Select-Object -Last 1
if (-not $library) { throw 'Installed WolvenKit libraries were not found.' }
$assemblyDirectory = $library.DirectoryName
$resolve = [ResolveEventHandler] {
    param($caller, $eventInfo)
    $candidate = [IO.Path]::Combine($assemblyDirectory, $eventInfo.Name.Split(',')[0] + '.dll')
    if ([IO.File]::Exists($candidate)) { return [Reflection.Assembly]::LoadFrom($candidate) }
    return $null
}
[AppDomain]::CurrentDomain.add_AssemblyResolve($resolve)
try {
    foreach ($name in @('WolvenKit.Core','WolvenKit.RED4','WolvenKit.Common','WolvenKit.Modkit','WolvenKit.CLI')) {
        [void][Reflection.Assembly]::LoadFrom((Join-Path $assemblyDirectory ($name + '.dll')))
    }
    [void][WolvenKit.Core.Compression.Oodle]::Load()
    $logging = [Reflection.Assembly]::LoadFrom((Join-Path $assemblyDirectory 'Microsoft.Extensions.Logging.Abstractions.dll'))
    $loggerType = [WolvenKit.CLI.Services.MicrosoftLoggerService]
    $nullLoggerType = $logging.GetType('Microsoft.Extensions.Logging.Abstractions.NullLogger`1').MakeGenericType($loggerType)
    $logger = [WolvenKit.CLI.Services.MicrosoftLoggerService]::new($nullLoggerType.GetField('Instance').GetValue($null))
    $progress = [WolvenKit.Common.Services.PercentProgressService]::new()
    $hashes = [WolvenKit.Common.Services.HashService]::new()
    $hooks = [WolvenKit.Common.Services.HookService]::new()
    $parser = [WolvenKit.RED4.CR2W.Red4ParserService]::new($hashes, $logger, $hooks)
    $archives = [WolvenKit.RED4.CR2W.Archive.ArchiveManager]::new($hashes, $parser, $logger, $progress)
    $archives.LoadGameArchives([IO.FileInfo]::new((Join-Path $GameDirectory 'bin\x64\Cyberpunk2077.exe')))
    $modTools = [WolvenKit.Modkit.RED4.ModTools]::new($logger, $progress, $hashes, $parser, $archives, $hooks)
    $options = [WolvenKit.Common.Model.Arguments.GltfImportArgs]::new()
    $options.Keep = $true
    $options.ImportFormat = [WolvenKit.Common.Model.Arguments.GltfImportAsFormat]::Anims
    $bytes = [IO.File]::ReadAllBytes($AnimsIn)
    $stream = [IO.MemoryStream]::new()
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Position = 0
    try {
        if (-not $modTools.ImportAnims([IO.FileInfo]::new($GlbPath), $stream, $options)) {
            throw "WolvenKit rejected animation import from $GlbPath."
        }
        [IO.File]::WriteAllBytes($AnimsOut, $stream.ToArray())
    } finally {
        $stream.Dispose()
    }
} finally {
    [AppDomain]::CurrentDomain.remove_AssemblyResolve($resolve)
}
'''
        with tempfile.TemporaryDirectory(dir=out_file.parent, prefix=".wkit_imp_") as tmp:
            script_path = Path(tmp) / "import_anims.ps1"
            script_path.write_text(ps, encoding="utf-8")
            subprocess.run(
                ["pwsh", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script_path),
                 "-GlbPath", str(glb_file), "-AnimsIn", str(in_file),
                 "-AnimsOut", str(out_file), "-GameDirectory", str(self.game_dir)],
                check=True,
            )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("animator-dir", "wolvenkit-dir", "native-bank", "native-glb", "game-dir"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--output", type=Path, default=PROJECT / "_build/ambient-presentation")
    parser.add_argument("--reuse-alignment", action="store_true",
                        help="Reuse only TextGrids whose copied audio and transcript still match.")
    parser.add_argument("--all-categories", action="store_true",
                        help="Stage missing Panam lines from every selected category, excluding V.")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(args.animator_dir))
    from lipsync_animator import aligner, dictionary, glb, scene, sounds, wolvenkit

    spec = importlib.util.spec_from_file_location("voice_bank", ROOT / "scripts/build-voice-bank.py")
    bank = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bank)
    selection = bank.load(PROJECT / "source/voice/selection.json")
    records = bank.selected_lines(selection, bank.load(ROOT / "research/voice/panam_vo_catalog.json"),
                                  bank.load(ROOT / "research/voice/v_vo_catalog.json"))
    records = {row["string_id"]: row for row in records}
    old = bank.load(PROJECT / "source/partner-presentation/lines.json")
    have = {row["string_id"] for row in old}
    rows, variants = [], []
    audio_root = PROJECT / "source/resources/r6/audioware/PanamHappyEnding"
    categories = tuple(selection["categories"]) if args.all_categories else CATEGORIES
    scope = "selected Panam" if args.all_categories else "ambient"
    for category in categories:
        for entry in selection["categories"][category]:
            ident = entry["string_id"]
            record = records[ident]
            if ident in have or record.get("speaker") == "v":
                continue
            have.add(ident)
            ruid = scene.fnv1a64("nax_phe_partner_presentation_" + ident) & ~3
            row = {"string_id": ident, "ruid": str(ruid), "name": f"f_{ruid:016X}",
                   "text": record["text_f"] or record["text_m"]}
            genders = ("female", "male") if record["file_differs_by_v_gender"] else ("female",)
            for gender in genders:
                male = gender == "male"
                name = ("m" if male else "f") + f"_{ruid:016X}"
                audio = audio_root / ("phe_vo_" + ident + ("_m.ogg" if male else ".ogg"))
                if not audio.is_file():
                    raise FileNotFoundError(audio)
                text = (record["text_m"] if male else record["text_f"]) or row["text"]
                variants.append({"name": name, "audio": str(audio), "text": text,
                                 "row": len(rows), "gender": gender})
                if len(genders) > 1:
                    row[gender + "_name"] = name
                    row[gender + "_text"] = text
            rows.append(row)
    if not rows:
        print(f"{scope.capitalize()} facial coverage already exists; no sources changed.")
        return
    ids = {int(row["ruid"]) for row in old + rows}
    if len(ids) != len(old + rows) or ids & {value + 4 for value in ids}:
        raise ValueError("Facial line or variant IDs collide.")
    if args.reuse_alignment:
        timing = {}
        corpus = args.output / "alignment/corpus/speaker"
        for v in variants:
            copied = corpus / (v["name"] + Path(v["audio"]).suffix)
            transcript = corpus / (v["name"] + ".lab")
            if copied.read_bytes() != Path(v["audio"]).read_bytes() or transcript.read_text(encoding="utf-8") != v["text"]:
                raise ValueError("Cached alignment input changed: " + v["name"])
            matches = list((args.output / "alignment/aligned").rglob(v["name"] + ".TextGrid"))
            if len(matches) != 1:
                raise ValueError("Missing or ambiguous cached alignment: " + v["name"])
            timing[v["name"]] = sounds.from_textgrid(str(matches[0]))
    else:
        timing = aligner.align([(v["name"], v["audio"], v["text"]) for v in variants],
                               workdir=str(args.output / "alignment"), jobs=2)
    if any(not timing.get(v["name"]) for v in variants):
        raise ValueError("A facial recording did not align; nothing will be installed.")
    phonemes = dictionary.load(None)
    def audio_pcm_and_rate(audio_path):
        with tempfile.TemporaryDirectory(dir=args.output, prefix=".pcm_") as tmp:
            wav_path = Path(tmp) / "audio.wav"
            subprocess.run(
                ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(audio_path), "-ac", "1", str(wav_path)],
                check=True,
            )
            import wave, numpy as np
            with wave.open(str(wav_path), "rb") as w:
                rate = w.getframerate()
                raw = w.readframes(w.getnframes())
            pcm = np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768.0
            return pcm, rate

    clips = []
    for variant in variants:
        try:
            db, level = sounds.loudness(variant["audio"])
            frames = sounds.frames(variant["audio"])
        except ModuleNotFoundError as exc:
            if exc.name != "soundfile":
                raise
            import math, numpy as np
            audio_samples, rate = audio_pcm_and_rate(variant["audio"])
            hop = rate // sounds.FPS
            n = len(audio_samples) // hop
            if n == 0:
                db, level = np.full(1, -120.0), -120.0
            else:
                db = 20 * np.log10(np.sqrt((audio_samples[:n * hop].reshape(n, hop) ** 2).mean(axis=1)) + 1e-6)
                level = float(np.median(db[db > db.max() - 30]))
            frames = int(math.ceil(len(audio_samples) / rate * sounds.FPS - 1e-6)) + 1
        face = dictionary.face(phonemes, timing[variant["name"]], frames, db, level,
                               seed=scene.seed_for(variant["name"]))
        clips.append((variant["name"], face, frames))
    try:
        wk = wolvenkit.get(str(args.wolvenkit_dir), str(args.game_dir))
    except ModuleNotFoundError as exc:
        if exc.name != "pythonnet":
            raise
        wk = CliWolvenKit(args.game_dir)
    native = wk.read(str(args.native_bank))
    output_glb = args.output / "ambient.anims.glb"
    glb.put_lines(str(args.native_glb), str(output_glb), clips, "f_1A52871C9B623010")
    doc, binary = glb.read(str(output_glb))
    names = {v["name"] for v in variants}
    doc["animations"] = [a for a in doc["animations"] if a["name"] in names]
    glb.write(str(output_glb), doc, binary)
    empty = args.output / "empty.anims"
    wk.write(scene.emptied(copy.deepcopy(native)), str(empty))
    new_bank = args.output / "ambient.anims"
    wk.import_glb(str(output_glb), str(empty), str(new_bank))
    new = wk.read(str(new_bank))["Data"]["RootChunk"]
    animation = {a["Data"]["animation"]["Data"]["name"]["$value"]:
                 a["Data"]["animation"]["Data"] for a in new["animations"]}
    if set(animation) != names:
        raise ValueError("Imported facial clip names differ from the aligned recordings.")
    for variant in variants:
        row = rows[variant["row"]]
        duration = round(animation[variant["name"]]["duration"] + 1 / 30, 6)
        row[variant["gender"] + "_duration"] = duration
        row["duration"] = max(row.get("duration", 0), duration)
    current_path = PROJECT / "source/archive/panam_happy_ending/localization/en-us/partner/panam.anims"
    current = wk.read(str(current_path))
    target = current["Data"]["RootChunk"]
    original = copy.deepcopy(target)
    if target["rig"] != new["rig"]:
        raise ValueError("New facial bank uses a different rig.")
    existing = {a["Data"]["animation"]["Data"]["name"]["$value"] for a in target["animations"]}
    moved = scene.move_animations(target, new, names, existing)
    if set(moved) != names or target["animations"][:len(original["animations"])] != original["animations"]:
        raise ValueError("Facial merge replaced existing clips.")
    if target["animationDataChunks"][:len(original["animationDataChunks"])] != original["animationDataChunks"]:
        raise ValueError("Facial merge changed existing animation chunks.")
    wk.write(current, str(args.output / "panam.anims"))
    (args.output / "lines.json").write_text(json.dumps(old + rows, indent=2), encoding="utf-8")
    (args.output / "new-lines.json").write_text(json.dumps(rows, indent=2), encoding="utf-8")
    print(f"Staged {len(rows)} logical {scope} lines and {len(variants)} facial clips; existing data preserved.")


if __name__ == "__main__":
    main()
