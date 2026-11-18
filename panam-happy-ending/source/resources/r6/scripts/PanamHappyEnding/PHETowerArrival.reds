module PanamHappyEnding

// The static camp marker identifies the area, not the native resident's pose.
// Arrival and the temporary guidance pin follow the exact #panam/panam entry.
public abstract class PHETowerArrival {
  public static func MarkerPosition() -> Vector4 {
    return new Vector4(1792.9629, 2248.6345, 180.15375, 1.0);
  }

  // The paired animation still needs V immediately beside the resident.
  public static func Radius() -> Float {
    return 3.5;
  }
  // A free resident may walk over. A resident already owned by a native scene
  // needs V beside her; our scene does not take over that owner's locomotion.
  public static func ArrivalRadius() -> Float { return 8.0; }
  public static func CloseArrivalRadius() -> Float { return 2.0; }
  // Matches the optional short MoveTo in the reunion scene.
  public static func KissStepDistance() -> Float { return 0.85; }
  public static func CampAreaRadius() -> Float { return 90.0; }
  public static func AnchorPath() -> String {
    return "quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp/phe_tower_camp_marker";
  }
  public static func InCampArea(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(player) && IsDefined(actor)
      && Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= PHETowerArrival.CampAreaRadius()
      && Vector4.Distance(actor.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= PHETowerArrival.CampAreaRadius();
  }

  public static func NativeSceneAdmissionIsClear(game: GameInstance, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) { return false; }
    let sceneSystem = GameInstance.GetSceneSystem(game);
    if !IsDefined(sceneSystem) { return false; }
    let scenes = sceneSystem.GetScriptInterface();
    if !IsDefined(scenes) { return false; }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    let distance = Vector4.Distance(playerPosition, actorPosition);
    if scenes.IsEntityInScene(actor.GetEntityID()) {
      return distance <= PHETowerArrival.CloseArrivalRadius()
        && AbsF(playerPosition.Z - actorPosition.Z) <= 0.5;
    }
    return distance <= PHETowerArrival.ArrivalRadius();
  }

