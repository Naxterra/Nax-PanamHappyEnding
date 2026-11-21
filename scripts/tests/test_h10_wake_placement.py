"""Exercise the actual H10 wake control flow with stubbed engine actions."""

from math import floor
from types import SimpleNamespace as NS
import unittest

from redscript_guards import function_body
from test_companion_departure import V
from test_shared_job_reactions import DEPOT, PARTNER, run

OWNER = (DEPOT / "PHEStandaloneCompanion.reds").read_text(encoding="utf-8-sig")
# The source runner has no by-reference out arguments. Supply the checked
# destination up front, as the engine stub would return it.
PREPARE = (
    "func PrepareH10Wake() -> Void {"
    + function_body(OWNER, "PrepareH10Wake").replace("let target: Vector4;", "let target = checkedTarget;")
    + "}"
)
FOLLOW = (
    "func StartHomeFollowPlacement() -> Bool {"
    + function_body(OWNER, "StartHomeFollowPlacement").replace("let target: Vector4;", "let target = checkedTarget;")
    + "}"
)
ACTIVITIES = (DEPOT / "PHEActivities.reds").read_text(encoding="utf-8-sig")
COMPANION = (DEPOT / "PHECompanion.reds").read_text(encoding="utf-8-sig")
# The fixture supplies the destination that the engine would provide through
# the navigation call's out parameter.
BED = (
    (DEPOT / "PHEBedSleep.reds").read_text(encoding="utf-8-sig")
    .replace("let target: Vector4;", "let target = checkedTarget;")
)
HOME = (DEPOT / "PHEHomeArea.reds").read_text(encoding="utf-8-sig")
BED_AISLE = (
    "func ReadBedWakeOrigin() -> Bool {"
    + function_body(HOME, "ReadBedWakeOrigin").replace("let aisle: Vector4;", "let aisle = knownAisle;")
    .replace("return true;", "return origin;")
    + "}"
)
# Exercise the planner's early decisions before it enters native geometry and path queries.
WAKE_PREFLIGHT = (
    "func FindWakePlacement() -> PHEHomeWakePlacement {"
    + function_body(HOME, "FindWakePlacement").split("if !this.RoomBoundary", 1)[0]
    + "}"
)
PLAN = NS(Normal="normal", Retry="retry", Ready="ready", FloorUnresolved="floor")
STATUS = NS(STATUS_BOUND="bound", STATUS_READY="ready", STATUS_PROGRESS="progress",
            STATUS_COMPLETE="complete", STATUS_FAILURE="failure", STATUS_INVALID="invalid")


