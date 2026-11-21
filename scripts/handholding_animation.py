"""Build a bounded standing hand-holding pair from native performance and target-rig poses.

The generated clips contain explicit approach, contact, release and settling poses. Root motion
is stored as native actor-motion extraction with neutral skeleton Root channels. No walk-away tail or source
sound events are retained. All calculations use glTF's Y-up coordinates.
"""
import bisect
import copy
import json
import math
from pathlib import Path
import struct

PANAM_CLIP = 'phe_holdhands_panam'
PLAYER_CLIP = 'phe_holdhands_player'
SOURCE_A = 'synced__briana_holds_marias_hands__01__female_average'
SOURCE_B = SOURCE_A + '_1'
DURATION = 13.0
SETTLE_AT = 12.1
CONTACT_START = 4.7
CONTACT_END = 9.5
RELEASE_AT = 10.3
SOURCE_STOP = 5.9
FPS = 30
IDENTITY = (0.0, 0.0, 0.0, 1.0)

def add(a,b): return tuple(x+y for x,y in zip(a,b))
def sub(a,b): return tuple(x-y for x,y in zip(a,b))
def scale(a,k): return tuple(x*k for x in a)
def dot(a,b): return sum(x*y for x,y in zip(a,b))
def length(v): return math.sqrt(dot(v,v))
def unit(v):
    n=length(v)
    if n<1e-10: raise ValueError('degenerate direction')
    return scale(v,1/n)
def cross(a,b): return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def qmul(a,b):
    x,y,z,w=a;i,j,k,r=b
    return (w*i+x*r+y*k-z*j,w*j-x*k+y*r+z*i,w*k+x*j-y*i+z*r,w*r-x*i-y*j-z*k)
def qinv(q): return scale((-q[0],-q[1],-q[2],q[3]),1/dot(q,q))
def rotate(q,p): return qmul(qmul(q,(*p,0)),qinv(q))[:3]
def lerp(a,b,t): return add(scale(a,1-t),scale(b,t))
def smooth(t): return t*t*(3-2*t)
def slerp(a,b,t):
    d=dot(a,b)
    if d<0: b=scale(b,-1);d=-d
    if d>.9995: return unit(lerp(a,b,t))
    theta=math.acos(max(-1,min(1,d)));s=math.sin(theta)
    return add(scale(a,math.sin((1-t)*theta)/s),scale(b,math.sin(t*theta)/s))
def between(a,b):
    a,b=unit(a),unit(b);d=dot(a,b)
    if d<-.99999:
        axis=cross(a,(0,1,0))
        if length(axis)<.01:axis=cross(a,(1,0,0))
        return (*unit(axis),0)
    return unit((*cross(a,b),1+d))
def look_rotation(forward):
    f=unit(forward);right=unit(cross(f,(0,1,0)));up=cross(right,f)
    # Construct quaternion from right/up/back columns, with camera forward along -Z.
    m=[[right[i],up[i],-f[i]] for i in range(3)];trace=sum(m[i][i] for i in range(3))
    if trace>0:
        s=math.sqrt(trace+1)*2
        return unit(((m[2][1]-m[1][2])/s,(m[0][2]-m[2][0])/s,(m[1][0]-m[0][1])/s,s/4))
    i=max(range(3),key=lambda k:m[k][k]);j=(i+1)%3;k=(i+2)%3;s=math.sqrt(1+m[i][i]-m[j][j]-m[k][k])*2
    q=[0,0,0,0];q[i]=s/4;q[j]=(m[i][j]+m[j][i])/s;q[k]=(m[i][k]+m[k][i])/s;q[3]=(m[k][j]-m[j][k])/s
    return unit(q)

