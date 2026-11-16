"""Merges the shared epilogue into the journal and localization templates.

Usage: build-epilogue-journal.py <journal.json> <localization.json> <epilogue.json> <journal out> <localization out>

The epilogue quest ("The Open Road") goes into the folder quests/main_quest/prologue next to the Tower
reunion, and Panam's epilogue texts become a new phone conversation under contacts/panam. The optional
partner_quest and partner_conversation blocks (evenings with Panam and her texts when V is away) and the
mood_conversations list (her texts about a grudge and after making up) are added the same way, each
with its own range of localization keys. The script only adds entries.
PHEEpilogue.reds and PHEPartner.reds activate them one by one through the journal manager.
"""

import copy
import json
import sys
from pathlib import Path

KEY_BASES = {
    "quest": 4881732004000,
    "conversation": 4881732005000,
    "partner_quest": 4881732006000,
    "partner_conversation": 4881732007000,
    "mood_conversations": 4881732008000,
    "activity_quests": 4881732012000,
    "life_conversations": 4881732013000,
}
# Each mood conversation (her texts about a grudge or a make-up) gets 100 keys of its own.
MOOD_KEY_STEP = 100
QUEST_FOLDER = "quests/main_quest/prologue"
CONTACT_FOLDER = "contacts/panam"


def load(path):
    with Path(path).open(encoding="utf-8-sig") as handle:
        return json.load(handle)


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def loc(key):
    return {"unk1": "0", "value": f"LocKey#{key}"}


def no_ref():
    return {"$type": "NodeRef", "$storage": "uint64", "$value": "0"}


