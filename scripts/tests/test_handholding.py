"""Verify the actual imported animation resources before they enter the mod package."""
import importlib.util
import json
import math
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode=True
ROOT=Path(__file__).resolve().parents[2]
SPEC=importlib.util.spec_from_file_location('handholding',ROOT/'scripts/handholding_animation.py')
H=importlib.util.module_from_spec(SPEC);SPEC.loader.exec_module(H)

class HandHoldingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inputs=ROOT/'research/handholding';cls.build=ROOT/'panam-happy-ending/_build/handholding'
        for name in ('player','panam'):
            for suffix in ('json','glb'):
                if not (cls.build/f'roundtrip/phe_holdhands_{name}.anims.{suffix}').is_file():
                    raise AssertionError(f'Missing mandatory {name} verification {suffix}; build the animations first')
        cls.source=H.Gltf(cls.inputs/'source_female.glb');cls.target=H.Gltf(cls.inputs/'source_player.glb')
        cls.solver=H.load_solver(ROOT)
        cls.v=H.Gltf(cls.build/'roundtrip/phe_holdhands_player.anims.glb');cls.p=H.Gltf(cls.build/'roundtrip/phe_holdhands_panam.anims.glb')
        cls.raw_v=H.Gltf(cls.build/'raw/phe_holdhands_player.anims.glb');cls.raw_p=H.Gltf(cls.build/'raw/phe_holdhands_panam.anims.glb')
        cls.roots=json.loads((cls.inputs/'root-motion.json').read_text(encoding='utf-8-sig'))
        cls.actor_motion={name:json.loads((cls.build/f'roundtrip/motion_{name}.json').read_text(encoding='utf-8-sig'))
                          for name in ('player','panam')}
        data=json.loads((cls.build/'layout.json').read_text());p=data['position'];q=data['orientation']
        cls.frame=((p[0],p[2],-p[1]),(q[0],q[2],-q[1],q[3]))
        cls.vposes=[cls.v.sample(H.PLAYER_CLIP,i/H.FPS) for i in range(int(H.DURATION*H.FPS)+1)]
        cls.pposes=[cls.p.sample(H.PANAM_CLIP,i/H.FPS) for i in range(int(H.DURATION*H.FPS)+1)]
        # Represent the scene's moving ACTOR frame as the outer Root for world-space checks.
        # The real skeleton Root stays identity; the game consumes motionExtraction separately.
        for model,name,clip,poses in ((cls.v,'player',H.PLAYER_CLIP,cls.vposes),(cls.p,'panam',H.PANAM_CLIP,cls.pposes)):
            for i,pose in enumerate(poses):
                pose[model.names['Root']]=H.motion(cls.actor_motion[name][clip],i/H.FPS)

    def test_rest_pose_retarget_preserves_male_rest_and_limb_lengths(self):
        result=H.retarget(self.source,self.target,self.source.rest)
        for node in self.target.joints:
            self.assertLess(H.length(H.sub(result[node][0],self.target.rest[node][0])),1e-6)
            self.assertGreater(abs(H.dot(result[node][1],self.target.rest[node][1])),.999999)
        for local in self.vposes:
            for side in ('Left','Right'):
                for name in ('Arm','ForeArm','Hand','UpLeg','Leg','Foot'):
                    node=self.v.names[side+name]
                    self.assertAlmostEqual(H.length(local[node][0]),H.length(self.target.rest[node][0]),places=5)

    def test_imported_fk_matches_authored_both_rigs(self):
        for model,raw,clip,poses in ((self.v,self.raw_v,H.PLAYER_CLIP,self.vposes),(self.p,self.raw_p,H.PANAM_CLIP,self.pposes)):
            for i,local in enumerate(poses):
                actual=model.world(local);expected=raw.world(raw.sample(clip,i/H.FPS))
                for name in model.names:
                    self.assertLess(H.length(H.sub(actual[model.names[name]][0],expected[raw.names[name]][0])),.001)
                    self.assertGreater(abs(H.dot(actual[model.names[name]][1],expected[raw.names[name]][1])),.9999)

    def test_player_solver_controls_match_deform_pose_after_import(self):
        # The player graph consumes arm_*_ik_offset at handWorldSpace=0. Testing only FK
        # hands misses a valid-looking export whose evaluated game pose has its arms at rest.
        for local in self.vposes:
            w=self.v.world(local)
            for side in ('Left','Right'):
                for bone,controls in ((side+'Hand',(f'arm_{side.lower()}_ik',f'arm_{side.lower()}_ik_offset',
                        f'Torso_World_{side}Arm_Hand_IK_JNT',f'Torso_{side}Arm_Hand_IK_JNT')),
                        (side+'Foot',(f'leg_{side.lower()}_ik',f'Torso_World_{side}Leg_Foot_IK_JNT',f'Torso_{side}Leg_Foot_IK_JNT'))):
                    expected=w[self.v.names[bone]]
                    for name in controls:
                        actual=w[self.v.names[name]]
                        self.assertLess(H.length(H.sub(actual[0],expected[0])),.001,name)
                        self.assertGreater(abs(H.dot(actual[1],expected[1])),.9999,name)
                for limb,bone in (('Arm',side+'ForeArm'),('Leg',side+'Leg')):
                    for prefix in ('Torso_','Torso_World_'):
                        name=f'{prefix}{side}{limb}_PoleVector_JNT'
                        bind=H.relative(self.target.rest_world[self.target.names[bone]],self.target.rest_world[self.target.names[name]])
                        expected=H.in_frame(w[self.v.names[bone]],bind[0])
                        self.assertLess(H.length(H.sub(w[self.v.names[name]][0],expected)),.001,name)
            for control,bone in (('Torso_Hips_Driver_GRP','Hips'),('Torso_Chest_Driver_GRP','Spine3')):
                expected=w[self.v.names[bone]];actual=w[self.v.names[control]]
                self.assertLess(H.length(H.sub(actual[0],expected[0])),.001,control)
                self.assertGreater(abs(H.dot(actual[1],expected[1])),.9999,control)

    def test_game_control_evaluation_preserves_contacts_and_camera(self):
        for frame in range(0,len(self.vposes),5):
            local=list(self.vposes[frame]);before=self.v.world(local)
            self.solver.apply(self.v,local);self.solver.hands(self.v,local)
            after=self.v.world(local)
            for side in ('Left','Right'):
                self.assertLess(H.length(H.sub(H.grip(self.v,before,side),H.grip(self.v,after,side))),.003,
                                f'{side} palm after player controls at {frame/H.FPS:g}s')
            for name in ('Hips','Spine3','Head','Torso_fppCamera_Aim_JNT'):
                a,b=before[self.v.names[name]],after[self.v.names[name]]
                self.assertLess(H.length(H.sub(a[0],b[0])),.002,name)
                self.assertGreater(abs(H.dot(a[1],b[1])),.9999,name)

    def test_control_evaluator_agrees_with_untouched_native_player_hug(self):
        clip=next(iter(self.target.channels))
        # Independent native baked controls validate axes/order. Native quantized/baked data
        # and the current graph's torso stretch constant leave a small millimetre-scale residual.
        for time in (0,2,4,6):
            local=self.target.sample(clip,time);expected=self.target.world(local)
            self.solver.apply(self.target,local);self.solver.hands(self.target,local)
            actual=self.target.world(local)
            for name in ('Hips','Spine3','Head','LeftHand','RightHand'):
                a,b=actual[self.target.names[name]],expected[self.target.names[name]]
                self.assertLess(H.length(H.sub(a[0],b[0])),.005,name)
                self.assertGreater(abs(H.dot(a[1],b[1])),math.cos(math.radians(.5)),name)

    def test_palm_contact_tracks_native_pair_after_import(self):
        for i in range(int(H.CONTACT_START*H.FPS),int(H.CONTACT_END*H.FPS)+1):
            time=i/H.FPS;v=self.v.world(self.vposes[i]);p=self.p.world(self.pposes[i])
            native=self.source.world(H.native_pose(self.source,self.roots,H.SOURCE_B,H.source_time(time)))
            native_p=self.source.world(H.native_pose(self.source,self.roots,H.SOURCE_A,H.source_time(time)))
            for side,other in (('Left','Right'),('Right','Left')):
                expected=H.grip(self.source,native,side);actual=H.grip(self.v,v,side)
                self.assertLess(H.length(H.sub(expected,actual)),.003)
                # Check the actual paired separation vector, rather than forcing wrist centers together.
                paired=H.sub(H.in_frame(self.frame,actual),H.grip(self.p,p,other))
                native_paired=H.sub(H.in_frame(self.frame,expected),H.grip(self.source,native_p,other))
                self.assertLess(H.length(H.sub(paired,native_paired)),.003)
                for finger in ('Index','Middle','Ring'):
                    name=side+'Hand'+finger+'1'
                    self.assertLess(H.length(H.sub(self.v.point(v,name),self.source.point(native,name))),.018)

    def test_panam_keeps_her_head_up_and_looks_at_v_during_contact(self):
        head = self.p.names['Head']
        chest = self.p.names['Spine3']
        neck = self.p.names['Neck']
        rest_rotation = H.qinv(self.p.rest_world[head][1])
        chest_rest_inverse = H.qinv(self.p.rest_world[chest][1])
        neck_rest = H.qmul(chest_rest_inverse, self.p.rest_world[neck][1])
        for i, pose in enumerate(self.pposes):
            time = i / H.FPS
            world = self.p.world(pose)
            position, rotation = world[head]
            facing = H.rotate(H.qmul(rotation, rest_rotation), (0, 0, -1))
            pitch = math.degrees(math.asin(max(-1, min(1, facing[1]))))
            self.assertGreater(pitch, -14, f'Panam bows at {time:g}s')
            neck_relative = H.qmul(H.qinv(world[chest][1]), world[neck][1])
            self.assertGreater(abs(H.dot(neck_relative, neck_rest)), math.cos(math.radians(12)), f'Neck bends sharply at {time:g}s')
            if i == 0 or time >= H.SETTLE_AT:
                chest_rotation = H.qmul(world[chest][1], chest_rest_inverse)
                forward = H.rotate(chest_rotation, (0, 0, -1))
                idle_heading = H.unit((forward[0], 0, forward[2]))
                self.assertGreater(H.dot(facing, idle_heading), .999, f'Gaze does not settle at {time:g}s')
            if H.CONTACT_START <= time <= H.CONTACT_END:
                player_head = self.v.point(self.v.world(self.vposes[i]), 'Head')
                eye_line = H.unit(H.sub(H.in_frame(self.frame, player_head), position))
                self.assertGreater(H.dot(facing, eye_line), math.cos(math.radians(18)), f'Panam looks away at {time:g}s')

    def test_camera_keeps_face_visible_with_only_a_brief_bounded_glance(self):
        down_frames=0
        for i in range(len(self.vposes)):
            v=self.v.world(self.vposes[i]);p=self.p.world(self.pposes[i]);cam,q=v[self.v.names['Torso_fppCamera_Aim_JNT']]
            camera=H.in_frame(self.frame,cam);forward=H.rotate(H.qmul(self.frame[1],q),(0,0,-1))
            face=H.unit(H.sub(H.add(self.p.point(p,'Head'),(0,.04,0)),camera))
            angle=math.degrees(math.acos(max(-1,min(1,H.dot(forward,face)))))
            pitch=math.degrees(math.asin(max(-1,min(1,forward[1]))))
            self.assertLess(abs(pitch),29.1)
            self.assertLess(angle,32.1)
            if angle>5:down_frames+=1
            if 5.7<=i/H.FPS<=H.CONTACT_END or i in (0,len(self.vposes)-1):
                self.assertGreater(H.dot(forward,face),.999)
        self.assertLess(down_frames/H.FPS,3.2,'the brief glance became a sustained downward view')
        # Verify the downward glance visibly overlaps the hand clasp around t = 4.0 s.
        i=round(4.0*H.FPS);v=self.v.world(self.vposes[i]);p=self.p.world(self.pposes[i])
        cam,q=v[self.v.names['Torso_fppCamera_Aim_JNT']]
        fwd=H.rotate(H.qmul(self.frame[1],q),(0,0,-1))
        eye=H.unit(H.sub(H.add(self.p.point(p,'Head'),(0,.04,0)),H.in_frame(self.frame,cam)))
        self.assertGreater(math.degrees(math.acos(max(-1,min(1,H.dot(fwd,eye))))),12.0)

    def test_camera_stays_outside_her_head_during_approach(self):
        # Looking at her face deliberately intersects its screen projection. The
        # physical camera must remain outside her head through the native lean.
        for i in range(len(self.vposes)):
            v=self.v.world(self.vposes[i]);p=self.p.world(self.pposes[i])
            cam,q=v[self.v.names['Torso_fppCamera_Aim_JNT']]
            camera=H.in_frame(self.frame,cam)
            head=H.sub(self.p.point(p,'Head'),camera)
            self.assertGreater(H.length(head),.25,f'camera enters her head at {i/H.FPS:g}s')

    def test_grasp_stays_below_neck_and_release_does_not_play_native_neck_gesture(self):
        for i in range(round(H.CONTACT_START*H.FPS),len(self.vposes)):
            p=self.p.world(self.pposes[i]);v=self.v.world(self.vposes[i])
            head=self.p.point(p,'Head')
            for side in ('Left','Right'):
                hand=H.in_frame(self.frame,H.grip(self.v,v,side))
                # The native quiet starting pose has a raised upper-chest hand;
                # the grasp itself must stay lower, clear of the neck gesture.
                clearance=.28 if i/H.FPS<=H.RELEASE_AT else .20
                self.assertGreater(head[1]-hand[1],clearance,f'hand raised to neck at {i/H.FPS:g}s')
        for i in range(len(self.vposes)):
            self.assertLessEqual(H.source_time(i/H.FPS),5.9)

    def test_imported_finger_fit_reduces_excess_reach_without_changing_palm_contact(self):
        before=[];after=[]
        for time in (4.9,6.2,7.6,9.2):
            source_local=H.native_pose(self.source,self.roots,H.SOURCE_B,H.source_time(time))
            native=self.source.world(source_local)
            baseline=H.retarget(self.source,self.target,source_local)
            H.correct_hands(self.source,self.target,source_local,baseline)
            old=self.target.world(baseline)
            imported=self.v.world(self.vposes[round(time*H.FPS)])
            for side in ('Left','Right'):
                for finger in ('Thumb','Index','Middle','Ring','Pinky'):
                    source_tip=next(side+'Hand'+finger+str(i) for i in (3,2,1) if side+'Hand'+finger+str(i) in self.source.names)
                    target_tip=next(side+'Hand'+finger+str(i) for i in (3,2,1) if side+'Hand'+finger+str(i) in self.v.names)
                    desired=H.in_frame(native[self.source.names[source_tip]],H.fingertip_offset(self.source,side,finger))
                    before.append(H.length(H.sub(H.in_frame(old[self.target.names[target_tip]],H.fingertip_offset(self.target,side,finger)),desired)))
                    after.append(H.length(H.sub(H.in_frame(imported[self.v.names[target_tip]],H.fingertip_offset(self.v,side,finger)),desired)))
        self.assertLess(sum(after)/len(after),.005)
        self.assertLess(sum(after),sum(before)*.15, 'a no-op or rotational-only retarget retains excess male finger reach')
        # The animation graph also reads the target/up tripod, not only Aim's quaternion.
        for local in self.vposes:
            w=self.v.world(local);camera,q=w[self.v.names['Torso_fppCamera_Aim_JNT']]
            control=w[self.v.names['Torso_fppCamera_Control_GRP']][0]
            target=w[self.v.names['Torso_fppCamera_Target_JNT']][0]
            up=w[self.v.names['Torso_fppCamera_Up_GRP']][0]
            f=H.unit(H.sub(target,camera));u=H.unit(H.sub(up,target))
            self.assertLess(H.length(H.sub(control,camera)),.001)
            self.assertGreater(H.dot(f,H.rotate(q,(0,0,-1))),.999)
            self.assertGreater(H.dot(u,H.rotate(q,(0,1,0))),.999)
            self.assertLess(abs(H.dot(f,u)),.001)

    def test_no_joint_flips_camera_jumps_or_departure_tail(self):
        for poses,model in ((self.vposes,self.v),(self.pposes,self.p)):
            for i,local in enumerate(poses):
                for node in model.joints:
                    self.assertTrue(all(math.isfinite(x) for x in (*local[node][0],*local[node][1])))
                    self.assertAlmostEqual(H.length(local[node][1]),1,places=4)
                self.assertLess(H.length(local[model.names['Root']][0]),.4)
                if i:
                    names=['LeftArm','RightArm','LeftForeArm','RightForeArm','LeftHand','RightHand','Head','Spine','Spine1','Spine2','Spine3']
                    if model is self.v:
                        names += [n for n in model.names if n.startswith(('LeftHand','RightHand')) and n[-1:] in ('1','2','3')]
                    for name in names:
                        node=model.names[name];angle=2*math.degrees(math.acos(min(1,abs(H.dot(local[node][1],poses[i-1][node][1])))))
                        bound=8.1 if name.startswith(('LeftHand','RightHand')) and name[-1:] in ('1','2','3') else 25
                        self.assertLess(angle,bound,f'{name} at {i/H.FPS:g}s')
            if model is self.v:
                for i in range(1,len(poses)):
                    a=model.world(poses[i-1])[model.names['Torso_fppCamera_Aim_JNT']];b=model.world(poses[i])[model.names['Torso_fppCamera_Aim_JNT']]
                    self.assertLess(H.length(H.sub(a[0],b[0])),.04)
                    self.assertLess(2*math.degrees(math.acos(min(1,abs(H.dot(a[1],b[1]))))),8)
        for boundary in (2.8,3.6,4.7,9.7,H.RELEASE_AT,H.SETTLE_AT):
            epsilon=1e-5
            left=(H.source_time(boundary)-H.source_time(boundary-epsilon))/epsilon
            right=(H.source_time(boundary+epsilon)-H.source_time(boundary))/epsilon
            self.assertAlmostEqual(left,right,places=3)

    def test_resources_have_correct_rigs_clean_events_and_single_root_motion(self):
        for name,joints,rig in (('player',152,'base\\characters\\entities\\player\\player_man_skeleton.rig'),('panam',71,'base\\characters\\base_entities\\woman_base\\woman_base.rig')):
            root=json.loads((self.build/f'roundtrip/phe_holdhands_{name}.anims.json').read_text())['Data']['RootChunk']
            self.assertEqual(root['rig']['DepotPath']['$value'],rig)
            self.assertEqual(len(root['animations']),1)
            entry=root['animations'][0]['Data'];animation=entry['animation']['Data']
            self.assertEqual(animation['animBuffer']['Data']['numJoints'],joints)
            self.assertEqual(animation['duration'],H.DURATION)
            self.assertEqual(animation['motionExtraction']['Data']['$type'],'animLinearCompressedMotionExtraction')
            self.assertEqual(entry['events'].get('HandleRefId'),'-1')

    def test_native_actor_motion_is_preserved_once_with_neutral_skeleton_root(self):
        for model,raw,name,clip in ((self.v,self.raw_v,'player',H.PLAYER_CLIP),(self.p,self.raw_p,'panam',H.PANAM_CLIP)):
            motion=self.actor_motion[name][clip]
            self.assertEqual(motion['kind'],'TransformLinearSparseFrames')
            for frame in range(int(H.DURATION*H.FPS)+1):
                time=frame/H.FPS
                root=model.sample(clip,time)[model.names['Root']]
                self.assertLess(H.length(root[0]),1e-6)
                self.assertGreater(abs(H.dot(root[1],H.IDENTITY)),.999999)
                expected=raw.sample(clip,time)[raw.names['Root']]
                actual=H.motion(motion,time)
                self.assertLess(H.length(H.sub(actual[0],expected[0])),.0005)
                self.assertGreater(abs(H.dot(actual[1],expected[1])),.99999)
        turn=H.motion(self.actor_motion['panam'][H.PANAM_CLIP],H.CONTACT_START)[1]
        self.assertGreater(2*math.degrees(math.acos(min(1,abs(turn[3])))),70)

if __name__=='__main__':unittest.main(verbosity=2)
