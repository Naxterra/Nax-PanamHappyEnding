"""Create the practice prop from a native export, removing native quest actions."""
import copy
import json
from pathlib import Path
import sys


# RED4ext WorldPosition stores 17 fractional bits, not the 15-bit scale used
# by unrelated fixed-point formats.
WORLD_POSITION_UNITS_PER_METRE = 1 << 17


def root_transform(component, position):
    """Use the entity origin, without the native ceiling/animation hierarchy."""
    component['parentTransform'] = None
    transform = component['localTransform']
    transform['Orientation'].update(i=0, j=0, k=0, r=1)
    for axis, value in zip(('x', 'y', 'z'), position):
        transform['Position'][axis]['Bits'] = round(value * WORLD_POSITION_UNITS_PER_METRE)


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
    handles = {node['HandleId']: node['Data'] for node in walk(result)
               if 'HandleId' in node and 'Data' in node}
    controllers = 0
    meshes = 0
    colliders = 0
    targeting = 0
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
        if (node.get('$type') == 'entMeshComponent'
                and node.get('name', {}).get('$value') == 'wilsons_range_target_a'):
            # This mesh is vertical in its own coordinates. The native entity
            # folds it through a ceiling-mounted animator that this prop never
            # starts. Keep the original mesh and give it a static upright pose.
            root_transform(node, (0, 0, 1.8))
            meshes += 1
        if (node.get('$type') == 'entColliderComponent'
                and node.get('name', {}).get('$value') == 'Collider8407'):
            # Match the whole visible silhouette, rather than retaining the
            # native hanging target's displaced, smaller square hit surface.
            root_transform(node, (0, 0.02378835625, 1.1064045393))
            shapes = [item.get('Data', handles.get(item.get('HandleRefId')))
                      for item in node['colliders']]
            boxes = [shape for shape in shapes
                     if shape is not None and shape.get('$type') == 'physicsColliderBox']
            assert len(boxes) == 1, 'The native target collider has changed'
            boxes[0]['halfExtents'].update(X=0.42, Y=0.05, Z=0.70)
            colliders += 1
        if (node.get('$type') == 'gameTargetingComponent'
                and node.get('name', {}).get('$value') == 'targeting'):
            # The native root-target point belongs to the ceiling-mounted prop
            # and lies below this entity origin. Aim at the normalized panel.
            root_transform(node, (0, 0.02378835625, 1.1064045393))
            targeting += 1
    assert controllers == 1, 'The native practice controller has changed'
    assert (meshes, colliders, targeting) == (2, 2, 2), 'Expected authored and compiled target components'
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
