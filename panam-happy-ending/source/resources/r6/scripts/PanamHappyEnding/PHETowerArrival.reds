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
    if !IsDefined(player) || !PHEConfig.Get(game).towerArrival {
      return;
    }
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    if quests.GetFact(n"phe_tower_reunion_arrival_watch") <= 0 || quests.GetFact(n"phe_tower_reunion_arrived") > 0 {
      return;
    }
    let distance: Float = Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition());
    if distance > PHETowerArrival.Radius() {
      return;
    }
    quests.SetFact(n"phe_tower_reunion_arrived", 1);
    PHELog.Info(game, "quest", "Tower camp arrival: V is " + FloatToStringPrec(distance, 1) + " m from the reunion spot, so phe_tower_reunion_arrived=1 and the scene can start.");
  }
}
