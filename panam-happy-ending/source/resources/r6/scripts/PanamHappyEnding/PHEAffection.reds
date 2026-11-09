module PanamHappyEnding

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Persistence.*

// Affection uses synchronized native pairs in one immutable scene-local frame. The scene places
// both actors; script teleports never compete with scene ownership. Navigation is checked against
// the exact same native offsets before the go signal. The companion is swapped behind the fade
// and returned only after the scene has relinquished its actors.
public class PHEAffectionCallback extends DelayCallback {
  public let system: wref<PHEAffection>;
  public let generation: Int32;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.Step(this.generation);
    }
  }
}

public class PHEAffection extends ScriptableSystem {
  private let m_generation: Int32;
  private let m_phase: Int32;
  private let m_kind: Int32;
  private let m_startedAt: Float;
  private let m_phaseAt: Float;
  private let m_doneBefore: Int32;
  private let m_appearance: CName;
  private let m_homePosition: Vector4;
  private let m_homeOrientation: Quaternion;
  private let m_scenePanam: wref<ScriptedPuppet>;
  private let m_lastPosition: Vector4;
  private let m_lastOrientation: Quaternion;
  private let m_lastFramingLog: Float;
  private let m_closestCamera: Float;
  private let m_otherPanams: array<EntityID>;
  private let m_restoreCheck: Bool;
  private let m_returnCheckAt: Float;
  private let m_companionTaken: Bool;
  private let m_target: Vector4;
  private let m_vStart: Vector4;
  private let m_vStartFacing: EulerAngles;
  private let m_originForward: Vector4;
  private let m_returnPending: Bool;
  private let m_returnPendingSince: Float;
  private let m_overdueClearAt: Float;
  private let m_restoreUntil: Float;
  private let m_keptAway: Int32;
  private let m_afterAffectionPending: Bool;
  private let m_returnRetryAt: Float;
  private let m_returnAttempts: Int32;
  private let m_restorePlayer: Bool;
  private let m_allowReturnSpawn: Bool;
  private let m_warmAttempted: Bool;
  private let m_warmStarted: Bool;
  private let m_warmPaused: Bool;
  private let m_warmEntityID: EntityID;
  private let m_warmHandle: ref<IScriptable>;
  private let m_homeHolding: Bool;

