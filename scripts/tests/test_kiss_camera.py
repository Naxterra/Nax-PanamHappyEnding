"""Check imported kiss framing and retained native performance, without engine playback."""
import copy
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
        cls.tower=H.Gltf(cls.build/f'roundtrip/{K.TOWER_CLIP}.anims.glb')
        cls.tower_motion=json.loads((cls.build/'roundtrip/tower-motion.json').read_text(encoding='utf-8-sig'))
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

    def test_contact_and_horizon_envelopes_end_where_panams_kiss_ends(self):
        # Panam's scene event stops at 5.8 s, so her reference lips may not guide the
        # camera from then on. The horizon is held level until 6.4 s and then released.
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS
            if t<=2.8:
                self.assertEqual(K.weight(t),0,f'before contact at {t:g}s')
            if t>=5.8:
                self.assertEqual(K.contact_weight(t),0,f'lip reference after the cut at {t:g}s')
            if t>=6.4:
                self.assertEqual(K.weight(t),0,f'after release at {t:g}s')
            if 3.6<=t<5.8:
                self.assertAlmostEqual(K.contact_weight(t),1,places=12,msg=f'full contact at {t:g}s')
            if 3.6<=t<=5.8:
                self.assertAlmostEqual(K.horizon_weight(t),1,places=12,msg=f'level horizon at {t:g}s')
            if 3.6<=t<5.8:
                # The native lens is still within 20 cm of her lips until the cut.
                self.assertAlmostEqual(K.clearance_weight(t),1,places=12,msg=f'full clearance at {t:g}s')
            if t>=5.8:
                self.assertEqual(K.clearance_weight(t),0,f'no lip clearance after the cut at {t:g}s')

    def test_reference_lips_cannot_change_the_camera_after_the_cut(self):
        # A direct check of the authoring function: from 5.8 s on, two very different
        # hypothetical mouth positions, or none at all, give the identical camera. The
        # held lens and aim are the same inputs, captured before the cut.
        names=K.CAMERA_NODES;held=((.01,.02,.05),H.between((0,0,-1),H.unit((.2,.1,-1))))
        for i in range(round(5.8*H.FPS),round(K.DURATION*H.FPS)+1,3):
            t=i/H.FPS;results=[]
            for mouth in (None,(0,1.6,-.3),(.4,1.2,-.1)):
                local=copy.deepcopy(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
                K.correct_camera(self.v,local,mouth,K.contact_weight(t),K.horizon_weight(t),K.hold_weight(t),held)
                w=self.v.world(local);results.append([w[self.v.names[n]] for n in names])
            for other in results[1:]:
                for (a,qa),(b,qb) in zip(results[0],other):
                    self.assertLess(H.length(H.sub(a,b)),1e-9,f'camera position at {t:g}s')
                    self.assertGreater(abs(H.dot(qa,qb)),1-1e-12,f'camera rotation at {t:g}s')

    def test_release_eases_the_last_performed_aim_and_lens_back(self):
        # Keep the last lip correction at the cut, then reduce it in the native camera
        # frame. This avoids both an early look away and following nonexistent lip poses.
        previous=None;previous_aim=None;first_aim=None
        for i in range(round(5.8*H.FPS),round(6.4*H.FPS)+1):
            t=i/H.FPS
            native=self.v.world(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
            w=self.imported.world(self.pose(t))
            a=native[self.v.names['Torso_fppCamera_Aim_JNT']];b=w[self.imported.names['Torso_fppCamera_Aim_JNT']]
            # Horizon levelling is independently blended. Measure the held forward
            # correction, which does not include that roll correction.
            forward_dot=H.dot(H.rotate(a[1],(0,0,-1)),H.rotate(b[1],(0,0,-1)))
            aim=math.degrees(math.acos(max(-1,min(1,forward_dot))))
            if first_aim is None:first_aim=aim
            if previous_aim is not None:
                self.assertLessEqual(aim,previous_aim+.1,f'held aim grows at {t:g}s')
            previous_aim=aim
            offset=H.length(H.sub(a[0],b[0]))
            if previous is not None:
                self.assertLessEqual(offset,previous+.002,f'held lens grows at {t:g}s')
            previous=offset
        self.assertLess(previous,.002,'lens back on the native path at 6.4 s')
        self.assertGreater(first_aim,10,'cut must retain the performed lip aim')
        self.assertLess(previous_aim,.1,'aim back on the native path at 6.4 s')

    def test_lens_keeps_reference_lip_clearance_until_her_kiss_ends(self):
        # Every frame while her kiss event plays. Bone-based reference lips are not mesh
        # or near-plane proof; actual face clipping still needs the game.
        for i in range(round(3.6*H.FPS),round(5.8*H.FPS)):
            t=i/H.FPS;v=self.imported.world(self.pose(t))
            p=self.p.world(H.native_pose(self.p,self.roots['panam'],K.NATIVE_P,t))
            mouth=H.in_frame(p[self.p.names['Head']],self.anchor)
            cam=H.in_frame(self.frame,v[self.imported.names['Torso_fppCamera_Aim_JNT']][0])
            self.assertGreaterEqual(H.length(H.sub(mouth,cam)),.199,f'lip clearance at {t:g}s')

    def test_tower_lens_passes_to_the_side_of_both_actors_during_contact(self):
        # World-space proxies measured from the imported clip. The actual camera
        # and skinned mesh clearance still need the in-game contact check.
        previous=None
        target=self.frame[0]
        axis=H.unit((target[0],0,target[2]))
        lateral=H.cross(axis,(0,1,0))
        center=(target[0]*.5,1.1,target[2]*.5)
        length=H.length((target[0],0,target[2]))
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS
            pose=H.native_pose(self.tower,self.tower_motion,K.TOWER_CLIP,t)
            player=self.tower.world(pose)
            camera,rotation=player[self.tower.names['Torso_fppCamera_Aim_JNT']]
            camera=H.in_frame(self.frame,camera)
            rotation=H.qmul(self.frame[1],rotation)
            if previous is not None:
                self.assertLess(H.length(H.sub(camera,previous[0])),.035,t)
                self.assertGreater(abs(H.dot(rotation,previous[1])),.9975,t)
            previous=camera,rotation
            resident=self.p.world(H.native_pose(self.p,self.roots['panam'],K.NATIVE_P,t))
            head=resident[self.p.names['Head']]
            mouth=H.in_frame(head,self.anchor)
            self.assertGreaterEqual(H.length(H.sub(camera,mouth)),.199,t)
            self.assertGreaterEqual(H.length(H.sub(camera,head[0])),.27,t)
            if K.tower_weight(t)>0:
                # Evaluate the authored lens in the same actor-to-target box
                # dimensions used by the placement gate (before engine blending).
                off_center=H.sub(camera,center)
                self.assertLess(abs(H.dot(off_center,axis)),length*.5+.55,t)
                self.assertLess(abs(H.dot(off_center,lateral)),.55,t)
                self.assertLess(abs(off_center[1]),.9,t)
            if not K.TOWER_CONTACT_IN[1]<=t<=K.TOWER_RELEASE[0]:
                continue

            v_head=H.in_frame(self.frame,self.tower.point(player,'Head'))
            self.assertGreater(H.length(H.sub(camera,head[0])),.38,t)
            self.assertGreater(H.length(H.sub(camera,v_head)),.38,t)
            self.assertLess(abs(H.rotate(rotation,(0,0,-1))[1]),.38,t)
            contact=H.add(mouth,K.TOWER_AIM_FROM_LIPS)
            self.assertGreater(H.dot(H.unit(H.sub(contact,camera)),H.rotate(rotation,(0,0,-1))),.9999,t)

            for model,world,frame in ((self.tower,player,self.frame),(self.p,resident,((0,0,0),H.IDENTITY))):
                for side in ('Left','Right'):
                    for a,b in (('Arm','ForeArm'),('ForeArm','Hand'),('Hand','HandMiddle3')):
                        start=H.in_frame(frame,model.point(world,side+a))
                        end=H.in_frame(frame,model.point(world,side+b))
                        segment=H.sub(end,start)
                        progress=max(0,min(1,H.dot(H.sub(camera,start),segment)/H.dot(segment,segment)))
                        self.assertGreater(H.length(H.sub(camera,H.add(start,H.scale(segment,progress)))),.27,t)

    def test_tower_camera_keeps_the_original_body_and_joins_the_native_track(self):
        corrected=self.tower.doc['animations'][0]['extras']
        original=next(a['extras'] for a in self.v.doc['animations'] if a['name']==K.NATIVE_V)
        for key in ('constTrackKeys','trackKeys'):
            self.assertEqual(corrected[key],original[key],key)
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS
            before=self.v.world(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
            after=self.tower.world(H.native_pose(self.tower,self.tower_motion,K.TOWER_CLIP,t))
            for name in self.tower.names:
                if name.startswith('Torso_fppCamera_') and K.tower_weight(t)>0:
                    continue
                a,b=before[self.v.names[name]],after[self.tower.names[name]]
                self.assertLess(H.length(H.sub(a[0],b[0])),.002,(t,name))
                self.assertGreater(abs(H.dot(a[1],b[1])),.9999,(t,name))


    def test_contact_aims_at_native_reference_lips_in_animated_head_frame(self):
        # Check the entire performed contact, including the former early-release gap.
        # Bone-based reference lips are not mesh proof.
        for i in range(round(3.6*H.FPS),round(5.8*H.FPS)):
            t=i/H.FPS;v=self.imported.world(self.pose(t))
            p=self.p.world(H.native_pose(self.p,self.roots['panam'],K.NATIVE_P,t))
            mouth=H.in_frame(p[self.p.names['Head']],self.anchor)
            cam,q=v[self.imported.names['Torso_fppCamera_Aim_JNT']]
            cam=H.in_frame(self.frame,cam);forward=H.rotate(H.qmul(self.frame[1],q),(0,0,-1))
            angle=math.degrees(math.acos(max(-1,min(1,H.dot(forward,H.unit(H.sub(mouth,cam)))))))
            self.assertLess(angle,.1,f'lip aim at {t:g}s')
            self.assertGreaterEqual(H.length(H.sub(mouth,cam)),.199,f'face clearance at {t:g}s')
            up=H.rotate(H.qmul(self.frame[1],q),(0,1,0))
            upright=H.unit(H.sub((0,1,0),H.scale(forward,forward[1])))
            roll=math.degrees(math.atan2(H.dot(forward,H.cross(upright,up)),H.dot(upright,up)))
            self.assertLess(abs(roll),.1,f'viewing horizon at {t:g}s')

    def test_approach_release_and_tripod_remain_coherent_without_camera_jumps(self):
        previous=None;previous_camera=None
        for i in range(round(K.DURATION*H.FPS)+1):
            t=i/H.FPS;w=self.imported.world(self.pose(t));cam,q=w[self.imported.names['Torso_fppCamera_Aim_JNT']]
            if previous:
                angle=2*math.degrees(math.acos(min(1,abs(H.dot(previous,q)))))
                self.assertLess(angle,8,f'camera turn at {t:g}s')
            previous=q
            if previous_camera is not None:
                self.assertLess(H.length(H.sub(cam,previous_camera)),.025,f'lens jump at {t:g}s')
            previous_camera=cam
            if K.weight(t)>0:
                target=w[self.imported.names['Torso_fppCamera_Target_JNT']][0]
                up=w[self.imported.names['Torso_fppCamera_Up_GRP']][0]
                self.assertGreater(H.dot(H.unit(H.sub(target,cam)),H.rotate(q,(0,0,-1))),.9999)
                self.assertGreater(H.dot(H.unit(H.sub(up,target)),H.rotate(q,(0,1,0))),.9999)
            else:
                # Outside both envelopes every camera control keeps its native transform.
                native=self.v.world(H.native_pose(self.v,self.roots['player'],K.NATIVE_V,t))
                for name in K.CAMERA_NODES:
                    a,b=native[self.v.names[name]],w[self.imported.names[name]]
                    self.assertLess(H.length(H.sub(a[0],b[0])),.002,f'{name} position at {t:g}s')
                    self.assertGreater(abs(H.dot(a[1],b[1])),.99999,f'{name} rotation at {t:g}s')

    def test_camera_retraction_stays_outside_own_head_and_collar_proxies(self):
        # Bone-centered distances/ray clearances are proxies, not skinned mesh
        # or near-plane proofs. Actual outfit/face clipping still needs rendering.
        for i in range(round(3.6*H.FPS),round(6.4*H.FPS)+1):
            w=self.imported.world(self.pose(i/H.FPS));cam,q=w[self.imported.names['Torso_fppCamera_Aim_JNT']]
            head=self.imported.point(w,'Head');chest=self.imported.point(w,'Spine3')
            forward=H.rotate(q,(0,0,-1));delta=H.sub(head,cam)
            along=max(0,H.dot(delta,forward));ray_distance=H.length(H.sub(delta,H.scale(forward,along)))
            self.assertGreater(ray_distance,.10)
            self.assertGreater(H.length(H.sub(cam,head)),.13)
            self.assertGreater(H.length(H.sub(cam,chest)),.35)

    def test_resource_uses_only_the_male_target_rig_and_neutral_root(self):
        for model,clip in ((self.imported,K.CLIP),(self.tower,K.TOWER_CLIP)):
            template=json.loads((self.build/f'templates/{clip}.anims.json').read_text(encoding='utf-8-sig'))
            self.assertEqual(template['Header']['ArchiveFileName'],rf'panam_happy_ending\animations\{clip}.anims')
            document=json.loads((self.build/f'roundtrip/{clip}.anims.json').read_text(encoding='utf-8-sig'))
            resource=document['Data']['RootChunk']
            self.assertEqual(resource['rig']['DepotPath']['$value'],r'base\characters\entities\player\player_man_skeleton.rig')
            self.assertEqual(len(resource['animations']),1)
            self.assertEqual(resource['animations'][0]['Data']['animation']['Data']['name']['$value'],clip)
            for t in (0,3,4.5,6.5,K.DURATION):
                root=model.sample(clip,t)[model.names['Root']]
                self.assertLess(H.length(root[0]),1e-6,(clip,t))
                self.assertGreater(abs(H.dot(root[1],H.IDENTITY)),.99999,(clip,t))


    def test_player_control_graph_retains_the_authored_camera(self):
        solver=H.load_solver(ROOT)
        for model,motion,clip in ((self.imported,self.motion,K.CLIP),(self.tower,self.tower_motion,K.TOWER_CLIP)):
            for i in range(0,round(K.DURATION*H.FPS)+1,5):
                time=i/H.FPS
                local=H.native_pose(model,motion,clip,time)
                before=model.world(local)
                solver.apply(model,local)
                after=model.world(local)
                name='Torso_fppCamera_Aim_JNT'
                a,b=before[model.names[name]],after[model.names[name]]
                self.assertLess(H.length(H.sub(a[0],b[0])),.002,(clip,time))
                self.assertGreater(abs(H.dot(a[1],b[1])),.9999,(clip,time))


if __name__=='__main__':unittest.main(verbosity=2)
