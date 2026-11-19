r"""Turns the voice selection into Audioware bank files and a generated Redscript lookup table.

Subcommands:
  files     Prints the regular expression that matches every game voice file the selection needs.
  generate  Copies the exported .ogg files into the mod, writes the Audioware manifest and writes
            the Redscript table that maps each line to its subtitle text and male V variant.

Each line becomes one or two single-voice Audioware entries. An entry never uses Audioware's
fem/male form, because Audioware resolves that form from the speaking entity's own gender tag,
which Panam's entity does not carry ("requires gender"). When a line has a separate recording for
male V, the male recording gets its own entry with the suffix "_m", and the mod picks the entry
from V's gender at runtime.

Lines whose id starts with "phe_new_" come from the owner's voice pack (source\voice\pack\pack.json
and the OGG files next to it) instead of the game's recordings. They need no game export.
"""

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

ENTRY_PREFIX = "phe_vo_"
PACK_PREFIX = "phe_new_"
PACK_DIR = Path(__file__).resolve().parent.parent / "panam-happy-ending" / "source" / "voice" / "pack"


def pack_catalog() -> dict:
    path = PACK_DIR / "pack.json"
    if not path.exists():
        return {}
    return {line["string_id"]: dict(line, pack=True) for line in load(path)["lines"]}


def load(path: Path):
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def file_name(depot_path: str) -> str:
    return depot_path.replace("\\", "/").split("/")[-1]


def stem(depot_path: str) -> str:
    return file_name(depot_path).rsplit(".", 1)[0]


def index_catalog(catalog: list, speaker: str) -> dict:
    by_id = {}
    for line in catalog:
        if "\\vo\\" in line["file_f"]:
            by_id.setdefault(line["string_id"], dict(line, speaker=speaker))
    return by_id


def selected_lines(selection: dict, catalog: list, v_catalog: list) -> list:
    # Lines are Panam's unless the selection marks them "speaker": "v". V's replies come from the
    # separate V catalog and are spoken from V's own position.
    catalogs = {"panam": index_catalog(catalog, "panam"), "v": index_catalog(v_catalog, "v")}
    pack = pack_catalog()
    lines = []
    seen = set()
    for category, entries in selection["categories"].items():
        for entry in entries:
            string_id = entry["string_id"]
            if string_id.startswith(PACK_PREFIX):
                if string_id not in pack:
                    raise SystemExit(f"Selected pack line {string_id} is not in source\\voice\\pack\\pack.json.")
                if entry.get("speaker", "panam") != pack[string_id]["speaker"]:
                    raise SystemExit(f"Selected pack line {string_id} has the wrong speaker.")
                release = pack[string_id].get("release_status", "draft")
                if release not in {"established", "approved", "draft", "rejected"}:
                    raise SystemExit(f"Pack line {string_id} has an unknown release status: {release}.")
                if release in {"draft", "rejected"}:
                    continue
                if string_id not in seen:
                    seen.add(string_id)
                    lines.append(pack[string_id])
                continue
            speaker = entry.get("speaker", "panam")
            if speaker not in catalogs:
                raise SystemExit(f"Selected line {string_id} has the unknown speaker {speaker}.")
            if string_id not in catalogs[speaker]:
                raise SystemExit(f"Selected line {string_id} ({entry['text']}) is not in the {speaker} catalog.")
            if string_id in seen:
                continue
            seen.add(string_id)
            lines.append(catalogs[speaker][string_id])
    return lines


def redscript_string(text: str) -> str:
    escaped = text.replace("\\", "\\\\").replace('"', '\\"')
    escaped = escaped.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    return '"' + escaped + '"'


def command_files(args) -> int:
    lines = selected_lines(load(args.selection), load(args.catalog), load(args.v_catalog))
    stems = set()
    for line in lines:
        if line.get("pack"):
            continue
        stems.add(stem(line["file_f"]))
        if line["file_differs_by_v_gender"]:
            stems.add(stem(line["file_m"]))
    print(r"en-us\\vo\\(" + "|".join(sorted(re.escape(s) for s in stems)) + r")\.wem$")
    return 0


