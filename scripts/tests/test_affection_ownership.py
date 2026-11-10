"""Resource contract and no-animation session-probe checks, not game-engine playback."""
import copy
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('affection_builder', ROOT / 'scripts/prepare-affection-scene.py')
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)

class OwnershipResourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = B.animation_catalog(str(ROOT / 'research/scenes'))
        cls.docs = [('generated', B.build_scene(str(ROOT / 'research/scenes')))]
        p = ROOT / 'panam-happy-ending/_build/affection/roundtrip/phe_affection.scene.json'
        if p.exists():
            cls.docs.append(('serialized', json.loads(p.read_text(encoding='utf-8-sig'))))

    def panam(self, doc):
        return next(a for a in doc['Data']['RootChunk']['actors'] if a['actorId']['id'] == B.PANAM_ACTOR)

    def test_scene_borrows_a_tagged_world_actor_and_has_no_panam_spawn(self):
        for name, doc in self.docs:
            with self.subTest(resource=name):
                B.validate_scene(doc, self.catalog)
                actor = self.panam(doc)
                self.assertEqual(actor['acquisitionPlan'], 'findInWorld')
                self.assertEqual([n['$value'] for n in actor['findActorInWorldParams']['actorRef']['names']], [B.PANAM_BORROW_TAG])
                self.assertEqual(actor['spawnDespawnParams']['spawnOnStart'], 0)
                self.assertEqual(actor['spawnDespawnParams']['isEnabled'], 0)

    def test_rejects_an_accidental_panam_spawn_fallback(self):
        for field, value in [('spawnOnStart',1),('isEnabled',1),('alwaysSpawned',1),('keepAlive',1)]:
            with self.subTest(field=field):
                doc = copy.deepcopy(self.docs[0][1])
                self.panam(doc)['spawnDespawnParams'][field] = value
                with self.assertRaises(B.BuildError): B.validate_scene(doc,self.catalog)

    def test_rejects_an_ambiguous_or_foreign_actor_reference(self):
        for names in [[], [B.cname('panam')], [B.cname(B.PANAM_BORROW_TAG),B.cname('panam')]]:
            doc=copy.deepcopy(self.docs[0][1])
            self.panam(doc)['findActorInWorldParams']['actorRef']['names']=names
            with self.assertRaises(B.BuildError): B.validate_scene(doc,self.catalog)

    def test_rejects_a_retained_scene_spawn_or_different_acquisition(self):
        doc=copy.deepcopy(self.docs[0][1])
        self.panam(doc)['acquisitionPlan']='spawnDespawn'
        with self.assertRaises(B.BuildError): B.validate_scene(doc,self.catalog)

    def test_binding_probe_never_reaches_animation_camera_or_fade_out(self):
        for name, doc in self.docs:
            nodes=B.scene_nodes(doc['Data']['RootChunk'])
            current=B.N_START
            visited=[]
            facts={B.FACT_REQUEST:5,B.FACT_GO:1}
            while current != B.N_END:
                self.assertNotIn(current,visited,'probe must not loop')
                visited.append(current)
                data=nodes[current]['Data']
                self.assertNotEqual(data['$type'],'scnSectionNode')
                sockets=data['outputSockets']
                if data['$type']=='scnQuestNode':
                    q=data['questNode']['Data']
                    self.assertNotIn(q['$type'],['questRenderFxManagerNodeDefinition','questMiscAICommandNode'])
                    self.assertIn(q['$type'],['questConditionNodeDefinition','questPauseConditionNodeDefinition'])
                    c=q['condition']['Data']['type']['Data']
                    matched=facts[c['factName']]==c['value']
                    if q['$type']=='questPauseConditionNodeDefinition': self.assertTrue(matched)
                    else: sockets=[s for s in sockets if s['stamp']['ordinal']==(0 if matched else 1)]
                targets=[d['nodeId']['id'] for s in sockets for d in s['destinations']]
                self.assertEqual(len(targets),1)
                current=targets[0]
            self.assertEqual(visited,[B.N_START,B.N_IS_PROBE,B.N_PROBE_WAIT_GO])

if __name__ == '__main__': unittest.main(verbosity=2)
