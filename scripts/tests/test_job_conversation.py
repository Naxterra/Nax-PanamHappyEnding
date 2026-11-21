"""Regression checks for evidence and the persistent post-job dialogue cursor."""
from types import SimpleNamespace as NS
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body
from test_shared_job_reactions import DEPOT, PARTNER, run


JOBS = (DEPOT / "PHEJobs.reds").read_text(encoding="utf-8-sig")
ACTIVITIES = (DEPOT / "PHEActivities.reds").read_text(encoding="utf-8-sig")
CONTEXT = NS(Unknown=0, Quiet=1, Fight=2, Hurt=3)


class JobEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.witness = NS(combat=False)
        run(JOBS, "ResetTalk", self.witness, {})

    def sample(self, now, health, combat=False):
        run(JOBS, "ObserveTalk", self.witness, dict(now=now, health=health, combat=combat, MaxF=max))

    def context(self):
        return run(JOBS, "TalkContext", self.witness, dict(PHEJobTalkContext=CONTEXT))

    def test_quiet_requires_a_sustained_unique_observation(self):
        for now in (10, 12, 14):
            self.sample(now, 100)
        self.assertEqual(self.context(), CONTEXT.Unknown)
        self.sample(16, 100)
        self.assertEqual(self.context(), CONTEXT.Quiet)
        self.witness.combat = True
        self.assertEqual(self.context(), CONTEXT.Unknown, "a broad combat reading must not give a quiet story")
        self.sample(18, 80, combat=True)
        self.assertEqual(self.context(), CONTEXT.Fight)

    def test_a_health_drop_counts_only_from_a_fresh_sample_during_combat(self):
        self.sample(8, 70)
        self.sample(12, 20, combat=True)
        self.assertEqual(self.context(), CONTEXT.Fight, "a missed or ambiguous scan breaks the comparison")
        self.sample(14, 51)
        self.sample(16, 32)
        self.assertEqual(self.context(), CONTEXT.Fight, "health lost outside combat must not establish a fight injury")
        self.sample(18, 50)
        self.sample(20, 35, combat=True)
        self.assertEqual(self.context(), CONTEXT.Hurt)
        run(JOBS, "ResetTalk", self.witness, {})
        self.sample(22, 30, combat=True)
        self.assertEqual(self.context(), CONTEXT.Fight, "a replacement companion cannot inherit the old sample")

    def test_sustained_combat_can_establish_a_gradual_drop_but_a_gap_resets_the_peak(self):
        self.sample(10, 55, combat=True)
        self.sample(12, 45, combat=True)
        self.sample(16, 30, combat=True)
        self.assertEqual(self.context(), CONTEXT.Fight)
        self.sample(18, 55, combat=True)
        self.sample(20, 45, combat=True)
        self.sample(22, 30, combat=True)
        self.assertEqual(self.context(), CONTEXT.Hurt)


