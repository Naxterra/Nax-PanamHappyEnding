# Builds the affection scene (kiss, hug and greeting) and its quest phase from vanilla game data.
#
# Usage:
#   python -I prepare-affection-scene.py build  <workspace root>
#   python -I prepare-affection-scene.py verify <workspace root>
#
# "build" reads WolvenKit 10 exports of vanilla scenes from research\scenes and writes
# panam-happy-ending\_build\affection\phe_affection.scene.json and phe_affection.questphase.json.
# "verify" compares those files with the JSON that WolvenKit writes back after it has turned them
# into game resources (panam-happy-ending\_build\affection\roundtrip). Both modes stop with an
# error message and a non-zero exit code on the first problem.
#
# The scene is a copy of base\quest\primary_characters\default_dialogues\panam_default.scene. Every
# vanilla node and actor stays in the file. The vanilla entry is rewired to a new path, and the old
# nodes stay unreachable, because the scene tables point at them by id.

import copy
import json
import os
import struct
import sys

SCENE_DEPOT = 'panam_happy_ending\\scenes\\phe_affection.scene'
PHASE_DEPOT = 'panam_happy_ending\\quest\\phe_affection.questphase'
ENTRY_NAME = 'phe_affection_in'
EXIT_NAME = 'phe_affection_out'
ABORT_EXIT_NAME = 'phe_affection_aborted'
PANAM_UNIQUE_NAME = 'phe_affection_panam'
PANAM_BORROW_TAG = 'phe_affection_borrowed_companion'

FACT_REQUEST = 'phe_affection_request'
FACT_GO = 'phe_affection_go'
FACT_RUNNING = 'phe_affection_running'
FACT_ABORT = 'phe_affection_abort'
FACT_DONE = 'phe_affection_done'
FACT_PRIVATE_BLACK = 'phe_affection_private_black'
ALL_FACTS = {FACT_REQUEST, FACT_GO, FACT_RUNNING, FACT_ABORT, FACT_DONE, FACT_PRIVATE_BLACK}

PANAM_ACTOR = 0
HOLO_ACTOR = 1
PLAYER_ACTOR = 2
PANAM = 1          # performer id of actor 0 (actor id * 256 + 1)
HOLO = 257         # performer id of actor 1
PLAYER = 513       # performer id of player actor 2

# Scene node ids of the new path. The vanilla scene uses ids up to 908.
N_START = 1        # vanilla start node, entry point renamed to phe_affection_in
N_END = 2          # vanilla end node, exit point renamed to phe_affection_out
N_FADE_OUT = 1001
N_WAIT_GO = 1002
N_FADE_IN = 1003
N_IS_KISS = 1004
N_IS_HUG = 1005
N_IS_GREET = 1006
N_IS_HOLD = 1007
N_IS_PROBE, N_PROBE_WAIT_GO = 1008, 1009
N_KISS_TIER3, N_KISS, N_KISS_TIER1 = 1010, 1011, 1012
N_HUG_TIER3, N_HUG, N_HUG_TIER1 = 1020, 1021, 1022
N_GREET_TIER3, N_GREET, N_GREET_TIER1 = 1030, 1031, 1032
N_HOLD_TIER3, N_HOLD, N_HOLD_TIER1 = 1040, 1041, 1042
N_ABORT_SECTION, N_ABORT_TIER1, N_ABORT_END = 1050, 1051, 1052
# section: (tier3, tier1, abort watcher, normal cut-watcher, abort cut-section)
ABORT_ROUTES = {
    N_KISS: (N_KISS_TIER3, N_KISS_TIER1, 1013, 1014, 1015),
    N_HUG: (N_HUG_TIER3, N_HUG_TIER1, 1023, 1024, 1025),
    N_GREET: (N_GREET_TIER3, N_GREET_TIER1, 1033, 1034, 1035),
    N_HOLD: (N_HOLD_TIER3, N_HOLD_TIER1, 1043, 1044, 1045),
}
NEW_NODE_IDS = [N_FADE_OUT, N_WAIT_GO, N_FADE_IN, N_IS_KISS, N_IS_HUG, N_IS_GREET, N_IS_PROBE, N_PROBE_WAIT_GO,
                N_KISS_TIER3, N_KISS, N_KISS_TIER1, N_HUG_TIER3, N_HUG, N_HUG_TIER1,
                N_GREET_TIER3, N_GREET, N_GREET_TIER1, N_IS_HOLD, N_HOLD_TIER3, N_HOLD, N_HOLD_TIER1,
                N_ABORT_SECTION, N_ABORT_TIER1, N_ABORT_END]
NEW_NODE_IDS += [node for route in ABORT_ROUTES.values() for node in route[2:]]
N_IS_PRIVATE, N_PRIVATE_TIER3, N_PRIVATE_KISS = 1060, 1061, 1062
N_PRIVATE_MARK, N_PRIVATE_DARKEN, N_PRIVATE_HOLD_ENTRY, N_PRIVATE_HOLD = 1066, 1067, 1068, 1069
N_PRIVATE_REVEAL, N_PRIVATE_CLEAR, N_PRIVATE_RETURN_ENTRY, N_PRIVATE_RETURN = 1073, 1074, 1075, 1076
N_PRIVATE_TIER1, N_PRIVATE_ABORT_REVEAL, N_PRIVATE_ABORT_CLEAR = 1080, 1081, 1082
N_KISS_CLIP_NEAR, N_KISS_CLIP_NORMAL = 1090, 1091
N_PRIVATE_CLIP_NEAR, N_PRIVATE_CLIP_NORMAL = 1092, 1093
N_ABORT_CLIP_KISS, N_ABORT_CLIP_PRIVATE, N_ABORT_CLIP_NORMAL = 1094, 1095, 1096
PRIVATE_ROUTES = {
    N_PRIVATE_KISS: (N_PRIVATE_TIER3, N_PRIVATE_CLIP_NORMAL, 1063, 1064, 1065),
    N_PRIVATE_HOLD: (N_PRIVATE_HOLD_ENTRY, N_PRIVATE_REVEAL, 1070, 1071, 1072),
    N_PRIVATE_RETURN: (N_PRIVATE_RETURN_ENTRY, N_PRIVATE_TIER1, 1077, 1078, 1079),
}
NEW_NODE_IDS += list(range(1060, 1083))
NEW_NODE_IDS += list(range(1090, 1097))


SQ027_FEMALE = r'base\animations\quest\side_quests\sq027\sq027_09_new_camp_wakeup\synced\synced__sq027_09_new_camp_wakeup__female_average.anims'
SQ027_PLAYER = r'base\animations\quest\side_quests\sq027\sq027_09_new_camp_wakeup\synced\synced__sq027_09_new_camp_wakeup__player_male.anims'
MQ055_FEMALE = r'base\animations\quest\minor_quests\mq055\synced\synced__mq055_female_average.anims'
MQ055_PLAYER = r'base\animations\quest\minor_quests\mq055\synced\synced__mq055_player_male.anims'
Q203_FEMALE = r'base\animations\quest\main_quests\epilogue\q203\q203_02d_panam\synced\synced__q203_02d_panam__female_average.anims'
Q203_PLAYER = r'base\animations\quest\main_quests\epilogue\q203\q203_02d_panam\synced\synced__q203_02d_panam__player_male.anims'
FACIAL_FEMALE = r'base\animations\facial\female_average\interactive_scene\generic_average_female_facial_gestures.anims'
LOCO_MALE = r'base\animations\player\male\body\player_locomotion_sick.anims'
LOCO_FEMALE = r'base\animations\player\female\body\player_locomotion_johnny_guitar.anims'

CLIP_KISS_PANAM = 'synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_female_average'
CLIP_KISS_V = 'synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_man_player_1'
KISS_PLAYER = r'panam_happy_ending\animations\phe_kiss_player.anims'
CLIP_KISS_CAMERA = 'phe_kiss_player'
CLIP_HUG_PANAM = 'synced__v_panam_final_goodbye_hug__01__panam'
CLIP_HUG_V = 'synced__v_panam_final_goodbye_hug__01__player'
CLIP_GREET_PANAM = 'synced__panam_greeting_apartment_female_average'
CLIP_GREET_V = 'synced__panam_greeting_apartment_player'
CLIP_FACIAL_KISS = 'other_gesture__kiss__female__01'
CLIP_FPP_IDLE = 'fpp_idle_stand'
PANAM_IDLE = 'stand__rh_on_hip__01'
HOLD_FEMALE = r'panam_happy_ending\animations\phe_holdhands_panam.anims'
HOLD_PLAYER = r'panam_happy_ending\animations\phe_holdhands_player.anims'
CLIP_HOLD_PANAM = 'phe_holdhands_panam'
CLIP_HOLD_PLAYER = 'phe_holdhands_player'

# All actor poses are derived from the untouched native pair, not hand-tuned distances.
# Both actors use the same scene-local coordinate frame. The scene owns placement, avoiding a
# teleport request competing with the scene's ownership of the player.


class BuildError(Exception):
    pass


def fail(message):
    raise BuildError(message)


def check(condition, message):
    if not condition:
        fail(message)


def load(path):
    check(os.path.isfile(path), f'missing input file: {path}')
    with open(path, encoding='utf-8-sig') as handle:
        return json.load(handle)


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline='\n') as handle:
        json.dump(data, handle, indent=2, ensure_ascii=False)
        handle.write('\n')


def cname(value):
    return {'$type': 'CName', '$storage': 'string', '$value': value}


def noderef(value):
    if value in (None, '', '0'):
        return {'$type': 'NodeRef', '$storage': 'uint64', '$value': '0'}
    return {'$type': 'NodeRef', '$storage': 'string', '$value': value}


def tweakdbid(value):
    return {'$type': 'TweakDBID', '$storage': 'string', '$value': value}


# ------------------------------------------------------------------ handles

class Handles:
    """Index of every handle in one WolvenKit JSON document, so copies can inline shared handles."""

    def __init__(self, document):
        self.by_id = {}
        self._index(document)

    def _index(self, value):
        if isinstance(value, dict):
            if 'HandleId' in value:
                self.by_id[value['HandleId']] = value
            for item in value.values():
                self._index(item)
        elif isinstance(value, list):
            for item in value:
                self._index(item)


_temp_counter = [0]


def fresh_copy(value, handles):
    """Deep copy with new temporary handle ids. Shared handles (HandleRefId) are copied inline."""
    if isinstance(value, dict):
        if 'HandleRefId' in value:
            target = handles.by_id.get(value['HandleRefId'])
            check(target is not None, f'unresolved handle reference {value["HandleRefId"]}')
            return fresh_copy(target, handles)
        result = {}
        for key, item in value.items():
            if key == 'HandleId':
                _temp_counter[0] += 1
                result[key] = f'tmp{_temp_counter[0]}'
            else:
                result[key] = fresh_copy(item, handles)
        return result
    if isinstance(value, list):
        return [fresh_copy(item, handles) for item in value]
    return value


def renumber_handles(document):
    """Gives every handle a sequential id in file order, as WolvenKit writes them, and checks that
    every reference points to a handle that was already defined above it."""
    order = []

    def collect(value):
        if isinstance(value, dict):
            if 'HandleId' in value:
                order.append(value['HandleId'])
            for item in value.values():
                collect(item)
        elif isinstance(value, list):
            for item in value:
                collect(item)

    collect(document)
    check(len(order) == len(set(order)), 'duplicate handle ids before renumbering')
    mapping = {old: str(index) for index, old in enumerate(order)}
    seen = set()

    def rewrite(value):
        if isinstance(value, dict):
            if 'HandleId' in value:
                value['HandleId'] = mapping[value['HandleId']]
                seen.add(value['HandleId'])
            if 'HandleRefId' in value:
                check(value['HandleRefId'] in mapping, f'dangling handle reference {value["HandleRefId"]}')
                value['HandleRefId'] = mapping[value['HandleRefId']]
                check(value['HandleRefId'] in seen, 'a handle reference points forward in the file')
            for item in value.values():
                rewrite(item)
        elif isinstance(value, list):
            for item in value:
                rewrite(item)

    rewrite(document)


# ------------------------------------------------------------------ scene helpers

def scene_nodes(root):
    return {node['Data']['nodeId']['id']: node for node in root['sceneGraph']['Data']['graph']}


def socket_destination(node_id, ordinal):
    return {'$type': 'scnInputSocketId',
            'isockStamp': {'$type': 'scnInputSocketStamp', 'name': 0, 'ordinal': ordinal},
            'nodeId': {'$type': 'scnNodeId', 'id': node_id}}


def output_socket(name, ordinal, destinations):
    return {'$type': 'scnOutputSocket', 'destinations': destinations,
            'stamp': {'$type': 'scnOutputSocketStamp', 'name': name, 'ordinal': ordinal}}


