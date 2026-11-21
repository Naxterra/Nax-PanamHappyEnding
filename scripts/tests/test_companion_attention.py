"""Verify companion facing, inter-line conversation holds, choice reservation, and continuous gaze."""
import math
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
COMPANION = (DEPOT / 'PHEStandaloneCompanion.reds').read_text(encoding='utf-8-sig')
VOICE = (DEPOT / 'PHEVoice.reds').read_text(encoding='utf-8-sig')
ACTIVITIES = (DEPOT / 'PHEActivities.reds').read_text(encoding='utf-8-sig')


class Vec:
    def __init__(self, x=0.0, y=0.0, z=0.0, w=0.0):
        self.X, self.Y, self.Z, self.W = float(x), float(y), float(z), float(w)

    def __sub__(self, other):
        return Vec(self.X - other.X, self.Y - other.Y, self.Z - other.Z)

    @staticmethod
    def EmptyVector():
        return Vec()

    @staticmethod
    def Distance(a, b):
        return math.sqrt((a.X - b.X) ** 2 + (a.Y - b.Y) ** 2 + (a.Z - b.Z) ** 2)

    @staticmethod
    def Length(v):
        return math.sqrt(v.X ** 2 + v.Y ** 2 + v.Z ** 2)

    @staticmethod
    def Length2D(v):
        return math.hypot(v.X, v.Y)

    @staticmethod
    def Normalize(v):
        n = Vec.Length(v)
        return Vec(v.X / n, v.Y / n, v.Z / n)

    @staticmethod
    def GetAngleBetween(a, b):
        dot = max(-1.0, min(1.0, (a.X * b.X + a.Y * b.Y + a.Z * b.Z) / (Vec.Length(a) * Vec.Length(b))))
        return math.degrees(math.acos(dot))


def actor_obj(entity_id=101, pos=None, fwd=None, vel=None, combat=False, attached=True, dead=False):
    pos = pos or Vec(0.0, 0.0, 0.0)
    fwd = fwd or Vec(0.0, 1.0, 0.0)
    vel = vel or Vec(0.0, 0.0, 0.0)
    return NS(
        GetEntityID=lambda: entity_id,
        GetWorldPosition=lambda: Vec(pos.X, pos.Y, pos.Z),
        GetWorldForward=lambda: Vec(fwd.X, fwd.Y, fwd.Z),
        GetVelocity=lambda: Vec(vel.X, vel.Y, vel.Z),
        IsInCombat=lambda: combat,
        IsAttached=lambda: attached,
        IsDead=lambda: dead,
    )


