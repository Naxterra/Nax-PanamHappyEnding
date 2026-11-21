module PanamHappyEnding

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Persistence.*


// A native findInWorld actor borrows the exact DES-managed companion by tag.
// The scene never spawns/despawns Panam. Companion control resumes only after native
// scene ownership releases this same entity; no normal return teleport exists.
public class PHEAffectionCallback extends DelayCallback {
  public let system: wref<PHEAffection>;
  public let generation: Int32;
  public func Call() -> Void {
    if IsDefined(this.system) { this.system.Step(this.generation); }
  }
}

public class PHEAffection extends ScriptableSystem {
  private let m_probeDeferred: Bool;
  private let m_restoredPrivate: Bool;
  private let m_generation: Int32;
  private let m_phase: Int32;
  private let m_kind: Int32;
  private let m_startedAt: Float;
  private let m_phaseAt: Float;
  private let m_doneBefore: Int32;
  private let m_scenePanam: wref<ScriptedPuppet>;
  private let m_lastFramingLog: Float;
  private let m_closestCamera: Float;
  private let m_vStart: Vector4;
  private let m_originForward: Vector4;
  private let m_returnPending: Bool;
  private let m_returnPendingSince: Float;
  private let m_afterAffectionPending: Bool;
  private let m_roadsideHold: Bool;
  private let m_borrowArmed: Bool;
  private let m_borrowedID: EntityID;
  private let m_borrowedHandle: ref<IScriptable>;
  private let m_homeHolding: Bool;
  private let m_restoreCheck: Bool;
  private let m_restoreUntil: Float;
  private let m_restoreWarned: Bool;
  private let m_bindingVerified: Bool;
  private let m_probeAttempts: Int32;
  private let m_nextProbeAt: Float;
  private let m_borrowAcquired: Bool;
  private let m_completed: Bool;
  private let m_releaseWarned: Bool;
  private let m_borrowEpoch: Int32;

