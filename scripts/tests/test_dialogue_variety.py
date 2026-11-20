"""Check dialogue availability, history and actual speaker plans without launching the game."""
import json
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body
from test_shared_job_reactions import run


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "panam-happy-ending/source"
SCRIPTS = SOURCE / "resources/r6/scripts/PanamHappyEnding"
COMPANION = (SCRIPTS / "PHECompanion.reds").read_text(encoding="utf-8")
PARTNER = (SCRIPTS / "PHEPartner.reds").read_text(encoding="utf-8")
RIDE = (SCRIPTS / "PHERoadsideRide.reds").read_text(encoding="utf-8")


class AmbientHistoryTests(unittest.TestCase):
    def setUp(self):
        self.minute = 123
        self.request = 11
        self.state = NS(
            GetGameInstance=lambda: "game", AmbientMinute=lambda: self.minute,
            m_ambientTopics=[], m_ambientHeardAt=[], m_fieldAmbientTopic="city",
            m_fieldCategory="dir_city", m_fieldRequest=11,
        )
        self.state.RememberAmbientTopic = self.remember
        self.bindings = {
            "IsNameValid": bool,
            "ArraySize": len,
            "ArrayFindFirst": lambda items, item: items.index(item) if item in items else -1,
            "ArrayPush": lambda items, item: items.append(item),
            "ArrayErase": lambda items, index: items.pop(index),
            "ArrayClear": lambda items: items.clear(),
            "PHEVoice": NS(Get=lambda game: NS(CurrentRequest=lambda: self.request)),
        }

    def remember(self, topic):
        return run(COMPANION, "RememberAmbientTopic", self.state, self.bindings | {"topic": topic})

    def fresh(self, topic):
        return run(COMPANION, "AmbientTopicFresh", self.state, self.bindings | {"topic": topic})

    def outcome(self, category, confirmed):
        history = function_body(COMPANION, "OnLineOutcome").split("let cooldown", 1)[0]
        run("func History() {" + history + "}", "History", self.state,
            self.bindings | {"category": category, "confirmed": confirmed})

    def test_failed_or_foreign_request_does_not_mark_a_topic_heard(self):
        self.outcome("dir_tease", True)
        self.request = 12
        self.outcome("dir_city", True)
        self.assertTrue(self.fresh("city"))
        self.request = 11
        self.outcome("dir_city", False)
        self.assertTrue(self.fresh("city"))
        self.assertEqual(self.state.m_fieldAmbientTopic, "")

    def test_confirmed_topic_survives_restore_and_reopens_at_boundary(self):
        self.outcome("dir_city", True)
        self.assertFalse(self.fresh("city"))
        for name in ("m_ambientTopics", "m_ambientHeardAt"):
            self.assertIn("persistent let " + name, COMPANION)
        saved = json.loads(json.dumps([self.state.m_ambientTopics, self.state.m_ambientHeardAt]))
        self.state.m_ambientTopics, self.state.m_ambientHeardAt = saved
        self.minute = 302
        self.assertFalse(self.fresh("city"))
        self.minute = 303
        self.assertTrue(self.fresh("city"))
        self.minute = 122
        self.assertTrue(self.fresh("city"))

    def test_history_keeps_newly_refreshed_topic_when_at_capacity(self):
        for index in range(64):
            self.remember(str(index))
        self.minute += 1
        self.remember("0")
        self.remember("64")
        self.assertFalse(self.fresh("0"))
        self.assertTrue(self.fresh("1"))
        self.assertFalse(self.fresh("64"))
        self.assertEqual(len(self.state.m_ambientTopics), 64)
        self.assertEqual(len(self.state.m_ambientHeardAt), 64)


