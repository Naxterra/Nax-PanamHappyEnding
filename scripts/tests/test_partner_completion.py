"""Execute delivery and campfire control flow with explicit native stubs.

Native stash UI, camp movement and voice remain separate game acceptance checks.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import re
import json
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body, evaluate, guards_for
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
LIFE = (DEPOT / 'PHEHomeLife.reds').read_text(encoding='utf-8-sig')
EPILOGUE = (DEPOT / 'PHEEpilogue.reds').read_text(encoding='utf-8-sig')
STANDALONE = (DEPOT / 'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')
ACTIVITIES = (DEPOT / 'PHEActivities.reds').read_text(encoding='utf-8-sig')
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
VOICE = (DEPOT / 'PHEVoice.reds').read_text(encoding='utf-8-sig')


class StorageData:
    def __init__(self, storage): self.storageObject = storage


class DeliveryTests(unittest.TestCase):
    def fixture(self):
        flags = NS(home=True, camp=False, distance=1.0, fresh=True, provider=False, grant=True)
        calls = []
        player = NS(GetWorldPosition=lambda: 0)
        stash = NS(IsPlayerStash=lambda: True, GetEntityID=lambda: 101, GetWorldPosition=lambda: 1)
        previous = StorageData(stash)
        data = StorageData(stash)
        storage = NS(GetVariant=lambda name: data)
        receiver = NS(GetGameInstance=lambda: 'game', ProvidersFresh=lambda: flags.fresh,
                      Minute=lambda: 100, m_giftProvider=False, m_giftDue=50,
                      m_gifts=0, m_giftText=0, Free=lambda player: True)
        def grant(target, item, count):
            calls.append(('grant', target, count))
            return flags.grant
        bindings = dict(
            player=player, stash=stash, wasReady=True, previous=previous,
            GetPlayer=lambda game: player,
            PHEActivities=NS(AtHome=lambda player: flags.home),
            PHEDirector=NS(Place=lambda player: 2 if flags.camp else 0, PlaceCamp=lambda: 2,
                           GiftItem=lambda receipt: 'supply'),
            PHEConfig=NS(Get=lambda game: NS(apartmentGifts=True, gifts=True, partnerTexts=True)),
            PHERelationship=NS(Get=lambda game: NS(IsCold=lambda: False)),
            Vector4=NS(Distance=lambda a,b: flags.distance),
            GetAllBlackboardDefs=lambda: NS(StorageBlackboard=NS(StorageData='data')),
            FromVariant=lambda value: value,
            ItemID=NS(FromTDBID=lambda value: value),
            GameInstance=NS(GetBlackboardSystem=lambda game: NS(Get=lambda definition: storage),
                            GetTransactionSystem=lambda game: NS(GiveItem=grant),
                            GetQuestsSystem=lambda game: NS(SetFact=lambda fact,value: calls.append(('receipt',fact,value)))),
            PHELog=NS(Info=lambda *args: None, Warn=lambda *args: None),
            IntToString=str)
        receiver.DeliveryPlace = lambda actor: run(LIFE, 'DeliveryPlace', receiver, dict(bindings, player=actor))
        return flags,calls,player,stash,previous,data,receiver,bindings

    def opened(self, receiver, bindings):
        # Bind the native typed variant conversion; all branching and mutations
        # below are the actual production OnStashOpened body.
        source = LIFE.replace('FromVariant<ref<StorageUserData>>', 'FromVariant')
        return run(source, 'OnStashOpened', receiver, bindings)

    def test_only_supported_home_or_camp_can_receive_supplies(self):
        for home,camp,expected in ((True,False,True),(False,True,True),(False,False,False)):
            flags,calls,player,stash,previous,data,receiver,bindings = self.fixture()
            flags.home,flags.camp=home,camp
            self.assertEqual(run(LIFE,'DeliveryReady',receiver,bindings), expected)
            self.opened(receiver,bindings)
            self.assertEqual(any(row[0]=='grant' for row in calls), expected)

    def test_successful_fresh_open_grants_once_before_committing_receipt(self):
        flags,calls,player,stash,previous,data,receiver,bindings = self.fixture()
        self.opened(receiver,bindings)
        self.assertEqual([row[0] for row in calls], ['grant','receipt'])
        self.assertEqual((receiver.m_gifts,receiver.m_giftDue,receiver.m_giftText), (1,4420,1))
        # A second callback from the same native opening cannot grant again.
        self.opened(receiver,bindings)
        self.assertEqual([row[0] for row in calls], ['grant','receipt'])

    def test_stale_same_stash_data_and_wrong_storage_cannot_consume_delivery(self):
        for changed in ('stale','wrong','missing','far','venue','ownership'):
            flags,calls,player,stash,previous,data,receiver,bindings = self.fixture()
            if changed=='stale': bindings['previous']=data
            elif changed=='wrong': data.storageObject=NS(GetEntityID=lambda: 202)
            elif changed=='missing': data.storageObject=None
            elif changed=='far': flags.distance=5.01
            elif changed=='venue': flags.home=False
            else: flags.fresh=False
            self.opened(receiver,bindings)
            self.assertEqual(calls, [], changed)
            self.assertEqual((receiver.m_gifts,receiver.m_giftDue), (0,50), changed)

    def test_failed_native_grant_preserves_due_and_receipt(self):
        flags,calls,player,stash,previous,data,receiver,bindings = self.fixture()
        flags.grant=False
        self.opened(receiver,bindings)
        self.assertEqual([row[0] for row in calls], ['grant'])
        self.assertEqual((receiver.m_gifts,receiver.m_giftDue,receiver.m_giftText), (0,50,0))

    def test_post_open_does_not_reject_the_expected_inventory_menu(self):
        flags,calls,player,stash,previous,data,receiver,bindings = self.fixture()
        receiver.Free=lambda player: False
        self.opened(receiver,bindings)
        self.assertEqual([row[0] for row in calls], ['grant','receipt'])
        wrapper=function_body(LIFE, 'OnOpenStash')
        self.assertLess(wrapper.index('previous = FromVariant'),wrapper.index('wrappedMethod(evt)'))
        self.assertLess(wrapper.index('wrappedMethod(evt)'),wrapper.index('life.OnStashOpened(this, ready, previous)'))
        self.assertNotIn('if result',wrapper)


class CampfireTests(unittest.TestCase):
    def ready(self, **changes):
        flags=dict(distance=5.0, journey=True, actor=True, available=True, presentation=True, supported=True)
        flags.update(changes)
        actor=object() if flags['actor'] else None
        receiver=NS(GetGameInstance=lambda:'game', CommitmentJourneyReady=lambda p:flags['journey'],
                    PanamWithin=lambda p,d:actor)
        return run(EPILOGUE,'CampfireReady',receiver,dict(
            player=object(),distance=flags['distance'],
            PHEVoice=NS(AvailablePanam=lambda game,a:flags['available']),
            PHEConfig=NS(Get=lambda game:NS(partnerPresentation=flags['presentation'])),
            PHEPartnerPresentation=NS(Get=lambda game:NS(Supports=lambda a:flags['supported']))))

    def test_campfire_requires_partner_and_free_journey_instead_of_v_passing_alone(self):
        self.assertTrue(self.ready())
        for changes in ({'distance':5.001},{'journey':False},{'actor':False},
                        {'available':False},{'supported':False}):
            self.assertFalse(self.ready(**changes), changes)
        self.assertTrue(self.ready(presentation=False,supported=False))

    def test_dwell_uses_partner_gate_and_resets_on_context_loss(self):
        body=function_body(EPILOGUE,'Tick')
        block=body.split('else if stage == 3 {',1)[1].split('else if stage == 4',1)[0]
        self.assertIn('if night && this.CampfireReady(player, distance)',block)
        self.assertIn('this.m_closeTicks = 0;',block)
        self.assertIn('if night { this.HintCampfireDeparture(player, distance); }', block)
        self.assertLess(block.index('if this.m_closeTicks >= 5'),block.index('this.Enter(4)'))

    def test_campfire_handoff_hint_tracks_the_owning_guard_and_throttles(self):
        now = 30.0
        blocked = True
        enabled = True
        quiet = False
        notices = []
        player = NS(IsDead=lambda: False, IsInCombat=lambda: False)
        owner = NS(Enabled=lambda: enabled, NativeCampReturnBlocked=lambda player: blocked)
        epilogue = NS(GetGameInstance=lambda: 'game', MustStayQuiet=lambda player: quiet,
                      Now=lambda: now, m_lastHint=0.0)
        epilogue.TakeTogetherHint = lambda: run(EPILOGUE, 'TakeTogetherHint', epilogue, {})

        def show(distance=5.0):
            run(EPILOGUE, 'HintCampfireDeparture', epilogue, dict(
                player=player, distance=distance, PHEStandaloneCompanion=NS(Get=lambda game: owner),
                PHEDeps=NS(Notify=lambda game, message: notices.append(message))))

        show(distance=5.01)
        quiet = True
        show()
        quiet = False
        enabled = False
        show()
        enabled = True
        blocked = False
        show()
        self.assertEqual(notices, [])
        self.assertEqual(epilogue.m_lastHint, 0.0)

        blocked = True
        show()
        now = 89.9
        show()
        self.assertEqual(len(notices), 1)
        self.assertIn('then return together', notices[0])
        now = 90.0
        show()
        self.assertEqual(len(notices), 2)
        now = 10.0
        show()
        self.assertEqual(len(notices), 3)

    def test_call_preserves_follow_intent_and_explains_only_the_native_camp_block(self):
        cases = (
            ('CallFromPlayer', object(), True, True, True),
            ('CallFromPlayer', object(), True, False, False),
            ('CallFromPlayer', None, True, True, False),
            ('CallFromPlayer', object(), False, True, False),
            ('Call', object(), True, True, False),
        )
        for entry, player, partner, blocked, should_notify in cases:
            with self.subTest(entry=entry, player=player is not None, partner=partner, blocked=blocked):
                notices, states, intents = [], [], []
                owner = NS(
                    GetGameInstance=lambda: 'game', Enabled=lambda: True, Mode=lambda: 2,
                    SetMode=intents.append, CancelWaitRestore=lambda: None, State=states.append,
                    NativeCampReturnBlocked=lambda player: blocked)
                bindings = dict(
                    GetPlayer=lambda game: player, PHEPartner=NS(IsPartner=lambda game: partner),
                    PHEDeps=NS(Notify=lambda game, message: notices.append(message)))
                owner.Call = lambda: run(STANDALONE, 'Call', owner, bindings)
                accepted = run(STANDALONE, entry, owner, bindings)
                self.assertEqual(accepted, partner)
                self.assertEqual(intents, [1] if partner else [])
                self.assertEqual(len(notices), int(should_notify))
                if should_notify:
                    self.assertIn('Leave camp', notices[0])
                if partner:
                    self.assertIn('gameplay is free', states[0])


class VoicePackDependencyTests(unittest.TestCase):
    def fixture(self):
        config = NS(packLines=True)
        voice = NS()
        bindings = dict(PHEVoice=voice, PHEConfig=NS(Get=lambda game: config),
                        StrBeginsWith=str.startswith, Equals=lambda a, b: a == b,
                        ArraySize=len, ArrayPush=list.append)
        voice.IsPackLine = lambda ident: run(VOICE, 'IsPackLine', NS(), dict(bindings, stringId=ident))
        voice.RequiresPackLines = lambda ident: run(VOICE, 'RequiresPackLines', NS(), dict(bindings, stringId=ident))
        return config, bindings

    def test_pack_switch_keeps_native_commitment_but_removes_the_optional_vow_and_answer_together(self):
        config, bindings = self.fixture()
        selection = json.loads((ROOT / 'panam-happy-ending/source/voice/selection.json').read_text())
        lines = [row['string_id'] for row in selection['categories']['commitment']]
        promise, request = '1795123087040704512', 'phe_new_p02'
        self.assertIn(promise, lines)
        self.assertIn(request, lines)
        for enabled in (True, False, True):
            config.packLines = enabled
            kept = run(VOICE, 'Usable', NS(), dict(bindings, game='game', lines=lines))
            self.assertEqual(promise in kept, enabled)
            self.assertEqual(request in kept, enabled)
            self.assertEqual(kept, lines if enabled else [s for s in lines if not s.startswith('phe_new_') and s != promise])
        self.assertFalse(bindings['PHEVoice'].IsPackLine(promise))

    def test_disabling_pack_also_blocks_pending_promise_playback_without_blocking_independent_originals(self):
        config, bindings = self.fixture()
        player = NS(IsAttached=lambda: True, IsDead=lambda: False)
        speaker = NS(GetEntityID=lambda: 42)
        voice = NS(GetGameInstance=lambda: 'game', m_source=speaker, m_sourceID=42, m_request=7)
        bindings['PHEVoice'].SpeakerAvailable = lambda *args: True
        bindings.update(GetPlayer=lambda game: player, IsDefined=lambda x: x is not None,
                        NotEquals=lambda a, b: a != b,
                        PHECompanion=NS(Get=lambda game: NS(QuietReason=lambda *args: '')))
        for enabled in (True, False, True):
            config.packLines = enabled
            for ident in ('1795123087040704512', 'phe_new_p02', '1683550880178003968'):
                voice.m_stringId = ident
                blocked = run(VOICE, 'PlaybackBlockReason', voice, bindings)
                self.assertEqual(bool(blocked), not enabled and ident != '1683550880178003968')


class EpilogueVoiceTests(unittest.TestCase):
    def fixture(self):
        stage = NS(value=1)
        owner = NS(enabled=True, mode=0, spawned=False)
        owner.Enabled = lambda: owner.enabled
        owner.Mode = lambda: owner.mode
        owner.Spawned = lambda: owner.spawned
        lines = {'epilogue_leave': ['leave'], 'epilogue_road': ['road'], 'epilogue_welcome': ['welcome']}
        bindings = dict(
            ArrayContains=lambda values, value: value in values,
            ArrayErase=lambda values, index: values.pop(index),
            ArrayClear=list.clear, ArrayPush=list.append, ArraySize=len,
            NameToString=str, StringToName=str,
            PHEVoiceBank=NS(Category=lines.__getitem__),
            PHEVoice=NS(Usable=lambda game, selected: selected),
            PHEStandaloneCompanion=NS(Get=lambda game: owner))
        epilogue = NS(
            GetGameInstance=lambda: 'game', Fact=lambda name: stage.value, m_queue=['leave'],
            m_queueCategory='epilogue_leave', m_queueFailures=2, m_queueLineStarted=True, m_queueRequest=51)
        epilogue.QueueMatchesStage = lambda: run(EPILOGUE, 'QueueMatchesStage', epilogue, bindings)
        epilogue.ClearQueue = lambda: run(EPILOGUE, 'ClearQueue', epilogue, bindings)
        return stage, owner, epilogue, bindings

    def test_travel_line_waits_during_default_or_accepted_follow_before_actor_registration(self):
        stage, owner, epilogue, bindings = self.fixture()
        self.assertTrue(epilogue.QueueMatchesStage())
        for mode, enabled, expected in ((0, True, True), (1, True, True), (2, True, False),
                                        (3, True, False), (1, False, False)):
            owner.mode, owner.enabled = mode, enabled
            self.assertEqual(run(EPILOGUE, 'WaitingForQueuedSpeaker', epilogue, bindings), expected)

        stage.value = 4
        epilogue.m_queueCategory = 'epilogue_welcome'
        owner.mode, owner.enabled = 1, True
        self.assertFalse(run(EPILOGUE, 'WaitingForQueuedSpeaker', epilogue, bindings))
        owner.spawned = True
        self.assertTrue(run(EPILOGUE, 'WaitingForQueuedSpeaker', epilogue, bindings))

    def test_new_stage_replaces_pending_lines_and_does_not_inherit_the_old_request(self):
        stage, _, epilogue, bindings = self.fixture()
        stage.value = 2
        self.assertFalse(epilogue.QueueMatchesStage())
        run(EPILOGUE, 'QueueCategory', epilogue, dict(bindings, category='epilogue_road'))
        self.assertEqual(epilogue.m_queue, ['road'])
        self.assertTrue(epilogue.QueueMatchesStage())
        self.assertEqual((epilogue.m_queueFailures, epilogue.m_queueLineStarted, epilogue.m_queueRequest), (0, False, 0))

    def test_restored_mixed_queue_keeps_only_its_current_stage_lines(self):
        stage, _, epilogue, bindings = self.fixture()
        stage.value = 2
        epilogue.m_queueCategory = 'epilogue_road'
        epilogue.m_queue = ['leave', 'road']
        run(EPILOGUE, 'OnRestored', epilogue, bindings)
        self.assertEqual(epilogue.m_queue, ['road'])
        self.assertEqual(epilogue.m_queueRequest, 0)

        stage.value = 4
        run(EPILOGUE, 'OnRestored', epilogue, bindings)
        self.assertEqual(epilogue.m_queue, [])
        self.assertEqual(epilogue.m_queueCategory, '')


class RaidCelebrationTests(unittest.TestCase):
    def test_reload_can_replace_the_job_actor_but_only_the_live_companion_earns_the_celebration(self):
        calls = []
        logs = []
        companion = NS(IsAttached=lambda: True, GetEntityID=lambda: 202)
        activity = NS(m_sequence=9, m_phase=12, m_kind='raid', m_actor=101, m_raidCelebrationSpeaker=0,
                      Entry=lambda *args: calls.append(args), Fact=lambda name: 5, Log=logs.append,
                      EndJournal=lambda success: calls.append(success),
                      Set=lambda fact, value: calls.append((fact, value)))
        activity.Clear = lambda: setattr(activity, 'm_phase', 0)
        activity.RaidCelebrationPending = lambda token: run(
            ACTIVITIES, 'RaidCelebrationPending', activity, dict(token=token))
        activity.RaidCelebrationActor = lambda token: run(
            ACTIVITIES, 'RaidCelebrationActor', activity, dict(
                token=token, EntityID=lambda: 0, PHEDeps=NS(FindPanam=lambda state: companion)))
        bindings = dict(gameJournalEntryState=NS(Succeeded='succeeded'), IntToString=str,
                        EntityID=NS(IsDefined=lambda actor: actor != 0))
        admit = lambda token, actor: run(ACTIVITIES, 'AdmitRaidCelebrationSpeaker', activity,
                                         dict(bindings, token=token, actor=actor))
        self.assertFalse(admit(9, 303))
        self.assertTrue(admit(9, 202))
        companion = None
        for token, actor in ((0, 202), (8, 202), (9, 101), (9, 303)):
            run(ACTIVITIES, 'OnCampEveningCompleted', activity, dict(bindings, raidToken=token, actor=actor))
        self.assertEqual(calls, [])
        self.assertEqual(activity.m_actor, 101)
        for _ in range(2):
            run(ACTIVITIES, 'OnCampEveningCompleted', activity, dict(bindings, raidToken=9, actor=202))
        self.assertEqual(calls, [('raid', 'celebrate', 'succeeded'), ('phe_raids_together', 6), True])
        self.assertEqual(len(logs), 5)
        self.assertIn("plan 8 was no longer pending", logs[1])
        self.assertIn("did not match the admitted speaker", logs[2])

    def test_invitation_retries_after_a_refusal_and_is_bounded_by_the_night(self):
        clock = NS(day=42, hour=22)
        can_invite = False
        talking = False
        calls = []
        existing_invitation = 42
        partner = NS(InviteAfterRaid=lambda token: calls.append(('try', token)) or can_invite,
                     IsRaidCelebrationInProgress=lambda token: talking)
        activity = NS(m_sequence=9, m_raidCelebrationUntil=0, m_raidCelebrationOfferedNight=0,
                      Fact=lambda name: existing_invitation,
                      GetGameInstance=lambda: 'game', Today=lambda: clock.day, Hour=lambda: clock.hour,
                      Cancel=lambda: calls.append('cancel'), Hint=lambda message: calls.append('notice'))
        activity.NightDay = lambda: clock.day + int(clock.hour >= 4)
        bindings = dict(PHEPartner=NS(Get=lambda game: partner))

        def tick():
            run(ACTIVITIES, 'TickRaidCelebration', activity, bindings)

        tick()
        self.assertEqual(activity.m_raidCelebrationUntil, 44)
        self.assertEqual(activity.m_raidCelebrationOfferedNight, 0)
        self.assertEqual(calls, ['notice', ('try', 9)])
        existing_invitation = 0
        can_invite = True
        tick()
        tick()
        self.assertEqual(calls, ['notice', ('try', 9), ('try', 9)])
        clock.day, clock.hour = 43, 3
        tick()
        self.assertEqual(len(calls), 3)
        clock.hour = 4
        tick()
        self.assertEqual(activity.m_raidCelebrationOfferedNight, 44)
        self.assertEqual(len(calls), 4)
        clock.day = 44
        talking = True
        tick()
        self.assertEqual(len(calls), 4)
        talking = False
        tick()
        self.assertEqual(calls[-2:], ['cancel', 'notice'])

    def test_raid_invitation_never_replaces_an_existing_evening_or_morning(self):
        calls = []
        facts = {'phe_evening_invite_day': 42, 'phe_morning_after_day': 0}
        partner = NS(GetGameInstance=lambda: 'game', Fact=facts.__getitem__, Cold=lambda: False,
                     IsTalking=lambda: False, Today=lambda: 42, Hour=lambda: 3,
                     Invite=lambda *args: calls.append(args))
        bindings = dict(token=9, PHEConfig=NS(Get=lambda game: NS(partnerEvenings=True)),
                        PHEDeps=NS(Notify=lambda game, message: calls.append(message)))
        self.assertFalse(run(PARTNER, 'InviteAfterRaid', partner, bindings))
        facts.update(phe_evening_invite_day=0, phe_morning_after_day=43)
        self.assertFalse(run(PARTNER, 'InviteAfterRaid', partner, bindings))
        self.assertEqual(calls, [])
        facts['phe_morning_after_day'] = 0
        self.assertTrue(run(PARTNER, 'InviteAfterRaid', partner, bindings))
        self.assertEqual(calls[0], (41, False, 9))

    def test_invitation_cancellation_touches_only_its_own_talk_and_appointment(self):
        calls = []
        partner = NS(m_eveningRaidToken=11, m_talkRaidToken=11, IsTalking=lambda: True,
                     DropTalk=lambda reason: calls.append('drop'), CloseInvitation=lambda *args: calls.append('close'))
        partner.IsRaidCelebrationInProgress = lambda token: run(
            PARTNER, 'IsRaidCelebrationInProgress', partner, dict(token=token))
        state = NS(Inactive='inactive')
        for token in (0, 9, 11):
            run(PARTNER, 'CancelRaidCelebration', partner, dict(token=token, gameJournalEntryState=state))
            self.assertEqual(calls, ['drop', 'close'] if token == 11 else [])

    def test_camp_search_keeps_the_original_actor_under_either_provider(self):
        expected = NS(GetWorldPosition=lambda: 4.0, GetEntityID=lambda: 101)
        other = NS(GetWorldPosition=lambda: 1.0, GetEntityID=lambda: 202)
        player = NS(GetWorldPosition=lambda: 0.0)
        nca = True
        available = True
        owned = other
        in_range = [other, expected]
        partner = NS(GetGameInstance=lambda: 'game')
        bindings = dict(player=player, range=5.0, ArraySize=len,
                        Vector4=NS(Distance=lambda a, b: abs(a-b)),
                        EntityID=NS(IsDefined=lambda value: value != 0),
                        PHEDeps=NS(HasNightCityAllies=lambda: nca,
                                   FindPanam=lambda state: owned, NearbyPanams=lambda *args: in_range),
                        PHEVoice=NS(AvailablePanam=lambda game, actor: available or actor is other))
        self.assertIs(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=0)), other)
        self.assertIsNone(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=101)))
        owned = expected
        self.assertIs(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=101)), expected)
        available = False
        self.assertIsNone(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=101)))
        available = True
        nca = False
        owned = other
        self.assertIsNone(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=101)))
        owned = expected
        self.assertIs(run(PARTNER, 'PanamNear', partner, dict(bindings, expected=101)), expected)

    def test_raid_celebration_retains_a_temporarily_unregistered_actor(self):
        tick = function_body(ACTIVITIES, 'Tick')
        actor_check = tick.split('let original =', 1)[1].split('if PHEOutings.IsDate', 1)[0]
        cancellations = guards_for(actor_check, 'this.Cancel();')
        absence_guard = next(path[-1] for path in cancellations if 'entities.IsManaged(this.m_actor)' in path[-1])
        receiver = NS(Now=lambda: 60.0, m_startedAt=0.0, m_actor=101)
        entities = NS(IsReady=lambda: True, IsManaged=lambda actor: False)
        context = dict(entities=entities, original=None)
        self.assertTrue(evaluate(absence_guard, receiver, dict(context, raidCelebration=False)))
        self.assertFalse(evaluate(absence_guard, receiver, dict(context, raidCelebration=True)))
        context['original'] = NS(IsDead=lambda: True)
        self.assertTrue(evaluate(absence_guard, receiver, dict(context, raidCelebration=False)))
        self.assertFalse(evaluate(absence_guard, receiver, dict(context, raidCelebration=True)))

    def test_daily_invitation_text_waits_until_it_can_open_the_appointment(self):
        calls = []
        facts = dict(phe_partner_text_index=0, phe_partner_text_day=0, phe_evening_invite_day=41)
        partner = NS(m_apartSince=0.0, Fact=facts.__getitem__, Now=lambda: 3000.0,
                     Hour=lambda: 12, Today=lambda: 42, GetGameInstance=lambda: 'game',
                     SetEntry=lambda *args: calls.append(args), SetFactValue=lambda fact, value: facts.update({fact: value}),
                     Invite=lambda day: calls.append(day), Log=lambda message: None)
        bindings = dict(
            ArraySize=len, IntToString=str, StrContains=lambda text, value: value in text,
            PHEPartner=NS(TextIds=lambda: ['phe_text_invite'], TextsPath=lambda: 'texts'),
            PHEConfig=NS(Get=lambda game: NS(partnerEvenings=True)),
            gameJournalEntryState=NS(Active='active'))
        run(PARTNER, 'TickTexts', partner, bindings)
        self.assertEqual(facts['phe_partner_text_index'], 0)
        self.assertEqual(calls, [])
        facts['phe_evening_invite_day'] = 0
        run(PARTNER, 'TickTexts', partner, bindings)
        self.assertEqual(facts['phe_partner_text_index'], 1)
        self.assertIn(('texts/phe_text_invite', 'gameJournalPhoneMessage', 'active'), calls)
        self.assertEqual(calls[-1], 42)

    def test_unconfirmed_invite_expires_without_grudge_while_explicit_promise_triggers_grudge(self):
        for promised, expect_grudge in ((False, False), (True, True)):
            with self.subTest(promised=promised):
                facts = dict(phe_evening_invite_day=10, phe_evening_invite_grudge=0, phe_evening_attended_day=0)
                missed = []
                closed = []
                partner = NS(
                    Today=lambda: 10, Hour=lambda: 5, GetGameInstance=lambda: 'game',
                    Fact=lambda key: facts.get(key, 0),
                    m_eveningRaidToken=0, m_eveningInvitePromised=promised,
                    CloseInvitation=lambda state, reason: closed.append((state, reason)),
                    Log=lambda msg: None, Invite=lambda day, g: None,
                )
                bindings = dict(
                    gameJournalEntryState=NS(Inactive='inactive'),
                    PHERelationship=NS(Get=lambda g: NS(OnMissedInvitation=lambda: missed.append(True))),
                    PHEActivities=NS(Get=lambda g: NS(RaidCelebrationExpired=lambda t: False)),
                    PHEDeps=NS(Notify=lambda g, m: None),
                    PHEPartner=NS(MeetingPosition=lambda: None),
                    Vector4=NS(Distance=lambda a, b: 0.0),
                )
                run(PARTNER, 'TickEvening', partner, bindings)
                self.assertEqual(len(closed), 1)
                self.assertEqual(bool(missed), expect_grudge)

    def test_raid_celebration_promising_final_night_records_grudge_only_when_window_expires(self):
        for expired_window, expect_grudge in ((False, False), (True, True)):
            with self.subTest(expired_window=expired_window):
                facts = dict(phe_evening_invite_day=10, phe_evening_invite_grudge=0, phe_evening_attended_day=0)
                missed = []
                partner = NS(
                    Today=lambda: 10, Hour=lambda: 5, GetGameInstance=lambda: 'game',
                    Fact=lambda key: facts.get(key, 0),
                    m_eveningRaidToken=7, m_eveningInvitePromised=True,
                    CloseInvitation=lambda state, reason: None,
                    Log=lambda msg: None, Invite=lambda day, g: None,
                )
                bindings = dict(
                    gameJournalEntryState=NS(Inactive='inactive'),
                    PHERelationship=NS(Get=lambda g: NS(OnMissedInvitation=lambda: missed.append(True))),
                    PHEActivities=NS(Get=lambda g: NS(RaidCelebrationExpired=lambda t: expired_window and t == 7)),
                    PHEDeps=NS(Notify=lambda g, m: None),
                )
                run(PARTNER, 'TickEvening', partner, bindings)
                self.assertEqual(bool(missed), expect_grudge)

    def test_only_missed_evening_grudge_and_owe_choice_follow_through(self):
        facts = dict(phe_grudge_missed=1, phe_grudge_absence=0, phe_grudge_joytoy=0, phe_grudge_rival=0)
        rel = NS(Enabled=lambda: True, Fact=lambda key: facts.get(key, 0))
        self.assertTrue(run((DEPOT / 'PHERelationship.reds').read_text(encoding='utf-8-sig'), 'OnlyMissedEveningGrudge', rel, {}))
        facts['phe_grudge_absence'] = 1
        self.assertFalse(run((DEPOT / 'PHERelationship.reds').read_text(encoding='utf-8-sig'), 'OnlyMissedEveningGrudge', rel, {}))

        started = []
        player = NS(GetWorldPosition=lambda: None, IsDead=lambda: False, IsInCombat=lambda: False)
        actor = NS(GetEntityID=lambda: 55)
        partner = NS(
            GetGameInstance=lambda: 'game', m_owePhase=2, m_oweActor=55,
            m_oweChoiceUntil=200.0, m_oweReadyDay=0, m_oweDeadlineDay=0, m_oweDeferredNight=0, m_oweOpenNight=10,
            talking=False,
            CanChooseOweReply=lambda p, a: True,
            IsTalking=lambda: partner.talking,
            Fact=lambda key: 11, Today=lambda: 10,
            SetEntry=lambda *args: None, Log=lambda msg: None,
        )
        def start_talk(cat, a, pool):
            started.append(cat)
            partner.talking = True
        partner.StartTalk = start_talk
        bindings = dict(
            player=player, actor=actor, accept=True,
            PHEVoiceBank=NS(Category=lambda c: [c]),
            PHEDeps=NS(Notify=lambda g, m: None),
        )
        self.assertTrue(run(PARTNER, 'ChooseOweReply', partner, bindings))
        self.assertEqual(partner.m_owePhase, 3)
        self.assertEqual(started, ['owe_accept'])

        # Post-04:00 rollover advances phe_evening_invite_day to 11, yet defer still captures m_oweOpenNight (10).
        partner.m_owePhase = 2
        partner.m_oweOpenNight = 10
        partner.talking = False
        self.assertTrue(run(PARTNER, 'ChooseOweReply', partner, dict(bindings, accept=False)))
        self.assertEqual(partner.m_owePhase, 5)
        self.assertEqual(partner.m_oweDeferredNight, 10)
        self.assertEqual(partner.m_oweOpenNight, 0)
        self.assertEqual(started, ['owe_accept', 'owe_defer'])

        campfire_partner = NS(GetGameInstance=lambda: 'game', LineSetReady=lambda cat, n: (cat, n) == ('raid_campfire', 6))
        cfg = NS(packLines=False, partnerPresentation=True)
        campfire_bindings = dict(PHEConfig=NS(Get=lambda g: cfg), PHEVoice=NS(IsMaleV=lambda g: True))
        self.assertFalse(run(PARTNER, 'RaidCampfireReady', campfire_partner, campfire_bindings))
        cfg.packLines = True
        self.assertTrue(run(PARTNER, 'RaidCampfireReady', campfire_partner, campfire_bindings))

    def test_owe_reload_recovery_rolls_transient_phases_and_keeps_followup(self):
        calls = []
        rel = NS(OnlyMissedEveningGrudge=lambda: True)
        player = NS(GetWorldPosition=lambda: 0.0)
        actor = NS(GetWorldPosition=lambda: 0.0)
        panam_ref = NS(actor=None, now=500.0, is_partner=True, evenings=True)
        common_bindings = dict(
            saveVersion=1, gameVersion=1, ArrayClear=list.clear, EntityID=lambda: 0,
            IsDefined=lambda x: x is not None, player=player,
            PHERelationship=NS(Get=lambda g: rel),
            PHEDeps=NS(FindPanam=lambda s: panam_ref.actor),
            PHEPartner=NS(MeetingPosition=lambda: 0.0, IsPartner=lambda g: panam_ref.is_partner),
            PHEConfig=NS(Get=lambda g: NS(partnerEvenings=panam_ref.evenings)),
            Vector4=NS(Distance=lambda a, b: 0.0),
            PHEVoiceBank=NS(Category=lambda c: [c]),
        )
        for phase, exp_phase, exp_close in ((1, 0, False), (3, 0, True), (5, 0, True), (6, 4, False), (2, 2, False)):
            with self.subTest(phase=phase):
                panam_ref.actor = None
                panam_ref.now = 500.0
                p = NS(
                    GetGameInstance=lambda: 'game', ClearRoadside=lambda: None,
                    m_pendingWake=False, m_pendingWakeMinute=0, m_talk=[],
                    m_owePhase=phase, m_oweActor=77, m_oweDeferredNight=9, m_oweOpenNight=10 if phase == 2 else 0,
                    m_oweReadyDay=12, m_oweDeadlineDay=15, m_oweChoiceUntil=999.0,
                    m_oweMissingActorSince=0.0, m_oweCloseJournalOnRestore=False,
                    Now=lambda: panam_ref.now, Today=lambda: 10, Hour=lambda: 10,
                    Fact=lambda k: 11,
                    OweAssetsReady=lambda: True, IsTalking=lambda: False, Log=lambda m: None,
                )
                p.CloseOweJournal = lambda p=p: calls.append(('close', p.m_owePhase))
                p.HasRegisteredCampCompanion = lambda a: False
                p.TogetherAtCamp = lambda *args: False
                run(PARTNER, 'OnRestored', p, common_bindings)
                self.assertEqual(p.m_owePhase, exp_phase)
                self.assertEqual(p.m_oweCloseJournalOnRestore, exp_close)
                self.assertEqual(p.m_oweChoiceUntil, 0.0)
                if phase == 2:
                    # First 19s without attached companion preserves m_owePhase == 2 and waits.
                    run(PARTNER, 'TickOweFollowUp', p, common_bindings)
                    self.assertEqual(p.m_owePhase, 2)
                    self.assertEqual(p.m_oweChoiceUntil, 0.0)
                    panam_ref.now = 519.0
                    run(PARTNER, 'TickOweFollowUp', p, common_bindings)
                    self.assertEqual(p.m_owePhase, 2)
                    # Once companion attaches, arm 90s timer and verify post-04:00 timeout keeps m_oweOpenNight (10).
                    panam_ref.actor = actor
                    run(PARTNER, 'TickOweFollowUp', p, common_bindings)
                    self.assertEqual(p.m_oweChoiceUntil, 609.0)
                    self.assertTrue(run(PARTNER, 'WaitingForOweChoice', p, common_bindings))
                    panam_ref.evenings = False
                    self.assertFalse(run(PARTNER, 'WaitingForOweChoice', p, common_bindings))
                    panam_ref.evenings = True
                    panam_ref.now = 610.0
                    run(PARTNER, 'TickOweFollowUp', p, common_bindings)
                    self.assertEqual(p.m_owePhase, 0)
                    self.assertEqual(p.m_oweDeferredNight, 10)
                    self.assertEqual(p.m_oweOpenNight, 0)
                if exp_phase == 4:
                    self.assertEqual((p.m_oweReadyDay, p.m_oweDeadlineDay), (12, 15))
                    run(PARTNER, 'ResetOweState', p, common_bindings)
                    self.assertEqual(p.m_owePhase, 0)
                    self.assertEqual((p.m_oweReadyDay, p.m_oweDeadlineDay), (0, 0))

    def test_relationship_tick_texts_defers_invite_while_owe_followup_is_active(self):
        invites = []
        facts = dict(phe_evening_invite_day=0, phe_grudge_invite_day=0, phe_mood_makeup_due=0)
        owe_active = True
        rel_src = (DEPOT / 'PHERelationship.reds').read_text(encoding='utf-8-sig')
        rel = NS(
            Hour=lambda: 14, Today=lambda: 20, GetGameInstance=lambda: 'game',
            HasGrudge=lambda: True,
            Fact=lambda name: facts.get(name, 0),
            SetFactValue=lambda name, value: facts.update({name: value}),
            SendThreadText=lambda idx: None,
        )
        partner = NS(
            HasOweInProgress=lambda: owe_active,
            InviteTonight=lambda reason: invites.append(reason) or facts.update(phe_evening_invite_day=21),
        )
        bindings = dict(
            PHEConfig=NS(Get=lambda g: NS(partnerEvenings=True, partnerTexts=False)),
            PHEPartner=NS(Get=lambda g: partner),
            IsDefined=lambda x: x is not None,
        )
        run(rel_src, 'TickTexts', rel, bindings)
        self.assertEqual(invites, [])
        self.assertEqual(facts['phe_grudge_invite_day'], 0)
        owe_active = False
        run(rel_src, 'TickTexts', rel, bindings)
        self.assertEqual(len(invites), 1)
        self.assertEqual(facts['phe_grudge_invite_day'], 21)

    def test_before_we_go_expiry_married_drive_gating_and_journal_resets(self):
        facts = dict(phe_before_we_go_last_day=0, phe_married_road_last_day=0, phe_morning_after_day=0, phe_married_road_done=0)
        clock = NS(today=10, hour=14, now=100.0)
        pos = NS(x=0.0, speed=0.0)
        pos.veh = NS(GetCurrentSpeed=lambda: pos.speed)
        entries = []
        hints = []
        player = NS(GetWorldPosition=lambda: NS(x=pos.x))
        actor = NS(GetEntityID=lambda: 88, GetWorldPosition=lambda: NS(x=pos.x), IsDead=lambda: False)
        config = NS(companionVoice=True, partnerTalk=True, packLines=True, partnerPresentation=True, homeEvenings=True)
        partner = NS(IsTalking=lambda: False, WaitingForChoice=lambda: False, HasSharedRoadsideNight=lambda: False)
        act = NS(
            GetGameInstance=lambda: 'game',
            Today=lambda: clock.today, Hour=lambda: clock.hour, Now=lambda: clock.now,
            m_phase=0, m_kind='', m_day=0, m_variant=0, m_actor=88, m_beforeWeGoOffered=True, m_beforeWeGoAtCamp=True,
            m_beforeWeGoBedDay=11, m_beforeWeGoBedActor=88, m_beforeWeGoMarriedVariant=False,
            m_roadCallback=False, m_roadStartPos=None, m_roadLastPos=None, m_roadHasLastPos=False, m_roadDrivingStarted=False, m_roadMoved=False,
            m_roadMountSeconds=0.0, m_roadTickAt=0.0, m_unavailableSince=0.0, m_talkActive=False, m_sequence=1, m_cursor=0,
            Fact=lambda name: facts.get(name, 0),
            Set=lambda name, val: facts.update({name: val}),
            Active=lambda: act.m_phase > 0,
            BeforeWeGoEnabled=lambda: True, BeforeWeGoAudio=lambda *a: True,
            UseMarriedBeforeWeGoVariant=lambda atCamp: True, BeforeWeGoLinesReady=lambda atCamp: True,
            MarriedRoadPlace=lambda p: True, Ready=lambda p, a: True,
            Begin=lambda kind, phase, a: (setattr(act, 'm_kind', kind), setattr(act, 'm_phase', phase), setattr(act, 'm_day', clock.today + 1)),
            Entry=lambda kind, obj, st: entries.append((kind, obj, st)),
            Hint=hints.append, Cancel=lambda: setattr(act, 'm_phase', 0),
            EndJournal=lambda s: None, Log=lambda m: None, Clear=lambda: None,
        )
        act.BeforeWeGoDayEligible = lambda d: run(ACTIVITIES, 'BeforeWeGoDayEligible', act, {})
        bindings = dict(
            player=player, actor=actor, token=1,
            IsDefined=lambda x: x is not None, Equals=lambda a, b: a == b, NotEquals=lambda a, b: a != b,
            EnumInt=lambda v: v, ClampF=lambda v, lo, hi: max(lo, min(hi, v)), AbsF=abs, MaxF=max,
            Vector4=lambda: NS(x=0.0),
            EntityID=lambda: 0,
            PHEConfig=NS(Get=lambda g: config), PHEVoice=NS(IsMaleV=lambda g: True, Get=lambda g: NS(IsBusy=lambda: False)),
            PHEOutings=NS(IsDate=lambda k: False),
            PHEPartner=NS(Get=lambda g: partner, IsMarried=lambda g: True),
            PHECompanionMenu=NS(Get=lambda g: NS(CanOfferConversation=lambda: True)),
            PHERelationship=NS(Get=lambda g: NS(IsCold=lambda: False)),
            PHEMarriedRoadPhase=NS(Opening=70, Choice=71, OptIn=72, Driving=74, Finish=75, Decline=73),
            GameInstance=NS(GetCameraSystem=lambda g: NS(IsInCameraFrustum=lambda *a: True), GetJournalManager=lambda g: NS(ChangeEntryState=lambda *a: entries.append(a))),
            GetPlayer=lambda g: player,
            GetMountedVehicle=lambda p: pos.veh,
            JournalNotifyOption=NS(Notify='notify', DoNotNotify='no'),
            gameJournalEntryState=NS(Active='active', Inactive='inactive', Succeeded='succeeded'),
        )
        bindings['Vector4'].Distance = lambda a, b: abs(a.x - b.x)
        # 1. StartBeforeWeGo expires stale past-noon offer and StartMarriedRoadIfReady does not burn cooldown early.
        self.assertFalse(run(ACTIVITIES, 'StartBeforeWeGo', act, bindings))
        self.assertFalse(act.m_beforeWeGoOffered)
        self.assertTrue(run(ACTIVITIES, 'StartMarriedRoadIfReady', act, bindings))
        self.assertEqual(facts['phe_married_road_last_day'], 0)
        # 2. Reaching Choice persists cooldown; OptIn begins Driving.
        act.Open = lambda k, o: entries.append(('open', k, o))
        run(ACTIVITIES, 'OnTalkCompleted', act, bindings)
        self.assertEqual(facts['phe_married_road_last_day'], 11)
        self.assertEqual(act.m_phase, 71)
        act.m_phase = 72
        run(ACTIVITIES, 'OnTalkCompleted', act, bindings)
        self.assertEqual(act.m_phase, 74)
        # 3. Walking 300 m on foot before mounting a stationary vehicle re-anchors m_roadStartPos without completing.
        pos.x = 300.0
        for t in range(100, 132, 2):
            clock.now = float(t)
            run(ACTIVITIES, 'TickMarriedRoad', act, bindings)
        self.assertTrue(act.m_roadDrivingStarted)
        self.assertFalse(act.m_roadMoved)
        self.assertEqual(act.m_roadMountSeconds, 0.0)
        # 4. Driving at speed and distance >= 30 m marks the drive moved.
        pos.speed = 15.0
        for step in range(15):
            clock.now += 2.0
            pos.x += 20.0
            run(ACTIVITIES, 'TickMarriedRoad', act, bindings)
        self.assertTrue(act.m_roadMoved)
        # 5. Repeatable Before We Go Open resets all 4 branch objectives.
        entries.clear()
        act.Path = lambda k: 'quests/' + k
        run(ACTIVITIES, 'Open', act, dict(bindings, kind='before_we_go', objective='offer'))
        inactivated = [e[:2] for e in entries if e[2] == 'inactive']
        self.assertEqual(inactivated, [('before_we_go', 'offer'), ('before_we_go', 'quiet'), ('before_we_go', 'fallback'), ('before_we_go', 'door')])


if __name__=='__main__': unittest.main(verbosity=2)
