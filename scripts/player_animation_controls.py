"""Evaluate the standing player graph's torso/control-space constraints for offline authoring.

The owning graph is extracted from the installed game, never shipped or patched. This covers
its default Maya body/control branch, not the complete animation graph or engine playback.
"""
import json
import math


class PlayerControls:
    def __init__(self,path,math):
        self.m=math;self.handles={}
        def collect(value):
            if isinstance(value,dict):
                if 'HandleId' in value:self.handles[value['HandleId']]=value['Data']
                for child in value.values():collect(child)
            elif isinstance(value,list):
                for child in value:collect(child)
        collect(json.loads(path.read_text(encoding='utf-8-sig')))
        self.nodes={i:self.handles[str(i)] for i in range(67,100)}
        # Fail on a changed graph rather than evaluating an unrelated numeric handle range.
        for i,name in ((99,'Torso_Hips_SpineTargetAim_GRP'),(78,'Hips'),(72,'Spine3'),(67,'arms_chest_space')):
            if self.name(self.nodes[i]['transformIndex'])!=name:raise ValueError('Player control graph layout changed')

    def resolve(self,value):
        if 'HandleId' in value:return value['Data']
        if 'HandleRefId' in value:return self.handles[value['HandleRefId']]
        return value

    @staticmethod
    def name(value):return value['name']['$value']

    @staticmethod
    def axis(value):return (value['X'],value['Z'],-value['Y'])

    def apply(self,model,local,first=99,last=67):
        h=self.m
        for index in range(first,last-1,-1):
            n=self.nodes[index];kind=n['$type'];name=self.name(n['transformIndex'])
            if name not in model.names:continue # camera_joint belongs to the camera rig.
            world=model.world(local)
            def channel(value):
                value=self.resolve(value)
                if 'channel' in value:return channel(value['channel'])
                return world[model.names[self.name(value['transformIndex'])]]
            def point(values):
                total=sum(self.resolve(v)['weight'] for v in values)
                result=(0,0,0)
                for value in values:
                    value=self.resolve(value);result=h.add(result,h.scale(channel(value)[0],value['weight']/total))
                return result
            if kind=='animAnimNode_FloatTrackDirectConnConstraint':
                node=model.names[name];p,q=local[node]
                if n['channel']=='PosY':
                    # This authored clip has chestSpineStretchFactor=1.
                    p=(p[0],p[1],-n['mulFactor'])
                elif n['channel']=='RotZ':
                    # All three authored up-offset tracks are zero; these controls have identity bind rotations.
                    q=h.IDENTITY
                else:raise ValueError('Unsupported player float constraint')
                local[node]=p,q
            elif kind=='animAnimNode_ParentConstraint':
                if n['useBoneReferencePoseAsDefaultOffset']:raise ValueError('Unexpected parent offset')
                p,q=channel(n['parentTransform']);model.set_world(local,name,position=p,rotation=q)
            elif kind=='animAnimNode_OrientConstraint':
                values=n['inputTransforms']
                if len(values)!=1:raise ValueError('Unexpected weighted player orientation')
                model.set_world(local,name,rotation=channel(values[0])[1])
            elif kind=='animAnimNode_PointConstraint':
                model.set_world(local,name,position=point(n['inputTransforms']))
            elif kind=='animAnimNode_AimConstraint':
                at=world[model.names[name]][0];forward=h.unit(h.sub(point(n['targetTransforms']),at))
                up=h.sub(channel(n['upTransform'])[0],at)
                up=h.unit(h.sub(up,h.scale(forward,h.dot(up,forward))))
                swing=h.between(self.axis(n['forwardAxisLS']),forward)
                current=h.rotate(swing,self.axis(n['upAxisLS']))
                current=h.unit(h.sub(current,h.scale(forward,h.dot(current,forward))))
                # The correction is a twist around the already aligned forward axis. A generic
                # opposite-vector fallback can choose a different axis and reverse the spine.
                angle=math.atan2(h.dot(forward,h.cross(current,up)),h.dot(current,up))
                twist=(*h.scale(forward,math.sin(angle/2)),math.cos(angle/2))
                model.set_world(local,name,rotation=h.qmul(twist,swing))
            else:raise ValueError('Unsupported player body constraint: '+kind)
        return local

    def hands(self,model,local):
        """Default graph's selected targets and two-bone arm solve, after body/space evaluation."""
        h=self.m
        for side in ('Left','Right'):
            w=model.world(local)
            target=w[model.names[f'arm_{side.lower()}_ik_offset']]
            pole=w[model.names[f'Torso_{side}Arm_PoleVector_JNT']][0]
            h.solve_arm(model,local,side,target[0],pole,target[1])
        return local