class CampConversationTests(unittest.TestCase):
    def setUp(self):
        self.day = 4
        self.hour = 23
        self.invitation = 0
        self.paused = False
        self.indoors = False
        self.place = "camp"
        self.distance = 2.0
        self.player = NS(GetWorldPosition=lambda: 0.0)
        self.actor = NS(GetWorldPosition=lambda: self.distance, GetEntityID=lambda: 144)
        self.config = NS(companionVoice=True, partnerEvenings=True, partnerTalk=True, everydayTalk=True, partnerJobs=True)
        self.flags = NS(lover=True, tower=False, talking=False, cold=False, busy=False, combat=False, plan=False)
        self.state = NS(
            GetGameInstance=lambda: "game", Hour=lambda: self.hour, Today=lambda: self.day,
            m_lastCasualChatNight=0, Fact=lambda key: self.jobs if key == "phe_jobs_together" else self.invitation,
            Cold=lambda: self.flags.cold, m_talkingAboutJob=0, m_talkJobTopic="",
            m_talkCampTopic="", m_talkCampNight=0,
            m_jobReaction=None, m_jobTalkSequence=6, m_jobTalkActor=144, m_jobTalkMinute=295, m_lastDiscussedJob=0,
            m_jobTalkPhase=0, JobSceneReady=lambda: False,
            m_lastJobTopic="", m_lastJobTopicMinute=0, GameMinute=lambda: self.minute,
            IsTalking=lambda: self.flags.talking, OutOfCombat=lambda player: not self.flags.combat,
            CasualTalkPair=lambda player, actor: player is self.player and actor is self.actor,
            ReadyToTalk=lambda actor: True, CampTopicFresh=lambda topic, night: True,
            StartTalk=self.start_talk,
        )
        self.jobs = 6
        self.minute = 300
        self.lines = ["panam-opening", "v-reply"]
        self.started = []
        self.bindings = {
            "player": self.player, "panam": self.actor,
            "Vector4": NS(Distance=lambda a, b: abs(a - b)),
            "NPCPuppet": NS(IsInCombat=lambda actor: self.flags.combat),
            "PHEActivities": NS(Get=lambda game: NS(Active=lambda: self.flags.plan)),
            "PHEDirector": NS(Place=lambda player: self.place, PlaceCamp=lambda: "camp",
                              PlaceBadlands=lambda: "badlands", PlaceHome=lambda: "home",
                              Raining=lambda game: self.paused),
            "PHEConfig": NS(Get=lambda game: self.config),
            "PHEPartner": NS(IsPartner=lambda game: self.flags.lover, AwaitingTowerReunion=lambda game: self.flags.tower,
                             IsJobTalkTopic=lambda topic: run(PARTNER, "IsJobTalkTopic", self.state, {"topic": topic}),
                             IsRoadsideTalk=lambda kind: run(PARTNER, "IsRoadsideTalk", self.state, {
                                 "kind": kind, "NameToString": str, "StrBeginsWith": str.startswith})),
            "PHECompanion": NS(Get=lambda game: NS(QuietReason=lambda player: "native call" if self.paused else "")),
            "PHEVoice": NS(Get=lambda game: NS(IsBusy=lambda: self.flags.busy), Usable=lambda game, lines: self.lines),
            "PHEVoiceBank": NS(Category=lambda topic: ["panam-opening", "v-reply"]),
            "StrLen": len, "ArraySize": len,
            "IsEntityInInteriorArea": lambda player: self.indoors,
        }
        self.state.CampNight = lambda: run(PARTNER, "CampNight", self.state, {})
        self.state.CanStartConversation = lambda player, panam: run(
            PARTNER, "CanStartConversation", self.state, self.bindings | dict(player=player, panam=panam))
        self.state.CanStartCasualTalk = lambda player, panam: self.available(player=player, panam=panam)
        self.state.CanDiscussTopic = lambda player, topic, panam: self.offered(topic, player=player, panam=panam)
        self.state.HasRecentSharedJob = lambda panam, topic: run(
            PARTNER, "HasRecentSharedJob", self.state, self.bindings | {"panam": panam, "topic": topic})
        self.state.RecentJobReceipt = lambda panam: run(
            PARTNER, "RecentJobReceipt", self.state, self.bindings | {"panam": panam})

    def start_talk(self, kind, actor, lines):
        self.started.append((kind, actor, lines))
        self.flags.talking = True

    def available(self, **overrides):
        return run(PARTNER, "CanStartCasualTalk", self.state, self.bindings | overrides)

    def offered(self, topic, **overrides):
        return run(PARTNER, "CanDiscussTopic", self.state, self.bindings | {"topic": topic} | overrides)

    def test_same_night_spans_midnight_and_scheduled_conversation_has_priority(self):
        self.assertTrue(self.offered("camp_stars"))
        self.invitation = 5
        self.assertFalse(self.offered("camp_stars"))
        self.hour, self.day = 1, 5
        self.assertFalse(self.offered("camp_stars"))
        self.config.partnerEvenings = False
        self.assertTrue(self.offered("camp_stars"))
        self.state.m_lastCasualChatNight = 5
        self.assertFalse(self.offered("camp_stars"))
        self.hour = 4
        self.assertEqual(self.state.CampNight(), 0)
        self.hour = 19
        self.assertTrue(self.offered("camp_stars"))

    def test_mood_current_speaker_combat_and_other_plans_gate_choices(self):
        self.assertFalse(self.available(panam=object()))
        for flag in ("cold", "combat", "plan", "talking", "tower"):
            with self.subTest(flag=flag):
                setattr(self.flags, flag, True)
                self.assertFalse(self.available())
                setattr(self.flags, flag, False)

    def test_selection_rechecks_native_activity_and_refuses_a_partial_voice_plan(self):
        args = self.bindings | {"topic": "camp_stars"}
        self.flags.busy = True
        self.assertTrue(self.available(), "playing a field line should not reorder the menu")
        self.assertFalse(run(PARTNER, "StartCasualTalk", self.state, args))
        self.flags.busy = False
        self.distance = 4.0
        self.assertFalse(self.available())
        self.distance = 2.0
        self.paused = True
        self.assertFalse(run(PARTNER, "StartCasualTalk", self.state, args))
        self.paused = False
        self.lines = ["panam-opening"]
        self.assertFalse(run(PARTNER, "StartCasualTalk", self.state, args))
        self.assertEqual(self.started, [])
        self.assertEqual(self.state.m_lastCasualChatNight, 0)
        self.lines = ["panam-opening", "v-reply"]
        self.assertTrue(run(PARTNER, "StartCasualTalk", self.state, args))
        self.assertEqual(self.started, [("casual_chat", self.actor, self.lines)])
        self.assertEqual(self.state.m_talkCampNight, 5)
        self.assertEqual(self.state.m_lastCasualChatNight, 0)

    def test_running_exchange_keeps_its_actor_when_v_steps_out_of_menu_range(self):
        self.actor.IsAttached = lambda: True
        self.actor.IsDead = lambda: False
        self.distance = 4.0
        env = self.bindings | {
            "GetMountedVehicle": lambda actor: None,
            "ScriptedPuppet": NS(IsDefeated=lambda actor: False),
            "PHEStandaloneCompanion": NS(Get=lambda game: NS(Actor=lambda: self.actor)),
        }
        self.assertTrue(run(PARTNER, "CasualTalkPair", self.state, env))
        self.assertFalse(self.available(), "the four-metre position is only valid after starting")
        voice = function_body(PARTNER, "SpeakTalk")
        self.assertIn(") > 10.0", voice)
        self.assertIn("this.WaitForTalkContext(", voice)
        self.assertIn("now - this.m_talkAwaySince > 60.0", function_body(PARTNER, "WaitForTalkContext"))

    def test_between_lines_native_menu_and_phone_resume_without_dropping_the_talk(self):
        time = NS(now=100.0)
        preemption = NS(quiet="")
        preemption.QuietReason = lambda player: preemption.quiet
        dropped = []
        self.state.m_talkKind = "casual_chat"
        self.state.m_talkAwaySince = 0.0
        self.state.Now = lambda: time.now
        self.state.DropTalk = dropped.append
        self.state.WaitForTalkContext = lambda timeout: run(
            PARTNER, "WaitForTalkContext", self.state, {"timeoutReason": timeout})
        args = self.bindings | {"companion": preemption, "PHECompanion": NS(
            IsMenuOrPhoneReason=lambda reason: run(COMPANION, "IsMenuOrPhoneReason", None, {"reason": reason}))}

        for native_ui in ("a menu is open", "a phone call is active"):
            with self.subTest(native_ui=native_ui):
                self.state.m_talkAwaySince = 0.0
                preemption.quiet = native_ui
                time.now = 100.0
                self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
                self.assertEqual(self.state.m_talkAwaySince, 100.0)
                time.now = 159.0
                self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
                preemption.quiet = ""
                self.assertFalse(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
                self.assertEqual(dropped, [])

        preemption.quiet = "a menu is open"
        time.now = 161.0
        self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
        self.assertEqual(len(dropped), 1)

        preemption.quiet = "another scene is using Panam"
        self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
        self.assertEqual(dropped[-1], "native activity took priority")
        self.state.m_talkKind = "evening"
        self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
        self.assertEqual(len(dropped), 2)

        self.state.m_talkKind = "roadside_invite"
        preemption.quiet = "a phone call is active"
        self.assertTrue(run(PARTNER, "YieldTalkBetweenLines", self.state, args))
        self.assertEqual(dropped[-1], "native activity took priority at the roadside stop")

    def test_optional_stars_are_unavailable_indoors_or_in_rain_but_trains_remain(self):
        self.state.CampTopicFresh = lambda topic, night: True
        self.place = "badlands"
        self.assertTrue(self.offered("camp_stars"))
        self.paused = True
        self.assertFalse(self.offered("camp_stars"))
        self.assertTrue(self.offered("camp_trains"))
        self.paused = False
        self.indoors = True
        for self.place in ("badlands", "camp"):
            self.assertFalse(self.offered("camp_stars"))
            self.assertTrue(self.offered("camp_trains"))
        self.indoors = False
        self.place = "home"
        self.assertFalse(self.offered("camp_stars"))
        self.assertTrue(self.offered("camp_trains"))
        self.place = "city"
        self.assertFalse(self.offered("camp_trains"))
        self.assertFalse(self.offered("unsupported"))

    def test_scheduled_and_optional_talk_share_topics_but_only_optional_consumes_choice(self):
        completion = function_body(PARTNER, "FinishTalk")
        history = "if Equals(this.m_talkCampTopic" + completion.split("if Equals(this.m_talkCampTopic", 1)[1]
        history = history.split("this.m_talkRaidToken = 0;", 1)[0]
        for speaker_kind in ("evening", "casual_chat"):
            with self.subTest(kind=speaker_kind):
                self.state.m_lastCasualChatNight = 0
                self.state.m_talkCampTopic = "camp_stars"
                self.state.m_talkCampNight = 5
                run("func History() {" + history + "}", "History", self.state, {"kind": speaker_kind})
                self.assertEqual(self.state.m_starsHeardNight, 5)
                self.assertEqual(self.state.m_lastCasualChatNight, 5 if speaker_kind == "casual_chat" else 0)
                self.assertEqual(self.state.m_talkCampNight, 0)

    def test_the_credit_path_binds_the_latest_gig_to_the_actual_owned_actor(self):
        source = function_body(PARTNER, "RecordSharedJob").split("this.CancelJobReaction", 1)[0]
        self.state.SetFactValue = lambda key, value: setattr(self, "jobs", value)
        env = self.bindings | {
            "category": "partner_job_gig", "speaker": self.actor, "actor": 144, "context": "Unknown",
            "PHEStandaloneCompanion": NS(Get=lambda game: NS(Actor=lambda: self.actor)),
        }
        run("func Capture() {" + source + "}", "Capture", self.state, env)
        self.assertEqual(self.state.m_jobTalkActor, 144)
        self.assertEqual(self.jobs, 7)
        self.assertTrue(self.offered("job_chat_thanks"))
        run("func Capture() {" + source + "}", "Capture", self.state, env | {"actor": 145})
        self.assertEqual(self.jobs, 8)
        self.assertFalse(self.offered("job_chat_thanks"), "the newer job cannot inherit the previous actor")

    def test_after_job_topics_require_the_participating_actor_and_latest_job(self):
        self.hour = 15
        self.place = "city"
        topic = "job_chat_thanks"
        self.assertTrue(self.available())
        self.assertTrue(self.offered(topic))
        self.assertFalse(self.offered(topic, panam=NS(GetEntityID=lambda: 145)))
        self.jobs = 7
        self.assertFalse(self.offered(topic))
        self.jobs = 6
        self.minute = 354
        self.assertTrue(self.offered(topic))
        self.minute = 355
        self.assertFalse(self.offered(topic))
        self.minute = 294
        self.assertFalse(self.offered(topic))

    def test_job_choices_wait_for_the_pending_job_reaction(self):
        self.state.m_jobReaction = object()
        for topic in ("job_chat_thanks", "job_chat_tease"):
            with self.subTest(topic=topic):
                self.assertFalse(self.offered(topic))
                args = self.bindings | {"topic": topic}
                self.assertFalse(run(PARTNER, "StartCasualTalk", self.state, args))
        self.state.m_jobReaction = None
        self.assertTrue(self.offered("job_chat_thanks"))
        self.assertTrue(self.offered("job_chat_tease"))

    def test_completion_consumes_only_the_spoken_jobs_choice(self):
        args = self.bindings | {"topic": "job_chat_thanks"}
        self.assertTrue(run(PARTNER, "StartCasualTalk", self.state, args))
        self.assertEqual(self.state.m_talkingAboutJob, 6)
        self.assertEqual(self.state.m_lastDiscussedJob, 0)
        self.jobs = self.state.m_jobTalkSequence = 7
        completion = function_body(PARTNER, "FinishTalk")
        history = "if Equals(this.m_talkCampTopic" + completion.split("if Equals(this.m_talkCampTopic", 1)[1]
        history = history.split("this.m_talkRaidToken = 0;", 1)[0]
        run("func History() {" + history + "}", "History", self.state, {"kind": "casual_chat"})
        self.assertEqual(self.state.m_lastDiscussedJob, 6)
        self.assertFalse(self.offered("job_chat_thanks"))
        self.assertTrue(self.offered("job_chat_tease"))
        self.state.m_lastDiscussedJob = 7
        self.assertFalse(self.offered("job_chat_tease"))
        self.assertEqual(self.state.m_lastCasualChatNight, 0)

    def test_post_job_choices_use_voiced_v_lines_and_indexed_panam_replies(self):
        categories = json.loads((SOURCE / "voice/selection.json").read_text(encoding="utf-8"))["categories"]
        face = (SCRIPTS / "PHEPartnerPresentationBank.reds").read_text(encoding="utf-8")
        bank = SOURCE / "resources/r6/audioware/PanamHappyEnding"
        after_fight = {entry["string_id"] for entry in categories["after_fight"]}
        self.assertEqual(len(after_fight), 6)
        self.assertIn("1752977084250714112", after_fight)
        voice_bank = (SCRIPTS / "PHEVoiceBank.reds").read_text(encoding="utf-8")
        after_fight_bank = voice_bank.split('if Equals(name, n"after_fight")', 1)[1].split("\n    }", 1)[0]
        self.assertIn('"1752977084250714112"', after_fight_bank)
        self.assertNotIn('"1791369425094201348"', after_fight_bank)
        self.assertFalse(after_fight & {entry["string_id"] for entry in categories["job_chat_tease"]})
        for topic, speaker_id, reply_id in (
            ("job_chat_thanks", "1882434479258726400", "1775177777418670080"),
            ("job_chat_tease", "1782254292790202368", "1791369425094201348"),
        ):
            with self.subTest(topic=topic):
                first, reply = categories[topic]
                self.assertEqual(first["speaker"], "v")
                self.assertEqual(first["string_id"], speaker_id)
                self.assertEqual(reply["string_id"], reply_id)
                self.assertNotIn("speaker", reply)
                for suffix in ("", "_m"):
                    self.assertTrue((bank / f"phe_vo_{speaker_id}{suffix}.ogg").is_file())
                self.assertIn(f'"{reply_id}"', face)

    def test_recordings_use_both_speakers_and_exist_in_the_shipped_bank(self):
        categories = json.loads((SOURCE / "voice/selection.json").read_text(encoding="utf-8"))["categories"]
        # Check exact extracted lines, roles and both plans' installed audio targets.
        for topic, original, expected in (
            ("camp_stars", categories["evening_talk_2"][2:7], ["panam", "v", "panam", "v", "panam"]),
            ("camp_trains", categories["evening_talk_3"][:6], ["panam", "panam", "v", "panam", "v", "panam"]),
        ):
            with self.subTest(topic=topic):
                lines = categories[topic]
                self.assertEqual(lines, original)
                self.assertEqual([row.get("speaker", "panam") for row in lines], expected)
                for row in lines:
                    audio = SOURCE / "resources/r6/audioware/PanamHappyEnding" / ("phe_vo_" + row["string_id"] + ".ogg")
                    self.assertTrue(audio.is_file(), audio)


class RoadsideRideTests(unittest.TestCase):
    def setUp(self):
        self.point = 0.0
        self.speed = 10.0
        self.car = NS(GetEntityID=lambda: 1, IsAttached=lambda: True,
                      GetWorldPosition=lambda: self.point, GetCurrentSpeed=lambda: self.speed)
        self.player = NS(GetWorldPosition=lambda: self.point)
        self.actor = NS(GetWorldPosition=lambda: self.point)
        self.drive = NS(m_actor=self.actor, m_vehicle=self.car, m_sampleAt=0.0, m_vehiclePoint=0.0,
                        m_previousSpeed=10.0, m_wasPaused=False, m_movingSeconds=0.0, m_distance=0.0,
                        m_exitAt=0.0, m_parked=False, m_onFootAt=0.0, m_ready=False)
        self.mounts = [self.car, self.car]
        self.bindings = {
            "game": "game", "player": self.player, "actor": self.actor,
            "GetMountedVehicle": lambda puppet: self.mounts[0 if puppet is self.player else 1],
            "PHERoadsideRide": NS(Occupies=lambda game, puppet, vehicle: vehicle in self.mounts,
                                  OpenBadlands=lambda game, player, actor: True),
            "AbsF": abs, "MaxF": max, "Vector4": NS(Distance=lambda a, b: abs(a - b)),
        }

    def observe(self, now, point, paused=False, exit_finished=True):
        self.point = point
        return run(RIDE, "Observe", self.drive, self.bindings | {
            "now": now, "paused": paused, "exitFinished": exit_finished})

    def test_call_keeps_earned_distance_without_crediting_the_pause_or_resume(self):
        for now in range(1, 4):
            self.assertTrue(self.observe(now, now * 10.0, paused=now == 2))
        self.assertEqual(self.drive.m_distance, 10.0)
        self.assertEqual(self.drive.m_movingSeconds, 1.0)
        self.assertTrue(self.observe(4, 40.0))
        self.mounts[1] = NS(GetEntityID=lambda: 2)
        self.assertFalse(self.observe(5, 50.0, paused=True))

    def test_dismount_waits_for_a_real_stop_and_both_actors(self):
        for now in range(1, 4):
            self.assertTrue(self.observe(now, now * 10.0))
        self.speed = 0.7
        self.mounts[0] = None
        self.assertTrue(self.observe(4, 31.0))
        self.assertFalse(self.drive.m_ready)
        self.speed = 0.0
        self.assertTrue(self.observe(5, 31.2))
        self.assertFalse(self.drive.m_ready)
        self.mounts[1] = None
        self.assertTrue(self.observe(6, 31.2))
        self.assertTrue(self.observe(7, 31.2))
        self.assertTrue(run(RIDE, "CanOffer", self.drive, {"actor": self.actor, "now": 7.0}))
        self.assertFalse(run(RIDE, "CanOffer", self.drive, {"actor": object(), "now": 7.0}))
        self.assertFalse(run(RIDE, "CanOffer", self.drive, {"actor": self.actor, "now": 34.1}))
        self.speed = 1.0
        self.assertFalse(self.observe(8, 32.0))

    def test_coasting_beyond_the_exit_grace_clears_the_ride(self):
        for now in range(1, 4):
            self.assertTrue(self.observe(now, now * 10.0))
        self.speed = 0.8
        self.mounts = [None, None]
        for now in range(4, 10):
            self.assertTrue(self.observe(now, 30.0 + (now - 3) * 0.8))
        self.assertFalse(self.observe(10, 30.0 + 7 * 0.8))

    def test_only_the_successfully_returned_actor_opens_the_closing_line_window(self):
        actor = NS(GetEntityID=lambda: 7)
        owner = NS(Actor=lambda: actor)
        bindings = {"PHEStandaloneCompanion": NS(Get=lambda game: owner)}
        for identity, completed in [(7, True), (7, False), (8, True)]:
            with self.subTest(identity=identity, completed=completed):
                state = NS(m_roadsideHolding=True, m_roadsideReturned=False, m_roadsideUntil=45.0, m_roadsideChoices=False,
                           GetGameInstance=lambda: "game", IsTalking=lambda: False, Now=lambda: 81.0)
                state.ClearRoadside = lambda: run(PARTNER, "ClearRoadside", state, {})
                run(PARTNER, "OnRoadsideHoldReturn", state, bindings | {"id": identity, "completed": completed})
                self.assertFalse(state.m_roadsideHolding)
                eligible = identity == 7 and completed
                self.assertEqual(state.m_roadsideReturned, eligible)
                self.assertEqual(state.m_roadsideUntil, 93.0 if eligible else 0.0)


if __name__ == "__main__":
    unittest.main()
