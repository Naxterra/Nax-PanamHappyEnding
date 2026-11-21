module PanamHappyEnding

// Read the installed native H10 room shape. Prevention's district can remain
// stale after loading inside the apartment; it is not a room-membership test.
public enum PHEHomeWakePlacement {
  Normal = 0,
  Retry = 1,
  Ready = 2,
  FloorUnresolved = 3
}

public class PHEHomeArea extends ScriptableSystem {
  private let m_token: ref<ResourceToken>;
  private let m_setup: ref<WorldNodeSetupWrapper>;
  private let m_outline: ref<AreaShapeOutline>;
  private let m_scanned: Bool;
  private let m_failure: String;
  private let m_followLandingFailure: String;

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

  private func RoomBoundary(player: ref<PlayerPuppet>, out points: array<Vector4>, out height: Float) -> Bool {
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
    for point in localPoints {
      ArrayPush(points, Transform.TransformPoint(transform, new Vector4(point.X * scale.X, point.Y * scale.Y, point.Z * scale.Z, 1.0)));
    }
    height = this.m_outline.height * scale.Z;
    return true;
  }

  public func Contains(player: ref<PlayerPuppet>) -> Bool {
    let points: array<Vector4>;
    let height: Float;
    return this.RoomBoundary(player, points, height) && PHEHomeArea.ContainsPolygon(player.GetWorldPosition(), points, height);
  }

  // The base q001 wake-up scene drives this exact apartment door.
  private static func ReadDoor(player: ref<PlayerPuppet>, out door: Transform) -> Bool {
    if !IsDefined(player) || !player.IsAttached() { return false; }
    let reference = ResolveNodeRefWithEntityID(CreateNodeRef("#q001_door_v_flat"), player.GetEntityID());
    return GameInstance.GetNodeTransform(player.GetGame(), reference, door);
  }

  public static func NearExit(player: ref<PlayerPuppet>) -> Bool {
    let door: Transform;
    if !PHEHomeArea.ReadDoor(player, door) { return false; }
    let position = player.GetWorldPosition();
    let doorPosition = Transform.GetPosition(door);
    return AbsF(position.Z - doorPosition.Z) <= 1.5 && Vector4.Distance(position, doorPosition) <= 8.0;
  }

  public func FindDoorLeadTarget(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, out target: Vector4) -> Bool {
    let points: array<Vector4>;
    let height: Float;
    let door: Transform;
    if !this.RoomBoundary(player, points, height) || !PHEHomeArea.ReadDoor(player, door) { return false; }
    let navigation = GameInstance.GetAINavigationSystem(player.GetGame());
    if !IsDefined(navigation) { return false; }
    let start = actor.GetWorldPosition();
    let offsets: array<Float> = [-1.6, -2.0, -2.5];
    // Negative door-local Y is the interior side of this H10 door.
    for offset in offsets {
      let desired = Transform.TransformPoint(door, new Vector4(0.0, offset, 0.0, 1.0));
      desired.Z = start.Z;
      let point = navigation.FindPointInSphereForCharacter(desired, 0.35, actor);
      if Equals(point.status, worldNavigationRequestStatus.OK) && Vector4.Distance(desired, point.point) <= 0.35
        && this.DoorLeadPath(player.GetGame(), navigation, actor, point.point, points, height) {
        target = point.point;
        return true;
      }
    }
    return false;
  }

  public func CanWalkToDoorTarget(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, target: Vector4) -> Bool {
    let points: array<Vector4>;
    let height: Float;
    let door: Transform;
    if !this.RoomBoundary(player, points, height) || !PHEHomeArea.ReadDoor(player, door)
      || Vector4.Distance(Transform.GetPosition(door), target) > 3.0 { return false; }
    let navigation = GameInstance.GetAINavigationSystem(player.GetGame());
    return IsDefined(navigation) && this.DoorLeadPath(player.GetGame(), navigation, actor, target, points, height);
  }

  private func DoorLeadPath(game: GameInstance, navigation: ref<AINavigationSystem>, actor: ref<ScriptedPuppet>,
    target: Vector4, room: array<Vector4>, height: Float) -> Bool {
    let start = actor.GetWorldPosition();
    return Vector4.Distance(start, target) >= 1.1 && this.RoomPath(game, navigation, actor, start, target, room, height);
  }

