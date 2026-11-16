module PanamHappyEnding

// These plans travel through the ordinary world with the existing companion.
// They neither borrow another mod's actor nor modify its activity or quest.
public abstract class PHEOutings {
  public static func IsDate(kind: CName) -> Bool {
    return Equals(kind, n"out_beach") || Equals(kind, n"out_bar") || Equals(kind, n"out_range");
  }
  public static func Position(kind: CName) -> Vector4 {
    if Equals(kind, n"out_beach") { return new Vector4(-2191.0, -1847.0, 1.0, 1.0); }
    // Walkable interior space near El Coyote's stairs.
    if Equals(kind, n"out_bar") { return new Vector4(-1263.59998, -996.33923, 12.44137, 1.0); }
    return new Vector4(2224.0, 2000.0, 178.0, 1.0);
  }
  public static func Title(kind: CName) -> String {
    if Equals(kind, n"out_beach") { return "By the coast with Panam"; }
    if Equals(kind, n"out_bar") { return "A drink with Panam"; }
    return "Target practice with Panam";
  }
  public static func ArrivalTalk(kind: CName) -> CName {
    if Equals(kind, n"out_bar") { return n"date_bar_arrival"; }
    if Equals(kind, n"out_range") { return n"date_range_arrival"; }
    return n"date_beach_arrival";
  }
  public static func PrivatePlace(player: ref<PlayerPuppet>) -> Bool {
    return PHEActivities.AtHome(player) || PHEDirector.Place(player) == PHEDirector.PlaceCamp();
  }
}

// Observe a completed native consumption action, not an inventory grant or a
// button press. Preserve the native action and identify its actual executor.
@wrapMethod(ConsumeAction)
public func CompleteAction(gameInstance: GameInstance) -> Void {
  let item = this.GetItemData();
  let executor = this.GetExecutor();
  let drink = IsDefined(item) && (item.HasTag(n"Drink")
    || item.HasTag(n"Alcohol"));
  wrappedMethod(gameInstance);
  if drink && IsDefined(executor) && executor.IsPlayer() {
    PHEActivities.Get(gameInstance).OnDateDrink(executor as PlayerPuppet);
  }
}

// Only our exact practice target can earn practice credit. The native device
// handler remains in the chain; the authored target has no native fact actions.
@wrapMethod(Device)
protected cb func OnHitEvent(hit: ref<gameHitEvent>) -> Bool {
  let result = wrappedMethod(hit);
  PHEActivities.Get(this.GetGame()).OnPracticeHit(this, hit);
  return result;
}
