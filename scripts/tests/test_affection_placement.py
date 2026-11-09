"""Check paired animation frames and staging against untouched native scene exports."""
import importlib.util
import json
import math
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('affection', ROOT / 'scripts/prepare-affection-scene.py')
BUILDER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BUILDER)


def matrix(pose):
    """Independent homogeneous-matrix representation, without using builder quaternion helpers."""
    (px, py, pz), (x, y, z, w) = pose
    n = x*x+y*y+z*z+w*w
    return [[1-2*(y*y+z*z)/n, 2*(x*y-z*w)/n, 2*(x*z+y*w)/n, px],
            [2*(x*y+z*w)/n, 1-2*(x*x+z*z)/n, 2*(y*z-x*w)/n, py],
            [2*(x*z-y*w)/n, 2*(y*z+x*w)/n, 1-2*(x*x+y*y)/n, pz], [0, 0, 0, 1]]


def multiply(a, b):
    return [[sum(a[i][k]*b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


class AffectionPlacementTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.research = ROOT / 'research/scenes'
        if not (cls.research / 'panam_default.scene.json').exists():
            raise AssertionError('Native scene exports required by the build are unavailable, so nothing could be checked')
        cls.generated = BUILDER.build_scene(str(cls.research))
        cls.layouts = BUILDER.native_layouts(str(cls.research))
        cls.documents = [('generated', cls.generated)]
        path = ROOT / 'panam-happy-ending/_build/affection/roundtrip/phe_affection.scene.json'
        if path.exists():
            cls.documents.append(('serialized', json.loads(path.read_text(encoding='utf-8-sig'))))

    def test_handoff_fades_before_gameplay_resets_and_freezes_return_pose(self):
        for name, document in self.documents:
            nodes = BUILDER.scene_nodes(document['Data']['RootChunk'])
            for tier, section_id in ((BUILDER.N_KISS_TIER3, BUILDER.N_KISS),
                                     (BUILDER.N_HUG_TIER3, BUILDER.N_HUG),
                                     (BUILDER.N_GREET_TIER3, BUILDER.N_GREET),
                                     (BUILDER.N_HOLD_TIER3, BUILDER.N_HOLD)):
                with self.subTest(graph=name, section=section_id):
                    destinations = nodes[tier]['Data']['outputSockets'][0]['destinations']
                    ids = [d['nodeId']['id'] for d in destinations]
                    self.assertIn(section_id, ids)
                    self.assertEqual(len(ids), 2, 'start the section and its fade timer together')
                    timer = nodes[next(i for i in ids if i != section_id)]['Data']
                    delay = timer['questNode']['Data']['condition']['Data']['type']['Data']
                    self.assertEqual(delay['$type'], 'questRealtimeDelay_ConditionType')
                    fade_at = delay['seconds'] * 1000 + delay['miliseconds']
                    handoff_id = timer['outputSockets'][0]['destinations'][0]['nodeId']['id']
                    handoff = nodes[handoff_id]['Data']
                    setter = handoff['questNode']['Data']['type']['Data']
                    self.assertEqual((setter['factName'], setter['value']), (BUILDER.FACT_HANDOFF, 1))
                    fade_id = handoff['outputSockets'][0]['destinations'][0]['nodeId']['id']
                    fade = nodes[fade_id]['Data']
                    settings = fade['questNode']['Data']['type']['Data']
                    self.assertEqual(settings['fadeIn'], 0)
                    events = [e['Data'] for e in nodes[section_id]['Data']['events']]
                    reset_at = min(e['startTime'] for e in events if e['$type'] in
                                   ('scnGameplayTransitionEvent', 'scnUnmountEvent'))
                    self.assertLessEqual(fade_at + settings['duration'] * 1000, reset_at,
                                         'screen must be black before bodies return to gameplay')
                    self.assertEqual(fade['outputSockets'][0]['destinations'], [],
                                     'the parallel fade must not cut the main animation short')
                    if section_id == BUILDER.N_HOLD:
                        self.assertGreaterEqual(fade_at, 14900, 'show the authored hand release first')

    def test_native_hug_and_greeting_relation_is_preserved(self):
        for filename, section_id, p_id, v_id, result_id in (
            ('panam_default.scene.json', 716, 1, 513, BUILDER.N_HUG),
            ('mq055_01_megabuilding.scene.json', 1171, 513, 1537, BUILDER.N_GREET)):
            root = BUILDER.load(str(self.research / filename))['Data']['RootChunk']
            section = BUILDER.find_section(root, section_id)
            panam = BUILDER.find_event(section, 'scnPlaySkAnimEvent', performer=p_id)
            player = BUILDER.find_event(section, 'scnPlaySkAnimEvent', performer=v_id)
            reconstructed = multiply(matrix(BUILDER.pose_of(panam)), matrix(self.layouts[result_id]))
            expected = matrix(BUILDER.pose_of(player))
            for i in range(4):
                for j in range(4):
                    self.assertAlmostEqual(reconstructed[i][j], expected[i][j], places=6)

    def test_pair_relation_survives_world_translation_and_rotation(self):
        for node_id, pose in self.layouts.items():
            for angle in (0, 37, 90, 180, 271):
                a = math.radians(angle)/2
                world = matrix(((120.3, -703.2, 76.1), (0, 0, math.sin(a), math.cos(a))))
                player_world = multiply(world, matrix(pose))
                distance2 = sum((player_world[i][3]-world[i][3])**2 for i in range(3))
                self.assertAlmostEqual(distance2, sum(x*x for x in pose[0]), places=6)

    def test_scene_owns_both_start_poses_in_one_frame(self):
        for name, document in self.documents:
            root = document['Data']['RootChunk']
            for node_id in self.layouts:
                with self.subTest(graph=name, section=node_id):
                    section = BUILDER.find_section(root, node_id)
                    body = [e for e in section['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent'
                            and e['Data']['actorComponent']['$value'] == 'body']
                    for event in body:
                        d = event['Data']
                        if BUILDER.clip_of(d) == [BUILDER.CLIP_FPP_IDLE] and d['startTime'] > 0:
                            continue
                        motion = d['rootMotionData']
                        self.assertEqual(motion['placementMode'], 'TeleportToStart')
                        self.assertEqual(motion['originMarker']['type'], 'Local')
                        self.assertEqual(motion['originMarker']['nodeRef']['$value'], '0')
                        self.assertEqual(motion['originMarker']['localMarkerId']['$value'], 'None')
                        self.assertEqual(motion['originMarker']['entityRef']['dynamicEntityUniqueName']['$value'], 'None')
                        expected = ((0, 0, 0), (0, 0, 0, 1)) if d['performer']['id'] == BUILDER.PANAM else self.layouts[node_id]
                        actual = matrix(BUILDER.pose_of(event))
                        target = matrix(expected)
                        for i in range(4):
                            for j in range(4):
                                self.assertAlmostEqual(actual[i][j], target[i][j], places=5)

    def test_hug_stages_player_before_delayed_synchronized_clip(self):
        for name, document in self.documents:
            section = BUILDER.find_section(document['Data']['RootChunk'], BUILDER.N_HUG)
            body = [e for e in section['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent'
                    and e['Data'].get('performer', {}).get('id') == BUILDER.PLAYER]
            idle = next(e['Data'] for e in body if BUILDER.clip_of(e['Data']) == [BUILDER.CLIP_FPP_IDLE])
            hug = next(e['Data'] for e in body if BUILDER.clip_of(e['Data']) == [BUILDER.CLIP_HUG_V])
            self.assertEqual(idle['startTime'], 0)
            self.assertEqual(idle['duration'], hug['startTime'])
            self.assertEqual(hug['startTime'], 1332)
            self.assertEqual(hug['duration'], 6400)

    def test_kiss_camera_follows_reference_mod_trajectory(self):
        for name, document in self.documents:
            section = BUILDER.find_section(document['Data']['RootChunk'], BUILDER.N_KISS)
            for event in section['events']:
                d = event['Data']
                if d['$type'] == 'scnPlaySkAnimEvent' and d.get('performer', {}).get('id') == BUILDER.PLAYER:
                    self.assertEqual(d['cameraParallaxSpace'], 'Trajectory')
                    self.assertEqual(d['cameraBlendOutDuration'], 1)

    def test_kiss_uses_its_native_eye_preset_without_hug_head_tracking(self):
        source=BUILDER.load(str(self.research/'sq027_09_new_camp_wakeup.scene.json'))['Data']['RootChunk']
        native=BUILDER.find_event(BUILDER.find_section(source,600),'scnLookAtEvent')['Data']
        for _,document in self.documents:
            section=BUILDER.find_section(document['Data']['RootChunk'],BUILDER.N_KISS)
            actual=BUILDER.find_event(section,'scnLookAtEvent')['Data']
            self.assertEqual(actual['basicData']['requests'],native['basicData']['requests'])
            face=BUILDER.find_event(section,'scnPlaySkAnimEvent',performer=BUILDER.PANAM,clip=BUILDER.CLIP_FACIAL_KISS)['Data']
            self.assertEqual(face['actorComponent']['$value'],'head')
            self.assertEqual((face['startTime'],face['duration']),(3000,2219))
            self.assertAlmostEqual(face['animData']['basic']['stretch'],.53256005)
            stops=[e['Data'] for e in section['events'] if e['Data']['$type']=='scnIKEvent']
            self.assertEqual({e['ikData']['chainName']['$value'] for e in stops},{'ikLeftArm','ikRightArm'})
            self.assertTrue(all(e['ikData']['basic']['isStart']==0 for e in stops))

    def test_handholding_uses_own_pair_and_finishes_camera_handback(self):
        duration = round(json.loads((ROOT / 'panam-happy-ending/_build/handholding/layout.json').read_text())['duration']*1000)
        for name, document in self.documents:
            root = document['Data']['RootChunk']
            nodes = BUILDER.scene_nodes(root)
            branch = nodes[BUILDER.N_IS_HOLD]['Data']
            comparison = branch['questNode']['Data']['condition']['Data']['type']['Data']
            self.assertEqual((comparison['factName'],comparison['value']), (BUILDER.FACT_REQUEST,4))
            section = BUILDER.find_section(root,BUILDER.N_HOLD)
            self.assertEqual(section['sectionDuration']['stu'],duration+500)
            events = [e['Data'] for e in section['events']]
            pair = [e for e in events if e['$type']=='scnPlaySkAnimEvent']
            self.assertEqual(len(pair),2)
            self.assertEqual({tuple(BUILDER.clip_of(e)) for e in pair},
                             {(BUILDER.CLIP_HOLD_PANAM,),(BUILDER.CLIP_HOLD_PLAYER,)})
            for event in pair:
                self.assertEqual((event['startTime'],event['duration']),(0,duration))
                self.assertEqual(event['rootMotionData']['trajectoryLOD'],[])
                self.assertEqual(event['animData']['basic']['stretch'],1)
            player = next(e for e in pair if e['performer']['id']==BUILDER.PLAYER)
            self.assertEqual(player['FPPControlActive'],1)
            self.assertEqual(player['playerData']['tierData']['Data']['tier'],'Tier4_FPPCinematic')
            def check_angles(value):
                if isinstance(value,dict):
                    if value.get('$type')=='EulerAngles':
                        self.assertEqual([value[k] for k in ('Pitch','Roll','Yaw')],[0,0,0])
                    for item in value.values():check_angles(item)
                elif isinstance(value,list):
                    for item in value:check_angles(item)
            check_angles(player['genderSpecificParams'])
            self.assertTrue(any(e['$type']=='scnUnmountEvent' and e['startTime']==duration for e in events))
            tier = nodes[BUILDER.N_HOLD_TIER1]['Data']['questNode']['Data']['type']['Data']
            self.assertEqual(tier['tier'],'Tier1_FullGameplay')


if __name__ == '__main__':
    unittest.main(verbosity=2)
