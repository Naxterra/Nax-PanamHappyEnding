"""Check imported kiss framing and retained native performance, without engine playback."""
import importlib.util
import json
import math
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts'))
import handholding_animation as H
import kiss_camera_animation as K

class KissCameraTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inputs=ROOT/'research/kiss-camera';cls.build=ROOT/'panam-happy-ending/_build/kiss-camera'
        cls.v=H.Gltf(cls.inputs/'player.glb');cls.p=H.Gltf(cls.inputs/'panam.glb')
        cls.imported=H.Gltf(cls.build/'roundtrip/phe_kiss_player.anims.glb')
        cls.roots={n:json.loads((cls.inputs/f'{n}-motion.json').read_text(encoding='utf-8-sig')) for n in ('player','panam')}
        cls.motion=json.loads((cls.build/'roundtrip/motion.json').read_text(encoding='utf-8-sig'))
        cls.frame=K.player_frame(ROOT);cls.anchor=K.mouth_anchor(cls.inputs/'head.rig.json')

    def pose(self,time):
        local=self.imported.sample(K.CLIP,time)
        local[self.imported.names['Root']]=H.motion(self.motion[K.CLIP],time)
        return local

    def test_import_keeps_body_root_and_native_float_tracks(self):
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS;before=self.v.world(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
            after=self.imported.world(self.pose(t))
            for name in self.v.names:
                # Up/aim offset descendants inherit the intentional camera turn;
                # they are camera controls, not body deform joints.
                if name.startswith('Torso_fppCamera_'):continue
                a,b=before[self.v.names[name]],after[self.imported.names[name]]
                self.assertLess(H.length(H.sub(a[0],b[0])),.002,name)
                self.assertGreater(abs(H.dot(a[1],b[1])),.9999,name)
        original=next(a['extras'] for a in self.v.doc['animations'] if a['name']==K.NATIVE_V)
        actual=self.imported.doc['animations'][0]['extras']
        for key in ('constTrackKeys','trackKeys'):
            self.assertEqual(actual[key],original[key],key)

    def test_contact_aims_at_native_reference_lips_in_animated_head_frame(self):
        for i in range(round(3.6*H.FPS),round(5.7*H.FPS)+1):
            t=i/H.FPS;v=self.imported.world(self.pose(t))
            p=self.p.world(H.native_pose(self.p,self.roots['panam'],K.NATIVE_P,t))
            mouth=H.in_frame(p[self.p.names['Head']],self.anchor)
            cam,q=v[self.imported.names['Torso_fppCamera_Aim_JNT']]
            cam=H.in_frame(self.frame,cam);forward=H.rotate(H.qmul(self.frame[1],q),(0,0,-1))
            angle=math.degrees(math.acos(max(-1,min(1,H.dot(forward,H.unit(H.sub(mouth,cam)))))))
            self.assertLess(angle,.1,f'lip aim at {t:g}s')

    def test_approach_release_and_tripod_remain_coherent_without_camera_jumps(self):
        previous=None
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS;w=self.imported.world(self.pose(t));cam,q=w[self.imported.names['Torso_fppCamera_Aim_JNT']]
            if previous:
                angle=2*math.degrees(math.acos(min(1,abs(H.dot(previous,q)))))
                self.assertLess(angle,8,f'camera turn at {t:g}s')
            previous=q
            if K.weight(t)>0:
                target=w[self.imported.names['Torso_fppCamera_Target_JNT']][0]
                up=w[self.imported.names['Torso_fppCamera_Up_GRP']][0]
                self.assertGreater(H.dot(H.unit(H.sub(target,cam)),H.rotate(q,(0,0,-1))),.9999)
                self.assertGreater(H.dot(H.unit(H.sub(up,target)),H.rotate(q,(0,1,0))),.9999)
            else:
                native=self.v.world(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
                self.assertGreater(abs(H.dot(q,native[self.v.names['Torso_fppCamera_Aim_JNT']][1])),.99999)

    def test_resource_uses_only_the_male_target_rig_and_neutral_root(self):
        r=json.loads((self.build/'roundtrip/phe_kiss_player.anims.json').read_text(encoding='utf-8-sig'))['Data']['RootChunk']
        self.assertEqual(r['rig']['DepotPath']['$value'],r'base\characters\entities\player\player_man_skeleton.rig')
        self.assertEqual(len(r['animations']),1)
        self.assertEqual(r['animations'][0]['Data']['animation']['Data']['name']['$value'],K.CLIP)
        for t in (0,3,4.5,6.5,K.DURATION):
            root=self.imported.sample(K.CLIP,t)[self.imported.names['Root']]
            self.assertLess(H.length(root[0]),1e-6)
            self.assertGreater(abs(H.dot(root[1],H.IDENTITY)),.99999)

    def test_player_control_graph_retains_the_authored_camera(self):
        solver=H.load_solver(ROOT)
        for i in range(0,round(K.DURATION*H.FPS)+1,5):
            local=self.pose(i/H.FPS);before=self.imported.world(local)
            solver.apply(self.imported,local)
            after=self.imported.world(local)
            name='Torso_fppCamera_Aim_JNT';a,b=before[self.imported.names[name]],after[self.imported.names[name]]
            self.assertLess(H.length(H.sub(a[0],b[0])),.002)
            self.assertGreater(abs(H.dot(a[1],b[1])),.9999)

if __name__=='__main__':unittest.main(verbosity=2)