class JobReplyTests(unittest.TestCase):
    def setUp(self):
        self.actor = NS(GetEntityID=lambda: 17, GetWorldPosition=lambda: self.position)
        self.position = 100.0
        self.player = NS(GetWorldPosition=lambda: self.position)
        self.plan = NS(m_phase=0, m_kind="", m_sequence=1)
        self.plan.Active = lambda: run(ACTIVITIES, "Active", self.plan, {})
        self.plan.AwaitingRaidCelebration = lambda: run(ACTIVITIES, "AwaitingRaidCelebration", self.plan, {})
        self.plan.RaidCelebrationPending = lambda token: run(
            ACTIVITIES, "RaidCelebrationPending", self.plan, dict(token=token))
        self.menu = NS(CanOfferConversation=lambda: True)
        self.lines = {0: ["opening"], 2: ["reply A", "ending A"], 3: ["reply B", "ending B"]}
        self.state = NS(m_jobReaction=None, m_jobTalkSequence=6, m_lastDiscussedJob=5,
                        m_jobTalkMinute=200, m_jobTalkActor=17, m_jobTalkPhase=1, m_jobTalkCursor=0,
                        m_playingJobScene=6, m_talkActor=17, m_lineStarted=True, m_lineRequest=10,
                        m_jobTalkRetryAt=0.0, m_talk=[], Cut=[], Started=[],
                        GetGameInstance=lambda: "game", Fact=lambda name: 6, GameMinute=lambda: 201,
                        Now=lambda: 0.0, ReadyToTalk=lambda actor: True, WaitingForRoadsideChoice=lambda: False, WaitingForOweChoice=lambda: False, WaitingForChoice=lambda: False,
                        CanStartConversation=lambda player, actor: True, CasualTalkPair=lambda player, actor: True,
                        Cold=lambda: False, OutOfCombat=lambda player: True, Log=lambda message: None)
        self.state.JobSceneLines = lambda phase: self.lines[phase]
        self.state.JobSceneReady = lambda: True
        self.state.RecentJobReceipt = self.recent
        self.state.WaitingForJobReply = lambda: run(PARTNER, "WaitingForJobReply", self.state, self.bindings)
        self.state.JobConversationBlocked = lambda player: run(
            PARTNER, "JobConversationBlocked", self.state, self.bindings | dict(player=player))
        self.state.CanChooseJobReply = lambda player, actor: self.run_dialogue("CanChooseJobReply", player, actor)
        self.state.CheckpointJobSceneLine = lambda: self.checkpoint()
        self.state.DropTalk = lambda reason, native: self.state.Cut.append(native)
        self.state.FinishTalk = lambda: self.state.Cut.append("finished")
        self.state.StartJobScene = lambda actor: self.state.Started.append((self.state.m_jobTalkPhase, actor))
        config = NS(partnerJobs=True, companionVoice=True, partnerTalk=True, everydayTalk=True,
                    partnerPresentation=True, packLines=True)
        self.bindings = dict(
            PHEConfig=NS(Get=lambda game: config), PHEActivities=NS(Get=lambda game: self.plan),
            PHEStandaloneCompanion=NS(Get=lambda game: NS(Actor=lambda: self.actor)),
            PHECompanionMenu=NS(Get=lambda game: self.menu),
            PHECompanion=NS(Get=lambda game: NS(QuietReason=lambda *args: "")),
            PHEVoice=NS(Get=lambda game: NS(IsBusy=lambda: False)), NPCPuppet=NS(IsInCombat=lambda actor: False),
            PHETowerArrival=NS(MarkerPosition=lambda: 0.0), Vector4=NS(Distance=lambda a, b: abs(a - b)),
            StrLen=len, IntToString=str, ArraySize=len, ArrayErase=lambda items, index: items.pop(index),
        )
        self.bindings["PHEPartner"] = NS(InCampArrivalArea=lambda player: run(
            PARTNER, "InCampArrivalArea", self.state, self.bindings | dict(player=player)))

    def run_dialogue(self, name, player, actor):
        return run(PARTNER, name, self.state, self.bindings | dict(player=player, actor=actor))

    def recent(self, actor):
        return run(PARTNER, "RecentJobReceipt", self.state, self.bindings | dict(panam=actor))

    def choose(self, first=True, actor=None):
        return run(PARTNER, "ChooseJobReply", self.state,
                   self.bindings | dict(player=self.player, actor=actor or self.actor, first=first))

    def checkpoint(self):
        return run(PARTNER, "CheckpointJobSceneLine", self.state, self.bindings)

    def pause(self, playing, outcome):
        voice = NS(IsBusy=lambda: playing, OutcomeOf=lambda request: outcome)
        run(PARTNER, "PauseJobScene", self.state, self.bindings | dict(voice=voice))

    def test_only_the_original_live_receipt_can_select_either_reply(self):
        self.assertFalse(self.choose(actor=NS(GetEntityID=lambda: 18)))
        self.assertEqual(self.state.m_jobTalkPhase, 1)
        self.menu.CanOfferConversation = lambda: False
        self.assertFalse(self.choose())
        self.menu.CanOfferConversation = lambda: True
        for first, expected in ((True, 2), (False, 3)):
            with self.subTest(first=first):
                self.state.m_jobTalkPhase = 1
                self.state.m_jobTalkCursor = 9
                self.assertTrue(self.choose(first))
                self.assertEqual(self.state.m_jobTalkPhase, expected)
                self.assertEqual(self.state.m_jobTalkCursor, 0)
                self.assertEqual(self.state.Started[-1], (expected, self.actor))
                self.assertFalse(self.choose())
        self.state.m_jobTalkPhase = 1
        self.state.GameMinute = lambda: 260
        self.assertFalse(self.choose())

    def test_speak_tick_does_not_route_a_valid_job_into_the_generic_active_plan_drop(self):
        speak = function_body(PARTNER, "SpeakTalk")
        job_guard = speak[speak.index("if this.m_playingJobScene > 0"):speak.index("if this.m_talkFulfillsCampMorning && this.m_talkDay")]
        generic_guard = speak[speak.index("// Post-job scenes"):speak.index("    if !this.OutOfCombat(player)")]
        path = "func BeforeLine() -> Bool {" + job_guard + generic_guard + "return true;}"
        self.plan.m_phase, self.plan.m_kind = 12, "raid"
        self.state.m_talkKind = "casual_chat"
        self.state.m_talkingAboutJob = 0
        self.state.DropTalk = lambda reason: self.state.Cut.append(reason)
        self.state.PauseJobScene = lambda voice: self.state.Cut.append("saved checkpoint")
        playback = PARTNER.replace("this.m_lineStarted ? this.m_lineRequest : 0", "line_request")
        self.state.JobScenePlayingContext = lambda player, actor: run(
            playback, "JobScenePlayingContext", self.state, self.bindings | dict(player=player, actor=actor, line_request=10))
        bindings = self.bindings | dict(player=self.player, original=self.actor,
                                        config=self.bindings["PHEConfig"].Get("game"), voice=object())
        self.assertTrue(run(path, "BeforeLine", self.state, bindings))
        self.assertEqual(self.state.Cut, [])
        self.position = 40.0
        self.assertIsNone(run(path, "BeforeLine", self.state, bindings))
        self.assertEqual(self.state.Cut, ["saved checkpoint"])
        self.position = 100.0
        self.state.OutOfCombat = lambda player: False
        self.assertIsNone(run(path, "BeforeLine", self.state, bindings))
        self.assertEqual(self.state.Cut, ["saved checkpoint", "saved checkpoint"])
        self.state.OutOfCombat = lambda player: True
        self.state.m_playingJobScene = 0
        self.assertIsNone(run(path, "BeforeLine", self.state, bindings))
        self.assertEqual(self.state.Cut[-1], "the optional conversation lost its context")

    def test_defer_keeps_the_receipt_without_starting_a_reply_or_marking_it_heard(self):
        self.state.CanChooseJobReply = lambda player, actor: False
        self.assertFalse(self.choose())
        self.assertTrue(run(PARTNER, "DeferJobReply", self.state,
                           self.bindings | dict(player=self.player, actor=self.actor)))
        self.assertEqual(self.state.m_jobTalkPhase, 4)
        self.assertEqual(self.state.m_lastDiscussedJob, 5)
        self.assertEqual(self.state.m_jobTalkSequence, 6)
        self.assertFalse(self.choose())
        self.assertEqual(self.state.Started, [])

    def test_raid_completion_opens_debrief_without_cancelling_the_camp_plan(self):
        self.plan.m_kind = "raid"
        self.plan.m_phase = 11
        self.state.m_jobTalkPhase = 0
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [])
        self.plan.m_phase = 12
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [(0, self.actor)])
        self.assertFalse(run(PARTNER, "CanStartCasualTalk", self.state,
                             self.bindings | dict(player=self.player, panam=self.actor)))
        self.state.m_jobTalkPhase = 1
        self.assertTrue(self.run_dialogue("HasJobReplyPage", self.player, self.actor))
        self.assertTrue(self.choose(first=False))
        self.assertEqual(self.plan.m_phase, 12)

    def test_camp_arrival_hides_the_pending_reply_and_pauses_playback_at_the_same_boundary(self):
        self.plan.m_kind = "raid"
        self.plan.m_phase = 12
        self.position = 40.0
        self.assertTrue(self.state.WaitingForJobReply())
        self.assertFalse(self.run_dialogue("HasJobReplyPage", self.player, self.actor))
        self.assertFalse(self.choose())
        self.assertFalse(self.run_dialogue("DeferJobReply", self.player, self.actor))
        self.position = 40.01
        self.assertTrue(self.run_dialogue("HasJobReplyPage", self.player, self.actor))
        self.assertTrue(self.choose())
        self.state.m_jobTalkCursor = 1
        # The guard runner has no ternary syntax. Supply the unchanged audio
        # request expression as a fixture and execute the actual context guard.
        playback = PARTNER.replace("this.m_lineStarted ? this.m_lineRequest : 0", "line_request")
        bindings = self.bindings | dict(player=self.player, actor=self.actor, line_request=10)
        self.assertTrue(run(playback, "JobScenePlayingContext", self.state, bindings))
        self.position = 40.0
        self.assertFalse(run(playback, "JobScenePlayingContext", self.state, bindings))
        self.state.Started.clear()
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [])
        self.position = 40.01
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [(2, self.actor)])
        self.assertEqual(self.state.m_jobTalkCursor, 1)

    def test_tick_job_conversation_yields_to_other_pending_choice_windows(self):
        self.state.m_jobTalkPhase = 0
        self.state.WaitingForChoice = lambda: True
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [])
        self.state.WaitingForChoice = lambda: False
        self.run_dialogue("TickJobConversation", self.player, self.actor)
        self.assertEqual(self.state.Started, [(0, self.actor)])
        self.state.m_jobTalkPhase = 1
        self.plan.m_phase = 0
        self.state.WaitingForOweChoice = lambda: True
        self.assertFalse(self.run_dialogue("HasJobReplyPage", self.player, self.actor))
        self.state.WaitingForOweChoice = lambda: False
        self.assertTrue(self.run_dialogue("HasJobReplyPage", self.player, self.actor))

    def test_pause_before_confirmation_retries_only_the_unheard_line(self):
        self.choose(first=False)
        self.state.m_talk = self.lines[3][:]
        self.pause(playing=True, outcome=1)
        self.assertEqual(self.state.m_jobTalkCursor, 0)
        self.assertEqual(self.state.Cut, [True])
        self.pause(playing=False, outcome=1)
        self.assertEqual(self.state.m_jobTalkCursor, 1)
        self.assertEqual(self.state.m_talk, ["ending B"])
        self.assertEqual(self.state.m_lastDiscussedJob, 5)
        self.state.m_lineStarted = True
        self.pause(playing=False, outcome=1)
        self.assertEqual(self.state.m_jobTalkCursor, 2)
        self.assertEqual(self.state.Cut, [True, True, "finished"])

    def test_an_ended_line_cannot_advance_the_wrong_job_or_branch(self):
        self.choose(first=True)
        self.state.m_talk = ["ending A"]
        self.assertFalse(self.checkpoint())
        self.state.m_talk = self.lines[2][:]
        self.state.m_playingJobScene = 5
        self.assertFalse(self.checkpoint())
        self.state.m_playingJobScene = 6
        self.state.m_talkActor = 22
        self.assertFalse(self.checkpoint())
        self.assertEqual(self.state.m_jobTalkCursor, 0)


