"""Replay lost-question/menu and chatter interruptions from the shipped guards.

Native rendering, acting and lip synchronization remain game acceptance items.
"""
import json
import importlib.util
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
MENU = (DEPOT / 'PHECompanionMenu.reds').read_text(encoding='utf-8-sig')
COMPANION = (DEPOT / 'PHECompanion.reds').read_text(encoding='utf-8-sig')
ACTIVITIES = (DEPOT / 'PHEActivities.reds').read_text(encoding='utf-8-sig')
BANK = (DEPOT / 'PHEVoiceBank.reds').read_text(encoding='utf-8-sig')


class ReplyAvailabilityTests(unittest.TestCase):
    def setUp(self):
        self.now = 100.0
        self.state = NS(Now=lambda: self.now, m_roadsideChoices=True, m_roadsideUntil=190.0,
            m_roadsideChoiceSeconds=25.0, m_roadsideChoiceSample=0.0,
            m_roadsideChoiceVisible=False, m_roadsideChoiceSeen=False, m_roadsideNight=5,
            m_lastRoadsideNight=0, m_roadsideQuietUntil=0.0)
        self.logs = []
        self.state.Log = self.logs.append
        self.state.WaitingForRoadsideChoice = lambda: run(PARTNER, 'WaitingForRoadsideChoice', self.state, {})
        self.state.ClearRoadside = lambda: run(PARTNER, 'ClearRoadside', self.state, {})

    def observe(self, now, visible):
        self.now = now
        run(PARTNER, 'ObserveRoadsideChoicePage', self.state, dict(visible=visible, MaxF=max))

    def test_hidden_page_does_not_consume_reply_time_and_long_gaps_are_not_visible_time(self):
        self.observe(100, False)
        self.observe(145, False)
        self.assertEqual(self.state.m_roadsideChoiceSeconds, 25.0)
        self.observe(145.1, True)
        self.observe(145.2, True)
        self.assertAlmostEqual(self.state.m_roadsideChoiceSeconds, 24.9)
        # A menu, pause or stopped update must not charge its entire absence.
        self.observe(165, True)
        self.assertAlmostEqual(self.state.m_roadsideChoiceSeconds, 24.9)
        self.assertTrue(self.state.WaitingForRoadsideChoice())
        self.assertEqual(len(self.logs), 1, 'one page receipt per exchange')
        self.assertEqual(self.state.m_lastRoadsideNight, 5)

    def test_looking_away_and_back_preserves_remaining_time_but_does_not_reset_it(self):
        self.observe(100, True)
        self.observe(100.5, True)
        self.observe(100.6, False)
        self.observe(120, False)
        self.observe(120.1, True)
        self.observe(120.6, True)
        self.assertAlmostEqual(self.state.m_roadsideChoiceSeconds, 24.0)

    def test_visible_reading_budget_expires_once_without_a_reply_or_reward(self):
        self.observe(100, True)
        for index in range(1, 51):
            self.observe(100 + index * 0.5, True)
        self.assertFalse(self.state.WaitingForRoadsideChoice())
        self.assertFalse(self.state.m_roadsideChoices)
        self.assertEqual(self.state.m_roadsideChoiceSeconds, 0.0)
        self.assertTrue(run(PARTNER, 'RoadsideAmbientCoolingDown', self.state, {}))
        self.observe(126, True)
        self.assertEqual(len(self.logs), 2)
        self.now = 425.0
        self.assertFalse(run(PARTNER, 'RoadsideAmbientCoolingDown', self.state, {}))

    def test_unseen_exchange_still_has_a_finite_stop_deadline(self):
        self.observe(190, False)
        self.assertTrue(self.state.WaitingForRoadsideChoice())
        self.observe(190.001, True)
        self.assertFalse(self.state.WaitingForRoadsideChoice())
        self.assertEqual(self.state.m_roadsideChoiceSeconds, 25.0)
        self.assertEqual(self.state.m_lastRoadsideNight, 0, 'an unseen reply page does not spend future rides this night')
        # The next partner tick removes the expired transient reservation.
        prefix = function_body(PARTNER, 'TickRoadside').split('let actor = owner.Actor();', 1)[0]
        self.state.GetGameInstance = lambda: 'game'
        self.state.m_roadside = object()
        self.state.m_roadsideHolding = False
        run('func Expire() {' + prefix + '}}', 'Expire', self.state, dict(
            PHEStandaloneCompanion=NS(Get=lambda game: object())))
        self.assertIsNone(self.state.m_roadside)

    def test_invitation_requires_listener_gaze_native_priority_and_reopen_readiness(self):
        flags = NS(focused=True, free=True)
        menu = NS(m_listener=object(), m_reopenAt=99.0, m_waitForLookAway=False,
            Focused=lambda: flags.focused, NativeFree=lambda: flags.free, GetGameInstance=lambda: 'game')
        env = dict(EngineTime=NS(ToFloat=float), GameInstance=NS(GetSimTime=lambda game: self.now))
        ready = lambda: run(MENU, 'CanOfferConversation', menu, env)
        self.assertTrue(ready())
        for field in ('focused', 'free'):
            setattr(flags, field, False)
            self.assertFalse(ready())
            setattr(flags, field, True)
        for field, value in (('m_listener', None), ('m_reopenAt', 101.0), ('m_waitForLookAway', True)):
            old = getattr(menu, field)
            setattr(menu, field, value)
            self.assertFalse(ready())
            setattr(menu, field, old)
        # Execute the real invitation dispatch tail, not a test-only accept path.
        admission = 'let ride = owner.RoadsideRide();' + function_body(PARTNER, 'TickRoadside').split('let ride = owner.RoadsideRide();', 1)[1]
        events = []
        actor = object()
        self.state.CampNight = lambda: 5
        self.state.RoadsideOfferReady = lambda: True
        self.state.CanStartCasualTalk = lambda *a: True
        self.state.ReadyToTalk = lambda *a: True
        self.state.RoadsideLines = lambda *a: ['invitation', 'old routes']
        self.state.StartTalk = lambda *a: events.append(a)
        ride = NS(CanOffer=lambda *a: True, StillAtStop=lambda *a: True)
        owner = NS(RoadsideRide=lambda: ride, Actor=lambda: actor, ConsumeRoadsideRide=lambda: events.append('consume'))
        env.update(game='game', player=object(), owner=owner, PHECompanionMenu=NS(Get=lambda game: NS(CanOfferConversation=ready)),
            PHEVoice=NS(Get=lambda game: NS(IsBusy=lambda: False)), PHEMotionSpeech=NS(Moving=lambda *a: False),
            PHECompanion=NS(Get=lambda game: NS(QuietReason=lambda *a: '')),
            PHEEpilogue=NS(Get=lambda game: NS(ReservesCommitmentControls=lambda *a: False)), StrLen=len)
        flags.focused = False
        run('func Admit() {' + admission + '}', 'Admit', self.state, env)
        self.assertEqual(events, [])
        flags.focused = True
        run('func Admit() {' + admission + '}', 'Admit', self.state, env)
        self.assertEqual(events, ['consume', ('roadside_invite', actor, ['invitation', 'old routes'])])