class Gltf:
    def __init__(self,path):
        raw=Path(path).read_bytes();size=struct.unpack_from('<I',raw,12)[0]
        self.doc=json.loads(raw[20:20+size]);self.binary=raw[28+size:]
        self.nodes=self.doc['nodes'];self.names={n['name']:i for i,n in enumerate(self.nodes)}
        self.parents={c:i for i,n in enumerate(self.nodes) for c in n.get('children',[])}
        self.joints=self.doc['skins'][0]['joints'];self.cache={};self.channels={}
        self.rest=[(tuple(n.get('translation',(0,0,0))),tuple(n.get('rotation',IDENTITY))) for n in self.nodes]
        self.rest_world=self.world(self.rest)
        for a in self.doc['animations']:
            cs=[]
            for c in a['channels']:
                if c['target']['path']=='scale': continue
                s=a['samplers'][c['sampler']]
                cs.append((c['target']['node'],c['target']['path'],[v[0] for v in self.accessor(s['input'])],self.accessor(s['output']),s.get('interpolation','LINEAR')))
            self.channels[a['name']]=cs
    def accessor(self,index):
        if index not in self.cache:
            a=self.doc['accessors'][index];v=self.doc['bufferViews'][a['bufferView']];n={'SCALAR':1,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
            if a['componentType']!=5126: raise ValueError('expected float animation data')
            offset=v.get('byteOffset',0)+a.get('byteOffset',0);stride=v.get('byteStride',4*n)
            self.cache[index]=[struct.unpack_from('<'+'f'*n,self.binary,offset+k*stride) for k in range(a['count'])]
        return self.cache[index]
    def sample(self,clip,time):
        out=list(self.rest)
        for node,path,times,values,mode in self.channels[clip]:
            r=min(len(times)-1,bisect.bisect_right(times,time));l=max(0,r-1)
            t=0 if mode=='STEP' or times[r]<=times[l] else max(0,min(1,(time-times[l])/(times[r]-times[l])))
            value=slerp(values[l],values[r],t) if path=='rotation' else lerp(values[l],values[r],t)
            p,q=out[node];out[node]=(value,q) if path=='translation' else (p,value)
        return out
    def world(self,local):
        result={}
        def resolve(i):
            if i in result:return result[i]
            p,q=local[i]
            if i in self.parents:
                at,rot=resolve(self.parents[i]);p=add(at,rotate(rot,p));q=qmul(rot,q)
            result[i]=p,unit(q);return result[i]
        for i in range(len(self.nodes)):resolve(i)
        return result
    def set_world(self,local,node,position=None,rotation=None):
        i=self.names[node] if isinstance(node,str) else node
        parent=self.parents.get(i);at,rot=self.world(local)[parent] if parent is not None else ((0,0,0),IDENTITY)
        p,q=local[i]
        if position is not None:p=rotate(qinv(rot),sub(position,at))
        if rotation is not None:q=qmul(qinv(rot),rotation)
        local[i]=p,unit(q)
    def point(self,world,name):return world[self.names[name]][0]

def motion(data,time):
    def sample(keys,rotation=False):
        if not keys:return IDENTITY if rotation else (0,0,0)
        factor=data['duration'] if data['kind']=='TransformSplineSparseFrames' else 1
        times=[x['time']*factor for x in keys];r=min(len(times)-1,bisect.bisect_right(times,time));l=max(0,r-1)
        f=0 if times[r]<=times[l] else max(0,min(1,(time-times[l])/(times[r]-times[l])))
        return (slerp if rotation else lerp)(keys[l]['value'],keys[r]['value'],f)
    return sample(data['positions']),sample(data['rotations'],True)

def native_pose(source,roots,clip,time):
    local=source.sample(clip,time)
    # CLI exports contain no extracted Root animation. Bake it exactly once.
    local[source.names['Root']]=motion(roots[clip],time)
    return local

def retarget(source,target,source_local):
    sw=source.world(source_local);out=list(target.rest)
    for i in target.joints:
        name=target.nodes[i]['name']
        if name not in source.names:continue
        si=source.names[name];desired=qmul(qmul(sw[si][1],qinv(source.rest_world[si][1])),target.rest_world[i][1])
        p=out[i][0]
        if name in ('Root','Hips'):
            p=add(p,sub(source_local[si][0],source.rest[si][0]))
        out[i]=(p,out[i][1]);target.set_world(out,i,rotation=desired)
    return out

def grip(model,world,side):
    names=[side+'Hand'+f+'1' for f in ('Index','Middle','Ring')]
    return scale(tuple(sum(model.point(world,n)[i] for n in names) for i in range(3)),1/3)

def solve_arm(model,local,side,wrist,pole,rotation):
    arm,elbow,hand=(model.names[side+n] for n in ('Arm','ForeArm','Hand'))
    w=model.world(local);a=w[arm][0];b=w[elbow][0];c=w[hand][0];l1=length(sub(b,a));l2=length(sub(c,b))
    delta=sub(wrist,a);distance=length(delta)
    if distance>l1+l2-.0001:raise ValueError(f'{side} hand target is beyond the target rig reach')
    d=unit(delta);bend=sub(sub(pole,a),scale(d,dot(sub(pole,a),d)))
    if length(bend)<1e-5:bend=sub(sub(b,a),scale(d,dot(sub(b,a),d)))
    bend=unit(bend);along=(l1*l1-l2*l2+distance*distance)/(2*distance)
    at=add(a,add(scale(d,along),scale(bend,math.sqrt(max(0,l1*l1-along*along)))))
    model.set_world(local,arm,rotation=qmul(between(sub(b,a),sub(at,a)),w[arm][1]))
    w=model.world(local);b=w[elbow][0];c=w[hand][0]
    model.set_world(local,elbow,rotation=qmul(between(sub(c,b),sub(wrist,b)),w[elbow][1]))
    model.set_world(local,hand,rotation=rotation)

def correct_hands(source,target,source_local,target_local):
    source_world=source.world(source_local)
    for side in ('Left','Right'):
        world=target.world(target_local);i=target.names[side+'Hand'];rotation=world[i][1]
        target_grip=grip(target,world,side);source_grip=grip(source,source_world,side)
        target_forward=unit(sub(target_grip,world[i][0]))
        source_forward=unit(sub(source_grip,source.point(source_world,side+'Hand')))
        swing=between(target_forward,source_forward)
        target_side=rotate(swing,sub(target.point(world,side+'HandIndex1'),target.point(world,side+'HandRing1')))
        source_side=sub(source.point(source_world,side+'HandIndex1'),source.point(source_world,side+'HandRing1'))
        target_side=unit(sub(target_side,scale(source_forward,dot(target_side,source_forward))))
        source_side=unit(sub(source_side,scale(source_forward,dot(source_side,source_forward))))
        correction=qmul(between(target_side,source_side),swing)
        rotation=qmul(correction,rotation)
        # Match palm orientation and center, rather than assuming the larger male hand has the
        # same wrist-to-knuckle offset as the female source.
        wrist=sub(source_grip,rotate(correction,sub(target_grip,world[i][0])))
        solve_arm(target,target_local,side,wrist,source.point(source_world,side+'ForeArm'),rotation)

def fingertip_offset(model,side,finger):
    """A bounded distal extension, expressed in the last phalanx's frame."""
    chain=[model.names[side+'Hand'+finger+str(i)] for i in (1,2,3) if side+'Hand'+finger+str(i) in model.names]
    a=model.rest_world[chain[-2]]
    b=model.rest_world[chain[-1]]
    return rotate(qinv(b[1]),scale(sub(b[0],a[0]),.65))

def fit_fingers(source,target,source_local,target_local):
    """Fit the larger male fingers to the native paired grasp without moving palms.

    Rest-pose rotation retargeting alone preserves the longer male distal reach,
    putting fingertips through the other hand. Constrained three-joint CCD
    shortens that reach by curling, preserving bone lengths and knuckle anchors.
    """
    sw=source.world(source_local);tw=target.world(target_local)
    for side in ('Left','Right'):
        for finger in ('Thumb','Index','Middle','Ring','Pinky'):
            names=[side+'Hand'+finger+str(i) for i in (1,2,3) if side+'Hand'+finger+str(i) in target.names]
            indices=[target.names[n] for n in names]
            parent=target.parents[indices[0]];parent_pose=tw[parent]
            original=[target_local[i][1] for i in indices]
            end_offset=fingertip_offset(target,side,finger)
            source_tip=next(side+'Hand'+finger+str(i) for i in (3,2,1) if side+'Hand'+finger+str(i) in source.names)
            desired=in_frame(sw[source.names[source_tip]],fingertip_offset(source,side,finger))
            def chain():
                poses=[];at,q=parent_pose
                for i in indices:
                    p,r=target_local[i];at=add(at,rotate(q,p));q=qmul(q,r);poses.append((at,q))
                return poses
            for _ in range(5):
                for joint in reversed(range(len(indices))):
                    world=chain();tip=in_frame(world[-1],end_offset)
                    a=sub(tip,world[joint][0]);b=sub(desired,world[joint][0])
                    if length(a)<1e-6 or length(b)<1e-6:continue
                    rotation=qmul(between(a,b),world[joint][1])
                    before=parent_pose[1] if joint==0 else world[joint-1][1]
                    local=qmul(qinv(before),rotation)
                    angle=2*math.acos(min(1,abs(dot(original[joint],local))))
                    if angle>math.radians(35):local=slerp(original[joint],local,math.radians(35)/angle)
                    i=indices[joint];target_local[i]=(target_local[i][0],local)

def clear_approach_clothing(target,local,time):
    """Keep reaching wrists outside bulky sleeves before the actual grasp.

    The installed jacket's static skinned envelope intersects the unmodified
    approach. Ease the hands eight centimetres toward V during that reach;
    remove the correction entirely before the native contact window begins.
    """
    weight=smooth(min(1,max(0,(time-.5)/.8)))*smooth(min(1,max(0,(CONTACT_START-time)/1.2)))
    if weight<=0:return
    world=target.world(local)
    for side in ('Left','Right'):
        hand=world[target.names[side+'Hand']]
        toward=sub(world[target.names['Spine3']][0],hand[0]);toward=(toward[0],0,toward[2])
        if length(toward)<1e-6:continue
        wrist=add(hand[0],scale(unit(toward),.08*weight))
        solve_arm(target,local,side,wrist,world[target.names[side+'ForeArm']][0],hand[1])

def limit_finger_step(model,local,previous):
    if previous is None:return
    for name,node in model.names.items():
        if not name.startswith(('LeftHand','RightHand')) or name[-1:] not in ('1','2','3'):continue
        before=previous[node][1];after=local[node][1]
        angle=2*math.acos(min(1,abs(dot(before,after))))
        if angle>math.radians(8):local[node]=(local[node][0],slerp(before,after,math.radians(8)/angle))

def author_player_controls(model,local,solver):
    """Keep the player control rig consistent with the retargeted deform skeleton.

    The native player hug stores wrist/foot targets as well as FK joints. Leaving these extra
    player-only bones in bind pose produces a valid export but a different pose in the game.
    Use the rig's own bind offsets for poles and body drivers, without stretching limbs.
    """
    pose=model.world(local)
    def follow(control,bone,rotation=True):
        ci,bi=model.names[control],model.names[bone]
        offset=relative(model.rest_world[bi],model.rest_world[ci])
        point=in_frame(pose[bi],offset[0])
        q=qmul(pose[bi][1],offset[1]) if rotation else None
        model.set_world(local,ci,position=point,rotation=q)
    root=pose[model.names['Root']]
    cog_rest=relative(model.rest_world[model.names['Root']],model.rest_world[model.names['Torso_COG_Control_JNT']])
    model.set_world(local,'Torso_COG_Control_JNT',position=pose[model.names['Hips']][0],rotation=qmul(root[1],cog_rest[1]))
    # These Aim/float-track constraints run before the input offset controls are consumed.
    # Convert desired driver poses against their evaluated parents, not the bind parents.
    solver.apply(model,local,99,89)
    for control,bone in (('Torso_Hips_Offset_JNT','Hips'),('Torso_Chest_Offset_JNT','Spine3'),
                         ('Torso_Hips_Driver_GRP','Hips'),('Torso_Chest_Driver_GRP','Spine3')):
        follow(control,bone)
    # Invert the graph's two spline point equations. Bind-pose spline inputs can fold the
    # spine during a lean, even while the final chest anchor still looks correct.
    p1,p2,c=(pose[model.names[n]][0] for n in ('Spine1','Spine2','Spine3'))
    rhs1=sub(p1,scale(c,.069696));rhs2=sub(p2,scale(c,.34928))
    determinant=.541696*.48344-.388608*.16728
    a=scale(sub(scale(rhs1,.48344),scale(rhs2,.388608)),1/determinant)
    b=scale(sub(scale(rhs2,.541696),scale(rhs1,.16728)),1/determinant)
    model.set_world(local,'Torso_Hips_SpineDriverOffset_GRP',position=a)
    # This parent is recomputed from a driver under A, so update it before converting B to local.
    solver.apply(model,local,88,88)
    model.set_world(local,'Torso_Spine_Driver_GRP',position=b)
    u1=add(p1,scale(rotate(pose[model.names['Spine1']][1],(0,0,-1)),.2))
    u2=add(p2,scale(rotate(pose[model.names['Spine2']][1],(0,0,-1)),.2))
    # Graph spine up is +Y in game coordinates, which is -Z in glTF.
    model.set_world(local,'Torso_Hips_UpOffset_GRP',position=sub(scale(u1,3),scale(u2,2)))
    model.set_world(local,'Torso_Chest_UpOffset_GRP',position=sub(scale(u2,2),u1))
    # Up0 reads Up1 before the graph rewrites it, so include the coherent baked input.
    model.set_world(local,'Torso_Spine1_Up_GRP',position=u1)
    solver.apply(model,local,88,67)
    pose=model.world(local)
    for side in ('Left','Right'):
        wrist=pose[model.names[side+'Hand']];foot=pose[model.names[side+'Foot']]
        for control in (f'Torso_World_{side}Arm_Hand_IK_JNT',f'Torso_{side}Arm_Hand_IK_JNT',
                        f'arm_{side.lower()}_ik',f'arm_{side.lower()}_ik_offset'):
            model.set_world(local,control,position=wrist[0],rotation=wrist[1])
        for control in (f'Torso_World_{side}Arm_PoleVector_JNT',f'Torso_{side}Arm_PoleVector_JNT'):
            follow(control,side+'ForeArm')
        for control in (f'Torso_World_{side}Leg_Foot_IK_JNT',f'Torso_{side}Leg_Foot_IK_JNT',f'leg_{side.lower()}_ik'):
            model.set_world(local,control,position=foot[0],rotation=foot[1])
        for control in (f'Torso_World_{side}Leg_PoleVector_JNT',f'Torso_{side}Leg_PoleVector_JNT'):
            follow(control,side+'Leg')

def event_pose(root,clip):
    section=next(n['Data'] for n in root['sceneGraph']['Data']['graph'] if n['Data']['nodeId']['id']==723)
    event=next(e['Data'] for e in section['events'] if e['Data'].get('animName',{}).get('Data',{}).get('unk1',[{}])[0].get('$value')==clip)
    off=event['rootMotionData']['originOffset'];p=off['position'];q=off['orientation']
    return (p['X'],p['Z'],-p['Y']),(q['i'],q['k'],-q['j'],q['r'])

def relative(a,b):return rotate(qinv(a[1]),sub(b[0],a[0])),qmul(qinv(a[1]),b[1])
def in_frame(pose,point):return add(pose[0],rotate(pose[1],point))

def author_panam_gaze(model, local, partner_head, time):
    # Keep the paired arm performance, but replace the mourner's bowed posture
    # with a glance at their hands and a relaxed eye line toward V.
    world = model.world(local)
    torso = model.names['Spine3']
    torso_rotation = qmul(world[torso][1], qinv(model.rest_world[torso][1]))
    torso_forward = rotate(torso_rotation, (0, 0, -1))
    forward = unit((torso_forward[0], 0, torso_forward[2]))
    right = cross(forward, (0, 1, 0))
    to_partner = sub(partner_head, model.point(world, 'Head'))
    yaw = math.atan2(dot(to_partner, right), dot(to_partner, forward))
    yaw = max(math.radians(-35), min(math.radians(35), yaw))
    pitch = math.atan2(to_partner[1], math.hypot(to_partner[0], to_partner[2]))
    pitch = max(math.radians(-8), min(math.radians(10), pitch))
    glance_in = smooth(min(1, max(0, (time - 2.5) / .65)))
    glance_out = smooth(min(1, max(0, (4.7 - time) / .65)))
    pitch += (math.radians(-13) - pitch) * glance_in * glance_out
    gaze_in = smooth(min(1, time / 1.2))
    gaze_out = smooth(min(1, max(0, (SETTLE_AT - time) / (SETTLE_AT - RELEASE_AT))))
    turn = yaw * gaze_in * gaze_out
    tilt = pitch * gaze_in * gaze_out
    heading = add(scale(forward, math.cos(turn)), scale(right, math.sin(turn)))
    direction = add(scale(heading, math.cos(tilt)), (0, math.sin(tilt), 0))
    gaze_rotation = look_rotation(direction)
    # Let the lower neck follow the chest's lean and roll. The upper joints
    # gradually straighten to meet the eye line.
    for bone, weight in (('Neck', .35), ('Neck1', .7), ('Head', 1)):
        rest_rotation = model.rest_world[model.names[bone]][1]
        rotation = slerp(torso_rotation, gaze_rotation, weight)
        model.set_world(local, bone, rotation=qmul(rotation, rest_rotation))

def author_camera(model,local,panam_world,panam,player_frame,time):
    w=model.world(local);head=model.point(w,'Head');phead=panam.point(panam_world,'Head')
    # Panam is in the shared scene frame. Transform her points back to V's actor frame.
    phead=rotate(qinv(player_frame[1]),sub(phead,player_frame[0]))
    hands=scale(add(grip(panam,panam_world,'Left'),grip(panam,panam_world,'Right')),.5)
    hands=rotate(qinv(player_frame[1]),sub(hands,player_frame[0]))
    facing=unit((phead[0]-head[0],0,phead[2]-head[2]))
    camera=add(head,add(scale(facing,-.02),(0,.06,0)))
    # One brief glance follows her reaching and joining hands. The sustained grasp looks at her
    # eyes, instead of locking into her forehead while hands stay out of frame.
    glance=smooth(min(1,max(0,(time-2.4)/.65)))*smooth(min(1,max(0,(5.6-time)/.75)))
    camera=add(camera,scale(facing,.06*glance))
    face=unit(sub(add(phead,(0,.04,0)),camera))
    hold=unit(sub(hands,camera))
    direction=unit(lerp(face,hold,glance))
    angle=math.acos(max(-1,min(1,dot(face,direction))))
    if angle>math.radians(32):direction=slerp(face,direction,math.radians(32)/angle)
    # Limit pitch in the shared upright actor frame, including the native root turn.
    # Keep the complete target/up/control tripod coherent with this bounded aim.
    horizontal=math.hypot(direction[0],direction[2])
    pitch=math.atan2(direction[1],horizontal)
    pitch=max(math.radians(-29),min(math.radians(29),pitch))
    heading=unit((direction[0],0,direction[2]))
    direction=add(scale(heading,math.cos(pitch)),(0,math.sin(pitch),0))
    target=add(camera,direction)
    rotation=look_rotation(unit(sub(target,camera)))
    aim_rest=model.rest[model.names['Torso_fppCamera_Aim_JNT']][1]
    model.set_world(local,'Torso_fppCamera_Control_GRP',position=camera,rotation=qmul(rotation,qinv(aim_rest)))
    model.set_world(local,'Torso_fppCamera_Aim_JNT',position=camera,rotation=rotation)
    model.set_world(local,'Torso_fppCamera_Target_JNT',position=target)
    model.set_world(local,'Torso_fppCamera_Up_GRP',position=add(target,scale(rotate(rotation,(0,1,0)),.2)))

def source_time(time):
    def hermite(t,a,b,va,vb):
        return (2*t**3-3*t*t+1)*a+(t**3-2*t*t+t)*va+(-2*t**3+3*t*t)*b+(t**3-t*t)*vb
    # Ease cleanly from a 0.75x approach through the native turn before holding at 0.5x during contact,
    # keeping C1 velocity continuity across every piecewise segment boundary and staying within joint step bounds.
    if time<=2.8:return time*.75
    if time<=3.6:return hermite((time-2.8)/.8,2.10,2.64,.75*.8,.60*.8)
    if time<=4.7:return hermite((time-3.6)/1.1,2.64,3.25,.60*1.1,.50*1.1)
    if time<=9.7:return 3.25+(time-4.7)*.5
    if time<=RELEASE_AT:return hermite((time-9.7)/.6,5.75,SOURCE_STOP,.5*.6,0)
    return SOURCE_STOP

def extras(model):
    out=copy.deepcopy(model.doc['animations'][0]['extras'])
    out.update(animationType='Normal',rootMotionType='None',frameClamping=False,
               frameClampingStartFrame=-1,frameClampingEndFrame=-1,numExtraJoints=0,numExtraTracks=0,
               trackKeys=[],constTrackKeys=[],animEvents=[],fallbackFrameIndices=[0,1])
    out['optimizationHints']={'preferSIMD':False,'maxRotationCompression':0,'simdQuantizationBits':0}
    for i,name in enumerate(model.doc['skins'][0]['extras']['trackNames']):
        value=1 if name in ('chestSpineStretchFactor','headBodyPartVis','leftArmBodyPartVis','rightArmBodyPartVis','legsBodyPartVis') else 0
        if name=='fovValue':value=75
        if name=='fovOverride':value=1
        if name=='headBodyPartVis' and len(model.joints)>100:value=0
        out['constTrackKeys'].append({'trackIndex':i,'time':0,'value':value})
    return out

def write_animation(model,frames,name,path,root_motion='TransformLinearSparseFrames',neutral_root=False,animation_extras=None):
    doc=copy.deepcopy(model.doc);binary=bytearray(model.binary);doc['animations']=[]
    def accessor(values,kind):
        while len(binary)%4:binary.append(0)
        start=len(binary)
        for value in values:binary.extend(struct.pack('<'+'f'*len(value),*value))
        view=len(doc['bufferViews']);doc['bufferViews'].append({'buffer':0,'byteOffset':start,'byteLength':len(binary)-start})
        index=len(doc['accessors']);a={'bufferView':view,'componentType':5126,'count':len(values),'type':kind}
        a['min']=[min(v[i] for v in values) for i in range(len(values[0]))];a['max']=[max(v[i] for v in values) for i in range(len(values[0]))]
        doc['accessors'].append(a);return index
    times=accessor([(i/FPS,) for i in range(len(frames))],'SCALAR')
    animation={'name':name,'extras':extras(model) if animation_extras is None else copy.deepcopy(animation_extras),'channels':[],'samplers':[]}
    animation['extras']['rootMotionType']=root_motion
    for node in model.joints:
        for field,component,kind in (('translation',0,'VEC3'),('rotation',1,'VEC4')):
            values=[pose[node][component] for pose in frames]
            if neutral_root and node==model.names['Root']:
                values=[(0,0,0) if component==0 else IDENTITY for _ in frames]
            if component==1:
                for i in range(1,len(values)):
                    if dot(values[i-1],values[i])<0:values[i]=scale(values[i],-1)
            output=accessor(values,kind);sampler=len(animation['samplers'])
            animation['samplers'].append({'input':times,'output':output,'interpolation':'LINEAR'})
            animation['channels'].append({'sampler':sampler,'target':{'node':node,'path':field}})
    doc['animations']=[animation];doc['buffers']=[{'byteLength':len(binary)}]
    encoded=json.dumps(doc,separators=(',',':')).encode();encoded+=b' '*(-len(encoded)%4);binary.extend(b'\0'*(-len(binary)%4))
    raw=struct.pack('<III',0x46546c67,2,12+8+len(encoded)+8+len(binary))+struct.pack('<II',len(encoded),0x4e4f534a)+encoded+struct.pack('<II',len(binary),0x004e4942)+binary
    Path(path).parent.mkdir(parents=True,exist_ok=True);Path(path).write_bytes(raw)

def load_solver(workspace):
    import importlib.util
    from types import SimpleNamespace
    spec=importlib.util.spec_from_file_location('player_controls',Path(__file__).with_name('player_animation_controls.py'))
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module.PlayerControls(Path(workspace)/'research/player-graphs/json/player_interaction.animgraph.json',SimpleNamespace(**globals()))

def build(workspace):
    root=Path(workspace);inputs=root/'research/handholding';out=root/'panam-happy-ending/_build/handholding'
    source=Gltf(inputs/'source_female.glb');target=Gltf(inputs/'source_player.glb')
    solver=load_solver(root)
    roots=json.loads((inputs/'root-motion.json').read_text(encoding='utf-8-sig'))
    scene=json.loads((inputs/'source.scene.json').read_text(encoding='utf-8-sig'))['Data']['RootChunk']
    frame=relative(event_pose(scene,SOURCE_A),event_pose(scene,SOURCE_B));female=[];male=[]
    last_a=native_pose(source,roots,SOURCE_A,SOURCE_STOP);last_b=native_pose(source,roots,SOURCE_B,SOURCE_STOP)
    start_a=native_pose(source,roots,SOURCE_A,0);start_b=native_pose(source,roots,SOURCE_B,0)
    for i in range(int(DURATION*FPS)+1):
        time=i/FPS;st=source_time(time)
        a=native_pose(source,roots,SOURCE_A,st);b=native_pose(source,roots,SOURCE_B,st)
        if time>RELEASE_AT:
            f=smooth(min(1,(time-RELEASE_AT)/(SETTLE_AT-RELEASE_AT)))
            a=[(lerp(x[0],y[0],f),slerp(x[1],y[1],f)) for x,y in zip(last_a,start_a)]
            b=[(lerp(x[0],y[0],f),slerp(x[1],y[1],f)) for x,y in zip(last_b,start_b)]
            # Settle at the final standing root rather than sliding back to the spawn point.
            a[source.names['Root']]=last_a[source.names['Root']];b[source.names['Root']]=last_b[source.names['Root']]
        v=retarget(source,target,b);correct_hands(source,target,b,v)
        fit_fingers(source,target,b,v)
        limit_finger_step(target,v,male[-1] if male else None)
        clear_approach_clothing(target,v,time)
        author_player_controls(target,v,solver)
        author_panam_gaze(source,a,in_frame(frame,target.point(target.world(v),'Head')),time)
        aw=source.world(a);author_camera(target,v,aw,source,frame,time)
        female.append(a);male.append(v)
    out.mkdir(parents=True,exist_ok=True)
    write_animation(source,female,PANAM_CLIP,out/'raw/phe_holdhands_panam.anims.glb')
    write_animation(target,male,PLAYER_CLIP,out/'raw/phe_holdhands_player.anims.glb')
    # WolvenKit's current extraction encoder retains ordinary Root transforms. A second import
    # replaces them with identity while Unknown preserves the first pass's extracted actor motion.
    write_animation(source,female,PANAM_CLIP,out/'pose/phe_holdhands_panam.anims.glb','Unknown',True)
    write_animation(target,male,PLAYER_CLIP,out/'pose/phe_holdhands_player.anims.glb','Unknown',True)
    # Store shared-frame origin in game Z-up coordinates for the scene and navigation generator.
    p,q=frame;layout={'position':[p[0],-p[2],p[1]],'orientation':[q[0],-q[2],q[1],q[3]],'duration':DURATION}
    (out/'layout.json').write_text(json.dumps(layout,indent=2)+'\n')
    for name,source_name in (('panam','source_female'),('player','source_player')):
        document=json.loads((inputs/(source_name+'.anims.json')).read_text(encoding='utf-8-sig'))
        resource=document['Data']['RootChunk'];resource['animations']=[];resource['animationDataChunks']=[]
        for key in resource:
            if key=='fallbackAnimDataBuffer':resource[key]={'BufferId':'0','Flags':0,'Bytes':''}
            elif key.startswith('fallback'):resource[key]=[] if isinstance(resource[key],list) else 0
        document['Header']['ArchiveFileName']=f'panam_happy_ending\\animations\\phe_holdhands_{name}.anims'
        templates=out/'templates';templates.mkdir(exist_ok=True)
        (templates/f'phe_holdhands_{name}.anims.json').write_text(json.dumps(document))
    print(f'Authored hand-holding pair: {len(female)} poses each, {DURATION:g}s, male player rig {len(target.joints)} joints.')

if __name__=='__main__':
    import sys
    build(sys.argv[1])