  public final static func Get(game: GameInstance) -> ref<PHEAffection> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEAffection") as PHEAffection;
  }

  // Phases of one moment.
  public static func Idle() -> Int32 { return 0; }
  public static func WaitingForScene() -> Int32 { return 1; }
  public static func Playing() -> Int32 { return 2; }

  public static func KindName(kind: Int32) -> String {
    switch kind {
      case 1: return "kiss";
      case 2: return "hug";
      case 3: return "greeting";
      case 4: return "hand-holding";
      default: return "nothing";
    }
  }

  // The same generated offsets are used by the scene resource and its navigation check.
  public static func Distance(kind: Int32) -> Float {
    let offset: Vector4 = PHEAffectionLayout.Offset(kind);
    return Vector4.Length(offset);
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Fact(name: CName) -> Int32 {
    return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name);
  }

  private func SetFactValue(name: CName, value: Int32) -> Void {
    GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value);
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "affection", text);
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_warmAttempted = false;
    this.m_warmStarted = false;
    this.m_warmPaused = false;
    this.m_warmHandle = null;
    this.m_allowReturnSpawn = false;
    this.m_returnRetryAt = 0.0;
    this.m_returnAttempts = 0;
    this.m_afterAffectionPending = false;
    // A save made during a moment must not keep the scene waiting or the companion missing.
    this.m_generation += 1;
    this.m_phase = PHEAffection.Idle();
    this.m_overdueClearAt = 0.0;
    // phe_affection_return stays set from the moment the companion is despawned until she has been
    // spawned again, so a save made in between (also just after the scene ended) brings her back.
    if this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 || this.Fact(n"phe_affection_return") > 0 {
      this.SetFactValue(n"phe_affection_abort", 1);
      this.SetFactValue(n"phe_affection_request", 0);
      this.SetFactValue(n"phe_affection_go", 0);
      // The companion was despawned when the save was made. Tick puts her back once V exists, and
      // gives Night City Allies up to ten seconds to restore her squad place first.
      this.m_restoreCheck = true;
      this.m_restoreUntil = 0.0;
    }
  }

  // Called every second by the companion tick: after a load during a moment, the companion is put
  // back next to V if Night City Allies still has her despawned, and a return is confirmed.
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) {
      return;
    }
    this.PauseWarmReturn();
    if this.m_warmStarted && this.m_phase == PHEAffection.Idle() && !this.m_returnPending
      && this.m_returnRetryAt <= 0.0 && this.m_returnCheckAt <= 0.0 {
      this.ReleaseWarmReturn();
    }
    if this.m_returnRetryAt > 0.0 && this.Now() >= this.m_returnRetryAt {
      this.m_returnRetryAt = 0.0;
      this.ReturnCompanion();
    }
    // Let the quest cut its actor and restore gameplay before restoring V or spawning a companion.
    // After 30 seconds she comes back anyway, so another scene that holds V or the old actor can
    // never keep her away or lock the moments for the session.
    let overdue: Bool = this.m_returnPending && this.Now() - this.m_returnPendingSince > 30.0;
    if overdue {
      PHELog.Warn(this.GetGameInstance(), "affection", "the scene still held its actors after 30 s, so Panam is brought back anyway.");
      // The phase gets the abort and runs its own cleanup. Only if it still reports running 15 s
      // later are its facts cleared from here, so a stuck phase cannot refuse every later moment.
      this.SetFactValue(n"phe_affection_abort", 1);
      this.m_overdueClearAt = this.Now() + 15.0;
    }
    if this.m_overdueClearAt > 0.0 && this.Now() >= this.m_overdueClearAt {
      this.m_overdueClearAt = 0.0;
      if this.Fact(n"phe_affection_running") > 0 {
        PHELog.Warn(this.GetGameInstance(), "affection", "the quest phase did not clean up after its abort, so its facts are reset from the script.");
        this.SetFactValue(n"phe_affection_running", 0);
        this.SetFactValue(n"phe_affection_request", 0);
        this.SetFactValue(n"phe_affection_go", 0);
        this.SetFactValue(n"phe_affection_abort", 0);
      }
    }
    // V is never moved while a dialogue scene holds him, so no return breaks another scene.
    if this.m_restorePlayer && this.DialogueHoldsV(player) {
      if overdue {
        this.m_restorePlayer = false;
        PHELog.Warn(this.GetGameInstance(), "affection", "V is still in a dialogue scene, so he is left where it put him.");
      } else if this.m_returnPending {
        return;
      }
    }
    // V's own scene state is not used here, because the game reports V as in a scene even while
    // he stands around freely. The phase's running fact and the scene's Panam decide.
    if this.m_returnPending && (overdue || this.Fact(n"phe_affection_running") == 0) {
      if !overdue && IsDefined(this.m_scenePanam) && this.InScene(this.m_scenePanam) {
        return;
      }
      this.m_returnPending = false;
      if this.m_restorePlayer {
        GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(player, this.m_vStart, this.m_vStartFacing);
        this.m_restorePlayer = false;
      }
      if this.m_companionTaken {
        this.m_companionTaken = false;
        this.ReturnCompanion();
      }
    }
    if this.m_restoreCheck && this.Fact(n"phe_affection_running") == 0 {
      if this.m_restoreUntil <= 0.0 {
        this.m_restoreUntil = this.Now() + 10.0;
      }
      if !this.CompanionSpawned() && !this.CompanionInSquad() && this.Now() < this.m_restoreUntil {
        return;
      }
      this.m_restoreCheck = false;
      let back: Vector4 = player.GetWorldPosition() - player.GetWorldForward() * 1.5;
      this.m_lastPosition = back;
      this.m_lastOrientation = player.GetWorldOrientation();
      if !this.CompanionSpawned() && this.CompanionInSquad() {
        this.Log("the save was made during a moment, so Panam is put back next to V.");
        this.ReturnCompanion();
      } else {
        // Already back, or Night City Allies no longer has her in the squad (left at the camp or
        // sent away): nothing to return.
        this.SetFactValue(n"phe_affection_return", 0);
      }
    }
    if this.m_returnCheckAt > 0.0 && this.Now() >= this.m_returnCheckAt {
      if this.DialogueHoldsV(player) {
        this.m_returnCheckAt = this.Now() + 1.0;
        return;
      }
      this.m_returnCheckAt = 0.0;
      if this.CompanionSpawned() && !this.ReturnPositionIsSafe(player) {
        this.Log("the returned companion is not on reachable nearby ground; trying another position.");
        this.RetryReturn();
      } else if this.CompanionSpawned() {
        this.ReleaseWarmReturn();
        if this.m_warmStarted {
          this.m_returnCheckAt = this.Now() + 0.5;
          return;
        }
        this.SetFactValue(n"phe_affection_return", 0);
        this.Log("Panam is back as your companion.");
        if this.m_afterAffectionPending {
          this.m_afterAffectionPending = false;
          let partner: ref<PHEPartner> = PHEPartner.Get(this.GetGameInstance());
          if IsDefined(partner) {
            partner.AfterAffection();
          }
        }
      } else {
        this.RetryReturn();
      }
    }
  }

  // ---------------------------------------------------------------- Night City Allies

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Handle() -> ref<NpcHandle> {
    let npcs: ref<NpcManager> = NCA.NPC();
    return IsDefined(npcs) ? npcs.FindHandle(t"Character.Panam") : null;
  }

  // Remembers where the companion stands and what she wears. She is removed later, behind the fade.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) || !handle.IsSquad() {
      return false;
    }
    this.m_appearance = panam.GetCurrentAppearanceName();
    this.m_homeHolding = handle.IsHoldingPosition();
    this.m_homePosition = panam.GetWorldPosition();
    this.m_homeOrientation = panam.GetWorldOrientation();
    this.m_lastPosition = this.m_homePosition;
    this.m_lastOrientation = this.m_homeOrientation;
    this.m_companionTaken = false;
    return true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool = false;

  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReleaseCompanion() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    if IsDefined(handle) && handle.IsSpawned() {
      handle.Despawn(true);
    }
    this.m_companionTaken = true;
    this.SetFactValue(n"phe_affection_return", 1);
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReleaseCompanion() -> Void {}

  // Fallback if CET could not install the pre-spawn guard. Never remove another mod's Panam:
  // only the resolved NCA handle can be despawned here.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func KeepCompanionAway() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) || !handle.IsSpawned() || !handle.IsResolved() {
      return;
    }
    if this.m_warmStarted && Equals(handle.entityID, this.m_warmEntityID) {
      return;
    }
    handle.Despawn(true);
    this.m_keptAway += 1;
    PHELog.Info(this.GetGameInstance(), "affection", "Night City Allies brought the companion back during the "
      + PHEAffection.KindName(this.m_kind) + ", so she was sent away again (" + IntToString(this.m_keptAway) + " time(s)).");
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func KeepCompanionAway() -> Void {}

  // CET intercepts only Panam's NCA SpawnAt. Restricted-tier exits can otherwise create a visible
  // duplicate before the polling fallback sees it. Keep the persisted squad state unchanged.
  public func SuppressesCompanionSpawn() -> Bool {
    return !this.m_allowReturnSpawn && (this.m_phase != PHEAffection.Idle() || this.m_companionTaken
      || this.m_returnPending || this.m_restoreCheck || this.m_warmStarted || this.m_returnRetryAt > 0.0 || this.m_returnCheckAt > 0.0);
  }

  // Prepare the companion during the existing settling tail. This does not add a scene wait,
  // change camera ownership, or hold up the native end when preparation is unavailable.
  private func WarmReturnAt() -> Float {
    switch this.m_kind {
      case 1: return 6.0;
      case 2: return 7.0;
      case 3: return 6.5;
      default: return 15.5;
    }
  }

  private func GroundReturnPoint(player: ref<PlayerPuppet>, navPoint: Vector4, minimum: Float, maximum: Float, out point: Vector4) -> Bool {
    let game: GameInstance = this.GetGameInstance();
    let from: Vector4 = navPoint;
    let to: Vector4 = navPoint;
    from.Z += 0.45;
    to.Z -= 0.55;
    let queries = GameInstance.GetSpatialQueriesSystem(game);
    let groups: array<CName> = [n"Static", n"Terrain"];
    let hit: TraceResult;
    let ground: Vector4;
    let normal: Vector4;
    let found: Bool = false;
    let i: Int32 = 0;
    while i < ArraySize(groups) {
      if queries.SyncRaycastByCollisionGroup(from, to, groups[i], hit, true, false) {
        if !found || hit.position.Z > ground.Z {
          ground = new Vector4(hit.position.X, hit.position.Y, hit.position.Z, 1.0);
          normal = new Vector4(hit.normal.X, hit.normal.Y, hit.normal.Z, 0.0);
          found = true;
        }
      }
      i += 1;
    }
    if !found || Vector4.Length(normal) < 0.001 { return false; }
    normal = Vector4.Normalize(normal);
    let at: Vector4 = player.GetWorldPosition();
    let horizontal: Vector4 = ground - at;
    horizontal.Z = 0.0;
    let distance: Float = Vector4.Length(horizontal);
    if normal.Z < 0.65 || AbsF(ground.Z - at.Z) > 0.5
      || distance < minimum || distance > maximum || !this.SpotIsFree(player, at, ground)
      || !AINavigationSystem.HasPathFromAtoB(player, game, at, navPoint) {
      return false;
    }
    point = ground;
    return true;
  }

  private func FindWarmPoint(player: ref<PlayerPuppet>, out point: Vector4) -> Bool {
    let navigation = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    let cameras = GameInstance.GetCameraSystem(this.GetGameInstance());
    let transform: Transform;
    if !IsDefined(navigation) || !cameras.GetActiveCameraWorldTransform(transform) { return false; }
    let camera: Vector4 = Transform.GetPosition(transform);
    let view: Vector4 = cameras.GetActiveCameraForward();
    let forward: Vector4 = view;
    forward.Z = 0.0;
    if Vector4.Length(forward) < 0.2 { return false; }
    forward = Vector4.Normalize(forward);
    let right: Vector4 = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    let at: Vector4 = player.GetWorldPosition();
    let probe: Vector4;
    let i: Int32 = 0;
    while i < 3 {
      probe = at - forward * 3.0;
      if i == 1 { probe += right; }
      if i == 2 { probe -= right; }
      let found = navigation.FindPointInSphereForCharacter(probe, 0.75, player);
      if Equals(found.status, worldNavigationRequestStatus.OK) && this.GroundReturnPoint(player, found.point, 2.0, 4.0, point)
        && Vector4.GetAngleBetween(view, point - camera) > 105.0 {
        return true;
      }
      i += 1;
    }
    return false;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func PrepareWarmReturn(player: ref<PlayerPuppet>) -> Void {
    if this.m_warmAttempted || !this.m_companionTaken || !this.CompanionInSquad() { return; }
    this.m_warmAttempted = true;
    let position: Vector4;
    if !this.FindWarmPoint(player, position) { return; }
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) { handle = NCA.NPC().GetHandle(t"Character.Panam"); }
    if !IsDefined(handle) || handle.IsSpawned() { return; }
    let direction: Vector4 = player.GetWorldPosition() - position;
    direction.Z = 0.0;
    this.m_allowReturnSpawn = true;
    handle.SpawnAt(position, Quaternion.BuildFromDirectionVector(Vector4.Normalize(direction)));
    this.m_allowReturnSpawn = false;
    if !handle.IsSpawned() || !EntityID.IsDefined(handle.entityID) { return; }
    this.m_warmHandle = handle;
    this.m_warmEntityID = handle.entityID;
    this.m_warmStarted = true;
    this.Log("preparing the companion behind the camera before the " + PHEAffection.KindName(this.m_kind) + " ends.");
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func PrepareWarmReturn(player: ref<PlayerPuppet>) -> Void {}

  @if(ModuleExists("NightCityAllies.Npc"))
  private func PauseWarmReturn() -> Void {
    if !this.m_warmStarted { return; }
    let handle: ref<NpcHandle> = this.m_warmHandle as NpcHandle;
    if !IsDefined(handle) || NotEquals(handle.entityID, this.m_warmEntityID)
      || !handle.IsResolved() || !IsDefined(handle.GetEntity()) { return; }
    if this.InScene(handle.GetEntity()) { return; }
    if !handle.IsHoldingPosition() { handle.SetHoldPositionBehavior(); }
    handle.PauseBehavior();
    if !this.m_warmPaused {
      this.Log("the prepared companion resolved and is holding position until the scene releases Panam.");
    }
    this.m_warmPaused = true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func PauseWarmReturn() -> Void {}

  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReleaseWarmReturn() -> Void {
    let handle: ref<NpcHandle> = this.m_warmHandle as NpcHandle;
    let current: ref<NpcHandle> = this.Handle();
    if this.m_warmStarted && IsDefined(handle) && Equals(handle.entityID, this.m_warmEntityID)
      && handle.IsResolved() && IsDefined(handle.GetEntity()) {
      if this.InScene(handle.GetEntity()) { return; }
      if !IsDefined(current) || NotEquals(current.entityID, this.m_warmEntityID) {
        // Only the entity this request created may be removed as an orphan. Never touch a scene's
        // actor or the newer NCA companion if another system replaced the managed handle.
        GameInstance.GetDynamicEntitySystem().DeleteEntity(this.m_warmEntityID);
      } else {
        handle.ResumeBehavior();
        if this.m_homeHolding { handle.SetHoldPositionBehavior(); } else { handle.DetermineBehavior(); }
      }
    }
    this.m_warmStarted = false;
    this.m_warmPaused = false;
    this.m_warmHandle = null;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReleaseWarmReturn() -> Void {}

  private func FindReturnPoint(player: ref<PlayerPuppet>, out point: Vector4) -> Bool {
    let game: GameInstance = this.GetGameInstance();
    let navigation: ref<AINavigationSystem> = GameInstance.GetAINavigationSystem(game);
    if !IsDefined(navigation) { return false; }
    let at: Vector4 = player.GetWorldPosition();
    let forward: Vector4 = player.GetWorldForward();
    forward.Z = 0.0;
    forward = Vector4.Normalize(forward);
    let right: Vector4 = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    // Prefer the performed ending, with room for both actors' gameplay capsules. The last pose
    // is frozen before unmount resets its entity transform.
    let endDirection: Vector4 = this.m_lastPosition - at;
    endDirection.Z = 0.0;
    let endDistance: Float = Vector4.Length(endDirection);
    if this.m_returnAttempts == 1 && endDistance > 0.1 && endDistance < 3.0 {
      let endProbe: Vector4 = at + Vector4.Normalize(endDirection) * MaxF(endDistance, 0.9);
      let endPoint = navigation.FindPointInSphereForCharacter(endProbe, 0.35, player);
      if Equals(endPoint.status, worldNavigationRequestStatus.OK) && this.GroundReturnPoint(player, endPoint.point, 0.85, 3.0, point) {
        return true;
      }
    }
    let i: Int32 = 0;
    let probe: Vector4;
    while i < 4 {
      let candidate: Int32 = (i + this.m_returnAttempts - 1) % 4;
      switch candidate {
        case 0: probe = at - forward * 1.5; break;
        case 1: probe = at + right * 1.5; break;
        case 2: probe = at - right * 1.5; break;
        default: probe = at + forward * 1.5;
      }
      let found = navigation.FindPointInSphereForCharacter(probe, 1.5, player);
      if Equals(found.status, worldNavigationRequestStatus.OK) && this.GroundReturnPoint(player, found.point, 0.85, 3.0, point) {
        return true;
      }
      i += 1;
    }
    return false;
  }

  private func RetryReturn() -> Void {
    if this.m_returnAttempts < 4 {
      this.m_returnRetryAt = this.Now() + 1.0;
    } else {
      let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
      if IsDefined(player) && !this.DialogueHoldsV(player) && this.CompanionSpawned() && !this.ReturnPositionIsSafe(player) {
        this.RemoveUnsafeReturn();
      }
      this.m_afterAffectionPending = false;
      this.ReleaseWarmReturn();
      this.SetFactValue(n"phe_affection_return", 0);
      PHELog.Warn(this.GetGameInstance(), "affection", "no safe companion return was confirmed; call Panam with the phone.");
    }
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReturnPositionIsSafe(player: ref<PlayerPuppet>) -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) || !handle.IsResolved() { return false; }
    let entity: ref<ScriptedPuppet> = handle.GetEntity();
    if !IsDefined(entity) { return false; }
    let position: Vector4 = entity.GetWorldPosition();
    let ground: Vector4;
    return this.GroundReturnPoint(player, position, 0.8, 4.0, ground) && AbsF(position.Z - ground.Z) < 0.15;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReturnPositionIsSafe(player: ref<PlayerPuppet>) -> Bool = true;

  @if(ModuleExists("NightCityAllies.Npc"))
  private func RemoveUnsafeReturn() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    if IsDefined(handle) && handle.IsSquad() && handle.IsSpawned() && handle.IsResolved() {
      handle.Despawn(true);
    }
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func RemoveUnsafeReturn() -> Void {}

  // SpawnAt does not ground an entity and is a no-op if NCA already respawned it. Validate both
  // the chosen navmesh point and the resolved entity, instead of preserving a car-roof position.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReturnCompanion() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    // Restricted-tier entry calls NCA.DespawnAll(true), which clears its handle array while
    // preserving Squad in persistence. Recreate only a persisted squad member that we owe back.
    if !IsDefined(handle) && this.CompanionInSquad() {
      handle = NCA.NPC().GetHandle(t"Character.Panam");
      this.Log("recreated Panam's companion handle from the persisted squad.");
    }
    if !IsDefined(handle) {
      this.m_afterAffectionPending = false;
      this.ReleaseWarmReturn();
      this.SetFactValue(n"phe_affection_return", 0);
      PHELog.Warn(this.GetGameInstance(), "affection", "Night City Allies has no Panam handle any more, so she cannot be put back.");
      return;
    }
    if !handle.IsSquad() {
      this.m_afterAffectionPending = false;
      this.ReleaseWarmReturn();
      this.SetFactValue(n"phe_affection_return", 0);
      this.Log("Panam is no longer in the squad, so the scene does not call her back.");
      return;
    }
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if !IsDefined(player) || this.DialogueHoldsV(player) {
      this.m_returnRetryAt = this.Now() + 1.0;
      return;
    }
    if this.m_warmStarted && Equals(handle.entityID, this.m_warmEntityID) && handle.IsResolved()
      && IsDefined(handle.GetEntity()) && this.InScene(handle.GetEntity()) {
      this.m_returnRetryAt = this.Now() + 1.0;
      return;
    }
    this.m_returnAttempts += 1;
    let position: Vector4;
    if !this.FindReturnPoint(player, position) || handle.IsSpawned() && !handle.IsResolved() {
      this.RetryReturn();
      return;
    }
    if this.m_warmStarted && Equals(handle.entityID, this.m_warmEntityID) && handle.IsResolved() && IsDefined(handle.GetEntity()) {
      let rotation: Quaternion = this.m_lastOrientation;
      GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(handle.GetEntity(), position, Quaternion.ToEulerAngles(rotation));
      this.Log("the prepared companion moved to the scene ending on physical ground, height " + FloatToStringPrec(position.Z, 2) + " m.");
      this.m_returnCheckAt = this.Now() + 0.4;
      return;
    }
    this.ReleaseWarmReturn();
    if handle.IsSpawned() && !this.ReturnPositionIsSafe(player) {
      handle.Despawn(true);
    }
    if !handle.IsSpawned() {
      let direction: Vector4 = player.GetWorldPosition() - position;
      direction.Z = 0.0;
      this.m_allowReturnSpawn = true;
      handle.SpawnAt(position, Quaternion.BuildFromDirectionVector(Vector4.Normalize(direction)));
      this.m_allowReturnSpawn = false;
      this.Log("returning Panam on checked ground, " + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), position), 2) + " m from V.");
    }
    // Success is only logged once Tick sees her spawned.
    this.m_returnCheckAt = this.Now() + 0.4;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReturnCompanion() -> Void {}

  @if(ModuleExists("NightCityAllies.Npc"))
  private func CompanionInSquad() -> Bool {
    let persistence = NCA.Persistence();
    if !IsDefined(persistence) { return false; }
    let index: Int32 = persistence.GetIndex(t"Character.Panam");
    if index < 0 { return false; }
    return Equals(persistence.m_companionRegistry[index].spawnState, CompanionSpawnState.Squad);
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func CompanionInSquad() -> Bool = false;

  // True while a dialogue scene holds V: owned by a scene and above full gameplay. Ownership alone
  // is reported even while V stands around freely, so it is never used on its own.
  private func DialogueHoldsV(player: ref<PlayerPuppet>) -> Bool {
    let state: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    let tier: Int32 = IsDefined(state) ? state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) : 0;
    return tier >= 3 || tier == 2 && this.InScene(player);
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func CompanionSpawned() -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    return IsDefined(handle) && handle.IsSpawned() && IsDefined(handle.GetEntity());
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func CompanionSpawned() -> Bool = true;

  // ---------------------------------------------------------------- start

  // Starts a moment: 1 kiss, 2 hug, 3 greeting, 4 hand-holding. Returns why it did not start, or "".
  public func Request(kind: Int32) -> String {
    let game: GameInstance = this.GetGameInstance();
    let reason: String = this.Refusal(kind);
    if StrLen(reason) > 0 {
      this.Log(PHEAffection.KindName(kind) + " not started: " + reason + ".");
      return reason;
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    let near: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 30.0);
    // A field of a call result reads garbage in Redscript, so positions are stored first.
    let vPosition: Vector4 = player.GetWorldPosition();
    let pPosition: Vector4 = panam.GetWorldPosition();
    this.Log("request " + PHEAffection.KindName(kind) + ": Panam " + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()), 2)
      + " m from V, height V " + FloatToStringPrec(vPosition.Z, 2) + " Panam " + FloatToStringPrec(pPosition.Z, 2)
      + ", " + IntToString(ArraySize(near)) + " Panam(s) within 30 m.");
    if !this.TakeCompanion(panam) {
      this.Log(PHEAffection.KindName(kind) + " not started: Night City Allies did not let her go.");
      return "Night City Allies did not let her go";
    }
    this.m_kind = kind;
    this.m_returnAttempts = 0;
    this.m_overdueClearAt = 0.0;
    this.m_keptAway = 0;
    this.m_vStart = player.GetWorldPosition();
    this.m_originForward = player.GetWorldForward();
    this.m_originForward.Z = 0.0;
    this.m_originForward = Vector4.Normalize(this.m_originForward);
    let startRotation: Quaternion = player.GetWorldOrientation();
    this.m_vStartFacing = Quaternion.ToEulerAngles(startRotation);
    this.m_restorePlayer = false;
    this.m_warmAttempted = false;
    this.m_warmStarted = false;
    this.m_warmPaused = false;
    this.m_warmHandle = null;
    this.m_generation += 1;
    this.m_phase = PHEAffection.WaitingForScene();
    this.m_startedAt = this.Now();
    this.m_phaseAt = this.Now();
    this.m_doneBefore = this.Fact(n"phe_affection_done");
    this.m_closestCamera = 99.0;
    this.m_scenePanam = null;
    // Every Panam already near V belongs to someone else (the camp, another mod's scene), so only a
    // Panam that appears after this moment started and is owned by a scene can be the scene's own.
    ArrayClear(this.m_otherPanams);
    let others: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 60.0);
    let o: Int32 = 0;
    while o < ArraySize(others) {
      ArrayPush(this.m_otherPanams, others[o].GetEntityID());
      o += 1;
    }
    this.SetFactValue(n"phe_affection_go", 0);
    this.SetFactValue(n"phe_affection_abort", 0);
    this.SetFactValue(n"phe_affection_request", kind);
    this.Schedule(0.1);
    return "";
  }

  private func Refusal(kind: Int32) -> String {
    let game: GameInstance = this.GetGameInstance();
    if kind < 1 || kind > 4 {
      return "unknown moment";
    }
    if !PHEConfig.Get(game).sceneAffection {
      return "the switch is off";
    }
    if kind == 4 && !PHEConfig.Get(game).handHolding {
      return "hand-holding is switched off";
    }
    if !PHEVoice.IsMaleV(game) {
      return "these synchronized scenes require male V";
    }
    if !PHEPartner.IsPartner(game) {
      return "V and Panam are not together yet";
    }
    if this.m_returnCheckAt > 0.0 || this.m_returnRetryAt > 0.0 || this.m_warmStarted {
      return "Panam is still coming back from the last moment";
    }
    let speaking: ref<PHEPartner> = PHEPartner.Get(game);
    if IsDefined(speaking) && speaking.IsTalking() {
      return "Panam is speaking";
    }
    if this.m_restoreCheck || this.m_returnPending || this.m_phase != PHEAffection.Idle() || this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 {
      return "a moment is already running";
    }
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if IsDefined(relationship) && relationship.RefusesAffection() {
      return "she is cold right now";
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) {
      return "Panam is " + state;
    }
    if Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 5.0 {
      return "she is more than 5 m away";
    }
    // The scene spawns its Panam at V and V is moved to her, so this only keeps out a companion on
    // another floor or far down a slope.
    // A field of a call result reads garbage in Redscript (seen in game), so positions are stored first.
    let vPosition: Vector4 = player.GetWorldPosition();
    let pPosition: Vector4 = panam.GetWorldPosition();
    let height: Float = AbsF(vPosition.Z - pPosition.Z);
    if height > 1.5 {
      return "she is " + FloatToStringPrec(height, 2) + " m above or below V";
    }
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0 {
      return companion.QuietReason(player);
    }
    if VehicleComponent.IsMountedToVehicle(game, player) {
      return "V is in a vehicle";
    }
    let psm: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    if IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.InCombat) {
      return "V is in a fight";
    }
    if GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player) {
      return "V is in another animation";
    }
    // The scene's Panam spawns at V, so V will stand about this far in front of where he stands now.
    let ahead: Vector4 = player.GetWorldForward();
    ahead.Z = 0.0;
    ahead = Vector4.Normalize(ahead);
    if !this.SpotIsFree(player, vPosition, this.SpotTarget(vPosition, ahead, kind)) {
      return "there is no free floor " + FloatToStringPrec(PHEAffection.Distance(kind), 2) + " m from V at the paired start pose (a wall, an edge or an object)";
    }
    return "";
  }

  // True when the spot is on the walkable navmesh and no wall stands between V and it, so moving
  // V there can never put him inside geometry or over an edge.
  private func SpotIsFree(player: ref<PlayerPuppet>, from: Vector4, spot: Vector4) -> Bool {
    let navigation: ref<AINavigationSystem> = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    if !IsDefined(navigation) || !navigation.IsPointOnNavmesh(player, spot, 0.3) {
      return false;
    }
    let wall: ref<NavigationFindWallResult> = navigation.FindWallInLineForCharacter(from, spot, 0.3, player);
    return IsDefined(wall) && Equals(wall.status, worldNavigationRequestStatus.OK) && !wall.isHit;
  }

  // ---------------------------------------------------------------- the moment

  private func Schedule(delay: Float) -> Void {
    let callback: ref<PHEAffectionCallback> = new PHEAffectionCallback();
    callback.system = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }

  public func Step(generation: Int32) -> Void {
    if generation != this.m_generation {
      return;
    }
    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    if !IsDefined(player) {
      this.Schedule(0.1);
      return;
    }
    if this.m_phase == PHEAffection.Idle() {
      this.Tick(player);
      if this.m_returnPending || this.m_returnRetryAt > 0.0 || this.m_returnCheckAt > 0.0 {
        this.Schedule(0.1);
      }
      return;
    }
    let now: Float = this.Now();
    if this.m_phase == PHEAffection.WaitingForScene() {
      if !this.m_companionTaken {
        if now - this.m_startedAt >= 0.25 {
          this.ReleaseCompanion();
        }
        this.Schedule(0.1);
        return;
      }
      this.KeepCompanionAway();
      let panam: ref<ScriptedPuppet> = this.FindScenePanam(player);
      if IsDefined(panam) {
        this.m_scenePanam = panam;
        // The captured around-player origin must agree with the scene's identity-offset spawn.
        // Refuse an adjusted/rotated spawn instead of checking one frame and playing in another.
        let actualOrigin: Vector4 = panam.GetWorldPosition();
        let actualForward: Vector4 = panam.GetWorldForward();
        actualForward.Z = 0.0;
        actualForward = Vector4.Normalize(actualForward);
        // V keeps control until the scene owns him, so a small step or turn in that time is normal.
        // The placement below is measured from her actual spawn anyway; only a spawn far away from V
        // means the scene used another origin.
        let originOffset: Float = Vector4.Distance(actualOrigin, this.m_vStart);
        let originTurn: Float = Vector4.GetAngleBetween(actualForward, this.m_originForward);
        this.Log("the scene's Panam spawned " + FloatToStringPrec(originOffset, 2) + " m and " + FloatToStringPrec(originTurn, 0)
          + " degrees from where V stood when the moment was asked for.");
        if originOffset > 0.75 || originTurn > 25.0 {
          this.Fail("the scene origin is " + FloatToStringPrec(originOffset, 2) + " m and " + FloatToStringPrec(originTurn, 0) + " degrees away from V");
          return;
        }
        this.Aim(panam);
        if !this.SpotIsFree(player, player.GetWorldPosition(), this.m_target) {
          this.Fail("there is no free floor at the native synchronized start pose");
          return;
        }
        if IsNameValid(this.m_appearance) && NotEquals(panam.GetCurrentAppearanceName(), this.m_appearance) {
          panam.ScheduleAppearanceChange(this.m_appearance);
        }
        this.m_phase = PHEAffection.Playing();
        this.m_phaseAt = now;
        this.SetFactValue(n"phe_affection_go", 1);
        this.Log("the scene acquired Panam after " + FloatToStringPrec(now - this.m_startedAt, 1)
          + " s; both actors use the native paired scene-local placement for the " + PHEAffection.KindName(this.m_kind) + ".");
      } else if now - this.m_startedAt > 5.0 {
        this.Fail("the scene did not spawn its Panam within 5 s");
        return;
      }
    } else {
      // The scene's Panam vanishes with the scene, so the companion returns as soon as it stops.
      let stopped: Bool = this.Fact(n"phe_affection_running") == 0 && now - this.m_phaseAt > 0.5;
      if !stopped {
        this.KeepCompanionAway();
        if now - this.m_phaseAt >= this.WarmReturnAt() { this.PrepareWarmReturn(player); }
        this.PauseWarmReturn();
      }
      let panam: ref<ScriptedPuppet> = this.m_scenePanam;
      if !stopped && this.BeforeHandoff(now) && IsDefined(panam) && this.InScene(panam) {
        this.m_lastPosition = panam.GetWorldPosition();
        this.m_lastOrientation = panam.GetWorldOrientation();
        this.LogFraming(player, panam, now);
      }
      if stopped && this.Fact(n"phe_affection_done") != this.m_doneBefore {
        this.Finish();
        return;
      }
      if stopped {
        this.Fail("the scene stopped without completing the moment", true);
        return;
      }
      if now - this.m_phaseAt > 25.0 {
        this.Fail("the scene still ran after 25 s");
        return;
      }
    }
    this.Schedule(0.1);
  }

  private func InScene(entity: ref<GameObject>) -> Bool {
    return GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(entity.GetEntityID());
  }

  // Stop sampling before the native body/gameplay transitions can reset the actor transform.
  // This controls only the cached return position; it never changes scene flow or screen fades.
  private func BeforeHandoff(now: Float) -> Bool {
    let until: Float;
    switch this.m_kind {
      case 1: until = 5.5; break;
      case 2: until = 6.7; break;
      case 3: until = 6.4; break;
      default: until = 15.0;
    }
    return now - this.m_phaseAt < until;
  }

  // The Panam the scene spawned: a Panam near V that did not exist when the moment started and that
  // a scene owns.
  private func FindScenePanam(player: ref<PlayerPuppet>) -> ref<ScriptedPuppet> {
    let near: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(this.GetGameInstance(), player, 40.0);
    let i: Int32 = 0;
    while i < ArraySize(near) {
      if !near[i].IsDead() && !ArrayContains(this.m_otherPanams, near[i].GetEntityID()) && this.InScene(near[i]) {
        return near[i];
      }
      i += 1;
    }
    return null;
  }

  private func SpotTarget(origin: Vector4, forward: Vector4, kind: Int32) -> Vector4 {
    forward.Z = 0.0;
    forward = Vector4.Normalize(forward);
    let right: Vector4 = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    let offset: Vector4 = PHEAffectionLayout.Offset(kind);
    let spot: Vector4 = origin + right * offset.X + forward * offset.Y;
    spot.Z += offset.Z;
    return spot;
  }

  private func Aim(panam: ref<ScriptedPuppet>) -> Void {
    let at: Vector4 = panam.GetWorldPosition();
    this.m_target = this.SpotTarget(at, panam.GetWorldForward(), this.m_kind);
    this.m_lastPosition = at;
    this.m_lastOrientation = panam.GetWorldOrientation();
  }

  // Twice a second: how far the camera is from her head and how far off the view's centre she is.
  private func LogFraming(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float) -> Void {
    let cameras: ref<CameraSystem> = GameInstance.GetCameraSystem(this.GetGameInstance());
    let transform: Transform;
    if !cameras.GetActiveCameraWorldTransform(transform) {
      return;
    }
    let head: Vector4 = panam.GetWorldPosition();
    head.Z += 1.62;
    let camera: Vector4 = Transform.GetPosition(transform);
    let toHead: Vector4 = head - camera;
    let distance: Float = Vector4.Length(toHead);
    let angle: Float = Vector4.GetAngleBetween(cameras.GetActiveCameraForward(), toHead);
    this.m_closestCamera = MinF(this.m_closestCamera, distance);
    if now - this.m_lastFramingLog >= 0.5 {
      this.m_lastFramingLog = now;
      PHELog.Trace(this.GetGameInstance(), "affection", "framing at " + FloatToStringPrec(now - this.m_phaseAt, 1) + " s: camera "
        + FloatToStringPrec(distance, 2) + " m from her head, " + FloatToStringPrec(angle, 0) + " degrees off the view's centre.");
      if this.m_kind == 4 {
        let feet: Vector4 = panam.GetWorldPosition();
        let playerFeet: Vector4 = player.GetWorldPosition();
        let turn: Float = Vector4.GetAngleBetween(this.m_originForward, panam.GetWorldForward());
        PHELog.Trace(this.GetGameInstance(), "affection", "holding actor motion: Panam turned " + FloatToStringPrec(turn, 1)
          + " degrees from the scene origin, height relative to V " + FloatToStringPrec(feet.Z - playerFeet.Z, 2) + " m.");
      }
    }
  }

  private func Finish() -> Void {
    this.m_overdueClearAt = 0.0;
    this.m_phase = PHEAffection.Idle();
    this.m_generation += 1;
    this.Log("the " + PHEAffection.KindName(this.m_kind) + " ended after " + FloatToStringPrec(this.Now() - this.m_phaseAt, 1)
      + " s. The camera came within " + FloatToStringPrec(this.m_closestCamera, 2) + " m of her head.");
    this.m_restorePlayer = false;
    this.m_returnPending = this.m_companionTaken;
    this.m_returnPendingSince = this.Now();
    this.m_afterAffectionPending = this.m_companionTaken && this.m_kind != 3;
    this.Schedule(0.1);
  }

  private func Fail(reason: String, opt preservePlayerPosition: Bool) -> Void {
    this.m_afterAffectionPending = false;
    PHELog.Warn(this.GetGameInstance(), "affection", "the " + PHEAffection.KindName(this.m_kind) + " was stopped: " + reason + ".");
    this.SetFactValue(n"phe_affection_abort", 1);
    // The quest phase resets these when it ends the scene. Reset here as well, so a missing or
    // stuck phase can never lock the moments for the rest of the save.
    this.SetFactValue(n"phe_affection_request", 0);
    this.SetFactValue(n"phe_affection_go", 0);
    // Tick restores V and the companion after the scene has relinquished them.
    // An external interruption may hand V to a quest that moves him elsewhere. Never undo that
    // quest's movement later when it gives control back.
    this.m_restorePlayer = this.m_phase == PHEAffection.Playing() && !preservePlayerPosition;
    this.m_returnPending = this.m_companionTaken || this.m_restorePlayer;
    this.m_returnPendingSince = this.Now();
    this.m_phase = PHEAffection.Idle();
    this.m_generation += 1;
    if this.m_returnPending {
      this.Schedule(0.1);
    }
  }

  public func Status() -> String {
    return "scene moments " + (PHEConfig.Get(this.GetGameInstance()).sceneAffection ? "on" : "off")
      + ", now " + (this.m_phase == PHEAffection.Idle() ? "idle" : PHEAffection.KindName(this.m_kind) + (this.m_phase == PHEAffection.WaitingForScene() ? " waiting for the scene" : " running"))
      + ", facts request " + IntToString(this.Fact(n"phe_affection_request")) + " running " + IntToString(this.Fact(n"phe_affection_running"))
      + " go " + IntToString(this.Fact(n"phe_affection_go")) + " done " + IntToString(this.Fact(n"phe_affection_done"));
  }

  // Ends a stuck moment from the console and brings the companion back.
  public func DebugAbort() -> Void {
    this.SetFactValue(n"phe_affection_abort", 1);
    if this.m_phase != PHEAffection.Idle() {
      this.Fail("stopped from the console");
    }
  }
}
