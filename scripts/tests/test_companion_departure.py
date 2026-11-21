"""Execute bounded walk-out state branches and actual spawn-offset expressions.

Native navigation, movement acceptance, visibility and DES lifecycle remain
engine checks; the stubs deliberately do not claim the actor really walked.
"""
from pathlib import Path
import math
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import binding_expression, block_after, evaluate, function_body
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')


class V:
    def __init__(self, x=0, y=0, z=0, w=0): self.x, self.y, self.z, self.w = x, y, z, w
    def __add__(self, other): return V(self.x + other.x, self.y + other.y, self.z + other.z)
    def __sub__(self, other): return V(self.x - other.x, self.y - other.y, self.z - other.z)
    def __mul__(self, scalar): return V(self.x * scalar, self.y * scalar, self.z * scalar)
    @staticmethod
    def length(value): return math.sqrt(value.x ** 2 + value.y ** 2 + value.z ** 2)
    @staticmethod
    def distance(a, b): return V.length(a - b)
    @staticmethod
    def dot(a, b): return a.x * b.x + a.y * b.y + a.z * b.z
    @staticmethod
    def normalize(value): return value * (1 / V.length(value))


def snippet(body): return 'func ActualBranch() -> Void {' + body + '}'


class DepartureTests(unittest.TestCase):
    def setUp(self):
        self.now = 100.0
        self.logs, self.notices, self.cancelled = [], [], []
        self.receiver = NS(m_departRetryAt=0.0, m_departAttempts=0, m_departContextKnown=False,
                           m_departOrigin=V(), m_departForward=V(), m_yieldHinted=False,
                           m_departReason='', m_departLoggedReason='', m_departLogAt=0.0,
                           m_depart=None, m_departDeadline=0.0,
                           Now=lambda: self.now, GetGameInstance=lambda: 'game')
        self.bindings = dict(Vector4=NS(Distance=V.distance, Dot=V.dot),
                             PHEDeps=NS(Notify=lambda game, text: self.notices.append(text)),
                             PHELog=NS(Info=lambda game, category, text: self.logs.append(text)))
        self.receiver.YieldDiagnostic = lambda reason: run(SOURCE, 'YieldDiagnostic', self.receiver,
                                                          dict(self.bindings, reason=reason))

    def ready(self, position=None, forward=None):
        return run(SOURCE, 'WalkOutRetryReady', self.receiver,
                   dict(self.bindings, position=position or V(), forward=forward or V(0, 1)))

    def test_failed_searches_retry_with_backoff_and_stop_after_three_attempts(self):
        self.assertTrue(self.ready())
        for now in (100.1, 101.0, 104.99):
            self.now = now; self.assertFalse(self.ready())
        self.now = 105.0; self.assertTrue(self.ready())
        self.now = 110.0; self.assertTrue(self.ready())
        self.now = 115.0; self.assertFalse(self.ready())
        self.now = 200.0; self.assertFalse(self.ready())
        self.assertEqual(self.receiver.m_departAttempts, 3)
        self.assertEqual(len(self.notices), 1)
        self.assertEqual(self.receiver.m_departDeadline, 0.0, 'search/refusal never latches a movement deadline')
        self.assertFalse(self.ready(position=V(2, 0)), 'exact boundary does not create a new placement')
        self.assertTrue(self.ready(position=V(2.01, 0)))
        self.assertEqual(self.receiver.m_departAttempts, 1)

    def test_changed_camera_can_replan_without_bypassing_the_retry_delay(self):
        self.assertTrue(self.ready())
        self.receiver.m_departAttempts = 3
        self.now = 101.0
        self.assertFalse(self.ready(forward=V(1, 0)))
        self.assertEqual(self.receiver.m_departAttempts, 0)
        self.now = 105.0
        self.assertTrue(self.ready(forward=V(1, 0)))
        self.assertEqual(self.receiver.m_departAttempts, 1)

    def test_active_command_owns_its_deadline_but_terminal_or_timed_out_command_retries(self):
        queued = function_body(SOURCE, 'WalkOutForActivity').split('this.RequestWalk(', 1)[0]
        body = block_after(queued, 'if IsDefined(this.m_depart)')
        for state, now, cancelled in [('enqueued', 119.99, False), ('executing', 119.99, False),
                                     ('executing', 120.0, True), ('completed', 105.0, True), ('failed', 105.0, True)]:
            with self.subTest(state=state, now=now):
                self.setUp(); self.now = now
                command = object()
                self.receiver.m_depart = command
                self.receiver.m_departDeadline = 120.0
                ai = NS(GetCommandState=lambda move: state, CancelCommand=self.cancelled.append)
                run(snippet(body), 'ActualBranch', self.receiver, dict(self.bindings, ai=ai,
                    AICommandState=NS(Enqueued='enqueued', Executing='executing')))
                if cancelled:
                    self.assertEqual(self.cancelled, [command])
                    self.assertIsNone(self.receiver.m_depart)
                    self.assertEqual(self.receiver.m_departDeadline, 0.0)
                    self.assertEqual(self.receiver.m_departRetryAt, now + 5.0)
                else:
                    self.assertEqual(self.cancelled, [])
                    self.assertIs(self.receiver.m_depart, command)

    def test_command_deadline_is_committed_only_after_native_acceptance(self):
        body = function_body(SOURCE, 'WalkOutForActivity')
        request = 'this.m_depart = this.RequestWalk(actor, point.point);'
        accepted = block_after(body.split(request, 1)[1], 'if IsDefined(this.m_depart)')
        command = object()
        self.receiver.m_depart = command
        self.receiver.State = lambda text: None
        run(snippet(accepted), 'ActualBranch', self.receiver, self.bindings)
        self.assertIs(self.receiver.m_depart, command)
        self.assertEqual(self.receiver.m_departDeadline, 120.0)
        positive_deadlines = re.findall(r'this\.m_departDeadline\s*=\s*this.Now\(\)\s*\+\s*20.0;', body)
        self.assertEqual(len(positive_deadlines), 1)
        self.assertIn(positive_deadlines[0], accepted)
        self.assertLess(body.index('this.WalkOutRetryReady('), body.index('FindPointInSphereForCharacter'))
        self.assertNotIn('DisableEntity', body)
        self.assertNotIn('Teleport', body)

    def test_only_the_h10_door_walk_disables_the_native_stop_animation(self):
        sent = []
        controller = NS(SendCommand=lambda command: sent.append(command) or True)
        actor = NS(GetEntityID=lambda: 42, GetAIControllerComponent=lambda: controller)
        destination = V(3, 1)
        self.receiver.CanLeadToDoor = lambda speaker: speaker is actor
        self.receiver.Borrow = lambda actor_id, owner: actor_id == 42 and owner == 'before_we_go'

        def request_walk(speaker, target, skip_stop=False):
            return run(SOURCE, 'RequestWalk', self.receiver, dict(
                actor=speaker, destination=target, skipStopAnimation=skip_stop,
                WorldPosition=NS(SetVector4=lambda world, point: self.assertIs(point, destination)),
                AIPositionSpec=NS(SetWorldPosition=lambda _target, _world: None),
                AIMoveToCommand=lambda: NS(movementTarget=object()), moveMovementType=NS(Walk='walk')))

        self.receiver.RequestWalk = request_walk
        self.assertTrue(run(SOURCE, 'StartDoorLead', self.receiver, dict(actor=actor, destination=destination)))
        self.assertTrue(request_walk(actor, destination).useStop)
        self.assertEqual([command.useStop for command in sent], [False, True])
        self.assertTrue(all(command.finishWhenDestinationReached and not command.ignoreNavigation for command in sent))
        self.assertIs(self.receiver.m_depart, sent[0])

    def test_diagnostics_are_current_but_logs_are_change_only_and_throttled(self):
        self.receiver.YieldDiagnostic('camera still sees actor')
        self.receiver.YieldDiagnostic('camera still sees actor')
        self.now = 101.0
        self.receiver.YieldDiagnostic('native lease still owns actor')
        self.assertEqual(self.receiver.m_departReason, 'native lease still owns actor')
        self.assertEqual(self.logs, ['camera still sees actor'])
        self.now = 110.0
        self.receiver.YieldDiagnostic('native lease still owns actor')
        self.assertEqual(self.logs, ['camera still sees actor', 'native lease still owns actor'])
        self.now = 500.0
        self.receiver.YieldDiagnostic('native lease still owns actor')
        self.assertEqual(len(self.logs), 2)
        self.assertIn('this.m_departReason', function_body(SOURCE, 'RecoveryStatus'))

    def test_reset_and_native_suspension_keep_original_identity_and_visibility_guards(self):
        self.ready()
        self.receiver.YieldDiagnostic('waiting')
        run(SOURCE, 'ResetWalkOut', self.receiver, {})
        self.assertFalse(self.receiver.m_departContextKnown)
        self.assertEqual((self.receiver.m_departAttempts, self.receiver.m_departRetryAt), (0, 0.0))
        self.assertEqual(self.receiver.m_departReason, '')
        self.assertIn('this.ResetWalkOut();', function_body(SOURCE, 'OnRestored'))
        stop = function_body(SOURCE, 'StopCommands')
        self.assertLess(stop.index('ai.CancelCommand(this.m_depart)'), stop.index('this.ResetWalkOut();'))
        suspend = function_body(SOURCE, 'Suspend')
        self.assertLess(suspend.index('IsInCameraFrustum'), suspend.index('DisableEntity('))
        for guard in ('this.ScenePending()', 'this.InScene(actor)', 'this.m_borrowed',
                      'PHEVoice.Get(this.GetGameInstance()).IsBusy()', 'NPCPuppet.IsInCombat(actor)'):
            self.assertIn(guard, suspend)
        self.assertIn('this.m_suspendedID = actor.GetEntityID();', suspend)

    def test_rear_diagonal_spawn_alternatives_can_satisfy_unchanged_camera_gate(self):
        arrival = function_body(SOURCE, 'ArrivalPoint')
        expression = re.search(r'let offsets: array<Vector4> = \[([^\]]+)\];', arrival, re.S)[1]
        offsets = [evaluate(value, bindings=dict(forward=V(0, 1), right=V(1, 0))) for value in expression.split(',')]
        camera_predicate = re.findall(r'\breturn\s+([^;]+);', function_body(SOURCE, 'BehindCamera'))[-1]
        vector = NS(Length=V.length, Dot=V.dot, Normalize=V.normalize)
        camera = NS(GetActiveCameraForward=lambda: V(0, 1))
        for index, offset in enumerate(offsets):
            # Feet+1 m compared with a plausible 1.6 m first-person camera.
            projected = offset + V(0, 0, -0.6)
            with self.subTest(index=index):
                self.assertTrue(evaluate(camera_predicate, bindings=dict(offset=projected, Vector4=vector, camera=camera)))
        # The removed pure-side points demonstrably fail the same shipped guard.
        for old in (V(4, 0, -0.6), V(-4, 0, -0.6)):
            self.assertFalse(evaluate(camera_predicate, bindings=dict(offset=old, Vector4=vector, camera=camera)))
        for guard in ('worldNavigationRequestStatus.OK', 'AbsF(point.point.Z - position.Z) <= 1.0',
                      'this.BehindCamera(point.point)', 'FindWallInLineForCharacter', 'n"Static"', 'n"Vehicle"'):
            self.assertIn(guard, arrival)

    def test_conversation_exception_requires_exact_idle_camp_resident_and_keeps_native_priority(self):
        body = function_body(SOURCE, 'YieldToActivity')
        reservation = binding_expression(body, 'conversation')
        for conversation, choice, known_idle, expected in [
                (False, False, False, False),
                (True, False, False, False),
                (False, True, False, False),
                (True, False, True, True),
                (False, True, True, True),
        ]:
            receiver = NS(GetGameInstance=lambda: 'game', ResidentRadius=lambda: 80.0,
                          OnlyIdleCampResidentNear=lambda player, radius: known_idle)
            bindings = dict(player=object(), actor=object(), PHEPartner=NS(Get=lambda game: NS(
                ReservesConversationActor=lambda actor: conversation,
                ReservesChoiceActor=lambda actor: choice)))
            self.assertEqual(evaluate(reservation, receiver, bindings), expected)
        foreign = binding_expression(body, 'foreign')
        for close, dialogue in [(True, False), (False, True), (True, True), (False, False)]:
            receiver = NS(ResidentRadius=lambda: 80.0, ForeignPanamNear=lambda player, radius: close if radius == 12.0 else True,
                          ForeignPanamDialogueNear=lambda player, radius: dialogue)
            self.assertEqual(evaluate(foreign, receiver, dict(player=object(), conversation=True, commitment=False, gathering=False)), close or dialogue)


if __name__ == '__main__':
    unittest.main()
