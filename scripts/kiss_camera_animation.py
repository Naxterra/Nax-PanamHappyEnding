"""Re-aim the native male kiss camera without changing either actor's body performance.

The aim point is Panam's native reference lip-bone midpoint, carried by her animated
Head transform. This is an offline framing correction, not proof of facial contact
or full engine camera evaluation.
"""
import copy
import importlib.util
import json
from pathlib import Path
import sys

sys.path.insert(0,str(Path(__file__).resolve().parent))
import handholding_animation as H

CLIP='phe_kiss_player'
NATIVE_V='synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_man_player_1'
NATIVE_P='synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_female_average'
DURATION=13.8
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

def weight(time):
    return H.smooth(min(1,max(0,(time-2.8)/.8)))*H.smooth(min(1,max(0,(6.4-time)/.7)))

def correct_camera(model,local,mouth,amount):
    if amount<=0:return
    world=model.world(local);camera,q=world[model.names['Torso_fppCamera_Aim_JNT']]
    forward=H.rotate(q,(0,0,-1));toward=H.unit(H.sub(mouth,camera))
    corrected=H.qmul(H.between(forward,toward),q)
    rotation=H.slerp(q,corrected,amount)
    target=H.add(camera,H.rotate(rotation,(0,0,-1)))
    rest=model.rest[model.names['Torso_fppCamera_Aim_JNT']][1]
    model.set_world(local,'Torso_fppCamera_Control_GRP',position=camera,rotation=H.qmul(rotation,H.qinv(rest)))
    model.set_world(local,'Torso_fppCamera_Aim_JNT',position=camera,rotation=rotation)
    model.set_world(local,'Torso_fppCamera_Target_JNT',position=target)
    model.set_world(local,'Torso_fppCamera_Up_GRP',position=H.add(target,H.scale(H.rotate(rotation,(0,1,0)),.2)))

def build(workspace):
    root=Path(workspace);inputs=root/'research/kiss-camera';out=root/'panam-happy-ending/_build/kiss-camera'
    v=H.Gltf(inputs/'player.glb');p=H.Gltf(inputs/'panam.glb')
    roots={n:json.loads((inputs/f'{n}-motion.json').read_text(encoding='utf-8-sig')) for n in ('player','panam')}
    anchor=mouth_anchor(inputs/'head.rig.json');frame=player_frame(root);frames=[]
    for i in range(round(DURATION*H.FPS)+1):
        time=i/H.FPS
        local=H.native_pose(v,roots['player'],NATIVE_V,time)
        panam=p.world(H.native_pose(p,roots['panam'],NATIVE_P,time))
        mouth=H.in_frame(panam[p.names['Head']],anchor)
        mouth=H.rotate(H.qinv(frame[1]),H.sub(mouth,frame[0]))
        correct_camera(v,local,mouth,weight(time));frames.append(local)
    extras=next(a['extras'] for a in v.doc['animations'] if a['name']==NATIVE_V)
    H.write_animation(v,frames,CLIP,out/f'raw/{CLIP}.anims.glb',animation_extras=extras)
    H.write_animation(v,frames,CLIP,out/f'pose/{CLIP}.anims.glb','Unknown',True,extras)
    doc=json.loads((inputs/'player.anims.json').read_text(encoding='utf-8-sig'))
    data=doc['Data']['RootChunk'];data['animations']=[];data['animationDataChunks']=[]
    for key in data:
        if key=='fallbackAnimDataBuffer':data[key]={'BufferId':'0','Flags':0,'Bytes':''}
        elif key.startswith('fallback'):data[key]=[] if isinstance(data[key],list) else 0
    doc['Header']['ArchiveFileName']=r'panam_happy_ending\animations\phe_kiss_player.anims'
    (out/'templates').mkdir(parents=True,exist_ok=True)
    (out/f'templates/{CLIP}.anims.json').write_text(json.dumps(doc))
    print(f'Authored kiss camera: {len(frames)} samples; native body/root/float tracks retained.')

if __name__=='__main__':build(sys.argv[1])
