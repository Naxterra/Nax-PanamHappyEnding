"""Builds the catalogs of Panam's and V's recorded voice lines from serialized game localization files.

Input is a folder produced by extracting the voiceover maps and subtitle files from the
English text and voice archives and serializing them to JSON with WolvenKit (see
build-voice-bank.ps1). Each catalog lists every line of its speaker, its subtitle text for
female and male V, the voice file for each V gender and which voiceover map it came from. V's
lines are catalogued separately, because V's replies are used in conversations with Panam.
"""

import argparse
import json
import re
import sys
from pathlib import Path

SPEAKER_FILES = {
    "panam": re.compile(r"\\vo\\panam_[^\\]+\.wem$", re.IGNORECASE),
    "v": re.compile(r"\\vo\\v_[^\\]+\.wem$", re.IGNORECASE),
}


def load_root_entries(path: Path) -> list:
    with path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    return data["Data"]["RootChunk"]["root"]["Data"]["entries"]


def depot_path(entry: dict, key: str) -> str:
    value = entry.get(key) or {}
    return ((value.get("DepotPath") or {}).get("$value")) or ""


def collect_subtitles(localization_root: Path) -> dict:
    texts = {}
    for path in localization_root.rglob("subtitles/**/*.json.json"):
        relative = path.relative_to(localization_root).as_posix()
        for entry in load_root_entries(path):
            string_id = str(entry.get("stringId", ""))
            if not string_id:
                continue
            female = entry.get("femaleVariant") or ""
            male = entry.get("maleVariant") or ""
            texts[string_id] = {
                "text_f": female,
                "text_m": male if male else female,
                "subtitle_file": relative,
            }
    return texts


def collect_lines(localization_root: Path, texts: dict, speaker_file) -> list:
    lines = {}
    for path in sorted(localization_root.rglob("voiceovermap*.json.json")):
        map_name = path.name.replace(".json.json", "")
        package = localization_root.parts[-3]
        for entry in load_root_entries(path):
            file_f = depot_path(entry, "femaleResPath")
            file_m = depot_path(entry, "maleResPath")
            if not (speaker_file.search(file_f) or speaker_file.search(file_m)):
                continue
            string_id = str(entry.get("stringId", ""))
            key = (string_id, map_name)
            text = texts.get(string_id, {})
            lines[key] = {
                "string_id": string_id,
                "package": package,
                "voiceover_map": map_name,
                "file_f": file_f,
                "file_m": file_m if file_m else file_f,
                "file_differs_by_v_gender": bool(file_m) and file_m.lower() != file_f.lower(),
                "text_f": text.get("text_f", ""),
                "text_m": text.get("text_m", ""),
                "text_differs_by_v_gender": text.get("text_f", "") != text.get("text_m", ""),
                "subtitle_file": text.get("subtitle_file", ""),
            }
    return sorted(lines.values(), key=lambda line: (line["voiceover_map"], line["string_id"]))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("extracted", type=Path, help="Folder with the serialized localization files.")
    parser.add_argument("output", type=Path, help="Catalog JSON file to write for Panam's lines.")
    parser.add_argument("v_output", type=Path, help="Catalog JSON file to write for V's lines.")
    args = parser.parse_args()

    roots = sorted(args.extracted.glob("*/localization/en-us"))
    texts_by_root = {root: collect_subtitles(root) for root in roots}
    for speaker, output in (("panam", args.output), ("v", args.v_output)):
        all_lines = []
        for localization_root in roots:
            all_lines.extend(collect_lines(localization_root, texts_by_root[localization_root], SPEAKER_FILES[speaker]))

        if not all_lines:
            print(f"No {speaker} voice lines were found. Check the extraction folder.", file=sys.stderr)
            return 1

        output.parent.mkdir(parents=True, exist_ok=True)
        with output.open("w", encoding="utf-8") as handle:
            json.dump(all_lines, handle, ensure_ascii=False, indent=1)

        with_text = sum(1 for line in all_lines if line["text_f"])
        variants = sum(1 for line in all_lines if line["file_differs_by_v_gender"])
        print(f"Catalog written: {len(all_lines)} {speaker} lines, {with_text} with subtitle text, "
              f"{variants} with a separate voice file for male V.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