class CompanionAttentionTests(unittest.TestCase):
    def test_choice_reservation_and_conversation_hold_keep_panam_still_unless_following_v(self):
        actor = actor_obj(101)
        player = actor_obj(1)
        flags = NS(waiting=True, owe=True, owe_actor=101, roadside=False, roadside_actor=None,
                   job=False, job_actor=0, act_choice=False, talk=False, follow_v=False, dist=2.0,
                   player_vehicle=None, actor_vehicle=None)
        activities = NS(ReservesChoiceActor=lambda eid: flags.act_choice and eid == 101,
                        BeforeWeGoFollowV=lambda tok: flags.follow_v)
        partner = NS(
            GetGameInstance=lambda: 'game',
            m_oweActor=101,
            m_roadside=None,
            m_jobTalkActor=101,
            m_activityToken=7,
            WaitingForChoice=lambda: flags.waiting,
            WaitingForOweChoice=lambda: flags.owe,
            WaitingForRoadsideChoice=lambda: flags.roadside,
            HasJobReplyPage=lambda p: flags.job,
            ReservesConversationActor=lambda a: flags.talk,
            Get=lambda g: partner,
        )
        get_mounted = lambda obj: flags.player_vehicle if obj is player else flags.actor_vehicle
        partner.ReservesChoiceActor = lambda a: run(
            PARTNER, 'ReservesChoiceActor', partner,
            dict(actor=a, GetPlayer=lambda g: player, IsDefined=lambda x: x is not None,
                 GetMountedVehicle=get_mounted,
                 EntityID=NS(IsDefined=bool), ScriptedPuppet=NS(IsDefeated=lambda a: False),
                 NPCPuppet=NS(IsInCombat=lambda a: False), Vector4=Vec,
                 PHEActivities=NS(Get=lambda g: activities))
        )
        hold = lambda: run(
            PARTNER, 'WantsConversationHold', partner,
            dict(actor=actor, GetPlayer=lambda g: player, IsDefined=lambda x: x is not None,
                 GetMountedVehicle=get_mounted, PHEActivities=NS(Get=lambda g: activities))
        )
        self.assertTrue(hold())
        flags.player_vehicle = 'car'
        self.assertFalse(hold())
        flags.player_vehicle = None
        flags.waiting = False
        flags.talk = True
        self.assertTrue(hold())
        flags.follow_v = True
        self.assertFalse(hold())
        flags.waiting = True
        flags.owe = False
        flags.act_choice = True
        self.assertTrue(hold())
        res_act = function_body(ACTIVITIES, 'ReservesChoiceActor')
        self.assertIn('WaitingForBeforeWeGoChoice()', res_act)
        self.assertIn('WaitingForMarriedRoadChoice()', res_act)
        hold_body = function_body(COMPANION, 'MaintainConversationHold')
        self.assertIn('this.m_roleMode == 4 ? 4.5 : 4.0', hold_body)

    def test_pre_dialogue_facing_rotates_away_facing_companion_with_bounded_wait(self):
        player = actor_obj(1, pos=Vec(0.0, 2.0, 0.0))
        facing_away = actor_obj(101, pos=Vec(0.0, 0.0, 0.0), fwd=Vec(0.0, -1.0, 0.0))
        facing_player = actor_obj(101, pos=Vec(0.0, 0.0, 0.0), fwd=Vec(0.0, 1.0, 0.0))
        commands = []
        ai = NS(SendCommand=lambda cmd: commands.append(cmd) or True,
                CancelCommand=lambda cmd: None, ReleaseReservedSeat=lambda: None)
        for obj in (facing_away, facing_player):
            obj.GetAIControllerComponent = lambda ai=ai: ai
        state = NS(
            m_id=101, m_borrowed=False, m_rotate=None, m_rotateDeadline=0.0, m_nextRotateAt=0.0,
            m_follow=None, m_hold=None, m_mount=None, m_depart=None, m_departDeadline=0.0,
            m_staleFollowTicks=0, m_roleMode=1,
            GetGameInstance=lambda: 'game', UsesStandalone=lambda: True, Enabled=lambda: True,
            InScene=lambda a: False, MountBusy=lambda a: False, Now=lambda: 100.0,
            ResetWalkOut=lambda: None, ClearMountReceipt=lambda: None,
        )
        env_base = dict(
            GetPlayer=lambda g: player, IsDefined=lambda x: x is not None,
            EntityID=lambda: 0, Vector4=Vec, GetMountedVehicle=lambda a: None,
            NPCPuppet=NS(IsInCombat=lambda a: False),
            GameInstance=NS(GetWorkspotSystem=lambda g: NS(IsActorInWorkspot=lambda a: False)),
            AIHumanComponent=NS(SetCurrentRole=lambda a, r: None),
            AINoRole=lambda: NS(), AIPositionSpec=NS(SetEntity=lambda spec, ent: None),
            AIRotateToCommand=lambda: NS(target=None, angleTolerance=0.0, speed=0.0),
        )
        state.FacingAngleToPlayer = lambda p, a: run(COMPANION, 'FacingAngleToPlayer', state, env_base | dict(player=p, actor=a))
        state.StopCommands = lambda a: run(COMPANION, 'StopCommands', state, env_base | dict(actor=a))
        state.SendRotateTowardPlayer = lambda p, a, tol, mode: run(
            COMPANION, 'SendRotateTowardPlayer', state, env_base | dict(player=p, actor=a, tolerance=tol, roleMode=mode)
        )
        # Facing straight toward V: proceeds immediately without rotating.
        self.assertFalse(run(COMPANION, 'EnsureDialogueFacing', state,
                             env_base | dict(player=player, actor=facing_player, turnActor=0, turnUntil=0.0)))
        self.assertEqual(len(commands), 0)
        # Facing 180 deg away: dispatches AIRotateToCommand and holds briefly while turning.
        turn_wait = run(COMPANION, 'EnsureDialogueFacing', state,
                        env_base | dict(player=player, actor=facing_away, turnActor=0, turnUntil=0.0))
        self.assertTrue(turn_wait)
        self.assertEqual(len(commands), 1)
        # Bounded timeout: once turnUntil has passed, dialogue always proceeds.
        state.Now = lambda: 101.5
        self.assertFalse(run(COMPANION, 'EnsureDialogueFacing', state,
                             env_base | dict(player=player, actor=facing_away, turnActor=101, turnUntil=101.2)))

    def test_attention_refreshes_stale_follow_rotates_idle_and_releases_gaze_safely(self):
        # Verify FaceV and UpdateCompanionGaze suppress head idle cleanly and remove look-ats on leave/combat/borrow.
        face_v = function_body(VOICE, 'FaceV')
        self.assertIn('head.suppress = 1.0;', face_v)
        gaze_fn = function_body(COMPANION, 'UpdateCompanionGaze')
        for guard in ('!player.IsInCombat()', '!NPCPuppet.IsInCombat(actor)',
                      '!this.m_yielded', '!this.m_borrowed', '!this.InScene(actor)',
                      'IsActorInWorkspot(actor)', '!IsDefined(GetMountedVehicle(actor))',
                      '!PHEAffection.Get(game).OwnsBorrowedEntity(actor.GetEntityID())',
                      '<= 8.0', 'head.suppress = 1.0;', 'this.ClearCompanionGaze();'):
            self.assertIn(guard, gaze_fn)
        self.assertIn('this.ClearCompanionGaze();', function_body(COMPANION, 'Borrow'))
        tick_fn = function_body(COMPANION, 'Tick')
        self.assertGreaterEqual(tick_fn.count('this.ClearCompanionGaze();'), 9)
        self.assertIn('this.ClearCompanionGaze();', function_body(COMPANION, 'ProcessSuspension'))
        apply_fn = function_body(COMPANION, 'ApplyRole')
        self.assertIn('if mode == 1 && this.m_roleMode == 5', apply_fn)
        service = function_body(COMPANION, 'ServiceCompanionAttention')
        self.assertIn('distance > 4.8', service)
        self.assertIn('this.m_staleFollowTicks >= 2', service)
        self.assertIn('this.FacingAngleToPlayer(player, actor) > 50.0', service)


if __name__ == '__main__':
    unittest.main()