def command_generate(args) -> int:
    selection = load(args.selection)
    lines = selected_lines(selection, load(args.catalog), load(args.v_catalog))
    anchors = resume_anchors(selection, {line['string_id'] for line in lines})

    # Resolve every audio file before anything is written, so a failed run leaves the bank as it was.
    sources = {}
    for line in lines:
        entry = ENTRY_PREFIX + line["string_id"]
        wanted = [(entry, line["file_f"])]
        if line["file_differs_by_v_gender"]:
            wanted.append((entry + "_m", line["file_m"]))
        for name, depot in wanted:
            if line.get("pack"):
                found = PACK_DIR / depot
                if not found.exists():
                    raise SystemExit(f"Pack audio is missing: {found}. The existing bank was not changed.")
                sources[name] = found
                continue
            candidates = [args.ogg_dir / (stem(depot) + ext) for ext in (".Ogg", ".ogg")]
            found = next((path for path in candidates if path.exists()), None)
            if found is None:
                raise SystemExit(f"Exported audio is missing for {depot}. The existing bank was not changed.")
            sources[name] = found

    # The bank is built in the work folder and swapped in at the end. The old bank is kept in the
    # work folder as bank-previous until the next successful run. Neither folder is inside the
    # mod sources, so the build never ships them.
    staging = args.ogg_dir.parent / "bank-staging"
    previous = args.ogg_dir.parent / "bank-previous"
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True)

    # This generator owns its main manifest and phe_vo_* recordings only.
    # Separate banks, including the credits call, share this flat directory.
    if args.bank_dir.exists():
        for existing in args.bank_dir.iterdir():
            if existing.is_file() and existing.name != "PanamHappyEnding.yaml" and not existing.name.startswith(ENTRY_PREFIX):
                shutil.copyfile(existing, staging / existing.name)

    manifest = ["version: 1.0.0", "voices:"]
    ids, texts_f, texts_m, has_male, by_v = [], [], [], [], []
    for line in sorted(lines, key=lambda item: item["string_id"]):
        entry = ENTRY_PREFIX + line["string_id"]
        variants = [entry]
        if line["file_differs_by_v_gender"]:
            variants.append(entry + "_m")
        for name in variants:
            shutil.copyfile(sources[name], staging / (name + ".ogg"))
            manifest.append(f"  {name}:")
            manifest.append(f"    en-us: {name}.ogg")
        text_f = line["text_f"] or line["text_m"]
        text_m = line["text_m"] or line["text_f"]
        ids.append(line["string_id"])
        texts_f.append(text_f)
        texts_m.append(text_m)
        has_male.append(line["file_differs_by_v_gender"])
        by_v.append(line["speaker"] == "v")

    (staging / "PanamHappyEnding.yaml").write_text("\n".join(manifest) + "\n", encoding="utf-8")
    if previous.exists():
        shutil.rmtree(previous)
    had_bank = args.bank_dir.exists()
    if had_bank:
        args.bank_dir.rename(previous)
    try:
        staging.rename(args.bank_dir)
    except OSError as error:
        # For example a file lock from Explorer or a virus scanner. Put the old bank back.
        if not had_bank:
            raise SystemExit(f"Could not move the new bank into place ({error}). It is still in {staging}.")
        try:
            if not args.bank_dir.exists():
                previous.rename(args.bank_dir)
        except OSError as restore_error:
            raise SystemExit(f"Could not move the new bank into place ({error}) and could not restore the old one "
                             f"({restore_error}). The old bank is in {previous}, the new one in {staging}.")
        raise SystemExit(f"Could not move the new bank into place ({error}). The old bank was restored.")

    # The arrays are filled with ArrayPush, which keeps each line on its own row of the generated
    # file. Callers must store the result in a local before using ArraySize, ArrayFindFirst or an
    # index on it, because those saw an empty array in game when given the call result directly.
    def array_func(name, item_type, values):
        body = [f"  public static func {name}() -> array<{item_type}> {{", f"    let values: array<{item_type}>;"]
        body += [f"    ArrayPush(values, {value});" for value in values]
        body += ["    return values;", "  }", ""]
        return body

    reds = [
        "// Generated by scripts\\build-voice-bank.py from source\\voice\\selection.json. Do not edit by hand.",
        "module PanamHappyEnding",
        "",
        "public abstract class PHEVoiceBank {",
        f"  public static func EntryPrefix() -> String {{ return \"{ENTRY_PREFIX}\"; }}",
        f"  public static func TestLine() -> String {{ return \"{selection['test_line']}\"; }}",
        f"  public static func VariantTestLine() -> String {{ return \"{selection['variant_test_line']}\"; }}",
        "",
    ]
    reds += array_func("Ids", "String", [redscript_string(i) for i in ids])
    reds += array_func("TextsFemaleV", "String", [redscript_string(t) for t in texts_f])
    reds += array_func("TextsMaleV", "String", [redscript_string(t) for t in texts_m])
    reds += array_func("HasMaleVRecording", "Bool", ["true" if h else "false" for h in has_male])
    reds += array_func("SpokenByV", "Bool", ["true" if v else "false" for v in by_v])
    reds += ["  public static func Category(name: CName) -> array<String> {", "    let values: array<String>;"]
    for category, entries in selection["categories"].items():
        reds.append(f"    if Equals(name, n\"{category}\") {{")
        reds += [f"      ArrayPush(values, {redscript_string(e['string_id'])});" for e in entries if e['string_id'] in ids]
        reds.append("    }")
    reds += ["    return values;", "  }", "",
             "  public static func ResumeFrom(category: CName, line: String) -> String {"]
    for category, line, anchor in anchors:
        reds.append(f'    if Equals(category, n"{category}") && Equals(line, {redscript_string(line)}) {{ return {redscript_string(anchor)}; }}')
    reds += ["    return line;", "  }", "}", ""]
    args.reds_out.parent.mkdir(parents=True, exist_ok=True)
    args.reds_out.write_text("\n".join(reds), encoding="utf-8")

    variants = sum(1 for flag in has_male if flag)
    print(f"Voice bank written: {len(ids)} lines, {variants} with a male V recording, "
          f"{len(ids) + variants} audio files.")
    return 0


