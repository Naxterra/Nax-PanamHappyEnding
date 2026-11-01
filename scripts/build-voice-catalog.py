"""Builds the catalog of Panam's recorded voice lines from serialized game localization files.

Input is a folder produced by extracting the voiceover maps and subtitle files from the
English text and voice archives and serializing them to JSON with WolvenKit (see
build-voice-bank.ps1). The catalog lists every line Panam speaks, its subtitle text for
female and male V, the voice file for each V gender and which voiceover map it came from.
"""

import argparse
import json
import re
import sys
from pathlib import Path

PANAM_FILE = re.compile(r"\\vo\\panam_[^\\]+\.wem$", re.IGNORECASE)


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


def collect_panam_lines(localization_root: Path, texts: dict) -> list:
    lines = {}
    for path in sorted(localization_root.rglob("voiceovermap*.json.json")):
        map_name = path.name.replace(".json.json", "")
        package = localization_root.parts[-3]
        for entry in load_root_entries(path):
            file_f = depot_path(entry, "femaleResPath")
            file_m = depot_path(entry, "maleResPath")
            if not (PANAM_FILE.search(file_f) or PANAM_FILE.search(file_m)):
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
    parser.add_argument("output", type=Path, help="Catalog JSON file to write.")
    args = parser.parse_args()

    all_lines = []
    for localization_root in sorted(args.extracted.glob("*/localization/en-us")):
        texts = collect_subtitles(localization_root)
        all_lines.extend(collect_panam_lines(localization_root, texts))

    if not all_lines:
        print("No Panam voice lines were found. Check the extraction folder.", file=sys.stderr)
        return 1

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="utf-8") as handle:
        json.dump(all_lines, handle, ensure_ascii=False, indent=1)

    with_text = sum(1 for line in all_lines if line["text_f"])
    variants = sum(1 for line in all_lines if line["file_differs_by_v_gender"])
    print(f"Catalog written: {len(all_lines)} Panam lines, {with_text} with subtitle text, "
          f"{variants} with a separate voice file for male V.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