  public static func ApproachLegIsClear(game: GameInstance, legStart: Vector4, legEnd: Vector4) -> Bool {
    let spatial = GameInstance.GetSpatialQueriesSystem(game);
    if !IsDefined(spatial) { return false; }
    let delta = legEnd - legStart;
    let step = delta;
    let subdivisions = 1.0;
    // Static walkability comes from this exact NPC's native path and the
    // collision-aware native MoveTo. A generic player-sized Static box can
    // intersect the resident's authored idle workspot before she even moves.
    // Keep a separate vehicle corridor; the final paired space still requires
    // both Static and Vehicle clearance after the actual walk has completed.
    while Vector4.Length(step) > 0.5 || AbsF(step.Z) > 0.2 {
      subdivisions = subdivisions * 2.0;
      if subdivisions > 128.0 { return false; }
      step = step * 0.5;
    }
    let horizontal = new Vector4(step.X, step.Y, 0.0, 0.0);
    let angle: EulerAngles;
    if Vector4.Length(horizontal) > 0.001 {
      angle = Quaternion.ToEulerAngles(Quaternion.BuildFromDirectionVector(Vector4.Normalize(horizontal)));
    }
    let dimensions = new Vector4(0.45, Vector4.Length(horizontal) * 0.5 + 0.45, 0.9, 0.0);
    let origin = legStart;
    let index = 0.0;
    let trace: TraceResult;
    while index < subdivisions {
      let end = origin + step;
      let center = (origin + end) * 0.5;
      center.Z += 1.1;
      if spatial.Overlap(dimensions, center, angle, n"Vehicle", trace) { return false; }
      origin = end;
      index += 1.0;
    }
    return true;
  }
  public static func ApproachIsClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() { return false; }
    let game = player.GetGame();
    let navigation = GameInstance.GetAINavigationSystem(game);
    if !IsDefined(navigation) { return false; }
    let actorPosition = actor.GetWorldPosition();
    let playerPosition = player.GetWorldPosition();
    let path = navigation.CalculatePathForCharacter(actorPosition, playerPosition, 0.4, actor);
    if !IsDefined(path) { return false; }
    let points = path.path;
    if ArraySize(points) == 0 || ArraySize(points) > 128 { return false; }
    let length = path.CalculateLength();
    if !(length > 0.0 && length <= 24.0)
      || Vector4.Distance(points[0], actorPosition) > 0.6
      || Vector4.Distance(points[ArraySize(points) - 1], playerPosition) > 0.6 { return false; }
    let previous = actorPosition;
    let walked = 0.0;
    let index: Int32 = 0;
    while index < ArraySize(points) {
      let point = points[index];
      walked += Vector4.Distance(previous, point);
      if !(walked <= 24.0) || !PHETowerArrival.ApproachLegIsClear(game, previous, point) { return false; }
      previous = point;
      index += 1;
    }
    walked += Vector4.Distance(previous, playerPosition);
    return walked <= 24.0 && PHETowerArrival.ApproachLegIsClear(game, previous, playerPosition);
  }

  // This narrowly permits the existing resident's idle default workspot for
  // the pending arrival only. Ordinary speech and affection receive no waiver.
  private static func IdleDefaultWorkspot(actor: ref<ScriptedPuppet>) -> Bool {
    let controller = actor.GetAIControllerComponent();
    if !IsDefined(controller) || controller.GetActiveCommandsCount() != 1 { return false; }
    let command = controller.GetEnqueuedOrExecutingCommand(n"AIBaseUseWorkspotCommand", true) as scnUseSceneWorkspotCommand;
    // Positive provenance of the idle default scene, not a scene flag or a
    // generic workspot command. This only reads ownership; the native reunion
    // graph must still acquire and release the resident itself.
    // FNV64 of base\quest\primary_characters\default_dialogues\panam_default.scene.
    return IsDefined(command) && Equals(controller.GetCommandState(command), AICommandState.Executing)
      && command.sceneInstanceId.sceneId.resPathHash == 11466136968312877505ul;
  }

  public static func PermitsIdleCampActor(game: GameInstance, player: ref<PlayerPuppet>, id: EntityID) -> Bool {
    let q = GameInstance.GetQuestsSystem(game);
    if !IsDefined(player) || !EntityID.IsDefined(id) || !PHEConfig.Get(game).towerArrival
      || q.GetFact(n"phe_tower_reunion_started") <= 0 || q.GetFact(n"phe_tower_reunion_arrival_watch") <= 0
      || q.GetFact(n"phe_tower_reunion_arrived") > 0 || q.GetFact(n"phe_tower_reunion_scene_done") > 0
      || q.GetFact(n"holo_setup_started") > 0 || player.IsDead() || player.IsInCombat()
      || IsDefined(GetMountedVehicle(player)) || PHEActivities.Get(game).ReservesNativeActor()
      || StrLen(PHEStandaloneCompanion.Get(game).NativeEndingReason()) > 0
      || StrLen(PHECompanion.Get(game).ExternalActivityReason()) > 0 { return false; }
    let actor = PHEPartner.NativeCampPanam(game);
    if !IsDefined(actor) || NotEquals(id, actor.GetEntityID()) || !PHETowerArrival.InCampArea(player, actor)
      || !PHEPartner.NativeCampReunionReady(game) { return false; }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    if Vector4.Distance(playerPosition, actorPosition) > PHETowerArrival.ArrivalRadius()
      || !PHETowerArrival.ApproachIsClear(player, actor) { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    let blackboards = GameInstance.GetBlackboardSystem(game);
    let ui = blackboards.Get(GetAllBlackboardDefs().UI_System);
    let bd = blackboards.Get(GetAllBlackboardDefs().Braindance);
    let phone = GameInstance.GetPhoneManager(game);
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    if !IsDefined(board) || !IsDefined(ui) || !IsDefined(bd) || !IsDefined(scenes) || !IsDefined(phone) || phone.IsPhoneCallActive()
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat)
      || ui.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu) || bd.GetBool(GetAllBlackboardDefs().Braindance.IsActive)
      || scenes.IsEntityInDialogue(player.GetEntityID())
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player) { return false; }
    let tier = board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier);
    if tier != 1 && (tier != 2 || !scenes.IsEntityInScene(player.GetEntityID())
      || !PHETowerArrival.IdleDefaultWorkspot(actor)) { return false; }
    if !PHETowerArrival.NativeSceneAdmissionIsClear(game, player, actor) { return false; }
    let nearby: array<ref<NPCPuppet>> = player.GetNPCsAroundObject(12.0);
    if ArraySize(nearby) == 0 || ArraySize(nearby) > 64 { return false; }
    let observedResident = false;
    for other in nearby {
      if !IsDefined(other) || !other.IsAttached() { return false; }
      if Equals(other.GetEntityID(), id) { observedResident = true; }
      let otherPosition = other.GetWorldPosition();
      if AbsF(playerPosition.Z - otherPosition.Z) <= 0.5
        && scenes.IsEntityInDialogue(other.GetEntityID()) { return false; }
    }
    return observedResident;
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
  private let m_closeApproachHinted: Bool;
  private let m_lastHint: Float;
  private let m_resident: EntityID;
  private let m_residentPosition: Vector4;
  private let m_residentYaw: Float;
  private let m_residentSceneKnown: Bool;
  private let m_residentInScene: Bool;
  private let m_pin: NewMappinID;
  private let m_pinActor: EntityID;
  private let m_pinPosition: Vector4;
  private persistent let m_kissGateState: Int32;
  private persistent let m_kissActor: EntityID;
  private persistent let m_kissEntryBefore: Int32;
  private persistent let m_kissClear: Int32;
  private let m_kissRestoreCheck: Bool;

  private func ClearPin() -> Void {
    if this.m_pin.value != 0ul { GameInstance.GetMappinSystem(this.GetGameInstance()).UnregisterMappin(this.m_pin); }
    this.m_pin = new NewMappinID(0ul);
    this.m_pinActor = new EntityID();
  }
  private func SetCampAnchor(visible: Bool) -> Void {
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    if !IsDefined(journal) { return; }
    let entry = journal.GetEntryByString(PHETowerArrival.AnchorPath(), "gameJournalQuestMapPin");
    if !IsDefined(entry) { return; }
    let state = visible ? gameJournalEntryState.Active : gameJournalEntryState.Inactive;
    // The quest phase can activate this entry after our previous check. Read
    // its real state, rather than caching a stale "already hidden" result.
    if Equals(journal.GetEntryState(entry), state) { return; }
    journal.ChangeEntryState(PHETowerArrival.AnchorPath(), "gameJournalQuestMapPin", state, JournalNotifyOption.DoNotNotify);
  }
  private func WatchingArrival() -> Bool {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    return q.GetFact(n"phe_tower_reunion_started") > 0 && q.GetFact(n"phe_tower_reunion_arrival_watch") > 0
      && q.GetFact(n"phe_tower_reunion_arrived") == 0 && q.GetFact(n"phe_tower_reunion_scene_done") == 0;
  }
  private func PinResident(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let position = actor.GetWorldPosition();
    if this.m_pin.value != 0ul && Equals(this.m_pinActor, actor.GetEntityID())
      && Vector4.Distance(position, this.m_pinPosition) <= 0.25 { this.SetCampAnchor(false); return; }
    this.ClearPin();
    let data: MappinData;
    data.mappinType = t"Mappins.DefaultStaticMappin";
    data.variant = gamedataMappinVariant.CustomPositionVariant;
    data.active = true;
    data.visibleThroughWalls = true;
    data.debugCaption = "Panam: Tower reunion";
    let mappins = GameInstance.GetMappinSystem(this.GetGameInstance());
    if IsDefined(mappins) { this.m_pin = mappins.RegisterMappin(data, position); }
    if this.m_pin.value != 0ul {
      this.m_pinActor = actor.GetEntityID();
      this.m_pinPosition = position;
      this.SetCampAnchor(false);
      return;
    }
    // A known resident with a failed dynamic pin still gets exact directional
    // guidance, not the obsolete static marker inside the camper.
    this.SetCampAnchor(false);
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    if this.m_lastHint <= 0.0 || now - this.m_lastHint > 30.0 {
      this.m_lastHint = now;
      let delta = position - player.GetWorldPosition();
      let forward = Vector4.Dot(delta, player.GetWorldForward());
      let right = Vector4.Dot(delta, player.GetWorldRight());
      let direction = forward > AbsF(right) ? "ahead" : forward < -AbsF(right) ? "behind you" : right >= 0.0 ? "on your right" : "on your left";
      PHEDeps.Notify(this.GetGameInstance(), "Panam is " + FloatToStringPrec(Vector4.Length(delta), 0) + " m " + direction + ". The camp marker identifies the area.");
    }
  }
  private func ObserveStableResident(actor: ref<ScriptedPuppet>) -> Void {
    let sceneSystem = GameInstance.GetSceneSystem(this.GetGameInstance());
    if !IsDefined(sceneSystem) { this.m_closeTicks = 0; this.m_residentSceneKnown = false; return; }
    let scenes = sceneSystem.GetScriptInterface();
    if !IsDefined(scenes) { this.m_closeTicks = 0; this.m_residentSceneKnown = false; return; }
    let inScene = scenes.IsEntityInScene(actor.GetEntityID());
    let position = actor.GetWorldPosition();
    let orientation = Quaternion.ToEulerAngles(actor.GetWorldOrientation());
    if !this.m_residentSceneKnown || NotEquals(inScene, this.m_residentInScene)
      || NotEquals(this.m_resident, actor.GetEntityID()) || Vector4.Distance(position, this.m_residentPosition) > 0.1
      || AbsF(AngleNormalize180(orientation.Yaw - this.m_residentYaw)) > 2.0 {
      this.m_closeTicks = 0;
      this.m_resident = actor.GetEntityID();
      this.m_residentPosition = position;
      this.m_residentYaw = orientation.Yaw;
    }
    this.m_residentSceneKnown = true;
    this.m_residentInScene = inScene;
    if this.m_closeTicks < 3 { this.m_closeTicks += 1; }
  }
  private func ObserveApproachingResident(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !PHETowerArrival.InCampArea(player, actor) || !PHEPartner.NativeCampReunionReady(this.GetGameInstance()) {
      this.m_closeTicks = 0;
      return;
    }
    this.ObserveStableResident(actor);
  }

  public func KissDestination(actor: ref<ScriptedPuppet>) -> Vector4 {
    return this.KissDestinationFrom(actor.GetWorldPosition(), actor.GetWorldRight(), actor.GetWorldForward(), actor.GetWorldUp());
  }
  private func KissDestinationFrom(position: Vector4, right: Vector4, forward: Vector4, up: Vector4) -> Vector4 {
    return position + right * -0.00537109375 + forward * 0.55078125 + up * 0.00836181641;
  }
  private func ClearBodyBox(game: GameInstance, from: Vector4, to: Vector4, halfWidth: Float) -> Bool {
    let direction = to - from;
    direction.Z = 0.0;
    if Vector4.Length(direction) < 0.001 { return false; }
    let angle = Quaternion.ToEulerAngles(Quaternion.BuildFromDirectionVector(Vector4.Normalize(direction)));
    let dimensions = new Vector4(halfWidth, Vector4.Length(direction) * 0.5 + halfWidth, 0.9, 0.0);
    let center = (from + to) * 0.5;
    center.Z = MinF(from.Z, to.Z) + 1.1;
    let spatial = GameInstance.GetSpatialQueriesSystem(game);
    let trace: TraceResult;
    return IsDefined(spatial) && !spatial.Overlap(dimensions, center, angle, n"Static", trace)
      && !spatial.Overlap(dimensions, center, angle, n"Vehicle", trace);
  }
  public func ConversationSpaceIsClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || !player.IsAttached() || !actor.IsAttached()
      || player.IsDead() || actor.IsDead() || !PHETowerArrival.InCampArea(player, actor) { return false; }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    if Vector4.Distance(playerPosition, actorPosition) > 2.0
      || AbsF(playerPosition.Z - actorPosition.Z) > 0.5 { return false; }
    let game = this.GetGameInstance();
    let navigation = GameInstance.GetAINavigationSystem(game);
    let spatial = GameInstance.GetSpatialQueriesSystem(game);
    if !IsDefined(navigation) || !IsDefined(spatial) { return false; }
    let wall = navigation.FindWallInLineForCharacter(actorPosition, playerPosition, 0.3, player);
    if !IsDefined(wall) || NotEquals(wall.status, worldNavigationRequestStatus.OK) || wall.isHit { return false; }
    // Reassurance has no forced paired placement. Its actual conversational
    // line of sight is independent of the optional kiss's larger body volume.
    actorPosition.Z += 1.5;
    playerPosition.Z += 1.5;
    let trace: TraceResult;
    return !spatial.SyncRaycastByCollisionGroup(actorPosition, playerPosition, n"Static", trace)
      && !spatial.SyncRaycastByCollisionGroup(actorPosition, playerPosition, n"Vehicle", trace);
  }
  public func KissSpaceIsClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    // Geometric evidence remains independent of dialogue state: the exact
    // resident is already in our queued reunion when the kiss option is shown.
    if !IsDefined(player) || !IsDefined(actor) || !PHETowerArrival.InCampArea(player, actor)
      || !actor.IsAttached() || player.IsDead() || actor.IsDead() { return false; }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    if Vector4.Distance(playerPosition, actorPosition) > PHETowerArrival.Radius()
      || AbsF(playerPosition.Z - actorPosition.Z) > 0.5 { return false; }
    return this.KissPoseIsClear(player, playerPosition, actorPosition, this.KissDestination(actor));
  }

  // Estimate where the native short walk towards V would stop. This preview
  // only authorizes the walk. The kiss still checks the actual final pose.
  public func KissStepIsClear(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let origin = actor.GetWorldPosition();
    let playerPosition = player.GetWorldPosition();
    let delta = playerPosition - origin;
    delta.Z = 0.0;
    let distance = Vector4.Length(delta);
    let stop = PHETowerArrival.KissStepDistance();
    if distance < stop + 0.35 || AbsF(playerPosition.Z - origin.Z) > 0.25 { return false; }
    let forward = Vector4.Normalize(delta);
    let right = new Vector4(forward.Y, -forward.X, 0.0, 0.0);
    let point = origin + forward * (distance - stop);
    let game = this.GetGameInstance();
    let navigation = GameInstance.GetAINavigationSystem(game);
    let spatial = GameInstance.GetSpatialQueriesSystem(game);
    if !IsDefined(navigation) || !IsDefined(spatial) { return false; }
    let nav = navigation.FindPointInSphereForCharacter(point, 0.2, actor);
    if !Equals(nav.status, worldNavigationRequestStatus.OK) || Vector4.Distance(nav.point, point) > 0.15 { return false; }
    let support = this.KissStepSupport(spatial, point);
    if !TraceResult.IsValid(support) { return false; }
    point.Z = support.position.Z;
    if AbsF(point.Z - origin.Z) > 0.12 || !PHETowerArrival.ApproachLegIsClear(game, origin, point) { return false; }
    let wall = navigation.FindWallInLineForCharacter(origin, point, 0.25, actor);
    if !IsDefined(wall) || NotEquals(wall.status, worldNavigationRequestStatus.OK) || wall.isHit { return false; }
    return this.KissPoseIsClear(player, playerPosition, point,
      this.KissDestinationFrom(point, right, forward, new Vector4(0.0, 0.0, 1.0, 0.0)));
  }

  private func KissStepSupport(spatial: ref<SpatialQueriesSystem>, point: Vector4) -> TraceResult {
    let top = point;
    let bottom = point;
    top.Z += 0.25;
    bottom.Z -= 0.25;
    let terrain: TraceResult;
    let solid: TraceResult;
    let hasTerrain = spatial.SyncRaycastByCollisionGroup(top, bottom, n"Terrain", terrain) && TraceResult.IsValid(terrain);
    let hasSolid = spatial.SyncRaycastByCollisionGroup(top, bottom, n"Static", solid) && TraceResult.IsValid(solid);
    if hasSolid && (!hasTerrain || solid.position.Z > terrain.position.Z) {
      return solid;
    }
    if hasTerrain { return terrain; }
    let missing: TraceResult;
    return missing;
  }

  private func KissPoseIsClear(player: ref<PlayerPuppet>, playerPosition: Vector4, actorPosition: Vector4, target: Vector4) -> Bool {
    let game = this.GetGameInstance();
    let navigation = GameInstance.GetAINavigationSystem(game);
    if !IsDefined(navigation) || !navigation.IsPointOnNavmesh(player, target, 0.1) { return false; }
    let ground = navigation.FindPointInSphereForCharacter(target, 0.2, player);
    // V's authored paired origin is 8.362 mm above Panam's feet. Keep the
    // target's strict ground bound without rejecting that native offset, and
    // never let a tilted actor increase the allowance beyond the authored rise.
    let actorFloorOffset = MinF(AbsF(target.Z - actorPosition.Z), 0.00836181641);
    if !Equals(ground.status, worldNavigationRequestStatus.OK) || Vector4.Distance(ground.point, target) > 0.15
      || AbsF(ground.point.Z - target.Z) > 0.1 || AbsF(ground.point.Z - actorPosition.Z) > 0.1 + actorFloorOffset { return false; }
    // The zero-length transition is already covered by the paired body box.
    if Vector4.Distance(playerPosition, target) > 0.05 {
      let wall = navigation.FindWallInLineForCharacter(playerPosition, target, 0.3, player);
      if !IsDefined(wall) || NotEquals(wall.status, worldNavigationRequestStatus.OK) || wall.isHit { return false; }
      if !this.ClearBodyBox(game, playerPosition, target, 0.45) { return false; }
    }
    return this.ClearBodyBox(game, actorPosition, target, 0.55);
  }
  private func SetKissClear(value: Int32) -> Void {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    if q.GetFact(n"phe_tower_kiss_space_clear") != value { q.SetFact(n"phe_tower_kiss_space_clear", value); }
  }
  private func ResetKissGate() -> Void {
    this.m_kissGateState = 0;
    this.m_kissActor = new EntityID();
    this.m_kissEntryBefore = 0;
    this.m_kissClear = 0;
    this.m_kissRestoreCheck = false;
    this.SetKissClear(0);
  }
  private func ArmKissGate(actor: ref<ScriptedPuppet>) -> Void {
    this.m_kissActor = actor.GetEntityID();
    this.m_kissEntryBefore = GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(n"phe_tower_scene_entered_count");
    this.m_kissGateState = 1;
    this.m_kissClear = 0;
    this.m_kissRestoreCheck = false;
    this.SetKissClear(0);
  }
  private func UpdateKissSpace(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    let q = GameInstance.GetQuestsSystem(game);
    let pending = q.GetFact(n"phe_tower_reunion_started") > 0 && q.GetFact(n"phe_tower_reunion_scene_done") == 0
      && (q.GetFact(n"phe_tower_reunion_arrival_watch") > 0 || q.GetFact(n"phe_tower_reunion_arrived") > 0);
    if !pending || !PHEConfig.Get(game).towerArrival { this.ResetKissGate(); return; }
    if this.m_kissGateState == 0 { this.SetKissClear(0); return; }
    if q.GetFact(n"phe_tower_reunion_arrived") == 0 || q.GetFact(n"phe_tower_native_actor_handoff") == 0 {
      this.ResetKissGate(); return;
    }
    let actor = PHEPartner.NativeCampPanam(game);
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() { this.SetKissClear(0); return; }
    if NotEquals(actor.GetEntityID(), this.m_kissActor) || player.IsDead() || actor.IsDead() {
      this.ResetKissGate(); return;
    }
    let entered = q.GetFact(n"phe_tower_scene_entered_count");
    // The receipt follows our acquisition section. Do not reuse clearance
    // from before a queued actor moved or turned; physical staging below must
    // finish before the current paired space can authorize the kiss.
    if this.m_kissGateState == 1 && entered == this.m_kissEntryBefore { this.SetKissClear(0); return; }
    if entered != this.m_kissEntryBefore + 1 { this.ResetKissGate(); return; }
    // The scene phase clears this own lock on native INT and restores it on
    // RET. A resident reused by a foreign scene during suspension cannot
    // authorize our choice merely by still reporting IsEntityInScene.
    if q.GetFact(n"phe_epilogue_active") == 0 { this.SetKissClear(0); return; }
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    if !IsDefined(scenes) || !scenes.IsEntityInScene(actor.GetEntityID()) { this.SetKissClear(0); return; }
    // Entering the graph alone does not prove physical arrival. The acquired
    // scene must first finish its native walk and acknowledge stable clearance.
    if this.m_kissGateState == 1 && !PHETowerStaging.Get(game).Completed(actor) { this.SetKissClear(0); return; }
    if this.m_kissGateState == 1 {
      this.m_kissClear = 0;
      if this.KissSpaceIsClear(player, actor) { this.m_kissClear = 1; }
      this.m_kissGateState = 2;
      this.m_kissRestoreCheck = false;
    }
    if this.m_kissRestoreCheck {
      // A restored world can have different obstacles or a restored anchor.
      // Revalidate a saved true result once, only after the same live scene
      // proves its provenance. A false choice is never promoted after entry.
      if !this.KissSpaceIsClear(player, actor) { this.m_kissClear = 0; }
      this.m_kissRestoreCheck = false;
    }
    // Animation can change the actor pose and V's framing. Keep the choice
    // stable for this same actor/entry only, including native interrupt/return.
    this.SetKissClear(this.m_kissClear);
  }

  public func Check(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    // This must run after arrival as well, until the existing scene completes.
    PHETowerStaging.Get(game).Check(player);
    this.UpdateKissSpace(player);
    if !IsDefined(player) {
      this.m_closeTicks = 0;
      this.ClearPin();
      this.SetCampAnchor(this.WatchingArrival());
      return;
    }
    PHEPartner.PreservePendingTowerHandoff(game);
    if !PHEConfig.Get(game).towerArrival {
      this.m_closeTicks = 0;
      this.m_closeApproachHinted = false;
      this.ClearPin();
      this.SetCampAnchor(this.WatchingArrival());
      return;
    }
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    if quests.GetFact(n"phe_tower_reunion_started") <= 0 || quests.GetFact(n"phe_tower_reunion_arrival_watch") <= 0 || quests.GetFact(n"phe_tower_reunion_arrived") > 0
      || quests.GetFact(n"phe_tower_reunion_scene_done") > 0 {
      this.m_closeTicks = 0;
      this.m_closeApproachHinted = false;
      this.ClearPin();
      this.SetCampAnchor(false);
      return;
    }
    let resident = PHEPartner.NativeCampPanam(game);
    if !IsDefined(resident)
      || Vector4.Distance(resident.GetWorldPosition(), PHETowerArrival.MarkerPosition()) > PHETowerArrival.CampAreaRadius() {
      this.m_closeTicks = 0;
      this.ClearPin();
      this.SetCampAnchor(true);
      return;
    }
    this.PinResident(player, resident);
    let playerPosition = player.GetWorldPosition();
    let residentPosition = resident.GetWorldPosition();
    let distance: Float = Vector4.Distance(playerPosition, residentPosition);
    // Observe the resident while V approaches. Pose history is not permission
    // to start: every gameplay and native-owner guard below still runs at the
    // actual arrival, and the paired animation keeps its separate close gate.
    this.ObserveApproachingResident(player, resident);
    if distance > PHETowerArrival.ArrivalRadius() {
      let distantSceneSystem = GameInstance.GetSceneSystem(game);
      if !IsDefined(distantSceneSystem) { this.m_closeTicks = 0; return; }
      let distantScenes = distantSceneSystem.GetScriptInterface();
      if !IsDefined(distantScenes) || distantScenes.IsEntityInScene(resident.GetEntityID()) { this.m_closeTicks = 0; }
      return;
    }
    if !PHETowerArrival.NativeSceneAdmissionIsClear(game, player, resident) {
      this.m_closeTicks = 0;
      let hintSceneSystem = GameInstance.GetSceneSystem(game);
      if !IsDefined(hintSceneSystem) { return; }
      let scenes = hintSceneSystem.GetScriptInterface();
      if IsDefined(scenes) && scenes.IsEntityInScene(resident.GetEntityID())
        && distance > PHETowerArrival.CloseArrivalRadius() && !this.m_closeApproachHinted {
        this.m_closeApproachHinted = true;
        PHEDeps.Notify(game, "Come closer to Panam to begin your reunion. Her camp activity keeps her here.");
      }
      return;
    }
    if !PHETowerStaging.Get(game).CanArm(player) { this.m_closeTicks = 0; return; }
    let board = player.GetPlayerStateMachineBlackboard();
    if !PHETowerArrival.InCampArea(player, resident) || player.IsDead() || !IsDefined(board)
      || PHEActivities.Get(game).ReservesNativeActor()
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat)
      || IsDefined(GetMountedVehicle(player))
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player)
      || StrLen(PHECompanion.Get(game).QuietReason(player, 0, new EntityID(), resident.GetEntityID())) > 0 {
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
    if this.m_closeTicks < 3 { return; }
    this.m_closeTicks = 0;
    this.ClearPin();
    this.SetCampAnchor(false);
    PHETowerStaging.Get(game).Arm(player, resident);
    this.ArmKissGate(resident);
    quests.SetFact(n"phe_tower_native_actor_handoff", 1);
    quests.SetFact(n"phe_tower_reunion_arrived", 1);
    PHELog.Info(game, "quest", "Tower camp arrival: V is " + FloatToStringPrec(distance, 1) + " m from the exact native resident with a clear native approach path; its ID, pose and heading stayed stable for three checks; phe_tower_reunion_arrived=1.");
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_kissRestoreCheck = this.m_kissGateState == 2 && this.m_kissClear > 0;
    this.m_closeTicks = 0;
    this.m_closeApproachHinted = false;
    this.m_resident = new EntityID();
    this.m_residentSceneKnown = false;
    this.m_pin = new NewMappinID(0ul);
    this.m_pinActor = new EntityID();
    this.UpdateKissSpace(null);
  }
  private func OnDetach() -> Void { this.ClearPin(); this.SetCampAnchor(this.WatchingArrival()); this.UpdateKissSpace(null); }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    this.m_closeTicks = 0;
    this.ClearPin();
    this.SetCampAnchor(this.WatchingArrival());
    this.UpdateKissSpace(null);
  }
}
