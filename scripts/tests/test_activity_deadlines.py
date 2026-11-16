"""Execute actual home/raid deadline guards with scalar clock/provider stubs.

These checks exercise the shipped Redscript predicates, not the game scheduler,
audio, AI, or native save serialization. Native acceptance remains separate.
"""
from pathlib import Path
from types import SimpleNamespace
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, binding_expression, evaluate, function_body, guards_for

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEActivities.reds'


class State:
    def __init__(self, *, phase, day=20, today=20, hour=8, cursor=0, talking=False,
                 active=False, ready=True, actor='original'):
        self.m_phase, self.m_day, self.m_wakeDay = phase, day, day + 1
        self.m_cursor, self.m_talkActive, self.m_actor = cursor, active, actor
        self.today, self.hour, self.talking, self.ready = today, hour, talking, ready

    def Today(self): return self.today
    def Hour(self): return self.hour
    def NightDay(self): return self.today + (0 if self.hour < 4 else 1)
    def GetGameInstance(self): return None
    def Ready(self, player, actor): return self.ready


class ActivityDeadlineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tick = function_body(SOURCE.read_text(encoding='utf-8-sig'), 'Tick')
        cls.home = block_after(tick, 'if Equals(this.m_kind, n"home")')
        cls.raid = block_after(tick, 'if Equals(this.m_kind, n"raid")')

    def bindings(self, state):
        return {'PHEPartner':SimpleNamespace(Get=lambda game:SimpleNamespace(IsTalking=lambda:state.talking)),
                'player':object(), 'actor':SimpleNamespace(GetEntityID=lambda:'original')}

    def home_expires(self, state):
        bindings = self.bindings(state)
        # Only this new scalar binding is needed. Older source has no binding,
        # so the same regression cases can demonstrate the original failure.
        if 'let settlingMorning' in self.home:
            bindings['settlingMorning'] = evaluate(binding_expression(self.home, 'settlingMorning'), state, bindings)
        return any(all(evaluate(guard, state, bindings) for guard in path)
                   for path in guards_for(self.home, 'this.Cancel(); return;'))

    def raid_expires(self, state):
        bindings = self.bindings(state)
        return any(all(evaluate(guard, state, bindings) for guard in path)
                   for path in guards_for(self.raid, 'this.Cancel(); return;'))

    def raid_can_resume(self, state):
        bindings = self.bindings(state)
        return any(all(evaluate(guard, state, bindings) for guard in path)
                   for path in guards_for(self.raid, 'this.Talk(n"raid_prepare", actor);'))

    def test_accepted_morning_may_finish_at_noon_without_losing_home_objective(self):
        self.assertFalse(self.home_expires(State(phase=4, hour=12, talking=True)))

    def test_unbegun_home_morning_still_expires_at_noon(self):
        self.assertTrue(self.home_expires(State(phase=4, hour=12)))

    def test_waiting_morning_is_valid_before_noon_and_expires_the_next_day(self):
        self.assertFalse(self.home_expires(State(phase=4, hour=11)))
        self.assertTrue(self.home_expires(State(phase=4, today=21, hour=6)))

    def test_unrelated_talk_cannot_extend_the_unslept_home_night(self):
        self.assertTrue(self.home_expires(State(phase=3, hour=12, talking=True)))

    def test_unbegun_evening_still_expires_after_its_original_night(self):
        self.assertFalse(self.home_expires(State(phase=1, today=19, hour=23)))
        self.assertTrue(self.home_expires(State(phase=1, hour=4)))

    def test_playing_raid_preparation_survives_four_oclock(self):
        self.assertFalse(self.raid_expires(State(phase=10, hour=4, active=True)))

    def test_restored_partial_raid_preparation_resumes_in_daylight(self):
        state = State(phase=10, hour=10, cursor=1)
        self.assertFalse(self.raid_expires(state))
        self.assertTrue(self.raid_can_resume(state))

    def test_unbegun_raid_still_expires_at_four_oclock(self):
        state = State(phase=10, hour=4)
        self.assertTrue(self.raid_expires(state))
        self.assertFalse(self.raid_can_resume(state))

    def test_unbegun_raid_can_start_during_its_selected_night(self):
        state = State(phase=10, today=19, hour=23)
        self.assertFalse(self.raid_expires(state))
        self.assertTrue(self.raid_can_resume(state))

    def test_partial_raid_still_requires_quiet_context_and_original_actor(self):
        self.assertFalse(self.raid_can_resume(State(phase=10, hour=10, cursor=1, ready=False)))
        self.assertFalse(self.raid_can_resume(State(phase=10, hour=10, cursor=1, actor='replacement')))


class GuardReaderTests(unittest.TestCase):
    def test_comments_and_literal_braces_do_not_change_guard_nesting(self):
        source = '''func Check() -> Void {
          // if invalid { return; }
          let text = "if { ignored }";
          if this.m_phase == 4 { if !this.m_talkActive { this.Cancel(); return; } }
        }'''
        body = function_body(source, 'Check')
        paths = guards_for(body, 'this.Cancel(); return;')
        self.assertEqual(paths, [['this.m_phase == 4', '!this.m_talkActive']])
        self.assertTrue(all(evaluate(g, State(phase=4)) for g in paths[0]))

    def test_native_name_binding_retains_the_actual_quoted_value(self):
        expression = binding_expression('let category: CName = n"morning";', 'category')
        self.assertEqual(evaluate(expression), 'morning')

    def test_paths_do_not_pretend_to_execute_preceding_terminal_returns(self):
        source = 'if this.blocked { return; } if this.active { this.Start(); }'
        self.assertEqual(guards_for(source, 'this.Start();'), [['this.active']])

    def test_unsupported_integer_division_is_rejected_instead_of_using_float_semantics(self):
        with self.assertRaises(ValueError):
            evaluate('5 / 2 == 2')


if __name__ == '__main__':
    unittest.main(verbosity=2)