def resume_anchors(selection: dict, known: set) -> list:
    """Validate authored prompt/reply groups before touching the existing bank."""
    anchors = []
    for category, entries in selection['categories'].items():
        ids = [entry['string_id'] for entry in entries]
        for index, entry in enumerate(entries):
            anchor = entry.get('resume_from')
            if anchor is None:
                continue
            line = entry['string_id']
            if ids.count(anchor) != 1 or anchor not in ids[:index]:
                raise SystemExit(f'{category}/{line} resume anchor must name an earlier unique line.')
            if entries[ids.index(anchor)].get('resume_from') is not None:
                raise SystemExit(f'{category}/{line} resume anchor is itself a reply.')
            if line in known:
                if anchor not in known:
                    raise SystemExit(f'{category}/{line} resume anchor has no released recording.')
                anchors.append((category, line, anchor))
    return anchors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    files = sub.add_parser("files")
    files.add_argument("selection", type=Path)
    files.add_argument("catalog", type=Path)
    files.add_argument("v_catalog", type=Path)
    generate = sub.add_parser("generate")
    generate.add_argument("selection", type=Path)
    generate.add_argument("catalog", type=Path)
    generate.add_argument("v_catalog", type=Path)
    generate.add_argument("ogg_dir", type=Path)
    generate.add_argument("bank_dir", type=Path)
    generate.add_argument("reds_out", type=Path)
    args = parser.parse_args()
    return command_files(args) if args.command == "files" else command_generate(args)


if __name__ == "__main__":
    sys.exit(main())
