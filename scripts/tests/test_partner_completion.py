"""Execute delivery and campfire control flow with explicit native stubs.

Native stash UI, camp movement and voice remain separate game acceptance checks.
"""
from pathlib import Path
from types import SimpleNamespace as NS
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import function_body, evaluate
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
LIFE = (DEPOT / 'PHEHomeLife.reds').read_text(encoding='utf-8-sig')
EPILOGUE = (DEPOT / 'PHEEpilogue.reds').read_text(encoding='utf-8-sig')
STANDALONE = (DEPOT / 'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')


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


if __name__=='__main__': unittest.main(verbosity=2)