class ConversationContextTests(unittest.TestCase):
    def test_ordinary_chatter_cannot_interleave_an_ordered_exchange_or_pending_answer(self):
        flags = NS(talking=False, waiting=False, cooling=False)
        partner = NS(IsTalking=lambda: flags.talking, WaitingForRoadsideChoice=lambda: flags.waiting,
            WaitingForChoice=lambda: flags.waiting,
            RoadsideAmbientCoolingDown=lambda: flags.cooling, ReservesRoadsideAmbient=lambda *a: False)
        body = function_body(COMPANION, 'TrySpeak').split('let name:', 1)[0]
        env = dict(category='night', panam=object(),
            PHEPartner=NS(AwaitingTowerReunion=lambda game: False, Get=lambda game: partner),
            PHEStandaloneCompanion=NS(Get=lambda game: NS(RoadsideRide=lambda: None)),
            PHEVoice=NS(IsAmbientPresentation=lambda category: category == 'night'), NameToString=str)
        state = NS(GetGameInstance=lambda: 'game', Blocked=lambda *a: None)
        allowed = lambda: run('func Admit() {' + body + 'return true;}', 'Admit', state, env)
        self.assertTrue(allowed())
        flags.talking = True
        self.assertFalse(allowed())
        flags.talking, flags.waiting = False, True
        self.assertFalse(allowed())
        flags.waiting, flags.cooling = False, True
        self.assertFalse(allowed())
        env['category'] = 'v_hurt'
        self.assertTrue(allowed(), 'urgent injury reactions retain their separate native guards')

    def test_invitation_introduces_routes_before_both_voiced_reply_branches(self):
        categories = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text())['categories']
        intro = categories['roadside_invite']
        self.assertEqual([x['string_id'] for x in intro], ['1683550880178003968', '1989305535668441088'])
        self.assertTrue(all(x.get('speaker', 'panam') == 'panam' for x in intro))
        for kind in ('roadside_routes', 'roadside_hold', 'roadside_later'):
            self.assertEqual([x.get('speaker', 'panam') for x in categories[kind]], ['v', 'panam'])
        # Random ambient pools cannot use this promise without the job it answers.
        for category in ('night', 'quiet_moment', 'married'):
            self.assertNotIn('1775177777418670080', [x['string_id'] for x in categories[category]])
        self.assertIn('1775177777418670080', [x['string_id'] for x in categories['job_chat_thanks']])
        self.assertTrue(all('?' not in x.get('text', '') for x in categories['evening_invite']))
        self.assertTrue(all('drink' not in x.get('text', '').lower() for x in categories['evening_invite']))
        self.assertTrue(any('What do you want?' in x['text'] for x in categories['cold_meeting']))
        self.assertFalse(any('?' in x['text'] for x in categories['cold_greeting']))

    def test_waiting_for_choice_covers_all_five_pending_reply_menus(self):
        state_flags = NS(roadside=False, owe=False, job=False, bwg=False, road=False)
        activities = NS(WaitingForBeforeWeGoChoice=lambda: state_flags.bwg,
                        WaitingForMarriedRoadChoice=lambda: state_flags.road)
        partner = NS(
            GetGameInstance=lambda: 'game',
            WaitingForRoadsideChoice=lambda: state_flags.roadside,
            WaitingForOweChoice=lambda: state_flags.owe,
            HasJobReplyPage=lambda p: state_flags.job,
        )
        env = dict(GetPlayer=lambda g: object(), IsDefined=lambda x: x is not None,
                   PHEActivities=NS(Get=lambda g: activities))
        self.assertFalse(run(PARTNER, 'WaitingForChoice', partner, env))
        for field in ('roadside', 'owe', 'job', 'bwg', 'road'):
            setattr(state_flags, field, True)
            self.assertTrue(run(PARTNER, 'WaitingForChoice', partner, env), field)
            setattr(state_flags, field, False)
        tick_partner = function_body(COMPANION, 'TickPartnerTalk')
        self.assertIn('partner.WaitingForChoice()', tick_partner)
        try_speak = function_body(COMPANION, 'TrySpeak')
        self.assertIn('partner.WaitingForChoice()', try_speak)


