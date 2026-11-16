"""Check the shipped date resources against native side effects and real joins."""
import copy
import importlib.util
import itertools
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / 'panam-happy-ending'
spec = importlib.util.spec_from_file_location('outings', ROOT / 'scripts/prepare-outings.py')
outings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(outings)


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


# Measured from the native wilsons_range_target_a.mesh boundingBox. These are
# geometry data, not the copied entity's hanging/collider offsets.
NATIVE_PANEL_MIN = (-0.40841797, 0.0118175317, -1.39127898)
NATIVE_PANEL_MAX = (0.40841797, 0.0357591808, 0.0040880586)


def component_position(component):
    position = component['localTransform']['Position']
    # Independent ABI reader: RED4ext WorldPosition::AsVector3 uses (2 << 16).
    # https://github.com/WopsS/RED4ext.SDK/blob/master/include/RED4ext/Scripting/Natives/WorldPosition.hpp
    return tuple(position[axis]['Bits'] / (2 << 16) for axis in ('x', 'y', 'z'))


def rotate(point, quaternion):
    x, y, z = point
    qx, qy, qz, qw = (quaternion[axis] for axis in ('i', 'j', 'k', 'r'))
    # Unit-quaternion rotation, independent of the generator's translation.
    tx, ty, tz = (2 * (qy*z - qz*y), 2 * (qz*x - qx*z), 2 * (qx*y - qy*x))
    return (x + qw*tx + qy*tz - qz*ty,
            y + qw*ty + qz*tx - qx*tz,
            z + qw*tz + qx*ty - qy*tx)


def panel_geometry(document, authored=False):
    root = document['Data']['RootChunk']
    components = root['components'] if authored else root['compiledData']['Data']['Chunks']
    mesh = next(n for n in components if n.get('$type') == 'entMeshComponent'
                and n['name']['$value'] == 'wilsons_range_target_a')
    collider = next(n for n in components if n.get('$type') == 'entColliderComponent'
                    and n['name']['$value'] == 'Collider8407')
    targeting = next(n for n in components if n.get('$type') == 'gameTargetingComponent'
                     and n['name']['$value'] == 'targeting')
    # Deliberately reject the native moving/hanging hierarchy. A root-local
    # panel must not depend on a quest operation starting an animator.
    assert mesh['parentTransform'] is None, 'Panel still depends on its folded animator'
    assert collider['parentTransform'] is None, 'Hit shape still uses the hanging offsets'
    mesh_position = component_position(mesh)
    mesh_orientation = mesh['localTransform']['Orientation']
    normal = rotate((0, 1, 0), mesh_orientation)
    up = rotate((0, 0, 1), mesh_orientation)
    assert abs(normal[2]) < 0.001 and up[2] > 0.999, 'Panel is not vertical'
    corners = [tuple(v + p for v, p in zip(rotate(corner, mesh_orientation), mesh_position))
               for corner in itertools.product(*zip(NATIVE_PANEL_MIN, NATIVE_PANEL_MAX))]
    center = component_position(collider)
    assert targeting['parentTransform'] is None
    assert component_position(targeting) == center, 'Aim-assist point is outside the visible target'
    orientation = collider['localTransform']['Orientation']
    # Collider and panel face the same way, with the box's thin axis horizontal.
    assert rotate((0, 1, 0), orientation) == normal
    shape = collider['colliders'][0]
    handles = {node['HandleId']: node['Data'] for node in outings.walk(document)
               if 'HandleId' in node and 'Data' in node}
    box = shape.get('Data', handles.get(shape.get('HandleRefId')))
    assert box['$type'] == 'physicsColliderBox'
    assert box['localToBody']['position']['X'] == box['localToBody']['position']['Y'] == box['localToBody']['position']['Z'] == 0
    assert tuple(box['localToBody']['orientation'][axis] for axis in ('i', 'j', 'k', 'r')) == (0, 0, 0, 1)
    extents = tuple(box['halfExtents'][axis] for axis in ('X', 'Y', 'Z'))
    for corner in corners:
        assert all(abs(value - origin) <= extent + 0.0001
                   for value, origin, extent in zip(corner, center, extents)), 'Visible panel lies outside the hit shape'
    assert 0.35 < min(c[2] for c in corners) < 0.45, 'Panel bottom has moved below its intended ground clearance'
    assert 1.75 < max(c[2] for c in corners) < 1.85, 'Panel is not at standing target height'
    assert extents[1] < min(extents[0], extents[2]) / 4, 'Hit surface is not a thin upright panel'


