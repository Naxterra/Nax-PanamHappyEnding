"""Exercise provider guards and mutation order without claiming native AI tests.

These checks read the actual Redscript expressions. They cover rejected
identities, native ownership, restored wait deadlines and departure safety;
they do not emulate Codeware persistence, navigation or rendered gameplay.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import (binding_expression, evaluate, function_body,
                              guards_for)

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEStandaloneCompanion.reds'


def returned(body):
    return re.findall(r'\breturn\s+([^;]+);', body)[-1]


def guard(body, text):
    found = [condition for path in guards_for(body, 'return;')
             for condition in path if text in condition]
    if len(found) != 1:
        raise AssertionError((text, found))
    return found[0]


class CompanionRecoveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SOURCE.read_text(encoding='utf-8-sig')

    def body(self, name):
        return function_body(self.source, name)

    def test_native_quest_ids_do_not_match_similar_or_custom_names(self):
        expression = returned(self.body('NativePanamQuest'))
        for name, expected in [('q114_01_nomad_initiation', True),
                               ('q114_03_attack_on_arasaka_tower', True),
                               ('q203_legend', True), ('sq027', False),
                               ('sq027_msg_panam_romance_extension', False),
                               ('q1140', False), ('phe_q203', False),
                               ('sq025c06_mean', False), ('q307', False)]:
            with self.subTest(name=name):
                self.assertEqual(evaluate(expression, bindings={
                    'id': name, 'StrBeginsWith': str.startswith,'q114Done':False,'q203Done':False}), expected)
        for name,done114,done203,expected in [('q114_new_camp',True,False,False),('q203_legend',False,True,False),
                                             ('q203_legend',True,False,True)]:
            self.assertEqual(evaluate(expression,bindings={'id':name,'StrBeginsWith':str.startswith,
                'q114Done':done114,'q203Done':done203}),expected)

    def test_native_story_state_is_read_only_and_completed_tower_releases(self):
        body = self.body('NativeEndingReason')
        conditions = re.findall(r'\bif\s+([^{}]+)\{\s*return', body)
        self.assertEqual(len(conditions), 9)
        for facts, known, expected in [({'q113_active': 1}, True, True),
                                       ({'q115_active': 1}, True, False),
                                       ({'q115_point_of_no_return': 1}, True, True),
                                       ({'q115_point_of_no_return':1,'q115_done':1},True,False),
                                       ({'q115_point_of_no_return':1,'q307_done':1},True,False),
                                       ({'q115_point_of_no_return':1,'q307_done':1,'q113_active':1},True,True),
                                       ({'q114_active':1},True,True),({'q114_active':1,'q114_done':1},True,False),
                                       ({'q116_active': 1}, True, True),
                                       ({'q201_active': 1}, True, True),
                                       ({'q202_active': 1}, True, True),
                                       ({'q203_active':1},True,True),({'q203_active':1,'q203_done':1},True,False),
                                       ({'q204_active': 1}, True, True),
                                       ({'q113_active':0,'q113_done':1,'q115_done':1,'q201_done':1,'q202_done':1,'q204_done':1},True,False),
                                       ({'q307_point_of_no_return': 1}, True, True),
                                       ({'q307_point_of_no_return': 1, 'q307_done': 1}, True, False),
                                       ({}, True, False)]:
            receiver = NS(m_storyJournalKnown=known)
            bindings = {'q': NS(GetFact=lambda name: facts.get(name, 0))}
            self.assertEqual(any(evaluate(c, receiver, bindings) for c in conditions), expected)
        self.assertNotIn('SetFact', body)
        self.assertNotIn('q116_done', re.sub(r'//[^\n]*', '', body))
        journal = self.body('RefreshStoryEligibility')
        self.assertIn('context.stateFilter.active = true;', journal)
        self.assertIn('journal.GetEntryState(quest), gameJournalEntryState.Active', journal)
        self.assertNotIn('GetDistanceToNearestMappin', journal)
        self.assertNotIn('GetQuestMappinPositions', journal)

    def test_completed_romance_and_message_extensions_never_gate_the_companion(self):
        expression=returned(self.body('NativeRomanceQuest'))
        for identity,expected in [('sq027_01_basilisk_convoy',True),('sq027_02_raffen_shiv_attack',True),
                                  ('sq027',False),('sq027_msg_panam_romance_extension',False),
                                  ('sq027_01_basilisk_convoy_extra',False)]:
            self.assertEqual(evaluate(expression,bindings={'id':identity}),expected)
        body=self.body('RefreshStoryEligibility')
        condition=next(c for path in guards_for(body,'this.m_storyJournalReason = "native Panam/ending quest " + quest.GetId();')
                       for c in path if 'NativeRomanceQuest' in c)
        api=NS(NativePanamQuest=lambda id,*completed:False,NativeRomanceQuest=lambda id:id=='sq027_02_raffen_shiv_attack')
        for done,identity,blocked in [(0,'sq027_02_raffen_shiv_attack',True),
                                      (1,'sq027_02_raffen_shiv_attack',False),
                                      (0,'sq027_msg_panam_romance_extension',False)]:
            q=NS(GetFact=lambda name:done)
            quest=NS(GetId=lambda:identity)
            journal=NS(GetEntryState=lambda entry:'active')
            self.assertEqual(evaluate(condition,bindings={'q':q,'quest':quest,'journal':journal,
                'PHEStandaloneCompanion':api,'gameJournalEntryState':NS(Active='active')}),blocked)

    def test_story_reason_prioritizes_native_endings_and_fails_closed_before_journal_ready(self):
        body=self.body('NativeStoryReason')
        conditions=re.findall(r'\bif\s+([^{}]+)\{\s*return',body)
        self.assertEqual(len(conditions),2)
        self.assertLess(body.index('this.NativeEndingReason()'),body.index('!this.m_storyJournalKnown'))
        for reason,known,ending,unready in [('native ending',False,True,True),('native ending',True,True,False),
                                          ('',False,False,True),('',True,False,False)]:
            receiver=NS(m_storyJournalKnown=known)
            bindings={'ending':reason,'StrLen':len}
            self.assertEqual(evaluate(conditions[0],receiver,bindings),ending)
            self.assertEqual(evaluate(conditions[1],receiver,bindings),unready)
        self.assertTrue(body.rstrip().endswith('return this.m_storyJournalReason;'))

    def test_wait_recovery_does_not_preempt_native_activity_yield(self):
        body = self.body('Tick')
        boundary = guard(body, 'this.m_waitRestoreFailed || this.m_waitRestorePending')
        self.assertLess(body.index('this.YieldToActivity(player, actor)'), body.index(boundary))
        self.assertLess(body.index('this.RecoverWaitingIntent(player, actor);'), body.index(boundary))
        self.assertLess(body.index(boundary), body.index('this.ApplyRole();'))
        self.assertLess(self.body('PollLoadingPlacement').index('this.RefreshStoryEligibility();'),
                        self.body('PollLoadingPlacement').index('this.TryRestoreWaiting(player);'))

    def recovery_context(self, **changes):
        flags = dict(id=101, original=True, borrowed=False, suspended=False,
                     yielded=False, scene=False, story=False, mounted=False,
                     workspot=False, combat=False, free=True, epoch=7,
                     action_epoch=7, actor_same=True, dead=False)
        flags.update(changes)
        actor = NS(GetEntityID=lambda: flags['id'], IsDead=lambda: flags['dead'])
        original = actor if flags['actor_same'] else object()
        state = NS(m_waitID=101, m_waitActionActor=original if flags['original'] else None,
                   m_waitActionEpoch=flags['action_epoch'], m_epoch=flags['epoch'],
                   m_borrowed=flags['borrowed'], m_suspended=flags['suspended'],
                   m_yielded=flags['yielded'], ScenePending=lambda: flags['scene'],
                   StoryPending=lambda: flags['story'], InScene=lambda a: flags['scene'],
                   MountBusy=lambda a: False, Free=lambda p: flags['free'],
                   GetGameInstance=lambda: 'game')
        bindings = dict(actor=actor, original=state.m_waitActionActor, player=object(),
                        GetMountedVehicle=lambda a: object() if flags['mounted'] else None,
                        ScriptedPuppet=NS(IsDefeated=lambda a: False),
                        NPCPuppet=NS(IsInCombat=lambda a: flags['combat']),
                        GameInstance=NS(GetWorkspotSystem=lambda g: NS(
                            IsActorInWorkspot=lambda a: flags['workspot'])))
        return state, bindings

    def test_failed_wait_follows_only_the_free_original_actor(self):
        body = self.body('RecoverWaitingIntent')
        rejection = guard(body, 'NotEquals(actor.GetEntityID(), this.m_waitID)')
        for changes, refused in [({}, False), ({'original': False}, False),
                                 ({'id': 202}, True), ({'actor_same': False}, True),
                                 ({'action_epoch': 6}, True), ({'borrowed': True}, True),
                                 ({'suspended': True}, True), ({'yielded': True}, True),
                                 ({'scene': True}, True), ({'story': True}, True),
                                 ({'mounted': True}, True), ({'workspot': True}, True),
                                 ({'combat': True}, True), ({'free': False}, True)]:
            with self.subTest(changes=changes):
                receiver, bindings = self.recovery_context(**changes)
                self.assertEqual(evaluate(rejection, receiver, bindings), refused)
        self.assertLess(body.index(rejection), body.index('this.CancelWaitRestore();'))
        self.assertLess(body.index('this.CancelWaitRestore();'), body.index('this.SetMode(1);'))
        self.assertNotIn('ActionTeleport', body)
        self.assertNotIn('SetWorldPosition', body)
        self.assertNotIn('CreateEntity', body)
        deadline = guard(body, 'this.Now() < this.m_waitRecoveryDeadline')
        for now, waiting in [(29.9, True), (30.0, False), (30.1, False)]:
            self.assertEqual(evaluate(deadline, NS(Now=lambda: now, m_waitRecoveryDeadline=30.0)), waiting)

    def test_lease_recovery_rejects_native_owner_tag_or_replaced_reference(self):
        body = self.body('Recover')
        rejection = guard(body, 'NotEquals(actor, original)')
        for original_same, scene, owner, tagged, workspot, expected in [
                (True, False, False, False, False, False),
                (False, False, False, False, False, True),
                (True, True, False, False, False, True),
                (True, False, True, False, False, True),
                (True, False, False, True, False, True),
                (True, False, False, False, True, True)]:
            actor = NS(GetEntityID=lambda: 101)
            receiver = NS(m_id=101, InScene=lambda a: scene, MountBusy=lambda a: False,
                          GetGameInstance=lambda: 'game')
            api = NS(Get=lambda g: NS(OwnsBorrowedEntity=lambda id: owner))
            bindings = dict(actor=actor, original=actor if original_same else object(),
                            entities=NS(IsTagged=lambda *a: tagged), PHEAffection=api,
                            PHEPartnerPresentation=api, GetMountedVehicle=lambda a: None,
                            GameInstance=NS(GetWorkspotSystem=lambda g: NS(
                                IsActorInWorkspot=lambda a: workspot)))
            self.assertEqual(evaluate(rejection, receiver, bindings), expected)
        self.assertLess(body.index(rejection), body.index('this.m_borrowed = false;'))

    def test_readiness_diagnostics_do_not_modify_any_state(self):
        for name in ('RecoveryStatus', 'UninstallReady', 'NativeStoryReason', 'NativeEndingReason', 'NativeEligibilityStatus'):
            body = self.body(name)
            self.assertNotRegex(body, r'\bthis\.\w+\s*=(?!=)')
            for mutation in ('SetFact(', 'DeleteEntity(', 'DisableEntity(',
                             'CancelCommand(', 'ApplyRole(', 'EnableEntity('):
                self.assertNotIn(mutation, body, name)
        uninstall = self.body('PrepareUninstall')
        self.assertIn('this.SetMode(3);', uninstall)
        self.assertIn('this.DeleteOwnedWhenFree();', uninstall)
        self.assertNotIn('DebugAbort(', uninstall)
        deletion = self.body('DeleteOwnedWhenFree')
        self.assertIn('GetTaggedIDs(n"phe_owned_companion")', deletion)
        self.assertLess(deletion.index('ArraySize(ids) != 1'), deletion.index('entities.DeleteEntity(ids[0])'))
        ready = self.body('UninstallReady')
        for fragment in ('entities.IsManaged(id)', 'entities.IsSpawning(id)',
                         'FindEntityByID', 'IsEntityInScene(id)'):
            self.assertIn(fragment, ready)

    def test_spawn_and_departure_keep_navigation_and_visibility_guards(self):
        spawn = self.body('Spawn')
        arrival = self.body('ArrivalPoint')
        departure = self.body('WalkOutForActivity')
        self.assertIn('spec.spawnInView = false;', spawn)
        self.assertIn('facing.Z = 0.0;', spawn)
        self.assertIn('this.BehindCamera(point.point)', arrival)
        self.assertIn('n"Static"', arrival)
        self.assertIn('n"Vehicle"', arrival)
        for fragment in ('CalculatePathForCharacter', 'path.CalculateLength() <= 24.0',
                         'this.BehindCamera(point.point)', 'this.RequestWalk(actor, point.point)'):
            self.assertIn(fragment, departure)
        move = self.body('RequestWalk')
        for fragment in ('move.ignoreNavigation = false;', 'move.ignoreInCombat = false;',
                         'move.movementType = moveMovementType.Walk;', '.SendCommand(move)'):
            self.assertIn(fragment, move)
        self.assertNotIn('Teleport', departure)
        self.assertNotIn('DisableEntity', departure)
        self.assertGreater(float(returned(self.body('ResidentRadius'))), 12.0)
        suspend = self.body('Suspend')
        self.assertLess(suspend.index('IsInCameraFrustum'), suspend.index('DisableEntity('))

    def test_command_acceptance_precedes_success_state(self):
        body = self.body('ApplyRole')
        for command in ('follow', 'hold'):
            rejection = f'if !actor.GetAIControllerComponent().SendCommand({command})'
            start = body.index(rejection)
            store = body.index(f'this.m_{command} = {command};')
            self.assertLess(start, store)
            self.assertIn('return;', body[start:store])
        self.assertGreater(body.index("Panam's native Follow command was accepted."),
                           body.index('this.m_follow = follow;'))
        boarding = self.body('TickVehicle')
        self.assertLess(boarding.index('!PHEConfig.Get(this.GetGameInstance()).vehicleBoarding'),
                        boarding.index('TryReserveSeatOrFirstAvailable'))


if __name__ == '__main__':
    unittest.main()