# Scene graph input socket of each node kind: sections, hubs and end nodes take name 0 ordinal 0;
# quest nodes take ordinal 1 ("In"), because ordinal 0 is their "CutDestination".
def input_of(node_id, kinds):
    return socket_destination(node_id, 1 if kinds[node_id] == 'scnQuestNode' else 0)


def make_quest_node(template, handles, node_id, outputs):
    node = fresh_copy(template, handles)
    data = node['Data']
    data['nodeId']['id'] = node_id
    data['questNode']['Data']['id'] = node_id
    data['outputSockets'] = outputs
    return node


def event_id(node_id, index):
    # Deterministic, unique scene event ids for the new sections.
    return {'$type': 'scnSceneEventId', 'id': str(7_300_000_000_000_000_000 + node_id * 1000 + index)}


def find_section(root, node_id):
    node = scene_nodes(root).get(node_id)
    check(node is not None and node['Data']['$type'] == 'scnSectionNode', f'vanilla section {node_id} is missing')
    return node['Data']


def find_event(section, kind, performer=None, clip=None, actor_id=None):
    hits = []
    for event in section['events']:
        data = event['Data']
        if data['$type'] != kind:
            continue
        if performer is not None and data.get('performer', {}).get('id') != performer:
            continue
        if actor_id is not None and data.get('actorId', {}).get('id') != actor_id:
            continue
        if clip is not None and [n['$value'] for n in data['animName']['Data']['unk1']] != [clip]:
            continue
        hits.append(event)
    check(len(hits) >= 1, f'vanilla event {kind} performer={performer} clip={clip} not found')
    return hits[0]


def set_clip(data, clip, gameplay):
    data['animName']['Data']['unk1'] = [cname(clip)]
    data['gameplayAnimName']['Data']['unk1'] = [cname(gameplay)]


def qmul(a, b):
    x, y, z, w = a
    i, j, k, r = b
    return (w*i+x*r+y*k-z*j, w*j-x*k+y*r+z*i, w*k+x*j-y*i+z*r, w*r-x*i-y*j-z*k)


def qinverse(q):
    length2 = sum(v*v for v in q)
    check(length2 > 0.99, 'invalid native origin quaternion')
    return tuple((-v if i < 3 else v) / length2 for i, v in enumerate(q))


def qrotate(q, v):
    return qmul(qmul(q, (*v, 0.0)), qinverse(q))[:3]


def pose_of(event):
    offset = event['Data']['rootMotionData']['originOffset']
    return (tuple(offset['position'][k] for k in ('X', 'Y', 'Z')),
            tuple(offset['orientation'][k] for k in ('i', 'j', 'k', 'r')))


def relative_pose(reference, target):
    p, q = reference
    at, rotation = target
    inverse = qinverse(q)
    return qrotate(inverse, tuple(b-a for a, b in zip(p, at))), qmul(inverse, rotation)


def native_layouts(research):
    sq027 = load(os.path.join(research, 'sq027_09_new_camp_wakeup.scene.json'))['Data']['RootChunk']
    panam = load(os.path.join(research, 'panam_default.scene.json'))['Data']['RootChunk']
    mq055 = load(os.path.join(research, 'mq055_01_megabuilding.scene.json'))['Data']['RootChunk']
    kiss = find_section(sq027, 600)
    hug = find_section(panam, 716)
    greet = find_section(mq055, 1171)
    # The native kiss already expresses V's pose relative to Panam's car workspot; the two
    # source mods that re-anchor it to Panam use that exact offset. Hug and greeting use a
    # shared world marker, so invert Panam's transform before composing V's transform.
    layouts = {
        N_KISS: pose_of(find_event(kiss, 'scnPlaySkAnimEvent', performer=2049, clip=CLIP_KISS_V)),
        N_HUG: relative_pose(pose_of(find_event(hug, 'scnPlaySkAnimEvent', performer=PANAM, clip=CLIP_HUG_PANAM)),
                             pose_of(find_event(hug, 'scnPlaySkAnimEvent', performer=PLAYER, clip=CLIP_HUG_V))),
        N_GREET: relative_pose(pose_of(find_event(greet, 'scnPlaySkAnimEvent', performer=513, clip=CLIP_GREET_PANAM)),
                               pose_of(find_event(greet, 'scnPlaySkAnimEvent', performer=1537, clip=CLIP_GREET_V))),
    }
    workspace = os.path.dirname(os.path.dirname(research))
    hold = load(os.path.join(workspace, 'panam-happy-ending', '_build', 'handholding', 'layout.json'))
    layouts[N_HOLD] = tuple(hold['position']), tuple(hold['orientation'])
    return layouts


def place_in_scene(data, offset):
    """Places a performer in the shared scene origin, using the native paired transform.

    Local markers with no localMarkerId use the scene origin, as the locomotive event in native
    sq027_04 node 4192 does. Human TeleportToStart placement comes from mq055 node 1171.
    Here these mechanisms are composed so both performers resolve the same immutable frame.
    """
    motion = data['rootMotionData']
    marker = motion['originMarker']
    marker['type'] = 'Local'
    marker['isMounted'] = 1
    marker['nodeRef'] = noderef(None)
    marker['localMarkerId'] = cname('None')
    marker['slotName'] = cname('None')
    entity = marker['entityRef']
    entity['type'] = 'EntityRef'
    entity['dynamicEntityUniqueName'] = cname('None')
    entity['names'] = []
    entity['reference'] = noderef(None)
    entity['sceneActorContextName'] = cname('None')
    entity['slotName'] = cname('None')
    (x, y, z), (i, j, k, r) = offset
    motion['originOffset']['position'].update({'X': x, 'Y': y, 'Z': z, 'W': 0})
    motion['originOffset']['orientation'].update({'i': i, 'j': j, 'k': k, 'r': r})
    motion['placementMode'] = 'TeleportToStart'
    motion['removePitchRollRotation'] = 1
    motion['customBlendInTime'] = -1


def play_at_panam_position(data):
    """Panam's origin is the shared scene origin, not a separately sampled actor transform."""
    place_in_scene(data, ((0, 0, 0), (0, 0, 0, 1)))
    motion = data['rootMotionData']
    marker = motion['originMarker']
    marker['type'] = 'Local'
    marker['isMounted'] = 1
    marker['nodeRef'] = noderef(None)
    marker['localMarkerId'] = cname('None')
    marker['slotName'] = cname('None')
    entity = marker['entityRef']
    entity['type'] = 'EntityRef'
    entity['dynamicEntityUniqueName'] = cname('None')
    entity['names'] = []
    entity['reference'] = noderef(None)
    entity['sceneActorContextName'] = cname('None')
    entity['slotName'] = cname('None')
    motion['originOffset']['position'].update({'X': 0, 'Y': 0, 'Z': 0, 'W': 0})
    motion['originOffset']['orientation'].update({'i': 0, 'j': 0, 'k': 0, 'r': 1})
    motion['placementMode'] = 'TeleportToStart'
    data['poseBlendOutWorkspot'] = None


def player_settings(data):
    """The first-person cinematic settings that make the vanilla moments look right."""
    data['performer']['id'] = PLAYER
    data['FPPControlActive'] = 1
    data['blendOverride'] = 'CopyPitch_CopyYaw'
    tier = data['playerData']['tierData']
    check(tier is not None and tier['Data']['$type'] == 'gameSceneTier4Data', 'V event has no Tier4 data')
    tier['Data']['tier'] = 'Tier4_FPPCinematic'
    tier['Data']['emptyHands'] = 1
    data['playerData']['useZSnapping'] = 1
    check(len(data['genderSpecificParams']) == 2, 'V event lost its gender-specific camera curves')


def finish_event(event, node_id, index, start, duration=None):
    data = event['Data']
    data['id'] = event_id(node_id, index)
    data['startTime'] = start
    if duration is not None:
        data['duration'] = duration
    if 'scalingData' in data:
        data['scalingData'] = None
    return event


def build_section(template, handles, node_id, events, duration, next_node, kinds):
    node = fresh_copy(template, handles)
    data = node['Data']
    data['nodeId']['id'] = node_id
    data['events'] = events
    data['sectionDuration']['stu'] = duration
    data['outputSockets'] = [output_socket(0, 0, [input_of(next_node, kinds)]), output_socket(1, 0, [])]
    for index, event in enumerate(events):
        check(event['Data']['startTime'] <= duration, f'section {node_id} event {index} starts after the section ends')
    return node


def transition_events(q203_section, q203_handles, node_id, first_index, v_clip_end):
    """V's hand-back to gameplay, copied from vanilla q203_02d node 132 (the Panam ending hug):
    IdleStand transition 500 ms before V's clip ends, then the anim feature and the unmount."""
    q203_player = 1025
    result = []
    transition = fresh_copy(find_event(q203_section, 'scnGameplayTransitionEvent', performer=q203_player), q203_handles)
    transition['Data']['performer']['id'] = PLAYER
    result.append(finish_event(transition, node_id, first_index, v_clip_end - 500))
    feature = fresh_copy(find_event(q203_section, 'scneventsSetAnimFeatureEvent', actor_id=4), q203_handles)
    feature['Data']['actorId']['id'] = PLAYER_ACTOR
    result.append(finish_event(feature, node_id, first_index + 1, v_clip_end - 1))
    unmount = fresh_copy(find_event(q203_section, 'scnUnmountEvent', performer=q203_player), q203_handles)
    unmount['Data']['performer']['id'] = PLAYER
    result.append(finish_event(unmount, node_id, first_index + 2, v_clip_end))
    return result


# ------------------------------------------------------------------ scene