class ActivityRetryTests(unittest.TestCase):
    def setUp(self):
        self.categories = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text())['categories']
        self.available = None
        self.bank = NS(Category=lambda category: [x['string_id'] for x in self.categories[category]])
        self.bank.ResumeFrom = lambda category, line: run(BANK, 'ResumeFrom', None, dict(category=category, line=line))
        self.state = NS(GetGameInstance=lambda: 'game')
        self.env = dict(PHEVoiceBank=self.bank, PHEVoice=NS(Usable=lambda game, lines:
            [x for x in lines if self.available is None or x in self.available]), ArraySize=len,
            ArrayFindFirst=lambda lines, line: lines.index(line) if line in lines else -1)
        self.state.ActivityResumeCursor = lambda category, cursor: run(
            PARTNER, 'ActivityResumeCursor', self.state, dict(self.env, category=category, cursor=cursor))

    def test_restored_replies_restart_with_their_prompt_without_replaying_unrelated_greetings(self):
        for category in ('home_evening', 'raid_prepare', 'quest_arrival', 'tower_catchup',
                         'date_beach_arrival', 'date_bar_arrival', 'date_finish', 'private_invite', 'private_after'):
            entries = self.categories[category]
            for cursor, entry in enumerate(entries):
                expected = next((i for i, x in enumerate(entries) if x['string_id'] == entry.get('resume_from')), cursor)
                with self.subTest(category=category, cursor=cursor):
                    self.assertEqual(self.state.ActivityResumeCursor(category, cursor), expected)
        self.available = {x['string_id'] for x in self.categories['home_evening'] if not x['string_id'].startswith('phe_new_')}
        self.assertEqual(self.state.ActivityResumeCursor('home_evening', 1), 1)
        self.assertEqual(self.state.ActivityResumeCursor('home_evening', 3), -1)

    def test_missing_prompt_and_invalid_cursor_cannot_start_a_bare_answer(self):
        self.available = {'phe_new_p19'}
        self.assertEqual(self.state.ActivityResumeCursor('date_finish', 0), -1)
        self.assertEqual(self.state.ActivityResumeCursor('date_finish', -1), -1)

    def test_refused_retry_retains_saved_cursor_then_confirmed_lines_advance_from_the_rewound_position(self):
        flags = NS(accept=False)
        activity = NS(m_talkActive=False, m_retryAt=0.0, m_cursor=2, m_kind='home', m_sequence=7,
            Now=lambda: 100, GetGameInstance=lambda: 'game', Active=lambda: True)
        self.state.StartActivityTalk = lambda *args: flags.accept
        env = dict(PHEPartner=NS(Get=lambda game: self.state), category='home_evening', actor=object())
        run(ACTIVITIES, 'Talk', activity, env)
        self.assertEqual(activity.m_cursor, 2)
        flags.accept = True
        run(ACTIVITIES, 'Talk', activity, env)
        self.assertTrue(activity.m_talkActive)
        self.assertEqual(activity.m_cursor, 1)
        run(ACTIVITIES, 'OnTalkLine', activity, dict(token=8))
        self.assertEqual(activity.m_cursor, 1, 'foreign callbacks cannot advance a retry')
        run(ACTIVITIES, 'OnTalkLine', activity, dict(token=7))
        self.assertEqual(activity.m_cursor, 2)

    def test_generator_rejects_forward_missing_and_nested_reply_anchors(self):
        spec = importlib.util.spec_from_file_location('voice_builder', ROOT / 'scripts/build-voice-bank.py')
        builder = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(builder)
        for entries in ([dict(string_id='a', resume_from='b'), dict(string_id='b')],
                        [dict(string_id='a'), dict(string_id='b', resume_from='absent')],
                        [dict(string_id='a'), dict(string_id='b', resume_from='a'), dict(string_id='c', resume_from='b')]):
            with self.subTest(entries=entries), self.assertRaises(SystemExit):
                builder.resume_anchors(dict(categories=dict(example=entries)), {'a', 'b', 'c'})

    def test_pack_filtered_saved_cursor_retries_three_times_then_cancels_without_speech(self):
        self.available = {'2025733367125372928'}
        now = NS(value=100.0)
        calls = []
        activity = NS(m_talkActive=False, m_retryAt=0.0, m_cursor=2, m_kind='raid', m_sequence=7,
            m_failures=0, Now=lambda: now.value, GetGameInstance=lambda: 'game', Active=lambda: True,
            Log=lambda text: calls.append('log'), Cancel=lambda: calls.append('cancel'), Hint=lambda text: calls.append('hint'))
        activity.OnTalkStopped = lambda token: run(ACTIVITIES, 'OnTalkStopped', activity, dict(token=token))
        self.state.StartActivityTalk = lambda *args: self.fail('invalid cursor must not submit speech')
        env = dict(PHEPartner=NS(Get=lambda game: self.state), category='raid_prepare', actor=object(), NameToString=str)
        for index in range(3):
            now.value = 100.0 + index * 31.0
            run(ACTIVITIES, 'Talk', activity, env)
            self.assertEqual(activity.m_failures, index + 1)
            self.assertEqual(activity.m_retryAt, now.value + 30.0)
            # A normal tick within the cooldown cannot consume another attempt.
            run(ACTIVITIES, 'Talk', activity, env)
            self.assertEqual(activity.m_failures, index + 1)
        self.assertEqual(calls, ['log', 'log', 'log', 'hint', 'cancel'])

    def test_roadside_subject_is_not_also_a_random_ambient_remark(self):
        categories = self.categories
        intro = {row['string_id'] for row in categories['roadside_invite']}
        ambient = {row['string_id'] for row in categories['dir_badlands']}
        self.assertTrue(ambient)
        self.assertFalse(ambient & intro)
        # Keep existing shared quiet performances, without recycling an ordered
        # exchange's opening as a location remark immediately beforehand.
        openers = {categories[name][0]['string_id'] for name in ('home_evening', 'commitment',
            'date_finish', 'private_invite', 'private_after', 'roadside_invite', 'tower_catchup')}
        self.assertFalse(ambient & openers)


