"""Replay the observed post-load ride/probe conflict through shipped methods.

Native ownership, movement and UI still require a game test. These fixtures
execute the actual observer, ride and quiet guards, rather than accepting an
invitation or marking the companion check successful on their behalf.
"""
from pathlib import Path
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_shared_job_reactions import run
from redscript_guards import function_body

DEPOT = Path(__file__).resolve().parents[2] / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
OWNER = (DEPOT / 'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')
RIDE = (DEPOT / 'PHERoadsideRide.reds').read_text(encoding='utf-8-sig')
AFFECTION = (DEPOT / 'PHEAffection.reds').read_text(encoding='utf-8-sig')
COMPANION = (DEPOT / 'PHECompanion.reds').read_text(encoding='utf-8-sig')
VOICE = (DEPOT / 'PHEVoice.reds').read_text(encoding='utf-8-sig')
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')


class RoadsideBindingTests(unittest.TestCase):
    def setUp(self):
        self.now, self.point, self.speed = 1.0, 0.0, 10.0
        self.flags = NS(enabled=True, road=True, mode=1, story=False, activity=False,
                        lover=1, tower=False, combat=False, actorCombat=False,
                        external='', native='', menu=False, tier=1, lease=False,
                        night=5, male=True, audio=True, assets=True, cold=False)
        self.partner = NS(GetGameInstance=lambda: 'game', m_lastRoadsideNight=0,
                          CampNight=lambda: self.flags.night, Fact=lambda name:self.flags.lover,
                          Cold=lambda:self.flags.cold, RoadsideAssetsReady=lambda:self.flags.assets,
                          m_roadside=None,m_roadsideUntil=0.0,Now=lambda:self.now,
                          IsTalking=lambda:False,WaitingForRoadsideChoice=lambda:False,WaitingForChoice=lambda:False,
                          RoadsideAmbientCoolingDown=lambda:False)
        self.car = NS(GetEntityID=lambda: 1, IsAttached=lambda: True,
                      GetWorldPosition=lambda: self.point, GetCurrentSpeed=lambda: self.speed)
        self.player = NS(GetWorldPosition=lambda: self.point, IsDead=lambda: False,
                         IsInCombat=lambda: self.flags.combat, GetEntityID=lambda: 7)
        self.actor = NS(GetWorldPosition=lambda: self.point, GetEntityID=lambda: 101,
                        IsAttached=lambda: True, IsDead=lambda: False)
        self.current = self.actor
        self.mounts = [self.car, self.car]
        self.affection = NS(m_kind=0, m_borrowedID=101, m_phase=0, m_returnPending=False,
                            GetGameInstance=lambda: 'game')
        self.owner = NS(m_roadsideRide=None, m_readyAt=0, m_suspended=False,
                        m_resumeRequested=False, m_borrowed=False, m_yielded=False,
                        Now=lambda: self.now, GetGameInstance=lambda: 'game',
                        Enabled=lambda: self.flags.enabled, Mode=lambda: self.flags.mode,
                        Actor=lambda: self.current, StoryPending=lambda: self.flags.story,
                        InScene=lambda a: self.affection.m_phase != 0,
                        MountBusy=lambda a: False)
        self.owner.HasLease = lambda identity, name: (self.flags.lease and self.owner.m_borrowed
            and self.current is self.actor and identity == 101 and name == 'affection')
        self.companion = NS(GetGameInstance=lambda: 'game',
                            ExternalActivityReason=lambda: self.flags.external,
                            NativePanamActivityReasonFor=lambda *a: self.flags.native,
                            PlayerState=lambda p: NS(GetInt=lambda k: self.flags.tier),
                            InBraindance=lambda: False, InMenu=lambda: self.flags.menu)
        self.bindings = dict(game='game', player=self.player, EntityID=NS(IsDefined=bool),
            GetPlayer=lambda game:self.player,
            GetMountedVehicle=lambda puppet: self.mounts[0 if puppet is self.player else 1],
            PHEConfig=NS(Get=lambda g: NS(roadsideMoments=self.flags.road,
                companionVoice=True,partnerTalk=True,everydayTalk=True)),
            PHEPartner=NS(AwaitingTowerReunion=lambda g: self.flags.tower,Get=lambda g:self.partner),
            PHEVoice=NS(IsMaleV=lambda g:self.flags.male),PHEDeps=NS(HasAudioware=lambda:self.flags.audio),
            PHEActivities=NS(Get=lambda g: NS(Active=lambda: self.flags.activity)),
            PHEAffection=NS(Get=lambda g: self.affection, Idle=lambda: 0),
            PHEStandaloneCompanion=NS(Get=lambda g: self.owner),
            PHEPartnerPresentation=NS(Get=lambda g: NS(IsBusy=lambda: False)),
            PHECompanion=NS(Get=lambda g: self.companion,
                IsMenuOrPhoneReason=lambda reason: reason in ('a menu is open', 'phone')),
            NPCPuppet=NS(IsInCombat=lambda a: self.flags.actorCombat),
            ScriptedPuppet=NS(IsDefeated=lambda a: False),
            GameInstance=NS(GetQuestsSystem=lambda g: NS(GetFact=self.fact),
                GetWorkspotSystem=lambda g: NS(IsActorInWorkspot=lambda p: False)),
            GetAllBlackboardDefs=lambda: NS(PlayerStateMachine=NS(SceneTier='tier')),
            Vector4=NS(Distance=lambda a, b: abs(a-b)), AbsF=abs, MaxF=max, StrLen=len, IntToString=str,
            NameToString=str)
        factory = lambda: self.new_ride()
        factory.Occupies = lambda g, puppet, car: self.bindings['GetMountedVehicle'](puppet) is car
        factory.OpenBadlands = lambda *args: True
        self.bindings['PHERoadsideRide'] = factory
        for method, args in [('OwnsBorrowedEntity', ('id',)), ('BindingProbeOwns', ('id',))]:
            setattr(self.affection, method, lambda *v, m=method, a=args:
                    run(AFFECTION, m, self.affection, self.bindings | dict(zip(a, v))))
        self.companion.RoadsideObservationReason = lambda p, identity: self.quiet(identity)
        self.partner.RoadsideOfferReady = lambda: run(PARTNER,'RoadsideOfferReady',self.partner,self.bindings)
        self.partner.ReservesRoadsideAmbient = lambda actor: run(PARTNER,'ReservesRoadsideAmbient',self.partner,
            self.bindings | dict(actor=actor))

    def fact(self, name):
        if name == 'sq027_panam_lover': return self.flags.lover
        return int(self.affection.m_phase != 0 or self.affection.m_returnPending)

    def quiet(self, identity=0):
        return run(COMPANION, 'QuietReasonFor', self.companion, self.bindings | dict(
            player=self.player, presentationRequest=0, presentationReservation=0,
            nativeCamp=0, bindingObservation=identity))

    def new_ride(self):
        ride = NS(m_actor=None, m_vehicle=None, m_distance=0.0, m_movingSeconds=0.0,
                  m_exitAt=0.0, m_onFootAt=0.0, m_ready=False, m_parked=False, m_wasPaused=False)
        ride.Start = lambda actor, vehicle, now: run(RIDE, 'Start', ride, self.bindings | dict(
            actor=actor, vehicle=vehicle, now=now))
        ride.Observe = lambda game, player, actor, now, exitFinished, paused: run(
            RIDE, 'Observe', ride, self.bindings | dict(game=game, player=player,
                actor=actor, now=now, exitFinished=exitFinished, paused=paused))
        ride.IsOriginalActor = lambda actor: run(RIDE,'IsOriginalActor',ride,dict(actor=actor))
        ride.StillAtStop = lambda game,player,actor: run(RIDE,'StillAtStop',ride,self.bindings | dict(
            game=game,player=player,actor=actor))
        return ride

    def tick(self, now, point=None):
        self.now = now
        if point is not None: self.point = point
        run(OWNER, 'ObserveRoadsideRide', self.owner, self.bindings)

    def drive(self):
        self.tick(1, 0)
        for now in range(2, 5): self.tick(now, (now-1)*10)
        self.speed = 0.0
        self.mounts = [None, None]
        self.tick(5)
        self.assertEqual(self.owner.m_roadsideRide.m_distance, 30.0)

    def probe(self, kind=5, identity=101, lease=True):
        self.affection.m_kind, self.affection.m_borrowedID = kind, identity
        self.affection.m_phase = 1
        self.owner.m_borrowed, self.flags.lease = True, lease

    def test_saved_shared_car_survives_only_its_own_probe_and_waits_for_release(self):
        self.drive()
        ride = self.owner.m_roadsideRide
        self.probe()
        for now in (6, 7):
            self.tick(now)
            self.assertIs(self.owner.m_roadsideRide, ride)
            self.assertFalse(ride.m_ready)
        # Ordinary conversation must still see the running scene.
        self.assertEqual(self.quiet(), 'a moment with Panam is running or returning the companion')
        self.affection.m_phase, self.affection.m_returnPending = 0, True
        self.tick(8)
        self.assertFalse(ride.m_ready)
        self.affection.m_returnPending = self.owner.m_borrowed = self.flags.lease = False
        self.tick(9); self.tick(10)
        self.assertIs(self.owner.m_roadsideRide, ride)
        self.assertTrue(run(RIDE, 'CanOffer', ride, dict(actor=self.actor, now=self.now)))
        self.assertEqual(ride.m_distance, 30.0)
        self.assertEqual(ride.m_exitAt, 5.0)

    def test_foreign_kind_identity_lease_or_actor_cancels_the_ride(self):
        for kind, identity, lease, replacement in ((4,101,True,False), (5,102,True,False),
                (5,101,False,False), (5,101,True,True)):
            with self.subTest(kind=kind, identity=identity, lease=lease, replacement=replacement):
                self.setUp(); self.drive(); self.probe(kind,identity,lease)
                if replacement: self.current = NS(**vars(self.actor))
                self.tick(6)
                self.assertIsNone(self.owner.m_roadsideRide)

    def test_probe_never_overrides_a_call_native_activity_menu_or_combat(self):
        for field, value in [('external','phone'), ('native','native quest'), ('menu',True),
                ('combat',True), ('actorCombat',True), ('story',True), ('activity',True),
                ('road',False), ('lover',0), ('tower',True), ('tier',3)]:
            with self.subTest(field=field):
                self.setUp(); self.drive(); self.probe(); setattr(self.flags,field,value)
                self.tick(6)
                self.assertIsNone(self.owner.m_roadsideRide)

    def test_probe_cannot_extend_the_original_stop_deadline(self):
        self.drive(); self.probe()
        for now in range(6, 36): self.tick(now)
        self.assertIsNotNone(self.owner.m_roadsideRide)
        self.tick(35.01)
        self.assertIsNone(self.owner.m_roadsideRide)

    def test_only_ordinary_ambient_speech_waits_for_the_same_shared_stop(self):
        self.drive()
        ride = self.owner.m_roadsideRide
        ride.AwaitingInvitation = lambda a, now: run(RIDE, 'AwaitingInvitation', ride, dict(actor=a,now=now))
        self.owner.RoadsideRide = lambda: self.owner.m_roadsideRide
        self.companion.Now = lambda: self.now
        messages = []
        self.companion.Blocked = messages.append
        voice = NS()
        voice.IsStationaryFieldPresentation = lambda category: run(VOICE, 'IsStationaryFieldPresentation', voice,
            dict(category=category))
        voice.IsAmbientPresentation = lambda category: run(VOICE, 'IsAmbientPresentation', voice,
            dict(PHEVoice=voice,category=category))
        # Execute the real entry guards before any recording is selected.
        admission = function_body(COMPANION, 'TrySpeak').split('let name:',1)[0]
        source = 'func Admission() -> Bool {' + admission + 'return true;}'
        for now, actor, category, allowed in ((6,self.actor,'greeting',False),
                (6,self.actor,'night',False), (6,self.actor,'dir_badlands',False),
                (6,self.actor,'v_hurt',True), (6,self.actor,'worried',True),
                (6,self.actor,'after_fight',True), (6,object(),'greeting',True),
                (35.01,self.actor,'greeting',True)):
            with self.subTest(now=now,category=category,actor=actor):
                self.now = now
                self.assertEqual(run(source,'Admission',self.companion,self.bindings | dict(
                    PHEVoice=voice,panam=actor,category=category)),allowed)
        self.assertTrue(messages)
        ride.m_exitAt = 0.0
        self.now = 6
        self.assertTrue(run(source,'Admission',self.companion,self.bindings | dict(
            PHEVoice=voice,panam=self.actor,category='greeting')))
        # Hearing the invitation consumes the ride, but its real replies still
        # outrank a greeting until the separate response window closes.
        self.owner.m_roadsideRide = None
        self.partner.m_roadside,self.partner.m_roadsideUntil = ride,self.now+25.0
        self.assertFalse(run(source,'Admission',self.companion,self.bindings | dict(
            PHEVoice=voice,panam=self.actor,category='greeting')))
        self.partner.m_roadside = None
        self.assertTrue(run(source,'Admission',self.companion,self.bindings | dict(
            PHEVoice=voice,panam=self.actor,category='greeting')))

    def test_exchange_reservation_covers_reply_deferral_and_post_hold_closing_line(self):
        self.drive()
        self.partner.m_roadside = self.owner.m_roadsideRide
        self.partner.m_roadsideUntil = 30.0
        # Readiness and gaze can disappear at four metres, or while the
        # closing line awaits release. None may cede its bounded ambient turn.
        self.actor.GetWorldPosition = lambda:self.point+4.0
        for choices, returned in ((True,False),(False,True)):
            self.partner.m_roadsideChoices,self.partner.m_roadsideReturned=choices,returned
            self.now=30.0
            self.assertTrue(self.partner.ReservesRoadsideAmbient(self.actor))
            self.assertFalse(self.partner.ReservesRoadsideAmbient(object()))
            self.now=30.01
            self.assertFalse(self.partner.ReservesRoadsideAmbient(self.actor))
        self.now=20.0
        self.flags.combat=True
        self.assertFalse(self.partner.ReservesRoadsideAmbient(self.actor))
        self.flags.combat=False;self.flags.actorCombat=True
        self.assertFalse(self.partner.ReservesRoadsideAmbient(self.actor))
        self.flags.actorCombat=False
        self.car.GetWorldPosition=lambda:30.0
        self.point=50.0
        self.assertFalse(self.partner.ReservesRoadsideAmbient(self.actor))

    def test_an_unavailable_or_already_heard_offer_does_not_silence_later_rides(self):
        self.drive()
        ride = self.owner.m_roadsideRide
        ride.AwaitingInvitation = lambda a, now: run(RIDE,'AwaitingInvitation',ride,dict(actor=a,now=now))
        self.owner.RoadsideRide = lambda: ride
        self.companion.Now = lambda: self.now
        self.companion.Blocked = lambda message: self.fail('No valid invitation should reserve ambient speech')
        admission = function_body(COMPANION,'TrySpeak').split('let name:',1)[0]
        source = 'func Admission() -> Bool {'+admission+'return true;}'
        voice = NS(IsAmbientPresentation=lambda category:True)
        for field,value in [('night',0),('male',False),('audio',False),('assets',False),
                ('cold',True),('lover',0),('road',False)]:
            with self.subTest(field=field):
                previous=getattr(self.flags,field);setattr(self.flags,field,value)
                self.assertTrue(run(source,'Admission',self.companion,self.bindings | dict(
                    PHEVoice=voice,panam=self.actor,category='greeting')))
                setattr(self.flags,field,previous)
        self.partner.m_lastRoadsideNight = self.flags.night
        self.assertTrue(run(source,'Admission',self.companion,self.bindings | dict(
            PHEVoice=voice,panam=self.actor,category='greeting')))


if __name__ == '__main__':
    unittest.main(verbosity=2)