def build_scene(research):
    base_doc = load(os.path.join(research, 'panam_default.scene.json'))
    sq027_doc = load(os.path.join(research, 'sq027_09_new_camp_wakeup.scene.json'))
    mq055_doc = load(os.path.join(research, 'mq055_01_megabuilding.scene.json'))
    q203_doc = load(os.path.join(research, 'q203_02d_panam.scene.json'))
    for name, doc in (('panam_default', base_doc), ('sq027_09', sq027_doc), ('mq055_01', mq055_doc), ('q203_02d', q203_doc)):
        check(doc['Header']['WolvenKitVersion'].startswith('10.'), f'{name} must be a WolvenKit 10 export (look-at data is lost otherwise)')

    base_handles = Handles(base_doc)
    sq027_handles = Handles(sq027_doc)
    mq055_handles = Handles(mq055_doc)
    q203_handles = Handles(q203_doc)

    root = base_doc['Data']['RootChunk']
    sq027 = sq027_doc['Data']['RootChunk']
    mq055 = mq055_doc['Data']['RootChunk']
    q203 = q203_doc['Data']['RootChunk']
    layouts = native_layouts(research)
    hold_duration = int(round(load(os.path.join(os.path.dirname(os.path.dirname(research)), 'panam-happy-ending', '_build', 'handholding', 'layout.json'))['duration'] * 1000))
    base_doc['Header']['ArchiveFileName'] = SCENE_DEPOT

    nodes = scene_nodes(root)
    vanilla_ids = set(nodes)
    vanilla_actor_count = len(root['actors'])
    check(max(vanilla_ids) < min(NEW_NODE_IDS), 'new node ids collide with vanilla node ids')
    check(nodes[N_START]['Data']['$type'] == 'scnStartNode', 'vanilla node 1 is no longer the start node')
    check(nodes[N_END]['Data']['$type'] == 'scnEndNode', 'vanilla node 2 is no longer the end node')

    # ---- actors
    panam = [a for a in root['actors'] if a['actorId']['id'] == PANAM_ACTOR]
    holo = [a for a in root['actors'] if a['actorId']['id'] == HOLO_ACTOR]
    check(len(panam) == 1 and panam[0]['actorName'] == 'Panam', 'vanilla actor 0 is not Panam')
    check(len(holo) == 1 and holo[0]['actorName'] == 'Panam_holocall', 'vanilla actor 1 is not Panam_holocall')
    check(len(root['actors']) == 2 and len(root['playerActors']) == 1, 'the vanilla actor list changed')
    panam = panam[0]
    # Borrow the exact DES-managed NCA actor. A native findInWorld acquisition releases
    # the actor at scene end; it does not create or despawn a replacement.
    panam['acquisitionPlan'] = 'findInWorld'
    actor_ref = panam['findActorInWorldParams']['actorRef']
    actor_ref['type'] = 'Tag'
    actor_ref['names'] = [cname(PANAM_BORROW_TAG)]
    actor_ref['dynamicEntityUniqueName'] = cname('None')
    actor_ref['reference'] = noderef(None)
    actor_ref['sceneActorContextName'] = cname('None')
    panam['findActorInWorldParams']['forceMaxVisibility'] = 1
    panam['specCharacterRecordId'] = tweakdbid('Character.Panam')
    spawn = panam['spawnDespawnParams']
    spawn['alwaysSpawned'] = 0
    spawn['appearance'] = cname('default')
    spawn['dynamicEntityUniqueName'] = cname('None')
    spawn['findInWorld'] = 0
    spawn['forceMaxVisibility'] = 1
    spawn['isEnabled'] = 0
    spawn['keepAlive'] = 0
    spawn['prefetchAppearance'] = 1
    spawn['spawnMarker'] = cname('None')
    spawn['spawnMarkerNodeRef'] = noderef(None)
    spawn['spawnMarkerType'] = 'Local'
    spawn['spawnOffset']['position'].update({'X': 0, 'Y': 0, 'Z': 0, 'W': 0})
    spawn['spawnOffset']['orientation'].update({'i': 0, 'j': 0, 'k': 0, 'r': 1})
    spawn['spawnOnStart'] = 0
    spawn['specRecordId'] = tweakdbid('Character.Panam')
    spawn['validateSpawnPostion'] = 1
    # The holocall actor must never appear. This is the vanilla mq055 pattern for a partner that a
    # run does not use: spawnDespawn, not spawned on start, not kept. No reachable event uses it.
    holo = holo[0]
    holo['acquisitionPlan'] = 'spawnDespawn'
    holo['specCharacterRecordId'] = tweakdbid('Character.Panam')
    holo_spawn = holo['spawnDespawnParams']
    holo_spawn['isEnabled'] = 0
    holo_spawn['spawnOnStart'] = 0
    holo_spawn['alwaysSpawned'] = 0
    holo_spawn['keepAlive'] = 0
    holo_spawn['findInWorld'] = 0
    holo_spawn['dynamicEntityUniqueName'] = cname('None')
    holo_spawn['specRecordId'] = tweakdbid('Character.Panam')
    # Phone props belong to unreachable native conversation branches. Preserve
    # their indices without acquiring anything from the borrowed actor's slots.
    for prop in root['props']:
        prop['entityAcquisitionPlan'] = 'spawnDespawn'
        for flag in ('isEnabled', 'spawnOnStart', 'alwaysSpawned'):
            prop['spawnDespawnParams'][flag] = 0
    player = root['playerActors'][0]
    check(player['actorId']['id'] == PLAYER_ACTOR and player['acquisitionPlan'] == 'findInContext'
          and player['findActorInContextParams']['contextualName'] == 'Player', 'the player actor changed')

    # ---- anim sets
    refs = root['resouresReferences']

    def source_cinematic(scene_root, depot):
        for entry in scene_root['resouresReferences']['cinematicAnimSets']:
            if entry['asyncAnimSet']['DepotPath']['$value'] == depot:
                return copy.deepcopy(entry)
        fail(f'source scene does not reference {depot}')

    def cinematic_index(depot):
        for index, entry in enumerate(refs['cinematicAnimSets']):
            if entry['asyncAnimSet']['DepotPath']['$value'] == depot:
                return index
        return -1

    def add_cinematic(entry, clips, actor):
        depot = entry['asyncAnimSet']['DepotPath']['$value']
        index = cinematic_index(depot)
        if index < 0:
            refs['cinematicAnimSets'].append(entry)
            refs['cinematicAnimNames'].append({'$type': 'scnAnimSetAnimNames', 'animationNames': []})
            index = len(refs['cinematicAnimSets']) - 1
        names = refs['cinematicAnimNames'][index]['animationNames']
        for clip in clips:
            if clip not in [n['$value'] for n in names]:
                names.append(cname(clip))
        links = actor['bodyCinematicAnimSets']
        if index not in [link['id'] for link in links]:
            links.append({'$type': 'scnCinematicAnimSetSRRefId', 'id': index})
        return index

    def add_gameplay(depot, clips):
        for index, entry in enumerate(refs['gameplayAnimSets']):
            if entry['asyncAnimSet']['DepotPath']['$value'] == depot:
                break
        else:
            refs['gameplayAnimSets'].append({'$type': 'scnGameplayAnimSetSRRef',
                                             'asyncAnimSet': {'DepotPath': {'$type': 'ResourcePath', '$storage': 'string', '$value': depot}, 'Flags': 'Soft'}})
            refs['gameplayAnimNames'].append({'$type': 'scnAnimSetAnimNames', 'animationNames': []})
            index = len(refs['gameplayAnimSets']) - 1
        names = refs['gameplayAnimNames'][index]['animationNames']
        for clip in clips:
            if clip not in [n['$value'] for n in names]:
                names.append(cname(clip))

    check(len(refs['cinematicAnimSets']) == len(refs['cinematicAnimNames']), 'vanilla cinematic anim name table is out of step')
    check(len(refs['gameplayAnimSets']) == len(refs['gameplayAnimNames']), 'vanilla gameplay anim name table is out of step')
    # The hug sets are already in vanilla panam_default and linked to Panam and the player.
    check(cinematic_index(Q203_FEMALE) >= 0 and cinematic_index(Q203_PLAYER) >= 0, 'vanilla panam_default lost its hug anim sets')
    kiss_set = source_cinematic(sq027, SQ027_PLAYER)
    kiss_set['asyncAnimSet']['DepotPath']['$value'] = KISS_PLAYER
    add_cinematic(kiss_set, [CLIP_KISS_CAMERA], player)
    add_cinematic(source_cinematic(sq027, SQ027_FEMALE), [CLIP_KISS_PANAM], panam)
    add_cinematic(source_cinematic(mq055, MQ055_PLAYER), [CLIP_GREET_V], player)
    add_cinematic(source_cinematic(mq055, MQ055_FEMALE), [CLIP_GREET_PANAM], panam)
    add_cinematic(source_cinematic(root, Q203_PLAYER), [CLIP_HUG_V], player)
    add_cinematic(source_cinematic(root, Q203_FEMALE), [CLIP_HUG_PANAM], panam)
    for depot, source_root, source_depot, clip, actor in (
            (HOLD_FEMALE, sq027, SQ027_FEMALE, CLIP_HOLD_PANAM, panam),
            (HOLD_PLAYER, sq027, SQ027_PLAYER, CLIP_HOLD_PLAYER, player)):
        entry = source_cinematic(source_root, source_depot)
        entry['asyncAnimSet']['DepotPath']['$value'] = depot
        add_cinematic(entry, [clip], actor)
    # fpp_idle_stand is V's gameplay stand pose; vanilla sq027_09 and mq055_01 list it this way.
    add_gameplay(LOCO_FEMALE, [CLIP_FPP_IDLE])
    add_gameplay(LOCO_MALE, [CLIP_FPP_IDLE])
    add_gameplay(FACIAL_FEMALE, [CLIP_FACIAL_KISS])

    # ---- templates from vanilla nodes
    kinds = {node_id: node['Data']['$type'] for node_id, node in nodes.items()}
    for node_id in (N_FADE_OUT, N_WAIT_GO, N_FADE_IN, N_IS_KISS, N_IS_HUG, N_IS_GREET, N_IS_HOLD, N_IS_PROBE, N_PROBE_WAIT_GO,
                    N_KISS_TIER3, N_KISS_TIER1, N_HUG_TIER3, N_HUG_TIER1, N_GREET_TIER3, N_GREET_TIER1, N_HOLD_TIER3, N_HOLD_TIER1):
        kinds[node_id] = 'scnQuestNode'
    for node_id in (N_KISS, N_HUG, N_GREET, N_HOLD):
        kinds[node_id] = 'scnSectionNode'
    for node_id in range(1060, 1083):
        kinds[node_id] = 'scnQuestNode'
    for node_id in range(1090, 1097):
        kinds[node_id] = 'scnQuestNode'
    for node_id in PRIVATE_ROUTES:
        kinds[node_id] = 'scnSectionNode'
    for _, _, watcher, normal_cut, abort_cut in PRIVATE_ROUTES.values():
        kinds[normal_cut] = kinds[abort_cut] = 'scnCutControlNode'
    kinds[N_ABORT_SECTION] = 'scnSectionNode'
    kinds[N_ABORT_TIER1] = 'scnQuestNode'
    kinds[N_ABORT_END] = 'scnEndNode'
    for _, _, watcher, normal_cut, abort_cut in ABORT_ROUTES.values():
        kinds[watcher] = 'scnQuestNode'
        kinds[normal_cut] = kinds[abort_cut] = 'scnCutControlNode'

    tier3_template = nodes[855]
    tier1_template = nodes[858]
    check(tier3_template['Data']['questNode']['Data']['type']['Data']['tier'] == 'Tier3_LimitedGameplay'
          and tier3_template['Data']['questNode']['Data']['type']['Data']['forceEmptyHands'] == 1, 'vanilla node 855 is no longer Tier3 with empty hands')
    check(tier1_template['Data']['questNode']['Data']['type']['Data']['tier'] == 'Tier1_FullGameplay', 'vanilla node 858 is no longer Tier1')
    pause_template = nodes[849]
    check(pause_template['Data']['questNode']['Data']['$type'] == 'questPauseConditionNodeDefinition'
          and pause_template['Data']['questNode']['Data']['condition']['Data']['$type'] == 'questFactsDBCondition', 'vanilla node 849 is no longer a fact pause')
    condition_template = nodes[119]
    check(condition_template['Data']['questNode']['Data']['$type'] == 'questConditionNodeDefinition'
          and condition_template['Data']['questNode']['Data']['condition']['Data']['$type'] == 'questFactsDBCondition', 'vanilla node 119 is no longer a fact condition')
    sq027_nodes = scene_nodes(sq027)
    clipping_near = sq027_nodes[1493]
    clipping_normal = sq027_nodes[1495]
    for template, preset in ((clipping_near, 'VeryNear'), (clipping_normal, 'Normal')):
        manager = template['Data']['questNode']['Data']
        check(manager['$type'] == 'questSceneManagerNodeDefinition'
              and manager['type']['Data'] == {'$type': 'questCameraClippingPlane_NodeType', 'preset': preset},
              'native SQ027 kiss lost its exact clipping-plane preset')
    fade_out_template = sq027_nodes[1309]
    fade_in_template = sq027_nodes[668]
    check(fade_out_template['Data']['questNode']['Data']['type']['Data']['$type'] == 'questSetFadeInOut_NodeType'
          and fade_out_template['Data']['questNode']['Data']['type']['Data']['fadeIn'] == 0, 'vanilla sq027_09 node 1309 is no longer a fade out')
    check(fade_in_template['Data']['questNode']['Data']['type']['Data']['fadeIn'] == 1, 'vanilla sq027_09 node 668 is no longer a fade in')
    section_template = nodes[716]
    cut_template = nodes[816]
    check(cut_template['Data']['$type'] == 'scnCutControlNode', 'vanilla node 816 is no longer a scene cut control')

    def fact_pause(node_id, fact, value, next_node):
        node = make_quest_node(pause_template, base_handles, node_id, [output_socket(0, 0, [input_of(next_node, kinds)])])
        comparison = node['Data']['questNode']['Data']['condition']['Data']['type']['Data']
        comparison.update({'comparisonType': 'Equal', 'factName': fact, 'value': value})
        return node

    def fact_branch(node_id, fact, value, when_true, when_false):
        node = make_quest_node(condition_template, base_handles, node_id,
                               [output_socket(0, 0, [input_of(when_true, kinds)]), output_socket(0, 1, [input_of(when_false, kinds)])])
        comparison = node['Data']['questNode']['Data']['condition']['Data']['type']['Data']
        comparison.update({'comparisonType': 'Equal', 'factName': fact, 'value': value})
        return node

    def fade(node_id, template, handles, fade_in, duration, next_node):
        node = make_quest_node(template, handles, node_id, [output_socket(0, 0, [input_of(next_node, kinds)])])
        node['Data']['questNode']['Data']['type']['Data'].update({'fadeIn': fade_in, 'duration': duration})
        return node

    def tier(node_id, template, next_node):
        return make_quest_node(template, base_handles, node_id, [output_socket(0, 0, [input_of(next_node, kinds)])])

    def clipping(node_id, template, next_node):
        return make_quest_node(template, sq027_handles, node_id, [output_socket(0, 0, [input_of(next_node, kinds)])])

    def cut(node_id, target, next_node):
        # Native panam_default:816 cuts section161 at (name1,ordinal0),
        # and embedded quest nodes209/213 at their CutDestination (name0,ordinal0).
        node = fresh_copy(cut_template, base_handles)
        node['Data']['nodeId']['id'] = node_id
        destination = socket_destination(target, 0)
        destination['isockStamp']['name'] = 1 if kinds[target] == 'scnSectionNode' else 0
        node['Data']['outputSockets'] = [
            output_socket(0, 0, [input_of(next_node, kinds)]),
            output_socket(1, 0, [destination]),
        ]
        return node

    new_nodes = [
        # A session preflight acquires/releases the same tagged actor before
        # any affection is enabled. No animation, fade-out, or player tier change.
        fact_branch(N_IS_PROBE, FACT_REQUEST, 5, N_PROBE_WAIT_GO, N_FADE_OUT),
        fact_pause(N_PROBE_WAIT_GO, FACT_GO, 1, N_END),
        fade(N_FADE_OUT, fade_out_template, sq027_handles, 0, 0.3, N_WAIT_GO),
        fact_pause(N_WAIT_GO, FACT_GO, 1, N_FADE_IN),
        fade(N_FADE_IN, fade_in_template, sq027_handles, 1, 0.5, N_IS_KISS),
        fact_branch(N_IS_KISS, FACT_REQUEST, 1, N_KISS_CLIP_NEAR, N_IS_HUG),
        fact_branch(N_IS_HUG, FACT_REQUEST, 2, N_HUG_TIER3, N_IS_GREET),
        fact_branch(N_IS_GREET, FACT_REQUEST, 3, N_GREET_TIER3, N_IS_HOLD),
        fact_branch(N_IS_HOLD, FACT_REQUEST, 4, N_HOLD_TIER3, N_IS_PRIVATE),
        fact_branch(N_IS_PRIVATE, FACT_REQUEST, 6, N_PRIVATE_CLIP_NEAR, N_END),
        tier(N_KISS_TIER3, tier3_template, N_KISS),
        tier(N_KISS_TIER1, tier1_template, N_KISS_CLIP_NORMAL),
        tier(N_HUG_TIER3, tier3_template, N_HUG),
        tier(N_HUG_TIER1, tier1_template, N_END),
        tier(N_GREET_TIER3, tier3_template, N_GREET),
        tier(N_GREET_TIER1, tier1_template, N_END),
        tier(N_HOLD_TIER3, tier3_template, N_HOLD),
        tier(N_HOLD_TIER1, tier1_template, N_END),
        tier(N_ABORT_TIER1, tier1_template, N_ABORT_CLIP_KISS),
        # SQ027 brackets the same close male kiss with VeryNear/Normal. Keep
        # this camera state inside our acquired scene, including its own abort.
        clipping(N_KISS_CLIP_NEAR, clipping_near, N_KISS_TIER3),
        clipping(N_KISS_CLIP_NORMAL, clipping_normal, N_END),
        clipping(N_PRIVATE_CLIP_NEAR, clipping_near, N_PRIVATE_TIER3),
        clipping(N_PRIVATE_CLIP_NORMAL, clipping_normal, N_PRIVATE_MARK),
        fact_branch(N_ABORT_CLIP_KISS, FACT_REQUEST, 1, N_ABORT_CLIP_NORMAL, N_ABORT_CLIP_PRIVATE),
        fact_branch(N_ABORT_CLIP_PRIVATE, FACT_REQUEST, 6, N_ABORT_CLIP_NORMAL, N_ABORT_END),
        clipping(N_ABORT_CLIP_NORMAL, clipping_normal, N_ABORT_END),
    ]
    def set_fact(node_id, fact, value, next_node):
        node = fresh_copy(fade_out_template, sq027_handles)
        node['Data']['nodeId']['id'] = node_id
        node['Data']['questNode']['Data'] = {
            '$type': 'questFactsDBManagerNodeDefinition', 'id': node_id, 'sockets': [],
            'type': {'HandleId': str(900000 + node_id), 'Data': {'$type': 'questSetVar_NodeType',
                'factName': fact, 'setExactValue': 1, 'value': value}}}
        node['Data']['outputSockets'] = [output_socket(0, 0, [input_of(next_node, kinds)])]
        return node

    new_nodes += [
        tier(N_PRIVATE_TIER3, tier3_template, N_PRIVATE_KISS),
        set_fact(N_PRIVATE_MARK, FACT_PRIVATE_BLACK, 1, N_PRIVATE_DARKEN),
        fade(N_PRIVATE_DARKEN, fade_out_template, sq027_handles, 0, 0.3, N_PRIVATE_HOLD_ENTRY),
        set_fact(N_PRIVATE_HOLD_ENTRY, FACT_PRIVATE_BLACK, 1, N_PRIVATE_HOLD),
        fade(N_PRIVATE_REVEAL, fade_in_template, sq027_handles, 1, 0.5, N_PRIVATE_CLEAR),
        set_fact(N_PRIVATE_CLEAR, FACT_PRIVATE_BLACK, 0, N_PRIVATE_RETURN_ENTRY),
        set_fact(N_PRIVATE_RETURN_ENTRY, FACT_PRIVATE_BLACK, 0, N_PRIVATE_RETURN),
        tier(N_PRIVATE_TIER1, tier1_template, N_END),
        fade(N_PRIVATE_ABORT_REVEAL, fade_in_template, sq027_handles, 1, 0.5, N_PRIVATE_ABORT_CLEAR),
        set_fact(N_PRIVATE_ABORT_CLEAR, FACT_PRIVATE_BLACK, 0, N_ABORT_SECTION),
    ]
    for section, (entry_id, next_id, watcher, normal_cut, abort_cut) in PRIVATE_ROUTES.items():
        entry_node = next(n for n in new_nodes if n['Data']['nodeId']['id'] == entry_id)
        entry_node['Data']['outputSockets'][0]['destinations'].append(input_of(watcher, kinds))
        new_nodes += [fact_pause(watcher, FACT_ABORT, 1, abort_cut),
                      cut(normal_cut, watcher, next_id),
                      cut(abort_cut, section, N_PRIVATE_ABORT_REVEAL)]

    for section, (tier3_id, tier1_id, watcher, normal_cut, abort_cut) in ABORT_ROUTES.items():
        # Keep the cleanup inside this still-active scene. A phase-level hard
        # cut skips its explicit Tier1 restoration and leaves V in limited gameplay.
        tier3_node = next(node for node in new_nodes if node['Data']['nodeId']['id'] == tier3_id)
        tier3_node['Data']['outputSockets'][0]['destinations'].append(input_of(watcher, kinds))
        new_nodes += [fact_pause(watcher, FACT_ABORT, 1, abort_cut),
                      cut(normal_cut, watcher, tier1_id),
                      cut(abort_cut, section, N_ABORT_SECTION)]

    # ---- shared events
    hug_section = find_section(root, 716)
    look_at_template = find_event(hug_section, 'scnLookAtEvent')
    check(look_at_template['Data']['basicData']['basic']['performerId']['id'] == PANAM
          and look_at_template['Data']['basicData']['basic']['targetPerformerId']['id'] == PLAYER, 'vanilla node 716 look-at is no longer Panam at V')
    pleased_template = [e for e in hug_section['events'] if e['Data']['$type'] == 'scnChangeIdleAnimEvent'
                        and e['Data'].get('bakedFacialTransition', {}).get('facialKey_Female', {}).get('$value') == 'idle__joy__female__pleased']
    check(len(pleased_template) == 1, 'vanilla node 716 lost the pleased face')
    pleased_template = pleased_template[0]
    q203_section = find_section(q203, 132)

    def look_at(node_id, index):
        return finish_event(fresh_copy(look_at_template, base_handles), node_id, index, 0)

    def pleased(node_id, index, start):
        return finish_event(fresh_copy(pleased_template, base_handles), node_id, index, start)

    # ---- kiss: vanilla sq027_09 node 600 clips, cut like Panam Romanced Enhanced and Deceptious do.
    kiss_source = find_section(sq027, 600)
    # The kiss's own Eyes preset preserves the performed head pose. The hug's Eyes & Head
    # preset rotates her head toward V and can turn lip contact into a cheek kiss.
    kiss_look = fresh_copy(find_event(kiss_source, 'scnLookAtEvent'), sq027_handles)
    kiss_look['Data']['basicData']['basic']['targetPerformerId']['id'] = PLAYER
    kiss_events = [finish_event(kiss_look, N_KISS, 0, 0)]
    panam_kiss = fresh_copy(find_event(kiss_source, 'scnPlaySkAnimEvent', performer=PANAM, clip=CLIP_KISS_PANAM), sq027_handles)
    play_at_panam_position(panam_kiss['Data'])
    set_clip(panam_kiss['Data'], CLIP_KISS_PANAM, PANAM_IDLE)
    panam_kiss['Data']['animData']['basic']['blendOut'] = 0.9
    kiss_events.append(finish_event(panam_kiss, N_KISS, 1, 0, 5800))
    v_kiss = fresh_copy(find_event(kiss_source, 'scnPlaySkAnimEvent', performer=2049, clip=CLIP_KISS_V), sq027_handles)
    set_clip(v_kiss['Data'], CLIP_KISS_CAMERA, 'None')
    player_settings(v_kiss['Data'])
    place_in_scene(v_kiss['Data'], layouts[N_KISS])
    # PRE and Deceptious both use the clip's trajectory camera frame for the entity-relative kiss.
    v_kiss['Data']['cameraParallaxSpace'] = 'Trajectory'
    v_kiss['Data']['cameraBlendOutDuration'] = 1
    kiss_events.append(finish_event(v_kiss, N_KISS, 2, 0, 13800))
    # V's stand pose after the cut kiss: the same event, so it keeps the anchor, the tier and the
    # camera curves, with new handles of its own.
    v_idle = fresh_copy(v_kiss, Handles(v_kiss))
    v_idle_data = v_idle['Data']
    set_clip(v_idle_data, CLIP_FPP_IDLE, CLIP_FPP_IDLE)
    v_idle_data['rootMotionData']['placementMode'] = 'PlayAtActorPosition'
    v_idle_data['rootMotionData']['trajectoryLOD'] = []
    v_idle_data['animData']['basic'].update({'blendIn': 0.8, 'blendOut': 0, 'clipEnd': 0, 'clipFront': 0})
    kiss_events.append(finish_event(v_idle, N_KISS, 3, 6100, 900))
    kiss_events.append(pleased(N_KISS, 4, 5500))
    post_kiss_look = fresh_copy(look_at_template, base_handles)
    kiss_events.append(finish_event(post_kiss_look, N_KISS, 11, 5600))
    # SQ027 has no separate nonverbal face take. Layer the game's additive kiss gesture,
    # retaining MQ055's authored stretch/blends, over the measured contact interval.
    kiss_face = fresh_copy(find_event(find_section(mq055, 1171), 'scnPlaySkAnimEvent',
                                     performer=513, clip=CLIP_FACIAL_KISS), mq055_handles)
    kiss_face['Data']['performer']['id'] = PANAM
    kiss_events.append(finish_event(kiss_face, N_KISS, 8, 3000))
    for index, native_stop in enumerate((e for e in kiss_source['events'] if e['Data']['$type'] == 'scnIKEvent'), 9):
        kiss_events.append(finish_event(fresh_copy(native_stop, sq027_handles), N_KISS, index, 0))
    kiss_events += transition_events(q203_section, q203_handles, N_KISS, 5, 7000)

    # ---- hug: vanilla panam_default node 716 clips.
    hug_events = [look_at(N_HUG, 0)]
    panam_hug = fresh_copy(find_event(hug_section, 'scnPlaySkAnimEvent', performer=PANAM, clip=CLIP_HUG_PANAM), base_handles)
    play_at_panam_position(panam_hug['Data'])
    set_clip(panam_hug['Data'], CLIP_HUG_PANAM, PANAM_IDLE)
    hug_events.append(finish_event(panam_hug, N_HUG, 1, 1, 7500))
    v_hug = fresh_copy(find_event(hug_section, 'scnPlaySkAnimEvent', performer=PLAYER, clip=CLIP_HUG_V), base_handles)
    player_settings(v_hug['Data'])
    place_in_scene(v_hug['Data'], layouts[N_HUG])
    hug_events.append(finish_event(v_hug, N_HUG, 2, 1332, 6400))
    # V's hug clip starts 1.332 s after Panam's. Stage him at its start pose immediately under the
    # fade, keeping the native clip timing without leaving him inside Panam until his clip starts.
    v_hug_wait = fresh_copy(v_hug, Handles(v_hug))
    set_clip(v_hug_wait['Data'], CLIP_FPP_IDLE, CLIP_FPP_IDLE)
    v_hug_wait['Data']['rootMotionData']['trajectoryLOD'] = []
    v_hug_wait['Data']['animData']['basic'].update({'blendIn': 0, 'blendOut': 0, 'clipEnd': 0, 'clipFront': 0})
    hug_events.append(finish_event(v_hug_wait, N_HUG, 7, 0, 1332))
    hug_events.append(pleased(N_HUG, 3, 6618))
    hug_events += transition_events(q203_section, q203_handles, N_HUG, 4, 1332 + 6400)

    # ---- greeting with a kiss: vanilla mq055_01 node 1171 clips, started at 0 instead of 587 ms.
    greet_source = find_section(mq055, 1171)
    mq055_panam, mq055_player = 513, 1537
    greet_events = [look_at(N_GREET, 0)]
    panam_greet = fresh_copy(find_event(greet_source, 'scnPlaySkAnimEvent', performer=mq055_panam, clip=CLIP_GREET_PANAM), mq055_handles)
    panam_greet['Data']['performer']['id'] = PANAM
    play_at_panam_position(panam_greet['Data'])
    set_clip(panam_greet['Data'], CLIP_GREET_PANAM, PANAM_IDLE)
    panam_greet['Data']['animData']['basic'].update({'blendIn': 0.5, 'blendOut': 0.5})
    greet_events.append(finish_event(panam_greet, N_GREET, 1, 0, 7433))
    v_greet = fresh_copy(find_event(greet_source, 'scnPlaySkAnimEvent', performer=mq055_player, clip=CLIP_GREET_V), mq055_handles)
    player_settings(v_greet['Data'])
    place_in_scene(v_greet['Data'], layouts[N_GREET])
    v_greet['Data']['animData']['basic']['blendIn'] = 0.5
    greet_events.append(finish_event(v_greet, N_GREET, 2, 0, 7433))
    facial_kiss = fresh_copy(find_event(greet_source, 'scnPlaySkAnimEvent', performer=mq055_panam, clip=CLIP_FACIAL_KISS), mq055_handles)
    facial_kiss['Data']['performer']['id'] = PANAM
    check(facial_kiss['Data']['actorComponent']['$value'] == 'head', 'the mq055 kiss gesture is no longer a head animation')
    greet_events.append(finish_event(facial_kiss, N_GREET, 3, 3988 - 587))
    greet_pleased = fresh_copy(find_event(greet_source, 'scnChangeIdleAnimEvent', performer=mq055_panam), mq055_handles)
    greet_pleased['Data']['performer']['id'] = PANAM
    greet_events.append(finish_event(greet_pleased, N_GREET, 4, 897 - 587))
    greet_events += transition_events(q203_section, q203_handles, N_GREET, 5, 7433)

    # Bounded standing hand-holding: the authored pair includes approach, slowed contact, release
    # and settling. The male clip has target-rig IK and its own camera bones and float tracks.
    hold_events = []
    for index, template, clip, performer, offset in (
            (0, panam_hug, CLIP_HOLD_PANAM, PANAM, ((0, 0, 0), (0, 0, 0, 1))),
            (1, v_hug, CLIP_HOLD_PLAYER, PLAYER, layouts[N_HOLD])):
        event = fresh_copy(template, Handles(template))
        data = event['Data']
        set_clip(data, clip, PANAM_IDLE if performer == PANAM else CLIP_FPP_IDLE)
        place_in_scene(data, offset)
        data['rootMotionData']['trajectoryLOD'] = []
        data['animData']['basic'].update({'blendIn': 0.65, 'blendOut': 0.65, 'clipEnd': 0, 'clipFront': 0, 'stretch': 1})
        data['cameraBlendInDuration'] = 0.65
        data['cameraBlendOutDuration'] = 0.65
        if performer == PLAYER:
            player_settings(data)
            data['cameraParallaxSpace'] = 'Trajectory'
            for params in data['genderSpecificParams']:
                for key, value in params.items():
                    if isinstance(value, dict) and value.get('$type') == 'EulerAngles':
                        value.update({'Pitch': 0, 'Roll': 0, 'Yaw': 0})
                    elif isinstance(value, list):
                        for sample in value:
                            if isinstance(sample, dict) and sample.get('$type') == 'EulerAngles':
                                sample.update({'Pitch': 0, 'Roll': 0, 'Yaw': 0})
        hold_events.append(finish_event(event, N_HOLD, index, 0, hold_duration))
    # The usual hand-back to gameplay runs after the explicit release, with a half-second section
    # tail so the final unmount cannot be lost at a section boundary.
    hold_events += transition_events(q203_section, q203_handles, N_HOLD, 2, hold_duration)

    # Private time keeps both actors clothed: the owned kiss, a short implied
    # private interval, then an explicit reveal and the same native handback.
    private_events = []
    for event in kiss_events:
        if event['Data']['$type'] in ('scnGameplayTransitionEvent', 'scneventsSetAnimFeatureEvent', 'scnUnmountEvent'):
            continue
        copied = fresh_copy(event, Handles(event))
        private_events.append(finish_event(copied, N_PRIVATE_KISS, len(private_events), copied['Data']['startTime']))
    new_nodes += [
        build_section(section_template, base_handles, N_PRIVATE_KISS, private_events, 7000,
                      PRIVATE_ROUTES[N_PRIVATE_KISS][3], kinds),
        build_section(section_template, base_handles, N_PRIVATE_HOLD, [], 3000,
                      PRIVATE_ROUTES[N_PRIVATE_HOLD][3], kinds),
        build_section(section_template, base_handles, N_PRIVATE_RETURN,
                      transition_events(q203_section, q203_handles, N_PRIVATE_RETURN, 0, 500), 750,
                      PRIVATE_ROUTES[N_PRIVATE_RETURN][3], kinds),
    ]

    new_nodes += [
        build_section(section_template, base_handles, N_KISS, kiss_events, 7000, ABORT_ROUTES[N_KISS][3], kinds),
        build_section(section_template, base_handles, N_HUG, hug_events, 7900, ABORT_ROUTES[N_HUG][3], kinds),
        build_section(section_template, base_handles, N_GREET, greet_events, 7500, ABORT_ROUTES[N_GREET][3], kinds),
        build_section(section_template, base_handles, N_HOLD, hold_events, hold_duration + 500, ABORT_ROUTES[N_HOLD][3], kinds),
        build_section(section_template, base_handles, N_ABORT_SECTION,
                      transition_events(q203_section, q203_handles, N_ABORT_SECTION, 0, 500),
                      750, N_ABORT_TIER1, kinds),
    ]
    abort_end = fresh_copy(nodes[N_END], base_handles)
    abort_end['Data']['nodeId']['id'] = N_ABORT_END
    new_nodes.append(abort_end)
    root['sceneGraph']['Data']['endNodes'].append({'$type': 'scnNodeId', 'id': N_ABORT_END})
    root['sceneGraph']['Data']['graph'].extend(new_nodes)

    # ---- entry and exit
    start = nodes[N_START]['Data']
    start['outputSockets'] = [output_socket(0, 0, [input_of(N_IS_PROBE, kinds)])]
    root['entryPoints'] = [{'$type': 'scnEntryPoint', 'name': cname(ENTRY_NAME), 'nodeId': {'$type': 'scnNodeId', 'id': N_START}}]
    root['exitPoints'] = [{'$type': 'scnExitPoint', 'name': cname(EXIT_NAME), 'nodeId': {'$type': 'scnNodeId', 'id': N_END}},
                          {'$type': 'scnExitPoint', 'name': cname(ABORT_EXIT_NAME), 'nodeId': {'$type': 'scnNodeId', 'id': N_ABORT_END}}]

    renumber_handles(base_doc)
    check(len(root['actors']) == vanilla_actor_count, 'an actor was removed')
    check(vanilla_ids <= set(scene_nodes(root)), 'a vanilla node was removed')
    validate_scene(base_doc, animation_catalog(research))
    return base_doc


