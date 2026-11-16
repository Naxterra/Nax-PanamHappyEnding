"""Preserve the original Mitch call and its native staging on the fallback path."""
import copy
import base64
import hashlib
import importlib.util
import json
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location('mitch',ROOT/'scripts/prepare-mitch-call.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)


class MitchCallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.native=m.a.load(str(ROOT/'research/scenes/q307_ending_03_mitch.scene.json'))
        cls.lines=[dict(slot=i,ruid=str(8_000_000_000_000_000_000+i*8),
                        name=f'f_mitch_{i}',duration=1.5,text=f'Replacement {i}.') for i in (3,4,5,6)]
        cls.result=m.scene(cls.native,cls.lines)
        cls.old=m.a.inline_handles(cls.native)['Data']['RootChunk']
        cls.new=m.a.inline_handles(cls.result)['Data']['RootChunk']
        cls.before=m.a.scene_nodes(cls.old);cls.after=m.a.scene_nodes(cls.new)

    def test_every_original_node_and_unused_screenplay_row_is_retained(self):
        self.assertTrue(set(self.before)<=set(self.after))
        for ident,node in self.before.items():
            actual=copy.deepcopy(self.after[ident]);expected=copy.deepcopy(node)
            # Incoming edges to the speech section are the only changed native nodes.
            for socket in expected['Data'].get('outputSockets',[]):
                for target in socket['destinations']:
                    if target['nodeId']['id']==35:
                        target['nodeId']['id']=m.ROMANCE;target['isockStamp']['ordinal']=1
            self.assertEqual(actual,expected,ident)
        old=self.old['screenplayStore']['lines'];new=self.new['screenplayStore']['lines']
        self.assertEqual(new[:len(old)],old)
        self.assertEqual(len(new),len(old)+4)

    def test_only_romanced_and_enabled_route_selects_supportive_call(self):
        def reached(lover,disabled):
            seen=set();todo=[1]
            while todo:
                ident=todo.pop()
                if ident in seen:continue
                seen.add(ident);node=self.after[ident]['Data']
                sockets=node.get('outputSockets',[])
                if ident==m.ROMANCE:sockets=[sockets[0 if lover>0 else 1]]
                if ident==m.ENABLED:sockets=[sockets[0 if disabled==0 else 1]]
                todo.extend(t['nodeId']['id'] for s in sockets for t in s['destinations'])
            return seen
        for lover,disabled,happy in ((0,0,False),(1,1,False),(1,0,True)):
            nodes=reached(lover,disabled)
            self.assertEqual(m.HAPPY in nodes,happy)
            self.assertEqual(35 in nodes,not happy)
            self.assertIn(2,nodes)

    def test_added_conditions_only_read_romance_and_own_preference(self):
        for ident,fact,value in ((m.ROMANCE,'sq027_panam_lover',0),
                                 (m.ENABLED,'phe_mitch_happy_call_disabled',0)):
            quest=self.after[ident]['Data']['questNode']['Data']
            self.assertEqual(quest['$type'],'questConditionNodeDefinition')
            condition=quest['condition']['Data']['type']['Data']
            self.assertEqual((condition['factName'],condition['value']),(fact,value))

    def test_first_two_native_lines_body_camera_and_cleanup_are_preserved(self):
        old=self.before[35]['Data'];new=self.after[m.HAPPY]['Data']
        self.assertEqual(new['sectionDuration'],old['sectionDuration'])
        self.assertEqual(new['outputSockets'],old['outputSockets'])
        for before,after in zip(old['events'],new['events']):
            left=copy.deepcopy(before['Data']);right=copy.deepcopy(after['Data'])
            left.pop('id');right.pop('id')
            if left['$type']!='scnDialogLineEvent' or left['screenplayLineId']['id'] in (1,257):
                self.assertEqual(left,right)
            else:
                self.assertEqual(left['startTime'],right['startTime'])
                self.assertLessEqual(right['duration'],left['duration'])
        actor_old=copy.deepcopy(self.old['actors']);actor_new=copy.deepcopy(self.new['actors'])
        self.assertEqual(actor_new,actor_old)

    def test_new_events_and_indexed_lines_have_unique_valid_identifiers(self):
        old={e['Data']['id']['id'] for n in self.before.values() for e in n['Data'].get('events',[])}
        new=[e['Data']['id']['id'] for e in self.after[m.HAPPY]['Data']['events']]
        self.assertTrue(old.isdisjoint(new));self.assertEqual(len(new),len(set(new)))
        lines=self.new['screenplayStore']['lines']
        for index,line in enumerate(lines):self.assertEqual(line['itemId']['id']>>8,index)
        for event in self.after[m.HAPPY]['Data']['events']:
            data=event['Data']
            if data['$type']=='scnDialogLineEvent':
                item=data['screenplayLineId']['id']
                self.assertEqual(lines[item>>8]['itemId']['id'],item)
        for line in lines[-4:]:
            self.assertEqual(line['femaleLipsyncAnimationName'],line['maleLipsyncAnimationName'])

    def test_longer_takes_extend_only_added_call_without_cutting_speech(self):
        lines=copy.deepcopy(self.lines);lines[2]['duration']=9.3;lines[3]['duration']=8.7
        result=m.scene(self.native,lines)['Data']['RootChunk']
        nodes=m.a.scene_nodes(result);original=nodes[35]['Data'];happy=nodes[m.HAPPY]['Data']
        self.assertEqual(original['sectionDuration']['stu'],50077)
        old=[e['Data'] for e in original['events'] if e['Data']['$type']=='scnDialogLineEvent']
        new=[e['Data'] for e in happy['events'] if e['Data']['$type']=='scnDialogLineEvent']
        extra5=9300-old[4]['duration'];extra6=8700-old[5]['duration']
        self.assertEqual(new[5]['startTime'],old[5]['startTime']+extra5)
        self.assertEqual(new[4]['startTime']+new[4]['duration'],new[5]['startTime'])
        self.assertEqual(happy['sectionDuration']['stu'],50077+extra5+extra6)
        for before,after in zip(original['events'],happy['events']):
            if before['Data']['$type']!='scnDialogLineEvent':
                self.assertEqual(before['Data']['duration'],after['Data']['duration'])
        lines[0]['duration']=60
        with self.assertRaisesRegex(ValueError,'unbounded duration'):m.scene(self.native,lines)

    def test_actual_call_roundtrips_and_native_face_chunks_remain_identical(self):
        lines=m.a.load(str(m.SOURCE/'lines.json'))
        expected=m.scene(self.native,lines)
        actual=m.a.load(str(m.OUT/'roundtrip/q307_ending_03_mitch.scene.json'))
        self.assertEqual(m.a.float32(m.a.inline_handles(expected))['Data'],
                         m.a.float32(m.a.inline_handles(actual))['Data'])
        faces=m.a.load(str(m.OUT/'roundtrip/mitch.anims.json'))['Data']['RootChunk']
        retained=m.a.load(str(m.SOURCE/'native-clips.json'))
        self.assertGreaterEqual(len(faces['animationDataChunks']),len(retained['native_compressed_chunk_sha256']))
        for chunk,digest in zip(faces['animationDataChunks'],retained['native_compressed_chunk_sha256']):
            self.assertEqual(hashlib.sha256(base64.b64decode(chunk['buffer']['Bytes'])).hexdigest(),digest)
        clips={entry['Data']['animation']['Data']['name']['$value']:entry['Data']['animation']['Data']
               for entry in faces['animations']}
        self.assertEqual(len(clips),retained['native_clips']+4)
        self.assertEqual(faces['rig']['DepotPath']['$value'],
                         r'base\characters\main_npc\mitch\h0_001_ma_c__mitch\h0_001_ma_c__mitch_skeleton.rig')
        for line in lines:
            self.assertIn(line['name'],clips)
            self.assertLess(abs(clips[line['name']]['duration']+1/30-line['duration']),.00001)


if __name__=='__main__':unittest.main(verbosity=2)
