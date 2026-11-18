"""Author the native male kiss cameras without changing either actor's body performance.

The aim point is derived from Panam's native reference lip-bone midpoint carried
by her animated Head transform. These are offline framing corrections.
"""
import copy
import importlib.util
import json
from pathlib import Path
import sys

sys.path.insert(0,str(Path(__file__).resolve().parent))
import handholding_animation as H

CLIP='phe_kiss_player'
TOWER_CLIP='phe_tower_kiss_player'
NATIVE_V='synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_man_player_1'
NATIVE_P='synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_female_average'
DURATION=13.8
MIN_LIP_DISTANCE=.20
CAMERA_NODES=('Torso_fppCamera_Control_GRP','Torso_fppCamera_Aim_JNT',
              'Torso_fppCamera_Target_JNT','Torso_fppCamera_Up_GRP')
LIPS=('l_J_mug_lip_up_0_JNT','r_J_mug_lip_up_0_JNT',
      'l_J_mug_lip_dn_0_JNT','r_J_mug_lip_dn_0_JNT')

def mouth_anchor(path):
    rig=json.loads(Path(path).read_text(encoding='utf-8-sig'))['Data']['RootChunk']
    names=[n['$value'] for n in rig['boneNames']];world={}
    for i,t in enumerate(rig['boneTransforms']):
        p=t['Translation'];q=t['Rotation']
        p=(p['X'],p['Z'],-p['Y']);q=(q['i'],q['k'],-q['j'],q['r'])
        parent=rig['boneParentIndexes'][i]
        if parent>=0:
            p=H.in_frame(world[parent],p);q=H.qmul(world[parent][1],q)
        world[i]=p,q
    center=H.scale(tuple(sum(world[names.index(n)][0][i] for n in LIPS) for i in range(3)),.25)
    head=world[names.index('Head')]
    return H.rotate(H.qinv(head[1]),H.sub(center,head[0]))

def player_frame(workspace):
    path=Path(__file__).with_name('prepare-affection-scene.py')
    spec=importlib.util.spec_from_file_location('affection',path)
    b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)
    scene=b.load(str(Path(workspace)/'research/scenes/sq027_09_new_camp_wakeup.scene.json'))['Data']['RootChunk']
    event=b.find_event(b.find_section(scene,600),'scnPlaySkAnimEvent',performer=2049,clip=NATIVE_V)
    p,q=b.pose_of(event)
    return (p[0],p[2],-p[1]),(q[0],q[2],-q[1],q[3])

# Panam's kiss event in the scene ends at 5.8 s (prepare-affection-scene.py cuts it at
# 5800 ms), so her native full-body lip reference is only valid until then.
CONTACT_IN=(2.8,3.6)
CONTACT_END=5.8
HORIZON_OUT=(5.8,6.4)
TOWER_CONTACT_IN=(2.45,3.5)
TOWER_RELEASE=(5.8,6.75)
# Right, up and back in Panam's paired frame. The lens skirts both heads and
# stays within the Tower placement check's 55 cm lateral volume.
TOWER_LENS_FROM_LIPS=(.37,.11,-.12)
TOWER_AIM_FROM_LIPS=(0,-.04,0)

def _rise(time,start,end):
    return H.smooth(min(1,max(0,(time-start)/(end-start))))

def _fall(time,start,end):
    return H.smooth(min(1,max(0,(end-time)/(end-start))))

def contact_weight(time):
    """Keep lip aim through the performed kiss; stop reading lips at its cut."""
    return 0 if time>=CONTACT_END else _rise(time,*CONTACT_IN)

def horizon_weight(time):
    """Levelling of the viewing horizon, held through the release until 6.4 s."""
    return _rise(time,*CONTACT_IN)*_fall(time,*HORIZON_OUT)

def clearance_weight(time):
    """Lip clearance while her kiss event plays: it rises with contact and stays full
    until 5.8 s, because the native lens is still within 20 cm of her lips then."""
    if time>=CONTACT_END:return 0
    return _rise(time,*CONTACT_IN)

def hold_weight(time):
    """Ease the last lens and aim corrections in the native camera frame after the
    cut, without following a reference pose that Panam no longer performs."""
    if time<CONTACT_END:return 0
    return _fall(time,*HORIZON_OUT)

def weight(time):
    """Any camera correction at all. Outside it the native camera is kept exactly."""
    return max(contact_weight(time),horizon_weight(time),clearance_weight(time),hold_weight(time))

def correct_camera(model,local,mouth,contact,horizon,clearance=0,held=None):
    """Return lens and aim corrections in the native camera frame. After the cut,
    both ease from the last performed sample rather than using stale reference lips."""
    use_mouth=mouth is not None and contact>0
    if not use_mouth and horizon<=0 and (held is None or clearance<=0):return None
    world=model.world(local);camera,q=world[model.names['Torso_fppCamera_Aim_JNT']]
    offset=(0,0,0)
    if use_mouth:
        delta=H.sub(mouth,camera);distance=H.length(delta);toward=H.unit(delta)
        # A smooth positive-part keeps the lens clear of the reference face without
        # introducing a velocity kink when the native camera crosses the limit.
        needed=MIN_LIP_DISTANCE-distance;band=.02
        retract=0 if needed<=-band else needed if needed>=band else (needed+band)**2/(4*band)
        offset=H.scale(toward,-retract*clearance)
    elif held is not None and clearance>0:
        offset=H.scale(H.rotate(q,held[0]),clearance)
    camera=H.add(camera,offset)
    aimed=q
    if use_mouth:
        # Turn the native forward toward the lips by the shortest rotation, blended by contact.
        forward=H.rotate(q,(0,0,-1))
        aimed=H.slerp(q,H.qmul(H.between(forward,H.unit(H.sub(mouth,camera))),q),contact)
    elif held is not None and clearance>0:
        aimed=H.qmul(q,H.slerp(H.IDENTITY,held[1],clearance))
    # V still performs the native head tilt. Only the viewing horizon is levelled, about
    # the current forward axis, so the levelling never changes where the camera looks.
    # It is held until 6.4 s, so the native 30-degree tilt does not return for a moment
    # after the lips stop guiding the aim.
    level=H.look_rotation(H.rotate(aimed,(0,0,-1)))
    rotation=H.slerp(aimed,level,horizon)
    place_camera(model,local,camera,rotation)
    return H.rotate(H.qinv(q),offset),H.qmul(H.qinv(q),aimed)


