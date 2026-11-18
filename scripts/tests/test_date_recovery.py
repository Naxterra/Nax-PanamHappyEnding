"""Exercise shipped scalar recovery logic with clock/native-safety stubs.

This executes the extracted Redscript control flow, not the game, a provider,
or save serialization. Only the small scalar statement subset used here is
accepted; unsupported statements fail instead of approximating native behavior.
"""
from dataclasses import dataclass, field
from pathlib import Path
from types import SimpleNamespace
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import _mask, block_after, evaluate, function_body

ROOT = Path(__file__).resolve().parents[2]
PATH = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEActivities.reds'
SOURCE = PATH.read_text(encoding='utf-8-sig')


class Returned(Exception):
    def __init__(self, value): self.value = value


def run_scalar(body, state, bindings=None):
    """Execute if/return, scalar assignments and calls in an actual source body."""
    scope = {'Clamp': lambda value, low, high: max(low, min(high, value))}
    scope.update(bindings or {})

    def execute(fragment):
        mask = _mask(fragment)
        cursor = 0
        while cursor < len(mask):
            while cursor < len(mask) and mask[cursor].isspace(): cursor += 1
            if cursor == len(mask): break
            if re.match(r'if\b', mask[cursor:]):
                opening = mask.index('{', cursor)
                condition = fragment[cursor + 2:opening].strip()
                depth, closing = 1, opening + 1
                while depth:
                    if mask[closing] == '{': depth += 1
                    if mask[closing] == '}': depth -= 1
                    closing += 1
                if evaluate(condition, state, scope):
                    execute(fragment[opening + 1:closing - 1])
                cursor = closing
                continue
            end = mask.index(';', cursor)
            statement = fragment[cursor:end].strip()
            cursor = end + 1
            if statement == 'return': raise Returned(None)
            if statement.startswith('return '):
                raise Returned(evaluate(statement[7:], state, scope))
            binding = re.fullmatch(r'let (\w+)(?:\s*:\s*\w+)?\s*=\s*(.+)', statement, re.S)
            assignment = re.fullmatch(r'this\.(\w+)\s*=\s*(.+)', statement, re.S)
            if binding:
                scope[binding[1]] = evaluate(binding[2], state, scope)
            elif assignment:
                setattr(state, assignment[1], evaluate(assignment[2], state, scope))
            elif re.fullmatch(r'this\.\w+\(.*\)', statement, re.S):
                evaluate(statement, state, scope)
            else:
                raise ValueError('Unsupported scalar statement: ' + statement)

    try:
        execute(body)
    except Returned as result:
        return result.value


@dataclass
class State:
    minute: int = 100
    now: float = 50.0
    m_kind: str = 'date'
    m_phase: int = 21
    m_dateKnown: bool = False
    m_dateStatusAt: float = 45.0
    m_dateSeen: bool = True
    m_dateDispatched: bool = True
    m_dateBusy: bool = True
    m_dateAvailable: bool = True
    m_dateWarned: bool = False
    m_dateSettleUntil: float = 0.0
    m_dateProviderRemoved: bool = False
    m_startedAt: float = 50.0
    m_dateRecoveryMinute: int = 0
    m_dateRecoveryClockMinute: int = 0
    m_dateRecoveryFailed: bool = False
    native_safe: bool = False
    cleared: int = 0
    cancelled: int = 0
    hints: list = field(default_factory=list)
    journal: list = field(default_factory=list)
    logs: list = field(default_factory=list)

    def Minute(self): return self.minute
    def Now(self): return self.now
    def Active(self): return self.m_phase > 0
    def ReservesNativeActor(self):
        return run_scalar(function_body(SOURCE, 'ReservesNativeActor'), self)
    def GetGameInstance(self): return None
    def Hint(self, message): self.hints.append(message)
    def Log(self, message): self.logs.append(message)
    def Entry(self, *args): pass
    def EndJournal(self, success): self.journal.append(success)
    def Clear(self): self.cleared += 1; self.m_kind = ''; self.m_phase = 0
    def Cancel(self): self.cancelled += 1; self.Clear()
    def DateStatusStale(self): return run_scalar(function_body(SOURCE, 'DateStatusStale'), self)
    def DateRecoveryDeadlineReached(self):
        return run_scalar(function_body(SOURCE, 'DateRecoveryDeadlineReached'), self)
    def CanRecoverTravellingActor(self):
        provider = SimpleNamespace(Get=lambda game:SimpleNamespace(CanRecoverActivityReservation=lambda:self.native_safe))
        return run_scalar(function_body(SOURCE, 'CanRecoverTravellingActor'), self,
                          {'PHEStandaloneCompanion':provider})
    def RecoverTravellingActor(self):
        return run_scalar(function_body(SOURCE, 'RecoverTravellingActor'), self)
    def RecoverStaleDate(self): return run_scalar(function_body(SOURCE, 'RecoverStaleDate'), self)
    def HoldUnconfirmedDate(self): return run_scalar(function_body(SOURCE, 'HoldUnconfirmedDate'), self)
    def OnDateProviderRemoved(self):
        return run_scalar(function_body(SOURCE, 'OnDateProviderRemoved'), self)
    def ReleaseRemovedDate(self):
        provider = SimpleNamespace(Get=lambda game:SimpleNamespace(CanRecoverActivityReservation=lambda:self.native_safe))
        return run_scalar(function_body(SOURCE, 'ReleaseRemovedDate'), self,
                          {'PHEStandaloneCompanion':provider})
    def TickRemovedDate(self):
        route = next(line.strip() for line in function_body(SOURCE, 'Tick').splitlines()
                     if 'this.ReleaseRemovedDate();' in line)
        return run_scalar(route, self)


