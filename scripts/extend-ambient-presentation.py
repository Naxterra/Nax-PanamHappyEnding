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
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "panam-happy-ending"
CATEGORIES = ("greeting", "morning", "night", "reunion", "married_morning", "married_night", "married_reunion", "cold",
              "home_evening", "raid_prepare", "quest_arrival", "tower_catchup",
              "quiet_moment", "dir_city", "stealth_start", "dir_badlands",
              "dir_tease", "dir_camp", "dir_tired", "dir_nudge", "married")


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
    clips = []
    for variant in variants:
        db, level = sounds.loudness(variant["audio"])
        frames = sounds.frames(variant["audio"])
        face = dictionary.face(phonemes, timing[variant["name"]], frames, db, level,
                               seed=scene.seed_for(variant["name"]))
        clips.append((variant["name"], face, frames))
    wk = wolvenkit.get(str(args.wolvenkit_dir), str(args.game_dir))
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