def place_camera(model,local,camera,rotation):
    target=H.add(camera,H.rotate(rotation,(0,0,-1)))
    rest=model.rest[model.names['Torso_fppCamera_Aim_JNT']][1]
    model.set_world(local,'Torso_fppCamera_Control_GRP',position=camera,rotation=H.qmul(rotation,H.qinv(rest)))
    model.set_world(local,'Torso_fppCamera_Aim_JNT',position=camera,rotation=rotation)
    model.set_world(local,'Torso_fppCamera_Target_JNT',position=target)
    model.set_world(local,'Torso_fppCamera_Up_GRP',position=H.add(target,H.scale(H.rotate(rotation,(0,1,0)),.2)))


def tower_weight(time):
    return _rise(time,*TOWER_CONTACT_IN)*_fall(time,*TOWER_RELEASE)


def tower_camera(model,local,mouth,frame,weight):
    native_lens,native_rotation=model.world(local)[model.names['Torso_fppCamera_Aim_JNT']]
    inverse=H.qinv(frame[1])

    def player_space(point):
        return H.rotate(inverse,H.sub(point,frame[0]))

    profile=player_space(H.add(mouth,TOWER_LENS_FROM_LIPS))
    contact=player_space(H.add(mouth,TOWER_AIM_FROM_LIPS))
    lens=H.lerp(native_lens,profile,weight)
    # Derive the upright rotation in the paired frame, before returning to V's track.
    aim=H.look_rotation(H.rotate(frame[1],H.unit(H.sub(contact,lens))))
    rotation=H.slerp(native_rotation,H.qmul(inverse,aim),weight)
    place_camera(model,local,lens,rotation)

def build(workspace):
    root=Path(workspace);inputs=root/'research/kiss-camera';out=root/'panam-happy-ending/_build/kiss-camera'
    v=H.Gltf(inputs/'player.glb');p=H.Gltf(inputs/'panam.glb')
    roots={n:json.loads((inputs/f'{n}-motion.json').read_text(encoding='utf-8-sig')) for n in ('player','panam')}
    anchor=mouth_anchor(inputs/'head.rig.json');frame=player_frame(root)
    frames=[];tower_frames=[];held=None
    for i in range(round(DURATION*H.FPS)+1):
        time=i/H.FPS
        local=H.native_pose(v,roots['player'],NATIVE_V,time)
        tower_local=local.copy()
        contact=contact_weight(time);profile=tower_weight(time)
        if contact>0 or profile>0:
            panam=p.world(H.native_pose(p,roots['panam'],NATIVE_P,time))
            mouth=H.in_frame(panam[p.names['Head']],anchor)
        if profile>0:
            tower_camera(v,tower_local,mouth,frame,profile)
        if contact>0:
            local_mouth=H.rotate(H.qinv(frame[1]),H.sub(mouth,frame[0]))
            applied=correct_camera(v,local,local_mouth,contact,horizon_weight(time),clearance_weight(time))
            # Retain the final performed lip aim and full clearance, then release
            # both after the cut without evaluating Panam's unused native frames.
            if applied is not None:held=applied
        else:
            correct_camera(v,local,None,0,horizon_weight(time),hold_weight(time),held)
        frames.append(local)
        tower_frames.append(tower_local)
    extras=next(a['extras'] for a in v.doc['animations'] if a['name']==NATIVE_V)
    doc=json.loads((inputs/'player.anims.json').read_text(encoding='utf-8-sig'))
    data=doc['Data']['RootChunk'];data['animations']=[];data['animationDataChunks']=[]
    for key in data:
        if key=='fallbackAnimDataBuffer':data[key]={'BufferId':'0','Flags':0,'Bytes':''}
        elif key.startswith('fallback'):data[key]=[] if isinstance(data[key],list) else 0
    (out/'templates').mkdir(parents=True,exist_ok=True)
    for name,poses in ((CLIP,frames),(TOWER_CLIP,tower_frames)):
        H.write_animation(v,poses,name,out/f'raw/{name}.anims.glb',animation_extras=extras)
        H.write_animation(v,poses,name,out/f'pose/{name}.anims.glb','Unknown',True,extras)
        doc['Header']['ArchiveFileName']=f'panam_happy_ending\\animations\\{name}.anims'
        (out/f'templates/{name}.anims.json').write_text(json.dumps(doc))
        print(f'Authored {name}: {len(poses)} samples, with native body, root and float tracks.')


if __name__=='__main__':build(sys.argv[1])
