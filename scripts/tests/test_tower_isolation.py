"""Tower resource regressions; these checks neither build nor run the game.

The full validator supplies a fresh binary readback in _build/validation.  The
generated JSON is always checked; an existing readback is checked as well and
must match the current source binary rather than silently using old evidence.
"""
import importlib.util
import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'panam-happy-ending/_build'
ARCHIVE = ROOT / 'panam-happy-ending/source/archive/panam_happy_ending'
spec = importlib.util.spec_from_file_location('tower_resource_helpers', ROOT / 'scripts/prepare-affection-scene.py')
a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)

STAGING = set(range(4000, 4020))
REACHABLE = {702, 593, 596, 598, 600, 1256, 1493, 1495, 2416, 2422, 2599, 238} | STAGING
EDGES = {
    (702, 0, 0, 4001, 0, 0),
    (4001, 0, 0, 4000, 0, 1),
    (4000, 0, 0, 4002, 0, 0),
    (4002, 0, 0, 4012, 0, 1),
    (4002, 0, 0, 4004, 0, 1),
    (4002, 0, 0, 4005, 0, 1),
    (4003, 0, 0, 4006, 0, 1),
    (4004, 0, 0, 4010, 0, 0),
    (4005, 0, 0, 4010, 0, 0),
    (4006, 0, 0, 4007, 0, 1),
    (4007, 0, 0, 4008, 0, 0),
    (4008, 0, 0, 4009, 0, 1),
    (4008, 1, 0, 4004, 0, 0),
    (4008, 1, 0, 4005, 0, 0),
    (4008, 1, 0, 4016, 0, 0),
    (4009, 0, 0, 593, 0, 0),
    (4010, 0, 0, 4011, 0, 0),
    (4010, 1, 0, 4003, 0, 0),
    (4010, 1, 0, 4004, 0, 0),
    (4010, 1, 0, 4005, 0, 0),
    (4010, 1, 0, 4007, 0, 0),
    (4010, 1, 0, 4013, 0, 0),
    (4010, 1, 0, 4016, 0, 0),
    (4012, 0, 0, 4013, 0, 1),
    (4013, 0, 0, 4014, 0, 1),
    (4014, 0, 0, 4007, 0, 1),
    (4014, 0, 1, 4015, 0, 1),
    (4015, 0, 0, 4007, 0, 1),
    (4015, 0, 0, 4016, 0, 1),
    (4015, 0, 1, 4003, 0, 1),
    (4016, 0, 0, 4017, 0, 1),
    (593, 2, 0, 596, 0, 0),
    (596, 0, 0, 1493, 0, 1),
    (596, 0, 1, 598, 0, 0),
    (596, 1, 0, 2599, 0, 1),
    (1493, 0, 0, 4018, 0, 1),
    (4018, 0, 0, 2422, 0, 0),
    (2422, 0, 0, 2416, 0, 0),
    (2422, 0, 1, 600, 0, 0),
    (600, 0, 0, 1495, 0, 1),
    (1495, 0, 0, 4019, 0, 1),
    (4019, 0, 0, 238, 0, 0),
    (598, 2, 0, 1256, 0, 0),
    (1256, 0, 0, 238, 0, 0),
}
PHASE_EDGES = {
    (0, 'Out', 1, 'Active'),
    (1, 'Out', 2, 'Active'),
    (2, 'Out', 3, 'In'),
    (3, 'Out', 4, 'phe_tower_reunion_in'),
    (4, 'phe_tower_reunion_out', 5, 'Succeeded'),
    (5, 'Out', 6, 'In'),
    (6, 'Out', 7, 'Succeeded'),
    (7, 'Out', 8, 'In'),
    (8, 'Out', 9, 'In'),
    (4, 'Default INT', 10, 'In'),
    (4, 'Default RET', 11, 'In'),
    (10, 'Out', 12, 'In'),
    (11, 'Out', 13, 'In'),
    (4, 'phe_tower_reunion_retry', 14, 'In'),
    (14, 'Out', 15, 'In'),
    (15, 'Out', 16, 'In'),
    (16, 'Out', 17, 'In'),
    (17, 'Out', 18, 'In'),
    (18, 'Out', 19, 'In'),
    (19, 'Out', 1, 'Active'),
}


def load(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def walk(value):
    if isinstance(value, dict):
        yield value
        for item in value.values():
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)


def nodes(root):
    return {item['Data']['nodeId']['id']: item['Data'] for item in root['sceneGraph']['Data']['graph']}