class OutingResourceTests(unittest.TestCase):
    def test_world_position_encoding_matches_the_native_fixed_point_format(self):
        native = load(ROOT / 'research/outings/cct_dtn_guns_01_target.ent.json')
        components = native['Data']['RootChunk']['compiledData']['Data']['Chunks']
        anchor = next(n for n in components if n.get('$type') == 'entDebug_ShapeComponent')
        # Known native value and independently measured native transform. This
        # catches a generator and test reader that share the same wrong unit.
        self.assertEqual(anchor['localTransform']['Position']['z']['Bits'], 170454)
        self.assertAlmostEqual(component_position(anchor)[2], 1.3004608154296875, places=8)
        probe = copy.deepcopy(anchor)
        outings.root_transform(probe, (1.0, -1.0, 1.8))
        self.assertEqual(tuple(probe['localTransform']['Position'][axis]['Bits']
                               for axis in ('x', 'y', 'z')), (131072, -131072, 235930))

    def test_geometry_check_rejects_folded_or_misaligned_hit_surfaces(self):
        native = load(ROOT / 'research/outings/cct_dtn_guns_01_target.ent.json')
        generated = outings.sanitize(native)
        for mutation in ('folded', 'short collider', 'displaced collider', 'quarter-height encoding', 'underground targeting'):
            with self.subTest(mutation=mutation):
                document = copy.deepcopy(generated)
                components = document['Data']['RootChunk']['compiledData']['Data']['Chunks']
                mesh = next(n for n in components if n.get('$type') == 'entMeshComponent')
                collider = next(n for n in components if n.get('$type') == 'entColliderComponent')
                if mutation == 'folded':
                    mesh['localTransform']['Orientation'].update(i=-0.70710678118655, r=0.70710678118655)
                elif mutation == 'short collider':
                    collider['colliders'][0]['Data']['halfExtents']['Z'] = 0.38
                elif mutation == 'displaced collider':
                    collider['localTransform']['Position']['z']['Bits'] -= (2 << 16)
                elif mutation == 'quarter-height encoding':
                    for node in components:
                        if node.get('$type') in ('entMeshComponent', 'entColliderComponent', 'gameTargetingComponent'):
                            for axis in ('x', 'y', 'z'):
                                node['localTransform']['Position'][axis]['Bits'] //= 4
                else:
                    targeting = next(n for n in components if n.get('$type') == 'gameTargetingComponent')
                    targeting['localTransform']['Position']['z']['Bits'] = -128537
                with self.assertRaises(AssertionError):
                    panel_geometry(document)

    def test_practice_panel_is_vertical_and_its_hit_shape_covers_the_native_mesh(self):
        native = load(ROOT / 'research/outings/cct_dtn_guns_01_target.ent.json')
        with self.assertRaises(AssertionError, msg='The old folded target must fail the geometry check'):
            panel_geometry(native)
        generated = outings.sanitize(native)
        packed = load(PROJECT / '_build/outings/roundtrip/practice_target.ent.json')
        for label, document in [('authored', generated), ('serialized', packed)]:
            with self.subTest(resource=label):
                panel_geometry(document)
                # Authoring and compiled component tables must both be fixed.
                panel_geometry(document, authored=True)

    def test_practice_prop_cannot_write_the_native_shooting_quest(self):
        native = load(ROOT / 'research/outings/cct_dtn_guns_01_target.ent.json')
        self.assertTrue(any(n.get('$type') == 'FactsDeviceOperation' for n in outings.walk(native)),
                        'negative control must contain the native quest-write operation')
        generated = outings.sanitize(native)
        packed = load(PROJECT / '_build/outings/roundtrip/practice_target.ent.json')
        for label, doc in [('authored', generated), ('serialized', packed)]:
            with self.subTest(resource=label):
                nodes = list(outings.walk(doc))
                self.assertFalse(any(n.get('$type') in ('FactsDeviceOperation', 'SFactOperationData', 'HitOperationsTrigger') for n in nodes))
                devices = [n for n in nodes if n.get('$type') == 'GenericDevice']
                self.assertTrue(devices)
                self.assertTrue(all(n['killRewardDisabled'] == 1 and n['durabilityType'] == 'INVULNERABLE' for n in devices))
                controllers = [n for n in nodes if n.get('$type') == 'GenericDeviceControllerPS']
                self.assertEqual(len(controllers), 1)
                controller = controllers[0]
                self.assertEqual(controller['deviceOperationsSetup']['Data']['operations'], [])
                self.assertEqual(controller['deviceOperationsSetup']['Data']['triggers'], [])
                self.assertEqual((controller['blockSecurityWakeUp'], controller['disableQuickHacks']), (1, 1))

    def test_each_owned_plan_has_its_own_complete_journal_objectives(self):
        journal = load(PROJECT / '_build/journal/panam_happy_ending.journal.json')
        for kind in ('out_beach', 'out_bar', 'out_range', 'private'):
            quests = [n for n in outings.walk(journal) if n.get('$type') == 'gameJournalQuest' and n.get('id') == 'phe_' + kind]
            self.assertEqual(len(quests), 1, kind)
            objectives = [n['id'] for n in outings.walk(quests[0]) if n.get('$type') == 'gameJournalQuestObjective']
            self.assertCountEqual(objectives, ['arrive', 'share', 'finish'])

    def test_all_date_dialogue_is_shipped_with_native_presentation(self):
        selection = load(PROJECT / 'source/voice/selection.json')['categories']
        index = load(PROJECT / 'source/partner-presentation/lines.json')
        # Schema is checked below against the actual table, so missing facial
        # support cannot silently turn a new date into unanimated raw audio.
        ids = {n.get('string_id') for n in outings.walk(index) if 'string_id' in n}
        for category in ('date_beach_arrival', 'date_bar_arrival', 'date_range_arrival', 'date_finish', 'private_invite', 'private_after'):
            rows = selection[category]
            self.assertTrue(any(not row['string_id'].startswith('phe_new_') for row in rows), category)
            for row in rows:
                ident = row['string_id']
                self.assertTrue((PROJECT / ('source/resources/r6/audioware/PanamHappyEnding/phe_vo_' + ident + '.ogg')).is_file(), ident)
                if row.get('speaker') != 'v':
                    self.assertIn(ident, ids, ident)


if __name__ == '__main__':
    unittest.main(verbosity=2)
