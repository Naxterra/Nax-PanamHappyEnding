"""Regression checks for evidence and the persistent post-job dialogue cursor."""
from types import SimpleNamespace as NS
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_shared_job_reactions import DEPOT, PARTNER, run


JOBS = (DEPOT / "PHEJobs.reds").read_text(encoding="utf-8-sig")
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
        self.actor = NS(GetEntityID=lambda: 17)
        self.menu = NS(CanOfferConversation=lambda: True)
        self.lines = {0: ["opening"], 2: ["reply A", "ending A"], 3: ["reply B", "ending B"]}
        self.state = NS(m_jobReaction=None, m_jobTalkSequence=6, m_lastDiscussedJob=5,
                        m_jobTalkMinute=200, m_jobTalkActor=17, m_jobTalkPhase=1, m_jobTalkCursor=0,
                        m_playingJobScene=6, m_talkActor=17, m_lineStarted=True, m_lineRequest=10,
                        m_jobTalkRetryAt=0.0, m_talk=[], Cut=[], Started=[],
                        GetGameInstance=lambda: "game", Fact=lambda name: 6, GameMinute=lambda: 201,
                        Log=lambda message: None)
        self.state.JobSceneLines = lambda phase: self.lines[phase]
        self.state.JobSceneReady = lambda: True
        self.state.RecentJobReceipt = self.recent
        self.state.CanChooseJobReply = lambda player, actor: self.state.m_jobTalkPhase == 1 and self.recent(actor)
        self.state.CheckpointJobSceneLine = lambda: self.checkpoint()
        self.state.DropTalk = lambda reason, native: self.state.Cut.append(native)
        self.state.FinishTalk = lambda: self.state.Cut.append("finished")
        self.state.StartJobScene = lambda actor: self.state.Started.append((self.state.m_jobTalkPhase, actor))
        self.bindings = dict(PHEConfig=NS(Get=lambda game: NS(partnerJobs=True)),
                             PHECompanionMenu=NS(Get=lambda game: self.menu), IntToString=str,
                             ArraySize=len, ArrayErase=lambda items, index: items.pop(index))

    def recent(self, actor):
        return run(PARTNER, "RecentJobReceipt", self.state, self.bindings | dict(panam=actor))

    def choose(self, first=True, actor=None):
        return run(PARTNER, "ChooseJobReply", self.state,
                   self.bindings | dict(player=object(), actor=actor or self.actor, first=first))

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

    def test_defer_keeps_the_receipt_without_starting_a_reply_or_marking_it_heard(self):
        self.state.CanChooseJobReply = lambda player, actor: False
        self.assertFalse(self.choose())
        self.assertTrue(run(PARTNER, "DeferJobReply", self.state,
                           self.bindings | dict(player=object(), actor=self.actor)))
        self.assertEqual(self.state.m_jobTalkPhase, 4)
        self.assertEqual(self.state.m_lastDiscussedJob, 5)
        self.assertEqual(self.state.m_jobTalkSequence, 6)
        self.assertFalse(self.choose())
        self.assertEqual(self.state.Started, [])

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


if __name__ == "__main__":
    unittest.main()

