"""Build Panam-only dialogue sections. The player retains the gameplay camera.

Keep the native scene tables intact: unreachable native nodes still have indexed
references. Only the new entry is reachable. No actor is spawned or repositioned.
"""
import copy
import importlib.util
import json
import math
from pathlib import Path
import struct
import sys

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / 'panam-happy-ending'
OUT = PROJECT / '_build/partner-presentation'
ARCHIVE = PROJECT / 'source/archive'
SOURCE = PROJECT / 'source/partner-presentation'
DEPOT = 'panam_happy_ending'
SCENE = DEPOT + r'\scenes\phe_partner_dialogue.scene'
PHASE = DEPOT + r'\quest\phe_partner_dialogue.questphase'
LOCAL = DEPOT + r'\localization\en-us\partner'
ANIMS = LOCAL + r'\panam.anims'
ENTRY, EXIT, ABORT = 'phe_partner_dialogue_in', 'phe_partner_dialogue_out', 'phe_partner_dialogue_aborted'
spec = importlib.util.spec_from_file_location('affection', ROOT / 'scripts/prepare-affection-scene.py')
a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)


def ref(path):
    return {'DepotPath': {'$type': 'ResourcePath', '$storage': 'string', '$value': path}, 'Flags': 'Soft'}


def fnv(path):
    value = 14695981039346656037
    for byte in path.lower().encode():
        value = ((value ^ byte) * 1099511628211) & 0xffffffffffffffff
    return str(value)


def resource(path, data):
    return {'Header': {'WolvenKitVersion': '10.0.0-beta.1', 'WKitJsonVersion': '0.0.9',
                      'GameVersion': 2500, 'ExportedDateTime': '2026-11-11T00:00:00Z',
                      'DataType': 'CR2W', 'ArchiveFileName': path},
            'Data': {'Version': 195, 'BuildVersion': 0, 'EmbeddedFiles': [], 'RootChunk': data}}


def json_resource(path, kind, entries):
    return resource(path, {'$type': 'JsonResource', 'cookingPlatform': 'PLATFORM_PC',
                          'root': {'HandleId': '0', 'Data': {'$type': kind, 'entries': entries}}})


def variant(line, gender, field):
    return line.get(gender + '_' + field, line[field])


