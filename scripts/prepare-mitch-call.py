"""Add the approved supportive Mitch call while retaining his native alternative.

The original scene graph and six recordings remain intact. Only earned Panam
romance with the feature enabled selects an added section. All native camera,
staging and completion paths are shared unchanged.
"""
import copy
import hashlib
import importlib.util
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / 'panam-happy-ending'
SOURCE = PROJECT / 'source/mitch-call'
OUT = PROJECT / '_build/mitch-call'
SCENE = r'ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch.scene'
LOCAL = r'panam_happy_ending\localization\en-us\mitch'
BANK = r'base\localization\en-us\lipsync\ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch\mitch.anims'
HAPPY, ROMANCE, ENABLED = 1000, 1001, 1002
spec = importlib.util.spec_from_file_location('mitch_helpers', ROOT / 'scripts/prepare-affection-scene.py')
a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)


def wem_path(line):
    return LOCAL + '\\vo\\mitch_' + line['name'].lower() + '.wem'


def scene(native, lines):
    if [row['slot'] for row in lines] != [3, 4, 5, 6]:
        raise ValueError('The four approved Mitch replacements must be ordered 3 to 6')
    result = copy.deepcopy(native)
    result['Header']['ArchiveFileName'] = SCENE
    root = result['Data']['RootChunk']
    nodes = a.scene_nodes(root)
    original = nodes[35]
    if original['Data']['sectionDuration']['stu'] != 50077:
        raise ValueError('Native Mitch call timing changed')
    if sum(row['speaker']['id'] == 0 for row in root['screenplayStore']['lines']) != 6:
        raise ValueError('Native Mitch screenplay no longer has six speaker lines')
    clone = a.fresh_copy(original, a.Handles(result))
    clone['Data']['nodeId']['id'] = HAPPY
    original_dialogue = sorted(
        [e for e in original['Data']['events'] if e['Data']['$type'] == 'scnDialogLineEvent'],
        key=lambda event: event['Data']['startTime'])
    if len(original_dialogue) != 6:
        raise ValueError('Native Mitch call no longer contains six dialogue events')
    replace = {}
    extensions = []
    for line in lines:
        event = original_dialogue[line['slot']-1]['Data']
        old_id = event['screenplayLineId']['id']
        old = root['screenplayStore']['lines'][old_id >> 8]
        if old['itemId']['id'] != old_id or old['speaker']['id'] != 0:
            raise ValueError('Native Mitch event does not index its exact speaker line')
        duration = math.ceil(line['duration']*1000)
        if not 0 < duration <= min(20000, event['duration']*2):
            raise ValueError('Mitch recording has an unbounded duration: ' + str(line['slot']))
        # Extend only this added path, never compress speech or speed up a
        # native gesture. Later events move together after each overrun.
        extra = max(0, duration-event['duration'])
        extensions.append((event['startTime']+event['duration'], extra))
        row = copy.deepcopy(old)
        item = len(root['screenplayStore']['lines'])*256 + (old['itemId']['id'] & 255)
        row['itemId']['id'] = item
        row['locstringId']['ruid'] = line['ruid']
        row['femaleLipsyncAnimationName'] = a.cname(line['name'])
        row['maleLipsyncAnimationName'] = a.cname(line['name'])
        root['screenplayStore']['lines'].append(row)
        replace[old['itemId']['id']] = (item, line)
        descriptor = copy.deepcopy(root['locStore']['vdEntries'][0])
        descriptor['locstringId']['ruid'] = line['ruid']
        descriptor['variantId']['ruid'] = str(int(line['ruid'])+4)
        descriptor['vpeIndex'] = len(root['locStore']['vpEntries'])
        root['locStore']['vdEntries'].append(descriptor)
        payload = copy.deepcopy(root['locStore']['vpEntries'][0])
        payload['content'] = line['text']
        payload['variantId']['ruid'] = str(int(line['ruid'])+4)
        root['locStore']['vpEntries'].append(payload)
    for index, event in enumerate(clone['Data']['events']):
        data = event['Data']
        # Scene events need their own IDs even on mutually exclusive paths.
        data['id'] = a.event_id(HAPPY, index)
        data['startTime'] += sum(extra for at, extra in extensions if at <= data['startTime'])
        if data['$type'] == 'scnDialogLineEvent' and data['screenplayLineId']['id'] in replace:
            item, line = replace[data['screenplayLineId']['id']]
            data['screenplayLineId']['id'] = item
            data['duration'] = math.ceil(line['duration']*1000)
    clone['Data']['sectionDuration']['stu'] += sum(extra for _,extra in extensions)
    # Clone a native fact condition, retaining the original scene's tables.
    template_doc = a.load(str(ROOT / 'research/scenes/panam_default.scene.json'))
    template = a.scene_nodes(template_doc['Data']['RootChunk'])[119]
    handles = a.Handles(template_doc)
    def branch(ident, fact, comparison, value, yes, yes_ordinal, no):
        node = a.make_quest_node(template, handles, ident, [
            a.output_socket(0, 0, [a.socket_destination(yes, yes_ordinal)]),
            a.output_socket(0, 1, [a.socket_destination(no, 0)])])
        condition = node['Data']['questNode']['Data']['condition']['Data']['type']['Data']
        condition.update(factName=fact, comparisonType=comparison, value=value)
        return node
    for node in root['sceneGraph']['Data']['graph']:
        for socket in node['Data'].get('outputSockets', []):
            for destination in socket['destinations']:
                if destination['nodeId']['id'] == 35:
                    destination['nodeId']['id'] = ROMANCE
                    destination['isockStamp']['ordinal'] = 1
    root['sceneGraph']['Data']['graph'].extend([
        clone,
        branch(ROMANCE, 'sq027_panam_lover', 'Greater', 0, ENABLED, 1, 35),
        branch(ENABLED, 'phe_mitch_happy_call_disabled', 'Equal', 0, HAPPY, 0, 35)])
    a.renumber_handles(result)
    return result


