module PanamHappyEnding

// The native follower role supplies squad attitudes, threat tracking and combat.
// Resolve its reference as well as its transient target when restoring a save.
public class PHEFollowerRole extends AIFollowerRole {
  public func Initialize(player: ref<PlayerPuppet>) -> Void {
    let names: array<CName>;
    this.followerRef = CreateEntityReference("#player", names);
    this.SetFollowTarget(player);
  }
}

// Owns only the tagged actor it created. Quest/camp Panams are never adopted.
public class PHEStandaloneCompanion extends ScriptableSystem {
  private let m_id: EntityID;
  private let m_actor: wref<ScriptedPuppet>;
  private let m_readyAt: Float;
  private let m_nextSpawn: Float;
  private let m_nextVehicle: Float;
  private let m_follow: ref<AIFollowTargetCommand>;
  private let m_hold: ref<AIHoldPositionCommand>;
  private let m_mount: ref<AICommand>;
  private let m_roleMode: Int32;
  private let m_borrowed: Bool;
  private let m_borrowOwner: CName;
  private let m_borrowActor: wref<ScriptedPuppet>;
  private let m_epoch: Int32;
  private let m_lastState: String;
  private let m_menuAction: Int32;
  private let m_yielded: Bool;

  public static func Get(game: GameInstance) -> ref<PHEStandaloneCompanion> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEStandaloneCompanion") as PHEStandaloneCompanion;
  }
  public func UsesStandalone() -> Bool { return !PHEDeps.HasNightCityAllies(); }
  public func Enabled() -> Bool { return this.UsesStandalone() && PHEConfig.Get(this.GetGameInstance()).standaloneCompanion; }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  public func Mode() -> Int32 { return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(n"phe_companion_mode"); }
  private func SetMode(mode: Int32) -> Void { GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(n"phe_companion_mode", mode); }
  private func InScene(actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(actor) && GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(actor.GetEntityID());
  }
  private func ScenePending() -> Bool {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    return q.GetFact(n"phe_affection_request") > 0 || q.GetFact(n"phe_affection_running") > 0
      || q.GetFact(n"phe_affection_return") > 0 || q.GetFact(n"phe_presentation_request") > 0
      || q.GetFact(n"phe_presentation_running") > 0;
  }
  private func State(text: String) -> Void {
    if NotEquals(text, this.m_lastState) {
      this.m_lastState = text;
      PHELog.Info(this.GetGameInstance(), "companion actor", text);
    }
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_epoch += 1;
    this.m_actor = null;
    this.m_follow = null;
    this.m_hold = null;
    this.m_mount = null;
    this.m_roleMode = 0;
    this.m_borrowed = false;
    this.m_borrowActor = null;
    this.m_yielded = false;
    this.m_readyAt = 0.0;
  }
  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.m_readyAt = this.Now() + 8.0; }
  }
  public func Actor() -> ref<ScriptedPuppet> {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return null; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) != 1 { return null; }
    this.m_id = ids[0];
    let actor = entities.GetEntity(this.m_id) as ScriptedPuppet;
    if !IsDefined(actor) || actor.GetRecordID() != t"Character.Panam" { return null; }
    this.m_actor = actor;
    return actor;
  }
  public func Owns(id: EntityID) -> Bool {
    let actor = this.Actor();
    return IsDefined(actor) && Equals(actor.GetEntityID(), id);
  }
  public func CanBorrow(id: EntityID, opt owner: CName) -> Bool {
    let actor = this.Actor();
    let reservation: EntityID;
    if Equals(owner, n"presentation") && PHEPartnerPresentation.Get(this.GetGameInstance()).OwnsReservation(id) { reservation = id; }
    return this.Enabled() && this.Free(GetPlayer(this.GetGameInstance()), reservation) && !this.StoryPending()
      && !this.m_borrowed && !this.m_yielded && this.Mode() != 3 && this.Owns(id)
      && !this.InScene(actor) && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor)
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor);
  }
  public func TakeMenuAction() -> Int32 {
    let action = this.m_menuAction;
    this.m_menuAction = 0;
    return action;
  }
  public func QueueAffection(kind: Int32) -> Void {
    if kind >= 1 && kind <= 4 && this.m_menuAction == 0 { this.m_menuAction = kind; }
  }
  public func Spawned() -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    return ArraySize(ids) > 0;
  }
  public func Find(out state: String) -> ref<ScriptedPuppet> {
    if !this.Enabled() { state = "companion control switched off"; return null; }
    let actor = this.Actor();
    if !IsDefined(actor) { state = this.Spawned() ? "resolving her companion actor" : "not travelling with V"; return null; }
    if actor.IsDead() || ScriptedPuppet.IsDefeated(actor) { state = "down"; return null; }
    if this.Mode() == 3 { state = "leaving"; return null; }
    state = this.Mode() == 2 ? "waiting nearby" : "travelling with V";
    return actor;
  }
  public func Call() -> Bool {
    if !this.Enabled() || !PHEPartner.IsPartner(this.GetGameInstance()) { return false; }
    this.SetMode(1);
    this.m_nextSpawn = 0.0;
    this.m_roleMode = 0;
    this.State("Panam will join V when the area is ready and gameplay is free.");
    return true;
  }
  public func WaitHere() -> Bool {
    let actor = this.Actor();
    if !this.Enabled() || !IsDefined(actor) || !this.CanBorrow(actor.GetEntityID()) || this.ScenePending() { return false; }
    this.SetMode(2);
    this.ApplyRole();
    return true;
  }
  public func Dismiss() -> Bool {
    if !this.Enabled() { return false; }
    this.SetMode(3);
    if this.m_borrowed || this.ScenePending() {
      PHEAffection.Get(this.GetGameInstance()).DebugAbort();
      PHEPartnerPresentation.Get(this.GetGameInstance()).DebugAbort();
      this.State("Panam will leave after her current scene releases her.");
    }
    return true;
  }
  public func Status() -> String {
    let state: String;
    let actor = this.Find(state);
    return state + "; mode " + IntToString(this.Mode()) + "; entity " + EntityID.ToDebugString(this.m_id)
      + "; borrowed " + (this.m_borrowed ? "yes" : "no");
  }
  public func Borrow(id: EntityID, owner: CName) -> Bool {
    let actor = this.Actor();
    if !IsDefined(actor) || !this.CanBorrow(id, owner)
      || this.Mode() == 3 || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || (NotEquals(owner, n"affection") && NotEquals(owner, n"presentation")) { return false; }
    this.StopCommands(actor);
    AIHumanComponent.SetCurrentRole(actor, new AINoRole());
    this.m_roleMode = 0;
    this.m_borrowed = true;
    this.m_borrowOwner = owner;
    this.m_borrowActor = actor;
    return true;
  }
  public func Release(id: EntityID, owner: CName) -> Bool {
    let actor = this.Actor();
    let original: ref<ScriptedPuppet> = this.m_borrowActor;
    if !this.m_borrowed || NotEquals(owner, this.m_borrowOwner) || !IsDefined(actor)
      || NotEquals(actor, original) || NotEquals(id, this.m_id) || this.InScene(actor) { return false; }
    this.m_borrowed = false;
    this.m_borrowActor = null;
    this.ApplyRole();
    return true;
  }
  public func Recover() -> Void {
    if this.ScenePending() { return; }
    let actor = this.Actor();
    if !IsDefined(actor) || this.InScene(actor) { return; }
    this.m_borrowed = false;
    this.m_roleMode = 0;
    this.ApplyRole();
  }
  // Losing an actor is a failed lease, never a successful same-actor return.
  public func AbandonLostLease(id: EntityID, owner: CName) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !this.m_borrowed || NotEquals(id, this.m_id) || NotEquals(owner, this.m_borrowOwner)
      || !entities.IsReady() || entities.IsManaged(id)
      || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(id) { return false; }
    this.m_borrowed = false;
    this.m_borrowActor = null;
    this.m_roleMode = 0;
    this.State("The original scene actor is no longer managed. Released its failed lease without replacing it.");
    return true;
  }
  private func MountBusy(actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(actor) || !IsDefined(this.m_mount) { return false; }
    let state = actor.GetAIControllerComponent().GetCommandState(this.m_mount);
    return Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing);
  }
  private func StopCommands(actor: ref<ScriptedPuppet>) -> Void {
    let ai = actor.GetAIControllerComponent();
    if IsDefined(this.m_follow) { ai.CancelCommand(this.m_follow); }
    if IsDefined(this.m_hold) { ai.CancelCommand(this.m_hold); }
    if IsDefined(this.m_mount) { ai.CancelCommand(this.m_mount); }
    this.m_follow = null;
    this.m_hold = null;
    this.m_mount = null;
    ai.ReleaseReservedSeat();
  }
  private func ApplyRole() -> Void {
    let actor = this.Actor();
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(actor) || !IsDefined(player) || this.m_borrowed || this.InScene(actor) || this.ScenePending()
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) { return; }
    let roleState = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(roleState) || roleState.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 { return; }
    let mode = this.Mode();
    if this.m_yielded { return; }
    if this.m_roleMode == mode {
      let command: ref<AICommand> = mode == 1 ? this.m_follow : this.m_hold;
      if IsDefined(command) {
        let state = actor.GetAIControllerComponent().GetCommandState(command);
        if Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing) { return; }
      }
      let board = player.GetPlayerStateMachineBlackboard();
      if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat)
        || this.MountBusy(actor) || IsDefined(GetMountedVehicle(actor)) { return; }
    }
    this.StopCommands(actor);
    if mode == 1 {
      let role = new PHEFollowerRole();
      role.Initialize(player);
      AIHumanComponent.SetCurrentRole(actor, role);
      let follow = new AIFollowTargetCommand();
      follow.target = player;
      follow.desiredDistance = 2.0;
      follow.tolerance = 0.8;
      follow.stopWhenDestinationReached = false;
      follow.movementType = moveMovementType.Walk;
      follow.matchSpeed = true;
      // Native catch-up uses the follower graph's distant threshold and a
      // navmesh point behind V, outside our scene leases and return path.
      follow.teleport = true;
      follow.ignoreInCombat = true;
      follow.removeAfterCombat = false;
      if actor.GetAIControllerComponent().SendCommand(follow) { this.m_follow = follow; }
    } else {
      AIHumanComponent.SetCurrentRole(actor, new AINoRole());
      let hold = new AIHoldPositionCommand();
      hold.duration = -1.0;
      hold.ignoreInCombat = true;
      hold.removeAfterCombat = false;
      if actor.GetAIControllerComponent().SendCommand(hold) { this.m_hold = hold; }
    }
    this.m_roleMode = mode;
    this.State(mode == 1 ? "Panam is following V under native companion control." : "Panam is waiting here.");
  }
  private func Free(player: ref<PlayerPuppet>, opt reservation: EntityID) -> Bool {
    if !IsDefined(player) || player.IsDead() || IsDefined(GetMountedVehicle(player)) { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    return IsDefined(board) && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat)
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player, 0, reservation)) == 0
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(player);
  }
  private func ArrivalPoint(player: ref<PlayerPuppet>, out result: Vector4) -> Bool {
    let position = player.GetWorldPosition();
    let forward = player.GetWorldForward();
    forward.Z = 0.0;
    forward = Vector4.Normalize(forward);
    let right = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    let offsets: array<Vector4> = [forward * 3.0, forward * -3.0, right * 3.0,
      right * -3.0, forward * 2.0 + right * 2.0];
    let navigation = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    for offset in offsets {
      let point = navigation.FindPointInSphereForCharacter(position + offset, 1.0, player);
      if Equals(point.status, worldNavigationRequestStatus.OK) && AbsF(point.point.Z - position.Z) <= 1.0 {
        let wall = navigation.FindWallInLineForCharacter(position, point.point, 0.3, player);
        if IsDefined(wall) && Equals(wall.status, worldNavigationRequestStatus.OK) && !wall.isHit {
          result = point.point;
          return true;
        }
      }
    }
    return false;
  }
  private func Spawn(player: ref<PlayerPuppet>) -> Void {
    if !this.Free(player) || this.ScenePending() || this.m_borrowed { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) > 0 { return; }
    // A native/foreign Panam already at this location keeps her own activity.
    let others = PHEDeps.NearbyPanams(this.GetGameInstance(), player, 20.0);
    if ArraySize(others) > 0 { this.State("Panam is already nearby in another activity; companion arrival is deferred."); return; }
    let position: Vector4;
    if !this.ArrivalPoint(player, position) { this.State("Waiting for clear walkable ground for Panam."); return; }
    let spec = new DynamicEntitySpec();
    spec.recordID = t"Character.Panam";
    spec.position = position;
    spec.orientation = player.GetWorldOrientation();
    spec.persistState = true;
    spec.persistSpawn = true;
    spec.alwaysSpawned = true;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"phe_owned_companion");
    this.m_id = entities.CreateEntity(spec);
    this.m_roleMode = 0;
    this.State("Requested one persistent Panam companion actor; waiting for native spawn resolution.");
  }
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return; }
    let playerState = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(playerState) || playerState.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 { return; }
    if this.m_readyAt <= 0.0 { this.m_readyAt = this.Now() + 8.0; }
    if this.Now() < this.m_readyAt { return; }
    if !this.Enabled() {
      this.DeleteOwnedWhenFree();
      return;
    }
    if this.Mode() == 0 && PHEPartner.IsPartner(this.GetGameInstance()) && !this.StoryPending() { this.SetMode(1); }
    let actor = this.Actor();
    if this.Mode() == 3 {
      if this.m_borrowed || this.ScenePending() || this.InScene(actor) { return; }
      this.DeleteOwnedWhenFree();
      this.m_actor = null;
      this.m_roleMode = 0;
      return;
    }
    if this.Mode() != 1 && this.Mode() != 2 { return; }
    if !PHEPartner.IsPartner(this.GetGameInstance()) || this.m_borrowed || this.ScenePending() { return; }
    if !IsDefined(actor) {
      if this.Mode() == 1 && !this.Spawned() && !this.StoryPending() && this.Now() >= this.m_nextSpawn {
        this.m_nextSpawn = this.Now() + 5.0;
        this.Spawn(player);
      }
      return;
    }
    actor.EnableInteraction(n"GenericTalk", false);
    actor.EnableInteraction(n"ReturnTalk", false);
    if this.YieldToActivity(player, actor) { return; }
    this.ApplyRole();
    this.TickVehicle(player, actor);
  }
  private func DeleteOwnedWhenFree() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) != 1 || this.m_borrowed || this.ScenePending() { return; }
    if GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(ids[0]) { return; }
    let actor = entities.GetEntity(ids[0]) as ScriptedPuppet;
    if IsDefined(actor) {
      if this.InScene(actor) || this.MountBusy(actor) { return; }
      let mounted = GetMountedVehicle(actor);
      if IsDefined(mounted) {
        if AbsF(mounted.GetCurrentSpeed()) > 0.5 { return; }
        this.StopCommands(actor);
        AIHumanComponent.SetCurrentRole(actor, new AINoRole());
        this.RequestLeave(actor, mounted);
        return;
      }
      if GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) { return; }
      this.StopCommands(actor);
    }
    entities.DeleteEntity(ids[0]);
  }
  private func RequestLeave(actor: ref<ScriptedPuppet>, mounted: ref<VehicleObject>) -> Void {
    if AbsF(mounted.GetCurrentSpeed()) > 0.5 { return; }
    let info = GameInstance.GetMountingFacility(this.GetGameInstance()).GetMountingInfoSingleWithObjects(actor);
    if NotEquals(info.parentId, mounted.GetEntityID()) || !IsNameValid(info.slotId.id) { return; }
    let data = new MountEventData();
    data.mountParentEntityId = info.parentId;
    data.slotName = info.slotId.id;
    data.isInstant = false;
    data.ignoreHLS = false;
    let leave = new AIUnmountCommand();
    leave.mountData = data;
    if actor.GetAIControllerComponent().SendCommand(leave) { this.m_mount = leave; }
  }
  private func StoryPending() -> Bool {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    return q.GetFact(n"phe_epilogue_active") > 0 || (q.GetFact(n"phe_tower_reunion_arrival_watch") > 0
      && q.GetFact(n"phe_tower_reunion_scene_done") == 0);
  }
  private func YieldToActivity(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let board = player.GetPlayerStateMachineBlackboard();
    let busy = this.StoryPending() || !IsDefined(board)
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) > 2
      || (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 2
        && GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(player.GetEntityID()))
      || StrLen(PHECompanion.Get(this.GetGameInstance()).ExternalActivityReason()) > 0;
    let others = PHEDeps.NearbyPanams(this.GetGameInstance(), player, 25.0);
    for other in others {
      if NotEquals(other.GetEntityID(), actor.GetEntityID()) { busy = true; }
    }
    if busy {
      if !this.m_yielded && !this.InScene(actor) && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor) {
        this.StopCommands(actor);
        AIHumanComponent.SetCurrentRole(actor, new AINoRole());
        let hold = new AIHoldPositionCommand();
        hold.duration = -1.0;
        if actor.GetAIControllerComponent().SendCommand(hold) { this.m_hold = hold; }
        this.m_yielded = true;
        this.State("Companion movement yields to Panam's existing activity or a native scene.");
      }
      return true;
    }
    if this.m_yielded { this.m_yielded = false; this.m_roleMode = 0; }
    return false;
  }
  private func TickVehicle(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if this.Mode() != 1 || this.m_borrowed || this.InScene(actor) || this.Now() < this.m_nextVehicle { return; }
    this.m_nextVehicle = this.Now() + 2.0;
    let vehicle = GetMountedVehicle(player);
    let mounted = GetMountedVehicle(actor);
    if IsDefined(vehicle) && IsDefined(mounted) && Equals(vehicle.GetEntityID(), mounted.GetEntityID()) { return; }
    if IsDefined(this.m_mount) {
      let state = actor.GetAIControllerComponent().GetCommandState(this.m_mount);
      if Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing) { return; }
      this.m_mount = null;
    }
    if !IsDefined(vehicle) && IsDefined(mounted) {
      this.RequestLeave(actor, mounted);
      return;
    }
    if !IsDefined(vehicle) || IsDefined(mounted) || AbsF(vehicle.GetCurrentSpeed()) > 0.5
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 25.0 { return; }
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) > 2 { return; }
    let seats: array<CName> = [n"seat_front_right", n"seat_back_left", n"seat_back_right"];
    for seat in seats {
      if VehicleComponent.IsSlotAvailable(this.GetGameInstance(), vehicle, seat) {
        let reserved = vehicle.GetAIComponent().TryReserveSeatOrFirstAvailable(actor.GetEntityID(), seat);
        if NotEquals(reserved, seat) {
          vehicle.GetAIComponent().ReleaseSeatReservedBy(actor.GetEntityID());
        } else {
        actor.GetAIControllerComponent().OnSeatReserved(vehicle.GetEntityID());
        let data = new MountEventData();
        data.mountParentEntityId = vehicle.GetEntityID();
        data.slotName = seat;
        data.isInstant = false;
        data.ignoreHLS = false;
        let mount = new AIMountCommand();
        mount.mountData = data;
        if actor.GetAIControllerComponent().SendCommand(mount) { this.m_mount = mount; }
        else { actor.GetAIControllerComponent().ReleaseReservedSeat(); }
        return;
        }
      }
    }
  }
}