class H10WakePlacementTests(unittest.TestCase):
    def setUp(self):
        self.now = 20.0
        self.request = self.can_borrow = self.context = self.clear = self.setup = True
        self.plan = PLAN.Ready
        self.follow_landing = False
        self.at_home = True
        self.reserved = False
        self.mode = 1
        self.status = STATUS.STATUS_READY
        self.position = V(0, 0)
        self.events = []
        self.actor = NS(GetEntityID=lambda: 91, IsAttached=lambda: True,
                        GetWorldPosition=lambda: self.position, GetVelocity=V)
        self.current = self.actor
        self.player = NS(GetWorldPosition=lambda: V(3, 0))
        self.probe = NS(Bind=lambda actor: self.events.append(("bind", actor)),
                        Setup=lambda target, yaw, snap: self.setup,
                        Launch=lambda: self.events.append(("launch",)),
                        Stop=lambda: self.events.append(("stop",)),
                        GetStatus=lambda: self.status)
        self.controller = NS(m_homeWakeAction=None, m_homeWakeMinute=0, m_homeWakeChecks=0,
                             m_homeWakeTarget=V(), m_homeWakeDeadline=0.0, m_homeWakeWaitUntil=0.0,
                             m_homeFollowPlacement=False, m_nextHomeFollowCheck=0.0,
                             m_homeFollowAttempts=0,
                             m_borrowActor=None, m_borrowOwner="", m_borrowed=False,
                             Actor=lambda: self.current, Now=lambda: self.now, GetGameInstance=lambda: "game",
                             Mode=lambda: self.mode, Enabled=lambda: True,
                             HasH10WakeRequest=lambda *args: self.request,
                             H10WakeContext=lambda *args: self.context,
                             CanBorrow=lambda *args: self.can_borrow,
                             Borrow=self.borrow, HasLease=self.has_lease, Release=self.release)
        self.controller.ClearHomeWakeAction = lambda: self.invoke("ClearHomeWakeAction")
        self.controller.DropHomeWakeLease = lambda: self.invoke("DropHomeWakeLease")
        self.controller.FinishHomeWakePlacement = lambda original, placed, preempted=False: self.invoke(
            "FinishHomeWakePlacement", original=original, placed=placed, preempted=preempted)
        room = NS(FindWakePlacement=lambda *args: self.plan, FindFollowLanding=lambda *args: self.follow_landing)
        self.bindings = dict(
            PHEHomeArea=NS(Get=lambda game: room, WakePointClear=lambda *args: self.clear,
                           FollowLandingClear=lambda *args: self.clear),
            PHEActivities=NS(Get=lambda game: NS(ReservesNativeActor=lambda: self.reserved),
                             AtHome=lambda player: self.at_home),
            PHEHomeWakePlacement=PLAN, gameEActionStatus=STATUS, checkedTarget=V(0, 0),
            ActionTeleportScriptProxy=lambda: self.probe,
            Vector4=NS(Normalize=V.normalize, Distance=V.distance, Length2D=V.length),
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
        source = {"PrepareH10Wake": PREPARE, "StartHomeFollowPlacement": FOLLOW}.get(method, OWNER)
        return run(source, method, self.controller, dict(self.bindings, **kwargs))

    def prepare(self, minute=360):
        return self.invoke("PrepareH10Wake", player=self.player, actor=self.current, expected=91, wakeMinute=minute)

    def tick(self):
        self.invoke("ServiceHomeWakePlacement", player=self.player)

    def start_follow(self):
        return self.invoke("StartHomeFollowPlacement", player=self.player, actor=self.current)

    def test_h10_follow_from_an_island_does_not_require_a_sleep_request(self):
        self.request = False
        self.assertFalse(self.start_follow())
        self.assertEqual(self.events, [])
        self.follow_landing = True
        self.now += 2.0
        self.position = V(4, 0)
        self.assertTrue(self.start_follow())
        self.assertEqual(self.events[:2], [("bind", self.actor), ("launch",)])
        self.tick()
        self.assertTrue(self.controller.m_borrowed)
        self.status, self.position = STATUS.STATUS_COMPLETE, V(0, 0)
        self.tick()
        self.assertFalse(self.controller.m_borrowed)
        self.assertIsNone(self.controller.m_homeWakeAction)
        self.assertIn("root matched the checked landing point", self.events[-1][1])

    def test_h10_follow_does_not_count_a_completed_action_on_the_wrong_floor(self):
        self.follow_landing = True
        self.position = V(4, 0)
        self.assertTrue(self.start_follow())
        self.status = STATUS.STATUS_COMPLETE
        self.tick()
        self.assertFalse(self.controller.m_borrowed)
        self.assertIn("without confirming arrival", self.events[-1][1])
        self.assertFalse(self.start_follow(), "avoid retrying an ineffective native action immediately")

    def test_h10_follow_yields_placement_when_native_activity_takes_over(self):
        self.follow_landing = True
        self.assertTrue(self.start_follow())
        self.reserved = True
        self.tick()
        self.assertIn(("stop",), self.events)
        self.assertFalse(self.controller.m_borrowed)
        self.assertEqual(self.controller.m_homeFollowAttempts, 1)
        self.assertFalse(any(event[0] == "release" for event in self.events))

    def test_a_moving_companion_keeps_follow_control(self):
        self.follow_landing = True
        self.actor.GetVelocity = lambda: V(0.5, 0)
        self.assertFalse(self.start_follow())
        self.assertEqual(self.events, [])

    def test_leaving_h10_restores_placement_budget_for_the_next_visit(self):
        self.controller.m_homeFollowAttempts = 3
        self.follow_landing = True
        self.assertFalse(self.start_follow())
        self.now += 2.0
        self.at_home = False
        self.assertFalse(self.start_follow())
        self.assertEqual(self.controller.m_homeFollowAttempts, 0)
        self.now += 2.0
        self.at_home = True
        self.assertTrue(self.start_follow())

    def test_disconnected_landing_can_be_outside_h10_and_beyond_six_metres(self):
        source = "func LandingPreflight() -> Bool {" + function_body(HOME, "FindFollowLanding")
        source = source.split("    let direction = Transform.GetPosition(door)", 1)[0] + "return true; }"
        listener = EngineVector()
        companion = EngineVector(4, 0)
        route = None
        actor = NS(GetWorldPosition=lambda: companion)
        player = NS(GetGame=lambda: "game", GetWorldPosition=lambda: listener)
        nav = NS(
            FindPointInSphereForCharacter=lambda guess, radius, owner: NS(status="OK", point=guess),
            CalculatePathForCharacter=lambda *args: route,
        )
        home = NS(RoomBoundary=lambda *args: True)
        bindings = dict(
            player=player, actor=actor, AbsF=abs, Vector4=EngineVector, ArraySize=len,
            worldNavigationRequestStatus=NS(OK="OK"),
            GameInstance=NS(GetAINavigationSystem=lambda game: nav),
            PHEHomeArea=NS(ReadDoor=lambda *args: True),
        )

        check = lambda: run(source, "LandingPreflight", home, bindings)
        self.assertTrue(check(), "stranded same-floor companion near V")
        companion = EngineVector(12, 0)
        self.assertTrue(check(), "the source need not be inside the polygon")
        route = NS(path=[companion, EngineVector(6, 0), listener])
        self.assertFalse(check(), "a route through the hallway is ordinary Follow")
        route = NS(path=[companion, EngineVector(2, 0)])
        self.assertTrue(check(), "a partial path does not connect to V")
        companion = EngineVector(31, 0)
        self.assertFalse(check(), "distant travel remains with native Follow")
        companion = EngineVector(5, 0, 0.9)
        self.assertFalse(check(), "a different level is outside this recovery")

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


class H10BedCoverTests(unittest.TestCase):
    def setUp(self):
        self.now = 20.0
        self.elapsed = 0.0
        self.position = V(-4, 0)
        self.target = V(3, 0)
        self.commands = []
        self.diagnostics = []
        self.arrives = True
        self.plan = PLAN.Ready
        self.native_visit = 0
        self.ai = NS(CancelCommand=lambda command: self.commands.append(("cancel", command)))
        self.actor = NS(GetEntityID=lambda: 91, IsAttached=lambda: True, IsDead=lambda: False,
                        GetWorldPosition=lambda: self.position, GetAIControllerComponent=lambda: self.ai)
        self.player = NS(GetEntityID=lambda: 11, IsDead=lambda: False, IsInCombat=lambda: False,
                         GetWorldPosition=lambda: V())
        self.owned = self.actor
        self.owner = NS(Enabled=lambda: True, Mode=lambda: 1, Actor=lambda: self.owned,
                        GetGameInstance=lambda: "game", StoryPending=lambda: False,
                        ScenePending=lambda: False, InScene=lambda actor: False,
                        MountBusy=lambda actor: False, ForeignPanamNear=lambda *args: False,
                        ResidentRadius=lambda: 12.0, m_storyJournalKnown=True, m_yielded=True,
                        m_borrowed=False, m_suspended=False, m_resumeRequested=False,
                        m_waitRestorePending=False, m_waitRestoreFailed=False, m_waitAction=None,
                        m_hold="bed hold")
        self.background = self.widget(0.99)
        # The observed native bk has this opacity and shape without depending on its RTTI alias.
        self.background.GetScale = lambda: NS(X=1.0, Y=1.0)
        self.background.GetRotation = lambda: 0.0
        self.background.GetAnchor = lambda: "fill"
        self.background.GetMargin = lambda: NS(left=0.0, right=0.0, top=0.0, bottom=0.0)
        self.root = self.widget(1.0)
        self.root.GetWidget = lambda name: self.background if name == "bk" else None

        self.observation = NS(fromBed=True, prepared=True, committed=True, consumed=False, placementTried=False,
                              coverRefusalLogged=False, placementSubmitted=False, placementTarget=None,
                              playerID=11, actorID=91, actor=self.actor, beforeSim=15.0, beforeTime=100.0)
        self.popup = NS(m_pheBedSleep=self.observation, m_gameInstance="game", m_player=self.player,
                        m_inputEnabled=False, GetRootCompoundWidget=lambda: self.root,
                        m_timeSystem=NS(GetGameTimeStamp=lambda: 100.0 + self.elapsed))
        self.popup.PHEConfirmedBedSleep = lambda observation, player: run(
            BED, "PHEConfirmedBedSleep", self.popup, dict(self.bindings, observation=observation, player=player))
        self.traces = []
        self.popup.PHESleepScreenCoverIssue = lambda: run(BED, "PHESleepScreenCoverIssue", self.popup, self.bindings)
        self.owner.CanControlH10SleepActor = lambda player, actor: run(
            OWNER, "CanControlH10SleepActor", self.owner, dict(self.bindings, player=player, actor=actor))
        self.owner.StageH10WakeUnderSleepScreen = lambda player, actor, target: run(
            OWNER, "StageH10WakeUnderSleepScreen", self.owner,
            dict(self.bindings, player=player, actor=actor, target=target))
        self.owner.FinishH10SleepScreenPlacement = lambda actor, expected, target: run(
            OWNER, "FinishH10SleepScreenPlacement", self.owner,
            dict(self.bindings, actor=actor, expected=expected, target=target))
        self.owner.HoldForActivity = self.hold

        config = NS(homeNights=True, partnerTalk=True)
        quests = NS(GetFact=lambda name: self.native_visit if name == "mq055_02_megabuilding_panam_active" else 0)
        scenes = NS(IsEntityInDialogue=lambda actor_id: False)
        self.bindings = dict(
            EngineTime=NS(ToFloat=lambda timestamp: timestamp),
            GameInstance=NS(GetSimTime=lambda game: self.now, GetQuestsSystem=lambda game: quests,
                            GetTeleportationFacility=lambda game: NS(Teleport=self.move),
                            GetSceneSystem=lambda game: NS(GetScriptInterface=lambda: scenes),
                            GetWorkspotSystem=lambda game: NS(IsActorInWorkspot=lambda actor: False)),
            PHEStandaloneCompanion=NS(Get=lambda game: self.owner),
            PHEPartner=NS(SharedBedSleepMinutes=self.shared_bed_minutes),
            PHEConfig=NS(Get=lambda game: config),
            PHEActivities=NS(AtHome=lambda player: True, Get=lambda game: NS(ReservesNativeActor=lambda: False)),
            PHEVoice=NS(Get=lambda game: NS(IsBusy=lambda: False)),
            PHECompanion=NS(Get=lambda game: NS(ExternalModActivityReason=lambda: "")),
            ScriptedPuppet=NS(IsDefeated=lambda actor: False),
            NPCPuppet=NS(IsInCombat=lambda actor: False),
            PHEHomeArea=NS(Get=lambda game: NS(FindWakePlacement=self.find_placement)),
            PHEHomeWakePlacement=PLAN, checkedTarget=self.target,
            EntityID=NS(ToDebugString=str), GetMountedVehicle=lambda actor: None,
            FloatToStringPrec=lambda number, digits: f"{number:.{digits}f}",
            GetPlayer=lambda game: self.player, StrLen=len,
            inkEAnchor=NS(Fill="fill"), Vector4=NS(Distance=V.distance, Normalize=V.normalize),
            Quaternion=NS(BuildFromDirectionVector=lambda direction: direction,
                          ToEulerAngles=lambda rotation: rotation),
            PHELog=NS(Info=lambda game, label, message: self.diagnostics.append(message),
                      Trace=lambda game, label, message: self.traces.append(message)),
        )

    @staticmethod
    def widget(opacity):
        return NS(IsVisible=lambda: True, GetOpacity=lambda: opacity, GetTintColor=lambda: NS(Alpha=1.0))

    @staticmethod
    def shared_bed_minutes(elapsed):
        minutes = floor(elapsed / 60.0 + 0.5)
        return minutes if 60 <= minutes <= 1441 else 0

    def find_placement(self, player, actor, target, under_sleep_screen):
        self.assertIs(player, self.player)
        self.assertIs(actor, self.actor)
        self.assertTrue(under_sleep_screen)
        return self.plan

    def move(self, actor, target, rotation):
        self.commands.append(("move", actor, target))
        if self.arrives:
            self.position = target

    def hold(self, ai):
        self.assertIs(ai, self.ai)
        self.owner.m_hold = "restored bed hold"
        self.commands.append(("hold",))

    def progress(self):
        run(BED, "PHEStageH10Wake", self.popup, self.bindings)

    def close(self):
        run(BED, "PHEFinishH10WakePlacement", self.popup, self.bindings)

    def test_full_bed_sleep_moves_the_same_actor_once_before_the_popup_closes(self):
        self.elapsed = 15.0 * 60.0
        self.progress()
        self.assertEqual(self.commands, [])
        self.elapsed = 178.0 * 60.0
        self.progress()
        self.progress()
        self.assertEqual(self.commands, [("cancel", "bed hold"), ("move", self.actor, self.target)])
        self.assertEqual(self.diagnostics, [])
        self.close()
        self.close()
        self.assertEqual(self.commands[-1], ("hold",))
        self.assertEqual(len(self.commands), 3)
        self.assertIn("confirmed 91 on the connected room floor", self.diagnostics[0])
        self.assertTrue(self.owner.m_yielded)
        self.assertFalse(self.observation.consumed)

    def test_lost_cover_or_invalid_bed_receipt_cannot_move_any_actor(self):
        invalid_states = (
            (self.background, "IsVisible", lambda: False),
            (self.background, "GetOpacity", lambda: 0.50),
            (self.background, "GetScale", lambda: NS(X=0.5, Y=1.0)),
            (self.background, "GetRotation", lambda: 15.0),
            (self.background, "GetAnchor", lambda: "center"),
            (self.background, "GetTintColor", lambda: NS(Alpha=0.7)),
            (self.background, "GetMargin", lambda: NS(left=10.0, right=0.0, top=0.0, bottom=0.0)),
            (self.root, "GetOpacity", lambda: 0.50),
            (self.root, "GetTintColor", lambda: NS(Alpha=0.98)),
            (self.observation, "fromBed", False),
            (self.observation, "committed", False),
            (self.observation, "consumed", True),
            (self.observation, "actorID", 92),
            (self.observation, "beforeSim", -120.0),
            (self.popup, "m_inputEnabled", True),
            (self.popup, "m_pheBedSleep", None),
        )
        self.elapsed = 178.0 * 60.0
        for state, field, value in invalid_states:
            with self.subTest(field=field):
                original = getattr(state, field)
                setattr(state, field, value)
                self.progress()
                setattr(state, field, original)
                self.assertEqual(self.commands, [])
                self.assertFalse(self.observation.placementTried)

    def test_replacement_native_owner_and_connected_actor_keep_existing_flow(self):
        self.elapsed = 178.0 * 60.0
        cases = ((self, "owned", NS(GetEntityID=lambda: 91)), (self, "native_visit", 1),
                 (self.owner, "m_borrowed", True), (self, "plan", PLAN.Normal))
        for state, field, value in cases:
            with self.subTest(field=field):
                original = getattr(state, field)
                setattr(state, field, value)
                self.progress()
                setattr(state, field, original)
                self.observation.placementTried = False
                self.assertEqual(self.commands, [])

    def test_zero_alpha_report_identifies_which_widget_value_refused_placement(self):
        self.elapsed = 420.0 * 60.0
        self.background.GetTintColor = lambda: NS(Alpha=0.0)
        self.progress()
        self.assertEqual(self.commands, [])
        self.assertIn("root opacity 1.0000, root tint alpha 1.0000", self.traces[0])
        self.assertIn("background opacity 0.9900, background tint alpha 0.0000", self.traces[0])

    def test_hidden_screen_traces_once_and_the_next_covered_callback_can_place(self):
        self.elapsed = 178.0 * 60.0
        self.background.IsVisible = lambda: False
        self.progress()
        self.progress()
        self.assertEqual(self.traces, ["H10 sleep cover: the native background is unavailable or hidden."])
        self.assertEqual(self.commands, [])
        self.background.IsVisible = lambda: True
        self.progress()
        self.assertEqual(self.commands[-1], ("move", self.actor, self.target))

    def test_dispatch_alone_does_not_confirm_placement(self):
        self.elapsed = 178.0 * 60.0
        self.arrives = False
        self.progress()
        self.assertEqual(self.commands[-1], ("move", self.actor, self.target))
        self.close()
        self.assertIn("did not confirm arrival", self.diagnostics[0])

    def test_late_arrival_is_read_at_close_but_preempted_actor_receives_no_hold(self):
        self.elapsed = 178.0 * 60.0
        self.arrives = False
        self.progress()
        self.position = self.target
        self.native_visit = 1
        self.close()
        self.assertIn("confirmed 91 on the connected room floor", self.diagnostics[0])
        self.assertIsNone(self.owner.m_hold)
        self.assertEqual(self.commands[-1], ("move", self.actor, self.target))
        self.assertFalse(self.observation.placementSubmitted)

    def test_original_actor_lost_during_sleep_is_reported_without_touching_replacement(self):
        self.elapsed = 178.0 * 60.0
        self.progress()
        self.observation.actor = None
        self.owned = NS(GetEntityID=lambda: 92)
        self.close()
        self.close()
        self.assertEqual(self.diagnostics, ["H10 sleep: original companion 91 was unavailable at popup close."])
        self.assertEqual(self.commands[-1], ("move", self.actor, self.target))


class EngineVector(V):
    Distance = staticmethod(V.distance)

    @property
    def X(self):
        return self.x

    @property
    def Y(self):
        return self.y

    @property
    def Z(self):
        return self.z

    @Z.setter
    def Z(self, value):
        self.z = value

    @property
    def W(self):
        return self.w


class H10BedAisleTests(unittest.TestCase):
    def test_clearance_reports_which_native_check_rejected_the_landing(self):
        body = function_body(HOME, "WakePointBlockReason").split("    for other in ", 1)[0]
        for result in ("floorHit", "solidHit", "vehicleHit"):
            body = body.replace(f"let {result}: TraceResult;", f"let {result} = newTrace();")
        source = 'func Clearance() -> String {' + body + 'return ""; }'
        player = NS(GetGame=lambda: "game")
        point = EngineVector(-1380.35596, 1273.58032, 123.20001, 1)
        listener = EngineVector(-1377.41431, 1274.16931, 123.064896, 1)
        ray, trace_valid, sight = True, True, True
        hits = set()
        results = []

        def raycast(top, bottom, group, result):
            results.append(result)
            return ray

        def overlap(dimensions, center, rotation, group, result):
            self.assertEqual((center.X, center.Y, center.W), (point.X, point.Y, 1.0))
            self.assertAlmostEqual(center.Z, point.Z + 1.0)
            self.assertTrue(all(result is not other for other in results))
            results.append(result)
            return group in hits

        spatial = NS(SyncRaycastByCollisionGroup=raycast, Overlap=overlap)
        bindings = dict(player=player, point=point, position=listener, TraceResult=NS(IsValid=lambda hit: trace_valid),
                        GameInstance=NS(GetSpatialQueriesSystem=lambda game: spatial),
                        PHEHomeArea=NS(HasStandingSight=lambda *args: sight),
                        Vector4=EngineVector, EulerAngles=object, AbsF=abs, newTrace=NS)

        def reason():
            results.clear()
            return run(source, "Clearance", None, bindings)

        self.assertEqual(reason(), "")
        ray = False
        self.assertEqual(reason(), "the floor ray missed")
        ray, trace_valid = True, False
        self.assertEqual(reason(), "the reported floor hit was invalid")
        trace_valid = True
        hits.add("Static")
        self.assertEqual(reason(), "a solid overlapped the standing box")
        hits.clear()
        hits.add("Vehicle")
        self.assertEqual(reason(), "a vehicle overlapped the standing box")
        hits.clear()
        sight = False
        self.assertEqual(reason(), "standing sight was blocked")

    def test_lateral_h10_landing_remains_outside_view_across_the_camera_plane(self):
        eye = EngineVector(-1377.413208, 1274.168701, 124.662117)
        forward = EngineVector(0.0602886, -0.9981781, -0.0024189)
        right = V.normalize(V(forward.Y, -forward.X))
        foot = EngineVector(-1380.35596, 1273.58032, 123.20001, 1)
        original_depths, projected_x = [], []
        for x in (-0.5, 0.5):
            for y in (-0.5, 0.5):
                for z in (0.0, 1.90):
                    corner = EngineVector(foot.X + x, foot.Y + y, foot.Z + z, 1)
                    depth = V.dot(corner - eye, forward)
                    original_depths.append(depth)
                    sample = run(HOME, "ProjectionPoint", None, dict(
                        corner=corner, forward=forward, depth=depth, Vector4=EngineVector, MaxF=max))
                    shifted_depth = V.dot(sample - eye, forward)
                    self.assertEqual(sample.W, 1)
                    self.assertAlmostEqual(V.dot(sample - eye, right), V.dot(corner - eye, right))
                    self.assertGreaterEqual(shifted_depth, 0.499)
                    projected_x.append(0.875 * V.dot(sample - eye, right) / shifted_depth)
        self.assertLess(min(original_depths), 0.0)
        self.assertGreater(max(original_depths), 0.50)
        self.assertGreater(min(projected_x), 1.15)

    def test_voluntary_home_lines_leave_a_pending_wake_clear_and_respect_sight(self):
        player = NS(GetGame=lambda: "game")
        actor = object()
        pending, home, ready = True, True, True
        block_reason = "standing view blocked"
        queried, traces, delays = [], [], []
        partner = NS(HasPendingSharedWake=lambda: pending)
        ambient = ("morning", "night", "greeting", "married", "quiet_moment", "stealth_start")

        def room_reason(listener, speaker):
            queried.append((listener, speaker))
            return block_reason

        controller = NS(m_giftLine="gift_toast", CooldownReady=lambda key: ready,
                        SetCooldown=lambda *args: delays.append(args), Blocked=traces.append)
        bindings = dict(player=player, actor=actor, partner=partner, StrLen=len,
                        PHEActivities=NS(AtHome=lambda *args: home),
                        PHEVoice=NS(IsAmbientPresentation=lambda category: category in ambient),
                        PHEHomeArea=NS(Get=lambda game: NS(WakeRoomBlockReason=room_reason)))

        def held(category):
            return run(COMPANION, "HoldsHomeAmbient", controller, dict(bindings, category=category))

        for category in ("morning", "greeting", "quiet_moment", "married", "gift", "gift_toast", "affection"):
            self.assertTrue(held(category), category)
        self.assertFalse(held("v_hurt"))
        self.assertFalse(held("stealth_start"))
        self.assertEqual(queried, [])
        self.assertIn("shared morning", traces[-1])
        pending = False
        self.assertTrue(held("morning"))
        self.assertEqual(queried, [(player, actor)])
        self.assertIn("standing view blocked", traces[-1])
        self.assertEqual(delays, [("h10_ambient_sight", 2.0)])
        ready = False
        self.assertTrue(held("gift"))
        self.assertEqual(len(queried), 1)
        home = False
        self.assertFalse(held("morning"))
        home, ready = True, True
        block_reason = ""
        self.assertFalse(held("morning"))

    def test_arrival_greeting_is_cleared_before_the_shared_wake_can_finish_in_the_same_tick(self):
        anchor = "let partner: ref<PHEPartner> = PHEPartner.Get(game);"
        tick = COMPANION.split(anchor + "\n    if IsDefined(partner) {", 1)[1]
        branch = "if IsDefined(partner) {" + tick.split("PHEActivities.Get(game).Tick(player);", 1)[0]
        source = "func ArrivalTick() -> Void {" + branch + "}"
        controller = NS(m_greetPending=True, m_tickCount=250)
        pending, completed, home = True, False, True
        greeting_during_partner_tick = []

        def finish_wake(*args):
            nonlocal pending
            greeting_during_partner_tick.append(controller.m_greetPending)
            pending = False

        partner = NS(HasPendingSharedWake=lambda: pending, CompletedSharedMorningToday=lambda: completed,
                     Tick=finish_wake)
        bindings = dict(player=object(), withV=True, partner=partner,
                        PHEActivities=NS(AtHome=lambda *args: home))
        run(source, "ArrivalTick", controller, bindings)
        self.assertEqual(greeting_during_partner_tick, [False])

        controller.m_greetPending, controller.m_tickCount, completed = True, 1, True
        run(source, "ArrivalTick", controller, bindings)
        self.assertFalse(controller.m_greetPending, "reloading a completed H10 morning is not a fresh arrival")
        controller.m_greetPending, controller.m_tickCount = True, 250
        run(source, "ArrivalTick", controller, bindings)
        self.assertTrue(controller.m_greetPending, "a later real reunion remains eligible")
        controller.m_tickCount, home = 1, False
        run(source, "ArrivalTick", controller, bindings)
        self.assertTrue(controller.m_greetPending, "arrival greetings outside H10 retain their existing behavior")

    def test_completed_shared_morning_replaces_the_ambient_morning_even_after_reload(self):
        tick = function_body(COMPANION, "TickPartnerTalk")
        branch = tick[tick.index("if hour >= 6 && hour < 10"):tick.index("// The night runs")]
        source = "func MorningTick() -> Void {" + branch + "}"
        played = []
        completed = True
        partner = NS(CompletedSharedMorningToday=lambda: completed)
        controller = NS(m_morningDay=0, TrySpeak=lambda *args: (played.append(args), True)[1])
        args = dict(hour=8, day=70, panam=object(), player=object(), partner=partner)
        run(source, "MorningTick", controller, args)
        self.assertEqual(controller.m_morningDay, 71)
        self.assertEqual(played, [])
        controller.m_morningDay = 0
        completed = False
        run(source, "MorningTick", controller, args)
        self.assertEqual(controller.m_morningDay, 71)
        self.assertEqual(len(played), 1)

    def test_short_distance_through_a_wall_is_not_a_shared_morning(self):
        # A wall can split the native outline internally. Both exact positions
        # can belong to the room while the actor is stranded on a separate floor island.
        player = NS(GetGame=lambda: "game", GetWorldPosition=EngineVector)
        actor = NS(GetWorldPosition=lambda: EngineVector(2.0, 3.0, 0.1))
        inside, hit_wall = True, True
        feet = []

        def inside_room(point, boundary, height):
            feet.append(point)
            return inside or point.x == 0.0

        def raycast(start, end, group, output):
            self.assertEqual(group, "Static")
            self.assertAlmostEqual(start.z, 1.50)
            self.assertAlmostEqual(end.z, 1.60)
            return hit_wall

        spatial = NS(SyncRaycastByCollisionGroup=raycast)
        home = NS(RoomBoundary=lambda *args: True)
        bindings = dict(player=player, actor=actor, Vector4=EngineVector, AbsF=abs,
                        GameInstance=NS(GetSpatialQueriesSystem=lambda game: spatial))
        bindings["PHEHomeArea"] = NS(
            ContainsPolygon=inside_room,
            HasStandingSight=lambda system, listener, speaker: run(
                HOME, "HasStandingSight", None, dict(bindings, spatial=system, listener=listener, speaker=speaker)))
        def reason():
            return run(HOME, "WakeRoomBlockReason", home, bindings)

        self.assertIn("standing view", reason())
        self.assertEqual(len(feet), 2)
        hit_wall = False
        self.assertEqual(reason(), "")
        inside = False
        self.assertIn("inside H10", reason())
        home.RoomBoundary = lambda *args: False
        self.assertIn("room is unavailable", reason())

    def test_sleeping_pose_uses_only_the_nearby_validated_standing_aisle(self):
        aisle = V()
        floor_point = V(0, 0, 0.135)
        lying_in_bed = V(0.36, 1.32, 0.40)
        bed_transform = object()
        player = NS(GetGame=lambda: "game", GetEntityID=lambda: 11, GetWorldPosition=lambda: lying_in_bed)
        transform_loaded = True
        ground = NS(status="OK", point=floor_point)

        def resolve_marker(game, marker, output):
            self.assertEqual(marker, ("#mq000_01_sm_apartment", 11))
            return transform_loaded

        def transform_point(transform, point):
            self.assertAlmostEqual(point.x, -3.77453)
            self.assertAlmostEqual(point.y, -2.79919)
            return aisle

        def find_floor(desired, distance, character):
            self.assertIs(desired, aisle)
            self.assertIs(character, player)
            return ground

        read_aisle = "func ReadBedAisle() -> Bool {" + function_body(HOME, "ReadBedAisle") + "}"
        bindings = dict(player=player, navigation=NS(FindPointInSphereForCharacter=find_floor), knownAisle=aisle,
                        GameInstance=NS(GetNodeTransform=resolve_marker), Transform=NS(TransformPoint=transform_point),
                        ResolveNodeRefWithEntityID=lambda ref, entity: (ref, entity), CreateNodeRef=str,
                        Vector4=EngineVector, worldNavigationRequestStatus=NS(OK="OK"),
                        PHELog=NS(Trace=lambda game, label, message: None))
        bindings["PHEHomeArea"] = NS(ReadBedAisle=lambda *args: run(read_aisle, "ReadBedAisle", None, bindings))

        self.assertIs(run(BED_AISLE, "ReadBedWakeOrigin", None, bindings), floor_point)
        self.assertFalse(run(BED_AISLE, "ReadBedWakeOrigin", None, dict(bindings, navigation=None)))
        ground.point = V(0, 0, 0.5)
        self.assertFalse(run(BED_AISLE, "ReadBedWakeOrigin", None, bindings))
        ground.point = floor_point
        player.GetWorldPosition = lambda: V(0, 3, 0)
        self.assertFalse(run(BED_AISLE, "ReadBedWakeOrigin", None, bindings))
        player.GetWorldPosition = lambda: lying_in_bed
        transform_loaded = False
        self.assertFalse(run(BED_AISLE, "ReadBedWakeOrigin", None, bindings))

    def test_night_credit_requires_the_original_h10_actors_room_route_once_per_day(self):
        player, original = object(), NS(GetEntityID=lambda: 91)
        resident = NS(GetEntityID=lambda: 92)
        near_bed, in_home, connected = True, False, False
        observed = original
        credited, settled = [], []
        facts = {}
        floor = NS(SharesBedFloor=lambda *args: connected)
        activities = NS(OnBedSleep=lambda *args: settled.append(args))
        relationship = NS(IsCold=lambda: False, OnSleptTogether=lambda: credited.append(True))
        receiver = NS(GetGameInstance=lambda: "game", BedSleepCompanion=lambda player: observed,
                      GameMinute=lambda: 7 * 1440 + 410, Fact=lambda name: facts.get(name, 0),
                      SetFactValue=lambda name, value: facts.update({name: value}),
                      MorningCompleted=lambda day: False, Log=lambda message: None)
        bindings = dict(
            player=player, elapsed=7200.0, PHEPartner=NS(SharedBedSleepMinutes=lambda elapsed: 120),
            PHEStandaloneCompanion=NS(Get=lambda game: NS(Actor=lambda: original)),
            PHEHomeArea=NS(NearNativeBed=lambda player: near_bed, Get=lambda game: floor),
            PHEActivities=NS(AtHome=lambda player: in_home, Get=lambda game: activities),
            PHERelationship=NS(Get=lambda game: relationship), GetPlayer=lambda game: player,
            IntToString=str,
        )
        # The runner has no REDscript integer modulo or division. The fixture
        # always sleeps 120 minutes, ending on calendar day seven.
        record_source = (PARTNER.replace("IntToString(minutes / 60)", '"2"')
                         .replace("IntToString(minutes % 60)", '"0"').replace("wakeAt / 1440", "7"))
        receiver.RecordSharedSleep = lambda panam, minutes, wake_at, native_bed, shared_night: run(
            record_source, "RecordSharedSleep", receiver, dict(bindings, panam=panam, minutes=minutes,
                                                        wakeAt=wake_at, nativeBed=native_bed, sharedNight=shared_night))

        def sleep(actor):
            return run(PARTNER, "CompleteBedSleep", receiver, dict(bindings, recorded=actor))

        self.assertTrue(sleep(original))
        self.assertEqual(credited, [], "known native H10 bed with unavailable room does not grant credit")
        self.assertTrue(receiver.m_pendingWake)
        self.assertIs(receiver.m_wakeSpeaker, original)
        self.assertEqual(len(settled), 1)
        connected = True
        self.assertTrue(sleep(original))
        self.assertTrue(sleep(original))
        self.assertEqual(len(credited), 1, "the reachable original companion earns one daily credit")
        self.assertEqual(facts["phe_shared_sleep_reward_day"], 8)
        connected = False
        in_home, near_bed = True, False
        self.assertFalse(sleep(resident), "a replacement cannot inherit the original bed observation")
        facts.clear()
        observed = resident
        self.assertTrue(sleep(resident))
        self.assertEqual(len(credited), 2, "a separately observed native resident keeps existing credit")
        facts.clear()
        observed = original
        in_home = False
        self.assertTrue(sleep(original))
        self.assertEqual(len(credited), 3, "other beds keep their existing credit")

    def test_bed_credit_checks_the_actors_floor_path_to_the_validated_aisle(self):
        source = "func SharesBedFloor() -> Bool {"
        source += function_body(HOME, "SharesBedFloor").replace("let aisle: Vector4;", "let aisle = knownAisle;")
        source += "}"
        aisle, root = EngineVector(), EngineVector(2, 0)
        ground = NS(status="OK", point=EngineVector(2, 0, 0.135))
        aisle_valid, route_found = True, True
        visited = []
        actor = NS(IsAttached=lambda: True, GetWorldPosition=lambda: root)
        reader = NS(RoomBoundary=lambda *args: True)
        player = NS(GetGame=lambda: "game")
        nav = NS(FindPointInSphereForCharacter=lambda *args: ground)
        reader.RoomPath = lambda game, nav, actor, start, target, room, height, ignore_vehicles: (
            visited.append((start, target)), route_found)[1]
        bindings = dict(actor=actor, player=player, knownAisle=aisle,
                        GameInstance=NS(GetAINavigationSystem=lambda game: nav),
                        PHEHomeArea=NS(ReadBedWakeOrigin=lambda *args: aisle_valid),
                        worldNavigationRequestStatus=NS(OK="OK"), Vector4=EngineVector)

        def verified():
            return run(source, "SharesBedFloor", reader, bindings)

        self.assertTrue(verified())
        self.assertEqual(visited, [(ground.point, aisle)])
        route_found = False
        self.assertFalse(verified())
        ground.point = EngineVector(2, 0, 1.0)
        self.assertFalse(verified())
        self.assertEqual(len(visited), 2, "a distant snapped floor never reaches the route query")
        aisle_valid = False
        self.assertFalse(verified())

    def test_original_h10_morning_waits_for_facing_or_seven_eligible_samples(self):
        receiver = NS(GetGameInstance=lambda: "game", m_h10WakeLookTicks=0)
        forward = V(-1, 0)
        ready = True
        traces = []
        camera = NS(GetActiveCameraWorldTransform=lambda view: ready, GetActiveCameraForward=lambda: forward)
        bindings = dict(panam=NS(GetWorldPosition=lambda: EngineVector(2, 0)),
                        GameInstance=NS(GetCameraSystem=lambda game: camera),
                        Transform=NS(GetPosition=lambda view: V(0, 0, 1.5)),
                        Vector4=NS(Length=V.length, Normalize=V.normalize, Dot=V.dot),
                        PHELog=NS(Trace=lambda *args: traces.append(args[-1])))

        def wait():
            return run(PARTNER, "WaitForH10WakeLook", receiver, bindings)

        self.assertTrue(wait())
        forward = V(1, 0)
        self.assertFalse(wait(), "turning toward Panam releases the first line immediately")
        forward = V(-1, 0)
        self.assertEqual([wait() for _ in range(6)], [True] * 6)
        self.assertFalse(wait(), "continued free gameplay eventually releases the first line")
        self.assertEqual(len(traces), 1)
        receiver.m_h10WakeLookTicks = 0
        ready = False
        self.assertFalse(wait(), "an unavailable camera leaves delivery to the existing wake path")

    def test_missing_navigation_does_not_delay_a_nearby_awake_companion(self):
        log = []
        player = NS(GetGame=lambda: "game", GetWorldPosition=EngineVector)
        actor = NS(GetWorldPosition=lambda: EngineVector(2.5, 0))
        bindings = dict(player=player, actor=actor, underSleepScreen=False,
                        GameInstance=NS(GetAINavigationSystem=lambda game: None),
                        Vector4=EngineVector, AbsF=abs, PHEHomeWakePlacement=PLAN,
                        PHELog=NS(Trace=lambda *args: log.append(args[-1])))

        self.assertEqual(run(WAKE_PREFLIGHT, "FindWakePlacement", None, bindings), PLAN.Normal)
        self.assertEqual(log, [])
        actor.GetWorldPosition = lambda: EngineVector(2.51, 0)
        self.assertEqual(run(WAKE_PREFLIGHT, "FindWakePlacement", None, bindings), PLAN.Retry)
        self.assertEqual(log, ["H10 wake planner: navigation system unavailable."])

    def test_sleep_screen_widens_wake_start_distance_while_awake_keeps_six_metres(self):
        player = NS(GetGame=lambda: "game", GetWorldPosition=EngineVector)
        actor = NS(GetWorldPosition=lambda: EngineVector(9.5, 0))
        bindings = dict(player=player, actor=actor, underSleepScreen=False,
                        GameInstance=NS(GetAINavigationSystem=lambda game: None),
                        PHEHomeArea=NS(ReadBedWakeOrigin=lambda *a: True),
                        Vector4=EngineVector, AbsF=abs, PHEHomeWakePlacement=PLAN,
                        PHELog=NS(Trace=lambda *args: None))
        self.assertEqual(run(WAKE_PREFLIGHT, "FindWakePlacement", None, bindings), PLAN.Normal)
        bindings["underSleepScreen"] = True
        self.assertEqual(run(WAKE_PREFLIGHT, "FindWakePlacement", None, bindings), PLAN.Retry)
        actor.GetWorldPosition = lambda: EngineVector(12.1, 0)
        self.assertEqual(run(WAKE_PREFLIGHT, "FindWakePlacement", None, bindings), PLAN.Normal)

    def test_delayed_h10_floor_confirmation_grants_sleep_credit_once_on_wake(self):
        floor_shared = False
        in_room = True
        near_exit = False
        raw_aisle = EngineVector(0.0, 0.0, 0.0)
        player = NS(GetGame=lambda: "game", GetWorldPosition=lambda: EngineVector(5.0, 0.0, 0.0))
        actor = NS(IsAttached=lambda: True, GetEntityID=lambda: 91, GetWorldPosition=lambda: EngineVector(1.0, 1.0, 0.0))
        nav = NS(FindPointInSphereForCharacter=lambda pt, r, who: NS(status="ok", point=pt))
        floor_src = (
            "func ActorSharesH10BedFloor() -> Bool {"
            + function_body(HOME, "ActorSharesH10BedFloor")
            .replace("let rawAisle: Vector4;", "let rawAisle = knownAisle;")
            .replace("let room: array<Vector4>;\n    let height: Float;", "let room = [];\n    let height = 3.0;")
            + "}"
        )
        home = NS(
            Contains=lambda p: in_room,
            RoomBoundary=lambda p, r, h: True,
            RoomPath=lambda g, n, a, s, t, r, h, ig: floor_shared,
        )
        home_bindings = dict(
            player=player, actor=actor, knownAisle=raw_aisle,
            IsDefined=lambda x: x is not None,
            PHEHomeArea=NS(NearExit=lambda p: near_exit, ReadBedAisle=lambda p, a: True),
            GameInstance=NS(GetAINavigationSystem=lambda g: nav),
            worldNavigationRequestStatus=NS(OK="ok"),
            NotEquals=lambda a, b: a != b, Equals=lambda a, b: a == b,
            Vector4=EngineVector,
        )
        self.assertFalse(run(floor_src, "ActorSharesH10BedFloor", home, home_bindings))
        floor_shared = True
        self.assertTrue(run(floor_src, "ActorSharesH10BedFloor", home, home_bindings),
                        "V standing 5 m away from the bed aisle inside H10 still earns floor credit once Panam is connected")
        in_room = False
        self.assertFalse(run(floor_src, "ActorSharesH10BedFloor", home, home_bindings))

        credits = []
        facts = dict(phe_morning_completed_day=0, phe_mornings_together=0, phe_shared_sleep_reward_day=0, phe_morning_after_day=0)
        activities = NS(OnMorningCompleted=lambda day: None, ArmBeforeWeGo=lambda day, actor: credits.append(("bwg", day, actor)), ArmCampBeforeWeGo=lambda day, actor: None)
        rel = NS(OnMorningTogether=lambda: None, OnSleptTogether=lambda: credits.append(("slept",)))
        partner = NS(
            GetGameInstance=lambda: "game",
            m_pendingWake=True, m_pendingWakeActor=91, m_pendingWakeMinute=2880,
            m_pendingWakeNeedsFloorCredit=True,
            m_talkKind="morning", m_talkSpeaker=actor, m_talkDay=3, m_talkActor=91,
            m_talkFulfillsCampMorning=False, m_activityToken=0, m_talkRaidToken=0,
            m_eveningRaidToken=0, m_playingJobScene=0, m_talkingAboutJob=0,
            m_talkJobTopic="", m_talkCampTopic="", m_talkCampNight=0,
            m_pendingAffectionResponse=-1, m_talk=[], m_lineStarted=False,
            ClearWake=lambda: setattr(partner, "m_pendingWake", False),
            CloseMorning=lambda state: None, Log=lambda msg: None,
            Fact=lambda name: facts.get(name, 0),
            SetFactValue=lambda name, value: facts.update({name: value}),
            Today=lambda: 2,
        )
        finish_body = function_body(PARTNER, "FinishTalk")
        morning_block = (
            finish_body.split('else if Equals(kind, n"morning") {', 1)[1]
            .split('} else if Equals(kind, n"owe_open") {', 1)[0]
            .replace("talkDay > 0 ? talkDay : this.Today() + 1", "talkDay")
            .replace("this.m_pendingWakeMinute / 1440 + 1", "bedDay")
        )
        morning_src = (
            "func FinishMorningTalk() -> Void {\n"
            "let campMorning = false;\n"
            "let talkDay = this.m_talkDay;\n"
            "let talkActor = this.m_talkActor;\n"
            + morning_block
            + "\n}"
        )
        finish_bindings = dict(
            player=player, game="game", bedDay=3,
            IsDefined=lambda x: x is not None, Equals=lambda a, b: a == b, NotEquals=lambda a, b: a != b,
            ArraySize=len, ArrayClear=list.clear, NameToString=str,
            GameInstance=NS(FindEntityByID=lambda g, aid: actor if aid == 91 else None),
            GetPlayer=lambda g: player,
            PHEPartner=NS(IsRoadsideTalk=lambda k: False),
            PHEHomeArea=NS(Get=lambda g: NS(ActorSharesH10BedFloor=lambda p, a: run(floor_src, "ActorSharesH10BedFloor", home, home_bindings))),
            PHERelationship=NS(Get=lambda g: rel),
            PHEActivities=NS(Get=lambda g: activities),
            gameJournalEntryState=NS(Succeeded="ok"),
        )
        in_room, floor_shared = True, False
        run(morning_src, "FinishMorningTalk", partner, finish_bindings)
        self.assertEqual(credits, [("bwg", 3, 91)])
        self.assertEqual(facts["phe_shared_sleep_reward_day"], 0)
        floor_shared = True
        partner.m_pendingWake = True
        partner.m_talkKind = "morning"
        partner.m_talkDay = 3
        partner.m_talkActor = 91
        run(morning_src, "FinishMorningTalk", partner, finish_bindings)
        self.assertIn(("slept",), credits)
        self.assertEqual(facts["phe_shared_sleep_reward_day"], 3)
        partner.m_pendingWake = True
        partner.m_talkKind = "morning"
        run(morning_src, "FinishMorningTalk", partner, finish_bindings)
        self.assertEqual([c for c in credits if c == ("slept",)], [("slept",)], "confirmed sleep credit never duplicates")


if __name__ == "__main__":
    unittest.main()