def build():
    native = a.load(str(ROOT / 'research/scenes/q307_ending_03_mitch.scene.json'))
    lines = a.load(str(SOURCE / 'lines.json'))
    OUT.mkdir(parents=True, exist_ok=True)
    for line in lines:
        audio = SOURCE / line['audio_file']
        if hashlib.sha256(audio.read_bytes()).hexdigest() != line['audio_sha256']:
            raise ValueError('Mitch source recording changed: ' + str(line['slot']))
    bank_dir=PROJECT/'source/resources/r6/audioware/PanamHappyEnding'
    bank_dir.mkdir(parents=True,exist_ok=True)
    manifest=['version: 1.0.0','dialogs:']
    for line in lines:
        delivery=SOURCE/line['delivery_file']
        data=delivery.read_bytes()
        if hashlib.sha256(data).hexdigest()!=line['delivery_sha256']:
            raise ValueError('Mitch delivery recording changed: '+str(line['slot']))
        name='phe_mitch_tower_'+str(line['slot']).zfill(2)+'.ogg'
        (bank_dir/name).write_bytes(data)
        manifest.extend(['  '+line['ruid']+':','    en-us: ./'+name])
    (bank_dir/'MitchHappyCall.yaml').write_text('\n'.join(manifest)+'\n',encoding='utf-8')
    presentation_spec = importlib.util.spec_from_file_location('mitch_clock', ROOT/'scripts/prepare-partner-presentation.py')
    presentation = importlib.util.module_from_spec(presentation_spec)
    presentation_spec.loader.exec_module(presentation)
    presentation.prepare_silence(lines, source=SOURCE, work=OUT, local=LOCAL, actor='mitch')
    # The native lipmap already resolves this exact call-specific bank. An
    # additional mapping would append a duplicate actor tag, leaving selection
    # ambiguous. Preserve the native six clips and append only our four clips.
    target=PROJECT/'source/archive'/BANK
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_bytes((SOURCE/'mitch.anims').read_bytes())
    a.save(str(OUT / 'q307_ending_03_mitch.scene.json'), scene(native, lines))
    print('Prepared the supportive Mitch call with the original unromanced/disabled branch retained.')


if __name__ == '__main__':
    build()
