"""Execute saved morning-plan/checkpoint and exact provider-yield branches.

This covers source state transitions with explicit stubs. Native save storage,
audio completion and asynchronous same-ID Disable/Enable remain engine checks.
"""
from pathlib import Path
from dataclasses import dataclass
import hashlib
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, function_body, guards_for, evaluate
from test_shared_job_reactions import Actor, run

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
PROVIDER = (DEPOT / 'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')


def snippet(body): return 'func ActualBranch() -> Void {' + body + '}'


@dataclass(frozen=True)
class SavedName:
    # Deliberately stores no original spelling, emulating a cold-load key.
    value: bytes


def name_of(text): return SavedName(hashlib.sha256(text.encode()).digest()[:8])


class SavedMorningTests(unittest.TestCase):
    def setUp(self):
        self.pack = True
        self.bank = ['p1', 'v1', 'p2', 'v2', 'other_variant', 'filtered']
        self.name_of = name_of
        self.closed, self.dropped, self.finished = [], [], []
        self.actor = Actor(101)
        self.receiver = NS(m_campMorningDay=0, m_campMorningActor=0, m_campMorningPlan=[], m_roadsideChoices=False,
                           m_campMorningCursor=0, m_campMorningPack=False, m_campMorningProvider=False, m_morningDrops=0,
                           m_talk=[], m_talkDay=70, m_talkActor=101, m_talkSpeaker=self.actor,
                           m_talkFulfillsCampMorning=True, m_lineStarted=True, m_lineRequest=51,
                           m_pendingWake=False, m_pendingWakeMinute=0, m_owePhase=0,
                           Today=lambda: 69, Fact=lambda name: 70 if name == 'phe_morning_after_day' else 0,
                           GetGameInstance=lambda: 'game', Log=lambda text: None, Now=lambda: 100.0)
        self.bindings = dict(ArraySize=len, ArrayClear=lambda values: values.clear(), ArrayPush=lambda values,item:values.append(item),
                             ArrayErase=lambda values, index: values.pop(index), EntityID=lambda: 0,
                             StringToName=lambda text:self.name_of(text),IsNameValid=lambda key:key is not None,StrLen=len,
                             PHEVoiceBank=NS(Ids=lambda:list(self.bank)),
                             PHEConfig=NS(Get=lambda game: NS(packLines=self.pack)),
                             PHEDeps=NS(HasNightCityAllies=lambda:False,FindPanam=lambda state:self.actor),
                             PHEStandaloneCompanion=NS(Get=lambda game:NS(Owns=lambda ident:ident==101)),
                             gameJournalEntryState=NS(Inactive='inactive'))
        self.receiver.ClearCampMorningPlan = lambda: run(PARTNER, 'ClearCampMorningPlan', self.receiver, self.bindings)
        self.receiver.ClearRoadside = lambda: run(PARTNER, 'ClearRoadside', self.receiver, self.bindings)
        self.receiver.CloseMorning = self.close
        self.receiver.ClearWake = lambda: setattr(self.receiver,'m_pendingWake',False)
        self.receiver.CheckpointCampMorningLine = lambda: run(PARTNER, 'CheckpointCampMorningLine', self.receiver, self.bindings)
        self.receiver.CampMorningLineId = lambda key:run(PARTNER,'CampMorningLineId',self.receiver,dict(self.bindings,key=key))
        self.receiver.SaveCampMorningPlan = lambda lines:run(PARTNER,'SaveCampMorningPlan',self.receiver,dict(self.bindings,lines=lines))
        self.receiver.DropTalk = lambda reason, nativeYield=False: self.dropped.append((reason, nativeYield))
        self.receiver.FinishTalk = lambda: self.finished.append(True)

    def close(self, state):
        self.closed.append(state)
        self.receiver.ClearCampMorningPlan()

    def prepare(self, lines=None, actor=None):
        return run(PARTNER, 'PrepareCampMorning', self.receiver,
                   dict(self.bindings, panam=actor or self.actor, lines=['p1', 'v1', 'p2', 'v2'] if lines is None else lines))

    def test_selected_authored_plan_and_finished_cursor_survive_reload(self):
        self.assertTrue(self.prepare())
        self.assertTrue(self.receiver.CheckpointCampMorningLine())
        self.receiver.m_talk.pop(0)
        self.assertTrue(self.receiver.CheckpointCampMorningLine())
        self.assertEqual(self.receiver.m_campMorningCursor, 2)
        self.assertEqual(self.receiver.m_campMorningPlan, [name_of(line) for line in ['p1', 'v1', 'p2', 'v2']])
        self.receiver.m_morningDrops = 1
        run(PARTNER, 'OnRestored', self.receiver, self.bindings)
        self.assertIsNone(self.receiver.m_talkSpeaker)
        self.assertEqual(self.receiver.m_talkActor, 0)
        self.assertEqual(self.receiver.m_morningDrops, 1)
        # Native reload/Enable may resolve a new object for the same registration.
        self.assertTrue(self.prepare(['other_variant', 'filtered'], Actor(101)))
        self.assertEqual(self.receiver.m_talk, ['p2', 'v2'])
        self.assertEqual(self.receiver.m_campMorningCursor, 2)
        for field in ('m_campMorningDay', 'm_campMorningActor', 'm_campMorningPlan', 'm_campMorningCursor', 'm_campMorningPack'):
            self.assertIn('private persistent let ' + field + ':', PARTNER)
        self.assertNotIn('persistent let m_talkSpeaker', PARTNER)
        self.assertNotIn('persistent let m_talkActor', PARTNER)
        self.assertIn('private persistent let m_campMorningPlan: array<CName>;',PARTNER)

    def test_replacement_actor_pack_change_invalid_cursor_and_new_day_do_not_inherit_credit(self):
        self.prepare()
        self.receiver.CheckpointCampMorningLine()
        self.assertFalse(self.prepare(actor=Actor(202)))
        self.assertEqual(self.receiver.m_campMorningActor, 101)
        self.pack = False
        self.assertFalse(self.prepare())
        self.assertEqual(self.closed, ['inactive'])
        self.assertEqual(self.receiver.m_campMorningCursor, 0)
        for cursor in (-1, 4, 99):
            self.setUp(); self.prepare(); self.receiver.m_campMorningCursor = cursor
            self.assertFalse(self.prepare())
            self.assertEqual(self.closed, ['inactive'])
        self.setUp(); self.prepare()
        self.receiver.Today = lambda: 70
        self.assertFalse(self.prepare())  # Old appointment still belongs to day70.
        self.assertEqual(self.receiver.m_campMorningDay, 70)

    def test_load_clears_the_roadside_offer_but_keeps_the_heard_night(self):
        self.receiver.m_roadside = object()
        self.receiver.m_roadsideUntil = 150.0
        self.receiver.m_roadsideChoices = True
        self.receiver.m_roadsideHoldQueued = True
        self.receiver.m_lastRoadsideNight = 70
        run(PARTNER, 'OnRestored', self.receiver, self.bindings)
        self.assertIsNone(self.receiver.m_roadside)
        self.assertFalse(self.receiver.m_roadsideChoices)
        self.assertFalse(self.receiver.m_roadsideHoldQueued)
        self.assertEqual(self.receiver.m_lastRoadsideNight, 70)

    def test_empty_new_proposal_neither_replaces_saved_authored_plan_nor_hides_pack_change(self):
        self.assertFalse(self.prepare([]))
        self.assertEqual(self.receiver.m_campMorningDay, 0)
        self.assertTrue(self.prepare())
        self.receiver.CheckpointCampMorningLine()
        self.assertTrue(self.prepare([]))
        self.assertEqual(self.receiver.m_talk, ['v1', 'p2', 'v2'])
        run(PARTNER, 'OnRestored', self.receiver, self.bindings)
        self.pack = False
        self.assertFalse(self.prepare([]))
        self.assertEqual(self.closed, ['inactive'])
        self.assertEqual(self.receiver.m_campMorningDay, 0)

    def test_cold_saved_keys_decode_only_from_current_canonical_bank(self):
        self.prepare()
        self.receiver.CheckpointCampMorningLine()
        # Reconstruct value-only saved names; there is no interned spelling or
        # NameToString implementation in these bindings to make this pass.
        self.receiver.m_campMorningPlan = [SavedName(bytes(key.value)) for key in self.receiver.m_campMorningPlan]
        run(PARTNER,'OnRestored',self.receiver,self.bindings)
        self.assertTrue(self.prepare([]))
        self.assertEqual(self.receiver.m_talk,['v1','p2','v2'])
        self.bank.remove('p2')
        self.assertFalse(self.prepare([]))
        self.assertEqual(self.closed,['inactive'])
        self.assertEqual(self.receiver.m_campMorningPlan,[])
        resolver=function_body(PARTNER,'CampMorningLineId')
        self.assertIn('let known = PHEVoiceBank.Ids();',resolver)
        self.assertIn('Equals(StringToName(known[i]), key)',resolver)
        self.assertNotIn('NameToString',resolver)

    def test_unknown_or_ambiguous_names_never_commit_a_partial_or_reordered_plan(self):
        self.assertFalse(self.prepare(['p1','not_an_authored_id']))
        self.assertEqual((self.receiver.m_campMorningDay,self.receiver.m_campMorningCursor),(0,0))
        self.assertEqual(self.receiver.m_campMorningPlan,[])
        self.name_of=lambda text:name_of('same_collision') if text in ('p1','v1') else name_of(text)
        self.assertFalse(self.prepare(['p1']))
        self.assertEqual(self.receiver.m_campMorningPlan,[])
        self.assertEqual(self.receiver.m_campMorningDay,0)

    def test_only_matching_line_and_identity_receipt_advance_checkpoint(self):
        self.prepare()
        for field, value in [('m_talkDay', 71), ('m_talkActor', 202), ('m_talkSpeaker', Actor(202)),
                             ('m_talk', ['different']), ('m_talk', [])]:
            original = getattr(self.receiver, field)
            setattr(self.receiver, field, value)
            self.assertFalse(self.receiver.CheckpointCampMorningLine())
            self.assertEqual(self.receiver.m_campMorningCursor, 0)
            setattr(self.receiver, field, original)
        # If native suspension removed the puppet after audio ended, its exact
        # transient ID receipt still identifies that already-finished line.
        self.receiver.m_talkSpeaker = None
        self.assertTrue(self.receiver.CheckpointCampMorningLine())
        speak = function_body(PARTNER, 'SpeakTalk')
        self.assertLess(speak.index('if voice.IsBusy()'), speak.index('if !this.CheckpointCampMorningLine()'))
        self.assertLess(speak.index('if voice.OutcomeOf(this.m_lineRequest) <= 0'), speak.index('if !this.CheckpointCampMorningLine()'))
        self.assertLess(speak.index('if !this.CheckpointCampMorningLine()'), speak.index('ArrayErase(this.m_talk, 0)'))

    def test_native_pause_keeps_unheard_line_but_consumes_already_finished_line(self):
        for busy, outcome, advance in [(True, 0, False), (True, 1, False), (False, -1, False), (False, 1, True)]:
            with self.subTest(busy=busy, outcome=outcome):
                self.setUp(); self.prepare()
                voice = NS(IsBusy=lambda: busy, OutcomeOf=lambda request: outcome)
                run(PARTNER, 'PauseCampMorning', self.receiver, dict(self.bindings, voice=voice))
                self.assertEqual(self.receiver.m_campMorningCursor, 1 if advance else 0)
                self.assertEqual(self.receiver.m_talk, ['v1', 'p2', 'v2'] if advance else ['p1', 'v1', 'p2', 'v2'])
                self.assertTrue(self.dropped[-1][1], 'deliberate native pause is distinguished from audio failure')
                self.assertEqual(self.receiver.m_morningDrops, 0)
        self.setUp(); self.prepare(['p1'])
        run(PARTNER, 'PauseCampMorning', self.receiver, dict(self.bindings, voice=NS(IsBusy=lambda: False, OutcomeOf=lambda request: 1)))
        self.assertEqual(self.finished, [True])
        self.assertEqual(self.dropped, [])

    def test_deliberate_yield_does_not_charge_failure_and_genuine_failure_remains_bounded(self):
        drop = function_body(PARTNER, 'DropTalk')
        pause = block_after(drop, 'if nativeYield && campMorning')
        calls = []
        self.receiver.ClearWake = lambda: calls.append('clear_wake')
        run(snippet(pause), 'ActualBranch', self.receiver, self.bindings)
        self.assertEqual(calls, ['clear_wake'])
        self.assertEqual(self.receiver.m_morningDrops, 0)
        genuine = block_after(drop, 'else if Equals(kind, n"morning") && campMorning')
        self.receiver.m_morningDrops = 0
        run(snippet(genuine), 'ActualBranch', self.receiver, self.bindings)
        self.assertEqual(self.receiver.m_morningDrops, 1)
        self.assertEqual(self.closed, [])
        run(snippet(genuine), 'ActualBranch', self.receiver, self.bindings)
        self.assertEqual(self.closed, ['inactive'])
        self.assertLess(drop.index('if nativeYield && campMorning'), drop.index('this.m_morningDrops += 1;'))

    def test_expired_appointment_closes_its_saved_plan_and_completion_cleans_up(self):
        morning = function_body(PARTNER, 'TickMorning')
        expiry = guards_for(morning.split('this.TrackMorning();')[0], 'this.CloseMorning(gameJournalEntryState.Inactive);')[0][0]
        for today, hour, expected in [(69, 6, False), (69, 11, False), (69, 12, True), (70, 6, True)]:
            self.assertEqual(evaluate(expiry, bindings=dict(today=today, day=69, hour=hour)), expected)
        close = function_body(PARTNER, 'CloseMorning')
        self.assertIn('this.ClearCampMorningPlan();', close)
        self.assertIn('this.CloseMorning(gameJournalEntryState.Succeeded)', function_body(PARTNER, 'FinishTalk'))
        self.assertNotIn('this.ClearCampMorningPlan();', function_body(PARTNER, 'OnRestored'))
        track = function_body(PARTNER, 'TrackMorning')
        self.assertIn('if this.m_campMorningDay != pending { this.m_morningDrops = 0; }', track)

    def test_gathering_context_is_exact_day_actor_plan_pack_and_morning_window(self):
        body = function_body(PARTNER, 'CampMorningReturnReady')
        for changes, expected in [({}, True), ({'hour': 5}, False), ({'hour': 6}, True),
                ({'hour': 11}, True), ({'hour': 12}, False), ({'today': 70}, False),
                ({'pending': 71}, False), ({'actor': 202}, False), ({'enabled': False}, False),
                ({'pack': False}, False), ({'cold': True}, False), ({'completed': True}, False),
                ({'distance': 5.01}, False), ({'cursor': -1}, False), ({'cursor': 4}, False),
                ({'partner': False}, False), ({'dead': True}, False), ({'combat': True}, False)]:
            f = dict(hour=8, today=69, pending=70, actor=101, enabled=True, pack=True, cold=False,
                     completed=False, distance=5.0, cursor=1, partner=True, dead=False, combat=False)
            f.update(changes)
            receiver = NS(GetGameInstance=lambda: 'game', m_campMorningPack=True, m_campMorningDay=70,
                          m_campMorningActor=101, m_campMorningPlan=['p1','v1','p2','v2'], m_campMorningCursor=f['cursor'],
                          Today=lambda: f['today'], Hour=lambda: f['hour'], Fact=lambda name: f['pending'],
                          Cold=lambda: f['cold'], MorningCompleted=lambda day: f['completed'])
            bindings = dict(player=NS(IsDead=lambda: f['dead'], IsInCombat=lambda: f['combat'], GetWorldPosition=lambda: 1),
                            actor=f['actor'], ArraySize=len, EntityID=NS(IsDefined=bool), Vector4=NS(Distance=lambda a,b:f['distance']),
                            PHEConfig=NS(Get=lambda game:NS(partnerEvenings=f['enabled'],packLines=f['pack'])),
                            PHEPartner=NS(IsPartner=lambda game:f['partner'],MeetingPosition=lambda:2))
            with self.subTest(changes=changes):
                self.assertEqual(run(PARTNER, 'CampMorningReturnReady', receiver, bindings), expected)

    def test_earned_first_morning_can_gather_only_existing_exact_managed_registration_without_seeding_plan(self):
        for changes, expected in [({},True),({'actor':0},False),({'actor':202},False),
                ({'ready':False},False),({'ids':[]},False),({'ids':[101,202]},False),
                ({'managed':False},False),({'earned':0},False),({'pending':0},False),
                ({'hour':5},False),({'hour':12},False),({'enabled':False},False),
                ({'distance':5.01},False),({'plan':['incomplete_stale_plan']},False),
                ({'cursor':1},False),({'day':-1},False)]:
            f=dict(actor=101,ready=True,ids=[101],managed=True,earned=1,pending=70,hour=8,
                   enabled=True,distance=5.0,plan=[],cursor=0,day=0)
            f.update(changes)
            receiver=NS(GetGameInstance=lambda:'game',Today=lambda:69,Hour=lambda:f['hour'],
                Fact=lambda name:f['earned'] if name=='phe_evenings_together' else f['pending'],
                Cold=lambda:False,MorningCompleted=lambda day:False,m_campMorningDay=f['day'],
                m_campMorningActor=0,m_campMorningCursor=f['cursor'],m_campMorningPlan=f['plan'],m_campMorningPack=False)
            registry=NS(IsReady=lambda:f['ready'],GetTaggedIDs=lambda tag:f['ids'],IsManaged=lambda id:f['managed'])
            bindings=dict(player=NS(IsDead=lambda:False,IsInCombat=lambda:False,GetWorldPosition=lambda:1),
                actor=f['actor'],ArraySize=len,EntityID=NS(IsDefined=bool),Vector4=NS(Distance=lambda a,b:f['distance']),
                PHEConfig=NS(Get=lambda game:NS(partnerEvenings=f['enabled'],packLines=True)),
                PHEPartner=NS(IsPartner=lambda game:True,MeetingPosition=lambda:2),
                GameInstance=NS(GetDynamicEntitySystem=lambda:registry))
            receiver.HasRegisteredCampCompanion = lambda actor: run(
                PARTNER, 'HasRegisteredCampCompanion', receiver, bindings | dict(actor=actor))
            before=(receiver.m_campMorningDay,receiver.m_campMorningActor,list(receiver.m_campMorningPlan),receiver.m_campMorningCursor)
            with self.subTest(changes=changes):
                self.assertEqual(run(PARTNER,'CampMorningReturnReady',receiver,bindings),expected)
                self.assertEqual((receiver.m_campMorningDay,receiver.m_campMorningActor,receiver.m_campMorningPlan,receiver.m_campMorningCursor),before)
        body=function_body(PARTNER,'CampMorningReturnReady')
        self.assertNotRegex(body,r'this\.\w+\s*=(?!=)|ArrayPush|SetFact|CreateEntity|Spawn\(')

    def test_saved_checkpoint_never_falls_back_to_fresh_gathering_for_replacement_or_pack_change(self):
        for actor, pack, cursor in [(202,True,1),(101,False,1),(101,True,4)]:
            receiver=NS(GetGameInstance=lambda:'game',Today=lambda:69,Hour=lambda:8,
                Fact=lambda name:1 if name=='phe_evenings_together' else 70,Cold=lambda:False,MorningCompleted=lambda day:False,
                m_campMorningDay=70,m_campMorningActor=101,m_campMorningPack=True,m_campMorningCursor=cursor,
                m_campMorningPlan=[name_of(id) for id in ['p1','v1','p2','v2']])
            # Access to a newly matching registry must not bypass saved ownership.
            bindings=dict(player=NS(IsDead=lambda:False,IsInCombat=lambda:False,GetWorldPosition=lambda:1),actor=actor,
                EntityID=NS(IsDefined=bool),ArraySize=len,Vector4=NS(Distance=lambda a,b:5.0),
                PHEConfig=NS(Get=lambda game:NS(partnerEvenings=True,packLines=pack)),
                PHEPartner=NS(IsPartner=lambda game:True,MeetingPosition=lambda:2),
                GameInstance=NS(GetDynamicEntitySystem=lambda:self.fail('saved checkpoint fell through to fresh registry')))
            self.assertFalse(run(PARTNER,'CampMorningReturnReady',receiver,bindings))

    def test_active_saved_plan_cannot_continue_when_its_voice_pack_or_feature_is_disabled(self):
        speak = function_body(PARTNER, 'SpeakTalk')
        setting_gate = block_after(speak, 'if this.m_talkFulfillsCampMorning && (!config.partnerEvenings')
        self.assertIn('this.DropTalk("the camp morning voice settings changed")', setting_gate)
        self.assertIn('this.CloseMorning(gameJournalEntryState.Inactive)', setting_gate)
        self.assertLess(speak.index('the camp morning voice settings changed'), speak.index('voice.Say('))
        guard = next(path[-1] for path in guards_for(speak.split('if this.m_activityToken > 0')[0],
                     'this.DropTalk("the camp morning voice settings changed");'))
        for camp, enabled, pack, expected in [(True,True,True,False),(True,False,True,True),
                (True,True,False,True),(False,False,False,False)]:
            self.assertEqual(evaluate(guard,NS(m_talkFulfillsCampMorning=camp,m_campMorningPack=True),
                             dict(config=NS(partnerEvenings=enabled,packLines=pack))),expected)

    def test_own_failed_or_successful_presentation_cleanup_is_not_a_native_yield(self):
        speak = function_body(PARTNER, 'SpeakTalk')
        native_guard = next(path[-1] for path in guards_for(speak.split('if this.m_activityToken > 0')[0],
                            'this.PauseCampMorning(voice);'))
        self.assertNotIn('QuietReason', native_guard)
        self.assertNotIn('OutOfCombat', native_guard)
        for handoff, external, native, player_combat, actor_combat, expected in [(False,False,False,False,False,False),
                (True,False,False,False,False,True),(False,False,False,True,False,True),(False,False,False,False,True,True),
                (False,True,False,False,False,True),(False,False,True,False,False,True)]:
            receiver=NS(m_talkFulfillsCampMorning=True,m_talkDay=70,m_campMorningDay=70,
                        m_campMorningActor=101,GetGameInstance=lambda:'game')
            bindings=dict(player=NS(IsInCombat=lambda:player_combat),original=object(),
                          preemption=NS(ExternalActivityReason=lambda:'call' if external else '',
                                        NativePanamActivityReason=lambda player:'native dialogue' if native else ''),StrLen=len,
                          NPCPuppet=NS(IsInCombat=lambda actor:actor_combat),
                          PHEStandaloneCompanion=NS(Get=lambda game:NS(DefersPartnerTalk=lambda id:handoff)))
            self.assertEqual(evaluate(native_guard,receiver,bindings),expected)
        # After its own cleanup releases, the ordinary failed request still
        # passes through the existing two-attempt failure policy.
        self.assertLess(speak.index('if voice.IsBusy()'),speak.index('if voice.OutcomeOf(this.m_lineRequest) <= 0'))
        self.assertIn('this.DropTalk("a line did not play to its end")',speak)

    def test_failed_own_cleanup_with_positive_external_call_preserves_unheard_cursor(self):
        self.prepare()
        speak=function_body(PARTNER,'SpeakTalk')
        guard=next(path[-1] for path in guards_for(speak.split('if this.m_activityToken > 0')[0],
                   'this.PauseCampMorning(voice);'))
        voice=NS(IsBusy=lambda:True,OutcomeOf=lambda request:-1)
        bindings=dict(self.bindings,player=NS(IsInCombat=lambda:False),original=self.actor,
                      NPCPuppet=NS(IsInCombat=lambda actor:False),StrLen=len,
                      preemption=NS(ExternalActivityReason=lambda:'an actual incoming call',NativePanamActivityReason=lambda player:''),
                      PHEStandaloneCompanion=NS(Get=lambda game:NS(DefersPartnerTalk=lambda id:False)))
        self.assertTrue(evaluate(guard,self.receiver,bindings))
        run(PARTNER,'PauseCampMorning',self.receiver,dict(self.bindings,voice=voice))
        self.assertEqual(self.receiver.m_campMorningCursor,0)
        self.assertEqual(self.receiver.m_morningDrops,0)
        self.assertTrue(self.dropped[-1][1])