# ------------------------------------------------------------------ scene validation

def clip_of(data):
    return [n['$value'] for n in data['animName']['Data']['unk1']]


def reachable_nodes(root):
    nodes = scene_nodes(root)
    entry = [e['nodeId']['id'] for e in root['entryPoints']]
    seen, stack = set(), list(entry)
    while stack:
        node_id = stack.pop()
        if node_id in seen:
            continue
        seen.add(node_id)
        for socket in nodes[node_id]['Data'].get('outputSockets', []):
            for destination in socket['destinations']:
                stack.append(destination['nodeId']['id'])
    return seen


def animation_catalog(research):
    catalog = load(os.path.join(research, 'anim_catalog.json'))
    build = os.path.join(os.path.dirname(os.path.dirname(research)), 'panam-happy-ending', '_build', 'handholding')
    for depot, name in ((HOLD_FEMALE, 'panam'), (HOLD_PLAYER, 'player')):
        resource = load(os.path.join(build, 'roundtrip', f'phe_holdhands_{name}.anims.json'))['Data']['RootChunk']
        catalog[depot] = {entry['Data']['animation']['Data']['name']['$value']: entry['Data']['animation']['Data']['duration']
                          for entry in resource['animations']}
    resource = load(os.path.join(os.path.dirname(build), 'kiss-camera', 'roundtrip', 'phe_kiss_player.anims.json'))['Data']['RootChunk']
    catalog[KISS_PLAYER] = {entry['Data']['animation']['Data']['name']['$value']: entry['Data']['animation']['Data']['duration']
                            for entry in resource['animations']}
    return catalog


