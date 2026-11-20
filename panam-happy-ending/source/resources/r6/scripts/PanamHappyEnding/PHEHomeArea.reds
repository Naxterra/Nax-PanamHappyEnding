module PanamHappyEnding

// Read the installed native H10 room shape. Prevention's district can remain
// stale after loading inside the apartment; it is not a room-membership test.
public class PHEHomeArea extends ScriptableSystem {
  private let m_token: ref<ResourceToken>;
  private let m_setup: ref<WorldNodeSetupWrapper>;
  private let m_outline: ref<AreaShapeOutline>;
  private let m_scanned: Bool;
  private let m_failure: String;

  public static func Get(game: GameInstance) -> ref<PHEHomeArea> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEHomeArea") as PHEHomeArea;
  }

  private func Unavailable(reason: String) -> Bool {
    if StrLen(this.m_failure) == 0 {
      this.m_failure = reason;
      PHELog.Warn(this.GetGameInstance(), "home", "H10 room unavailable: " + reason);
    }
    return false;
  }

  public func Status() -> String {
    if StrLen(this.m_failure) > 0 { return "H10 room unavailable: " + this.m_failure; }
    if !IsDefined(this.m_token) { return "H10 room has not been queried."; }
    if !this.m_token.IsLoaded() { return "H10 room geometry is loading."; }
    if !IsDefined(this.m_setup) || !IsDefined(this.m_outline) { return "H10 room geometry has not been matched."; }
    let points = this.m_outline.points;
    return "H10 room geometry ready; " + IntToString(ArraySize(points)) + " boundary points.";
  }

  private func ReadRoom(reference: GlobalNodeRef) -> Bool {
    if !IsDefined(this.m_token) {
      let depot = GameInstance.GetResourceDepot();
      let path = ResRef.FromString("base\\worlds\\03_night_city\\_compiled\\default\\quest_adca550d8d6c41f5.streamingsector");
      if !IsDefined(depot) || !depot.ResourceExists(path) { return this.Unavailable("the native room resource is missing."); }
      this.m_token = depot.LoadResource(path);
    }
    if !IsDefined(this.m_token) || this.m_token.IsFailed() { return this.Unavailable("the native room resource could not be loaded."); }
    if !this.m_token.IsLoaded() { return false; }
    if !this.m_scanned {
      this.m_scanned = true;
      let sector = this.m_token.GetResource() as worldStreamingSector;
      if !IsDefined(sector) { return this.Unavailable("the installed room resource has an unexpected type; reload after checking its provider."); }
      let count = sector.GetNodeSetupCount();
      if count < 1 || count > 256 { return this.Unavailable("the installed room layout is unsupported; reload after checking its provider."); }
      let matches = 0;
      let i = 0;
      while i < count {
        let setup = sector.GetNodeSetup(i);
        if IsDefined(setup) && Equals(Cast<GlobalNodeRef>(setup.GetGlobalNodeID()), reference) {
          matches += 1;
          let node = setup.GetNode() as worldTriggerAreaNode;
          if IsDefined(node) {
            this.m_setup = setup;
            this.m_outline = node.outline;
          }
        }
        i += 1;
      }
      if matches != 1 {
        this.m_setup = null; this.m_outline = null;
        return this.Unavailable("the exact native room is missing or ambiguous; reload after checking its provider.");
      }
      if !IsDefined(this.m_setup) || !IsDefined(this.m_outline) {
        return this.Unavailable("the exact native room has no supported outline; reload after checking its provider.");
      }
    }
    let ready = IsDefined(this.m_setup) && IsDefined(this.m_outline)
      && Equals(Cast<GlobalNodeRef>(this.m_setup.GetGlobalNodeID()), reference);
    if ready && StrLen(this.m_failure) > 0 {
      this.m_failure = "";
      PHELog.Info(this.GetGameInstance(), "home", "The native H10 room geometry is available again.");
    }
    return ready;
  }

  // The cooked native outline is planar. Reject unsupported/invalid shapes and
  // keep a small inset at walls and floor/ceiling, rather than accepting a box.
  public static func ContainsPolygon(point: Vector4, points: array<Vector4>, height: Float) -> Bool {
    let count = ArraySize(points);
    if count < 3 || count > 64 || !(height > 0.1 && height <= 10.0) { return false; }
    let floor = points[0].Z;
    if !(point.Z >= floor + 0.03 && point.Z <= floor + height - 0.03) { return false; }
    let inside = false;
    let j = count - 1;
    let i = 0;
    while i < count {
      let a = points[j];
      let b = points[i];
      if !(AbsF(b.Z - floor) <= 0.01 && AbsF(b.X) < 1000000.0 && AbsF(b.Y) < 1000000.0) { return false; }
      let dx = b.X - a.X;
      let dy = b.Y - a.Y;
      let lengthSquared = dx * dx + dy * dy;
      if !(lengthSquared > 0.000001) { return false; }
      let px = point.X - a.X;
      let py = point.Y - a.Y;
      let along = px * dx + py * dy;
      let fraction = ClampF(along / lengthSquared, 0.0, 1.0);
      let nearestX = px - fraction * dx;
      let nearestY = py - fraction * dy;
      if nearestX * nearestX + nearestY * nearestY <= 0.0009 { return false; }
      if !Equals(a.Y > point.Y, b.Y > point.Y) {
        if point.X < (b.X - a.X) * (point.Y - a.Y) / (b.Y - a.Y) + a.X { inside = !inside; }
      }
      j = i;
      i += 1;
    }
    return inside;
  }

  public func Contains(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) || !player.IsAttached() { return false; }
    let reference = ResolveNodeRefWithEntityID(CreateNodeRef("#mq000_tr_vs_apartment"), player.GetEntityID());
    let transform: Transform;
    // Reading a resource does not prove that its native world instance exists.
    if !GameInstance.GetNodeTransform(player.GetGame(), reference, transform) || !this.ReadRoom(reference) { return false; }
    let up = Quaternion.Transform(Transform.GetOrientation(transform), new Vector4(0.0, 0.0, 1.0, 0.0));
    let scale = this.m_setup.GetScale();
    if !(AbsF(up.X) < 0.001 && AbsF(up.Y) < 0.001 && up.Z > 0.999
      && scale.X > 0.0 && scale.Y > 0.0 && scale.Z > 0.0) { return false; }
    let localPoints = this.m_outline.points;
    let count = ArraySize(localPoints);
    if count < 3 || count > 64 { return false; }
    let points: array<Vector4>;
    for point in localPoints {
      ArrayPush(points, Transform.TransformPoint(transform, new Vector4(point.X * scale.X, point.Y * scale.Y, point.Z * scale.Z, 1.0)));
    }
    return PHEHomeArea.ContainsPolygon(player.GetWorldPosition(), points, this.m_outline.height * scale.Z);
  }

  // The base q001 wake-up scene drives this exact apartment door.
  public static func NearExit(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) || !player.IsAttached() { return false; }
    let position = player.GetWorldPosition();
    let reference = ResolveNodeRefWithEntityID(CreateNodeRef("#q001_door_v_flat"), player.GetEntityID());
    let door: Transform;
    if !GameInstance.GetNodeTransform(player.GetGame(), reference, door) { return false; }
    let doorPosition = Transform.GetPosition(door);
    return AbsF(position.Z - doorPosition.Z) <= 1.5 && Vector4.Distance(position, doorPosition) <= 8.0;
  }

  private cb func OnDetach() -> Void {
    this.m_token = null;
    this.m_setup = null;
    this.m_outline = null;
    this.m_scanned = false;
    this.m_failure = "";
  }
}