class ExactYieldProofTests(unittest.TestCase):
    def test_raid_admission_requires_the_matching_pending_invite_at_the_quiet_spot(self):
        for changes, expected in [({}, True), ({"range": 5.01}, False), ({"night": 0}, False),
                                  ({"invite": 7}, False), ({"token": 0}, False), ({"pending": False}, False),
                                  ({"raids": False}, False), ({"evenings": False}, False),
                                  ({"romanced": False}, False), ({"combat": True}, False),
                                  ({"dead": True}, False), ({"player": False}, False), ({"morning": 6}, False),
                                  ({"actor": 0}, False), ({"actor": 202}, False), ({"ids": [101, 202]}, False),
                                  ({"ready": False}, False), ({"managed": False}, False)]:
            with self.subTest(changes=changes):
                f = dict(range=5.0, night=6, invite=6, token=2, pending=True, raids=True, evenings=True,
                         romanced=True, combat=False, dead=False, player=True, morning=0,
                         actor=101, ids=[101], ready=True, managed=True) | changes
                player = NS(IsDead=lambda: f["dead"], IsInCombat=lambda: f["combat"],
                            GetWorldPosition=lambda: f["range"]) if f["player"] else None
                partner = NS(GetGameInstance=lambda: "game", m_eveningRaidToken=f["token"],
                             CampNight=lambda: f["night"], Fact=lambda name: f["morning"]
                             if name == "phe_morning_after_day" else f["invite"])
                registry = NS(IsReady=lambda: f["ready"], GetTaggedIDs=lambda tag: f["ids"],
                              IsManaged=lambda identity: f["managed"])
                bindings = dict(player=player, actor=f["actor"], EntityID=NS(IsDefined=bool), ArraySize=len,
                                GameInstance=NS(GetDynamicEntitySystem=lambda: registry), Vector4=NS(Distance=lambda a, b: abs(a - b)),
                                PHEPartner=NS(IsPartner=lambda game: f["romanced"], MeetingPosition=lambda: 0.0),
                                PHEConfig=NS(Get=lambda game: NS(sharedRaids=f["raids"], partnerEvenings=f["evenings"])),
                                PHEActivities=NS(Get=lambda game: NS(RaidCelebrationPending=lambda token: f["pending"] and token == 2)))
                partner.HasRegisteredCampCompanion = lambda actor: run(
                    PARTNER, "HasRegisteredCampCompanion", partner, bindings | dict(actor=actor))
                self.assertEqual(run(PARTNER, "RaidCelebrationGatheringReady", partner, bindings), expected)

    def test_only_exact_owned_registration_can_defer_partner_failure(self):
        for changes, expected in [({}, True), ({'enabled': False}, False), ({'mode': 3}, False),
                ({'yielded': False}, False), ({'id': 202}, False), ({'ids': [202]}, False),
                ({'ids': [101, 202]}, False), ({'ready': False}, False), ({'managed': False}, False),
                ({'yielded': False, 'suspended': True, 'own': 0}, True)]:
            flags = dict(enabled=True, mode=1, yielded=True, suspended=False, own=101, id=101,
                         ready=True, ids=[101], managed=True)
            flags.update(changes)
            receiver = NS(Enabled=lambda: flags['enabled'], Mode=lambda: flags['mode'],
                          m_yielded=flags['yielded'], m_suspended=flags['suspended'], m_id=flags['own'], m_suspendedID=101)
            entities = NS(IsReady=lambda: flags['ready'], GetTaggedIDs=lambda tag: flags['ids'], IsManaged=lambda identity: flags['managed'])
            result = run(PROVIDER, 'DefersPartnerTalk', receiver, dict(id=flags['id'], ArraySize=len,
                         GameInstance=NS(GetDynamicEntitySystem=lambda: entities)))
            with self.subTest(changes=changes): self.assertEqual(result, expected)
        body = function_body(PROVIDER, 'DefersPartnerTalk')
        for mutation in ('EnableEntity', 'DisableEntity', 'SetFact', 'CreateEntity', 'Borrow(', 'Release('):
            self.assertNotIn(mutation, body)

    def test_camp_resume_keeps_native_priority_follow_intent_and_fresh_visibility(self):
        for changes, expected in [({}, True), ({'mode': 2}, False), ({'suspended': False}, False),
                ({'requested': True}, False), ({'borrowed': True}, False), ({'wait': True}, False),
                ({'issued': True}, False), ({'failed': True}, False), ({'action': object()}, False),
                ({'scene': True}, False), ({'story': True}, False), ({'voice': True}, False),
                ({'reserved': True}, False), ({'checkpoint': False}, False), ({'idle': False}, False),
                ({'checkpoint': False, 'raid': True}, True),
                ({'checkpoint': False, 'raid': True, 'idle': False}, False),
                ({'checkpoint': False, 'raid': True, 'visible': True}, False),
                ({'checkpoint': False, 'owe': True}, True),
                ({'checkpoint': False, 'owe': True, 'idle': False}, False),
                ({'checkpoint': False, 'owe': True, 'visible': True}, False),
                ({'checkpoint': False, 'camp_evening': True}, True),
                ({'checkpoint': False, 'camp_evening': True, 'idle': False}, False),
                ({'checkpoint': False, 'camp_evening': True, 'visible': True}, False),
                ({'checkpoint': False, 'camp_bwg': True}, True),
                ({'checkpoint': False, 'camp_bwg': True, 'idle': False}, False),
                ({'checkpoint': False, 'camp_bwg': True, 'visible': True}, False),
                ({'checkpoint': False, 'camp_rest': True}, True),
                ({'checkpoint': False, 'camp_rest': True, 'idle': False}, False),
                ({'checkpoint': False, 'camp_rest': True, 'visible': True}, False),
                ({'visible': True}, False), ({'resident': False}, False), ({'enabled': False}, False)]:
            f = dict(mode=1,suspended=True,requested=False,borrowed=False,wait=False,issued=False,failed=False,
                     action=None,scene=False,story=False,voice=False,reserved=False,checkpoint=True,idle=True,
                     visible=False,resident=True,enabled=True,raid=False,owe=False,camp_evening=False,camp_bwg=False,camp_rest=False)
            f.update(changes)
            receiver = NS(Enabled=lambda:f['enabled'],Mode=lambda:f['mode'],m_suspended=f['suspended'],
                m_resumeRequested=f['requested'],m_borrowed=f['borrowed'],m_waitRestorePending=f['wait'],
                m_waitRestoreIssued=f['issued'],m_waitRestoreFailed=f['failed'],m_waitAction=f['action'],
                m_suspendedID=101,ScenePending=lambda:f['scene'],StoryPending=lambda:f['story'],
                GetGameInstance=lambda:'game',OnlyIdleCampResidentNear=lambda *args:f['idle'],ResidentRadius=lambda:80.0)
            resident=object() if f['resident'] else None
            bindings=dict(player=object(),PHEVoice=NS(Get=lambda game:NS(IsBusy=lambda:f['voice'])),
                PHEActivities=NS(Get=lambda game:NS(ReservesNativeActor=lambda:f['reserved'],
                                                    CampBeforeWeGoGatheringReady=lambda player,id:f['camp_bwg'] and id==101)),
                PHEPartner=NS(Get=lambda game:NS(CampMorningReturnReady=lambda player,id:f['checkpoint'] and id==101,
                                                CampRestGatheringReady=lambda player,id:f['camp_rest'] and id==101,
                                                RaidCelebrationGatheringReady=lambda player,id:f['raid'] and id==101,
                                                OweFollowUpGatheringReady=lambda player,id:f['owe'] and id==101,
                                                CampEveningGatheringReady=lambda player,id:f['camp_evening'] and id==101),
                              NativeCampPanam=lambda game:resident),
                GameInstance=NS(GetCameraSystem=lambda game:NS(IsInCameraFrustum=lambda *args:f['visible'])))
            receiver.CampGatheringReady = lambda player, identity: run(
                PROVIDER, 'CampGatheringReady', receiver, bindings | dict(player=player, id=identity))
            with self.subTest(changes=changes):
                self.assertEqual(run(PROVIDER,'ResumesCampGatheringActor',receiver,bindings),expected)
        process=function_body(PROVIDER,'ProcessSuspension')
        self.assertIn('let gathering = this.ResumesCampGatheringActor(player);',process)
        self.assertIn('this.ForeignPanamNear(player, this.ResidentRadius()) && !commitment && !gathering',process)
        self.assertLess(process.index('if !this.Free(player)'),process.index('entities.EnableEntity(this.m_suspendedID)'))
        self.assertLess(process.index('!this.BehindCamera(this.m_nativeAnchor)'),process.index('entities.EnableEntity(this.m_suspendedID)'))
        for guard in ('ArraySize(ids) != 1','!entities.IsManaged(this.m_suspendedID)',
                      'IsEntityInScene(this.m_suspendedID)','NotEquals(this.m_nativeAnchorID, this.m_suspendedID)'):
            self.assertIn(guard,process)

    def test_gathering_does_not_keep_two_visible_identities_or_interrupt_an_accepted_talk(self):
        body=function_body(PROVIDER,'KeepsCampGatheringActor')
        visibility=body[body.rindex('return ')+7:].strip().rstrip(';')
        for accepted,own_visible,resident_visible,expected in [(False,True,True,False),(True,True,True,True),
                (False,False,True,True),(False,True,False,True),(False,False,False,True)]:
            original,resident=object(),object()
            bindings=dict(actor=original,resident=resident,partner=NS(ReservesConversationActor=lambda actor:accepted,ReservesChoiceActor=lambda actor:False),
                camera=NS(IsInCameraFrustum=lambda actor,*args:own_visible if actor is original else resident_visible))
            self.assertEqual(evaluate(visibility,bindings=bindings),expected)
        for choice_accepted, own_visible, resident_visible, expected in [(False, True, True, False), (True, True, True, True)]:
            original, resident = object(), object()
            bindings = dict(actor=original, resident=resident,
                            partner=NS(ReservesConversationActor=lambda actor: False, ReservesChoiceActor=lambda actor: choice_accepted),
                            camera=NS(IsInCameraFrustum=lambda actor, *args: own_visible if actor is original else resident_visible))
            self.assertEqual(evaluate(visibility, bindings=bindings), expected)
        for guard in ('this.Mode() != 1','!this.Owns(actor.GetEntityID())','this.m_waitRestorePending','this.StoryPending()',
                      'this.ScenePending()','this.InScene(actor)','!this.Free(player)',
                      '!this.OnlyIdleCampResidentNear(player, this.ResidentRadius())'):
            self.assertIn(guard,body)

    def test_camp_evening_and_before_we_go_gathering_gates(self):
        ACTIVITIES = (ROOT / "panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEActivities.reds").read_text(encoding="utf-8-sig")
        for changes, expected in [
            ({}, True),
            ({"owe_only": False}, True),
            ({"owe_only": True, "owe_assets": False}, True),
            ({"waiting_owe": True, "owe_phase": 2, "hour": 4, "night": 0}, True),
            ({"waiting_owe": True, "owe_phase": 2, "owe_actor": 202}, False),
            ({"deferred": 10}, False),
            ({"raid_token": 3}, False),
            ({"dist": 12.1}, False),
            ({"partner_evenings": False}, False),
            ({"registered": False}, False),
            ({"owe_phase": 3}, False),
        ]:
            f = dict(owe_only=True, waiting_owe=False, owe_phase=0, owe_actor=101, deferred=0, raid_token=0,
                     night=10, invite_day=10, morning_after=0, dist=2.0, partner=True, partner_evenings=True,
                     registered=True, owe_assets=True, waiting_choice=False, hour=22)
            f.update(changes)
            player = NS(GetWorldPosition=lambda: f["dist"], IsDead=lambda: False, IsInCombat=lambda: False)
            rel = NS(OnlyMissedEveningGrudge=lambda: f["owe_only"])
            partner = NS(
                GetGameInstance=lambda: "game",
                m_eveningRaidToken=f["raid_token"], m_owePhase=f["owe_phase"], m_oweActor=f["owe_actor"],
                m_oweDeferredNight=f["deferred"],
                Fact=lambda k: {"phe_morning_after_day": f["morning_after"], "phe_evening_invite_day": f["invite_day"]}[k],
                HasRegisteredCampCompanion=lambda a: f["registered"] and a == 101,
                WaitingForOweChoice=lambda: f["waiting_owe"],
                WaitingForChoice=lambda: f["waiting_choice"] or f["waiting_owe"],
                OweAssetsReady=lambda: f["owe_assets"],
                CampNight=lambda: f["night"],
            )
            bindings = dict(
                player=player, actor=101, EntityID=NS(IsDefined=lambda v: v > 0),
                IsDefined=lambda v: v is not None, Equals=lambda a, b: a == b,
                PHEConfig=NS(Get=lambda g: NS(partnerEvenings=f["partner_evenings"])),
                PHEPartner=NS(IsPartner=lambda g: f["partner"], MeetingPosition=lambda: 0.0),
                PHERelationship=NS(Get=lambda g: rel),
                Vector4=NS(Distance=lambda a, b: abs(a - b)),
            )
            with self.subTest(case="evening", changes=changes):
                self.assertEqual(run(PARTNER, "CampEveningGatheringReady", partner, bindings), expected)

        for changes, expected in [
            ({}, True),
            ({"kind": "before_we_go", "variant": 1, "phase": 61, "offered": False}, True),
            ({"kind": "before_we_go", "variant": 0, "phase": 61, "offered": False}, False),
            ({"hour": 12}, False),
            ({"eligible": False}, False),
            ({"lines_ready": False}, False),
            ({"dist": 20.1}, False),
            ({"registered": False}, False),
        ]:
            f = dict(kind="", variant=0, phase=0, offered=True, at_camp=True, bed_day=12, bed_actor=101,
                     actor=101, day=12, today=11, hour=9, dist=3.0, eligible=True, lines_ready=True,
                     enabled=True, partner=True, registered=True)
            f.update(changes)
            player = NS(GetWorldPosition=lambda: f["dist"], IsDead=lambda: False, IsInCombat=lambda: False)
            act = NS(
                GetGameInstance=lambda: "game",
                m_kind=f["kind"], m_variant=f["variant"], m_phase=f["phase"],
                m_beforeWeGoOffered=f["offered"], m_beforeWeGoAtCamp=f["at_camp"],
                m_beforeWeGoBedDay=f["bed_day"], m_beforeWeGoBedActor=f["bed_actor"],
                m_actor=f["actor"], m_day=f["day"],
                Today=lambda: f["today"], Hour=lambda: f["hour"],
                BeforeWeGoEnabled=lambda: f["enabled"],
                BeforeWeGoDayEligible=lambda d: f["eligible"],
                BeforeWeGoLinesReady=lambda c: f["lines_ready"],
                BeforeWeGoWindowOpen=lambda: (f["today"] + 1 == f["day"]) and (f["hour"] < 12 or f["phase"] > 61),
            )
            bindings = dict(
                player=player, actor=101, EntityID=NS(IsDefined=lambda v: v > 0),
                IsDefined=lambda v: v is not None, Equals=lambda a, b: a == b,
                PHEPartner=NS(
                    IsPartner=lambda g: f["partner"], MeetingPosition=lambda: 0.0,
                    Get=lambda g: NS(HasRegisteredCampCompanion=lambda a: f["registered"] and a == 101),
                ),
                Vector4=NS(Distance=lambda a, b: abs(a - b)),
            )
            with self.subTest(case="before_we_go", changes=changes):
                self.assertEqual(run(ACTIVITIES, "CampBeforeWeGoGatheringReady", act, bindings), expected)

    def test_post_evening_camp_rest_keeps_companion_gathered_until_morning_window(self):
        for changes, expected in [
            ({}, True),
            ({"today": 5, "hour": 5}, True),
            ({"today": 5, "hour": 6}, False),
            ({"today": 4, "hour": 18}, False),
            ({"dist": 12.1}, False),
            ({"evenings": 0}, False),
            ({"cold": True}, False),
            ({"morning_day": 0}, False),
            ({"registered": False}, False),
        ]:
            f = dict(today=4, hour=22, dist=2.0, evenings=2, cold=False, morning_day=6,
                     evenings_enabled=True, partner=True, registered=True)
            f.update(changes)
            player = NS(GetWorldPosition=lambda: f["dist"], IsDead=lambda: False, IsInCombat=lambda: False)
            partner = NS(
                GetGameInstance=lambda: "game",
                Today=lambda: f["today"], Hour=lambda: f["hour"],
                Cold=lambda: f["cold"],
                Fact=lambda k: f["evenings"] if k == "phe_evenings_together" else f["morning_day"],
                HasRegisteredCampCompanion=lambda a: f["registered"] and a == 101,
            )
            bindings = dict(
                player=player, actor=101, EntityID=NS(IsDefined=bool),
                PHEConfig=NS(Get=lambda g: NS(partnerEvenings=f["evenings_enabled"])),
                PHEPartner=NS(IsPartner=lambda g: f["partner"], MeetingPosition=lambda: 0.0),
                Vector4=NS(Distance=lambda a, b: abs(a - b)),
            )
            with self.subTest(changes=changes):
                self.assertEqual(run(PARTNER, "CampRestGatheringReady", partner, bindings), expected)

    def test_distant_anchor_beyond_ninety_metres_does_not_block_camp_resume_while_close_anchor_requires_behind_camera(self):
        process = function_body(PROVIDER, "ProcessSuspension")
        anchor_tail = process[process.index("if Vector4.Distance(player.GetWorldPosition(), this.m_nativeAnchor)"):]
        guard = next(
            path[-1] for path in guards_for(anchor_tail, 'this.YieldDiagnostic("Resume waits until the exact stored anchor is behind the camera.");')
        )
        for anchor_dist, behind, expected_blocked in [
            (1720.0, False, False),
            (90.1, False, False),
            (90.0, False, True),
            (12.0, True, False),
        ]:
            receiver = NS(m_nativeAnchor=anchor_dist, BehindCamera=lambda pos: behind)
            bindings = dict(player=NS(GetWorldPosition=lambda: 0.0), Vector4=NS(Distance=lambda a, b: abs(a - b)))
            with self.subTest(anchor_dist=anchor_dist, behind=behind):
                self.assertEqual(evaluate(guard, receiver, bindings), expected_blocked)

    def test_dismissed_companion_spawns_at_quiet_spot_only_for_unstarted_camp_appointment_with_resident_out_of_view(self):
        for changes, expected in [
            ({}, True),
            ({"dist": 5.01}, False),
            ({"morning_plan": ["p1"]}, False),
            ({"morning_completed": True}, False),
            ({"hour": 14, "morning_day": 6, "camp_morning_day": 0}, False),
            ({"hour": 22, "morning_day": 6, "today": 4}, True),
            ({"hour": 22, "morning_day": 0, "night": 5, "invite": 5, "raid": True, "raid_pending": True}, True),
            ({"hour": 22, "morning_day": 0, "night": 5, "invite": 5, "raid": False}, True),
            ({"hour": 10, "morning_day": 0, "owe_phase": 4, "owe_only": True, "owe_ready": 5, "owe_deadline": 8}, True),
            ({"hour": 10, "morning_day": 0, "owe_phase": 4, "owe_only": True, "owe_ready": 5, "owe_deadline": 8, "owe_actor_registered": True}, False),
        ]:
            f = dict(dist=2.0, partner=True, enabled=True, cold=False, evenings=2, today=5, hour=6,
                     morning_day=6, morning_completed=False, camp_morning_day=0, morning_cursor=0,
                     morning_plan=[], night=0, invite=0, raid=False, raid_pending=False,
                     owe_phase=0, owe_only=False, owe_ready=0, owe_deadline=0, owe_actor_registered=False)
            f.update(changes)
            player = NS(GetWorldPosition=lambda: f["dist"], IsDead=lambda: False, IsInCombat=lambda: False)
            rel = NS(OnlyMissedEveningGrudge=lambda: f["owe_only"])
            partner = NS(
                GetGameInstance=lambda: "game",
                Today=lambda: f["today"], Hour=lambda: f["hour"], Cold=lambda: f["cold"],
                CampNight=lambda: f["night"],
                MorningCompleted=lambda t: f["morning_completed"],
                WaitingForChoice=lambda: False,
                OweAssetsReady=lambda: True,
                HasRegisteredCampCompanion=lambda a: f["owe_actor_registered"],
                m_campMorningDay=f["camp_morning_day"], m_campMorningCursor=f["morning_cursor"],
                m_campMorningPlan=f["morning_plan"],
                m_eveningRaidToken=1 if f["raid"] else 0,
                m_owePhase=f["owe_phase"], m_oweDeferredNight=0,
                m_oweReadyDay=f["owe_ready"], m_oweDeadlineDay=f["owe_deadline"], m_oweActor=101,
                Fact=lambda k: {"phe_evenings_together": f["evenings"], "phe_morning_after_day": f["morning_day"], "phe_evening_invite_day": f["invite"]}[k],
            )
            bindings = dict(
                player=player,
                EntityID=NS(IsDefined=bool), ArraySize=len,
                PHEConfig=NS(Get=lambda g: NS(partnerEvenings=f["enabled"], sharedRaids=True)),
                PHEPartner=NS(IsPartner=lambda g: f["partner"], MeetingPosition=lambda: 0.0),
                PHEActivities=NS(Get=lambda g: NS(RaidCelebrationPending=lambda t: f["raid_pending"])),
                PHERelationship=NS(Get=lambda g: rel),
                Vector4=NS(Distance=lambda a, b: abs(a - b)),
            )
            with self.subTest(case="partner", changes=changes):
                self.assertEqual(run(PARTNER, "CanSpawnCampGatheringCompanion", partner, bindings), expected)

        for visible, idle, allowed, expected in [(False, True, True, True), (True, True, True, False), (False, False, True, False), (False, True, False, False)]:
            resident = object()
            provider = NS(
                Enabled=lambda: True, Mode=lambda: 1, m_borrowed=False, m_suspended=False,
                m_resumeRequested=False, m_waitRestorePending=False, m_waitRestoreIssued=False,
                m_waitRestoreFailed=False, m_waitAction=None,
                ScenePending=lambda: False, StoryPending=lambda: False,
                GetGameInstance=lambda: "game",
                OnlyIdleCampResidentNear=lambda *a: idle, ResidentRadius=lambda: 80.0,
            )
            bindings = dict(
                player=object(),
                PHEVoice=NS(Get=lambda g: NS(IsBusy=lambda: False)),
                PHEActivities=NS(Get=lambda g: NS(ReservesNativeActor=lambda: False)),
                PHEPartner=NS(Get=lambda g: NS(CanSpawnCampGatheringCompanion=lambda p: allowed), NativeCampPanam=lambda g: resident),
                GameInstance=NS(GetCameraSystem=lambda g: NS(IsInCameraFrustum=lambda *a: visible)),
            )
            self.assertEqual(run(PROVIDER, "CanSpawnForCampGathering", provider, bindings), expected)


if __name__ == '__main__':
    unittest.main()
