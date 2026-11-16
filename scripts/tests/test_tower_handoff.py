"""Check actual Tower ownership predicates and source ordering without the game.

The bounded evaluator checks scalar guards with explicit native-API stubs. It
does not emulate scene acquisition, community workspots, streaming or AI return.
The separate Tower resource tests inspect the fresh built/read-back scene.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import evaluate, function_body, guards_for

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'


def load(name):
    return (SCRIPTS / name).read_text(encoding='utf-8-sig')


def last_return(body):
    return re.findall(r'\breturn\s+([^;]+);', body)[-1]


class TowerHandoffTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.partner = load('PHEPartner.reds')
        cls.provider = load('PHEStandaloneCompanion.reds')
        cls.arrival = load('PHETowerArrival.reds').split('public class PHETowerArrivalGate', 1)[1]

    def test_native_lookup_rejects_missing_and_ambiguous_entries(self):
        body = function_body(self.partner, 'NativeCampPanam')
        self.assertIn('ArrayPush(names, n"panam");', body)
        self.assertIn('CreateEntityReference("#panam", names)', body)
        self.assertIn('GetFixedEntityIdsFromEntityReference(reference, game, ids);', body)
        guard = guards_for(body, 'return null;')[0][0]
        for count, rejected in ((0, True), (1, False), (2, True)):
            self.assertEqual(evaluate(guard, bindings={'ids':list(range(count)), 'ArraySize':len}), rejected)
        self.assertLess(body.index(guard), body.index('FindEntityByID'))

    def test_exact_actor_must_be_attached_and_the_expected_record(self):
        body = function_body(self.partner, 'NativeCampPanam')
        guard = guards_for(body, 'return null;')[1][0]
        # TweakDBID equality is represented by explicit scalar record IDs here.
        guard = guard.replace('t"Character.Panam"', '"Character.Panam"')
        for present, attached, record, rejected in (
            (False, True, 'Character.Panam', True),
            (True, False, 'Character.Panam', True),
            (True, True, 'Character.Other', True),
            (True, True, 'Character.Panam', False),
        ):
            actor = NS(IsAttached=lambda:attached, GetRecordID=lambda:record) if present else None
            self.assertEqual(evaluate(guard, bindings={'actor':actor}), rejected)
        for forbidden in ('NearbyPanams', 'GetNPCsAroundObject', 'AssignTag',
                          'CreateEntity(', 'SetCurrentRole', 'StopCommands', 'Teleport'):
            self.assertNotIn(forbidden, body)

    def test_native_reunion_allows_idle_scene_but_defers_dialogue_and_unsafe_actor_states(self):
        body = function_body(self.partner, 'NativeCampReunionReady')
        for changed in (None, 'missing', 'dead', 'defeated', 'combat', 'mounted', 'dialogue', 'idle_scene'):
            flags = {name:name == changed for name in ('dead', 'defeated', 'combat', 'mounted', 'dialogue')}
            flags['scene'] = changed in ('dialogue', 'idle_scene')
            actor = None if changed == 'missing' else NS(IsDead=lambda:flags['dead'], GetEntityID=lambda:91)
            bindings = {
                'actor':actor, 'game':'game',
                'ScriptedPuppet':NS(IsDefeated=lambda value:flags['defeated']),
                'NPCPuppet':NS(IsInCombat=lambda value:flags['combat']),
                'GetMountedVehicle':lambda value:object() if flags['mounted'] else None,
                'GameInstance':NS(GetSceneSystem=lambda game:NS(GetScriptInterface=lambda:NS(
                    IsEntityInScene=lambda value:flags['scene'], IsEntityInDialogue=lambda value:flags['dialogue']))),
            }
            with self.subTest(state=changed):
                self.assertEqual(evaluate(last_return(body), bindings=bindings), changed in (None, 'idle_scene'))
        self.assertNotIn('StopCommands', body)
        self.assertNotIn('SetCurrentRole', body)
        self.assertNotIn('StopInDevice', body)

    def test_arrival_records_handoff_only_after_exact_native_and_owned_release_guards(self):
        body = function_body(self.arrival, 'Check')
        arrived = 'quests.SetFact(n"phe_tower_reunion_arrived", 1);'
        pending = 'quests.SetFact(n"phe_tower_native_actor_handoff", 1);'
        for guard in ('!PHEStandaloneCompanion.Get(game).NativeStoryActorReleased()',
                      '!PHEPartner.NativeCampReunionReady(game)'):
            start = body.index(guard)
            self.assertLess(start, body.index(pending))
            self.assertIn('return;', body[start:body.index(pending)])
        self.assertLess(body.index('if this.m_closeTicks < 3 { return; }'), body.index(pending))
        self.assertLess(body.index(pending), body.index(arrived))

    def test_only_an_already_entered_incomplete_reunion_gets_a_legacy_handoff_receipt(self):
        body = function_body(self.partner, 'PreservePendingTowerHandoff')
        statement = 'q.SetFact(n"phe_tower_native_actor_handoff", 1);'
        guard = guards_for(body, statement)[0][0]
        for started, arrived, done, handoff, expected in (
            (1, 1, 0, 0, True), (0, 1, 0, 0, False), (1, 0, 0, 0, False),
            (1, 1, 1, 0, False), (1, 1, 0, 1, False), (0, 0, 0, 0, False),
        ):
            facts = {'phe_tower_reunion_started':started, 'phe_tower_reunion_arrived':arrived,
                     'phe_tower_reunion_scene_done':done, 'phe_tower_native_actor_handoff':handoff}
            self.assertEqual(evaluate(guard, bindings={'q':NS(GetFact=lambda key:facts[key])}), expected)
        self.assertEqual(re.findall(r'q\.SetFact\(n"([^"]+)"', body), ['phe_tower_native_actor_handoff'])
        for forbidden in ('NativeCampPanam(', 'FindEntityByID', 'CreateEntity(',
                          'SetCurrentRole', 'StopCommands', 'EnableEntity(', 'DisableEntity('):
            self.assertNotIn(forbidden, body, 'migration changed or inferred active scene ownership')

    def test_pending_save_migration_precedes_listener_and_arrival_short_circuits(self):
        restore = function_body(self.provider, 'OnRestored')
        self.assertLess(restore.index('PHEPartner.PreservePendingTowerHandoff(this.GetGameInstance());'),
                        restore.index('this.EnsureListener();'))
        arrival = function_body(self.arrival, 'Check')
        migration = arrival.index('PHEPartner.PreservePendingTowerHandoff(game);')
        self.assertLess(migration, arrival.index('!PHEConfig.Get(game).towerArrival'))
        self.assertLess(migration, arrival.index('quests.GetFact(n"phe_tower_reunion_arrived") > 0'))

    def return_context(self, *, pending=1, done=1, player_present=True,
                       camp_distance=0.0, resident_distance=38.0, visible=False, resident_present=True):
        facts = {'phe_tower_native_actor_handoff':pending, 'phe_tower_reunion_scene_done':done}
        player = NS(GetWorldPosition=lambda:0.0) if player_present else None
        resident = NS(GetWorldPosition=lambda:resident_distance) if resident_present else None
        bindings = {
            'q':NS(GetFact=lambda name:facts.get(name, 0)), 'player':player, 'resident':resident,
            'Vector4':NS(Distance=lambda a,b:abs(a-b)),
            'PHETowerArrival':NS(MarkerPosition=lambda:camp_distance),
            'GameInstance':NS(GetCameraSystem=lambda game:NS(IsInCameraFrustum=lambda *args:visible)),
            'game':'game',
        }
        return bindings

    def test_return_defers_inside_camp_and_while_the_native_resident_is_visible(self):
        body = function_body(self.provider, 'NativeCampReturnBlocked')
        paths = guards_for(body, 'return false;')
        identity_guard = paths[0][0]
        missing_guard = guards_for(body, 'return true;')[0][0]
        camp_guard = guards_for(body, 'return true;')[1][0]
        def blocked(**changes):
            bindings = self.return_context(**changes)
            if evaluate(identity_guard, bindings=bindings):
                return False
            if evaluate(missing_guard, bindings=bindings):
                return True
            if evaluate(camp_guard, bindings=bindings):
                return True
            return evaluate(last_return(body), bindings=bindings)
        for changes, expected in (
            ({}, True), ({'pending':0}, False), ({'done':0}, False),
            ({'player_present':False}, True),
            ({'camp_distance':101.0, 'resident_distance':80.0}, True),
            ({'camp_distance':101.0, 'resident_distance':81.0, 'visible':True}, True),
            ({'camp_distance':101.0, 'resident_distance':81.0}, False),
            ({'camp_distance':101.0, 'resident_present':False}, False),
        ):
            with self.subTest(changes=changes):
                self.assertEqual(blocked(**changes), expected)
        # Every existing story suspension/borrow guard shares this predicate.
        self.assertIn('this.NativeCampReturnBlocked(GetPlayer(this.GetGameInstance()))',
                      function_body(self.provider, 'StoryPending'))
        self.assertNotIn('SetFact', body, 'a read-only eligibility query mutated the handoff')

    def test_return_retirement_requires_free_gameplay_and_preserves_completed_receipts(self):
        body = function_body(self.provider, 'FinishNativeCampReturn')
        statement = 'q.SetFact(n"phe_tower_native_actor_handoff", 0);'
        guard = guards_for(body, statement)[0][0]
        for pending, done, scene, free, blocked, expected in (
            (1, 1, False, True, False, True), (0, 1, False, True, False, False),
            (1, 0, False, True, False, False), (1, 1, True, True, False, False),
            (1, 1, False, False, False, False), (1, 1, False, True, True, False),
        ):
            facts = {'phe_tower_native_actor_handoff':pending, 'phe_tower_reunion_scene_done':done}
            receiver = NS(ScenePending=lambda:scene, Free=lambda player:free,
                          NativeCampReturnBlocked=lambda player:blocked)
            self.assertEqual(evaluate(guard, receiver, {'q':NS(GetFact=lambda key:facts[key]),
                                                       'player':object()}), expected)
        self.assertEqual(re.findall(r'q\.SetFact\(n"([^"]+)"', body), ['phe_tower_native_actor_handoff'])
        tick = function_body(self.provider, 'Tick')
        self.assertLess(tick.index('this.FinishNativeCampReturn(player);'), tick.index('this.ProcessSuspension(player)'))
        for name in ('NativeCampReturnBlocked', 'FinishNativeCampReturn'):
            section = function_body(self.provider, name)
            for forbidden in ('m_waitPosition =', 'm_waitOrientation =', 'EnableEntity(',
                              'CreateEntity(', 'SetCurrentRole(', 'phe_tower_catchup_done",'):
                self.assertNotIn(forbidden, section)
        activities = load('PHEActivities.reds')
        self.assertIn('private persistent let m_towerPending: Bool;', activities)


if __name__ == '__main__':
    unittest.main()