  private func RoomPath(game: GameInstance, navigation: ref<AINavigationSystem>, actor: ref<ScriptedPuppet>,
    start: Vector4, target: Vector4, room: array<Vector4>, height: Float, opt ignoreVehicles: Bool) -> Bool {
    let foot = new Vector4(0.0, 0.0, 0.10, 0.0);
    if AbsF(target.Z - start.Z) > 0.40 || !PHEHomeArea.ContainsPolygon(start + foot, room, height)
      || !PHEHomeArea.ContainsPolygon(target + foot, room, height) { return false; }
    let path = navigation.CalculatePathForCharacter(start, target, 0.4, actor);
    if !IsDefined(path) { return false; }
    let steps = path.path;
    let count = ArraySize(steps);
    if count < 2 || count > 64 || path.CalculateLength() > 18.0
      || Vector4.Distance(steps[0], start) > 0.6 || Vector4.Distance(steps[count - 1], target) > 0.5 { return false; }
    let previous = start;
    for step in steps {
      if AbsF(step.Z - target.Z) > 0.40 || !PHEHomeArea.ContainsPolygon(step + foot, room, height)
        || !ignoreVehicles && !PHETowerArrival.ApproachLegIsClear(game, previous, step) { return false; }
      previous = step;
    }
    return ignoreVehicles || PHETowerArrival.ApproachLegIsClear(game, previous, target);
  }

  private static func ReadBedAisle(player: ref<PlayerPuppet>, out aisle: Vector4) -> Bool {
    let apartment: Transform;
    let reference = ResolveNodeRefWithEntityID(CreateNodeRef("#mq000_01_sm_apartment"), player.GetEntityID());
    if !GameInstance.GetNodeTransform(player.GetGame(), reference, apartment) { return false; }
    aisle = Transform.TransformPoint(apartment, new Vector4(-3.77453, -2.79919, 0.0, 1.0));
    return true;
  }

  public static func NearNativeBed(player: ref<PlayerPuppet>) -> Bool {
    let aisle: Vector4;
    return IsDefined(player) && PHEHomeArea.ReadBedAisle(player, aisle)
      && Vector4.Distance(aisle, player.GetWorldPosition()) <= 2.0;
  }