def scene(lines):
    d = a.load(str(PROJECT / '_build/affection/phe_affection.scene.json'))
    d['Header']['ArchiveFileName'] = SCENE
    r = d['Data']['RootChunk']
    h = a.Handles(d)
    nodes = a.scene_nodes(r)
    kinds = {i: n['Data']['$type'] for i, n in nodes.items()}
    wait = 2000
    for i in range(len(lines)):
        kinds[2100 + i * 3] = kinds[2101 + i * 3] = 'scnQuestNode'
        kinds[2102 + i * 3] = 'scnSectionNode'
    kinds[wait] = 'scnQuestNode'
    def quest(template, node_id, destinations):
        return a.make_quest_node(nodes[template], h, node_id,
                                [a.output_socket(0, j, [a.input_of(dest, kinds)]) for j, dest in enumerate(destinations)])
    n = quest(a.N_PROBE_WAIT_GO, wait, [2100])
    n['Data']['questNode']['Data']['condition']['Data']['type']['Data']['factName'] = 'phe_presentation_go'
    r['sceneGraph']['Data']['graph'].append(n)
    nodes[1]['Data']['outputSockets'] = [a.output_socket(0, 0, [a.input_of(wait, kinds)])]
    r['entryPoints'] = [{'$type': 'scnEntryPoint', 'name': a.cname(ENTRY), 'nodeId': {'$type': 'scnNodeId', 'id': 1}}]
    r['exitPoints'] = [{'$type': 'scnExitPoint', 'name': a.cname(EXIT), 'nodeId': {'$type': 'scnNodeId', 'id': 2}},
                       {'$type': 'scnExitPoint', 'name': a.cname(ABORT), 'nodeId': {'$type': 'scnNodeId', 'id': a.N_ABORT_END}}]
    r['actors'][0]['findActorInWorldParams']['actorRef']['names'] = [a.cname('phe_partner_dialogue_actor')]
    for actor in r['actors'][1:]:
        actor['spawnDespawnParams']['isEnabled'] = 0
        actor['spawnDespawnParams']['spawnOnStart'] = 0
    r['resouresReferences']['lipsyncAnimSets'][0]['asyncRefLipsyncAnimSet'] = ref(ANIMS)
    native = a.load(str(ROOT / 'research/scenes/panam_default.scene.json'))['Data']['RootChunk']
    template_line = next(x for x in native['screenplayStore']['lines'] if x['itemId']['id'] == 257)
    template_event = next(e for n in native['sceneGraph']['Data']['graph'] for e in n.get('Data', {}).get('events', [])
                          if e['Data']['$type'] == 'scnDialogLineEvent' and e['Data']['screenplayLineId']['id'] == 257)
    sq = a.load(str(ROOT / 'research/scenes/sq027_09_new_camp_wakeup.scene.json'))
    sr, sh = sq['Data']['RootChunk'], a.Handles(sq)
    gesture = next(e for e in a.find_section(sr, 844)['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent'
                   and e['Data']['actorComponent']['$value'] == 'body' and 'shrug' in a.clip_of(e['Data'])[0])
    clip = a.clip_of(gesture['Data'])[0]
    slot = next(i for i, names in enumerate(sr['resouresReferences']['cinematicAnimNames'])
                if clip in [x['$value'] for x in names['animationNames']])
    refs = r['resouresReferences']
    r['actors'][0]['bodyCinematicAnimSets'].append({'$type': 'scnCinematicAnimSetSRRefId', 'id': len(refs['cinematicAnimSets'])})
    refs['cinematicAnimSets'].append(copy.deepcopy(sr['resouresReferences']['cinematicAnimSets'][slot]))
    refs['cinematicAnimNames'].append(copy.deepcopy(sr['resouresReferences']['cinematicAnimNames'][slot]))
    for i, line in enumerate(lines):
        branch, onset, section = 2100 + i * 3, 2101 + i * 3, 2102 + i * 3
        n = quest(a.N_IS_KISS, branch, [onset, branch + 3 if i + 1 < len(lines) else 2])
        n['Data']['questNode']['Data']['condition']['Data']['type']['Data'].update(
            factName='phe_presentation_line', comparisonType='Equal', value=i + 1)
        r['sceneGraph']['Data']['graph'].append(n)
        n = quest(a.N_FADE_IN, onset, [section])
        q = n['Data']['questNode']['Data']
        q['$type'] = 'questFactsDBManagerNodeDefinition'
        q['type']['Data'] = {'$type': 'questSetVar_NodeType', 'factName': 'phe_presentation_onset', 'setExactValue': 1, 'value': 1}
        r['sceneGraph']['Data']['graph'].append(n)
        sl = copy.deepcopy(template_line)
        # Native screenplay IDs pack the table index above the low byte.
        # Preserve that byte from an existing line. Arbitrary IDs index
        # beyond the line table, even when WolvenKit can serialize the file.
        item_id = len(r['screenplayStore']['lines']) * 256 + (template_line['itemId']['id'] & 255)
        sl['itemId']['id'] = item_id
        sl['locstringId']['ruid'] = line['ruid']
        sl['femaleLipsyncAnimationName'] = a.cname(variant(line, 'female', 'name'))
        sl['maleLipsyncAnimationName'] = a.cname(variant(line, 'male', 'name'))
        r['screenplayStore']['lines'].append(sl)
        vd = copy.deepcopy(native['locStore']['vdEntries'][0])
        vd['locstringId']['ruid'], vd['variantId']['ruid'], vd['vpeIndex'] = line['ruid'], str(int(line['ruid']) + 4), len(r['locStore']['vpEntries'])
        r['locStore']['vdEntries'].append(vd)
        vp = copy.deepcopy(native['locStore']['vpEntries'][0])
        vp['content'], vp['variantId']['ruid'] = line['text'], str(int(line['ruid']) + 4)
        r['locStore']['vpEntries'].append(vp)
        e = a.fresh_copy(template_event, a.Handles({'event': template_event}))
        a.finish_event(e, section, 0, 0, int(math.ceil(line['duration'] * 1000)))
        e['Data']['screenplayLineId']['id'] = item_id
        events = [e]
        # Gestures stay occasional. Very short replies keep a natural standing idle.
        if line['duration'] >= 2.5 and i % 3 == 0:
            g = a.fresh_copy(gesture, sh)
            a.finish_event(g, section, 1, 150)
            assert not g['Data']['rootMotionData']['enabled']
            events.append(g)
        r['sceneGraph']['Data']['graph'].append(a.build_section(nodes[a.N_GREET], h, section, events,
                                                               int(math.ceil(line['duration'] * 1000)) + 400, 2, kinds))
    a.renumber_handles(d)
    validate_scene(d, lines)
    return d


def phase():
    a.SCENE_DEPOT, a.PHASE_DEPOT, a.ENTRY_NAME, a.EXIT_NAME, a.ABORT_EXIT_NAME = SCENE, PHASE, ENTRY, EXIT, ABORT
    for name in ('REQUEST', 'GO', 'RUNNING', 'ABORT', 'DONE'):
        setattr(a, 'FACT_' + name, 'phe_presentation_' + name.lower())
    a.validate_phase = lambda d: None
    d = a.build_phase(str(ROOT / 'research/scenes'), private_time=False)
    nodes, edges = a.phase_graph(d)
    # This phase never fades or controls V. Reuse the proven single-cleanup wiring.
    nodes[8]['$type'] = 'questFactsDBManagerNodeDefinition'
    nodes[8]['type']['Data'] = {'$type': 'questSetVar_NodeType', 'factName': 'phe_presentation_onset', 'setExactValue': 1, 'value': 0}
    nodes[21]['condition']['Data']['type']['Data']['value'] = 1
    assert 'Fade' not in json.dumps(d) and 'Tier' not in json.dumps(d)
    assert (12, 'Out', 1, 'In') in edges and (5, 'CutSource', 3, 'CutDestination') in edges
    return d


def validate_scene(d, lines):
    r = d['Data']['RootChunk']
    nodes = a.scene_nodes(r)
    reached = a.reachable_nodes(r)
    assert 2 in reached and len([n for n in reached if nodes[n]['Data']['$type'] == 'scnSectionNode']) == len(lines)
    for n in reached:
        data = nodes[n]['Data']
        assert not any(x in json.dumps(data) for x in ('questSetTier', 'questSetFade', 'scnPlayerSettingsEvent', 'scnCamera'))
        for e in data.get('events', []):
            e = e['Data']
            assert e['$type'] in ('scnDialogLineEvent', 'scnPlaySkAnimEvent')
            if e['$type'] == 'scnPlaySkAnimEvent':
                assert e['performer']['id'] == 1 and e['actorComponent']['$value'] == 'body'
                assert not e['rootMotionData']['enabled'] and not e['FPPControlActive'] and e.get('tierData') is None
    assert r['actors'][0]['acquisitionPlan'] == 'findInWorld'
    assert all(not x['spawnDespawnParams']['isEnabled'] for x in r['actors'])
    assert len({x['ruid'] for x in lines}) == len(lines)


def bank(lines):
    ids = ', '.join(json.dumps(x['string_id']) for x in lines)
    ruid = ', '.join(x['ruid'] + 'ul' for x in lines)
    duration = ', '.join(f"{x['duration']:.6f}" for x in lines)
    female_duration = ', '.join(f"{variant(x, 'female', 'duration'):.6f}" for x in lines)
    male_duration = ', '.join(f"{variant(x, 'male', 'duration'):.6f}" for x in lines)
    return f'''module PanamHappyEnding

// Generated from source/partner-presentation/lines.json.
public class PHEPartnerPresentationBank {{
  public static func Ids() -> array<String> = [{ids}];
  public static func Index(id: String) -> Int32 {{
    let ids = PHEPartnerPresentationBank.Ids();
    return ArrayFindFirst(ids, id) + 1;
  }}
  public static func Count() -> Int32 = {len(lines)};
  public static func Ruids() -> array<Uint64> = [{ruid}];
  public static func Durations() -> array<Float> = [{duration}];
  public static func FemaleDurations() -> array<Float> = [{female_duration}];
  public static func MaleDurations() -> array<Float> = [{male_duration}];
}}

public class PHEPartnerVoiceLengths extends ScriptableService {{
  private cb func OnLoad() {{
    GameInstance.GetCallbackSystem().RegisterCallback(n"Resource/PostLoad", this, n"OnLengths")
      .AddTarget(ResourceTarget.Path(r"base\\\\localization\\\\en-us\\\\stringidvariantlengthsreport.json"));
  }}
  private cb func OnLengths(event: ref<ResourceEvent>) {{
    let resource = event.GetResource() as JsonResource;
    if !IsDefined(resource) {{ return; }}
    let map = resource.root as locVoiceoverLengthMap;
    if !IsDefined(map) {{ return; }}
    let ids = PHEPartnerPresentationBank.Ruids();
    let femaleDurations = PHEPartnerPresentationBank.FemaleDurations();
    let maleDurations = PHEPartnerPresentationBank.MaleDurations();
    let i = 0;
    while i < ArraySize(ids) {{
      let entry: locVoLengthEntry;
      entry.stringId = HashToCRUID(ids[i]);
      entry.femaleLength = femaleDurations[i];
      entry.maleLength = maleDurations[i];
      ArrayPush(map.entries, entry);
      i += 1;
    }}
  }}
}}
'''


def build():
    lines = a.load(str(SOURCE / 'lines.json'))
    OUT.mkdir(parents=True, exist_ok=True)
    docs = {'phe_partner_dialogue.scene': scene(lines), 'phe_partner_dialogue.questphase': phase()}
    docs['partner.lipmap'] = resource(LOCAL + r'\partner.lipmap', {
        '$type': 'animLipsyncMapping', 'cookingPlatform': 'PLATFORM_PC',
        'languageCodeName': a.cname('en-us'),
        'scenePaths': [fnv(SCENE)], 'sceneEntries': [{'$type': 'animLipsyncMappingSceneEntry',
        'actorVoiceTags': ['1196850303899549696'], 'animSets': [ref(ANIMS)]}], 'scenePreviewPaths': [fnv(SCENE)]})
    vo, subs = [], []
    for line in lines:
        paths = {}
        for gender in ('female', 'male'):
            path = LOCAL + '\\vo\\panam_' + variant(line, gender, 'name').lower() + '.wem'
            paths[gender] = path
            target = ARCHIVE / Path(path)
            target.parent.mkdir(parents=True, exist_ok=True)
            samples = math.ceil(variant(line, gender, 'duration') * 16000)
            data = bytes(samples * 2)
            fmt = struct.pack('<HHIIHH', 1, 1, 16000, 32000, 2, 16)
            body = b'fmt ' + struct.pack('<I', len(fmt)) + fmt + b'data' + struct.pack('<I', len(data)) + data
            target.write_bytes(b'RIFF' + struct.pack('<I', len(body) + 4) + b'WAVE' + body)
        vo.append({'$type': 'locVoLineEntry', 'femaleResPath': ref(paths['female']), 'maleResPath': ref(paths['male']), 'stringId': line['ruid']})
        subs.append({'$type': 'localizationPersistenceSubtitleEntry', 'femaleVariant': variant(line, 'female', 'text'),
                     'maleVariant': variant(line, 'male', 'text'), 'stringId': line['ruid']})
    docs['partner_voiceover.json'] = json_resource(LOCAL + r'\partner_voiceover.json', 'locVoiceoverMap', vo)
    docs['partner_subtitles.json'] = json_resource(LOCAL + r'\partner_subtitles.json', 'localizationPersistenceSubtitleEntries', subs)
    docs['partner_subtitlemap.json'] = json_resource(LOCAL + r'\partner_subtitlemap.json', 'localizationPersistenceSubtitleMap', [
        {'$type': 'localizationPersistenceSubtitleMapEntry', 'subtitleFile': ref(LOCAL + r'\partner_subtitles.json'), 'subtitleGroup': a.cname('quest')}])
    for name, doc in docs.items():
        a.save(str(OUT / (name + '.json')), doc)
    script = PROJECT / 'source/resources/r6/scripts/PanamHappyEnding/PHEPartnerPresentationBank.reds'
    script.write_text(bank(lines), encoding='utf-8')
    print(f'Prepared {len(lines)} native partner dialogue sections and matching speech resources.')


if __name__ == '__main__':
    build()
