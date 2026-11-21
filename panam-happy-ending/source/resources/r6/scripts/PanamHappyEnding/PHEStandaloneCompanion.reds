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
  private persistent let m_retiringID: EntityID;
  private let m_id: EntityID;
  private let m_actor: wref<ScriptedPuppet>;
  private let m_readyAt: Float;
  private let m_nextSpawn: Float;
  private let m_nextVehicle: Float;
  private let m_roadsideRide: ref<PHERoadsideRide>;
  private let m_follow: ref<AIFollowTargetCommand>;
  private let m_hold: ref<AIHoldPositionCommand>;
  private let m_rotate: ref<AIRotateToCommand>;
  private let m_rotateDeadline: Float;
  private let m_nextRotateAt: Float;
  private let m_staleFollowTicks: Int32;
  private let m_gaze: ref<LookAtAddEvent>;
  private let m_gazeActor: wref<ScriptedPuppet>;
  private let m_mount: ref<AICommand>;
  private let m_mountActor: wref<ScriptedPuppet>;
  private let m_mountID: EntityID;
  private let m_mountVehicle: EntityID;
  private let m_mountBoarding: Bool;
  private let m_mountDeadline: Float;
  private let m_depart: ref<AIMoveToCommand>;
  private let m_departDeadline: Float;
  private let m_departRetryAt: Float;
  private let m_departAttempts: Int32;
  private let m_departContextKnown: Bool;
  private let m_departOrigin: Vector4;
  private let m_departForward: Vector4;
  private let m_departReason: String;
  private let m_departLoggedReason: String;
  private let m_departLogAt: Float;
  private let m_yieldHinted: Bool;
  private let m_roleMode: Int32;
  private let m_borrowed: Bool;
  private let m_borrowOwner: CName;
  private let m_borrowActor: wref<ScriptedPuppet>;
  private let m_epoch: Int32;
  private let m_lastState: String;
  private let m_menuAction: Int32;
  private let m_yielded: Bool;
  private let m_spec: ref<DynamicEntitySpec>;
  private let m_specID: EntityID;
  private let m_specChecked: Bool;
  private let m_specVerified: Bool;
  private persistent let m_suspended: Bool;
  private persistent let m_suspendedID: EntityID;
  private persistent let m_resumeRequested: Bool;
  private persistent let m_waitID: EntityID;
  private persistent let m_waitPosition: Vector4;
  private persistent let m_waitOrientation: Quaternion;
  private persistent let m_waitEligible: Bool;
  private let m_waitRestorePending: Bool;
  private let m_waitRestoreIssued: Bool;
  private let m_waitRestoreFailed: Bool;
  private let m_waitAction: ref<ActionTeleportScriptProxy>;
  private let m_waitActionActor: wref<ScriptedPuppet>;
  private let m_waitActionEpoch: Int32;
  private let m_waitActionDeadline: Float;
  private let m_waitRootMatched: Bool;
  private let m_waitResumeAt: Float;
  private let m_waitResumeTick: Uint32;
  private let m_waitRecoveryDeadline: Float;
  private let m_correctedID: EntityID;
  private let m_listenerRegistered: Bool;
  private persistent let m_nativeAnchorID: EntityID;
  private persistent let m_nativeAnchor: Vector4;
  private persistent let m_nativeAnchorKnown: Bool;
  private let m_storyJournalKnown: Bool;
  private let m_storyJournalReason: String;
  private let m_storyJournalCheckAt: Float;
  private let m_commitmentResumeID: EntityID;
  private let m_commitmentResumeActor: wref<ScriptedPuppet>;
  private let m_commitmentResumeDeadline: Float;
  private let m_homeWakeAction: ref<ActionTeleportScriptProxy>;
  private let m_homeWakeMinute: Int32;
  private let m_homeWakeChecks: Int32;
  private let m_homeWakeWaitUntil: Float;
  private let m_homeWakeTarget: Vector4;
  private let m_homeWakeDeadline: Float;
  private let m_homeFollowPlacement: Bool;
  private let m_nextHomeFollowCheck: Float;
  private let m_homeFollowAttempts: Int32;

  public static func Get(game: GameInstance) -> ref<PHEStandaloneCompanion> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEStandaloneCompanion") as PHEStandaloneCompanion;
  }
  public func UsesStandalone() -> Bool { return !PHEDeps.HasNightCityAllies(); }
  // Read-only proof for retaining an unheard partner line during our own
  // native-activity handoff. It never acquires or releases that activity.
  public func DefersPartnerTalk(id: EntityID) -> Bool {
    if !this.Enabled() || this.Mode() != 1 && this.Mode() != 2
      || !(this.m_yielded && Equals(id, this.m_id) || this.m_suspended && Equals(id, this.m_suspendedID)) { return false; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    return ArraySize(ids) == 1 && Equals(ids[0], id) && entities.IsManaged(id);
  }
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
    this.ClearHomeWakeAction();
    this.m_nextHomeFollowCheck = 0.0;
    this.m_homeFollowAttempts = 0;
    this.m_homeWakeMinute = 0;
    this.m_homeWakeChecks = 0;
    this.m_homeWakeWaitUntil = 0.0;
    this.m_roadsideRide = null;
    this.ReleaseWaitAction(true);
    this.m_epoch += 1;
    this.m_actor = null;
    this.m_follow = null;
    this.m_hold = null;
    this.m_rotate = null;
    this.m_rotateDeadline = 0.0;
    this.m_nextRotateAt = 0.0;
    this.m_staleFollowTicks = 0;
    this.m_gaze = null;
    this.m_gazeActor = null;
    this.ClearMountReceipt();
    this.m_depart = null;
    this.m_departDeadline = 0.0;
    this.ResetWalkOut();
    this.m_yieldHinted = false;
    this.m_roleMode = 0;
    this.m_borrowed = false;
    this.m_borrowActor = null;
    this.m_yielded = false;
    this.m_readyAt = 0.0;
    this.m_specChecked = false;
    this.m_specVerified = false;
    // Native persistence restores a separate spec object. Never treat our old
    // saved reference as a live DES reference in the new session.
    this.m_spec = null;
    this.m_specID = new EntityID();
    this.m_waitRestorePending = this.m_waitEligible && !this.m_suspended;
    this.m_waitRestoreIssued = false;
    this.m_waitRestoreFailed = false;
    this.m_waitActionActor = null;
    this.m_waitActionDeadline = 0.0;
    this.m_waitRootMatched = false;
    this.m_waitResumeAt = 0.0;
    this.m_waitResumeTick = 0u;
    this.m_waitRecoveryDeadline = 0.0;
    this.m_correctedID = new EntityID();
    this.m_listenerRegistered = false;
    this.m_storyJournalKnown = false;
    this.m_storyJournalReason = "";
    this.m_storyJournalCheckAt = 0.0;
    PHEPartner.PreservePendingTowerHandoff(this.GetGameInstance());
    this.EnsureListener();
  }
  private func OnAttach() -> Void { this.EnsureListener(); }
  private func OnDetach() -> Void {
    this.ClearCompanionGaze();
    this.ClearHomeWakeAction();
    this.ReleaseWaitAction(true);
    this.m_waitActionActor = null;
    if this.m_waitRestorePending { this.m_waitRestoreFailed = true; }
    this.m_waitRestorePending = false;
    this.m_waitRestoreIssued = false;
    let entities = GameInstance.GetDynamicEntitySystem();
    if IsDefined(entities) && entities.IsReady() { entities.UnregisterListener(n"phe_owned_companion", this, n"OnOwnedEntity"); }
    this.m_listenerRegistered = false;
  }
  private func EnsureListener() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    if this.m_listenerRegistered || !IsDefined(entities) || !entities.IsReady() { return; }
    entities.UnregisterListener(n"phe_owned_companion", this, n"OnOwnedEntity");
    entities.RegisterListener(n"phe_owned_companion", this, n"OnOwnedEntity");
    this.m_listenerRegistered = true;
  }
  public func OnOwnedEntity(event: ref<DynamicEntityEvent>) -> Void {
    if !Equals(event.GetEventType(), DynamicEntityEventType.Spawned) { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) != 1 || NotEquals(ids[0], event.GetEntityID()) { return; }
    let actor = entities.GetEntity(ids[0]) as ScriptedPuppet;
    if !IsDefined(actor) || actor.GetRecordID() != t"Character.Panam" { return; }
    // This synchronous event observes DES's initial spawn, before a wait
    // correction. A later walking position must not be guessed as its anchor.
    if NotEquals(this.m_correctedID, ids[0]) && !this.InScene(actor) && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor)
      && !IsDefined(GetMountedVehicle(actor)) && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      && !entities.IsTagged(ids[0], n"phe_affection_borrowed_companion")
      && !entities.IsTagged(ids[0], n"phe_partner_dialogue_actor") {
      this.m_nativeAnchorID = ids[0];
      this.m_nativeAnchor = actor.GetWorldPosition();
      this.m_nativeAnchorKnown = true;
    }
    this.TryRestoreWaiting(GetPlayer(this.GetGameInstance()));
  }
  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.m_readyAt = this.Now() + 8.0; this.EnsureListener(); }
  }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    this.ClearCompanionGaze();
    this.ClearHomeWakeAction();
    this.DropHomeWakeLease();
    this.m_roadsideRide = null;
    this.ClearCommitmentReturn();
    if this.m_waitRestorePending {
      this.FailWaitRestore("player detached while a waiting-position restore was pending");
    } else {
      this.ReleaseWaitAction(true);
    }
    this.m_waitActionActor = null;
    this.m_waitRestoreIssued = false;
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
    return this.Enabled() && this.m_storyJournalKnown && this.Free(GetPlayer(this.GetGameInstance()), reservation) && !this.StoryPending()
      && !PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      && !this.m_borrowed && !this.m_yielded && !this.m_suspended
      && ((!this.m_waitRestorePending && !this.m_waitRestoreFailed) || Equals(owner, n"wait_intent")) && this.Mode() != 3 && this.Owns(id)
      && !this.InScene(actor) && !NPCPuppet.IsInCombat(actor) && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor)
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor);
  }
  public func TakeMenuAction() -> Int32 {
    let action = this.m_menuAction;
    this.m_menuAction = 0;
    return action;
  }
  public func QueueAffection(kind: Int32) -> Void {
    if (kind >= 1 && kind <= 4 || kind == 6) && this.m_menuAction == 0 { this.m_menuAction = kind; }
  }
  public func Spawned() -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    return ArraySize(ids) > 0;
  }
  public func Find(out state: String) -> ref<ScriptedPuppet> {
    if !this.Enabled() { state = "companion control switched off"; return null; }
    if this.m_suspended { state = this.m_resumeRequested ? "returning after a native activity" : "yielding to a native Panam activity"; return null; }
    let actor = this.Actor();
    if !IsDefined(actor) { state = this.Spawned() ? "resolving her companion actor" : "not travelling with V"; return null; }
    if actor.IsDead() || ScriptedPuppet.IsDefeated(actor) { state = "down"; return null; }
    if this.Mode() == 3 { state = "leaving"; return null; }
    state = this.Mode() == 2 ? "waiting nearby" : "travelling with V";
    return actor;
  }
  public func Call() -> Bool {
    if !this.Enabled() || !PHEPartner.IsPartner(this.GetGameInstance()) { return false; }
    let following = this.Mode() == 1;
    this.SetMode(1);
    this.CancelWaitRestore();
    this.m_nextSpawn = 0.0;
    if !following { this.m_roleMode = 0; }
    this.State("Panam will join V when the area is ready and gameplay is free.");
    return true;
  }
  public func CallFromPlayer() -> Bool {
    if !this.Call() { return false; }
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if IsDefined(player) && this.NativeCampReturnBlocked(player) {
      PHEDeps.Notify(game, "Leave camp so Panam is out of view. She can join you once you're clear.");
    }
    return true;
  }
  public func WaitHere() -> Bool {
    let actor = this.Actor();
    if !this.Enabled() || !IsDefined(actor) || !this.CanBorrow(actor.GetEntityID(), n"wait_intent") || this.ScenePending() { return false; }
    this.CancelWaitRestore();
    this.SetMode(2);
    this.CheckSpec(actor);
    this.CapturePosition(actor);
    this.ApplyRole();
    return true;
  }
  public func Dismiss() -> Bool {
    if !this.Enabled() { return false; }
    this.SetMode(3);
    this.CancelWaitRestore();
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
    let original: ref<ScriptedPuppet> = this.m_waitActionActor;
    return state + "; mode " + IntToString(this.Mode()) + "; entity " + EntityID.ToDebugString(this.m_id)
      + "; borrowed " + (this.m_borrowed ? "yes" : "no")
      + "; wait record " + (this.m_waitEligible ? EntityID.ToDebugString(this.m_waitID) : "none")
      + "; wait restore " + (this.m_waitRestorePending ? "pending" : this.m_waitRestoreFailed ? "failed; safe recovery pending" : "none")
      + "; waiting pose " + (this.m_waitRootMatched ? "matched" : "unconfirmed")
      + "; wait action " + (IsDefined(this.m_waitAction) ? ToString(this.m_waitAction.GetStatus()) : "released")
      + "; same wait actor " + (IsDefined(original) && Equals(actor, original)
        && this.m_waitActionEpoch == this.m_epoch ? "yes" : "no")
      + "; native anchor " + (this.m_nativeAnchorKnown ? "observed" : "unknown");
  }

  // This diagnostic does not acknowledge, cancel or repair any native owner.
  public func RecoveryStatus() -> String {
    let story = this.NativeStoryReason();
    return "story " + (StrLen(story) > 0 ? story : "none")
      + "; activity yield " + (this.m_yielded ? "yes" : "no")
      + "; yield detail " + (StrLen(this.m_departReason) > 0 ? this.m_departReason : "none")
      + "; suspended " + (this.m_suspended ? "yes" : "no")
      + "; returning " + (this.m_resumeRequested ? "yes" : "no")
      + "; lease " + (this.m_borrowed ? "held" : "none")
      + "; wait " + (this.m_waitRestorePending ? "pending" : this.m_waitRestoreFailed ? "safe recovery pending" : "none")
      + "; roadside ride " + (IsDefined(this.m_roadsideRide) ? this.m_roadsideRide.Status() : "none")
      + "; uninstall " + (this.UninstallReady() ? "actor removed" : "actor or native cleanup still present");
  }

  // Request deletion of only this mod's registered persistent actor. The
  // caller must wait for UninstallReady, then save before removing the files.
  // No story/romance completion or another mod's actor is changed.
  public func PrepareUninstall() -> Bool {
    this.SetMode(3);
    this.CancelWaitRestore();
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    this.DeleteOwnedWhenFree();
    return this.UninstallReady();
  }

  public func UninstallReady() -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() || this.m_borrowed || this.ScenePending()
      || IsDefined(this.m_waitAction) { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) != 0 { return false; }
    let previous: array<EntityID> = [this.m_id, this.m_specID, this.m_suspendedID, this.m_nativeAnchorID];
    for id in previous {
      if EntityID.IsDefined(id) && (entities.IsManaged(id) || entities.IsSpawning(id)
        || IsDefined(GameInstance.FindEntityByID(this.GetGameInstance(), id))
        || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(id)) { return false; }
    }
    return true;
  }

  // A creation-time spec may update DES directly during this runtime only.
  // Saved waiting coordinates are independent of that optional live alias.
  private func CheckSpec(actor: ref<ScriptedPuppet>) -> Void {
    if this.m_specChecked || !IsDefined(actor) || this.m_borrowed || this.ScenePending() || this.InScene(actor) { return; }
    this.m_specChecked = true;
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(this.m_spec) || NotEquals(this.m_specID, actor.GetEntityID()) || !entities.IsManaged(this.m_specID) {
      return;
    }
    let tag = n"phe_owned_spec_probe";
    if entities.IsTagged(this.m_specID, tag) { entities.UnassignTag(this.m_specID, tag); }
    let tags = this.m_spec.tags;
    if ArrayContains(tags, tag) { return; }
    entities.AssignTag(this.m_specID, tag);
    tags = this.m_spec.tags;
    let added = entities.IsTagged(this.m_specID, tag) && ArrayContains(tags, tag);
    entities.UnassignTag(this.m_specID, tag);
    tags = this.m_spec.tags;
    this.m_specVerified = added && !entities.IsTagged(this.m_specID, tag) && !ArrayContains(tags, tag);
    PHELog.Info(this.GetGameInstance(), "companion placement", "retained spawn spec "
      + (this.m_specVerified ? "verified" : "unavailable") + " for " + EntityID.ToDebugString(this.m_specID) + ".");
  }

  private func CapturePosition(actor: ref<ScriptedPuppet>) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(actor) || !PHEConfig.Get(this.GetGameInstance()).preserveCompanionPosition
      && !PHEConfig.Get(this.GetGameInstance()).nativeActorCoordination || this.m_waitRestorePending || this.m_waitRestoreFailed
      || this.m_borrowed || this.m_suspended || this.m_yielded || IsDefined(this.m_depart) || this.ScenePending()
      || this.InScene(actor) || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || !IsDefined(player) || player.IsInCombat()
      || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) { return; }
    if this.Mode() == 2 && PHEConfig.Get(this.GetGameInstance()).preserveCompanionPosition {
      this.m_waitID = actor.GetEntityID();
      this.m_waitPosition = actor.GetWorldPosition();
      this.m_waitOrientation = actor.GetWorldOrientation();
      this.m_waitEligible = true;
    }
    if this.m_specVerified && Equals(actor.GetEntityID(), this.m_specID) {
      this.m_spec.position = actor.GetWorldPosition();
      this.m_spec.orientation = actor.GetWorldOrientation();
      this.m_nativeAnchorID = this.m_specID;
      this.m_nativeAnchor = this.m_spec.position;
      this.m_nativeAnchorKnown = true;
    }
  }
  private func CancelWaitRestore() -> Void {
    this.ReleaseWaitAction(true);
    this.m_waitActionActor = null;
    this.m_waitRestorePending = false;
    this.m_waitRestoreIssued = false;
    this.m_waitRestoreFailed = false;
    this.m_waitEligible = false;
    this.m_waitActionDeadline = 0.0;
    this.m_waitRootMatched = false;
    this.m_waitResumeAt = 0.0;
    this.m_waitResumeTick = 0u;
    this.m_waitRecoveryDeadline = 0.0;
  }
  private func RearmWaitingReceipt() -> Void {
    this.ReleaseWaitAction(true);
    this.m_waitActionActor = null;
    this.m_waitRestorePending = this.m_waitEligible;
    this.m_waitRestoreIssued = false;
    this.m_waitRestoreFailed = false;
    this.m_waitActionEpoch = this.m_epoch;
    this.m_waitActionDeadline = 0.0;
    this.m_waitRootMatched = false;
    this.m_waitResumeAt = 0.0;
    this.m_waitResumeTick = 0u;
    this.m_waitRecoveryDeadline = 0.0;
  }
  private func WaitActionActive() -> Bool {
    if !IsDefined(this.m_waitAction) { return false; }
    let state = this.m_waitAction.GetStatus();
    return Equals(state, gameEActionStatus.STATUS_BOUND) || Equals(state, gameEActionStatus.STATUS_READY)
      || Equals(state, gameEActionStatus.STATUS_PROGRESS);
  }
  private func ReleaseWaitAction(cancel: Bool) -> Void {
    // Terminal actions are released, never stopped again. Keep all ownership
    // native and transient so no Lua handle outlives the attached game world.
    if cancel && this.WaitActionActive() && IsDefined(this.m_waitActionActor)
      && this.m_waitActionActor.IsAttached() && this.m_waitActionEpoch == this.m_epoch {
      this.m_waitAction.Stop();
    }
    this.m_waitAction = null;
  }
  private func FailWaitRestore(reason: String) -> Void {
    this.ReleaseWaitAction(true);
    this.m_waitRestorePending = false;
    this.m_waitRestoreIssued = false;
    this.m_waitRestoreFailed = true;
    this.m_waitRootMatched = false;
    this.m_waitRecoveryDeadline = this.Now() + 2.0;
    // Preserve the saved receipt until a free exact-ID recovery or explicit
    // new intent. A native story still gets its yield check on every tick.
    PHELog.Warn(this.GetGameInstance(), "companion placement", reason + "; stopped without replacing the actor or changing the saved wait point.");
    PHEDeps.Notify(this.GetGameInstance(), "Panam's waiting position could not be restored. She will follow when her original actor is free; Call Panam chooses a new follow intent.");
  }
  private func WaitRestoreContextUnavailable(reason: String) -> Void {
    if this.m_waitRestoreIssued {
      this.FailWaitRestore(reason);
      return;
    }
    // The post-load scene/room inspection can settle after the actor's pose
    // has resolved. Nothing has moved yet: keep the exact saved Wait receipt,
    // but require fresh stable-AI evidence once the native context is ready.
    this.m_waitRootMatched = false;
    this.m_waitResumeAt = 0.0;
    this.m_waitResumeTick = 0u;
    this.m_waitRecoveryDeadline = 0.0;
  }

  private func RecoverWaitingIntent(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !this.m_waitRestorePending && !this.m_waitRestoreFailed { return; }
    if this.m_waitRecoveryDeadline <= 0.0 { this.m_waitRecoveryDeadline = this.Now() + 30.0; }
    if this.Now() < this.m_waitRecoveryDeadline { return; }
    // This is a change of our own movement intent, never a late teleport or
    // proof of successful restoration. Unknown/replaced identities stay quiet.
    let original: ref<ScriptedPuppet> = this.m_waitActionActor;
    if !IsDefined(actor) || NotEquals(actor.GetEntityID(), this.m_waitID)
      || IsDefined(original) && (NotEquals(actor, original) || this.m_waitActionEpoch != this.m_epoch)
      || this.m_borrowed || this.m_suspended || this.m_yielded || this.ScenePending() || this.StoryPending()
      || this.InScene(actor) || this.MountBusy(actor) || IsDefined(GetMountedVehicle(actor))
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || !this.Free(player) || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) { return; }
    this.CancelWaitRestore();
    this.SetMode(1);
    this.m_roleMode = 0;
    PHELog.Warn(this.GetGameInstance(), "companion placement", "saved waiting pose was not restored; resumed Follow from the original actor's current position without moving its root.");
    PHEDeps.Notify(this.GetGameInstance(), "Panam's saved waiting spot was unavailable. She is resuming Follow from here.");
  }
  private func BehindCamera(position: Vector4) -> Bool {
    let camera = GameInstance.GetCameraSystem(this.GetGameInstance());
    let transform: Transform;
    if !camera.GetActiveCameraWorldTransform(transform) { return false; }
    let cameraPosition = Transform.GetPosition(transform);
    let offset = position + new Vector4(0.0, 0.0, 1.0, 0.0) - cameraPosition;
    return Vector4.Length(offset) >= 3.0 && Vector4.Dot(Vector4.Normalize(offset), camera.GetActiveCameraForward()) < -0.5;
  }
  // The simulation delay queue is paused at the loading-screen continue gate.
  // CET can queue the owned native movement action at that gate. The action
  // runs when native AI resumes; its actual pose must then remain stable.
  public func PollLoadingPlacement() -> Void {
    if (!this.m_waitRestorePending && !this.m_waitRestoreFailed) || !this.UsesStandalone() { return; }
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) { return; }
    let state = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(state) { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return; }
    this.EnsureListener();
    this.RefreshStoryEligibility();
    this.TryRestoreWaiting(player);
  }
  private func TryRestoreWaiting(player: ref<PlayerPuppet>) -> Void {
    if !this.m_waitRestorePending {
      if this.m_waitRestoreFailed && (!this.Enabled() || !PHEConfig.Get(this.GetGameInstance()).preserveCompanionPosition) {
        this.CancelWaitRestore();
      }
      return;
    }
    if !this.Enabled() || !PHEConfig.Get(this.GetGameInstance()).preserveCompanionPosition || this.Mode() != 0 && this.Mode() != 2 {
      this.CancelWaitRestore(); return;
    }
    if this.m_suspended || this.m_borrowed || this.ScenePending() || this.StoryPending() {
      this.WaitRestoreContextUnavailable("another companion activity owns the waiting actor"); return;
    }
    let actor = this.Actor();
    let original: ref<ScriptedPuppet> = this.m_waitActionActor;
    if !IsDefined(actor) || !actor.IsAttached() || !IsDefined(player) {
      this.WaitRestoreContextUnavailable("the original waiting actor or player detached");
      return;
    }
    if NotEquals(actor.GetEntityID(), this.m_waitID)
      || IsDefined(original) && (NotEquals(actor, original) || this.m_waitActionEpoch != this.m_epoch) {
      this.FailWaitRestore("saved waiting actor or session no longer matches"); return;
    }
    if actor.IsDead() || player.IsDead() || ScriptedPuppet.IsDefeated(actor) {
      this.FailWaitRestore("the original waiting actor or player is no longer alive and available"); return;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) { this.WaitRestoreContextUnavailable("waiting-position movement lost its player state"); return; }
    let tier = board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier);
    let loading = tier == 0;
    let home = tier == 2 && PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player, true);
    let sceneSystem = GameInstance.GetSceneSystem(this.GetGameInstance());
    if !IsDefined(sceneSystem) { this.WaitRestoreContextUnavailable("waiting-position movement lost its scene inspection"); return; }
    let scene = sceneSystem.GetScriptInterface();
    if !IsDefined(scene) || !entities.IsManaged(this.m_waitID) || !entities.IsSpawned(this.m_waitID)
      || tier != 0 && tier != 1 && !home || scene.IsEntityInDialogue(player.GetEntityID())
      || this.InScene(actor) || NPCPuppet.IsInCombat(actor)
      || player.IsInCombat() || IsDefined(GetMountedVehicle(actor)) || IsDefined(GetMountedVehicle(player)) || this.MountBusy(actor)
      || entities.IsTagged(this.m_waitID, n"phe_affection_borrowed_companion")
      || entities.IsTagged(this.m_waitID, n"phe_partner_dialogue_actor")
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(player)
      || StrLen(PHECompanion.Get(this.GetGameInstance()).ExternalModActivityReason()) > 0
      || !loading && StrLen(PHECompanion.Get(this.GetGameInstance()).NativePanamActivityReason(player)) > 0 {
      this.WaitRestoreContextUnavailable("waiting-position movement lost its safe native context"); return;
    }
    let ai = actor.GetAIControllerComponent();
    if !IsDefined(ai) { return; }
    if !IsDefined(this.m_waitActionActor) {
      this.m_waitActionActor = actor;
      this.m_waitActionEpoch = this.m_epoch;
    }
    let position = actor.GetWorldPosition();
    let facing = Quaternion.ToEulerAngles(actor.GetWorldOrientation());
    let savedFacing = Quaternion.ToEulerAngles(this.m_waitOrientation);
    let facingMatches = AbsF(AngleNormalize180(facing.Yaw - savedFacing.Yaw)) <= 2.0
      && AbsF(AngleNormalize180(facing.Pitch - savedFacing.Pitch)) <= 2.0
      && AbsF(AngleNormalize180(facing.Roll - savedFacing.Roll)) <= 2.0;
    let poseMatches = Vector4.Distance(position, this.m_waitPosition) <= 0.15 && facingMatches;
    if this.m_waitRestoreIssued {
      if !loading && ai.GetUpdateTickCount() > 0u && this.m_waitActionDeadline <= 0.0 { this.m_waitActionDeadline = this.Now() + 5.0; }
      let actionState = this.m_waitAction.GetStatus();
      if Equals(actionState, gameEActionStatus.STATUS_FAILURE) || Equals(actionState, gameEActionStatus.STATUS_INVALID) {
        this.FailWaitRestore("native waiting-position action failed"); return;
      }
      if !Equals(actionState, gameEActionStatus.STATUS_COMPLETE) {
        if !loading && (GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8)
          || !this.BehindCamera(this.m_waitPosition)) {
          this.FailWaitRestore("native waiting-position action was still pending in visible gameplay"); return;
        }
        if this.m_waitActionDeadline > 0.0 && this.Now() >= this.m_waitActionDeadline {
          this.FailWaitRestore("native waiting-position action exceeded its resumed gameplay deadline");
        }
        return;
      }
      if !poseMatches { this.FailWaitRestore("completed native action did not reach the recorded waiting pose"); return; }
    }
    if poseMatches {
      if !this.m_waitRootMatched {
        this.m_waitRootMatched = true;
        PHELog.Info(this.GetGameInstance(), "companion placement", "recorded waiting pose matches " + EntityID.ToDebugString(this.m_waitID) + "; awaiting resumed AI confirmation.");
      }
      if loading || ai.GetUpdateTickCount() == 0u { return; }
      if this.m_waitResumeAt <= 0.0 {
        this.m_waitResumeAt = this.Now();
        this.m_waitResumeTick = ai.GetUpdateTickCount();
        return;
      }
      if ai.GetUpdateTickCount() < this.m_waitResumeTick {
        this.m_waitResumeAt = this.Now();
        this.m_waitResumeTick = ai.GetUpdateTickCount();
        return;
      }
      if this.Now() - this.m_waitResumeAt < 1.0 || ai.GetUpdateTickCount() - this.m_waitResumeTick < 2u { return; }
      this.ReleaseWaitAction(false);
      this.m_waitRestorePending = false;
      this.m_waitRestoreIssued = false;
      this.m_waitRestoreFailed = false;
      if this.Mode() == 2 && this.Free(player) {
        this.m_roleMode = 0;
        this.ApplyRole();
      }
      PHELog.Info(this.GetGameInstance(), "companion placement", "saved waiting position, orientation and original actor confirmed after AI resumed for " + EntityID.ToDebugString(this.m_waitID) + "; native action released.");
      return;
    }
    this.m_waitRootMatched = false;
    this.m_waitResumeAt = 0.0;
    this.m_waitResumeTick = 0u;
    if !loading && (GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8)
      || !this.BehindCamera(this.m_waitPosition)) { return; }
    let ground = GameInstance.GetAINavigationSystem(this.GetGameInstance()).FindPointInSphereForCharacter(this.m_waitPosition, 0.4, actor);
    if !Equals(ground.status, worldNavigationRequestStatus.OK) || Vector4.Distance(ground.point, this.m_waitPosition) > 0.35 { return; }
    this.m_waitRestoreIssued = true;
    this.m_correctedID = this.m_waitID;
    this.m_waitAction = new ActionTeleportScriptProxy();
    this.m_waitAction.Bind(actor);
    if !this.m_waitAction.Setup(this.m_waitPosition, savedFacing.Yaw, true) {
      this.FailWaitRestore("native waiting-position action rejected its target"); return;
    }
    this.m_waitAction.Launch();
    PHELog.Info(this.GetGameInstance(), "companion placement", "queued one exact-ID native waiting-position action "
      + (loading ? "during loading" : "outside camera view") + "; no root setter or replacement actor.");
  }
  public func Borrow(id: EntityID, owner: CName) -> Bool {
    let actor = this.Actor();
    if !IsDefined(actor) || !this.CanBorrow(id, owner)
      || this.Mode() == 3 || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || (NotEquals(owner, n"affection") && NotEquals(owner, n"presentation")
        && NotEquals(owner, n"before_we_go") && NotEquals(owner, n"h10_wake")) { return false; }
    this.CancelWaitRestore();
    this.ClearCompanionGaze();
    this.StopCommands(actor);
    AIHumanComponent.SetCurrentRole(actor, new AINoRole());
    this.m_roleMode = 0;
    this.m_borrowed = true;
    this.m_borrowOwner = owner;
    this.m_borrowActor = actor;
    return true;
  }
  public func HasLease(id: EntityID, owner: CName) -> Bool {
    let actor = this.Actor();
    let original: ref<ScriptedPuppet> = this.m_borrowActor;
    return this.m_borrowed && Equals(owner, this.m_borrowOwner) && IsDefined(actor) && IsDefined(original)
      && Equals(actor, original) && Equals(actor.GetEntityID(), id) && Equals(id, this.m_id);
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
  private func HasH10WakeRequest(expected: EntityID, wakeMinute: Int32) -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !this.Enabled() || this.Mode() != 1 || !config.homeNights || !config.partnerTalk
      || !PHEActivities.Get(game).HasH10BedWake(wakeMinute / 1440 + 1, expected) { return false; }
    let current = this.Actor();
    return !IsDefined(current) || Equals(current.GetEntityID(), expected);
  }

  private func H10WakeContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() || actor.IsDead()
      || ScriptedPuppet.IsDefeated(actor) || !IsDefined(actor.GetAIControllerComponent())
      || !this.m_storyJournalKnown || this.StoryPending()
      || this.ScenePending() || this.m_yielded || this.m_suspended
      || !PHEActivities.AtHome(player) || !this.Free(player) || this.InScene(actor)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor) || IsDefined(GetMountedVehicle(actor))
      || this.MountBusy(actor) || PHEVoice.Get(game).IsBusy()
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor) { return false; }
    return !this.ForeignPanamNear(player, this.ResidentRadius());
  }

  private func StartHomeFollowPlacement(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if this.Mode() != 1 || this.Now() < this.m_nextHomeFollowCheck { return false; }
    this.m_nextHomeFollowCheck = this.Now() + 2.0;
    if !PHEActivities.AtHome(player) {
      this.m_homeFollowAttempts = 0;
      return false;
    }
    if this.m_homeFollowAttempts >= 3 || Vector4.Length2D(actor.GetVelocity()) > 0.2 { return false; }
    let id = actor.GetEntityID();
    if !this.H10WakeContext(player, actor) || !this.CanBorrow(id, n"h10_wake") { return false; }
    let target: Vector4;
    if !PHEHomeArea.Get(this.GetGameInstance()).FindFollowLanding(player, actor, target)
      || !this.Borrow(id, n"h10_wake") { return false; }

    this.m_homeFollowPlacement = true;
    this.m_homeFollowAttempts += 1;
    this.m_nextHomeFollowCheck = this.Now() + 15.0;
    let action = new ActionTeleportScriptProxy();
    action.Bind(actor);
    this.m_homeWakeAction = action;
    let direction = player.GetWorldPosition() - target;
    direction.Z = 0.0;
    let facing = Quaternion.ToEulerAngles(Quaternion.BuildFromDirectionVector(Vector4.Normalize(direction)));
    if !action.Setup(target, facing.Yaw, true) {
      this.FinishHomeWakePlacement(actor, false);
      return false;
    }
    this.m_homeWakeTarget = target;
    this.m_homeWakeDeadline = this.Now() + 5.0;
    action.Launch();
    PHELog.Info(this.GetGameInstance(), "companion placement", "H10 Follow: queued a connected-floor arrival for " + EntityID.ToDebugString(id) + ".");
    return true;
  }

  private func CanControlH10SleepActor(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !this.Enabled() || this.Mode() != 1 || !this.m_yielded || this.m_borrowed || this.m_suspended
      || this.m_resumeRequested || this.m_waitRestorePending || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || !this.m_storyJournalKnown || this.StoryPending() || this.ScenePending()
      || PHEActivities.Get(game).ReservesNativeActor() || PHEVoice.Get(game).IsBusy()
      || StrLen(PHECompanion.Get(game).ExternalModActivityReason()) > 0
      || GameInstance.GetQuestsSystem(game).GetFact(n"mq055_02_megabuilding_panam_active") > 0 { return false; }

    if !IsDefined(player) || !IsDefined(actor) || NotEquals(actor, this.Actor()) || !actor.IsAttached() || actor.IsDead()
      || ScriptedPuppet.IsDefeated(actor) || this.InScene(actor) || this.ForeignPanamNear(player, this.ResidentRadius())
      || player.IsDead() || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor) { return false; }
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    return !scenes.IsEntityInDialogue(actor.GetEntityID());
  }

  // Called from native bed progress while its screen covers the room. Use the
  // existing yield so the normal Follow role can resume when V gets up.
  public func StageH10WakeUnderSleepScreen(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, out target: Vector4) -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !config.homeNights || !config.partnerTalk || !PHEActivities.AtHome(player)
      || !this.CanControlH10SleepActor(player, actor) { return false; }
    let ai = actor.GetAIControllerComponent();
    let teleport = GameInstance.GetTeleportationFacility(game);
    if !IsDefined(ai) || !IsDefined(teleport) { return false; }
    let plan = PHEHomeArea.Get(game).FindWakePlacement(player, actor, target, true);
    if NotEquals(plan, PHEHomeWakePlacement.Ready) {
      let reason = "the planner could not confirm a safe placement";
      if Equals(plan, PHEHomeWakePlacement.Normal) { reason = "the companion can retain ordinary placement"; }
      if Equals(plan, PHEHomeWakePlacement.FloorUnresolved) { reason = "the original companion's navigation floor is unconfirmed"; }
      PHELog.Trace(game, "companion placement", "H10 sleep: placement skipped because " + reason + ".");
      return false;
    }

    let facing = player.GetWorldPosition() - target;
    facing.Z = 0.0;
    let rotation = Quaternion.ToEulerAngles(Quaternion.BuildFromDirectionVector(Vector4.Normalize(facing)));
    if IsDefined(this.m_hold) {
      ai.CancelCommand(this.m_hold);
      this.m_hold = null;
    }
    teleport.Teleport(actor, target, rotation);
    return true;
  }

  public func FinishH10SleepScreenPlacement(actor: ref<ScriptedPuppet>, expected: EntityID, target: Vector4) -> Void {
    let game = this.GetGameInstance();
    let id = EntityID.ToDebugString(expected);
    if !IsDefined(actor) || NotEquals(actor.GetEntityID(), expected) || NotEquals(actor, this.Actor()) || !actor.IsAttached() {
      PHELog.Info(game, "companion placement", "H10 sleep: original companion " + id + " was unavailable at popup close.");
      return;
    }
    let result = "H10 sleep: native move for " + id + " did not confirm arrival by popup close.";
    if Vector4.Distance(actor.GetWorldPosition(), target) <= 0.25 {
      result = "H10 sleep: confirmed " + id + " on the connected room floor before wake-up.";
    }
    PHELog.Info(game, "companion placement", result);
    let player = GetPlayer(game);
    let ai = actor.GetAIControllerComponent();
    if IsDefined(ai) && !IsDefined(this.m_hold) && this.CanControlH10SleepActor(player, actor) {
      this.HoldForActivity(ai);
    }
  }

  // Returns true only while this wake should hold its first spoken line.
  public func PrepareH10Wake(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, expected: EntityID, wakeMinute: Int32) -> Bool {
    if IsDefined(this.m_homeWakeAction) { return this.HasLease(expected, n"h10_wake"); }
    if wakeMinute != this.m_homeWakeMinute {
      this.m_homeWakeMinute = wakeMinute;
      this.m_homeWakeChecks = 0;
      this.m_homeWakeWaitUntil = 0.0;
    }
    if this.m_homeWakeChecks >= 3 || !this.HasH10WakeRequest(expected, wakeMinute) { return false; }
    let game = this.GetGameInstance();
    if !IsDefined(actor) || NotEquals(actor, this.Actor()) || NotEquals(actor.GetEntityID(), expected)
      || !this.H10WakeContext(player, actor) || !this.CanBorrow(expected, n"h10_wake") {
      let now = this.Now();
      if this.m_homeWakeWaitUntil <= 0.0 { this.m_homeWakeWaitUntil = now + 10.0; }
      if now < this.m_homeWakeWaitUntil { return true; }
      this.m_homeWakeChecks = 3;
      PHELog.Info(game, "companion placement", "H10 wake: the original companion did not become available for safe placement.");
      return false;
    }

    this.m_homeWakeWaitUntil = 0.0;
    let target: Vector4;
    let plan = PHEHomeArea.Get(game).FindWakePlacement(player, actor, target);
    this.m_homeWakeChecks += 1;
    if Equals(plan, PHEHomeWakePlacement.Retry) || Equals(plan, PHEHomeWakePlacement.FloorUnresolved) {
      if this.m_homeWakeChecks < 3 { return true; }
      let reason = "H10 wake: no safe off-camera recovery point was confirmed.";
      if Equals(plan, PHEHomeWakePlacement.FloorUnresolved) {
        reason = "H10 wake: the original companion's root did not resolve to its own navigation floor.";
      }
      PHELog.Info(game, "companion placement", reason);
      return false;
    }
    this.m_homeWakeChecks = 3;
    if NotEquals(plan, PHEHomeWakePlacement.Ready) || !this.Borrow(expected, n"h10_wake") { return false; }

    let facing = player.GetWorldPosition() - target;
    facing.Z = 0.0;
    let orientation = Quaternion.BuildFromDirectionVector(Vector4.Normalize(facing));
    let yaw = Quaternion.ToEulerAngles(orientation).Yaw;
    let action = new ActionTeleportScriptProxy();
    action.Bind(actor);
    this.m_homeWakeAction = action;
    if !action.Setup(target, yaw, true) {
      this.FinishHomeWakePlacement(actor, false);
      return false;
    }
    this.m_homeWakeTarget = target;
    this.m_homeWakeDeadline = this.Now() + 4.0;
    action.Launch();
    PHELog.Info(game, "companion placement", "H10 wake: queued one off-camera native recovery for " + EntityID.ToDebugString(expected) + ".");
    return true;
  }

  private func ClearHomeWakeAction() -> Void {
    let original: ref<ScriptedPuppet> = this.m_borrowActor;
    if IsDefined(this.m_homeWakeAction) && IsDefined(original) && original.IsAttached() {
      let state = this.m_homeWakeAction.GetStatus();
      if Equals(state, gameEActionStatus.STATUS_BOUND) || Equals(state, gameEActionStatus.STATUS_READY)
        || Equals(state, gameEActionStatus.STATUS_PROGRESS) { this.m_homeWakeAction.Stop(); }
    }
    this.m_homeWakeAction = null;
    this.m_homeFollowPlacement = false;
  }

  private func DropHomeWakeLease() -> Void {
    if NotEquals(this.m_borrowOwner, n"h10_wake") { return; }
    this.m_borrowed = false;
    this.m_borrowOwner = n"";
    this.m_borrowActor = null;
  }

  private func FinishHomeWakePlacement(original: ref<ScriptedPuppet>, placed: Bool, opt preempted: Bool) -> Void {
    let followPlacement = this.m_homeFollowPlacement;
    this.ClearHomeWakeAction();
    if followPlacement {
      this.DropHomeWakeLease();
      let result = "H10 Follow: the native action ended without confirming arrival.";
      if placed {
        this.m_homeFollowAttempts = 0;
        result = "H10 Follow: the original companion's root matched the checked landing point.";
      }
      if preempted {
        result = "H10 Follow: the pending arrival was cancelled when its context changed.";
      }
      PHELog.Info(this.GetGameInstance(), "companion placement", result);
      return;
    }
    // An absent or replaced actor cannot receive a successful lease return.
    if !IsDefined(original) || NotEquals(this.Actor(), original) { this.DropHomeWakeLease(); }
    if IsDefined(original) && Equals(this.m_borrowOwner, n"h10_wake") {
      this.Release(original.GetEntityID(), n"h10_wake");
    }
    let result = "H10 wake: recovery ended without a confirmed placement. The morning retains its ordinary flow.";
    if placed { result = "H10 wake: confirmed the original Panam at the reachable room position."; }
    PHELog.Info(this.GetGameInstance(), "companion placement", result);
  }

  private func ServiceHomeWakePlacement(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(this.m_homeWakeAction) { return; }
    let original: ref<ScriptedPuppet> = this.m_borrowActor;
    if !IsDefined(original) || !this.HasLease(original.GetEntityID(), n"h10_wake")
      || this.m_homeFollowPlacement && (!this.Enabled() || this.Mode() != 1
        || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor())
      || !this.m_homeFollowPlacement && !this.HasH10WakeRequest(original.GetEntityID(), this.m_homeWakeMinute)
      || !this.H10WakeContext(player, original) {
      this.FinishHomeWakePlacement(original, false, true);
      return;
    }
    let state = this.m_homeWakeAction.GetStatus();
    if Equals(state, gameEActionStatus.STATUS_COMPLETE) {
      this.FinishHomeWakePlacement(original, Vector4.Distance(original.GetWorldPosition(), this.m_homeWakeTarget) <= 0.25);
      return;
    }
    if Equals(state, gameEActionStatus.STATUS_FAILURE) || Equals(state, gameEActionStatus.STATUS_INVALID)
      || this.Now() >= this.m_homeWakeDeadline {
      this.FinishHomeWakePlacement(original, false);
      return;
    }
    if this.m_homeFollowPlacement && !PHEHomeArea.FollowLandingClear(player, original, this.m_homeWakeTarget)
      || !this.m_homeFollowPlacement && !PHEHomeArea.WakePointClear(player, original, this.m_homeWakeTarget) {
      this.FinishHomeWakePlacement(original, false, true);
    }
  }

  public func StartDoorLead(actor: ref<ScriptedPuppet>, destination: Vector4) -> Bool {
    let id = actor.GetEntityID();
    if !this.CanLeadToDoor(actor) || !this.Borrow(id, n"before_we_go") { return false; }
    this.m_depart = this.RequestWalk(actor, destination, true);
    if !IsDefined(this.m_depart) {
      this.Release(id, n"before_we_go");
      return false;
    }
    return true;
  }
  public func CanLeadToDoor(actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(actor) && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor)
      && IsDefined(actor.GetAIControllerComponent()) && this.Mode() == 1 && !this.ScenePending()
      && this.CanBorrow(actor.GetEntityID(), n"before_we_go");
  }
  public func DoorLeadCanContinue(actor: ref<ScriptedPuppet>) -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    return IsDefined(actor) && this.HasLease(actor.GetEntityID(), n"before_we_go") && this.Mode() == 1
      && this.Free(player) && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor) && !actor.IsDead()
      && !ScriptedPuppet.IsDefeated(actor) && !this.InScene(actor) && !this.ScenePending() && !this.StoryPending()
      && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor)
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor);
  }
  public func DoorLeadMoving(actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(this.m_depart) || !IsDefined(actor.GetAIControllerComponent()) { return false; }
    let state = actor.GetAIControllerComponent().GetCommandState(this.m_depart);
    return Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing);
  }
  public func StopDoorLead(id: EntityID) -> Void {
    if !this.m_borrowed || NotEquals(this.m_borrowOwner, n"before_we_go") || NotEquals(id, this.m_id) { return; }
    let actor: ref<ScriptedPuppet> = this.m_borrowActor;
    if IsDefined(actor) && Equals(actor.GetEntityID(), id) {
      let ai = actor.GetAIControllerComponent();
      if IsDefined(ai) && IsDefined(this.m_depart) { ai.CancelCommand(this.m_depart); }
    }
    this.m_depart = null;
    this.Release(id, n"before_we_go");
  }
  public func Recover() -> Void {
    if !this.m_borrowed || this.ScenePending() { return; }
    if Equals(this.m_borrowOwner, n"h10_wake") && IsDefined(this.m_homeWakeAction) { return; }
    if Equals(this.m_borrowOwner, n"before_we_go") {
      if PHEActivities.Get(this.GetGameInstance()).BeforeWeGoWalking(this.m_id) { return; }
      if this.AbandonLostLease(this.m_id, n"before_we_go") { return; }
    }
    let actor = this.Actor();
    let original: ref<ScriptedPuppet> = this.m_borrowActor;
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(actor) || !IsDefined(original) || NotEquals(actor, original)
      || NotEquals(actor.GetEntityID(), this.m_id) || this.InScene(actor)
      || PHEAffection.Get(this.GetGameInstance()).OwnsBorrowedEntity(this.m_id)
      || PHEPartnerPresentation.Get(this.GetGameInstance()).OwnsBorrowedEntity(this.m_id)
      || entities.IsTagged(this.m_id, n"phe_affection_borrowed_companion")
      || entities.IsTagged(this.m_id, n"phe_partner_dialogue_actor")
      || this.MountBusy(actor) || IsDefined(GetMountedVehicle(actor))
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) { return; }
    this.m_borrowed = false;
    this.m_borrowActor = null;
    this.m_borrowOwner = n"";
    this.m_roleMode = 0;
    this.State("Recovered the exact original companion lease after both scene owners released it.");
    this.ApplyRole();
  }
  // Losing an actor is a failed lease, never a successful same-actor return.
  public func AbandonLostLease(id: EntityID, owner: CName) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !this.m_borrowed || NotEquals(id, this.m_id) || NotEquals(owner, this.m_borrowOwner)
      || !entities.IsReady() || entities.IsManaged(id) || entities.IsSpawning(id)
      || IsDefined(GameInstance.FindEntityByID(this.GetGameInstance(), id))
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
  private func ClearMountReceipt() -> Void {
    this.m_mount = null;
    this.m_mountActor = null;
    this.m_mountID = new EntityID();
    this.m_mountVehicle = new EntityID();
    this.m_mountDeadline = 0.0;
    this.m_mountBoarding = false;
  }
  private func TrackMount(actor: ref<ScriptedPuppet>, vehicle: ref<VehicleObject>, command: ref<AICommand>, boarding: Bool) -> Void {
    this.m_mount = command;
    this.m_mountActor = actor;
    this.m_mountID = actor.GetEntityID();
    this.m_mountVehicle = vehicle.GetEntityID();
    this.m_mountBoarding = boarding;
    this.m_mountDeadline = this.Now() + 20.0;
  }
  private func ServiceMountCommand(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !IsDefined(this.m_mount) { return; }
    let original: ref<ScriptedPuppet> = this.m_mountActor;
    if !IsDefined(actor) || !IsDefined(original) || !IsDefined(player) { return; }
    if NotEquals(actor, original) || NotEquals(actor.GetEntityID(), this.m_mountID) {
      // A replacement does not inherit the previous actor's command authority.
      this.ClearMountReceipt();
      this.State("Discarded a vehicle command receipt whose original actor no longer matches; no actor was commanded.");
      return;
    }
    let game = this.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(entities) || !entities.IsReady() || !entities.IsManaged(this.m_mountID) || !this.Owns(this.m_mountID)
      || !actor.IsAttached() || this.m_borrowed || this.InScene(actor) || this.ScenePending()
      || actor.IsDead() || player.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || NPCPuppet.IsInCombat(actor) || player.IsInCombat() || !IsDefined(board)
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) > 2 { return; }
    let ai = actor.GetAIControllerComponent();
    let target = GameInstance.FindEntityByID(game, this.m_mountVehicle) as VehicleObject;
    if !IsDefined(ai) { return; }
    let mounted = GetMountedVehicle(actor);
    if IsDefined(mounted) && AbsF(mounted.GetCurrentSpeed()) > 0.5 { return; }
    if !IsDefined(mounted) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor) { return; }
    let state = ai.GetCommandState(this.m_mount);
    let active = Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing);
    let current = GetMountedVehicle(player);
    // Occupancy is authoritative while V shares the ride. Do not cancel an
    // active mount animation merely because a stopped shared ride lasted long.
    if active && this.Enabled() && this.Mode() == 1 && this.m_mountBoarding
      && IsDefined(mounted) && Equals(mounted.GetEntityID(), this.m_mountVehicle)
      && IsDefined(current) && Equals(current.GetEntityID(), this.m_mountVehicle) { return; }
    let changed = false;
    if this.m_mountBoarding && (!this.Enabled() || this.Mode() != 1
      || !PHEConfig.Get(game).vehicleBoarding || !IsDefined(current)
      || NotEquals(current.GetEntityID(), this.m_mountVehicle)) { changed = true; }
    if active && !changed && this.Now() < this.m_mountDeadline { return; }
    if active { ai.CancelCommand(this.m_mount); }
    // Release only this receipt's target vehicle, not a later reservation made
    // by another owner through AIHumanComponent.ReleaseReservedSeat().
    if this.m_mountBoarding && IsDefined(target) {
      let vehicleAI = target.GetAIComponent();
      if IsDefined(vehicleAI) { vehicleAI.ReleaseSeatReservedBy(this.m_mountID); }
    }
    this.ClearMountReceipt();
    this.m_roleMode = 0;
    this.m_nextVehicle = this.Now() + 5.0;
    if active {
      this.State("Requested cancellation of an obsolete or timed-out owned vehicle command; the original actor is retained.");
      return;
    }
    this.State("The owned vehicle command ended; normal companion control can resume.");
  }
  private func StopCommands(actor: ref<ScriptedPuppet>) -> Void {
    let ai = actor.GetAIControllerComponent();
    if IsDefined(this.m_follow) { ai.CancelCommand(this.m_follow); }
    if IsDefined(this.m_hold) { ai.CancelCommand(this.m_hold); }
    if IsDefined(this.m_rotate) { ai.CancelCommand(this.m_rotate); }
    if IsDefined(this.m_mount) { ai.CancelCommand(this.m_mount); }
    if IsDefined(this.m_depart) { ai.CancelCommand(this.m_depart); }
    this.m_follow = null;
    this.m_hold = null;
    this.m_rotate = null;
    this.m_rotateDeadline = 0.0;
    this.m_staleFollowTicks = 0;
    this.ClearMountReceipt();
    this.m_depart = null;
    this.m_departDeadline = 0.0;
    this.ResetWalkOut();
    ai.ReleaseReservedSeat();
  }
  private func FacingAngleToPlayer(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Float {
    let toPlayer = player.GetWorldPosition() - actor.GetWorldPosition();
    toPlayer.Z = 0.0;
    if Vector4.Length(toPlayer) < 0.05 { return 0.0; }
    let facing = actor.GetWorldForward();
    facing.Z = 0.0;
    if Vector4.Length(facing) < 0.05 { return 0.0; }
    return Vector4.GetAngleBetween(Vector4.Normalize(facing), Vector4.Normalize(toPlayer));
  }
  private func RotateActive(actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(this.m_rotate) || !IsDefined(actor) { return false; }
    let ai = actor.GetAIControllerComponent();
    if !IsDefined(ai) { return false; }
    let state = ai.GetCommandState(this.m_rotate);
    return Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing);
  }
  private func SendRotateTowardPlayer(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, tolerance: Float, roleMode: Int32) -> Bool {
    let ai = actor.GetAIControllerComponent();
    if !IsDefined(ai) { return false; }
    let rotate = new AIRotateToCommand();
    AIPositionSpec.SetEntity(rotate.target, player);
    rotate.angleTolerance = tolerance;
    rotate.speed = 1.0;
    if !ai.SendCommand(rotate) { return false; }
    this.m_rotate = rotate;
    this.m_rotateDeadline = this.Now() + 1.8;
    this.m_nextRotateAt = this.Now() + 4.0;
    this.m_roleMode = roleMode;
    return true;
  }
  public func EnsureDialogueFacing(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, out turnActor: EntityID, out turnUntil: Float) -> Bool {
    if !this.UsesStandalone() || !this.Enabled() || !IsDefined(player) || !IsDefined(actor)
      || NotEquals(actor.GetEntityID(), this.m_id) || this.m_borrowed || this.InScene(actor)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) {
      turnActor = new EntityID();
      turnUntil = 0.0;
      return false;
    }
    if this.FacingAngleToPlayer(player, actor) <= 40.0 {
      turnActor = new EntityID();
      turnUntil = 0.0;
      return false;
    }
    let now = this.Now();
    let actorId = actor.GetEntityID();
    if Equals(turnActor, actorId) && turnUntil > 0.0 {
      return now < turnUntil;
    }
    turnActor = actorId;
    turnUntil = now + 1.2;
    this.StopCommands(actor);
    AIHumanComponent.SetCurrentRole(actor, new AINoRole());
    this.m_nextRotateAt = 0.0;
    if !this.SendRotateTowardPlayer(player, actor, 10.0, 4) {
      turnActor = new EntityID();
      turnUntil = 0.0;
      return false;
    }
    return true;
  }
  private func MaintainConversationHold(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let distance = Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition());
    if !PHEPartner.Get(this.GetGameInstance()).WantsConversationHold(actor)
      || distance > (this.m_roleMode == 4 ? 4.5 : 4.0) { return false; }
    if this.m_roleMode == 4 {
      if IsDefined(this.m_rotate) {
        if this.RotateActive(actor) && this.Now() < this.m_rotateDeadline && this.FacingAngleToPlayer(player, actor) > 15.0 { return true; }
        let ai = actor.GetAIControllerComponent();
        if IsDefined(ai) { ai.CancelCommand(this.m_rotate); }
        this.m_rotate = null;
        this.m_rotateDeadline = 0.0;
      }
      if this.FacingAngleToPlayer(player, actor) > 35.0 && this.Now() >= this.m_nextRotateAt {
        this.StopCommands(actor);
        AIHumanComponent.SetCurrentRole(actor, new AINoRole());
        if this.SendRotateTowardPlayer(player, actor, 10.0, 4) { return true; }
      }
      if IsDefined(this.m_hold) {
        let state = actor.GetAIControllerComponent().GetCommandState(this.m_hold);
        if Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing) { return true; }
      }
    }
    this.StopCommands(actor);
    AIHumanComponent.SetCurrentRole(actor, new AINoRole());
    if this.FacingAngleToPlayer(player, actor) > 30.0 && this.Now() >= this.m_nextRotateAt {
      if this.SendRotateTowardPlayer(player, actor, 10.0, 4) { return true; }
    }
    let hold = new AIHoldPositionCommand();
    hold.duration = -1.0;
    hold.ignoreInCombat = true;
    hold.removeAfterCombat = false;
    if !actor.GetAIControllerComponent().SendCommand(hold) {
      this.m_roleMode = 0;
      return false;
    }
    this.m_hold = hold;
    this.m_roleMode = 4;
    return true;
  }
  private func ClearCompanionGaze() -> Void {
    if !IsDefined(this.m_gaze) {
      this.m_gazeActor = null;
      return;
    }
    let owner: ref<GameObject> = this.m_gazeActor;
    if IsDefined(owner) && owner.IsAttached() {
      LookAtRemoveEvent.QueueRemoveLookatEvent(owner, this.m_gaze);
    }
    this.m_gaze = null;
    this.m_gazeActor = null;
  }
  private func UpdateCompanionGaze(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let game = this.GetGameInstance();
    let workspots = GameInstance.GetWorkspotSystem(game);
    let eligible = PHEConfig.Get(game).faceV && IsDefined(player) && IsDefined(actor)
      && actor.IsAttached() && Equals(actor, this.Actor())
      && !this.m_yielded && !this.m_borrowed && !this.InScene(actor)
      && (!IsDefined(workspots) || !workspots.IsActorInWorkspot(actor))
      && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor)
      && !this.m_suspended && !IsDefined(this.m_depart)
      && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor)
      && !PHEAffection.Get(game).OwnsBorrowedEntity(actor.GetEntityID())
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 8.0;
    if !eligible {
      this.ClearCompanionGaze();
      return;
    }
    let currentOwner: ref<ScriptedPuppet> = this.m_gazeActor;
    if IsDefined(this.m_gaze) && Equals(currentOwner, actor) { return; }
    this.ClearCompanionGaze();
    let look = new LookAtAddEvent();
    look.SetEntityTarget(player, n"pla_default_tgt", Vector4.EmptyVector());
    look.SetStyle(animLookAtStyle.Normal);
    look.SetOutTransitionStyle(animLookAtStyle.Slow);
    look.request.limits.softLimitDegrees = 360.0;
    look.request.limits.hardLimitDegrees = 270.0;
    look.request.limits.backLimitDegrees = 210.0;
    look.request.limits.hardLimitDistance = GetLookAtLimitDistanceValue(animLookAtLimitDistanceType.None);
    look.request.calculatePositionInParentSpace = true;
    look.bodyPart = n"Eyes";
    let parts: array<LookAtPartRequest>;
    let head: LookAtPartRequest;
    head.partName = n"Head";
    head.weight = 0.85;
    head.suppress = 1.0;
    ArrayPush(parts, head);
    let chest: LookAtPartRequest;
    chest.partName = n"Chest";
    chest.weight = 0.30;
    chest.suppress = 0.50;
    ArrayPush(parts, chest);
    look.SetAdditionalPartsArray(parts);
    actor.QueueEvent(look);
    this.m_gaze = look;
    this.m_gazeActor = actor;
  }
  private func ServiceCompanionAttention(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    this.UpdateCompanionGaze(player, actor);
    let game = this.GetGameInstance();
    if this.Mode() != 1 || this.m_yielded || this.m_borrowed || this.InScene(actor)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor)
      || this.m_roleMode == 4 {
      this.m_staleFollowTicks = 0;
      return;
    }
    let playerPos = player.GetWorldPosition();
    let actorPos = actor.GetWorldPosition();
    let distance = Vector4.Distance(playerPos, actorPos);
    if this.m_roleMode == 5 {
      if !this.RotateActive(actor) || this.Now() >= this.m_rotateDeadline || distance > 4.8 {
        this.m_roleMode = 0;
        this.ApplyRole();
      }
      this.m_staleFollowTicks = 0;
      return;
    }
    if this.m_roleMode != 1 {
      this.m_staleFollowTicks = 0;
      return;
    }
    let actorSpeed = Vector4.Length2D(actor.GetVelocity());
    if distance > 3.2 && distance <= 35.0 && AbsF(playerPos.Z - actorPos.Z) <= 2.5 && actorSpeed < 0.08 {
      this.m_staleFollowTicks += 1;
      if this.m_staleFollowTicks >= 2 {
        this.m_staleFollowTicks = 0;
        this.m_roleMode = 0;
        this.ApplyRole();
      }
      return;
    }
    this.m_staleFollowTicks = 0;
    if distance >= 0.65 && distance <= 4.5 && AbsF(playerPos.Z - actorPos.Z) <= 1.8
      && actorSpeed <= 0.08 && Vector4.Length2D(player.GetVelocity()) <= 0.25
      && this.FacingAngleToPlayer(player, actor) > 50.0 && this.Now() >= this.m_nextRotateAt {
      this.StopCommands(actor);
      this.SendRotateTowardPlayer(player, actor, 12.0, 5);
    }
  }
  private func ApplyRole() -> Void {
    let actor = this.Actor();
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(actor) || !IsDefined(player) || this.m_borrowed || this.InScene(actor) || this.ScenePending()
      || this.StoryPending() || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || player.IsDead() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || player.IsInCombat() || NPCPuppet.IsInCombat(actor) { return; }
    // Reapplying a role cancels owned commands and releases the reserved seat.
    // Let an existing mount/unmount finish before applying the desired mode.
    if this.MountBusy(actor) || IsDefined(GetMountedVehicle(actor)) { return; }
    let roleState = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(roleState) || roleState.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 { return; }
    let mode = this.Mode();
    if mode != 1 && mode != 2 { return; }
    if this.m_yielded { return; }
    if this.MaintainConversationHold(player, actor) { return; }
    if mode == 1 && this.m_roleMode == 5 && (this.RotateActive(actor) && this.Now() < this.m_rotateDeadline) { return; }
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
      follow.desiredDistance = 1.8;
      follow.tolerance = 0.6;
      follow.stopWhenDestinationReached = false;
      follow.movementType = moveMovementType.Walk;
      follow.matchSpeed = true;
      // Keep native distant and cross-floor catch-up. An isolated H10 landing
      // is checked and recovered separately before the room is used.
      follow.teleport = true;
      follow.ignoreInCombat = true;
      follow.removeAfterCombat = false;
      if !actor.GetAIControllerComponent().SendCommand(follow) {
        this.m_roleMode = 0;
        this.State("Panam's Follow command was refused; native control will retry when she is free.");
        return;
      }
      this.m_follow = follow;
    } else {
      AIHumanComponent.SetCurrentRole(actor, new AINoRole());
      let hold = new AIHoldPositionCommand();
      hold.duration = -1.0;
      hold.ignoreInCombat = true;
      hold.removeAfterCombat = false;
      if !actor.GetAIControllerComponent().SendCommand(hold) {
        this.m_roleMode = 0;
        this.State("Panam's Wait command was refused; native control will retry when she is free.");
        return;
      }
      this.m_hold = hold;
    }
    this.m_roleMode = mode;
    this.State(mode == 1 ? "Panam's native Follow command was accepted." : "Panam's native Wait command was accepted.");
  }
  private func Free(player: ref<PlayerPuppet>, opt reservation: EntityID) -> Bool {
    if !IsDefined(player) || player.IsDead() || IsDefined(GetMountedVehicle(player)) { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    let home = PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player);
    return IsDefined(board) && (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1 || home)
      && (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat) || home)
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player, 0, reservation)) == 0
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(player);
  }
  private func ArrivalPoint(player: ref<PlayerPuppet>, out result: Vector4) -> Bool {
    let position = player.GetWorldPosition();
    let forward = player.GetWorldForward();
    forward.Z = 0.0;
    forward = Vector4.Normalize(forward);
    let right = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    let offsets: array<Vector4> = [forward * -4.0, forward * -4.0 + right * 3.0,
      forward * -4.0 - right * 3.0, forward * -3.5 + right * 4.0, forward * -3.5 - right * 4.0];
    let navigation = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    for offset in offsets {
      let point = navigation.FindPointInSphereForCharacter(position + offset, 1.0, player);
      if Equals(point.status, worldNavigationRequestStatus.OK) && AbsF(point.point.Z - position.Z) <= 1.0
        && this.BehindCamera(point.point) {
        let wall = navigation.FindWallInLineForCharacter(position, point.point, 0.3, player);
        if IsDefined(wall) && Equals(wall.status, worldNavigationRequestStatus.OK) && !wall.isHit {
          let dimensions = new Vector4(0.45, 0.45, 0.9, 0.0);
          let center = point.point + new Vector4(0.0, 0.0, 1.0, 0.0);
          let trace: TraceResult;
          let spatial = GameInstance.GetSpatialQueriesSystem(this.GetGameInstance());
          if IsDefined(spatial) && !spatial.Overlap(dimensions, center, new EulerAngles(), n"Static", trace)
            && !spatial.Overlap(dimensions, center, new EulerAngles(), n"Vehicle", trace) {
            result = point.point;
            return true;
          }
        }
      }
    }
    return false;
  }
  private func CanSpawnForCampGathering(player: ref<PlayerPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !this.Enabled() || this.Mode() != 1 || this.m_borrowed || this.m_suspended || this.m_resumeRequested
      || this.m_waitRestorePending || this.m_waitRestoreIssued || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || this.ScenePending() || this.StoryPending() || PHEVoice.Get(game).IsBusy()
      || PHEActivities.Get(game).ReservesNativeActor()
      || !PHEPartner.Get(game).CanSpawnCampGatheringCompanion(player)
      || !this.OnlyIdleCampResidentNear(player, this.ResidentRadius()) { return false; }
    let resident = PHEPartner.NativeCampPanam(game);
    return IsDefined(resident) && !GameInstance.GetCameraSystem(game).IsInCameraFrustum(resident, 2.0, 0.8);
  }
  private func Spawn(player: ref<PlayerPuppet>) -> Void {
    if !this.Free(player) || this.ScenePending() || this.StoryPending() || this.m_borrowed
      || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor() { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) > 0 { return; }
    // A native/foreign Panam already at this location keeps her own activity.
    let others = PHEDeps.NearbyPanams(this.GetGameInstance(), player, this.ResidentRadius());
    if ArraySize(others) > 0 && !this.CanSpawnForCampGathering(player) {
      this.State("Panam is already nearby in another activity; companion arrival is deferred.");
      return;
    }
    let position: Vector4;
    if !this.ArrivalPoint(player, position) { this.State("Waiting for clear walkable ground for Panam."); return; }
    let spec = new DynamicEntitySpec();
    spec.recordID = t"Character.Panam";
    spec.position = position;
    let facing = player.GetWorldPosition() - position;
    facing.Z = 0.0;
    spec.orientation = Quaternion.BuildFromDirectionVector(Vector4.Normalize(facing));
    spec.persistState = true;
    spec.persistSpawn = true;
    spec.alwaysSpawned = true;
    spec.spawnInView = false;
    spec.active = true;
    ArrayPush(spec.tags, n"phe_owned_companion");
    this.m_id = entities.CreateEntity(spec);
    this.m_spec = spec;
    this.m_specID = this.m_id;
    this.m_specChecked = false;
    this.m_specVerified = false;
    this.m_nativeAnchorID = this.m_id;
    this.m_nativeAnchor = position;
    this.m_nativeAnchorKnown = true;
    this.m_roleMode = 0;
    this.State("Requested one persistent Panam companion actor; waiting for native spawn resolution.");
  }
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return; }
    this.ConfirmRetiredActor();
    this.EnsureListener();
    this.RefreshStoryEligibility();
    this.ServiceHomeWakePlacement(player);
    this.TryRestoreWaiting(player);
    let playerState = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(playerState) || playerState.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 {
      this.ClearCompanionGaze();
      return;
    }
    this.ServiceMountCommand(player, this.Actor());
    if this.m_readyAt <= 0.0 { this.m_readyAt = this.Now() + 8.0; }
    if this.Now() < this.m_readyAt { return; }
    if !this.Enabled() {
      this.ClearCompanionGaze();
      this.DeleteOwnedWhenFree();
      return;
    }
    this.FinishNativeCampReturn(player);
    if this.ProcessSuspension(player) { return; }
    if this.Mode() == 0 && PHEPartner.IsPartner(this.GetGameInstance()) && !this.StoryPending() { this.SetMode(1); }
    let actor = this.Actor();
    if this.m_borrowed { this.Recover(); }
    if this.Mode() == 3 {
      this.ClearCompanionGaze();
      this.ClearCommitmentReturn();
      if this.m_borrowed || this.ScenePending() || this.InScene(actor) { return; }
      this.DeleteOwnedWhenFree();
      this.m_actor = null;
      this.m_roleMode = 0;
      return;
    }
    if this.Mode() != 1 && this.Mode() != 2 {
      this.ClearCompanionGaze();
      return;
    }
    // Yield an already loaded companion before the eligibility guard returns.
    // Keep her exact registration suspended for the native camp actor.
    if this.StoryPending() {
      this.ClearCompanionGaze();
      if IsDefined(actor) && !this.m_borrowed && !this.ScenePending() { this.YieldToActivity(player, actor); }
      return;
    }
    if !PHEPartner.IsPartner(this.GetGameInstance()) || this.m_borrowed || this.ScenePending() {
      this.ClearCompanionGaze();
      return;
    }
    if !IsDefined(actor) {
      this.ClearCompanionGaze();
      if this.Mode() == 1 && !this.Spawned() && !this.StoryPending() && this.Now() >= this.m_nextSpawn {
        this.m_nextSpawn = this.Now() + 5.0;
        this.Spawn(player);
      }
      return;
    }
    actor.EnableInteraction(n"GenericTalk", false);
    actor.EnableInteraction(n"ReturnTalk", false);
    this.CheckSpec(actor);
    this.CapturePosition(actor);
    if this.YieldToActivity(player, actor) {
      this.ClearCompanionGaze();
      return;
    }
    this.RecoverWaitingIntent(player, actor);
    if this.m_waitRestoreFailed || this.m_waitRestorePending || IsDefined(this.m_waitAction) {
      this.ClearCompanionGaze();
      return;
    }
    if this.StartHomeFollowPlacement(player, actor) {
      this.ClearCompanionGaze();
      return;
    }
    this.ApplyRole();
    this.ServiceCompanionAttention(player, actor);
    this.TickVehicle(player, actor);
  }
  private func ConfirmRetiredActor() -> Void {
    if !EntityID.IsDefined(this.m_retiringID) { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() || entities.IsManaged(this.m_retiringID) { return; }
    PHEPartner.Get(this.GetGameInstance()).MarkOwnedCampMorningRetired(this.m_retiringID);
    this.m_retiringID = new EntityID();
  }
  private func DeleteOwnedWhenFree() -> Void {
    this.ConfirmRetiredActor();
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) == 0 {
      if this.m_suspended && entities.IsManaged(this.m_suspendedID) { return; }
      this.m_suspended = false;
      this.m_resumeRequested = false;
      this.m_spec = null;
      this.m_specVerified = false;
      this.m_nativeAnchorKnown = false;
      this.CancelWaitRestore();
      return;
    }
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
    // Deletion can unregister on a later tick, including after the tag list
    // becomes empty. Retain only this exact owned ID until DES confirms it.
    this.m_retiringID = ids[0];
    entities.DeleteEntity(ids[0]);
    this.ConfirmRetiredActor();
    if !entities.IsManaged(ids[0]) {
      this.m_suspended = false;
      this.m_resumeRequested = false;
      this.m_spec = null;
      this.m_specVerified = false;
      this.m_nativeAnchorKnown = false;
      this.CancelWaitRestore();
    }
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
    if actor.GetAIControllerComponent().SendCommand(leave) { this.TrackMount(actor, mounted, leave, false); }
  }
  private func StoryPending() -> Bool {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    return PHEPartner.AwaitingTowerReunion(this.GetGameInstance()) || this.NativeCampReturnBlocked(GetPlayer(this.GetGameInstance()))
      || StrLen(this.NativeStoryReason()) > 0
      || q.GetFact(n"phe_epilogue_active") > 0 || (q.GetFact(n"phe_tower_reunion_arrival_watch") > 0
      && q.GetFact(n"phe_tower_reunion_scene_done") == 0);
  }

  // Use actual native journal state, rather than guessed *_active facts or
  // permanent completed facts. No mappin/distance query runs in this check.
  private func RefreshStoryEligibility() -> Void {
    if this.m_storyJournalKnown && this.Now() < this.m_storyJournalCheckAt { return; }
    this.m_storyJournalCheckAt = this.Now() + 2.0;
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    if !IsDefined(journal) { this.m_storyJournalKnown = false; return; }
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    let entries: array<wref<JournalEntry>>;
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    journal.GetQuests(context, entries);
    this.m_storyJournalReason = "";
    this.m_storyJournalKnown = true;
    for entry in entries {
      let quest = entry as JournalQuest;
      if IsDefined(quest) && Equals(journal.GetEntryState(quest), gameJournalEntryState.Active)
        && (PHEStandaloneCompanion.NativePanamQuest(quest.GetId(), q.GetFact(n"q114_done") > 0, q.GetFact(n"q203_done") > 0)
          || q.GetFact(n"sq027_done") == 0 && PHEStandaloneCompanion.NativeRomanceQuest(quest.GetId())) {
        this.m_storyJournalReason = "native Panam/ending quest " + quest.GetId();
        return;
      }
    }
  }
  private static func NativePanamQuest(id: String, opt q114Done: Bool, opt q203Done: Bool) -> Bool {
    return !q114Done && (Equals(id, "q114") || StrBeginsWith(id, "q114_"))
      || !q203Done && (Equals(id, "q203") || StrBeginsWith(id, "q203_"));
  }
  private static func NativeRomanceQuest(id: String) -> Bool {
    // These are the two actual native quest identities. Romance extension and
    // message threads share the sq027 prefix but do not own the story actor.
    return Equals(id, "sq027_01_basilisk_convoy") || Equals(id, "sq027_02_raffen_shiv_attack");
  }
  public func NativeEndingReason() -> String {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    // These native lifetimes are verified from the owning quest phases.
    // Persistent entry flags also require unfinished native completion.
    // Do not gate the whole Nocturne journal while V is still in free roam.
    if q.GetFact(n"q113_active") > 0 { return "native Arasaka ending assault is in progress"; }
    // The Tower is a separate native ending. Its completion can retain the
    // base game's unfinished Nocturne latch; other active endings still win.
    if q.GetFact(n"q115_point_of_no_return") > 0 && q.GetFact(n"q115_done") == 0
      && q.GetFact(n"q307_done") == 0 { return "native ending point of no return is in progress"; }
    if q.GetFact(n"q114_active") > 0 && q.GetFact(n"q114_done") == 0 { return "native Aldecaldo ending assault is in progress"; }
    // q116_mikoshi.questphase sets this exact native fact to one on entry
    // and zero on each native exit; completed q116_done is never changed.
    if q.GetFact(n"q116_active") > 0 { return "native Mikoshi ending is in progress"; }
    if q.GetFact(n"q201_active") > 0 { return "native Devil epilogue is in progress"; }
    if q.GetFact(n"q202_active") > 0 { return "native Star epilogue is in progress"; }
    if q.GetFact(n"q203_active") > 0 && q.GetFact(n"q203_done") == 0 { return "native Sun epilogue is in progress"; }
    if q.GetFact(n"q204_active") > 0 { return "native Temperance epilogue is in progress"; }
    if q.GetFact(n"q307_point_of_no_return") > 0 && q.GetFact(n"q307_done") == 0 {
      return "native Tower ending is in progress";
    }
    return "";
  }
  private func NativeStoryReason() -> String {
    let ending = this.NativeEndingReason();
    if StrLen(ending) > 0 { return ending; }
    if !this.m_storyJournalKnown { return "native quest journal is not ready"; }
    return this.m_storyJournalReason;
  }

  public func NativeEligibilityStatus() -> String {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    let names: array<CName> = [n"sq027_done", n"q113_active", n"q114_active", n"q114_done",
      n"q115_active", n"q115_point_of_no_return", n"q115_done", n"q116_active", n"q201_active",
      n"q202_active", n"q203_active", n"q203_done", n"q204_active", n"q307_point_of_no_return", n"q307_done"];
    let text: String = "native facts";
    for name in names { text += "; " + NameToString(name) + "=" + IntToString(q.GetFact(name)); }
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    if !IsDefined(journal) { return text + "; journal unavailable"; }
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    let entries: array<wref<JournalEntry>>;
    journal.GetQuests(context, entries);
    let count: Int32 = 0;
    text += "; active quest IDs:";
    for entry in entries {
      let quest = entry as JournalQuest;
      if IsDefined(quest) && Equals(journal.GetEntryState(quest), gameJournalEntryState.Active) {
        text += " " + quest.GetId();
        count += 1;
        if count >= 64 { text += " [limited to64]"; break; }
      }
    }
    return text;
  }

  // Resident coordination deliberately has a wider range than the twelve
  // metre speech guard. Returning to camp must yield again on every visit.
  private func ResidentRadius() -> Float { return 80.0; }

  // The native resident returns to her camp. The existing owned-companion
  // catch-up remains pending until V leaves, so it cannot introduce a visible
  // second Panam immediately after that resident's reunion scene releases.
  public func NativeCampReturnBlocked(player: ref<PlayerPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let q = GameInstance.GetQuestsSystem(game);
    if q.GetFact(n"phe_tower_native_actor_handoff") <= 0 || q.GetFact(n"phe_tower_reunion_scene_done") <= 0 { return false; }
    if !IsDefined(player) { return true; }
    if Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= 100.0 { return true; }
    let resident = PHEPartner.NativeCampPanam(game);
    return IsDefined(resident) && (Vector4.Distance(player.GetWorldPosition(), resident.GetWorldPosition()) <= 80.0
      || GameInstance.GetCameraSystem(game).IsInCameraFrustum(resident, 2.0, 0.8));
  }

  private func FinishNativeCampReturn(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    let q = GameInstance.GetQuestsSystem(game);
    if q.GetFact(n"phe_tower_native_actor_handoff") > 0 && q.GetFact(n"phe_tower_reunion_scene_done") > 0
      && !this.ScenePending() && this.Free(player) && !this.NativeCampReturnBlocked(player) {
      q.SetFact(n"phe_tower_native_actor_handoff", 0);
      this.State("V left the native camp actor; the original companion registration may resume for the pending catch-up.");
    }
  }

  // The Tower scene borrows the exact native camp entry. A pending owned
  // spawn/despawn must never be mistaken for absence and overlap that actor.
  public func NativeStoryActorReleased() -> Bool {
    if !this.UsesStandalone() { return true; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !entities.IsReady() { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if ArraySize(ids) == 0 {
      let previous = this.m_suspended ? this.m_suspendedID : this.m_nativeAnchorID;
      if !EntityID.IsDefined(previous) { previous = this.m_specID; }
      if !EntityID.IsDefined(previous) { previous = this.m_id; }
      if !EntityID.IsDefined(previous) { return true; }
      return !entities.IsManaged(previous) && !entities.IsSpawning(previous)
        && !IsDefined(GameInstance.FindEntityByID(this.GetGameInstance(), previous))
        && !GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(previous);
    }
    return ArraySize(ids) == 1 && this.m_suspended && !this.m_resumeRequested
      && Equals(ids[0], this.m_suspendedID) && entities.IsManaged(ids[0])
      && !entities.IsSpawned(ids[0]) && !entities.IsSpawning(ids[0]) && !IsDefined(entities.GetEntity(ids[0]))
      && !IsDefined(GameInstance.FindEntityByID(this.GetGameInstance(), ids[0]))
      && !GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(ids[0]);
  }
  // Speech may leave ordinary movement/combat/mounting alone, but cannot race
  // a controller-owned placement, lease or native-activity handoff.
  public func CanSpeakWhileMoving(id: EntityID) -> Bool {
    return this.UsesStandalone() && this.Enabled() && this.Owns(id) && (this.Mode() == 1 || this.Mode() == 2)
      && !this.m_borrowed && !this.m_suspended && !this.m_resumeRequested && !this.m_yielded
      && !this.m_waitRestorePending && !this.m_waitRestoreFailed && !IsDefined(this.m_waitAction)
      && !this.ScenePending() && !this.StoryPending()
      && !PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor();
  }
  public func CanRecoverActivityReservation() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    return this.UsesStandalone() && IsDefined(player) && this.Free(player) && !player.IsInCombat()
      && !this.StoryPending() && this.NativeStoryActorReleased() && !this.ForeignPanamNear(player, this.ResidentRadius());
  }

  private func ForeignPanamNear(player: ref<PlayerPuppet>, radius: Float) -> Bool {
    let position = player.GetWorldPosition();
    let others = PHEDeps.NearbyPanams(this.GetGameInstance(), player, radius);
    for other in others {
      let otherPosition = other.GetWorldPosition();
      if NotEquals(other.GetEntityID(), this.m_id) && AbsF(otherPosition.Z - position.Z) <= 3.0 { return true; }
    }
    return false;
  }

  private func Suspend(actor: ref<ScriptedPuppet>) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    let waiting = this.Mode() == 2 && PHEConfig.Get(this.GetGameInstance()).preserveCompanionPosition
      && this.m_waitEligible && Equals(this.m_waitID, actor.GetEntityID());
    let deferredStoryWait = waiting && (this.StoryPending() || this.m_yielded)
      && (this.m_waitRestorePending || this.m_waitRestoreFailed)
      && !this.m_waitRestoreIssued && !IsDefined(this.m_waitAction);
    if !PHEConfig.Get(this.GetGameInstance()).nativeActorCoordination || !this.m_nativeAnchorKnown
      || NotEquals(this.m_nativeAnchorID, actor.GetEntityID()) || this.Mode() != 1 && !waiting
      || (this.m_waitRestorePending || this.m_waitRestoreFailed) && !deferredStoryWait || IsDefined(this.m_waitAction)
      || this.m_borrowed || this.ScenePending() || this.InScene(actor) || this.m_suspended
      || PHEVoice.Get(this.GetGameInstance()).IsBusy()
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || !IsDefined(player) || player.IsInCombat() || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      || GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8) {
      this.YieldDiagnostic(GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8)
        ? "Offscreen suspension waits until the exact owned actor is outside the camera view."
        : "Offscreen suspension deferred: native ownership, combat, speech or saved placement still protects this actor.");
      return;
    }
    this.CapturePosition(actor);
    this.ClearCompanionGaze();
    this.StopCommands(actor);
    AIHumanComponent.SetCurrentRole(actor, new AINoRole());
    this.m_suspendedID = actor.GetEntityID();
    this.m_suspended = true;
    this.m_resumeRequested = false;
    if deferredStoryWait {
      // CapturePosition above refuses the unrestored pose. Retain the exact
      // saved wait ID/position/facing while clearing only transient movement.
      this.RearmWaitingReceipt();
      this.m_waitRestorePending = false;
    }
    // Disable may change spec.active even when its Boolean result is false.
    // Preserve the receipt and reconcile the actual asynchronous lifecycle.
    GameInstance.GetDynamicEntitySystem().DisableEntity(this.m_suspendedID);
    this.State("Requested offscreen suspension of the owned actor for a native Panam activity.");
  }

  private func ProcessSuspension(player: ref<PlayerPuppet>) -> Bool {
    if !this.m_suspended { return false; }
    this.ClearCompanionGaze();
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    if this.Mode() == 3 && (ArraySize(ids) == 0 && !entities.IsManaged(this.m_suspendedID)
      || ArraySize(ids) == 1 && Equals(ids[0], this.m_suspendedID)) {
      this.ClearCommitmentReturn();
      this.DeleteOwnedWhenFree();
      return true;
    }
    if ArraySize(ids) != 1 || NotEquals(ids[0], this.m_suspendedID) || !entities.IsManaged(this.m_suspendedID) {
      this.ClearCommitmentReturn();
      this.State("Waiting for the exact suspended companion registration; no replacement requested.");
      return true;
    }
    let actor = entities.GetEntity(this.m_suspendedID) as ScriptedPuppet;
    // A delayed/refused native enable never extends the gathering receipt.
    // Keep the original registration's normal asynchronous recovery pending.
    if EntityID.IsDefined(this.m_commitmentResumeID) && (NotEquals(this.m_commitmentResumeID, this.m_suspendedID)
      || this.Now() > this.m_commitmentResumeDeadline || this.Mode() != 1 || this.m_borrowed
      || this.m_waitRestorePending || this.m_waitRestoreIssued || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || this.ScenePending() || this.StoryPending() || PHEVoice.Get(this.GetGameInstance()).IsBusy()
      || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || !PHEEpilogue.Get(this.GetGameInstance()).CommitmentJourneyReady(player)
      || !this.OnlyIdleCampResidentNear(player, this.ResidentRadius())) { this.ClearCommitmentReturn(); }
    if this.m_resumeRequested {
      if !IsDefined(actor) || entities.IsSpawning(this.m_suspendedID) { return true; }
      if Equals(this.m_commitmentResumeID, this.m_suspendedID) && this.Now() <= this.m_commitmentResumeDeadline
        && Equals(actor.GetEntityID(), this.m_suspendedID) && actor.GetRecordID() == t"Character.Panam" {
        this.m_commitmentResumeActor = actor;
      } else { this.ClearCommitmentReturn(); }
      this.m_suspended = false;
      this.m_resumeRequested = false;
      this.m_yielded = false;
      this.m_roleMode = 0;
      this.m_specChecked = false;
      this.m_specVerified = false;
      // A waiting actor retains its saved pose through native activity. Its
      // exact-ID action runs before any snapshot or Hold can replace that pose.
      if this.Mode() == 2 && this.m_waitEligible && Equals(this.m_waitID, this.m_suspendedID) { this.RearmWaitingReceipt(); }
      this.State("The same registered companion ID resolved after its native-activity suspension.");
      return this.m_waitRestorePending;
    }
    if IsDefined(actor) || entities.IsSpawned(this.m_suspendedID) || entities.IsSpawning(this.m_suspendedID)
      || IsDefined(GameInstance.FindEntityByID(this.GetGameInstance(), this.m_suspendedID))
      || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(this.m_suspendedID) { return true; }
    let commitment = this.ResumesCommitmentActor(player);
    let gathering = this.ResumesCampGatheringActor(player);
    if this.StoryPending() || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor() {
      this.YieldDiagnostic("Resume waits for the protected native story or outside activity to release.");
      this.ClearCommitmentReturn(); return true;
    }
    if this.ForeignPanamNear(player, this.ResidentRadius()) && !commitment && !gathering {
      this.YieldDiagnostic("Resume waits for the nearby native or foreign Panam; no exact gathering exception is ready.");
      this.ClearCommitmentReturn(); return true;
    }
    if !this.Free(player) {
      this.YieldDiagnostic("Resume waits for quiet free gameplay, without changing the native owner.");
      this.ClearCommitmentReturn(); return true;
    }
    if !this.m_nativeAnchorKnown || NotEquals(this.m_nativeAnchorID, this.m_suspendedID) {
      this.YieldDiagnostic("Resume waits for the exact registration's observed stored anchor.");
      this.ClearCommitmentReturn(); return true;
    }
    // Enable uses the stored spec. When that known anchor is nearby, wait until
    // it is behind the camera; a distant 90+ m anchor from another part of the
    // map is not replayed visibly at the player's position.
    if Vector4.Distance(player.GetWorldPosition(), this.m_nativeAnchor) <= 90.0 && !this.BehindCamera(this.m_nativeAnchor) {
      this.YieldDiagnostic("Resume waits until the exact stored anchor is behind the camera.");
      this.ClearCommitmentReturn(); return true;
    }
    this.ClearCommitmentReturn();
    if commitment {
      this.m_commitmentResumeID = this.m_suspendedID;
      this.m_commitmentResumeDeadline = this.Now() + 45.0;
    }
    this.m_resumeRequested = true;
    this.m_correctedID = new EntityID();
    entities.EnableEntity(this.m_suspendedID);
    this.YieldDiagnostic("Native resume requested; waiting for the original registration to resolve.");
    this.State("Requested the same registered companion after native release; waiting for resolution.");
    return true;
  }
  private func YieldToActivity(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let board = player.GetPlayerStateMachineBlackboard();
    let reserved = PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor();
    // Native calls pause dialogue but do not take ownership of follower AI.
    let busy = this.StoryPending() || reserved || !IsDefined(board)
      || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) > 2
      || (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 2
        && GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(player.GetEntityID())
        && !PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player, true))
      || StrLen(PHECompanion.Get(this.GetGameInstance()).ExternalModActivityReason()) > 0;
    let conversation = (PHEPartner.Get(this.GetGameInstance()).ReservesConversationActor(actor)
      || PHEPartner.Get(this.GetGameInstance()).ReservesChoiceActor(actor))
      && this.OnlyIdleCampResidentNear(player, this.ResidentRadius());
    let commitment = this.KeepsCommitmentActor(player, actor);
    let gathering = this.KeepsCampGatheringActor(player, actor);
    let foreign = this.ForeignPanamNear(player, this.ResidentRadius())
      && ((!conversation && !commitment && !gathering) || this.ForeignPanamNear(player, 12.0)
        || this.ForeignPanamDialogueNear(player, this.ResidentRadius()));
    if foreign { busy = true; }
    if busy {
      // A new date or scene cannot strip her follower combat role. Let the
      // native fight or owned workspot finish before taking movement control.
      if player.IsInCombat() || NPCPuppet.IsInCombat(actor) || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
        || !IsDefined(GetMountedVehicle(actor)) && GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) { return true; }
      if !this.m_yielded && !this.InScene(actor) && !IsDefined(GetMountedVehicle(actor)) && !this.MountBusy(actor) {
        this.StopCommands(actor);
        AIHumanComponent.SetCurrentRole(actor, new AINoRole());
        this.HoldForActivity(actor.GetAIControllerComponent());
        this.m_yielded = true;
        this.m_yieldHinted = false;
        this.State("Companion movement yields to Panam's existing activity or a native scene.");
      }
      if !IsDefined(GetMountedVehicle(player)) && !this.InScene(actor) && !this.MountBusy(actor) {
        let mounted = GetMountedVehicle(actor);
        if IsDefined(mounted) { this.RequestLeave(actor, mounted); }
      }
      if foreign || reserved || this.StoryPending() {
        this.Suspend(actor);
        if !this.m_suspended { this.WalkOutForActivity(player, actor); }
      }
      return true;
    }
    if this.m_yielded {
      this.StopCommands(actor);
      this.m_yielded = false;
      this.m_yieldHinted = false;
      this.m_roleMode = 0;
    }
    return false;
  }

  private func HoldForActivity(ai: ref<AIHumanComponent>) -> Void {
    let hold = new AIHoldPositionCommand();
    hold.duration = -1.0;
    if ai.SendCommand(hold) { this.m_hold = hold; }
  }
  private func KeepsCommitmentActor(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(actor) || !this.Enabled() || this.Mode() != 1 || !this.Owns(actor.GetEntityID())
      || this.m_borrowed || this.m_suspended || this.m_resumeRequested
      || this.m_waitRestorePending || this.m_waitRestoreIssued || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || this.ScenePending() || this.StoryPending() || this.InScene(actor) || this.MountBusy(actor)
      || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || !actor.IsAttached() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(actor)) || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) {
      this.ClearCommitmentReturn(); return false;
    }
    let epilogue = PHEEpilogue.Get(this.GetGameInstance());
    let near = epilogue.ReservesCommitmentJourney(player, actor);
    let returning = this.IsCommitmentReturnActor(actor) && epilogue.CommitmentJourneyReady(player);
    if (!near && !returning) || !this.OnlyIdleCampResidentNear(player, this.ResidentRadius()) {
      this.ClearCommitmentReturn(); return false;
    }
    if near { this.ClearCommitmentReturn(); }
    return true;
  }
  // Callers prove the live owned actor or the exact suspended registration before gathering.
  private func CampGatheringReady(player: ref<PlayerPuppet>, id: EntityID) -> Bool {
    let game = this.GetGameInstance();
    let partner = PHEPartner.Get(game);
    return partner.CampMorningReturnReady(player, id) || partner.CampRestGatheringReady(player, id)
      || partner.RaidCelebrationGatheringReady(player, id)
      || partner.OweFollowUpGatheringReady(player, id) || partner.CampEveningGatheringReady(player, id)
      || PHEActivities.Get(game).CampBeforeWeGoGatheringReady(player, id);
  }

  private func KeepsCampGatheringActor(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(actor) || !this.Enabled() || this.Mode() != 1 || !this.Owns(actor.GetEntityID())
      || this.m_borrowed || this.m_suspended || this.m_resumeRequested
      || this.m_waitRestorePending || this.m_waitRestoreIssued || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || this.ScenePending() || this.StoryPending() || this.InScene(actor) || this.MountBusy(actor)
      || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || !actor.IsAttached() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(actor)) || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      || !this.Free(player) || !this.OnlyIdleCampResidentNear(player, this.ResidentRadius()) { return false; }
    let partner = PHEPartner.Get(this.GetGameInstance());
    if !this.CampGatheringReady(player, actor.GetEntityID()) { return false; }
    // Admission of a new gathering cannot deliberately keep both identities
    // in frame. An accepted conversation is not cut off by a camera pan.
    let resident = PHEPartner.NativeCampPanam(this.GetGameInstance());
    let camera = GameInstance.GetCameraSystem(this.GetGameInstance());
    return IsDefined(resident) && (partner.ReservesConversationActor(actor) || partner.ReservesChoiceActor(actor)
      || !camera.IsInCameraFrustum(actor, 2.0, 0.8) || !camera.IsInCameraFrustum(resident, 2.0, 0.8));
  }
  private func ResumesCampGatheringActor(player: ref<PlayerPuppet>) -> Bool {
    if !this.Enabled() || this.Mode() != 1 || !this.m_suspended || this.m_resumeRequested || this.m_borrowed
      || this.m_waitRestorePending || this.m_waitRestoreIssued || this.m_waitRestoreFailed || IsDefined(this.m_waitAction)
      || this.ScenePending() || this.StoryPending() || PHEVoice.Get(this.GetGameInstance()).IsBusy()
      || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || !this.CampGatheringReady(player, this.m_suspendedID)
      || !this.OnlyIdleCampResidentNear(player, this.ResidentRadius()) { return false; }
    let resident = PHEPartner.NativeCampPanam(this.GetGameInstance());
    return IsDefined(resident) && !GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(resident, 2.0, 0.8);
  }
  private func ClearCommitmentReturn() -> Void {
    this.m_commitmentResumeID = new EntityID();
    this.m_commitmentResumeActor = null;
    this.m_commitmentResumeDeadline = 0.0;
  }
  private func IsCommitmentReturnActor(actor: ref<ScriptedPuppet>) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_commitmentResumeActor;
    return IsDefined(actor) && IsDefined(original) && Equals(actor, original)
      && EntityID.IsDefined(this.m_commitmentResumeID) && Equals(actor.GetEntityID(), this.m_commitmentResumeID)
      && Equals(this.m_commitmentResumeID, this.m_id) && this.Now() <= this.m_commitmentResumeDeadline;
  }
  private func ResumesCommitmentActor(player: ref<PlayerPuppet>) -> Bool {
    return this.Enabled() && this.Mode() == 1 && this.m_suspended && !this.m_resumeRequested && !this.m_borrowed
      && !this.m_waitRestorePending && !this.m_waitRestoreIssued && !this.m_waitRestoreFailed && !IsDefined(this.m_waitAction)
      && !this.ScenePending() && !this.StoryPending() && !PHEVoice.Get(this.GetGameInstance()).IsBusy()
      && !PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      && PHEEpilogue.Get(this.GetGameInstance()).CommitmentJourneyReady(player)
      && this.OnlyIdleCampResidentNear(player, this.ResidentRadius());
  }
  private func OnlyIdleCampResidentNear(player: ref<PlayerPuppet>, radius: Float) -> Bool {
    let game = this.GetGameInstance();
    let resident = PHEPartner.NativeCampPanam(game);
    if !IsDefined(player) || !IsDefined(resident) || !PHEPartner.NativeCampReunionReady(game) { return false; }
    let position = player.GetWorldPosition();
    let residentPosition = resident.GetWorldPosition();
    if Vector4.Distance(residentPosition, PHETowerArrival.MarkerPosition()) > PHETowerArrival.CampAreaRadius()
      || Vector4.Distance(position, residentPosition) <= 12.0 { return false; }
    let nearby = PHEDeps.NearbyPanams(game, player, radius);
    let foundResident = false;
    for other in nearby {
      if !IsDefined(other) || !other.IsAttached() { return false; }
      let otherPosition = other.GetWorldPosition();
      if NotEquals(other.GetEntityID(), this.m_id) && AbsF(position.Z - otherPosition.Z) <= 3.0 {
        if NotEquals(other, resident) || NotEquals(other.GetEntityID(), resident.GetEntityID()) { return false; }
        foundResident = true;
      }
    }
    return foundResident;
  }
  private func ForeignPanamDialogueNear(player: ref<PlayerPuppet>, radius: Float) -> Bool {
    let position = player.GetWorldPosition();
    let nearby = PHEDeps.NearbyPanams(this.GetGameInstance(), player, radius);
    let scenes = GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface();
    for other in nearby {
      let otherPosition = other.GetWorldPosition();
      if NotEquals(other.GetEntityID(), this.m_id) && AbsF(position.Z - otherPosition.Z) <= 3.0
        && scenes.IsEntityInDialogue(other.GetEntityID()) { return true; }
    }
    return false;
  }
  private func WalkOutForActivity(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !PHEConfig.Get(this.GetGameInstance()).nativeActorCoordination
      || !this.m_yielded || this.m_suspended || this.m_borrowed || this.ScenePending()
      || this.InScene(actor) || this.m_waitRestoreIssued || IsDefined(this.m_waitAction)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor)) || this.MountBusy(actor)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor) || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      || PHEVoice.Get(this.GetGameInstance()).IsBusy() {
      this.YieldDiagnostic("Walk-out paused for an actor lease, native scene, vehicle, combat, workspot or speech.");
      return;
    }
    if !this.m_nativeAnchorKnown || NotEquals(this.m_nativeAnchorID, actor.GetEntityID()) || !this.Owns(actor.GetEntityID()) {
      this.YieldDiagnostic("Walk-out deferred until the exact owned actor's native anchor is known.");
      return;
    }
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 1 {
      this.YieldDiagnostic("Walk-out waits for normal free gameplay; the native scene keeps priority.");
      return;
    }
    let ai = actor.GetAIControllerComponent();
    if !IsDefined(ai) { return; }
    if IsDefined(this.m_depart) {
      let state = ai.GetCommandState(this.m_depart);
      if (Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing))
        && this.Now() < this.m_departDeadline {
        this.YieldDiagnostic("The accepted native walk-out is still running; suspension waits until she leaves view.");
        return;
      }
      ai.CancelCommand(this.m_depart);
      this.m_depart = null;
      this.m_departDeadline = 0.0;
      this.m_departRetryAt = this.Now() + 5.0;
      this.YieldDiagnostic("The native walk-out ended or timed out; a safe path can be retried after five seconds.");
      return;
    }
    let actorPosition = actor.GetWorldPosition();
    let forward = GameInstance.GetCameraSystem(this.GetGameInstance()).GetActiveCameraForward();
    forward.Z = 0.0;
    if Vector4.Length(forward) < 0.1 { return; }
    forward = Vector4.Normalize(forward);
    if !this.WalkOutRetryReady(player.GetWorldPosition(), forward) { return; }
    let right = Vector4.Cross(forward, new Vector4(0.0, 0.0, 1.0, 0.0));
    let offsets: array<Vector4> = [forward * -8.0, forward * -8.0 + right * 5.0, forward * -8.0 - right * 5.0];
    if this.m_departAttempts == 2 { offsets = [forward * -8.0 + right * 5.0, forward * -8.0 - right * 5.0, forward * -8.0]; }
    if this.m_departAttempts == 3 { offsets = [forward * -8.0 - right * 5.0, forward * -8.0, forward * -8.0 + right * 5.0]; }
    let navigation = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    for offset in offsets {
      let point = navigation.FindPointInSphereForCharacter(player.GetWorldPosition() + offset, 1.0, actor);
      if Equals(point.status, worldNavigationRequestStatus.OK) && this.BehindCamera(point.point)
        && AbsF(point.point.Z - actorPosition.Z) <= 1.5 {
        let path = navigation.CalculatePathForCharacter(actor.GetWorldPosition(), point.point, 0.4, actor);
        if IsDefined(path) {
          let steps = path.path;
          if ArraySize(steps) > 0 && Vector4.Distance(steps[ArraySize(steps) - 1], point.point) <= 0.6
            && path.CalculateLength() <= 24.0 {
            if IsDefined(this.m_hold) { ai.CancelCommand(this.m_hold); this.m_hold = null; }
            this.m_depart = this.RequestWalk(actor, point.point);
            if IsDefined(this.m_depart) {
              this.m_departDeadline = this.Now() + 20.0;
              this.YieldDiagnostic("A native walk-out command was accepted; offscreen suspension is not yet confirmed.");
              this.State("Requested a short native walk out of view before suspending the owned companion; no visible despawn.");
            } else {
              this.YieldDiagnostic("The native walk-out command was refused; the bounded retry keeps the same actor.");
            }
            return;
          }
        }
      }
    }
    this.YieldDiagnostic("No safe native walk-out path was found; the bounded retry preserves the visible actor.");
  }
  private func RequestWalk(actor: ref<ScriptedPuppet>, destination: Vector4, opt skipStopAnimation: Bool) -> ref<AIMoveToCommand> {
    let world: WorldPosition;
    WorldPosition.SetVector4(world, destination);
    let move = new AIMoveToCommand();
    AIPositionSpec.SetWorldPosition(move.movementTarget, world);
    move.movementType = moveMovementType.Walk;
    move.desiredDistanceFromTarget = 0.5;
    move.finishWhenDestinationReached = true;
    move.ignoreNavigation = false;
    move.ignoreInCombat = false;
    move.removeAfterCombat = true;
    move.useStart = true;
    // With the native stop animation, the H10 walk stalled three metres early.
    move.useStop = !skipStopAnimation;
    if !actor.GetAIControllerComponent().SendCommand(move) { return null; }
    return move;
  }
  private func ResetWalkOut() -> Void {
    this.m_departRetryAt = 0.0;
    this.m_departAttempts = 0;
    this.m_departContextKnown = false;
    this.m_departReason = "";
    this.m_departLoggedReason = "";
    this.m_departLogAt = 0.0;
  }
  private func YieldDiagnostic(reason: String) -> Void {
    this.m_departReason = reason;
    if Equals(reason, this.m_departLoggedReason) || this.Now() < this.m_departLogAt { return; }
    this.m_departLoggedReason = reason;
    this.m_departLogAt = this.Now() + 10.0;
    PHELog.Info(this.GetGameInstance(), "companion yield", reason);
  }
  private func WalkOutRetryReady(position: Vector4, forward: Vector4) -> Bool {
    // Three spaced searches per placement/view. A changed view or V walking
    // elsewhere supplies new geometry; it never authorizes a visible disable.
    if !this.m_departContextKnown || Vector4.Distance(position, this.m_departOrigin) > 2.0
      || Vector4.Dot(forward, this.m_departForward) < 0.866 {
      this.m_departContextKnown = true;
      this.m_departOrigin = position;
      this.m_departForward = forward;
      this.m_departAttempts = 0;
      this.m_yieldHinted = false;
    }
    if this.Now() < this.m_departRetryAt { return false; }
    if this.m_departAttempts >= 3 {
      this.YieldDiagnostic("Three safe walk-out searches were exhausted. Look away or change position to allow another checked path.");
      if !this.m_yieldHinted {
        this.m_yieldHinted = true;
        PHEDeps.Notify(this.GetGameInstance(), "Panam could not safely walk out of view. Look away briefly, or move to clear ground; her visible actor is preserved.");
      }
      return false;
    }
    this.m_departAttempts += 1;
    this.m_departRetryAt = this.Now() + 5.0;
    return true;
  }
  public func RoadsideRide() -> ref<PHERoadsideRide> { return this.m_roadsideRide; }

  public func ConsumeRoadsideRide() -> Void { this.m_roadsideRide = null; }

  public func ObserveRoadsideRide(player: ref<PlayerPuppet>) -> Void {
    let vehicle = GetMountedVehicle(player);
    if !IsDefined(this.m_roadsideRide) && !IsDefined(vehicle) { return; }

    let game = this.GetGameInstance();
    let now = this.Now();
    if !this.Enabled() || !PHEConfig.Get(game).roadsideMoments || this.Mode() != 1 || now < this.m_readyAt || this.m_suspended || this.m_resumeRequested
      || this.m_yielded || this.StoryPending() || PHEActivities.Get(game).Active()
      || GameInstance.GetQuestsSystem(game).GetFact(n"sq027_panam_lover") <= 0 || PHEPartner.AwaitingTowerReunion(game)
      || player.IsDead() || player.IsInCombat() {
      this.m_roadsideRide = null;
      return;
    }

    let actor = this.Actor();
    if !IsDefined(actor) || !actor.IsAttached() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor) {
      this.m_roadsideRide = null;
      return;
    }
    let bindingProbe = this.HasLease(actor.GetEntityID(), n"affection")
      && PHEAffection.Get(game).BindingProbeOwns(actor.GetEntityID());
    if this.m_borrowed && !bindingProbe {
      this.m_roadsideRide = null;
      return;
    }
    let actorVehicle = GetMountedVehicle(actor);
    let ridingTogether = IsDefined(vehicle) && Equals(actorVehicle, vehicle);
    if !IsDefined(this.m_roadsideRide) && !ridingTogether { return; }

    let reason = PHECompanion.Get(game).RoadsideObservationReason(player, actor.GetEntityID());
    let paused = ridingTogether && PHECompanion.IsMenuOrPhoneReason(reason);
    if StrLen(reason) > 0 && !paused {
      this.m_roadsideRide = null;
      return;
    }

    if !IsDefined(this.m_roadsideRide) {
      if paused || !PHERoadsideRide.Occupies(game, player, vehicle) || !PHERoadsideRide.Occupies(game, actor, vehicle) { return; }
      this.m_roadsideRide = new PHERoadsideRide();
      this.m_roadsideRide.Start(actor, vehicle, now);
      return;
    }

    let workspots = GameInstance.GetWorkspotSystem(game);
    let exitFinished = !bindingProbe && !IsDefined(vehicle) && !IsDefined(actorVehicle) && !this.InScene(actor) && !this.MountBusy(actor)
      && !workspots.IsActorInWorkspot(player) && !workspots.IsActorInWorkspot(actor);
    if !this.m_roadsideRide.Observe(game, player, actor, now, exitFinished, paused) { this.m_roadsideRide = null; }
  }

  private func TickVehicle(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() || player.IsDead()
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || this.Mode() != 1 || this.m_borrowed || this.InScene(actor) || this.Now() < this.m_nextVehicle { return; }
    let ai = actor.GetAIControllerComponent();
    if !IsDefined(ai) { return; }
    this.m_nextVehicle = this.Now() + 2.0;
    let vehicle = GetMountedVehicle(player);
    let mounted = GetMountedVehicle(actor);
    if IsDefined(vehicle) && IsDefined(mounted) && Equals(vehicle.GetEntityID(), mounted.GetEntityID()) { return; }
    if IsDefined(this.m_mount) {
      let state = ai.GetCommandState(this.m_mount);
      if Equals(state, AICommandState.Enqueued) || Equals(state, AICommandState.Executing) { return; }
      this.ClearMountReceipt();
    }
    // V may already be in another car when this periodic check runs. The old
    // stopped vehicle must be left before boarding the new one is considered.
    if IsDefined(mounted) {
      this.RequestLeave(actor, mounted);
      return;
    }
    if !PHEConfig.Get(this.GetGameInstance()).vehicleBoarding || !IsDefined(vehicle)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor) || AbsF(vehicle.GetCurrentSpeed()) > 0.5
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 25.0 { return; }
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) > 2 { return; }
    let vehicleAI = vehicle.GetAIComponent();
    if !IsDefined(vehicleAI) { return; }
    let seats: array<CName> = [n"seat_front_right", n"seat_back_left", n"seat_back_right"];
    for seat in seats {
      if VehicleComponent.IsSlotAvailable(this.GetGameInstance(), vehicle, seat) {
        let reserved = vehicleAI.TryReserveSeatOrFirstAvailable(actor.GetEntityID(), seat);
        if NotEquals(reserved, seat) {
          vehicleAI.ReleaseSeatReservedBy(actor.GetEntityID());
        } else {
        if this.m_roleMode == 4 || IsDefined(this.m_hold) || IsDefined(this.m_rotate) {
          if IsDefined(this.m_hold) { ai.CancelCommand(this.m_hold); this.m_hold = null; }
          if IsDefined(this.m_rotate) { ai.CancelCommand(this.m_rotate); this.m_rotate = null; }
          this.m_roleMode = 0;
        }
        ai.OnSeatReserved(vehicle.GetEntityID());
        let data = new MountEventData();
        data.mountParentEntityId = vehicle.GetEntityID();
        data.slotName = seat;
        data.isInstant = false;
        data.ignoreHLS = false;
        let mount = new AIMountCommand();
        mount.mountData = data;
        if ai.SendCommand(mount) { this.TrackMount(actor, vehicle, mount, true); }
        else { ai.ReleaseReservedSeat(); }
        return;
        }
      }
    }
  }
}
