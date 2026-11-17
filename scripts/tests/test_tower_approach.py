"""Execute the bounded native-path/body admission code with explicit results.

These are geometry-contract regressions, not a claim about a live camp mesh.
"""
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_shared_job_reactions import run
import test_tower_arrival_geometry as geometry
from redscript_guards import evaluate, function_body

Vec, actor, returned = geometry.Vec, geometry.actor, geometry.returned


ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHETowerArrival.reds').read_text(encoding='utf-8-sig')


class Vectors:
    def __new__(cls, *args): return Vec(*args[:3])
    Length = staticmethod(lambda v:v.length())
    Distance = staticmethod(lambda a,b:(a-b).length())
    Normalize = staticmethod(lambda v:v / v.length())


class TowerApproachTests(unittest.TestCase):
    def context(self):
        player = actor(1, Vec(6, 0, 0))
        resident = actor(91, Vec(0, 0, 2))
        player.GetGame = lambda:'game'
        flags = NS(navigation=True, path=True, spatial=True, blocked='', length=7.0,
                   points=[Vec(0,0,2.1), Vec(1,0,2), Vec(3,0,1), Vec(6,0,.1)])
        calls = []
        path = NS(CalculateLength=lambda:flags.length)

        def overlap(dimensions, center, angle, group, trace):
            calls.append((dimensions, center, angle, group))
            return group == flags.blocked

        def calculate(start, end, tolerance, npc):
            self.assertIs(npc, resident)
            self.assertEqual((start, end, tolerance),
                             (resident.GetWorldPosition(), player.GetWorldPosition(), .4))
            path.path = flags.points
            return path if flags.path else None

        spatial = NS(Overlap=overlap)
        navigation = NS(CalculatePathForCharacter=calculate)
        bindings = dict(player=player, actor=resident, Vector4=Vectors, AbsF=abs,
                        Quaternion=NS(ToEulerAngles=lambda v:v, BuildFromDirectionVector=lambda v:v),
                        GameInstance=NS(GetAINavigationSystem=lambda g:navigation if flags.navigation else None,
                                        GetSpatialQueriesSystem=lambda g:spatial if flags.spatial else None),
                        ArraySize=len)
        bindings['PHETowerArrival'] = NS(ApproachLegIsClear=lambda game,start,end:
            run(SOURCE, 'ApproachLegIsClear', None, dict(bindings, game=game, legStart=start, legEnd=end)))
        return player,resident,flags,calls,bindings

    def execute(self, bindings): return run(SOURCE, 'ApproachIsClear', None, bindings)

    def test_owner_native_path_can_connect_floors_with_a_separate_vehicle_corridor(self):
        player,resident,flags,calls,bindings = self.context()
        self.assertTrue(self.execute(bindings))
        self.assertGreater(len(calls), 10)
        self.assertEqual([c[3] for c in calls], ['Vehicle'] * len(calls))
        for dimensions,center,angle,group in calls:
            self.assertEqual((dimensions.X, dimensions.Z), (.45,.9))
            self.assertLessEqual(dimensions.Y, .7)
        centers=[c[1] for c in calls]
        for a,b in zip(centers,centers[1:]):
            self.assertLessEqual((a-b).length(), .51)
            self.assertLessEqual(abs(a.Z-b.Z), .21)

    def test_unknown_navigation_or_disconnected_path_fails_closed(self):
        changes = [dict(navigation=False), dict(path=False), dict(points=[]),
                   dict(points=[Vec()]*129), dict(length=0), dict(length=24.01),
                   dict(points=[Vec(0,0,2.601), Vec(6,0,.1)]),
                   dict(points=[Vec(0,0,2.1), Vec(6,0,.601)]),
                   dict(points=[Vec(0,0,2.1),Vec(1000,0,2),Vec(6,0,.1)],length=1),
                   dict(spatial=False)]
        for change in changes:
            with self.subTest(change=change):
                player,resident,flags,calls,bindings = self.context()
                for key,value in change.items():setattr(flags,key,value)
                self.assertFalse(self.execute(bindings))

    def test_valid_native_path_is_not_vetoed_by_a_player_box_in_the_idle_workspot(self):
        for group,expected in [('Static',True),('Vehicle',False)]:
            player,resident,flags,calls,bindings = self.context()
            flags.blocked=group
            self.assertEqual(self.execute(bindings),expected)
            self.assertTrue(all(call[3]=='Vehicle' for call in calls))

    def test_native_walk_permission_cannot_bypass_final_paired_static_clearance(self):
        queried=[]
        def overlap(dimensions,center,angle,group,trace):
            queried.append(group)
            return group=='Static'
        body=function_body(SOURCE.split('public class PHETowerArrivalGate',1)[1],'ClearBodyBox')
        self.assertFalse(evaluate(returned(body),bindings=dict(
            spatial=NS(Overlap=overlap),dimensions=Vec(),center=Vec(),angle=0,trace=None)))
        self.assertEqual(queried,['Static'])
        # Execute the final kiss rejection branch with the resulting failed
        # paired-box proof, even though the native walking route was valid.
        geometry.TowerArrivalGeometryTests.setUpClass()
        fixture=geometry.TowerArrivalGeometryTests()
        flags,receiver,bindings=fixture.geometry_context(pair=False)
        final=function_body(fixture.gate,'KissSpaceIsClear')
        self.assertFalse(evaluate(returned(final),receiver,bindings))

    def test_exact_actor_and_attached_reference_are_required(self):
        for invalid in ('missing_actor','missing_player','detached'):
            player,resident,flags,calls,bindings = self.context()
            if invalid=='missing_actor':bindings['actor']=None
            elif invalid=='missing_player':bindings['player']=None
            else:resident.IsAttached=lambda:False
            self.assertFalse(self.execute(bindings))
            self.assertEqual(calls,[])

    def test_short_vertical_connectors_and_long_leg_budgets_are_bounded(self):
        player,resident,flags,calls,bindings = self.context()
        leg=bindings['PHETowerArrival'].ApproachLegIsClear
        self.assertTrue(leg('game',Vec(),Vec(0,0,.4)))
        self.assertEqual(len(calls),2)
        self.assertEqual(calls[0][0].X,.45)
        calls.clear()
        self.assertFalse(leg('game',Vec(),Vec(65,0,0)))
        self.assertEqual(calls,[])


if __name__ == '__main__':
    unittest.main()