def edges(node):
    return [
        (node['nodeId']['id'], socket['stamp']['name'], socket['stamp']['ordinal'],
         target['nodeId']['id'], target['isockStamp']['name'], target['isockStamp']['ordinal'])
        for socket in node.get('outputSockets', []) for target in socket['destinations']
    ]


def reachable(index, entry):
    seen, stack = set(), [entry]
    while stack:
        ident = stack.pop()
        if ident in seen:
            continue
        seen.add(ident)
        stack.extend(edge[3] for edge in edges(index[ident]))
    return seen


def canonical(document):
    # Native serialization renumbers handles and stores floats at float32.
    return a.float32(a.inline_handles(document))


class TowerIsolationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.native = load(ROOT / 'research/vanilla_sq027_json/sq027_09_new_camp_wakeup.scene.json')
        cls.native_root = canonical(cls.native)['Data']['RootChunk']
        cls.native_nodes = nodes(cls.native_root)
        cls.scenes = []
        for path in (BUILD / 'tower-scene/tower_reunion.scene.json',
                     BUILD / 'validation/tower_reunion.scene.json'):
            if path.exists():
                cls.scenes.append((path, load(path)))
        if not cls.scenes or cls.scenes[0][0].parent.name != 'tower-scene':
            raise AssertionError('Build the generated Tower scene before running its resource tests.')

    def test_native_indexed_tables_and_all_nodes_are_retained(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                root = canonical(document)['Data']['RootChunk']
                index = nodes(root)
                self.assertEqual(len(index), len(root['sceneGraph']['Data']['graph']))
                self.assertEqual(set(index), set(self.native_nodes) | STAGING)
                self.assertEqual([x['actorId']['id'] for x in root['actors']],
                                 [x['actorId']['id'] for x in self.native_root['actors']])
                self.assertEqual([x['propId']['id'] for x in root['props']],
                                 [x['propId']['id'] for x in self.native_root['props']])
                for key in ('screenplayStore', 'locStore', 'workspots', 'workspotInstances', 'referencePoints'):
                    self.assertEqual(root[key], self.native_root[key], key)
                refs = root['resouresReferences']
                original_refs = self.native_root['resouresReferences']
                native_count = len(original_refs['cinematicAnimSets'])
                self.assertEqual(len(refs['cinematicAnimSets']), native_count + 1)
                self.assertEqual(len(refs['cinematicAnimNames']), native_count + 1)
                self.assertEqual(refs['cinematicAnimSets'][:native_count], original_refs['cinematicAnimSets'])
                self.assertEqual(refs['cinematicAnimNames'][:native_count], original_refs['cinematicAnimNames'])
                self.assertEqual({k: v for k, v in refs.items() if k not in ('cinematicAnimSets', 'cinematicAnimNames')},
                                 {k: v for k, v in original_refs.items() if k not in ('cinematicAnimSets', 'cinematicAnimNames')})
                self.assertEqual(refs['cinematicAnimSets'][native_count]['asyncAnimSet']['DepotPath']['$value'], a.KISS_PLAYER)
                self.assertEqual([name['$value'] for name in refs['cinematicAnimNames'][native_count]['animationNames']],
                                 [a.CLIP_KISS_CAMERA])
                players = json.loads(json.dumps(self.native_root['playerActors']))
                player = next(actor for actor in players if actor['actorId']['id'] == 8)
                player['bodyCinematicAnimSets'].append({'$type': 'scnCinematicAnimSetSRRefId', 'id': native_count})
                self.assertEqual(root['playerActors'], players)

    def test_only_the_exact_native_camp_entry_can_be_acquired(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                root = document['Data']['RootChunk']
                actors = {x['actorId']['id']: x for x in root['actors']}
                self.assertEqual(set(actors), set(range(8)))
                panam = actors[0]
                self.assertEqual(panam['acquisitionPlan'], 'spawnSet')
                expected = json.loads(json.dumps(self.native_root['actors'][0]))
                for key in ('isEnabled', 'spawnOnStart', 'alwaysSpawned'):
                    expected['spawnDespawnParams'][key] = 0
                self.assertEqual(canonical(panam), expected,
                                 'native entry, appearance and release contract changed')
                self.assertEqual(panam['spawnSetParams']['reference']['$value'], '#panam')
                self.assertEqual(panam['spawnSetParams']['entryName']['$value'], 'panam')
                params = panam['spawnDespawnParams']
                self.assertEqual(params['dynamicEntityUniqueName']['$value'], 'None')
                for key in ('isEnabled', 'spawnOnStart', 'alwaysSpawned'):
                    self.assertEqual(params[key], 0, key)
                self.assertEqual((params['findInWorld'], params['keepAlive']), (0, 0))
                for ident in range(1, 8):
                    actor = actors[ident]
                    self.assertEqual(actor['acquisitionPlan'], 'spawnDespawn', ident)
                    for key in ('isEnabled', 'spawnOnStart', 'alwaysSpawned'):
                        self.assertEqual(actor['spawnDespawnParams'][key], 0, (ident, key))

    def test_unused_props_cannot_acquire_resident_inventory(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                root = document['Data']['RootChunk']
                for prop in root['props']:
                    self.assertEqual(prop['entityAcquisitionPlan'], 'spawnDespawn')
                    for key in ('isEnabled', 'spawnOnStart', 'alwaysSpawned'):
                        self.assertEqual(prop['spawnDespawnParams'][key], 0, (prop['propId']['id'], key))
                index = nodes(root)
                for ident in reachable(index, 702):
                    for item in walk(index[ident]):
                        if item.get('$type') == 'scnPropId':
                            self.assertEqual(item['id'], 0xFFFFFFFF)

    def test_reachable_lifecycle_edges_are_isolated_and_complete(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                root = document['Data']['RootChunk']
                index = nodes(root)
                self.assertEqual([(x['name']['$value'], x['nodeId']['id']) for x in root['entryPoints']],
                                 [('phe_tower_reunion_in', 702)])
                self.assertEqual([(x['name']['$value'], x['nodeId']['id']) for x in root['exitPoints']],
                                 [('phe_tower_reunion_out', 238), ('phe_tower_reunion_retry', 4011)])
                for node in index.values():
                    for edge in edges(node):
                        self.assertIn(edge[3], index, edge)
                used = reachable(index, 702)
                self.assertEqual(used, REACHABLE)
                actual = [edge for ident in used for edge in edges(index[ident])]
                self.assertEqual(len(actual), len(set(actual)), 'duplicate scene destinations')
                self.assertEqual(set(actual), EDGES)
                self.assertEqual(index[238]['type'], 'Terminating')
                self.assertEqual(index[238]['outputSockets'], [])
                self.assertEqual((index[4011]['type'], index[4011]['outputSockets']), ('Terminating', []))

    def test_choice_keeps_native_acceptance_sockets_without_camp_cleanup(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                choice = nodes(document['Data']['RootChunk'])[596]
                self.assertEqual([x['screenplayOptionId']['id'] for x in choice['options']], [1794, 2050])
                condition = choice['options'][0]['questCondition']['Data']
                self.assertEqual(condition['$type'], 'questFactsDBCondition')
                self.assertEqual((condition['type']['Data']['factName'], condition['type']['Data']['comparisonType'],
                                  condition['type']['Data']['value']), ('phe_tower_kiss_space_clear', 'Greater', 0))
                self.assertIsNone(choice['options'][1]['questCondition'])
                self.assertEqual([(x['stamp']['name'], x['stamp']['ordinal']) for x in choice['outputSockets']],
                                 [(0, 0), (0, 1)] + [(name, 0) for name in range(1, 7)])
                lifecycle = [edge for edge in edges(choice) if edge[1:3] == (1, 0)]
                self.assertEqual(lifecycle, [(596, 1, 0, 2599, 0, 1)])

    def test_only_own_staging_receipts_camera_and_tier1_mutations_are_reachable(self):
        expected = {
            1493: ('questCameraClippingPlane_NodeType', 'VeryNear'),
            1495: ('questCameraClippingPlane_NodeType', 'Normal'),
            2599: ('questSetTier_NodeType', 'Tier1_FullGameplay'),
            4000: ('questSetVar_NodeType', 'phe_tower_scene_entered_count'),
            4006: ('questSetVar_NodeType', 'phe_tower_stage_move_done'),
            4009: ('questSetVar_NodeType', 'phe_tower_stage_completed_count'),
            4012: ('questSetVar_NodeType', 'phe_tower_stage_route'),
            4017: ('questSetVar_NodeType', 'phe_tower_stage_move_done'),
            4018: ('questSetVar_NodeType', 'phe_tower_kiss_arms_check'),
            4019: ('questSetVar_NodeType', 'phe_tower_kiss_arms_check'),
        }
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                index = nodes(document['Data']['RootChunk'])
                quest_nodes = {ident: index[ident] for ident in reachable(index, 702)
                               if index[ident]['$type'] == 'scnQuestNode'}
                conditions = {4003, 4004, 4005, 4007, 4013, 4014, 4015, 4016}
                self.assertEqual(set(quest_nodes), set(expected) | conditions,
                                 'foreign quest nodes are reachable')
                actual = {}
                for ident, node in quest_nodes.items():
                    if ident in conditions:
                        continue
                    mutation = node['questNode']['Data']['type']['Data']
                    actual[ident] = (mutation['$type'], mutation.get('preset', mutation.get('tier', mutation.get('factName'))))
                    if ident in (4000, 4009):
                        self.assertEqual((mutation['setExactValue'], mutation['value']), (0, 1))
                    if ident in (4006, 4012, 4017, 4018):
                        self.assertEqual((mutation['setExactValue'], mutation['value']), (1, 1))
                    if ident == 4019:
                        self.assertEqual((mutation['setExactValue'], mutation['value']), (1, 0))
                self.assertEqual(actual, expected)
                self.assertEqual(index[2599]['outputSockets'][0]['destinations'], [])

    def test_staging_uses_native_actor_navigation_then_independent_clearance(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                index = nodes(document['Data']['RootChunk'])
                acquisition = index[4001]
                self.assertEqual(acquisition['sectionDuration']['stu'], 250)
                self.assertEqual({x['actorId']['id'] for x in acquisition['actorBehaviors']}, {0, 8})
                self.assertEqual([e['Data']['$type'] for e in acquisition['events']],
                                 ['scnPlaySkAnimEvent', 'scnGameplayTransitionEvent', 'scneventsSocket'])
                body, transition, signal = [e['Data'] for e in acquisition['events']]
                self.assertEqual((body['performer']['id'], body['rootMotionData']['enabled']), (1, 0))
                self.assertEqual((body['convertToAdditive'], body['animData']['weight']), (0, 1))
                self.assertIsNone(body['poseBlendOutWorkspot'])
                self.assertEqual((transition['performer']['id'], transition['vehState'], transition['startTime'],
                                  transition['duration']), (1, 'IdleStand', 249, 0))
                self.assertIsNone(transition['scalingData'])
                self.assertEqual((signal['startTime'], signal['osockStamp']['name']), (249, 0))
                for ident, kind, comparison, value in ((4013, 'questPauseConditionNodeDefinition', 'Greater', 1),
                                                       (4014, 'questConditionNodeDefinition', 'Equal', 2),
                                                       (4015, 'questConditionNodeDefinition', 'Equal', 4)):
                    node = index[ident]['questNode']['Data']
                    check = node['condition']['Data']['type']['Data']
                    self.assertEqual((node['$type'], check['factName'], check['comparisonType'], check['value']),
                                     (kind, 'phe_tower_stage_route', comparison, value))
                self.assertEqual([s['$value'] for s in index[4014]['osockMappings']], ['True', 'False'])
                command = index[4003]['questNode']['Data']
                self.assertEqual(command['$type'], 'questMovePuppetNodeDefinition')
                self.assertEqual(command['entityReference']['reference']['$value'], '#panam')
                self.assertEqual([x['$value'] for x in command['entityReference']['names']], ['panam'])
                params = command['nodeParams']['Data']
                self.assertEqual((params['$type'], params['movementType'], params['desiredDistanceFromTarget']),
                                 ('questMoveToParams', 'Walk', 1.5))
                for key in ('movementTargetRef', 'facingTargetRef'):
                    ref = params[key]['Data']
                    self.assertEqual((ref['refLocalPlayer'], ref['mainPlayerObject']), (1, 0))
                    self.assertEqual(ref['entityReference']['reference']['$value'], '0')
                    self.assertEqual(ref['entityReference']['names'], [])
                for key in ('useStart', 'useStop', 'finishWhenDestinationReached', 'rotateEntityTowardsFacingTarget'):
                    self.assertEqual(params[key], 1, key)
                for key in ('executeWhileDespawned', 'ignoreNavigation', 'ignoreInCombat', 'repeatCommandOnInterrupt'):
                    self.assertEqual(params[key], 0, key)
                for ident, fact in ((4004, 'phe_tower_stage_abort'), (4007, 'phe_tower_stage_ready')):
                    condition = index[ident]['questNode']['Data']['condition']['Data']['type']['Data']
                    self.assertEqual((condition['factName'], condition['comparisonType'], condition['value']),
                                     (fact, 'Greater', 0))
                delay = index[4005]['questNode']['Data']['condition']['Data']['type']['Data']
                self.assertEqual((delay['$type'], delay['seconds'], delay['minutes'], delay['hours'], delay['miliseconds']),
                                 ('questRealtimeDelay_ConditionType', 35, 0, 0, 0))
                for source in (4008, 4010):
                    for edge in edges(index[source]):
                        if edge[1] == 1:
                            self.assertEqual(index[edge[3]]['isockMappings'][edge[5]]['$value'], 'CutDestination')

    def test_native_performances_and_paired_kiss_bindings_are_unchanged(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                root = canonical(document)['Data']['RootChunk']
                index = nodes(root)
                for ident in (593, 598, 600, 1256, 2416):
                    actual = {k: v for k, v in index[ident].items() if k not in ('outputSockets', 'actorBehaviors')}
                    native = json.loads(json.dumps({k: v for k, v in self.native_nodes[ident].items()
                                                   if k not in ('outputSockets', 'actorBehaviors')}))
                    if ident == 600:
                        player = next(e['Data'] for e in native['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent'
                                      and e['Data']['performer']['id'] == 2049)
                        player['animName']['Data']['unk1'][0]['$value'] = a.CLIP_KISS_CAMERA
                        player['cameraParallaxSpace'] = 'Trajectory'
                        marker = player['rootMotionData']['originMarker']
                        marker.update({'type': 'Entity', 'isMounted': 0})
                        marker['nodeRef'].update({'$storage': 'uint64', '$value': '0'})
                        marker['entityRef']['reference'].update({'$storage': 'string', '$value': '#panam'})
                        marker['entityRef']['names'] = [{'$type': 'CName', '$storage': 'string', '$value': 'panam'}]
                    if ident == 2416:
                        blink = [event for event in native['events']
                                 if event['Data']['$type'] == 'scneventsVFXEvent'
                                 and event['Data']['effectEntry']['effectName']['$value'] == 'blink_slow']
                        self.assertEqual(len(blink), 1)
                        data = blink[0]['Data']
                        self.assertEqual((data['performerId']['id'], data['action'], data['startTime']),
                                         (2049, 'Play', 3416))
                        native['events'].remove(blink[0])
                    self.assertEqual(actual, native, ident)
                    expected_behaviors = [x for x in self.native_nodes[ident]['actorBehaviors']
                                          if x['actorId']['id'] in (0, 8)]
                    self.assertEqual(index[ident]['actorBehaviors'], expected_behaviors, ident)
                kiss = index[600]
                paired = [e['Data'] for e in kiss['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent']
                self.assertEqual({e['performer']['id'] for e in paired}, {1, 2049})
                self.assertEqual(len(paired), 2)
                self.assertTrue(all(e['startTime'] == 0 for e in paired))
                for ident, performer in ((600, 1), (1256, 1)):
                    node = index[ident]
                    transitions = [e['Data'] for e in node['events']
                                   if e['Data']['$type'] == 'scnGameplayTransitionEvent']
                    self.assertEqual(len(transitions), 1)
                    self.assertEqual(transitions[0]['performer']['id'], performer)
                    self.assertLess(transitions[0]['startTime'], node['sectionDuration']['stu'])
                for ident in REACHABLE:
                    for item in walk(index[ident]):
                        if item.get('$type') == 'scnActorId':
                            self.assertIn(item['id'], (0, 8, 0xFFFFFFFF))
                        if item.get('$type') == 'scnPerformerId':
                            self.assertIn(item['id'], (1, 2049, 0xFFFFFF00))
                for ident in (593, 598, 2416):
                    for event in index[ident]['events']:
                        data = event['Data']
                        if data['$type'] == 'scnDialogLineEvent':
                            sid = data['screenplayLineId']['id']
                            self.assertEqual(root['screenplayStore']['lines'][sid >> 8]['itemId']['id'], sid)
                # The parallel dialogue completes before the kiss's terminating
                # path; a later line must never be silently cut by scene end.
                last_line_end = max(e['Data']['startTime'] + e['Data']['duration']
                                    for e in index[2416]['events'] if e['Data']['$type'] == 'scnDialogLineEvent')
                self.assertLessEqual(last_line_end, kiss['sectionDuration']['stu'])

    def test_interrupt_and_return_measure_the_native_camp_entry(self):
        for path, document in self.scenes:
            with self.subTest(resource=str(path)):
                scenarios = document['Data']['RootChunk']['interruptionScenarios']
                self.assertEqual(len(scenarios), 1)
                scenario = scenarios[0]
                self.assertEqual(canonical(scenarios), self.native_root['interruptionScenarios'])
                self.assertEqual((scenario['enabled'], scenario['name']['$value']), (1, 'Default'))
                for key, kind, comparison, distance in (
                    ('interruptConditions', 'scnCheckPlayerTargetEntityDistanceInterruptCondition', 'Greater', 35),
                    ('returnConditions', 'scnCheckPlayerTargetEntityDistanceReturnCondition', 'Less', 15),
                ):
                    self.assertEqual(len(scenario[key]), 1)
                    condition = scenario[key][0]['Data']
                    self.assertEqual(condition['$type'], kind)
                    params = condition['params']
                    self.assertEqual((params['comparisonType'], params['distance']), (comparison, distance))
                    target = params['targetEntity']
                    self.assertEqual(target['type'], 'EntityRef')
                    self.assertEqual(target['dynamicEntityUniqueName']['$value'], 'None')
                    self.assertEqual(target['reference']['$value'], '#panam')
                    self.assertEqual(target['names'], [])

    def test_native_scene_phase_interrupts_never_complete_or_restart(self):
        paths = [BUILD / 'tower-scene-phase/tower_reunion_scene.questphase.json']
        readback = BUILD / 'validation/tower_reunion_scene.questphase.json'
        if readback.exists():
            paths.append(readback)
        for path in paths:
            with self.subTest(resource=str(path)):
                index, actual = a.phase_graph(load(path))
                self.assertEqual(actual, PHASE_EDGES)
                self.assertEqual(index[4]['sceneFile']['DepotPath']['$value'], r'panam_happy_ending\scenes\tower_reunion.scene')
                for ident, value in ((3, 1), (6, 0), (10, 0), (11, 1)):
                    mutation = index[ident]['type']['Data']
                    self.assertEqual((mutation['factName'], mutation['value'], mutation['setExactValue']),
                                     ('phe_epilogue_active', value, 1))
                for ident, fact in ((12, 'phe_tower_scene_int_count'), (13, 'phe_tower_scene_ret_count')):
                    mutation = index[ident]['type']['Data']
                    self.assertEqual((mutation['factName'], mutation['value'], mutation['setExactValue']),
                                     (fact, 1, 0))
                    self.assertFalse(any(edge[0] == ident for edge in actual), 'diagnostic receipt must be a leaf')
                # Interruption signals remain separate from the success chain.
                for entry in (10, 11):
                    seen, pending = set(), [entry]
                    while pending:
                        node = pending.pop()
                        if node in seen:
                            continue
                        seen.add(node)
                        pending.extend(edge[2] for edge in actual if edge[0] == node)
                    self.assertTrue(seen.isdisjoint({4, 5, 6, 7, 8, 9}), seen)
                self.assertEqual((index[8]['type']['Data']['factName'], index[8]['type']['Data']['value']),
                                 ('phe_tower_reunion_scene_done', 1))
                self.assertEqual(index[9]['type'], 'Terminating')
                for ident, fact, value, exact in (
                    (14, 'phe_epilogue_active', 0, 1),
                    (15, 'phe_tower_reunion_arrived', 0, 1),
                    (16, 'phe_tower_native_actor_handoff', 0, 1),
                    (17, 'phe_tower_kiss_space_clear', 0, 1),
                    (18, 'phe_tower_stage_failed_count', 1, 0),
                    (19, 'phe_tower_reunion_arrival_watch', 1, 1),
                ):
                    mutation = index[ident]['type']['Data']
                    self.assertEqual((mutation['factName'], mutation['value'], mutation['setExactValue']),
                                     (fact, value, exact))

    def test_existing_binary_readback_is_fresh_and_semantically_identical(self):
        readback = BUILD / 'validation/tower_reunion.scene.json'
        if not readback.exists():
            self.skipTest('The full validator has not produced a binary readback yet.')
        binary = ARCHIVE / 'scenes/tower_reunion.scene'
        self.assertGreaterEqual(readback.stat().st_mtime_ns, binary.stat().st_mtime_ns,
                                'Tower binary readback is stale; run the full resource validator.')
        generated = load(BUILD / 'tower-scene/tower_reunion.scene.json')
        left, right = canonical(generated)['Data'], canonical(load(readback))['Data']
        difference = a.first_difference(left, right, 'tower_reunion.scene')
        self.assertFalse(difference, difference)


if __name__ == '__main__':
    unittest.main()