  public final static func Get(game: GameInstance) -> ref<PHEAffection> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEAffection") as PHEAffection;
  }

  public static func Idle() -> Int32 { return 0; }

  public static func WaitingForScene() -> Int32 { return 1; }

  public static func Playing() -> Int32 { return 2; }

  public static func KindName(kind: Int32) -> String {
    switch kind {
      case 1: return "kiss";
      case 2: return "hug";
      case 3: return "greeting";
      case 4: return "hand-holding";
      case 5: return "companion binding check";
      case 6: return "private time";
      default: return "nothing";
    }
  }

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


  public func ArmBorrow(id: EntityID) -> Bool {
    if !EntityID.IsDefined(id) || this.m_phase != PHEAffection.Idle() || this.m_returnPending || this.m_restoreCheck {
      return false;
    }
    this.m_borrowedID = id;
    this.m_borrowArmed = true;
    return true;
  }

  public func BorrowEpoch() -> Int32 { return this.m_borrowEpoch; }

  public func DisarmBorrow(id: EntityID) -> Void {
    if Equals(id, this.m_borrowedID) && this.m_phase == PHEAffection.Idle() && !this.m_returnPending {
      this.m_borrowArmed = false;
    }
  }

  public func OwnsBorrowedEntity(id: EntityID) -> Bool {
    return Equals(id, this.m_borrowedID) && (this.m_phase != PHEAffection.Idle() || this.m_returnPending);
  }

  public func SuppressesCompanionSpawn() -> Bool {
    return this.m_phase != PHEAffection.Idle() || this.m_returnPending;
  }

  public func RoadsideHoldActive() -> Bool { return this.m_roadsideHold && this.SuppressesCompanionSpawn(); }

  public func BindingVerified() -> Bool { return this.m_bindingVerified; }

  public func BindingProbeOwns(id: EntityID) -> Bool {
    return EntityID.IsDefined(id) && this.m_kind == 5 && this.OwnsBorrowedEntity(id);
  }

  private func AutomaticProbeReady() -> Bool {
    return PHEConfig.Get(this.GetGameInstance()).autoBindingCheck && this.m_probeAttempts < 3 && this.Now() >= this.m_nextProbeAt;
  }

  public func BorrowProbeReady(opt manual: Bool) -> Bool {
    return !this.m_bindingVerified && (manual || this.AutomaticProbeReady()) && !PHEVoice.Get(this.GetGameInstance()).IsBusy()
      && StrLen(this.Refusal(5, true)) == 0;
  }

  public func RejectBorrowProbe(reason: String) -> Void {
    this.m_probeAttempts += 1;
    this.ProbeFailed("the companion binding check could not start: " + reason);
  }

  private func ProbeFailed(reason: String) -> Void {
    let delay: Float = this.m_probeAttempts <= 1 ? 30.0 : 60.0;
    this.m_nextProbeAt = this.Now() + delay;
    let action = this.m_probeAttempts < 3 && PHEConfig.Get(this.GetGameInstance()).autoBindingCheck
      ? "It will retry when gameplay is quiet, in at least " + FloatToStringPrec(delay, 0) + " seconds."
      : "Use GetMod(\"PanamHappyEnding\").VerifyAffection() in CET after her current activity ends.";
    PHELog.Warn(this.GetGameInstance(), "affection", reason + ". " + action);
    PHEDeps.Notify(this.GetGameInstance(), "Panam's scene handoff check did not pass. " + action);
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_roadsideHold = false;
    this.m_borrowEpoch += 1;
    this.m_generation += 1;
    this.m_phase = PHEAffection.Idle();
    this.m_borrowArmed = false;
    this.m_borrowedHandle = null;
    this.m_scenePanam = null;
    this.m_returnPending = false;
    this.m_afterAffectionPending = false;
    this.m_bindingVerified = false;
    this.m_probeAttempts = 0;
    this.m_nextProbeAt = 0.0;
    this.m_probeDeferred = false;
    this.m_restoreCheck = false;
    this.m_restoreUntil = 0.0;
    this.m_restoreWarned = false;
    this.m_restoredPrivate = PHEFacts.IsIntimacySceneActive(this.GetGameInstance());
    if this.m_restoredPrivate { this.m_restoreCheck = true; this.m_restoreUntil = 0.0; }
    // Covers legacy swapped saves too. A restored NCA actor is preferred;
    // reconstruction is restricted to persisted Squad and a genuinely absent actor.
    if this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0
      || this.Fact(n"phe_affection_go") > 0 || this.Fact(n"phe_affection_return") > 0 {
      this.SetFactValue(n"phe_affection_abort", 1);
      // The phase owns request/go cleanup. Preserve whether playback was
      // permitted so a restored post-go scene can run its own native handback.
      this.m_restoreCheck = true;
      this.m_restoreUntil = 0.0;
    }
  }

  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) { return; }
    if this.m_restoreCheck {
      // A restored request can still acquire an actor later. Only the native
      // phase's complete idle acknowledgement permits return-bookkeeping cleanup.
      if this.m_restoreUntil <= 0.0 { this.m_restoreUntil = this.Now() + 10.0; }
      if !this.RestoredPhaseIdle() {
        if this.Now() >= this.m_restoreUntil && !this.m_restoreWarned {
          this.m_restoreWarned = true;
          PHELog.Warn(this.GetGameInstance(), "affection", "a restored moment has not acknowledged native idle; its facts and actor are preserved.");
          PHEDeps.Notify(this.GetGameInstance(), "A saved Panam moment is still closing. Its normal exit was requested automatically; waiting for native scene release.");
        }
        return;
      }
      this.RestoreSavedCompanion();
      if this.m_restoredPrivate && !this.m_restoreCheck {
        PHEFacts.SetIntimacySceneActive(this.GetGameInstance(), false);
        PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), false);
        this.m_restoredPrivate = false;
      }
    }
    if !this.m_returnPending { return; }
    let elapsed: Float = this.Now() - this.m_returnPendingSince;
    if this.Fact(n"phe_affection_running") > 0 || IsDefined(this.m_scenePanam) && this.InScene(this.m_scenePanam) {
      if elapsed > 30.0 && this.Fact(n"phe_affection_running") > 0 { this.SetFactValue(n"phe_affection_abort", 1); }
      if elapsed > 45.0 && !this.m_releaseWarned {
        this.m_releaseWarned = true;
        this.m_afterAffectionPending = false;
        PHELog.Warn(this.GetGameInstance(), "affection", "still waiting for native actor ownership; the borrowed entity is preserved without changing its scene-controlled behavior.");
      }
      return;
    }
    let returned: Bool = this.ReleaseBorrow();
    if !returned {
      // A lost actor/handle is a failure, never reported as a seamless return.
      PHELog.Warn(this.GetGameInstance(), "affection", "the borrowed entity was not returned intact to companion control; no replacement is spawned by the normal handoff.");
      this.m_afterAffectionPending = false;
    }
    if this.m_kind == 5 && returned && this.m_borrowAcquired && this.m_completed
      && this.Fact(n"phe_affection_done") != this.m_doneBefore {
      this.m_bindingVerified = true;
      this.Log("same-entity acquisition and return verified; affection is ready.");
    }
    if this.m_kind == 5 && !this.m_bindingVerified {
      this.ProbeFailed(this.m_probeDeferred ? "the binding check yielded to another activity" : "the binding check did not complete a verified same-entity return");
      this.m_probeDeferred = false;
    }
    this.m_returnPending = false;
    this.m_borrowArmed = false;
    this.m_borrowedHandle = null;
    this.m_scenePanam = null;
    this.SetFactValue(n"phe_affection_return", 0);
    if (this.m_kind == 6) {
      PHEFacts.SetIntimacySceneActive(this.GetGameInstance(), false);
      PHEActivities.Get(this.GetGameInstance()).OnPrivateReturn(this.m_borrowedID, returned && this.m_completed);
    }
    if PHEActivities.Get(this.GetGameInstance()).OnDateMoment(this.m_borrowedID, this.m_kind, returned && this.m_completed) {
      this.m_afterAffectionPending = false;
    }
    if this.m_roadsideHold {
      this.m_roadsideHold = false;
      this.m_afterAffectionPending = false;
      PHEPartner.Get(this.GetGameInstance()).OnRoadsideHoldReturn(this.m_borrowedID, returned && this.m_completed);
    }
    if this.m_afterAffectionPending {
      this.m_afterAffectionPending = false;
      let partner: ref<PHEPartner> = PHEPartner.Get(this.GetGameInstance());
      if IsDefined(partner) { partner.AfterAffection(); }
    }
  }

  private func RestoredPhaseIdle() -> Bool {
    if this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 || this.Fact(n"phe_affection_go") > 0 { return false; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    let tagged = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    for id in tagged {
      if GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(id) { return false; }
    }
    return true;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Handle() -> ref<NpcHandle> {
    let npcs: ref<NpcManager> = NCA.NPC();
    return IsDefined(npcs) ? npcs.FindHandle(t"Character.Panam") : null;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    let entities = GameInstance.GetDynamicEntitySystem();
    if !this.m_borrowArmed || !IsDefined(handle) || !handle.IsSquad() || !handle.IsResolved()
      || NotEquals(handle.entityID, this.m_borrowedID) || NotEquals(panam.GetEntityID(), this.m_borrowedID)
      || !entities.IsManaged(this.m_borrowedID) || this.InScene(panam) { return false; }
    let tagged: array<EntityID> = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    if ArraySize(tagged) > 0 && (ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_borrowedID)) { return false; }
    entities.AssignTag(this.m_borrowedID, n"phe_affection_borrowed_companion");
    tagged = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    if ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_borrowedID)
      || !entities.IsTagged(this.m_borrowedID, n"phe_affection_borrowed_companion") { return false; }
    this.m_borrowedHandle = handle;
    this.m_homeHolding = handle.IsHoldingPosition();
    handle.SetInteractionHold(false);
    handle.PauseBehavior();
    this.m_scenePanam = panam;
    this.SetFactValue(n"phe_affection_return", 1);
    this.Log("borrowing the original NCA companion; entity " + EntityID.ToDebugString(this.m_borrowedID) + ".");
    return true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    if !this.m_borrowArmed || !IsDefined(panam) || NotEquals(panam.GetEntityID(), this.m_borrowedID)
      || !owner.Borrow(this.m_borrowedID, n"affection") { return false; }
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    if ArraySize(tagged) > 0 && (ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_borrowedID)) {
      owner.Release(this.m_borrowedID, n"affection"); return false;
    }
    entities.AssignTag(this.m_borrowedID, n"phe_affection_borrowed_companion");
    tagged = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    if ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_borrowedID) {
      owner.Release(this.m_borrowedID, n"affection"); return false;
    }
    this.m_borrowedHandle = owner;
    this.m_scenePanam = panam;
    this.SetFactValue(n"phe_affection_return", 1);
    this.Log("borrowing the original standalone companion; entity " + EntityID.ToDebugString(this.m_borrowedID) + ".");
    return true;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReleaseBorrow() -> Bool {
    let original: ref<NpcHandle> = this.m_borrowedHandle as NpcHandle;
    let current: ref<NpcHandle> = this.Handle();
    let entity: ref<ScriptedPuppet> = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_borrowedID) as ScriptedPuppet;
    if !IsDefined(original) || !original.IsResolved() || NotEquals(original.entityID, this.m_borrowedID)
      || !IsDefined(entity) { return false; }
    let originalEntity: ref<ScriptedPuppet> = original.GetEntity();
    if !IsDefined(originalEntity) || NotEquals(originalEntity, entity) || this.InScene(entity) { return false; }
    GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_borrowedID, n"phe_affection_borrowed_companion");
    // Even if another framework removed the handle, undo only our own pause on
    // the exact surviving entity. Never touch the new companion's behavior.
    original.ResumeBehavior();
    if !IsDefined(current) || NotEquals(current, original) || NotEquals(current.entityID, this.m_borrowedID) || !current.IsResolved()
      || !current.IsSquad() || this.InScene(entity) { return false; }
    let currentEntity: ref<ScriptedPuppet> = current.GetEntity();
    if !IsDefined(currentEntity) || NotEquals(currentEntity.GetEntityID(), this.m_borrowedID) { return false; }
    if this.m_homeHolding { current.SetHoldPositionBehavior(); }
    this.Log("the same entity returned to NCA companion control without spawning or teleporting; entity " + EntityID.ToDebugString(this.m_borrowedID) + ".");
    return true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReleaseBorrow() -> Bool {
    let owner = this.m_borrowedHandle as PHEStandaloneCompanion;
    if !IsDefined(owner) || !Equals(owner, PHEStandaloneCompanion.Get(this.GetGameInstance())) { return false; }
    if !owner.Release(this.m_borrowedID, n"affection") {
      if owner.AbandonLostLease(this.m_borrowedID, n"affection") {
        GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_borrowedID, n"phe_affection_borrowed_companion");
      }
      return false;
    }
    GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_borrowedID, n"phe_affection_borrowed_companion");
    this.Log("the same entity returned to standalone companion control without spawning or teleporting; entity "
      + EntityID.ToDebugString(this.m_borrowedID) + ".");
    return true;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func RestoreSavedCompanion() -> Void {
    if this.m_restoreUntil <= 0.0 { this.m_restoreUntil = this.Now() + 10.0; }
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) && this.Now() < this.m_restoreUntil { return; }
    this.m_restoreCheck = false;
    if !IsDefined(handle) && this.CompanionInSquad() { handle = NCA.NPC().GetHandle(t"Character.Panam"); }
    if IsDefined(handle) && handle.IsSquad() && !handle.IsSpawned() {
      this.Log("recovering a missing companion from a save made during an interrupted moment.");
      NCA.NPC().Commute(t"Character.Panam", 1);
    }
    this.SetFactValue(n"phe_affection_return", 0);
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func RestoreSavedCompanion() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_affection_borrowed_companion");
    for id in tagged {
      if GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(id) { return; }
      entities.UnassignTag(id, n"phe_affection_borrowed_companion");
    }
    this.SetFactValue(n"phe_affection_return", 0);
    this.m_restoreCheck = false;
    PHEStandaloneCompanion.Get(this.GetGameInstance()).Recover();
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func CompanionInSquad() -> Bool {
    let persistence = NCA.Persistence();
    if !IsDefined(persistence) { return false; }
    let index: Int32 = persistence.GetIndex(t"Character.Panam");
    if index < 0 { return false; }
    return Equals(persistence.m_companionRegistry[index].spawnState, CompanionSpawnState.Squad);
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func CompanionInSquad() -> Bool = PHEStandaloneCompanion.Get(this.GetGameInstance()).Mode() == 1;

  private func Refusal(kind: Int32, opt skipBridgeCheck: Bool) -> String {
    let game: GameInstance = this.GetGameInstance();
    if kind < 1 || kind > 6 {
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
    if PHEEpilogue.Get(game).ReservesCommitmentControls(GetPlayer(game)) {
      return "Panam is sharing her commitment with V";
    }
    let speaking: ref<PHEPartner> = PHEPartner.Get(game);
    if IsDefined(speaking) && (speaking.IsTalking() || speaking.WaitingForChoice()) {
      return "Panam is speaking";
    }
    if this.m_restoreCheck || this.m_returnPending || this.m_phase != PHEAffection.Idle() || this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 {
      return "a moment is already running";
    }
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if kind != 5 && IsDefined(relationship) && relationship.RefusesAffection() {
      return "she is cold right now";
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) {
      return "Panam is " + state;
    }
    if kind == 6 && (!PHEActivities.Get(game).PrivateAuthorized(panam.GetEntityID())
      || !PHEFacts.IsIntimacyOptedIn(game) || !PHEOutings.PrivatePlace(player)) {
      return "private time needs a fresh choice to stay together at home or camp";
    }
    if !PHEDeps.HasNightCityAllies() && !PHEStandaloneCompanion.Get(game).CanBorrow(panam.GetEntityID()) {
      return "Panam is occupied; companion control has not released her";
    }
    if kind != 5 && !this.m_bindingVerified {
      return "the companion scene handoff is not verified; wait for its quiet check or use GetMod(\"PanamHappyEnding\").VerifyAffection() in CET";
    }
    if !skipBridgeCheck && (!this.m_borrowArmed || NotEquals(panam.GetEntityID(), this.m_borrowedID)) {
      return "the companion's exact-entity scene handoff has not passed its preflight";
    }
    if Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 5.0 {
      return "she is more than 5 m away";
    }
    // Keep actors on the same floor before the native synchronized placement.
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
    if IsDefined(GetMountedVehicle(panam)) || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(panam) {
      return "Panam is in a vehicle or another animation";
    }
    let psm: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    if IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.InCombat) {
      return "V is in a fight";
    }
    if NPCPuppet.IsInCombat(panam) { return "Panam is still in a fight"; }
    if GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player) {
      return "V is in another animation";
    }
    // The native scene places both actors in the checked scene-local frame.
    let ahead: Vector4 = player.GetWorldForward();
    ahead.Z = 0.0;
    ahead = Vector4.Normalize(ahead);
    if kind != 5 && !this.SpotIsFree(player, vPosition, this.SpotTarget(vPosition, ahead, kind)) {
      return "there is no free floor " + FloatToStringPrec(PHEAffection.Distance(kind), 2) + " m from V at the paired start pose (a wall, an edge or an object)";
    }
    return "";
  }
  private func SpotIsFree(player: ref<PlayerPuppet>, from: Vector4, spot: Vector4) -> Bool {
    let navigation: ref<AINavigationSystem> = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    if !IsDefined(navigation) || !navigation.IsPointOnNavmesh(player, spot, 0.3) {
      return false;
    }
    let wall: ref<NavigationFindWallResult> = navigation.FindWallInLineForCharacter(from, spot, 0.3, player);
    if !IsDefined(wall) || NotEquals(wall.status, worldNavigationRequestStatus.OK) || wall.isHit { return false; }
    // A walkable foot point does not prove that the actors, arms and camera fit
    // beside a bonnet, railing or wall. Check the entire paired body envelope.
    let direction = spot - from;
    let distance = Vector4.Length(direction);
    direction.Z = 0.0;
    if Vector4.Length(direction) < 0.01 { direction = player.GetWorldForward(); }
    let angle = Quaternion.ToEulerAngles(Quaternion.BuildFromDirectionVector(Vector4.Normalize(direction)));
    let dimensions = new Vector4(0.55, distance * 0.5 + 0.55, 0.9, 0.0);
    let center = (from + spot) * 0.5;
    center.Z = MinF(from.Z, spot.Z) + 1.1;
    let trace: TraceResult;
    let spatial = GameInstance.GetSpatialQueriesSystem(this.GetGameInstance());
    return IsDefined(spatial) && !spatial.Overlap(dimensions, center, angle, n"Static", trace)
      && !spatial.Overlap(dimensions, center, angle, n"Vehicle", trace);
  }
  private func Schedule(delay: Float) -> Void {
    let callback: ref<PHEAffectionCallback> = new PHEAffectionCallback();
    callback.system = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }
  private func InScene(entity: ref<GameObject>) -> Bool {
    return GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(entity.GetEntityID());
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
  private func LogFraming(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float) -> Void {
    if now - this.m_lastFramingLog < 0.5 { return; }
    let cameras: ref<CameraSystem> = GameInstance.GetCameraSystem(this.GetGameInstance());
    let transform: Transform;
    if !cameras.GetActiveCameraWorldTransform(transform) {
      return;
    }
    let slots = panam.GetSlotComponent();
    let headTransform: WorldTransform;
    if !IsDefined(slots) || !slots.GetSlotTransform(n"Head", headTransform) {
      if now - this.m_lastFramingLog >= 0.5 {
        this.m_lastFramingLog = now;
        PHELog.Trace(this.GetGameInstance(), "affection", "framing unavailable: Panam's animated Head slot is not resolved.");
      }
      return;
    }
    let head: Vector4 = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(headTransform));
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
  public func Status() -> String {
    return "scene moments " + (PHEConfig.Get(this.GetGameInstance()).sceneAffection ? "on" : "off")
      + ", now " + (this.m_phase == PHEAffection.Idle() ? "idle" : PHEAffection.KindName(this.m_kind) + (this.m_phase == PHEAffection.WaitingForScene() ? " waiting for the scene" : " running"))
      + ", facts request " + IntToString(this.Fact(n"phe_affection_request")) + " running " + IntToString(this.Fact(n"phe_affection_running"))
      + " go " + IntToString(this.Fact(n"phe_affection_go")) + " done " + IntToString(this.Fact(n"phe_affection_done"))
      + ", binding " + (this.m_bindingVerified ? "verified" : "not verified") + " attempts " + IntToString(this.m_probeAttempts)
      + " next automatic check in at least " + FloatToStringPrec(MaxF(0.0, this.m_nextProbeAt - this.Now()), 0) + " s"
      + ", restore " + (this.m_restoreCheck ? "waiting for native idle" : "clear");
  }

  public func RequestRoadsideHold(actor: ref<ScriptedPuppet>) -> String {
    let state: String;
    let panam = PHEDeps.FindPanam(state);
    if !IsDefined(actor) || NotEquals(actor, panam) { return "the original roadside companion is unavailable"; }
    let reason = this.Request(4);
    if StrLen(reason) == 0 { this.m_roadsideHold = true; }
    return reason;
  }

  public func Request(kind: Int32) -> String {
    let reason: String = this.Refusal(kind);
    if StrLen(reason) > 0 {
      this.Log(PHEAffection.KindName(kind) + " not started: " + reason + ".");
      return reason;
    }
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !this.TakeCompanion(panam) { return "the original companion could not be borrowed safely"; }
    this.m_kind = kind;
    this.m_roadsideHold = false;
    if kind == 5 { this.m_probeAttempts += 1; }
    this.m_generation += 1;
    this.m_phase = PHEAffection.WaitingForScene();
    this.m_startedAt = this.Now();
    this.m_phaseAt = this.m_startedAt;
    this.m_doneBefore = this.Fact(n"phe_affection_done");
    this.m_closestCamera = 99.0;
    this.m_lastFramingLog = 0.0;
    this.m_vStart = player.GetWorldPosition();
    this.m_originForward = player.GetWorldForward();
    this.m_originForward.Z = 0.0;
    this.m_originForward = Vector4.Normalize(this.m_originForward);
    this.m_afterAffectionPending = false;
    this.m_borrowAcquired = false;
    this.m_completed = false;
    this.m_probeDeferred = false;
    this.SetFactValue(n"phe_affection_go", 0);
    this.SetFactValue(n"phe_affection_abort", 0);
    this.SetFactValue(n"phe_affection_request", kind);
    if kind == 6 { PHEFacts.SetIntimacySceneActive(this.GetGameInstance(), true); }
    this.Log("request " + PHEAffection.KindName(kind) + " on the original companion.");
    this.Schedule(0.1);
    return "";
  }

  public func Step(generation: Int32) -> Void {
    if generation != this.m_generation { return; }
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if !IsDefined(player) { this.Schedule(0.1); return; }
    if this.m_phase == PHEAffection.Idle() {
      this.Tick(player);
      if this.m_returnPending { this.Schedule(0.1); }
      return;
    }
    let external = PHECompanion.Get(this.GetGameInstance()).ExternalActivityReason();
    if StrLen(external) > 0 {
      this.m_probeDeferred = this.m_kind == 5;
      this.Fail(external);
      return;
    }
    if this.Fact(n"phe_affection_abort") > 0 {
      // An abort must never be followed by a late acquisition granting go.
      this.Fail("the active moment received an abort request");
      return;
    }
    let now: Float = this.Now();
    let panam: ref<ScriptedPuppet> = this.m_scenePanam;
    if !IsDefined(panam) || NotEquals(panam.GetEntityID(), this.m_borrowedID) {
      this.Fail("the borrowed original entity disappeared");
      return;
    }
    if this.m_phase == PHEAffection.WaitingForScene() {
      if now - this.m_startedAt >= 0.25 && this.InScene(panam) {
        if this.m_kind != 5 {
          let currentForward: Vector4 = player.GetWorldForward();
          currentForward.Z = 0.0;
          if Vector4.Distance(player.GetWorldPosition(), this.m_vStart) > 0.1
            || Vector4.GetAngleBetween(currentForward, this.m_originForward) > 5.0 {
            this.Fail("V moved or turned away from the checked scene-local frame before playback");
            return;
          }
        }
        if this.m_kind != 5 && !this.SpotIsFree(player, this.m_vStart, this.SpotTarget(this.m_vStart, this.m_originForward, this.m_kind)) {
          this.Fail("the native paired start pose is no longer free");
          return;
        }
        this.m_phase = PHEAffection.Playing();
        this.m_borrowAcquired = true;
        this.m_phaseAt = now;
        this.SetFactValue(n"phe_affection_go", 1);
        this.Log("native scene acquired the original companion entity; identity verified before playback, entity " + EntityID.ToDebugString(this.m_borrowedID) + ".");
      } else if now - this.m_startedAt > 5.0 {
        this.Fail("native tag acquisition did not own the original companion within 5 s");
        return;
      }
    } else {
      if this.Fact(n"phe_affection_running") == 0 && now - this.m_phaseAt > 0.5 {
        if this.Fact(n"phe_affection_done") == this.m_doneBefore {
          this.Fail("the scene stopped without completing the moment");
        } else {
          this.Finish();
        }
        return;
      }
      this.LogFraming(player, panam, now);
      if now - this.m_phaseAt > 25.0 {
        this.Fail("the scene still ran after 25 s");
        return;
      }
    }
    this.Schedule(0.1);
  }

  private func Finish() -> Void {
    this.m_completed = true;
    this.Log("the " + PHEAffection.KindName(this.m_kind) + " ended after " + FloatToStringPrec(this.Now() - this.m_phaseAt, 1) + " s; returning control of the same entity.");
    this.m_afterAffectionPending = this.m_kind != 3 && this.m_kind != 5 && this.m_kind != 6;
    this.BeginReturn();
  }

  private func BeginReturn() -> Void {
    this.m_phase = PHEAffection.Idle();
    this.m_generation += 1;
    this.m_returnPending = true;
    this.m_returnPendingSince = this.Now();
    this.m_releaseWarned = false;
    this.Schedule(0.1);
  }

  public func AbortPrivate(actor: EntityID) -> Void {
    if this.m_kind == 6 && Equals(actor, this.m_borrowedID) && this.SuppressesCompanionSpawn() {
      this.DebugAbort();
    }
  }

  private func Fail(reason: String) -> Void {
    this.m_completed = false;
    this.m_afterAffectionPending = false;
    PHELog.Warn(this.GetGameInstance(), "affection", "the " + PHEAffection.KindName(this.m_kind) + " was stopped: " + reason + ".");
    this.SetFactValue(n"phe_affection_abort", 1);
    // Keep the selected kind and go latched until the native abort exit.
    // Clearing them here would misclassify a Tier3 scene as a pre-go hard cut.
    this.BeginReturn();
  }

  public func DebugAbort() -> Void {
    this.SetFactValue(n"phe_affection_abort", 1);
    if this.m_phase != PHEAffection.Idle() { this.Fail("stopped from the console or companion lifecycle"); }
  }
}