def main():
    journal_path, localization_path, epilogue_path, journal_out, localization_out = sys.argv[1:6]
    journal = load(journal_path)
    localization = load(localization_path)
    epilogue = load(epilogue_path)

    next_handle = max(int(n["HandleId"]) for n in walk(journal) if "HandleId" in n) + 1

    def handle(data):
        nonlocal next_handle
        wrapped = {"HandleId": str(next_handle), "Data": data}
        next_handle += 1
        return wrapped

    folders = {n["Data"]["id"]: n["Data"] for n in walk(journal)
               if isinstance(n.get("Data"), dict) and n["Data"].get("$type") == "gameJournalFolderEntry"}
    if QUEST_FOLDER not in folders or CONTACT_FOLDER not in folders:
        raise SystemExit("The journal template is missing the quest or Panam contact folder.")
    existing_ids = {n.get("id") for n in walk(journal)}
    template_pin = next((n for n in walk(journal) if n.get("$type") == "gameJournalQuestMapPin"), None)
    if template_pin is None:
        raise SystemExit("The journal template has no map pin to copy.")

    texts = []
    summary = []

    def add_quest(quest, key_base):
        if quest["id"] in existing_ids:
            raise SystemExit(f"Journal entry {quest['id']} already exists.")
        texts.append((key_base, quest["id"] + "_title", quest["title"]))
        objectives = []
        for index, objective in enumerate(quest["objectives"], start=1):
            key = key_base + index
            texts.append((key, objective["id"], objective["text"]))
            pins = []
            if objective.get("mappin"):
                pin = copy.deepcopy(template_pin)
                pin["id"] = objective["mappin"]
                pin["mappinData"]["debugCaption"] = f"LocKey#{key}"
                pin["mappinData"]["localizedCaption"] = loc(key)
                if objective.get("markerRef"):
                    pin["reference"]["reference"]["$value"] = objective["markerRef"]
                if "markerOffset" in objective:
                    offset = objective["markerOffset"]
                    if len(offset) != 3 or any(not isinstance(x, (float, int)) for x in offset):
                        raise SystemExit("A journal markerOffset must contain three coordinates.")
                    pin["offset"].update(dict(zip(("X", "Y", "Z"), offset)))
                pins.append(handle(pin))
            objectives.append(handle({
                "$type": "gameJournalQuestObjective",
                "counter": 0,
                "description": loc(key),
                "districtID": "",
                "entries": pins,
                "id": objective["id"],
                "itemID": {"$type": "TweakDBID", "$storage": "uint64", "$value": "0"},
                "journalEntryOverrideDataList": [],
                "locationPrefabRef": no_ref(),
                "optional": 0,
            }))
        phase = handle({
            "$type": "gameJournalQuestPhase",
            "entries": objectives,
            "id": quest["phase"],
            "journalEntryOverrideDataList": [],
            "locationPrefabRef": no_ref(),
        })
        folders[QUEST_FOLDER]["entries"].append(handle({
            "$type": "gameJournalQuest",
            "districtID": "Districts.Badlands",
            "entries": [phase],
            "id": quest["id"],
            "journalEntryOverrideDataList": [],
            "recommendedLevelID": {"$type": "TweakDBID", "$storage": "string", "$value": "DeviceContentAssignment.q003"},
            "title": loc(key_base),
            "type": "MinorQuest",
        }))
        summary.append(f"quest {quest['id']} with {len(objectives)} objectives")

    def add_conversation(conversation, key_base):
        if conversation["id"] in existing_ids:
            raise SystemExit(f"Journal entry {conversation['id']} already exists.")
        texts.append((key_base, conversation["id"] + "_title", conversation["title"]))
        messages = []
        for index, message in enumerate(conversation["messages"], start=1):
            key = key_base + index
            texts.append((key, message["id"], message["text"]))
            messages.append(handle({
                "$type": "gameJournalPhoneMessage",
                "attachment": None,
                "delay": 0,
                "id": message["id"],
                "imageId": {"$type": "TweakDBID", "$storage": "uint64", "$value": "0"},
                "isQuestImportant": 0,
                "journalEntryOverrideDataList": [],
                "sender": "NPC",
                "text": loc(key),
            }))
        folders[CONTACT_FOLDER]["entries"].append(handle({
            "$type": "gameJournalPhoneConversation",
            "entries": messages,
            "id": conversation["id"],
            "journalEntryOverrideDataList": [],
            "title": loc(key_base),
        }))
        summary.append(f"{len(messages)} texts in {conversation['id']}")

    # Each block has its own range of localization keys, so adding one never shifts another.
    for name, key_base in KEY_BASES.items():
        if name not in epilogue:
            continue
        if name == "activity_quests":
            for index, quest in enumerate(epilogue[name]):
                add_quest(quest, key_base + index * 100)
        elif name.endswith("quest"):
            add_quest(epilogue[name], key_base)
        elif name in ("mood_conversations", "life_conversations"):
            for index, conversation in enumerate(epilogue[name]):
                add_conversation(conversation, key_base + index * MOOD_KEY_STEP)
        else:
            add_conversation(epilogue[name], key_base)

    entries = localization["Data"]["RootChunk"]["root"]["Data"]["entries"]
    used = {entry["primaryKey"] for entry in entries}

    # Vanilla texts the owner approved replacing. ArchiveXL replaces a vanilla entry that has the
    # same primary key, so these keep the game's own keys instead of the mod's ranges. They carry
    # the text for male V as well, so no merge can leave an original male variant in place.
    overrides = epilogue.get("vanilla_text_overrides", {}).get("entries", [])
    override_keys = {int(override["primaryKey"]) for override in overrides}
    for override in overrides:
        texts.append((int(override["primaryKey"]), override["secondaryKey"], override["text"]))
    if overrides:
        summary.append(f"{len(overrides)} replaced vanilla texts")
    for key, secondary, text in texts:
        if str(key) in used:
            raise SystemExit(f"Localization key {key} is already used.")
        used.add(str(key))
        if "—" in text or "–" in text:
            raise SystemExit(f"Text {secondary} contains a dash that the project does not allow.")
        entries.append({
            "$type": "localizationPersistenceOnScreenEntry",
            "femaleVariant": text,
            "maleVariant": text if key in override_keys else "",
            "primaryKey": str(key),
            "secondaryKey": secondary,
        })

    for path, data in ((journal_out, journal), (localization_out, localization)):
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        Path(path).write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("Journal merged: " + ", ".join(summary) + ".")
    return 0


if __name__ == "__main__":
    sys.exit(main())