class DateRecoveryTests(unittest.TestCase):
    def test_new_stale_reservation_has_ten_game_minutes_not_wall_time(self):
        state = State()
        self.assertFalse(state.DateRecoveryDeadlineReached())
        self.assertEqual(state.m_dateRecoveryMinute, 110)
        state.now += 10000  # Wall/simulation seconds alone do not expire it.
        self.assertFalse(state.DateRecoveryDeadlineReached())
        state.minute = 109
        self.assertFalse(state.DateRecoveryDeadlineReached())
        state.minute = 110
        self.assertTrue(state.DateRecoveryDeadlineReached())

    def test_save_restore_keeps_existing_allowance(self):
        state = State()
        state.DateRecoveryDeadlineReached()
        state.minute = 106
        state.DateRecoveryDeadlineReached()
        persistent = re.findall(r'private persistent let (m_dateRecovery\w+):', SOURCE)
        self.assertCountEqual(persistent, ['m_dateRecoveryMinute', 'm_dateRecoveryClockMinute', 'm_dateRecoveryFailed'])
        restored = State(minute=107)
        for name in persistent: setattr(restored, name, getattr(state, name))
        self.assertFalse(restored.DateRecoveryDeadlineReached())
        self.assertEqual(restored.m_dateRecoveryMinute, 110)
        restored.minute = 110
        self.assertTrue(restored.DateRecoveryDeadlineReached())
        restore_body = function_body(SOURCE, 'OnRestored')
        for name in persistent:
            self.assertNotRegex(restore_body, r'this\.' + name + r'\s*=')

    def test_backwards_clock_rebases_remaining_time_without_restarting_allowance(self):
        state = State()
        state.DateRecoveryDeadlineReached()
        state.minute = 107
        state.DateRecoveryDeadlineReached()
        state.minute = 50
        self.assertFalse(state.DateRecoveryDeadlineReached())
        self.assertEqual(state.m_dateRecoveryMinute, 53)
        state.minute = 53
        self.assertTrue(state.DateRecoveryDeadlineReached())

    def test_forward_time_skip_expires_deadline(self):
        state = State()
        state.DateRecoveryDeadlineReached()
        state.minute += 1440
        self.assertTrue(state.DateRecoveryDeadlineReached())

    def test_unknown_ownership_is_not_idle_and_failure_keeps_reservation_when_unsafe(self):
        state = State()
        state.RecoverStaleDate()
        state.minute = 110
        state.RecoverStaleDate()
        self.assertTrue(state.m_dateRecoveryFailed)
        self.assertEqual(state.m_phase, 22)
        self.assertEqual(state.journal, [False])
        self.assertEqual(state.cleared, 0)
        self.assertTrue(state.m_dateBusy)
        self.assertFalse(state.m_dateKnown)
        self.assertEqual(len(state.hints), 2)
        state.minute = 130
        state.RecoverStaleDate()
        self.assertEqual(len(state.hints), 2)
        self.assertEqual(state.cleared, 0)

    def test_native_safety_alone_never_automatically_releases_unknown_ownership(self):
        state = State(native_safe=True)
        state.RecoverStaleDate()
        self.assertEqual(state.cleared, 0)
        state.minute = 110
        state.RecoverStaleDate()
        self.assertEqual(state.cleared, 0)
        self.assertEqual(state.journal, [False])
        self.assertTrue(state.m_dateBusy)  # Native/external status was never edited.
        self.assertFalse(state.m_dateKnown)
        state.minute = 1100
        state.RecoverStaleDate()
        self.assertEqual(state.cleared, 0)

    def test_unknown_after_reload_does_not_fake_idle_even_when_no_actor_is_near(self):
        state = State(native_safe=True, m_dateBusy=False, m_dateKnown=False, m_dateSeen=True)
        state.RecoverStaleDate()
        state.minute = 110
        state.RecoverStaleDate()
        self.assertEqual(state.cleared, 0)
        self.assertTrue(state.m_dateRecoveryFailed)
        self.assertFalse(state.m_dateKnown)

    def test_fresh_positive_idle_heartbeat_releases_abandoned_reservation(self):
        state = State(m_phase=22, m_dateRecoveryFailed=True)
        update = function_body(SOURCE, 'UpdateDateProvider')
        prefix = update.split('if !Equals(this.m_kind, n"date")')[0]
        guard = '!busy && (this.m_dateSeen || this.m_phase == 22)'
        idle = block_after(update, 'if ' + guard)
        run_scalar(prefix, state, {'available':True, 'busy':False, 'inGame':True})
        self.assertTrue(state.m_dateKnown)
        self.assertTrue(evaluate(guard, state, {'busy':False}))
        run_scalar(idle, state)
        self.assertEqual(state.cleared, 1)
        self.assertEqual(state.journal, [])  # No artificial date completion.

    def test_removed_provider_releases_saved_booking_once_after_native_safety(self):
        for phase, accepted, journal in ((20, False, [False]), (21, False, [False]),
                                         (21, True, []), (22, False, []), (22, True, [])):
            with self.subTest(phase=phase, accepted=accepted):
                state = State(m_phase=phase, m_dateSeen=accepted, m_dateKnown=False, m_dateBusy=False)
                state.OnDateProviderRemoved()
                state.TickRemovedDate()
                self.assertEqual((state.cleared, state.journal), (0, []))
                state.native_safe = True
                state.TickRemovedDate()
                state.TickRemovedDate()
                self.assertEqual((state.cleared, state.journal), (1, journal))

    def test_restore_waits_for_loader_and_removal_can_finish_after_sampling_stops(self):
        restore = function_body(SOURCE, 'OnRestored')
        state = State(m_startedAt=50.0)
        run_scalar(next(line.strip() for line in restore.splitlines()
                        if 'this.m_dateSettleUntil =' in line), state)
        self.assertEqual(state.m_dateSettleUntil, 55.0)
        state.RecoverStaleDate()
        self.assertEqual(state.hints, [])
        state.now = 54.9
        state.OnDateProviderRemoved()  # Confirmed absence, with a native scene in control.
        state.now = 200.0  # Native release remains pending after loader sampling stops.
        state.TickRemovedDate()
        self.assertEqual(state.hints, [])
        self.assertFalse(state.CanRecoverTravellingActor())
        self.assertIn('provider is gone', run_scalar(function_body(SOURCE, 'RecoveryStatus'), state))
        state.native_safe = True
        state.TickRemovedDate()
        self.assertEqual(state.cleared, 1)
        self.assertEqual(len(state.hints), 1)

    def test_busy_reports_hold_without_conferring_a_booking_result(self):
        for in_game in (False, True):
            for phase, dispatched in ((20, False), (21, True)):
                state = State(m_phase=phase, m_dateDispatched=dispatched, m_dateSeen=False,
                              m_dateKnown=False, m_dateBusy=False)
                run_scalar(function_body(SOURCE, 'UpdateDateProvider'), state,
                           {'available':False, 'busy':True, 'inGame':in_game})
                self.assertTrue(state.m_dateKnown and state.m_dateBusy)
                self.assertFalse(state.m_dateSeen or state.m_dateAvailable)
                expected = (22, [False], 0) if in_game and phase == 20 else (phase, [], 0)
                self.assertEqual((state.m_phase, state.journal, state.cleared), expected)

    def test_competing_activity_releases_waiting_request_without_redispatch(self):
        body = function_body(SOURCE, 'UpdateDateProvider')
        state = State(m_phase=20, m_dateDispatched=False, m_dateSeen=False)
        run_scalar(body, state, {'available':True, 'busy':True, 'inGame':True})
        run_scalar(body, state, {'available':True, 'busy':True, 'inGame':True})
        self.assertEqual((state.m_phase, state.journal), (22, [False]))
        self.assertEqual(len(state.hints), 1)
        self.assertIn('unconfirmed booking', state.logs[0])
        run_scalar(body, state, {'available':True, 'busy':False, 'inGame':True})
        self.assertEqual((state.m_phase, state.cleared, state.journal), (0, 1, [False]))

    def test_unconfirmed_dispatch_keeps_hold_until_busy_provider_releases(self):
        state = State(m_dateDispatched=True, m_dateBusy=True, m_dateSeen=False)
        run_scalar(function_body(SOURCE, 'DateFailed'), state)
        self.assertEqual((state.m_phase, state.cleared, state.journal), (22, 0, [False]))
        run_scalar(function_body(SOURCE, 'UpdateDateProvider'), state,
                   {'available':True, 'busy':False, 'inGame':True})
        self.assertEqual((state.m_phase, state.cleared, state.journal), (0, 1, [False]))

    def test_explicit_booking_receipt_confirms_once_after_dispatch_and_busy_report(self):
        body = function_body(SOURCE, 'ConfirmDateBooking')
        scope = {'gameJournalEntryState':SimpleNamespace(Succeeded='succeeded')}
        state = State(m_dateDispatched=True, m_dateBusy=False, m_dateSeen=False)
        self.assertFalse(run_scalar(body, state, scope))
        state.m_dateBusy = True
        self.assertTrue(run_scalar(body, state, scope))
        self.assertFalse(run_scalar(body, state, scope))
        self.assertEqual(state.journal, [True])

    def test_removed_provider_leaves_independent_dates_and_other_plans_running(self):
        for kind in ('out_beach', 'out_bar', 'home', 'private'):
            state = State(m_kind=kind, native_safe=True)
            state.OnDateProviderRemoved()
            state.TickRemovedDate()
            self.assertEqual((state.cleared, state.journal), (0, []), kind)

    def test_fresh_busy_heartbeat_blocks_even_explicit_recovery(self):
        state = State(native_safe=True, m_dateKnown=True, m_dateStatusAt=50.0)
        self.assertFalse(state.CanRecoverTravellingActor())
        self.assertFalse(state.RecoverTravellingActor())
        self.assertEqual(state.cleared, 0)

    def test_explicit_recovery_still_requires_native_safety(self):
        state = State(native_safe=False)
        self.assertFalse(state.RecoverTravellingActor())
        state.native_safe = True
        self.assertTrue(state.RecoverTravellingActor())
        self.assertEqual(state.cleared, 1)

    def test_unbooked_plan_cancels_without_waiting_for_external_ownership(self):
        state = State(m_dateSeen=False, m_dateDispatched=False, m_phase=20)
        state.RecoverStaleDate()
        self.assertEqual(state.cancelled, 1)
        self.assertEqual(state.m_dateRecoveryMinute, 0)

    def test_cancelled_restored_booking_keeps_unknown_hold_despite_transient_dispatch_reset(self):
        state = State(m_dateSeen=False, m_dateDispatched=False, m_phase=22)
        state.RecoverStaleDate()
        self.assertEqual(state.cancelled, 0)
        self.assertEqual(state.m_dateRecoveryMinute, 110)

    def test_cancel_cannot_clear_unknown_restored_hold_with_no_transient_dispatch(self):
        state = State(m_dateSeen=False, m_dateDispatched=False, m_dateBusy=False, m_phase=22)
        run_scalar(function_body(SOURCE, 'Cancel'), state)
        self.assertEqual(state.cleared, 0)
        self.assertEqual(state.m_phase, 22)
        self.assertEqual(state.journal, [False])

    def test_fresh_heartbeat_resets_unexpired_window_but_not_failed_booking(self):
        prefix = function_body(SOURCE, 'UpdateDateProvider').split('if !Equals(this.m_kind, n"date")')[0]
        for failed in (False, True):
            state = State(m_dateRecoveryMinute=110, m_dateRecoveryClockMinute=106, m_dateRecoveryFailed=failed)
            run_scalar(prefix, state, {'available':True, 'busy':True, 'inGame':True})
            self.assertEqual(state.m_dateRecoveryMinute, 110 if failed else 0)
            self.assertTrue(state.m_dateBusy)
            self.assertTrue(state.m_dateKnown)


if __name__ == '__main__':
    unittest.main(verbosity=2)