class JobWitnessContinuityTests(unittest.TestCase):
    def test_record_witness_preserves_combat_and_talk_across_brief_scan_gap(self):
        depot = Path(__file__).resolve().parents[2] / "panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEJobs.reds"
        jobs_src = depot.read_text(encoding="utf-8-sig")
        seen = NS(
            hash=700, actor=101, seenAt=10.0, site=(0.0, 0.0, 0.0), siteSeenAt=10.0,
            seconds=7.0, combat=True, poi=True, poiVariant=1, poiPhase=0,
            talk="fight", talkCandidate=True,
            ResetTalk=lambda: setattr(seen, "talk", ""),
        )
        obs = []
        jobs = NS(
            m_seen=[seen], m_talkCandidate=None, m_talkAmbiguous=False,
            GetGameInstance=lambda: "game",
            Witness=lambda h: seen if h == seen.hash else None,
        )
        bindings = dict(
            hash=700, now=50.0, combat=False, poi=True, variant=1, phase=0, talkCandidate=False,
            player=NS(GetWorldPosition=lambda: (20.0, 0.0, 0.0)),
            panam=NS(GetEntityID=lambda: 101),
            Vector4=NS(Distance=lambda a, b: ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5),
            MinF=min, ArraySize=len, EntityID=NS(ToDebugString=str),
            PHEActivities=NS(Get=lambda g: NS(ObserveArrival=lambda *a: obs.append(a))),
            PHELog=NS(Trace=lambda *a: None),
        )
        from test_shared_job_reactions import run
        run(jobs_src, "RecordWitness", jobs, bindings)
        self.assertTrue(seen.combat, "brief scan gap on same actor within 180s and 120m retains combat flag")
        self.assertEqual(seen.seconds, 7.0)
        self.assertEqual(seen.talk, "fight")

        bindings["now"] = 260.0
        run(jobs_src, "RecordWitness", jobs, bindings)
        self.assertFalse(seen.combat, "expired sight resets prior witness state")
        self.assertEqual(seen.talk, "")

    def test_observe_refreshes_active_poi_and_uses_combat_talk_range(self):
        depot = Path(__file__).resolve().parents[2] / "panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEJobs.reds"
        body = function_body(depot.read_text(encoding="utf-8-sig"), "Observe")
        self.assertIn("IsDefined(known as JournalPointOfInterestMappin)", body)
        self.assertIn("if combat { talkRange = 25.0; }", body)


if __name__ == "__main__":
    unittest.main()

