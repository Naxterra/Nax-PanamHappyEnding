"""Create the practice prop from a native export, removing native quest actions."""
import copy
import json
from pathlib import Path
import sys


def walk(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


def sanitize(document):
    result = copy.deepcopy(document)
    controllers = 0
    for node in walk(result):
        if node.get('$type') == 'GenericDeviceControllerPS':
            container = node['deviceOperationsSetup']['Data']
            assert container['$type'] == 'DeviceOperationsContainer'
            container['operations'] = []
            container['triggers'] = []
            node.update(blockSecurityWakeUp=1, disableQuickHacks=1,
                        autoToggleQuestMark=0, markAsQuest=0)
            controllers += 1
        if node.get('$type') == 'GenericDevice':
            node['killRewardDisabled'] = 1
    assert controllers == 1, 'The native practice controller has changed'
    assert not any(n.get('$type') in ('FactsDeviceOperation', 'HitOperationsTrigger', 'SFactOperationData')
                   for n in walk(result)), 'Native quest side effects remain in the practice prop'
    result['Header']['ArchiveFileName'] = r'panam_happy_ending\entities\practice_target.ent'
    return result


def main(root):
    root = Path(root)
    source = root / 'research/outings/cct_dtn_guns_01_target.ent.json'
    result = sanitize(json.loads(source.read_text(encoding='utf-8-sig')))
    destination = root / 'panam-happy-ending/_build/outings/practice_target.ent.json'
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    print('Authored independent practice target without native fact operations.')


if __name__ == '__main__':
    main(sys.argv[1])