class BeforeWeGoTests(unittest.TestCase):
    def test_short_context_dropout_does_not_spend_the_next_absence_window(self):
        clock = NS(now=100.0)
        state = NS(Now=lambda: clock.now, m_unavailableSince=0.0)

        def expired(at, present):
            clock.now = at
            return run(ACTIVITIES, 'BeforeWeGoContextExpired', state, {'inContext': present})

        self.assertFalse(expired(100.0, False))
        self.assertFalse(expired(106.0, True))
        self.assertFalse(expired(111.0, False))
        self.assertFalse(expired(122.999, False))
        self.assertTrue(expired(123.0, False))

    def test_departure_admits_the_checked_door_route_or_the_voiced_fallback(self):
        player, actor = object(), object()
        events = []
        state = NS(m_phase=61, CanChooseBeforeWeGo=lambda p, a: p is player and a is actor,
                   Entry=lambda kind, objective, status: events.append((objective, status)),
                   GetGameInstance=lambda: 'game', Log=lambda message: None,
                   BeforeWeGoAudio=lambda category, count: True)
        provider = NS(Call=lambda: events.append('follow') or True, CanLeadToDoor=lambda a: a is actor)
        floor = NS(FindDoorLeadTarget=lambda p, a, out: False)
        params = dict(
            player=player, actor=actor, stay=False, EnumInt=int,
            PHEBeforeWeGoPhase=NS(Quiet=62, FollowV=64, LeadIntro=65),
            gameJournalEntryState=NS(Succeeded='succeeded', Active='active'),
            PHEHomeArea=NS(Get=lambda game: floor),
            PHEStandaloneCompanion=NS(Get=lambda game: provider))
        self.assertTrue(run(ACTIVITIES, 'ChooseBeforeWeGo', state, params))
        self.assertEqual(events, ['follow', ('offer', 'succeeded'), ('fallback', 'active')])
        self.assertEqual(state.m_phase, 64)

        events.clear()
        floor.FindDoorLeadTarget = lambda p, a, out: True
        self.assertTrue(run(ACTIVITIES, 'ChooseBeforeWeGo', state, params))
        self.assertEqual(events, ['follow', ('offer', 'succeeded'), ('door', 'active')])
        self.assertEqual(state.m_phase, 65)
        self.assertFalse(state.m_beforeWeGoWalkStarted)

        events.clear()
        state.m_phase = 61
        provider.Call = lambda: False
        self.assertFalse(run(ACTIVITIES, 'ChooseBeforeWeGo', state, params))
        self.assertEqual(events, [])
        self.assertEqual(state.m_phase, 61)

    def test_queued_walk_cannot_finish_until_the_original_actor_and_v_reach_the_door(self):
        clock = NS(now=100.0)
        player = NS(position=7.0)
        actor = NS(position=6.0, velocity=0.0)
        actor.GetVelocity = lambda: actor.velocity
        player.GetWorldPosition = lambda: player.position
        actor.GetWorldPosition = lambda: actor.position
        events = []
        phase = NS(LeadWalk=66, LeadArrival=67)
        state = NS(m_actor=42, m_phase=phase.LeadWalk, m_position=0.0,
                   m_beforeWeGoWalkUntil=0.0, m_beforeWeGoWalkRetryAt=0.0, m_beforeWeGoWalkStarted=False,
                   m_beforeWeGoWalkFailures=0, m_beforeWeGoMeetUntil=0.0,
                   m_beforeWeGoWalkProgressAt=0.0, m_beforeWeGoBestDoorDistance=0.0,
                   m_beforeWeGoWalkPaused=False, m_beforeWeGoWalkReplanned=False,
                   m_beforeWeGoWalkStartDistance=0.0,
                   Now=lambda: clock.now, GetGameInstance=lambda: 'game', Log=events.append,
                   GiveUpDoorLead=lambda: events.append('fallback'))
        lease = NS(held=False, safe=True, native_active=True, may_release=True)
        route = NS(clear=True, accepted=True, starts=0)
        def start_walk(panam, target):
            self.assertIs(panam, actor)
            self.assertEqual(target, 0.0)
            route.starts += 1
            lease.held = route.accepted
            return route.accepted
        def stop_walk(actor_id):
            self.assertEqual(actor_id, 42)
            if not lease.may_release:
                return
            lease.held = False
            events.append('released')
        owner = NS(HasLease=lambda *args: lease.held, DoorLeadCanContinue=lambda a: lease.safe,
                   CanLeadToDoor=lambda a: lease.safe, DoorLeadMoving=lambda a: lease.native_active,
                   StartDoorLead=start_walk, StopDoorLead=stop_walk)
        globals_for_tick = dict(
            PHEStandaloneCompanion=NS(Get=lambda game: owner),
            PHEVoice=NS(Get=lambda game: NS(IsBusy=lambda: False)),
            PHEPartner=NS(Get=lambda game: NS(IsTalking=lambda: False)),
            PHEHomeArea=NS(Get=lambda game: NS(CanWalkToDoorTarget=lambda *args: route.clear)),
            PHEBeforeWeGoPhase=phase, EnumInt=int, FloatToStringPrec=lambda dist, precision: str(dist),
            Vector4=NS(Distance=lambda first, second: abs(first - second), Length2D=abs),
            player=player, actor=actor)
        def tick():
            run(ACTIVITIES, 'TickBeforeWeGoWalk', state, globals_for_tick)
        tick()
        self.assertTrue(lease.held)
        self.assertEqual(state.m_phase, phase.LeadWalk)
        clock.now += 2.0
        lease.native_active = False
        actor.position = 4.5
        tick()
        self.assertTrue(lease.held, 'the native state ended while Panam was physically advancing')
        self.assertEqual(state.m_beforeWeGoWalkFailures, 0)
        clock.now += 2.5
        actor.position = 2.4
        tick()
        self.assertTrue(lease.held)
        self.assertEqual(state.m_beforeWeGoWalkFailures, 0)
        lease.safe = False
        lease.may_release = False
        tick()
        clock.now += 1.0
        tick()
        self.assertTrue(lease.held, 'a native foreground scene still owns the actor')
        self.assertEqual(sum('paused the door walk' in event for event in events), 1)
        lease.safe = True
        lease.may_release = True
        tick()
        self.assertFalse(lease.held)
        self.assertEqual(state.m_phase, phase.LeadWalk)
        self.assertEqual(state.m_beforeWeGoWalkFailures, 0)
        clock.now += 2.0
        tick()
        self.assertTrue(lease.held)
        actor.position = 1.05
        tick()
        clock.now = 135.0
        tick()
        self.assertTrue(lease.held, 'Panam waits at the door for V')
        self.assertEqual(state.m_phase, phase.LeadWalk)
        player.position = 2.5
        tick()
        self.assertFalse(lease.held)
        self.assertEqual(state.m_phase, phase.LeadArrival)
        self.assertNotIn('fallback', events)

        state.m_phase = phase.LeadWalk
        state.m_beforeWeGoWalkUntil = 0.0
        state.m_beforeWeGoWalkRetryAt = 0.0
        state.m_beforeWeGoWalkStarted = False
        state.m_beforeWeGoMeetUntil = 0.0
        actor.position = 4.0
        lease.native_active = False
        tick()
        self.assertTrue(lease.held)
        clock.now += 3.9
        tick()
        self.assertTrue(lease.held)
        clock.now += 0.2
        tick()
        self.assertFalse(lease.held)
        self.assertEqual(state.m_beforeWeGoWalkFailures, 1)
        clock.now += 1.5
        lease.native_active = True
        tick()
        self.assertTrue(lease.held)
        clock.now += 5.9
        tick()
        self.assertTrue(lease.held)
        clock.now += 0.2
        tick()
        self.assertFalse(lease.held)
        self.assertEqual(state.m_beforeWeGoWalkFailures, 2)
        clock.now += 1.5
        tick()
        self.assertEqual(events[-1], 'fallback')

        for clear, accepted in ((True, True), (False, True), (True, False)):
            with self.subTest(route_still_clear=clear, replacement_accepted=accepted):
                state.m_beforeWeGoWalkUntil = 0.0
                state.m_beforeWeGoWalkRetryAt = 0.0
                state.m_beforeWeGoWalkStarted = False
                state.m_beforeWeGoWalkFailures = 0
                player.position, actor.position, actor.velocity = 7.8, 6.2, 0.0
                lease.held = False
                route.clear = route.accepted = True
                starts = route.starts
                tick()
                self.assertEqual(route.starts, starts + 1)
                deadline = state.m_beforeWeGoWalkUntil
                clock.now += 1.0
                actor.position, actor.velocity = 5.0, 1.1
                tick()
                self.assertEqual(route.starts, starts + 1, 'wait for sufficient physical progress')
                clock.now += 0.4
                actor.position, actor.velocity = 4.8, 0.4
                tick()
                self.assertEqual(route.starts, starts + 1, 'wait for live locomotion')
                clock.now += 0.4
                actor.position, actor.velocity = 4.5, 1.2
                route.clear, route.accepted = clear, accepted
                tick()
                self.assertTrue(state.m_beforeWeGoWalkReplanned)
                self.assertEqual(route.starts, starts + (2 if clear else 1))
                self.assertEqual(state.m_beforeWeGoWalkFailures, int(clear and not accepted))
                self.assertEqual(lease.held, not clear or accepted)
                self.assertEqual(state.m_beforeWeGoWalkUntil, deadline)
                clock.now += 0.5
                actor.position = 3.0
                tick()
                self.assertEqual(route.starts, starts + (2 if clear else 1), 'never resubmit again mid-walk')

    def test_only_departure_for_the_original_actor_can_keep_talking_at_the_exit(self):
        phase = NS(Quiet=62, FollowV=64, LeadWalk=66)
        state = NS(m_kind='before_we_go', m_phase=phase.Quiet, m_actor=42,
                   GetGameInstance=lambda: 'game')
        bindings = {'EnumInt': int, 'PHEBeforeWeGoPhase': phase}

        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoDeparture', state, bindings))
        state.m_phase = phase.LeadWalk
        self.assertTrue(run(ACTIVITIES, 'BeforeWeGoDeparture', state, bindings))
        self.assertTrue(run(ACTIVITIES, 'BeforeWeGoWalking', state, dict(bindings, id=42)))
        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoWalking', state, dict(bindings, id=31)))
        state.BeforeWeGoWalking = lambda identity: False

        player = NS(GetWorldPosition=lambda: NS(Z=122.6))
        actor = NS(GetEntityID=lambda: 42, GetWorldPosition=lambda: NS(Z=122.6), IsDead=lambda: False)
        owner = NS(Actor=lambda: actor, Mode=lambda: 1, Enabled=lambda: True)
        venue = NS(NearExit=lambda p: True)
        context = dict(player=player, actor=actor, expected=42, AbsF=abs,
                       Vector4=NS(Distance=lambda a, b: 3.0), PHEHomeArea=venue,
                       PHEActivities=NS(AtHome=lambda p: False),
                       PHEStandaloneCompanion=NS(Get=lambda game: owner))
        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoContext', state, dict(context, allowExit=False)))
        self.assertTrue(run(ACTIVITIES, 'BeforeWeGoContext', state, dict(context, allowExit=True)))
        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoContext', state, dict(context, allowExit=True, expected=31)))
        owner.Mode = lambda: 2
        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoContext', state, dict(context, allowExit=True)))
        owner.Mode = lambda: 1
        venue.NearExit = lambda p: False
        self.assertFalse(run(ACTIVITIES, 'BeforeWeGoContext', state, dict(context, allowExit=True)))

    def test_noon_expires_an_offer_but_not_a_selected_reply(self):
        phase = NS(Opening=60, Choice=61, Quiet=62, FollowV=64)
        state = NS(m_day=10, Today=lambda: 9, Hour=lambda: 11, m_phase=phase.Choice)
        bindings = {'EnumInt': int, 'PHEBeforeWeGoPhase': phase}

        def open_window():
            return run(ACTIVITIES, 'BeforeWeGoWindowOpen', state, bindings)

        self.assertTrue(open_window())
        state.Hour = lambda: 12
        self.assertFalse(open_window())
        state.m_phase = phase.Opening
        self.assertFalse(open_window())
        for choice in (phase.Quiet, phase.FollowV):
            state.m_phase = choice
            self.assertTrue(open_window())
        state.Today = lambda: 10
        self.assertFalse(open_window())

    def test_before_we_go_is_repeatable_across_h10_and_camp_on_two_day_cooldown(self):
        facts = dict(phe_before_we_go_last_day=0)
        activities = NS(
            Fact=lambda k: facts.get(k, 0),
            Today=lambda: 9, Hour=lambda: 8,
            m_beforeWeGoBedDay=0, m_beforeWeGoBedActor=None,
            m_beforeWeGoOffered=False, m_beforeWeGoAtCamp=False,
        )
        activities.BeforeWeGoDayEligible = lambda day: run(ACTIVITIES, 'BeforeWeGoDayEligible', activities, {'day': day})
        self.assertTrue(activities.BeforeWeGoDayEligible(10))
        facts['phe_before_we_go_last_day'] = 9
        self.assertFalse(activities.BeforeWeGoDayEligible(10), 'consecutive day blocked by 2-day cooldown')
        self.assertTrue(activities.BeforeWeGoDayEligible(11), 'eligible again after 2 days')
        facts['phe_before_we_go_last_day'] = 0
        run(ACTIVITIES, 'ArmCampBeforeWeGo', activities, {'day': 10, 'actor': 88, 'EntityID': NS(IsDefined=bool)})
        self.assertTrue(activities.m_beforeWeGoOffered)
        self.assertTrue(activities.m_beforeWeGoAtCamp)
        self.assertEqual(activities.m_beforeWeGoBedActor, 88)

    def test_married_road_choice_transitions_and_resume_anchors_validate(self):
        calls = []
        player = NS(GetWorldPosition=lambda: None)
        actor = NS(GetEntityID=lambda: 77)
        owner = NS(Call=lambda: True)
        activities = NS(
            m_kind='married_road', m_phase=2, m_cursor=4,
            CanChooseMarriedRoad=lambda p, a: True,
            GetGameInstance=lambda: 'game',
            Entry=lambda k, o, s: calls.append((k, o, s)),
        )
        bindings = dict(
            player=player, actor=actor, accept=True,
            PHEStandaloneCompanion=NS(Get=lambda g: owner),
            PHEMarriedRoadPhase=NS(OptIn=3, Decline=4),
            EnumInt=lambda x: x,
            gameJournalEntryState=NS(Succeeded='ok', Active='active'),
        )
        self.assertTrue(run(ACTIVITIES, 'ChooseMarriedRoad', activities, bindings))
        self.assertEqual(activities.m_phase, 3)
        self.assertEqual(activities.m_cursor, 0)
        self.assertEqual(calls, [('married_road', 'offer', 'ok'), ('married_road', 'drive', 'active')])

        activities.m_phase = 2
        self.assertTrue(run(ACTIVITIES, 'ChooseMarriedRoad', activities, dict(bindings, accept=False)))
        self.assertEqual(activities.m_phase, 4)

        spec = importlib.util.spec_from_file_location('voice_bank', ROOT / 'scripts/build-voice-bank.py')
        vb = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(vb)
        selection = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text(encoding='utf-8'))
        known = {r['string_id'] for cat in selection['categories'].values() for r in cat}
        anchors = vb.resume_anchors(selection, known)
        for required_cat in ('raid_campfire', 'owe_accept', 'owe_defer', 'owe_resolve',
                             'open_road_open', 'open_road_open_callback', 'open_road_yes', 'open_road_no', 'before_we_go_married_quiet'):
            self.assertTrue(any(cat == required_cat for cat, _, _ in anchors), f'Missing resume anchor in {required_cat}')


if __name__ == '__main__':
    unittest.main(verbosity=2)