  private static func ReadBedWakeOrigin(player: ref<PlayerPuppet>, navigation: ref<AINavigationSystem>, out origin: Vector4) -> Bool {
    let game = player.GetGame();
    if !IsDefined(navigation) {
      PHELog.Trace(game, "companion placement", "H10 sleep: navigation system unavailable.");
      return false;
    }
    let aisle: Vector4;
    if !PHEHomeArea.ReadBedAisle(player, aisle) {
      PHELog.Trace(game, "companion placement", "H10 sleep: the apartment marker is unavailable.");
      return false;
    }
    // This is the H10 aisle beside the native bed, in apartment-local space.
    // V's root is raised and inside the bed while the sleep screen is open.
    if Vector4.Distance(aisle, player.GetWorldPosition()) > 2.0 {
      PHELog.Trace(game, "companion placement", "H10 sleep: V is outside the expected native bed area.");
      return false;
    }
    let ground = navigation.FindPointInSphereForCharacter(aisle, 0.35, player);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK) || Vector4.Distance(ground.point, aisle) > 0.35 {
      PHELog.Trace(game, "companion placement", "H10 sleep: the bed-side aisle did not resolve to navigation floor.");
      return false;
    }
    origin = ground.point;
    return true;
  }

  public func SharesBedFloor(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() { return false; }
    let game = player.GetGame();
    let navigation = GameInstance.GetAINavigationSystem(game);
    let aisle: Vector4;
    let room: array<Vector4>;
    let height: Float;
    if !PHEHomeArea.ReadBedWakeOrigin(player, navigation, aisle) || !this.RoomBoundary(player, room, height) { return false; }
    let position = actor.GetWorldPosition();
    let ground = navigation.FindPointInSphereForCharacter(position, 0.35, actor);
    return Equals(ground.status, worldNavigationRequestStatus.OK) && Vector4.Distance(position, ground.point) <= 0.25
      && this.RoomPath(game, navigation, actor, ground.point, aisle, room, height, true);
  }

  // Delayed H10 sleep credit can settle after V steps away from the bed aisle during morning talk.
  public func ActorSharesH10BedFloor(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached()
      || !(this.Contains(player) || PHEHomeArea.NearExit(player)) { return false; }
    let game = player.GetGame();
    let navigation = GameInstance.GetAINavigationSystem(game);
    if !IsDefined(navigation) { return false; }
    let rawAisle: Vector4;
    if !PHEHomeArea.ReadBedAisle(player, rawAisle) { return false; }
    let aisleGround = navigation.FindPointInSphereForCharacter(rawAisle, 0.35, player);
    if NotEquals(aisleGround.status, worldNavigationRequestStatus.OK)
      || Vector4.Distance(aisleGround.point, rawAisle) > 0.35 { return false; }
    let room: array<Vector4>;
    let height: Float;
    if !this.RoomBoundary(player, room, height) { return false; }
    let position = actor.GetWorldPosition();
    let ground = navigation.FindPointInSphereForCharacter(position, 0.35, actor);
    return Equals(ground.status, worldNavigationRequestStatus.OK) && Vector4.Distance(position, ground.point) <= 0.25
      && this.RoomPath(game, navigation, actor, ground.point, aisleGround.point, room, height, true);
  }

  public func FindFollowLanding(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, out target: Vector4) -> Bool {
    let room: array<Vector4>;
    let height: Float;
    let door: Transform;
    if !this.RoomBoundary(player, room, height) || !PHEHomeArea.ReadDoor(player, door) { return false; }
    let game = player.GetGame();
    let navigation = GameInstance.GetAINavigationSystem(game);
    if !IsDefined(navigation) { return false; }
    let position = player.GetWorldPosition();
    let aisle = navigation.FindPointInSphereForCharacter(position, 0.35, actor);
    if NotEquals(aisle.status, worldNavigationRequestStatus.OK) || Vector4.Distance(aisle.point, position) > 0.35 { return false; }

    let source = actor.GetWorldPosition();
    let separation = Vector4.Distance(source, position);
    if separation > 30.0 || AbsF(source.Z - aisle.point.Z) > 0.40 { return false; }
    if separation <= 2.5 && PHEHomeArea.HasStandingSight(GameInstance.GetSpatialQueriesSystem(game), position, source) { return false; }
    let ground = navigation.FindPointInSphereForCharacter(source, 0.35, actor);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK)
      || Vector4.Distance(ground.point, source) > 0.15 { return false; }
    // Native Follow still handles distant travel and ordinary elevator trips.
    // A valid native route may cross the room boundary. The disconnected
    // landing may also be outside it, so only the destination must be inside.
    let route = navigation.CalculatePathForCharacter(ground.point, aisle.point, 0.4, actor);
    if IsDefined(route) {
      let steps = route.path;
      let count = ArraySize(steps);
      if count > 0 && Vector4.Distance(steps[count - 1], aisle.point) <= 0.50 { return false; }
    }

    let direction = Transform.GetPosition(door) - aisle.point;
    direction.Z = 0.0;
    if Vector4.Length(direction) < 1.0 { return false; }
    let forward = Vector4.Normalize(direction);
    let right = new Vector4(forward.Y, -forward.X, 0.0, 0.0);
    let distances: array<Float> = [3.0, 4.0, 2.6, 4.5];
    let sides: array<Float> = [0.0, 1.25, -1.25, 1.8, -1.8];
    let firstBlock: String;
    for distance in distances {
      for side in sides {
        let desired = aisle.point + forward * distance + right * side;
        let sample = navigation.FindPointInSphereForCharacter(desired, 0.35, actor);
        if Equals(sample.status, worldNavigationRequestStatus.OK)
          && Vector4.Distance(desired, sample.point) <= 0.35 && Vector4.Distance(source, sample.point) >= 1.5 {
          let block = PHEHomeArea.FollowLandingBlockReason(player, actor, sample.point);
          if StrLen(block) == 0 {
            if this.RoomPath(game, navigation, actor, sample.point, aisle.point, room, height) {
              this.m_followLandingFailure = "";
              target = sample.point;
              return true;
            }
            block = "the candidate's room route did not reach V";
          }
          if StrLen(firstBlock) == 0 { firstBlock = block; }
        }
      }
    }
    if StrLen(firstBlock) == 0 { firstBlock = "no nearby navigation point passed the search"; }
    if NotEquals(this.m_followLandingFailure, firstBlock) {
      this.m_followLandingFailure = firstBlock;
      PHELog.Trace(game, "companion placement", "H10 Follow planner: " + firstBlock + ".");
    }
    return false;
  }

  public static func FollowLandingClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, target: Vector4) -> Bool {
    return StrLen(PHEHomeArea.FollowLandingBlockReason(player, actor, target)) == 0;
  }

  private static func FollowLandingBlockReason(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, target: Vector4) -> String {
    let camera = GameInstance.GetCameraSystem(player.GetGame());
    let view: Transform;
    if !IsDefined(camera) || !camera.GetActiveCameraWorldTransform(view) { return "the active camera was unavailable"; }
    if camera.IsInCameraFrustum(actor, 2.0, 0.8) { return "the original companion was in the camera frustum"; }
    let eye = Transform.GetPosition(view);
    let position = player.GetWorldPosition();
    if Vector4.Distance(eye, position + new Vector4(0.0, 0.0, 1.50, 0.0)) > 1.4 { return "the camera was away from V"; }
    // The full standing box must lie behind the camera or beyond one common
    // edge of the view before a move is allowed.
    let behind = true;
    let left = true;
    let right = true;
    let above = true;
    let below = true;
    let sides: array<Float> = [-0.50, 0.50];
    let heights: array<Float> = [0.0, 1.90];
    let forward = camera.GetActiveCameraForward();
    for x in sides {
      for y in sides {
        for z in heights {
          let corner = target + new Vector4(x, y, z, 0.0);
          let depth = Vector4.Dot(corner - eye, forward);
          behind = behind && depth < -0.10;
          let projected = camera.ProjectPoint(PHEHomeArea.ProjectionPoint(corner, forward, depth));
          let valid = projected.W > 0.0 && projected.Z > 0.0;
          left = left && valid && projected.X < -1.15;
          right = right && valid && projected.X > 1.15;
          above = above && valid && projected.Y > 1.15;
          below = below && valid && projected.Y < -1.15;
        }
      }
    }
    if !behind && !left && !right && !above && !below { return "the landing box was not fully outside the camera view"; }
    return PHEHomeArea.WakePointBlockReason(player, actor, position, target);
  }

  private static func ProjectionPoint(corner: Vector4, forward: Vector4, depth: Float) -> Vector4 {
    // A corner behind the near plane has no valid projection. Advancing it
    // along the camera axis keeps its lateral coordinates and brings its
    // projection closer to the center. If every corner is still beyond the
    // same edge after that conservative shift, the box cannot enter the view.
    let shift = MaxF(0.5 - depth, 0.0);
    return new Vector4(corner.X + forward.X * shift, corner.Y + forward.Y * shift, corner.Z + forward.Z * shift, corner.W);
  }

  public func FindWakePlacement(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, out target: Vector4,
    opt underSleepScreen: Bool) -> PHEHomeWakePlacement {
    let game = player.GetGame();
    let navigation = GameInstance.GetAINavigationSystem(game);
    let playerPosition = player.GetWorldPosition();
    let start = actor.GetWorldPosition();
    let room: array<Vector4>;
    let height: Float;
    let door: Transform;
    let foot = new Vector4(0.0, 0.0, 0.10, 0.0);
    if underSleepScreen && !PHEHomeArea.ReadBedWakeOrigin(player, navigation, playerPosition) { return PHEHomeWakePlacement.Retry; }
    let maxStart = 6.0;
    if underSleepScreen { maxStart = 12.0; }
    if Vector4.Distance(start, playerPosition) <= 2.5 || Vector4.Distance(start, playerPosition) > maxStart
      || AbsF(start.Z - playerPosition.Z) > 0.40 { return PHEHomeWakePlacement.Normal; }
    if !IsDefined(navigation) {
      PHELog.Trace(game, "companion placement", "H10 wake planner: navigation system unavailable.");
      return PHEHomeWakePlacement.Retry;
    }
    if !this.RoomBoundary(player, room, height) {
      PHELog.Trace(game, "companion placement", "H10 wake planner: the native room boundary is unavailable.");
      return PHEHomeWakePlacement.Retry;
    }
    if !PHEHomeArea.ReadDoor(player, door) {
      PHELog.Trace(game, "companion placement", "H10 wake planner: the native door marker is unavailable.");
      return PHEHomeWakePlacement.Retry;
    }
    if !PHEHomeArea.ContainsPolygon(start + foot, room, height)
      || !PHEHomeArea.ContainsPolygon(playerPosition + foot, room, height) { return PHEHomeWakePlacement.Normal; }
    let ground = navigation.FindPointInSphereForCharacter(start, 0.35, actor);
    if NotEquals(ground.status, worldNavigationRequestStatus.OK)
      || Vector4.Distance(start, ground.point) > 0.15 { return PHEHomeWakePlacement.FloorUnresolved; }

    let doorPoints: array<Vector4>;
    let doorOffsets: array<Float> = [-1.6, -2.0, -2.5];
    for offset in doorOffsets {
      let desired = Transform.TransformPoint(door, new Vector4(0.0, offset, 0.0, 1.0));
      desired.Z = start.Z;
      let point = navigation.FindPointInSphereForCharacter(desired, 0.35, actor);
      if Equals(point.status, worldNavigationRequestStatus.OK)
        && Vector4.Distance(desired, point.point) <= 0.35 && PHEHomeArea.ContainsPolygon(point.point + foot, room, height) {
        if !underSleepScreen && this.RoomPath(game, navigation, actor, start, point.point, room, height, true) {
          return PHEHomeWakePlacement.Normal;
        }
        ArrayPush(doorPoints, point.point);
      }
    }
    if ArraySize(doorPoints) == 0 {
      PHELog.Trace(game, "companion placement", "H10 wake planner: the inside of the door has no validated navigation point.");
      return PHEHomeWakePlacement.Retry;
    }
    if underSleepScreen && this.RoomPath(game, navigation, actor, start, playerPosition, room, height, true) {
      return PHEHomeWakePlacement.Normal;
    }

    let direction = Transform.GetPosition(door) - playerPosition;
    direction.Z = 0.0;
    if Vector4.Length(direction) <= 4.5 { return PHEHomeWakePlacement.Normal; }
    let forward = Vector4.Normalize(direction);
    let right = new Vector4(forward.Y, -forward.X, 0.0, 0.0);
    let distances: array<Float> = [3.0, 4.0];
    if underSleepScreen { ArrayPush(distances, 2.6); }
    let sides: array<Float> = [0.0, 1.25, -1.25];
    let available: Bool;
    let clearCount: Int32;
    let sleepBlock: String;
    for distance in distances {
      for side in sides {
        let desired = playerPosition + forward * distance + right * side;
        desired.Z = start.Z;
        let point = navigation.FindPointInSphereForCharacter(desired, 0.35, actor);
        if Equals(point.status, worldNavigationRequestStatus.OK)
          && Vector4.Distance(desired, point.point) <= 0.35 && Vector4.Distance(start, point.point) >= 1.5
          && PHEHomeArea.ContainsPolygon(point.point + foot, room, height) {
          if underSleepScreen {
            let block = PHEHomeArea.WakePointBlockReason(player, actor, playerPosition, point.point);
            if StrLen(block) == 0 {
              clearCount += 1;
              // Require a route to the aisle before treating this candidate as connected to V.
              if this.RoomPath(game, navigation, actor, point.point, playerPosition, room, height) {
                if this.RoomPath(game, navigation, actor, start, point.point, room, height, true) {
                  return PHEHomeWakePlacement.Normal;
                }
                if !available {
                  available = true;
                  target = point.point;
                }
              }
            }
            if StrLen(sleepBlock) == 0 && StrLen(block) > 0 { sleepBlock = block; }
          } else {
            if this.RoomPath(game, navigation, actor, start, point.point, room, height, true) { return PHEHomeWakePlacement.Normal; }
            if !available && PHEHomeArea.WakePointClear(player, actor, point.point) {
              for doorPoint in doorPoints {
                if this.RoomPath(game, navigation, actor, point.point, doorPoint, room, height) {
                  available = true;
                  target = point.point;
                  break;
                }
              }
            }
          }
        }
      }
    }
    if available { return PHEHomeWakePlacement.Ready; }
    if underSleepScreen {
      PHELog.Trace(game, "companion placement", "H10 sleep planner: " + IntToString(clearCount)
        + " clear standing points, none connected to the bedside aisle.");
      if StrLen(sleepBlock) > 0 { PHELog.Trace(game, "companion placement", "H10 sleep planner first rejection: " + sleepBlock + "."); }
    } else {
      PHELog.Trace(game, "companion placement", "H10 wake planner: no clear point connected to the room entrance.");
    }
    return PHEHomeWakePlacement.Retry;
  }

  public static func WakePointClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, point: Vector4) -> Bool {
    let position = player.GetWorldPosition();
    let camera = GameInstance.GetCameraSystem(player.GetGame());
    let view: Transform;
    if !IsDefined(camera) || !camera.GetActiveCameraWorldTransform(view)
      || camera.IsInCameraFrustum(actor, 2.0, 0.8) { return false; }
    let eye = Transform.GetPosition(view);
    let head = position + new Vector4(0.0, 0.0, 1.50, 0.0);
    let offset = point + new Vector4(0.0, 0.0, 1.0, 0.0) - eye;
    return Vector4.Distance(head, eye) <= 1.4 && Vector4.Length(offset) >= 2.0
      && Vector4.Dot(Vector4.Normalize(offset), camera.GetActiveCameraForward()) < -0.10
      && StrLen(PHEHomeArea.WakePointBlockReason(player, actor, position, point)) == 0;
  }

  private static func WakePointBlockReason(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, position: Vector4, point: Vector4) -> String {
    let game = player.GetGame();
    let spatial = GameInstance.GetSpatialQueriesSystem(game);
    if !IsDefined(spatial) { return "spatial queries were unavailable"; }
    if AbsF(position.Z - point.Z) > 0.40 { return "the two standing heights differed by more than 0.40 m"; }
    let separation = Vector4.Distance(position, point);
    if separation < 2.3 || separation > 4.8 { return "the landing point was out of standing range"; }
    let center = new Vector4(point.X, point.Y, point.Z + 1.0, point.W);
    let dimensions = new Vector4(0.38, 0.38, 0.84, 0.0);
    let top = point + new Vector4(0.0, 0.0, 0.24, 0.0);
    let bottom = point - new Vector4(0.0, 0.0, 0.26, 0.0);
    let floorHit: TraceResult;
    if !spatial.SyncRaycastByCollisionGroup(top, bottom, n"Static", floorHit) { return "the floor ray missed"; }
    if !TraceResult.IsValid(floorHit) { return "the reported floor hit was invalid"; }
    // The same target returned no overlap through the isolated native query.
    // Give each collision group its own output, independent of the floor hit.
    let solidHit: TraceResult;
    if spatial.Overlap(dimensions, center, new EulerAngles(), n"Static", solidHit) { return "a solid overlapped the standing box"; }
    let vehicleHit: TraceResult;
    if spatial.Overlap(dimensions, center, new EulerAngles(), n"Vehicle", vehicleHit) { return "a vehicle overlapped the standing box"; }
    if !PHEHomeArea.HasStandingSight(spatial, position, point) { return "standing sight was blocked"; }
    for other in player.GetNPCsAroundObject(6.0) {
      if IsDefined(other) && NotEquals(other, actor)
        && Vector4.Distance(other.GetWorldPosition(), point) < 0.90 { return "another NPC occupied the landing point"; }
    }
    return "";
  }

  private static func HasStandingSight(spatial: ref<SpatialQueriesSystem>, listener: Vector4, speaker: Vector4) -> Bool {
    let head = new Vector4(0.0, 0.0, 1.50, 0.0);
    let trace: TraceResult;
    return IsDefined(spatial) && !spatial.SyncRaycastByCollisionGroup(listener + head, speaker + head, n"Static", trace);
  }

  public func WakeRoomBlockReason(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> String {
    let room: array<Vector4>;
    let height: Float;
    if !this.RoomBoundary(player, room, height) { return "the H10 room is unavailable"; }
    let listener = player.GetWorldPosition();
    let speaker = actor.GetWorldPosition();
    let foot = new Vector4(0.0, 0.0, 0.10, 0.0);
    if !PHEHomeArea.ContainsPolygon(listener + foot, room, height)
      || !PHEHomeArea.ContainsPolygon(speaker + foot, room, height) { return "V and Panam are not both inside H10"; }
    if AbsF(listener.Z - speaker.Z) > 0.6 { return "V and Panam are on different levels"; }
    let spatial = GameInstance.GetSpatialQueriesSystem(player.GetGame());
    if !IsDefined(spatial) { return "the room collision query is unavailable"; }
    if !PHEHomeArea.HasStandingSight(spatial, listener, speaker) { return "the standing view between V and Panam is blocked"; }
    return "";
  }

  private cb func OnDetach() -> Void {
    this.m_token = null;
    this.m_setup = null;
    this.m_outline = null;
    this.m_scanned = false;
    this.m_failure = "";
    this.m_followLandingFailure = "";
  }
}
