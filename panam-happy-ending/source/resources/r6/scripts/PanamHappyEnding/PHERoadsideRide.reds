module PanamHappyEnding

// An observed journey is local to the current gameplay session. It acquires
// no actor, vehicle, scene, or dialogue ownership.
public class PHERoadsideRide extends IScriptable {
  private let m_actor: wref<ScriptedPuppet>;
  private let m_vehicle: wref<VehicleObject>;
  private let m_sampleAt: Float;
  private let m_vehiclePoint: Vector4;
  private let m_previousSpeed: Float;
  private let m_wasPaused: Bool;
  private let m_movingSeconds: Float;
  private let m_distance: Float;
  private let m_exitAt: Float;
  private let m_parked: Bool;
  private let m_stopPoint: Vector4;
  private let m_onFootAt: Float;
  private let m_ready: Bool;

  public func Start(actor: ref<ScriptedPuppet>, vehicle: ref<VehicleObject>, now: Float) -> Void {
    this.m_actor = actor;
    this.m_vehicle = vehicle;
    this.m_sampleAt = now;
    this.m_vehiclePoint = vehicle.GetWorldPosition();
    this.m_previousSpeed = AbsF(vehicle.GetCurrentSpeed());
  }

  public func Observe(game: GameInstance, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, now: Float, exitFinished: Bool, paused: Bool) -> Bool {
    let vehicle: ref<VehicleObject> = this.m_vehicle;
    let originalActor: ref<ScriptedPuppet> = this.m_actor;
    let elapsed = now - this.m_sampleAt;
    if !IsDefined(vehicle) || !vehicle.IsAttached() || !IsDefined(originalActor) || !Equals(originalActor, actor)
      || elapsed < 0.0 || elapsed > 3.0 { return false; }

    let vCar = GetMountedVehicle(player);
    let panamCar = GetMountedVehicle(actor);
    let id = vehicle.GetEntityID();
    if IsDefined(vCar) && NotEquals(vCar.GetEntityID(), id)
      || IsDefined(panamCar) && NotEquals(panamCar.GetEntityID(), id) { return false; }
    let position = vehicle.GetWorldPosition();
    let speed = AbsF(vehicle.GetCurrentSpeed());
    let distance = Vector4.Distance(position, this.m_vehiclePoint);
    if distance > MaxF(speed, this.m_previousSpeed) * elapsed * 1.7 + 3.0 { return false; }
    this.m_sampleAt = now;
    this.m_vehiclePoint = position;

    if IsDefined(vCar) && IsDefined(panamCar) {
      if this.m_exitAt > 0.0 || !PHERoadsideRide.Occupies(game, player, vehicle)
        || !PHERoadsideRide.Occupies(game, actor, vehicle) { return false; }
      if !paused && !this.m_wasPaused && speed >= 1.0 && this.m_previousSpeed >= 1.0 && distance >= elapsed * 0.75 {
        this.m_movingSeconds += elapsed;
        this.m_distance += distance;
      }
      this.m_previousSpeed = speed;
      this.m_wasPaused = paused;
      return true;
    }

    // Start the stop window when the first passenger gets out. Any old mount
    // command or seat workspot can finish during that window.
    if this.m_distance < 30.0 || this.m_movingSeconds < 3.0
      || Vector4.Distance(player.GetWorldPosition(), position) > 14.0
      || Vector4.Distance(actor.GetWorldPosition(), position) > 14.0 { return false; }
    if this.m_exitAt <= 0.0 { this.m_exitAt = now; }
    if now - this.m_exitAt > 30.0 { return false; }
    if !this.m_parked {
      if now - this.m_exitAt > 5.0 { return false; }
      if speed > 0.5 { return true; }
      this.m_parked = true;
      this.m_stopPoint = position;
    }
    if speed > 0.5 || Vector4.Distance(position, this.m_stopPoint) > 3.0 { return false; }
    if IsDefined(vCar) || IsDefined(panamCar) || !exitFinished
      || PHERoadsideRide.Occupies(game, player, vehicle) || PHERoadsideRide.Occupies(game, actor, vehicle) {
      this.m_onFootAt = 0.0;
      this.m_ready = false;
      return true;
    }

    if !PHERoadsideRide.OpenBadlands(game, player, actor) { return false; }
    if this.m_onFootAt <= 0.0 { this.m_onFootAt = now; }
    this.m_ready = now - this.m_onFootAt >= 1.0
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 3.5;
    return true;
  }

  public static func Occupies(game: GameInstance, puppet: ref<ScriptedPuppet>, vehicle: ref<VehicleObject>) -> Bool {
    let seat = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(puppet);
    return Equals(seat.parentId, vehicle.GetEntityID()) && IsNameValid(seat.slotId.id);
  }

  public func CanOffer(actor: ref<ScriptedPuppet>, now: Float) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_actor;
    return this.m_ready && IsDefined(original) && Equals(original, actor) && now - this.m_exitAt <= 30.0;
  }

  public func AwaitingInvitation(actor: ref<ScriptedPuppet>, now: Float) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_actor;
    return this.m_exitAt > 0.0 && now >= this.m_exitAt && now - this.m_exitAt <= 30.0
      && IsDefined(original) && Equals(original, actor);
  }

  public func IsOriginalActor(actor: ref<ScriptedPuppet>) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_actor;
    return IsDefined(original) && Equals(original, actor);
  }

  public func StillAtStop(game: GameInstance, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_actor;
    let vehicle: ref<VehicleObject> = this.m_vehicle;
    return IsDefined(original) && Equals(original, actor) && IsDefined(vehicle) && vehicle.IsAttached()
      && AbsF(vehicle.GetCurrentSpeed()) <= 0.5 && Vector4.Distance(vehicle.GetWorldPosition(), this.m_stopPoint) <= 3.0
      && !IsDefined(GetMountedVehicle(player)) && !IsDefined(GetMountedVehicle(actor))
      && Vector4.Distance(player.GetWorldPosition(), this.m_stopPoint) <= 14.0
      && Vector4.Distance(actor.GetWorldPosition(), this.m_stopPoint) <= 14.0
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 5.0
      && PHERoadsideRide.OpenBadlands(game, player, actor);
  }

  private static func OpenBadlands(game: GameInstance, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let hour = GameTime.Hours(GameInstance.GetTimeSystem(game).GetGameTime());
    return (hour < 4 || hour >= 19) && PHEDirector.Place(player) == PHEDirector.PlaceBadlands()
      && !IsEntityInInteriorArea(player) && !IsEntityInInteriorArea(actor) && !PHEDirector.Raining(game);
  }

  public func Status() -> String {
    if this.m_ready { return "eligible shared stop"; }
    if this.m_exitAt > 0.0 { return "waiting for the shared stop"; }
    return "shared travel observed " + FloatToStringPrec(this.m_distance, 1) + " m";
  }
}
