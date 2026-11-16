module PanamHappyEnding

// Detects V's arrival at the Tower reunion spot in the new Aldecaldo camp.
//
// The arrival phase's quest distance condition measured V against the camp marker node. The
// game only measures distances between entities, and the marker is not one, so the condition
// never became true in game (31 October 2026: V stood on the marker, phe_tower_reunion_arrived
// stayed 0). This check measures against the marker's world position instead, which was read
// in game while standing on the marker, and sets the same fact the quest phase would have set.
// The scene phase waits for that fact and then starts the reunion scene.
public abstract class PHETowerArrival {
  public static func MarkerPosition() -> Vector4 {
    return new Vector4(1792.9629, 2248.6345, 180.15375, 1.0);
  }

  // Close enough that the opening lines and gestures happen in front of V.
  public static func Radius() -> Float {
    return 3.5;
  }

  // Called once per companion tick.
  public static func Check(game: GameInstance, player: ref<PlayerPuppet>) -> Void {
    let gate = GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHETowerArrivalGate") as PHETowerArrivalGate;
    if IsDefined(gate) { gate.Check(player); }
  }
}

// Transient dwell is deliberately rebuilt after loading. A suspended reunion
// remains owned by its original native scene and cannot be launched again.
public class PHETowerArrivalGate extends ScriptableSystem {
  private let m_closeTicks: Int32;
  private let m_lastHint: Float;

  public func Check(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    if !IsDefined(player) {
      this.m_closeTicks = 0;
      return;
    }
    PHEPartner.PreservePendingTowerHandoff(game);
    if !PHEConfig.Get(game).towerArrival {
      this.m_closeTicks = 0;
      return;
    }
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    if quests.GetFact(n"phe_tower_reunion_arrival_watch") <= 0 || quests.GetFact(n"phe_tower_reunion_arrived") > 0 {
      this.m_closeTicks = 0;
      return;
    }
    let distance: Float = Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition());
    let board = player.GetPlayerStateMachineBlackboard();
    if distance > PHETowerArrival.Radius() || player.IsDead() || !IsDefined(board)
      || PHEActivities.Get(game).ReservesNativeActor()
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 1
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat)
      || IsDefined(GetMountedVehicle(player))
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player)
      || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 {
      this.m_closeTicks = 0;
      return;
    }
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
    if !PHEStandaloneCompanion.Get(game).NativeStoryActorReleased() {
      this.m_closeTicks = 0;
      if this.m_lastHint <= 0.0 || now - this.m_lastHint > 30.0 {
        this.m_lastHint = now;
        PHEDeps.Notify(game, "Look away from your travelling companion so she can yield to the reunion. If she is waiting here, ask her to go home first.");
        PHELog.Info(game, "quest", "Tower arrival waits for confirmed release of the owned companion before acquiring the native camp actor.");
      }
      return;
    }
    if !PHEPartner.NativeCampReunionReady(game) {
      this.m_closeTicks = 0;
      if this.m_lastHint <= 0.0 || now - this.m_lastHint > 30.0 {
        this.m_lastHint = now;
        PHEDeps.Notify(game, "Panam's camp activity must finish before the reunion can begin.");
        PHELog.Info(game, "quest", "Tower arrival waits for one attached, living and free native #panam/panam entry; no replacement requested.");
      }
      return;
    }
    this.m_closeTicks += 1;
    if this.m_closeTicks < 3 { return; }
    this.m_closeTicks = 0;
    quests.SetFact(n"phe_tower_native_actor_handoff", 1);
    quests.SetFact(n"phe_tower_reunion_arrived", 1);
    PHELog.Info(game, "quest", "Tower camp arrival: V is " + FloatToStringPrec(distance, 1) + " m from the reunion spot and free on foot for three checks; phe_tower_reunion_arrived=1.");
  }
}
