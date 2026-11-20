"""Exercise the actual H10 wake control flow with stubbed engine actions."""

from types import SimpleNamespace as NS
import unittest

from redscript_guards import function_body
from test_companion_departure import V
from test_shared_job_reactions import DEPOT, run

OWNER = (DEPOT / "PHEStandaloneCompanion.reds").read_text(encoding="utf-8-sig")
# The source runner has no by-reference out arguments. Supply the checked
# destination up front, as the engine stub would return it.
PREPARE = (
    "func PrepareH10Wake() -> Void {"
    + function_body(OWNER, "PrepareH10Wake").replace("let target: Vector4;", "let target = checkedTarget;")
    + "}"
)
ACTIVITIES = (DEPOT / "PHEActivities.reds").read_text(encoding="utf-8-sig")
PLAN = NS(Normal="normal", Retry="retry", Ready="ready", FloorUnresolved="floor")
STATUS = NS(STATUS_BOUND="bound", STATUS_READY="ready", STATUS_PROGRESS="progress",
            STATUS_COMPLETE="complete", STATUS_FAILURE="failure", STATUS_INVALID="invalid")


class H10WakePlacementTests(unittest.TestCase):
    def setUp(self):
        self.now = 20.0
        self.request = self.can_borrow = self.context = self.clear = self.setup = True
        self.plan = PLAN.Ready
        self.status = STATUS.STATUS_READY
        self.position = V(0, 0)
        self.events = []
        self.actor = NS(GetEntityID=lambda: 91, IsAttached=lambda: True,
                        GetWorldPosition=lambda: self.position)
        self.current = self.actor
        self.player = NS(GetWorldPosition=lambda: V(3, 0))
        self.probe = NS(Bind=lambda actor: self.events.append(("bind", actor)),
                        Setup=lambda target, yaw, snap: self.setup,
                        Launch=lambda: self.events.append(("launch",)),
                        Stop=lambda: self.events.append(("stop",)),
                        GetStatus=lambda: self.status)
        self.controller = NS(m_homeWakeAction=None, m_homeWakeMinute=0, m_homeWakeChecks=0,
                             m_homeWakeTarget=V(), m_homeWakeDeadline=0.0, m_homeWakeWaitUntil=0.0,
                             m_borrowActor=None, m_borrowOwner="", m_borrowed=False,
                             Actor=lambda: self.current, Now=lambda: self.now, GetGameInstance=lambda: "game",
                             HasH10WakeRequest=lambda *args: self.request,
                             H10WakeContext=lambda *args: self.context,
                             CanBorrow=lambda *args: self.can_borrow,
                             Borrow=self.borrow, HasLease=self.has_lease, Release=self.release)
        self.controller.ClearHomeWakeAction = lambda: self.invoke("ClearHomeWakeAction")
        self.controller.DropHomeWakeLease = lambda: self.invoke("DropHomeWakeLease")
        self.controller.FinishHomeWakePlacement = lambda original, placed: self.invoke(
            "FinishHomeWakePlacement", original=original, placed=placed)
        room = NS(FindWakePlacement=lambda *args: self.plan)
        self.bindings = dict(
            PHEHomeArea=NS(Get=lambda game: room, WakePointClear=lambda *args: self.clear),
            PHEHomeWakePlacement=PLAN, gameEActionStatus=STATUS, checkedTarget=V(0, 0),
            ActionTeleportScriptProxy=lambda: self.probe,
            Vector4=NS(Normalize=V.normalize, Distance=V.distance),
            Quaternion=NS(BuildFromDirectionVector=lambda value: value,
                          ToEulerAngles=lambda orientation: NS(Yaw=90.0)),
            EntityID=NS(ToDebugString=str, IsDefined=bool),
            PHELog=NS(Info=lambda game, label, message: self.events.append(("log", message))))

    def borrow(self, identity, owner):
        if not self.has_lease(identity, owner):
            self.assertEqual((identity, owner), (91, "h10_wake"))
            self.controller.m_borrowActor = self.actor
            self.controller.m_borrowOwner = owner
            self.controller.m_borrowed = True
        return True

    def has_lease(self, identity, owner):
        return (self.current is self.actor and self.controller.m_borrowActor is self.actor
                and (identity, owner) == (91, "h10_wake"))

    def release(self, identity, owner):
        self.assertTrue(self.has_lease(identity, owner))
        self.events.append(("release", identity))
        self.controller.m_borrowActor = None
        self.controller.m_borrowOwner = ""
        self.controller.m_borrowed = False
        return True

    def invoke(self, method, **kwargs):
        source = PREPARE if method == "PrepareH10Wake" else OWNER
        return run(source, method, self.controller, dict(self.bindings, **kwargs))

    def prepare(self, minute=360):
        return self.invoke("PrepareH10Wake", player=self.player, actor=self.current, expected=91, wakeMinute=minute)

    def tick(self):
        self.invoke("ServiceHomeWakePlacement", player=self.player)

    def test_only_the_exact_recorded_bed_wake_is_eligible(self):
        state = NS(m_nativeMorningArmed=False, m_kind="home", m_phase=4, m_sleepActor=91,
                   m_wakeDay=7, m_beforeWeGoBedActor=91, m_beforeWeGoBedDay=6)
        def matches(day, actor):
            return run(ACTIVITIES, "HasH10BedWake", state,
                       dict(day=day, actor=actor, EntityID=self.bindings["EntityID"]))
        self.assertTrue(matches(7, 91))
        self.assertTrue(matches(6, 91))
        self.assertFalse(matches(7, 92))
        self.assertFalse(matches(8, 91))
        state.m_nativeMorningArmed = True
        self.assertFalse(matches(7, 91))
        self.assertFalse(matches(6, 91))

    def test_unrelated_or_connected_actor_keeps_original_flow(self):
        self.request = False
        self.assertFalse(self.prepare())
        self.assertEqual(self.events, [])
        self.request = True
        self.plan = PLAN.Normal
        self.assertFalse(self.prepare())
        self.plan = PLAN.Ready
        self.assertFalse(self.prepare())
        self.assertEqual(self.events, [])

    def test_context_wait_does_not_spend_three_independent_placement_checks(self):
        self.current = None
        for _ in range(4):
            self.assertTrue(self.prepare())
            self.now += 1.0
        self.assertEqual(self.events, [])
        self.current = self.actor
        self.plan = PLAN.Retry
        self.assertTrue(self.prepare())
        self.now += 1.0
        self.assertTrue(self.prepare())
        self.now += 1.0
        self.plan = PLAN.Ready
        self.assertTrue(self.prepare())
        self.assertEqual(self.events[:2], [("bind", self.actor), ("launch",)])

    def test_a_second_interruption_gets_a_fresh_context_window(self):
        self.context = False
        self.assertTrue(self.prepare())
        self.now += 9.0
        self.context = True
        self.plan = PLAN.Retry
        self.assertTrue(self.prepare())
        self.now += 2.0
        self.context = False
        self.assertTrue(self.prepare())
        self.now += 1.0
        self.context = True
        self.plan = PLAN.Ready
        self.assertTrue(self.prepare())
        self.assertEqual(self.events[:2], [("bind", self.actor), ("launch",)])

    def test_persistent_actor_unavailability_keeps_the_morning_after_the_timeout(self):
        self.can_borrow = False
        self.assertTrue(self.prepare())
        self.now += 9.9
        self.assertTrue(self.prepare())
        self.now += 0.1
        self.assertFalse(self.prepare())
        self.assertIn("did not become available", self.events[0][1])
        self.can_borrow = True
        self.assertFalse(self.prepare())
        self.assertEqual(len(self.events), 1)

    def test_geometry_retry_is_bounded_and_preserves_the_morning(self):
        for plan, diagnostic in ((PLAN.Retry, "no safe off-camera"), (PLAN.FloorUnresolved, "navigation floor")):
            with self.subTest(plan=plan):
                self.setUp()
                self.plan = plan
                self.assertEqual([self.prepare() for _ in range(5)], [True, True, False, False, False])
                self.assertEqual(len(self.events), 1)
                self.assertIn(diagnostic, self.events[0][1])
                self.plan = PLAN.Ready
                self.assertTrue(self.prepare(minute=1800))
                self.assertEqual(self.events[1:3], [("bind", self.actor), ("launch",)])

    def test_visible_or_preempted_movement_stops_and_returns_the_same_actor(self):
        for field in ("clear", "context"):
            with self.subTest(field=field):
                self.setUp()
                self.assertTrue(self.prepare())
                self.status = STATUS.STATUS_PROGRESS
                setattr(self, field, False)
                self.tick()
                self.assertEqual(self.events[3:5], [("stop",), ("release", 91)])
                self.assertFalse(self.prepare())
                self.assertIsNone(self.controller.m_homeWakeAction)

    def test_only_a_completed_action_at_the_checked_point_counts(self):
        for arrived in (False, True):
            with self.subTest(arrived=arrived):
                self.setUp()
                self.assertTrue(self.prepare())
                self.status = STATUS.STATUS_COMPLETE
                if not arrived:
                    self.position = V(0.40, 0)
                self.tick()
                self.assertEqual(self.events[3], ("release", 91))
                self.assertIn("confirmed the original" if arrived else "without a confirmed placement",
                              self.events[4][1])
                self.assertFalse(self.prepare())

    def test_replacement_cannot_receive_the_originals_pending_action(self):
        self.assertTrue(self.prepare())
        self.current = NS(GetEntityID=lambda: 92)
        self.status = STATUS.STATUS_PROGRESS
        self.tick()
        self.assertEqual(self.events[3], ("stop",))
        self.assertFalse(any(event[0] == "release" for event in self.events))
        self.assertFalse(self.controller.m_borrowed)
        self.assertFalse(self.prepare())

    def test_time_limit_cancels_an_unfinished_action_even_with_clear_geometry(self):
        self.assertTrue(self.prepare())
        self.status = STATUS.STATUS_PROGRESS
        self.now += 4.0
        self.tick()
        self.assertEqual(self.events[3:5], [("stop",), ("release", 91)])
        self.assertFalse(self.prepare())


if __name__ == "__main__":
    unittest.main()