def validate_scene(document, catalog):
    root = document['Data']['RootChunk']
    nodes = scene_nodes(root)
    check(len(nodes) == len(root['sceneGraph']['Data']['graph']), 'duplicate scene node ids')
    for node_id, node in nodes.items():
        for socket in node['Data'].get('outputSockets', []):
            for destination in socket['destinations']:
                check(destination['nodeId']['id'] in nodes, f'node {node_id} points to missing node {destination["nodeId"]["id"]}')
        if node['Data']['$type'] == 'scnQuestNode':
            check(node['Data']['questNode']['Data']['id'] == node_id, f'quest node {node_id} has a mismatched inner id')

    check([e['name']['$value'] for e in root['entryPoints']] == [ENTRY_NAME], 'scene entry point is wrong')
    check([e['name']['$value'] for e in root['exitPoints']] == [EXIT_NAME, ABORT_EXIT_NAME], 'scene exit points are wrong')
    check(nodes[root['entryPoints'][0]['nodeId']['id']]['Data']['$type'] == 'scnStartNode', 'the entry point is not a start node')
    check(nodes[root['exitPoints'][0]['nodeId']['id']]['Data']['$type'] == 'scnEndNode', 'the exit point is not an end node')
    start_ids = [n['id'] for n in root['sceneGraph']['Data']['startNodes']]
    end_ids = [n['id'] for n in root['sceneGraph']['Data']['endNodes']]
    check(N_START in start_ids and {N_END, N_ABORT_END} <= set(end_ids), 'a start or end node is not registered in the scene graph')

    # Actors.
    panam = [a for a in root['actors'] if a['actorId']['id'] == PANAM_ACTOR][0]
    spawn = panam['spawnDespawnParams']
    actor_ref = panam['findActorInWorldParams']['actorRef']
    check(panam['acquisitionPlan'] == 'findInWorld' and actor_ref['type'] == 'Tag'
          and [n['$value'] for n in actor_ref['names']] == [PANAM_BORROW_TAG]
          and actor_ref['dynamicEntityUniqueName']['$value'] == 'None'
          and actor_ref['reference']['$value'] == '0'
          and spawn['isEnabled'] == 0 and spawn['spawnOnStart'] == 0
          and spawn['alwaysSpawned'] == 0 and spawn['keepAlive'] == 0,
          'Panam must borrow the uniquely tagged companion without a spawn/despawn fallback')
    for actor in root['actors']:
        if actor['actorId']['id'] == PANAM_ACTOR:
            continue
        params = actor['spawnDespawnParams']
        check(actor['acquisitionPlan'] == 'spawnDespawn' and params['isEnabled'] == 0 and params['spawnOnStart'] == 0 and params['alwaysSpawned'] == 0,
              f'actor {actor["actorName"]} could still spawn')
    player = root['playerActors'][0]
    check(player['acquisitionPlan'] == 'findInContext' and player['findActorInContextParams']['contextualName'] == 'Player', 'the player actor changed')

    # Anim sets per performer.
    for prop in root['props']:
        check(prop['entityAcquisitionPlan'] == 'spawnDespawn'
              and all(prop['spawnDespawnParams'][f] == 0 for f in ('isEnabled', 'spawnOnStart', 'alwaysSpawned')),
              'unused native props must not acquire the companion inventory')
    refs = root['resouresReferences']
    check(len(refs['cinematicAnimSets']) == len(refs['cinematicAnimNames']), 'cinematic anim name table is out of step')
    check(len(refs['gameplayAnimSets']) == len(refs['gameplayAnimNames']), 'gameplay anim name table is out of step')
    cinematic_paths = [e['asyncAnimSet']['DepotPath']['$value'] for e in refs['cinematicAnimSets']]
    gameplay_paths = [e['asyncAnimSet']['DepotPath']['$value'] for e in refs['gameplayAnimSets']]
    body_sets = {PANAM: [l['id'] for l in panam['bodyCinematicAnimSets']], PLAYER: [l['id'] for l in player['bodyCinematicAnimSets']]}

    def gameplay_has(clip):
        for index, path in enumerate(gameplay_paths):
            listed = clip in [n['$value'] for n in refs['gameplayAnimNames'][index]['animationNames']]
            if listed and clip in catalog.get(path, {}):
                return True
        return False

    # Events of every reachable node.
    reachable = reachable_nodes(root)
    check(N_END in reachable, 'the scene end cannot be reached')
    check({N_KISS, N_HUG, N_GREET, N_HOLD} <= reachable, 'a section cannot be reached from the scene start')
    event_ids = set()
    facts = set()
    for node_id in reachable:
        data = nodes[node_id]['Data']
        if data['$type'] == 'scnEndNode':
            continue
        outs = [d for s in data.get('outputSockets', []) for d in s['destinations']]
        check(outs, f'reachable node {node_id} leads nowhere, so the scene could hang there')
        if data['$type'] == 'scnQuestNode':
            quest = data['questNode']['Data']
            if 'condition' in quest:
                comparison = quest['condition']['Data']['type']['Data']
                facts.add(comparison['factName'])
        if data['$type'] == 'scnSectionNode':
            for event in data['events']:
                e = event['Data']
                event_ids.add(e['id']['id'])
                check(e['startTime'] <= data['sectionDuration']['stu'], f'section {node_id} has an event after its end')
                kind = e['$type']
                check(kind not in ('scnDialogLineEvent', 'scneventsSocket'), f'section {node_id} has a {kind}, which the new sections must not have')
                performer = e.get('performer', {}).get('id') if 'performer' in e else None
                if kind == 'scnLookAtEvent':
                    performer = e['basicData']['basic']['performerId']['id']
                    check(e['basicData']['basic']['targetPerformerId']['id'] == PLAYER, f'look-at in {node_id} does not target V')
                if kind == 'scnIKEvent':
                    performer = e['ikData']['basic']['performerId']['id']
                    check(e['ikData']['basic']['isStart'] == 0, 'the kiss must only clear inherited arm IK requests')
                if kind == 'scneventsSetAnimFeatureEvent':
                    check(e['actorId']['id'] == PLAYER_ACTOR, f'anim feature in {node_id} is not on V')
                    continue
                check(performer in (PANAM, PLAYER), f'event {kind} in {node_id} uses performer {performer}, which does not exist here')
                if kind == 'scnGameplayTransitionEvent':
                    check(performer == PLAYER and e['vehState'] == 'IdleStand', f'gameplay transition in {node_id} is not IdleStand on V')
                if kind == 'scnUnmountEvent':
                    check(performer == PLAYER, f'unmount in {node_id} is not on V')
                if kind != 'scnPlaySkAnimEvent':
                    continue
                clip = clip_of(e)
                check(len(clip) == 1, f'event in {node_id} plays {clip}')
                clip = clip[0]
                motion = e['rootMotionData']
                component = e['actorComponent']['$value']
                if component == 'head' or clip == CLIP_FPP_IDLE:
                    check(gameplay_has(clip), f'{clip} in {node_id} is in no listed gameplay anim set that contains it')
                else:
                    found = [i for i in body_sets[performer] if clip in catalog.get(cinematic_paths[i], {})
                             and clip in [n['$value'] for n in refs['cinematicAnimNames'][i]['animationNames']]]
                    check(found, f'{clip} in {node_id} is in no anim set linked to performer {performer}')
                if performer == PANAM and component == 'body':
                    check(motion['placementMode'] == 'TeleportToStart' and motion['originMarker']['type'] == 'Local'
                          and motion['originMarker']['nodeRef']['$value'] == '0'
                          and e['poseBlendOutWorkspot'] is None, f'Panam in {node_id} lost the shared scene origin')
                if performer == PLAYER:
                    marker = motion['originMarker']
                    check(marker['type'] == 'Local' and marker['entityRef']['dynamicEntityUniqueName']['$value'] == 'None',
                          f'V in {node_id} does not share Panam\'s scene origin')
                    tier = e['playerData']['tierData']['Data']
                    check(tier['tier'] == 'Tier4_FPPCinematic' and tier['emptyHands'] == 1 and e['FPPControlActive'] == 1
                          and e['playerData']['useZSnapping'] == 1 and e['blendOverride'] == 'CopyPitch_CopyYaw'
                          and motion['removePitchRollRotation'] == 1 and len(e['genderSpecificParams']) == 2,
                          f'V in {node_id} lost a first-person cinematic setting')
                    if clip != CLIP_FPP_IDLE:
                        check(motion['placementMode'] == 'TeleportToStart', f'V in {node_id} is not placed by the scene')
    check(len(event_ids) == sum(len(nodes[n]['Data']['events']) for n in reachable if nodes[n]['Data']['$type'] == 'scnSectionNode'),
          'two new events share an id')
    check(facts == {FACT_REQUEST, FACT_GO, FACT_ABORT}, f'the scene reads unexpected facts: {sorted(facts)}')
    # Own aborts must explicitly hand V back before this scene terminates. The
    # phase may never replace this with a global tier reset after cutting us.
    def destinations(node_id, name=0, ordinal=0):
        return {(d['nodeId']['id'], d['isockStamp']['name'], d['isockStamp']['ordinal'])
                for socket in nodes[node_id]['Data'].get('outputSockets', [])
                if (socket['stamp']['name'], socket['stamp']['ordinal']) == (name, ordinal)
                for d in socket['destinations']}

    for section, (tier3_id, tier1_id, watcher, normal_cut, abort_cut) in ABORT_ROUTES.items():
        check(destinations(tier3_id) == {(section, 0, 0), (watcher, 0, 1)}, 'Tier3 must arm its own abort watcher alongside the paired section')
        check(destinations(section) == {(normal_cut, 0, 0)}, 'normal completion must cut its abort watcher')
        check(destinations(normal_cut, 1) == {(watcher, 0, 0)}
              and destinations(normal_cut) == {(tier1_id, 0, 1)}, 'normal completion lost its scoped cut-watcher and Tier1 path')
        condition = nodes[watcher]['Data']['questNode']['Data']['condition']['Data']['type']['Data']
        check(condition['factName'] == FACT_ABORT and condition['comparisonType'] == 'Equal' and condition['value'] == 1,
              'the native abort watcher reads a different condition')
        check(destinations(watcher) == {(abort_cut, 0, 0)}, 'the native abort watcher does not cut its paired section')
        check(destinations(abort_cut, 1) == {(section, 1, 0)}
              and destinations(abort_cut) == {(N_ABORT_SECTION, 0, 0)}, 'own abort must cut only its active paired section before handback')
    check(destinations(N_ABORT_SECTION) == {(N_ABORT_TIER1, 0, 1)}
          and destinations(N_ABORT_TIER1) == {(N_ABORT_CLIP_KISS, 0, 1)}, 'own abort lost its native Tier1-before-end route')
    for node_id, preset, destination in ((N_KISS_CLIP_NEAR, 'VeryNear', N_KISS_TIER3),
                                       (N_KISS_CLIP_NORMAL, 'Normal', N_END),
                                       (N_PRIVATE_CLIP_NEAR, 'VeryNear', N_PRIVATE_TIER3),
                                       (N_PRIVATE_CLIP_NORMAL, 'Normal', N_PRIVATE_MARK),
                                       (N_ABORT_CLIP_NORMAL, 'Normal', N_ABORT_END)):
        manager = nodes[node_id]['Data']['questNode']['Data']
        check(manager['$type'] == 'questSceneManagerNodeDefinition'
              and manager['type']['Data'] == {'$type': 'questCameraClippingPlane_NodeType', 'preset': preset}
              and destinations(node_id) == {(destination, 0, 0 if destination in (N_END, N_ABORT_END) else 1)},
              'the owned kiss lost its native close-hand clipping preset or reset')
    check(destinations(N_IS_KISS, 0, 0) == {(N_KISS_CLIP_NEAR, 0, 1)}
          and destinations(N_IS_PRIVATE, 0, 0) == {(N_PRIVATE_CLIP_NEAR, 0, 1)}
          and destinations(N_KISS_TIER1) == {(N_KISS_CLIP_NORMAL, 0, 1)},
          'native kiss clipping must be enabled before the owned Tier3 section and reset before exit')
    for node_id, value, when_true, when_false in ((N_ABORT_CLIP_KISS, 1, N_ABORT_CLIP_NORMAL, N_ABORT_CLIP_PRIVATE),
                                                (N_ABORT_CLIP_PRIVATE, 6, N_ABORT_CLIP_NORMAL, N_ABORT_END)):
        condition = nodes[node_id]['Data']['questNode']['Data']['condition']['Data']['type']['Data']
        check(condition['factName'] == FACT_REQUEST and condition['comparisonType'] == 'Equal' and condition['value'] == value
              and destinations(node_id, 0, 0) == {(when_true, 0, 1)}
              and destinations(node_id, 0, 1) == {(when_false, 0, 0 if when_false == N_ABORT_END else 1)},
              'abort clipping reset must apply only to an owned kiss or private kiss')
    abort_tier = nodes[N_ABORT_TIER1]['Data']['questNode']['Data']
    check(abort_tier['$type'] == 'questSceneManagerNodeDefinition'
          and abort_tier['type']['Data']['$type'] == 'questSetTier_NodeType'
          and abort_tier['type']['Data']['tier'] == 'Tier1_FullGameplay', 'own abort must restore Tier1 inside its native scene')
    abort_events = {event['Data']['$type']: event['Data']['startTime'] for event in nodes[N_ABORT_SECTION]['Data']['events']}
    check(abort_events == {'scnGameplayTransitionEvent': 0, 'scneventsSetAnimFeatureEvent': 499, 'scnUnmountEvent': 500}
          and nodes[N_ABORT_SECTION]['Data']['sectionDuration']['stu'] == 750, 'own abort lost its bounded native player handback events')
    # Every new V clip must reach his hand-back to gameplay.
    for node_id in (N_KISS, N_HUG, N_GREET, N_HOLD):
        kinds = [e['Data']['$type'] for e in nodes[node_id]['Data']['events']]
        check('scnUnmountEvent' in kinds and 'scnGameplayTransitionEvent' in kinds, f'section {node_id} does not hand V back to gameplay')


# ------------------------------------------------------------------ quest phase

class Socket:
    def __init__(self, name, kind):
        self.name = name
        self.kind = kind
        self.connections = []


class Connection:
    def __init__(self, source, destination):
        self.source = source
        self.destination = destination
        source.connections.append(self)
        destination.connections.append(self)


class PhaseWriter:
    """Writes the quest graph the way WolvenKit does: each socket and connection is written in full
    where it first appears and referenced by handle id afterwards."""

    def __init__(self):
        self.next_id = 0
        self.ids = {}

    def new_id(self):
        value = str(self.next_id)
        self.next_id += 1
        return value

    def socket(self, socket):
        if id(socket) in self.ids:
            return {'HandleRefId': self.ids[id(socket)]}
        handle = self.new_id()
        self.ids[id(socket)] = handle
        data = {'$type': 'questSocketDefinition', 'connections': None, 'name': cname(socket.name), 'type': socket.kind}
        result = {'HandleId': handle, 'Data': data}
        data['connections'] = [self.connection(c) for c in socket.connections]
        return result

    def connection(self, connection):
        if id(connection) in self.ids:
            return {'HandleRefId': self.ids[id(connection)]}
        handle = self.new_id()
        self.ids[id(connection)] = handle
        data = {'$type': 'graphGraphConnectionDefinition', 'destination': None, 'source': None}
        result = {'HandleId': handle, 'Data': data}
        data['destination'] = self.socket(connection.destination)
        data['source'] = self.socket(connection.source)
        return result

    def handle(self, data):
        return {'HandleId': self.new_id(), 'Data': data}


def fact_comparison(fact, comparison, value):
    return ('HANDLE', {'$type': 'questFactsDBCondition',
                       'type': ('HANDLE', {'$type': 'questVarComparison_ConditionType', 'comparisonType': comparison, 'factName': fact, 'value': value})})


def build_phase(research, private_time=True):
    scene_doc = load(os.path.join(research, 'sq027_09_new_camp_wakeup.scene.json'))
    fade_template = scene_nodes(scene_doc['Data']['RootChunk'])[668]['Data']['questNode']['Data']['type']['Data']
    check(fade_template['$type'] == 'questSetFadeInOut_NodeType', 'vanilla sq027_09 node 668 is no longer a fade')
    vanilla = load(os.path.join(research, 'default_dialogs.questphase.json'))
    vanilla_text = json.dumps(vanilla)
    check('"around_player"' in vanilla_text and '"type": "Tag"' in vanilla_text, 'vanilla default_dialogs no longer starts scenes around the player')

    nodes = []  # (id, type, fields, sockets)

    def node(node_id, kind, fields, sockets):
        nodes.append((node_id, kind, fields, sockets))
        return {s.name: s for s in sockets}

    def std(*names_kinds):
        return [Socket(name, kind) for name, kind in names_kinds]

    cut = ('CutDestination', 'CutDestination')
    s_input = node(0, 'questInputNodeDefinition', {'socketName': cname('In1')}, std(cut, ('Out', 'Output')))
    s_wait = node(1, 'questPauseConditionNodeDefinition', {'condition': fact_comparison(FACT_REQUEST, 'Greater', 0)}, std(cut, ('In', 'Input'), ('Out', 'Output')))
    s_running = node(2, 'questFactsDBManagerNodeDefinition', {'type': ('HANDLE', {'$type': 'questSetVar_NodeType', 'factName': FACT_RUNNING, 'setExactValue': 1, 'value': 1})}, std(cut, ('In', 'Input'), ('Out', 'Output')))
    s_scene = node(3, 'questSceneNodeDefinition', {
        'interruptionOperations': [],
        'notAllowedToBeFrozen': 0,
        'reapplyInterruptionOperationsAfterGameLoad': 0,
        'sceneFile': {'DepotPath': {'$type': 'ResourcePath', '$storage': 'string', '$value': SCENE_DEPOT}, 'Flags': 'Soft'},
        # Like vanilla default_dialogs node 15 (jackie_default): the scene plays around V.
        'sceneLocation': {'$type': 'scnWorldMarker', 'nodeRef': noderef('#panam_sm_default'), 'tag': cname('around_player'), 'type': 'Tag'},
        'syncToMusic': 0,
    }, std(cut, (ENTRY_NAME, 'Input'), (EXIT_NAME, 'Output'), (ABORT_EXIT_NAME, 'Output'), ('Default INT', 'Output'), ('Default RET', 'Output'), ('Prefetch', 'Input')))
    s_abort = node(4, 'questPauseConditionNodeDefinition', {'condition': fact_comparison(FACT_ABORT, 'Equal', 1)}, std(cut, ('In', 'Input'), ('Out', 'Output')))
    s_cut_scene = node(5, 'questCutControlNodeDefinition', {'permanent': 0}, std(cut, ('In', 'Input'), ('Out', 'Output'), ('CutSource', 'CutSource')))
    s_cut_abort = node(6, 'questCutControlNodeDefinition', {'permanent': 0}, std(cut, ('In', 'Input'), ('Out', 'Output'), ('CutSource', 'CutSource')))
    s_hub = node(7, 'questLogicalHubNodeDefinition', {'inputSocketCount': 2, 'outputSocketCount': 1}, std(cut, ('In1', 'Input'), ('In2', 'Input'), ('Out1', 'Output')))
    fade_in = copy.deepcopy(fade_template)
    fade_in.update({'fadeIn': 1, 'duration': 0.5})
    s_fade = node(8, 'questRenderFxManagerNodeDefinition', {'type': ('HANDLE', fade_in)}, std(cut, ('In', 'Input'), ('Out', 'Output')))
    s_interrupt = node(15, 'questCutControlNodeDefinition', {'permanent': 0}, std(cut, ('In', 'Input'), ('Out', 'Output'), ('CutSource', 'CutSource')))
    s_interrupt_abort = node(16, 'questCutControlNodeDefinition', {'permanent': 0}, std(cut, ('In', 'Input'), ('Out', 'Output'), ('CutSource', 'CutSource')))
    # One cleanup per moment: the abort path clears the running fact before it cuts the scene, and
    # the interruption path only cleans up while that fact is still set. A cut that also makes the
    # scene report an interruption can then never run the cleanup a second time and arm two waits.
    s_abort_mark = node(17, 'questFactsDBManagerNodeDefinition',
                        {'type': ('HANDLE', {'$type': 'questSetVar_NodeType', 'factName': FACT_RUNNING, 'setExactValue': 1, 'value': 0})},
                        std(cut, ('In', 'Input'), ('Out', 'Output')))
    s_interrupt_guard = node(18, 'questConditionNodeDefinition', {'condition': fact_comparison(FACT_RUNNING, 'Equal', 1)},
                             std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    # Before go the scene's own fade out has blackened the screen and its fade in has not run yet, so
    # an interruption then takes the abort path, which ends with the phase's safety fade in. After
    # go the incoming quest owns presentation and its fade is left alone.
    s_interrupt_go = node(19, 'questConditionNodeDefinition', {'condition': fact_comparison(FACT_GO, 'Equal', 1)},
                          std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    # go remains latched until phase cleanup. Once a real scene can enter Tier3,
    # its own abort watcher performs the handback; cutting it here would skip Tier1.
    s_abort_go = node(20, 'questConditionNodeDefinition', {'condition': fact_comparison(FACT_GO, 'Equal', 1)},
                      std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    s_abort_probe = node(21, 'questConditionNodeDefinition', {'condition': fact_comparison(FACT_REQUEST, 'Equal', 5)},
                         std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    s_exit_aborted = node(22, 'questConditionNodeDefinition', {'condition': fact_comparison(FACT_ABORT, 'Equal', 1)},
                          std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    if private_time:
        s_private_interrupt = node(24, 'questConditionNodeDefinition',
            {'condition': fact_comparison(FACT_PRIVATE_BLACK, 'Equal', 1)},
            std(cut, ('In', 'Input'), ('True', 'Output'), ('False', 'Output')))
    resets = []
    flags = [(9, FACT_REQUEST, 1, 0), (10, FACT_RUNNING, 1, 0), (11, FACT_GO, 1, 0), (12, FACT_ABORT, 1, 0)]
    if private_time: flags.append((23, FACT_PRIVATE_BLACK, 1, 0))
    for node_id, fact, exact, value in flags:
        resets.append(node(node_id, 'questFactsDBManagerNodeDefinition',
                           {'type': ('HANDLE', {'$type': 'questSetVar_NodeType', 'factName': fact, 'setExactValue': exact, 'value': value})},
                           std(cut, ('In', 'Input'), ('Out', 'Output'))))
    s_done = node(13, 'questFactsDBManagerNodeDefinition',
                  {'type': ('HANDLE', {'$type': 'questSetVar_NodeType', 'factName': FACT_DONE, 'setExactValue': 0, 'value': 1})},
                  std(cut, ('In', 'Input'), ('Out', 'Output')))

    Connection(s_input['Out'], s_wait['In'])
    Connection(s_wait['Out'], s_running['In'])
    Connection(s_running['Out'], s_scene[ENTRY_NAME])
    Connection(s_running['Out'], s_abort['In'])
    # Normal end: stop waiting for an abort, then reset.
    # An abort coincident with natural completion must not count as success.
    Connection(s_scene[EXIT_NAME], s_exit_aborted['In'])
    Connection(s_exit_aborted['False'], s_done['In'])
    Connection(s_exit_aborted['True'], s_cut_abort['In'])
    Connection(s_scene[ABORT_EXIT_NAME], s_cut_abort['In'])
    Connection(s_done['Out'], s_cut_abort['In'])
    Connection(s_cut_abort['CutSource'], s_abort['CutDestination'])
    Connection(s_cut_abort['Out'], s_hub['In1'])
    # Pre-go and the no-tier probe may be cut immediately. A post-go real scene
    # retains running/ownership until its native abort exit has restored gameplay.
    Connection(s_abort['Out'], s_abort_go['In'])
    Connection(s_abort_go['False'], s_abort_mark['In'])
    Connection(s_abort_go['True'], s_abort_probe['In'])
    Connection(s_abort_probe['True'], s_abort_mark['In'])
    Connection(s_abort_mark['Out'], s_cut_scene['In'])
    Connection(s_cut_scene['CutSource'], s_scene['CutDestination'])
    Connection(s_cut_scene['Out'], s_cut_abort['In'])
    # A cut scene cannot run its own fade in, so the phase makes sure the screen is never left black.
    Connection(s_hub['Out1'], s_fade['In'])
    previous = s_fade['Out']
    for reset in resets:
        Connection(previous, reset['In'])
        previous = reset['Out']
    Connection(previous, s_wait['In'])
    # An incoming quest owns presentation after external interruption. Release our actors and
    # abort watcher, then reset only our facts, without overriding its tier or fade.
    Connection(s_scene['Default INT'], s_interrupt_guard['In'])
    Connection(s_interrupt_guard['True'], s_interrupt_go['In'])
    Connection(s_interrupt_go['True'], s_interrupt['In'])
    Connection(s_interrupt_go['False'], s_abort_mark['In'])
    Connection(s_interrupt['CutSource'], s_scene['CutDestination'])
    Connection(s_interrupt['Out'], s_interrupt_abort['In'])
    Connection(s_interrupt_abort['CutSource'], s_abort['CutDestination'])
    if private_time:
        Connection(s_interrupt_abort['Out'], s_private_interrupt['In'])
        Connection(s_private_interrupt['True'], s_fade['In'])
        Connection(s_private_interrupt['False'], resets[0]['In'])
    else:
        Connection(s_interrupt_abort['Out'], resets[0]['In'])

    writer = PhaseWriter()

    def expand(value):
        if isinstance(value, tuple) and value and value[0] == 'HANDLE':
            return writer.handle(expand(value[1]))
        if isinstance(value, dict):
            return {k: expand(v) for k, v in value.items()}
        if isinstance(value, list):
            return [expand(v) for v in value]
        return value

    graph = {'HandleId': writer.new_id(), 'Data': {'$type': 'questGraphDefinition', 'nodes': []}}
    for node_id, kind, fields, sockets in nodes:
        handle = writer.new_id()
        data = {'$type': kind}
        # WolvenKit writes the fields in alphabetical order, with "sockets" among them.
        for key in sorted(list(fields) + ['id', 'sockets'], key=str.lower):
            if key == 'id':
                data[key] = node_id
            elif key == 'sockets':
                data[key] = [writer.socket(s) for s in sockets]
            else:
                data[key] = expand(fields[key])
        graph['Data']['nodes'].append({'HandleId': handle, 'Data': data})

    document = {
        'Header': {
            'WolvenKitVersion': '10.0.0-beta.1',
            'WKitJsonVersion': '0.0.9',
            'GameVersion': 2500,
            'ExportedDateTime': '2026-11-03T00:00:00.0000000Z',
            'DataType': 'CR2W',
            'ArchiveFileName': PHASE_DEPOT,
        },
        'Data': {
            'Version': 195,
            'BuildVersion': 0,
            'RootChunk': {'$type': 'questQuestPhaseResource', 'cookingPlatform': 'PLATFORM_PC', 'graph': graph, 'inplacePhases': [], 'phasePrefabs': []},
            'EmbeddedFiles': [],
        },
    }
    renumber_handles(document)
    validate_phase(document)
    return document


# ------------------------------------------------------------------ quest phase validation

def phase_graph(document):
    """Returns {node id: node data} and a list of (source node, source socket, destination node, destination socket)."""
    handles = Handles(document)

    def resolve(value):
        if isinstance(value, dict) and 'HandleRefId' in value:
            return handles.by_id[value['HandleRefId']]
        return value

    nodes = {}
    owner = {}
    for wrapped in document['Data']['RootChunk']['graph']['Data']['nodes']:
        data = resolve(wrapped)['Data']
        check(data['id'] not in nodes, f'duplicate quest node id {data["id"]}')
        nodes[data['id']] = data
        for socket in data['sockets']:
            socket = resolve(socket)
            owner[socket['HandleId']] = (data['id'], socket['Data']['name']['$value'], socket['Data']['type'])
    edges = set()
    for data in nodes.values():
        for socket in data['sockets']:
            socket = resolve(socket)
            for connection in socket['Data']['connections']:
                connection = resolve(connection)['Data']
                source = resolve(connection['source'])
                destination = resolve(connection['destination'])
                check(source['HandleId'] in owner and destination['HandleId'] in owner, 'a connection points to a socket no node owns')
                s, d = owner[source['HandleId']], owner[destination['HandleId']]
                check(s[2] in ('Output', 'CutSource') and d[2] in ('Input', 'CutDestination'), f'connection {s} -> {d} has the wrong direction')
                edges.add((s[0], s[1], d[0], d[1]))
    return nodes, edges


EXPECTED_EDGES = {
    (0, 'Out', 1, 'In'),
    (1, 'Out', 2, 'In'),
    (2, 'Out', 3, ENTRY_NAME),
    (2, 'Out', 4, 'In'),
    (3, EXIT_NAME, 22, 'In'),
    (22, 'False', 13, 'In'),
    (22, 'True', 6, 'In'),
    (3, ABORT_EXIT_NAME, 6, 'In'),
    (13, 'Out', 6, 'In'),
    (6, 'CutSource', 4, 'CutDestination'),
    (6, 'Out', 7, 'In1'),
    (4, 'Out', 20, 'In'),
    (20, 'False', 17, 'In'),
    (20, 'True', 21, 'In'),
    (21, 'True', 17, 'In'),
    (17, 'Out', 5, 'In'),
    (3, 'Default INT', 18, 'In'),
    (18, 'True', 19, 'In'),
    (19, 'True', 15, 'In'),
    (19, 'False', 17, 'In'),
    (15, 'CutSource', 3, 'CutDestination'),
    (15, 'Out', 16, 'In'),
    (16, 'CutSource', 4, 'CutDestination'),
    (16, 'Out', 24, 'In'),
    (24, 'True', 8, 'In'),
    (24, 'False', 9, 'In'),
    (5, 'CutSource', 3, 'CutDestination'),
    (5, 'Out', 6, 'In'),
    (7, 'Out1', 8, 'In'),
    (8, 'Out', 9, 'In'),
    (9, 'Out', 10, 'In'),
    (10, 'Out', 11, 'In'),
    (11, 'Out', 12, 'In'),
    (12, 'Out', 23, 'In'),
    (23, 'Out', 1, 'In'),
}


def validate_phase(document):
    nodes, edges = phase_graph(document)
    check(edges == EXPECTED_EDGES, f'quest phase wiring differs: missing {sorted(EXPECTED_EDGES - edges)}, extra {sorted(edges - EXPECTED_EDGES)}')
    scene = nodes[3]
    check(scene['$type'] == 'questSceneNodeDefinition' and scene['sceneFile']['DepotPath']['$value'] == SCENE_DEPOT, 'the phase does not start the affection scene')
    check(scene['sceneLocation']['type'] == 'Tag' and scene['sceneLocation']['tag']['$value'] == 'around_player', 'the scene does not play around V')
    writes, reads = {}, set()
    text_facts = set()
    for node_id, data in nodes.items():
        if data['$type'] == 'questFactsDBManagerNodeDefinition':
            setter = data['type']['Data']
            writes[node_id] = (setter['factName'], setter['setExactValue'], setter['value'])
        if data['$type'] in ('questPauseConditionNodeDefinition', 'questConditionNodeDefinition'):
            comparison = data['condition']['Data']['type']['Data']
            reads.add((comparison['factName'], comparison['comparisonType'], comparison['value']))
    check(writes == {2: (FACT_RUNNING, 1, 1), 9: (FACT_REQUEST, 1, 0), 10: (FACT_RUNNING, 1, 0), 11: (FACT_GO, 1, 0),
                     12: (FACT_ABORT, 1, 0), 13: (FACT_DONE, 0, 1), 17: (FACT_RUNNING, 1, 0), 23: (FACT_PRIVATE_BLACK, 1, 0)}, f'the phase writes unexpected facts: {writes}')
    check(reads == {(FACT_REQUEST, 'Greater', 0), (FACT_REQUEST, 'Equal', 5), (FACT_ABORT, 'Equal', 1), (FACT_RUNNING, 'Equal', 1), (FACT_GO, 'Equal', 1), (FACT_PRIVATE_BLACK, 'Equal', 1)},
          f'the phase reads unexpected facts: {reads}')
    for fact, _, _ in writes.values():
        text_facts.add(fact)
    check(text_facts <= ALL_FACTS, 'the phase writes a fact outside phe_affection_*')
    check(nodes[8]['$type'] == 'questRenderFxManagerNodeDefinition' and nodes[8]['type']['Data']['fadeIn'] == 1, 'the safety fade in is missing')
    check(not any(n['$type'] == 'questSceneManagerNodeDefinition' for n in nodes.values()), 'phase cleanup must not override another scene tier')


# ------------------------------------------------------------------ round-trip comparison

def scene_signature(document):
    root = document['Data']['RootChunk']
    nodes = scene_nodes(root)
    signature = {
        'entry': [(e['name']['$value'], e['nodeId']['id']) for e in root['entryPoints']],
        'exit': [(e['name']['$value'], e['nodeId']['id']) for e in root['exitPoints']],
        'actors': [(a['actorId']['id'], a['actorName'], a['acquisitionPlan'], json.dumps(a['findActorInWorldParams'], sort_keys=True), a['spawnDespawnParams']['spawnOnStart'],
                    a['spawnDespawnParams']['alwaysSpawned'], a['spawnDespawnParams']['dynamicEntityUniqueName']['$value'],
                    sorted(l['id'] for l in a['bodyCinematicAnimSets'])) for a in root['actors']],
        'player': [(a['actorId']['id'], a['acquisitionPlan'], sorted(l['id'] for l in a['bodyCinematicAnimSets'])) for a in root['playerActors']],
        'cinematic': [e['asyncAnimSet']['DepotPath']['$value'] for e in root['resouresReferences']['cinematicAnimSets']],
        'cinematicNames': [[n['$value'] for n in e['animationNames']] for e in root['resouresReferences']['cinematicAnimNames']],
        'gameplay': [e['asyncAnimSet']['DepotPath']['$value'] for e in root['resouresReferences']['gameplayAnimSets']],
        'gameplayNames': [[n['$value'] for n in e['animationNames']] for e in root['resouresReferences']['gameplayAnimNames']],
        'nodes': {},
    }
    for node_id, node in sorted(nodes.items()):
        data = node['Data']
        entry = {'type': data['$type'],
                 'out': [(s['stamp']['name'], s['stamp']['ordinal'], [(d['nodeId']['id'], d['isockStamp']['name'], d['isockStamp']['ordinal']) for d in s['destinations']])
                         for s in data.get('outputSockets', [])]}
        if data['$type'] == 'scnQuestNode':
            quest = data['questNode']['Data']
            entry['quest'] = quest['$type']
            if 'condition' in quest and quest['condition']:
                entry['condition'] = json.dumps(quest['condition']['Data'].get('type', {}).get('Data', {}), sort_keys=True)
            if 'type' in quest and quest['type']:
                entry['questType'] = json.dumps({k: v for k, v in quest['type']['Data'].items()}, sort_keys=True)
        if data['$type'] == 'scnSectionNode':
            entry['duration'] = data['sectionDuration']['stu']
            events = []
            for event in data['events']:
                e = event['Data']
                item = [e['$type'], e['id']['id'], e.get('startTime'), e.get('duration'), e.get('performer', {}).get('id')]
                if e['$type'] == 'scnPlaySkAnimEvent':
                    motion = e['rootMotionData']
                    item += [clip_of(e), motion['placementMode'], motion['originMarker']['type'],
                             motion['originMarker']['entityRef']['dynamicEntityUniqueName']['$value'],
                             json.dumps(motion['originOffset'], sort_keys=True), e['FPPControlActive'],
                             json.dumps(e['playerData'].get('tierData'), sort_keys=True) if e['playerData'].get('tierData') else None,
                             len(e['genderSpecificParams']), len(motion['trajectoryLOD'])]
                if e['$type'] == 'scnLookAtEvent':
                    item += [len(e['basicData']['requests'][0]['request']['additionalParts']['Elements'])]
                events.append(item)
            entry['events'] = events
        signature['nodes'][node_id] = entry
    return signature


def float32(value):
    """Game resources store 32-bit floats, so compare numbers at that precision."""
    if isinstance(value, bool):
        return value
    if isinstance(value, float):
        narrowed = float('%.6g' % struct.unpack('f', struct.pack('f', value))[0])
        return int(narrowed) if narrowed.is_integer() else narrowed
    if isinstance(value, dict):
        return {k: float32(v) for k, v in value.items()}
    if isinstance(value, list):
        return [float32(v) for v in value]
    return value


def strip_handles(value):
    if isinstance(value, dict):
        return {k: strip_handles(v) for k, v in value.items() if k not in ('HandleId',)}
    if isinstance(value, list):
        return [strip_handles(v) for v in value]
    return value


def inline_handles(document):
    """Replaces handle references by the handle they point at and drops handle ids (scenes only,
    whose handles never form cycles)."""
    handles = Handles(document)

    def walk(value):
        if isinstance(value, dict):
            if 'HandleRefId' in value:
                return walk(handles.by_id[value['HandleRefId']])
            return {k: walk(v) for k, v in value.items() if k != 'HandleId'}
        if isinstance(value, list):
            return [walk(v) for v in value]
        return value

    return walk(document)


def first_difference(a, b, path):
    if isinstance(a, dict) and isinstance(b, dict):
        for key in sorted(set(a) | set(b), key=str):
            if key not in a or key not in b:
                return f'{path}.{key} (present only in the {"built" if key in a else "read back"} file)'
            found = first_difference(a[key], b[key], f'{path}.{key}')
            if found:
                return found
        return None
    if isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            return f'{path} (length {len(a)} built, {len(b)} read back)'
        for index, (x, y) in enumerate(zip(a, b)):
            found = first_difference(x, y, f'{path}[{index}]')
            if found:
                return found
        return None
    if a != b:
        return f'{path} (built {json.dumps(a)[:200]}, read back {json.dumps(b)[:200]})'
    return None


def compare(name, built, roundtrip):
    a = json.loads(json.dumps(strip_handles(built), sort_keys=True))
    b = json.loads(json.dumps(strip_handles(roundtrip), sort_keys=True))
    if a != b:
        for key in sorted(set(a) | set(b), key=str):
            if a.get(key) != b.get(key):
                fail(f'{name}: WolvenKit round trip changed {key}: built {json.dumps(a.get(key))[:600]} / read back {json.dumps(b.get(key))[:600]}')
        fail(f'{name}: WolvenKit round trip changed the structure')


def verify(workspace):
    build_dir = os.path.join(workspace, 'panam-happy-ending', '_build', 'affection')
    roundtrip_dir = os.path.join(build_dir, 'roundtrip')
    catalog = animation_catalog(os.path.join(workspace, 'research', 'scenes'))
    built_scene = float32(load(os.path.join(build_dir, 'phe_affection.scene.json')))
    read_scene = float32(load(os.path.join(roundtrip_dir, 'phe_affection.scene.json')))
    validate_scene(read_scene, catalog)
    compare('scene', scene_signature(built_scene), scene_signature(read_scene))
    # Field by field: every value written must come back, with shared handles expanded in place.
    difference = first_difference(inline_handles(built_scene)['Data'], inline_handles(read_scene)['Data'], 'Data')
    check(difference is None, f'scene: WolvenKit round trip changed {difference}')
    built_phase = float32(load(os.path.join(build_dir, 'phe_affection.questphase.json')))
    read_phase = float32(load(os.path.join(roundtrip_dir, 'phe_affection.questphase.json')))
    validate_phase(read_phase)
    built_nodes, built_edges = phase_graph(built_phase)
    read_nodes, read_edges = phase_graph(read_phase)
    check(built_edges == read_edges, 'quest phase connections changed in the WolvenKit round trip')
    for node_id in built_nodes:
        a = {k: v for k, v in strip_handles(built_nodes[node_id]).items() if k != 'sockets'}
        b = {k: v for k, v in strip_handles(read_nodes[node_id]).items() if k != 'sockets'}
        check(json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True), f'quest node {node_id} changed in the WolvenKit round trip')
    print('Affection scene and quest phase round trip verified: nodes, sockets, events, actors, anim sets and facts match.')


def build(workspace):
    research = os.path.join(workspace, 'research', 'scenes')
    out_dir = os.path.join(workspace, 'panam-happy-ending', '_build', 'affection')
    scene = build_scene(research)
    phase = build_phase(research)
    save(os.path.join(out_dir, 'phe_affection.scene.json'), scene)
    save(os.path.join(out_dir, 'phe_affection.questphase.json'), phase)
    layouts = native_layouts(research)
    lines = ['module PanamHappyEnding', '',
             '// Generated from the native synchronized scene pairs by prepare-affection-scene.py.',
             '// Navigation and scene placement use the same coordinates.',
             'public abstract class PHEAffectionLayout {',
             '  public static func Offset(kind: Int32) -> Vector4 {', '    switch kind {']
    for kind, node_id in ((1, N_KISS), (2, N_HUG), (3, N_GREET), (4, N_HOLD), (6, N_KISS)):
        p, q = layouts[node_id]
        xyz = ', '.join(format(v, '.10f') for v in p)
        lines.append(f'      case {kind}: return new Vector4({xyz}, 0.0);')
    lines += ['      default: return Vector4.EmptyVector();', '    }', '  }', '}', '']
    path = os.path.join(workspace, 'panam-happy-ending', 'source', 'resources', 'r6', 'scripts',
                        'PanamHappyEnding', 'PHEAffectionLayout.reds')
    with open(path, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write('\n'.join(lines))
    save(os.path.join(out_dir, 'native-layouts.json'), {str(k): {'position': p, 'orientation': q} for k, (p, q) in layouts.items()})
    print(f'Affection scene JSON written: {os.path.join(out_dir, "phe_affection.scene.json")}')
    print(f'Affection quest phase JSON written: {os.path.join(out_dir, "phe_affection.questphase.json")}')


def main(argv):
    if len(argv) != 3 or argv[1] not in ('build', 'verify'):
        print('usage: prepare-affection-scene.py build|verify <workspace root>', file=sys.stderr)
        return 2
    try:
        if argv[1] == 'build':
            build(argv[2])
        else:
            verify(argv[2])
    except BuildError as error:
        print(f'Affection scene generation failed: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
