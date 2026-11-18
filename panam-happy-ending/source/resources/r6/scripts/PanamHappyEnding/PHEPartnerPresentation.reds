module PanamHappyEnding

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*
@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

public class PHEPartnerPresentationCallback extends DelayCallback {
  public let owner: wref<PHEPartnerPresentation>;
  public let generation: Int32;
  public func Call() -> Void {
    if IsDefined(this.owner) { this.owner.Step(this.generation); }
  }
}

// A conversation in full gameplay or verified idle H10 borrows one existing
// actor. Only Panam is animated; V keeps the camera and movement, and audio
// retains its controlled handle.
public class PHEPartnerPresentation extends ScriptableSystem {
  private let m_phase: Int32;
  private let m_request: Int32;
  private let m_generation: Int32;
  private let m_epoch: Int32;
  private let m_armed: Bool;
  private let m_id: EntityID;
  private let m_actor: wref<ScriptedPuppet>;
  private let m_handle: ref<IScriptable>;
  private let m_holding: Bool;
  private let m_started: Float;
  private let m_onset: Float;
  private let m_duration: Float;
  private let m_doneBefore: Int32;
  private let m_warned: Bool;
  private let m_recover: Bool;
  private let m_normalRelease: Bool;
  private let m_restoreStarted: Float;
  private let m_ambient: Bool;
  private let m_ambientPlayerPosition: Vector4;
  private let m_ambientActorPosition: Vector4;

  public static func Get(game: GameInstance) -> ref<PHEPartnerPresentation> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEPartnerPresentation") as PHEPartnerPresentation;
  }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  private func Fact(name: CName) -> Int32 { return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name); }
  private func Set(name: CName, value: Int32) -> Void { GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value); }
  private func InScene(actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(actor) && GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(actor.GetEntityID());
  }
  private func Schedule() -> Void {
    let callback = new PHEPartnerPresentationCallback();
    callback.owner = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, 0.03, false);
  }
  public func BorrowEpoch() -> Int32 { return this.m_epoch; }
  public func IsBusy() -> Bool { return this.m_phase != 0 || this.m_armed || this.m_recover; }
  public func ArmBorrow(id: EntityID) -> Bool {
    if this.IsBusy() || !EntityID.IsDefined(id) { return false; }
    this.m_id = id;
    this.m_armed = true;
    return true;
  }
  public func DisarmBorrow(id: EntityID) -> Void {
    if this.m_phase == 0 && Equals(id, this.m_id) { this.m_armed = false; }
  }
  public func OwnsBorrowedEntity(id: EntityID) -> Bool { return Equals(id, this.m_id) && this.IsBusy(); }
  public func OwnsHomePerformance(actor: ref<ScriptedPuppet>) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_actor;
    return this.m_phase >= 1 && this.m_phase <= 3 && !this.m_recover && IsDefined(this.m_handle)
      && IsDefined(actor) && IsDefined(original) && Equals(actor, original) && Equals(actor.GetEntityID(), this.m_id)
      && GameInstance.GetDynamicEntitySystem().IsTagged(this.m_id, n"phe_partner_dialogue_actor")
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).HasLease(this.m_id, n"presentation");
  }
  public func OwnsReservation(id: EntityID) -> Bool {
    return EntityID.IsDefined(id) && this.m_armed && this.m_phase == 0 && !this.m_recover && Equals(id, this.m_id);
  }
  public func SuppressesCompanionSpawn() -> Bool { return this.IsBusy(); }
  public func AllowsVoice(request: Int32) -> Bool {
    return request > 0 && request == this.m_request && (this.m_phase >= 1 && this.m_phase <= 3 || this.m_phase == 4 && this.m_normalRelease);
  }
  @if(ModuleExists("NightCityAllies.Npc"))
  public func Supports(actor: ref<ScriptedPuppet>) -> Bool {
    let npc = NCA.NPC().FindHandle(t"Character.Panam");
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if !IsDefined(npc) || !npc.IsSquad() || !npc.IsResolved() { return false; }
    let entity: ref<ScriptedPuppet> = npc.GetEntity();
    return Equals(entity, actor) && this.Safe(player, actor);
  }
  @if(!ModuleExists("NightCityAllies.Npc"))
  public func Supports(actor: ref<ScriptedPuppet>) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    return IsDefined(actor) && owner.CanBorrow(actor.GetEntityID()) && this.Safe(GetPlayer(this.GetGameInstance()), actor);
  }

  // CET wraps this entry using the shared, exclusive NCA ownership bridge.
  public func Begin(actor: ref<ScriptedPuppet>, line: Int32, request: Int32, duration: Float) -> Bool {
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if this.m_phase != 0 || this.m_recover || !this.m_armed || !PHEDeps.IsPanam(actor)
      || !IsDefined(player) || NotEquals(actor.GetEntityID(), this.m_id) || line <= 0 || line > PHEPartnerPresentationBank.Count() || request <= 0 || duration <= 0.0
      || this.Fact(n"phe_presentation_request") > 0 || this.Fact(n"phe_presentation_running") > 0
      || this.InScene(actor) || !this.Safe(player, actor) { return false; }
    if !this.Take(actor) { return false; }
    this.m_actor = actor;
    this.m_request = request;
    this.m_duration = duration;
    this.m_phase = 1;
    this.m_generation += 1;
    this.m_started = this.Now();
    this.m_onset = 0.0;
    this.m_warned = false;
    this.m_normalRelease = false;
    this.m_ambient = false;
    this.m_doneBefore = this.Fact(n"phe_presentation_done");
    this.Set(n"phe_presentation_onset", 0);
    this.Set(n"phe_presentation_go", 0);
    this.Set(n"phe_presentation_abort", 0);
    this.Set(n"phe_presentation_line", line);
    this.Set(n"phe_presentation_request", 1);
    this.Schedule();
    return true;
  }

  public func MarkAmbient(request: Int32) -> Void {
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if this.m_phase != 1 || request != this.m_request || !IsDefined(player) || !IsDefined(this.m_actor) { return; }
    this.m_ambient = true;
    this.m_ambientPlayerPosition = player.GetWorldPosition();
    this.m_ambientActorPosition = this.m_actor.GetWorldPosition();
  }

  private func AmbientUnchanged(player: ref<PlayerPuppet>) -> Bool {
    let state: String;
    let current: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    let original: ref<ScriptedPuppet> = this.m_actor;
    return IsDefined(original) && Equals(current, original) && PHEVoice.AmbientStill(player, original)
      && Vector4.Distance(player.GetWorldPosition(), this.m_ambientPlayerPosition) <= 0.08
      && Vector4.Distance(original.GetWorldPosition(), this.m_ambientActorPosition) <= 0.08;
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Take(actor: ref<ScriptedPuppet>) -> Bool {
    let npc = NCA.NPC().FindHandle(t"Character.Panam");
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    if !IsDefined(npc) { return false; }
    let entity: ref<ScriptedPuppet> = npc.GetEntity();
    if !npc.IsSquad() || !npc.IsResolved() || !entities.IsManaged(this.m_id)
      || NotEquals(npc.entityID, this.m_id) || NotEquals(entity, actor)
      || ArraySize(tagged) > 0 { return false; }
    entities.AssignTag(this.m_id, n"phe_partner_dialogue_actor");
    tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    if ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_id) {
      entities.UnassignTag(this.m_id, n"phe_partner_dialogue_actor");
      return false;
    }
    this.m_handle = npc;
    this.m_holding = npc.IsHoldingPosition();
    npc.SetInteractionHold(false);
    npc.PauseBehavior();
    return true;
  }
  @if(!ModuleExists("NightCityAllies.Npc"))
  private func Take(actor: ref<ScriptedPuppet>) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    if ArraySize(tagged) > 0 || !owner.Borrow(this.m_id, n"presentation") { return false; }
    entities.AssignTag(this.m_id, n"phe_partner_dialogue_actor");
    tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    if ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_id) {
      owner.Release(this.m_id, n"presentation"); return false;
    }
    this.m_handle = owner;
    return true;
  }

  private func Safe(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !player.IsAttached() || player.IsDead()
      || !IsDefined(actor) || !actor.IsAttached() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 6.0 { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    let home = PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player);
    return IsDefined(state) && (state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat) || home)
      && (state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1 || home)
      && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor)
      && !VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), player)
      && !VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), actor);
  }

  // Registered native fact events avoid waiting for the partner's one-second tick.
  public func NativeOnset() -> Void {
    if this.m_phase != 2 || this.Fact(n"phe_presentation_onset") != 1 || this.Fact(n"phe_presentation_sequence") != this.m_request
      || !this.InScene(this.m_actor) || NotEquals(this.m_actor.GetEntityID(), this.m_id) { return; }
    this.m_phase = 3;
    this.m_onset = this.Now();
    PHEVoice.Get(this.GetGameInstance()).StartPresentedLine(this.m_request, this.m_actor);
  }
  public func LogPlayhead(request: Int32, position: Float) -> Void {
    if this.m_phase == 3 && request == this.m_request {
      PHELog.Info(this.GetGameInstance(), "presentation", "audio/native onset difference "
        + FloatToStringPrec(position - (this.Now() - this.m_onset), 3) + " s; request " + IntToString(request) + ".");
    }
  }

  public func Cancel(request: Int32) -> Void {
    if request != this.m_request || this.m_phase == 0 || this.m_phase == 4 { return; }
    this.m_phase = 4;
    this.m_normalRelease = false;
    this.Set(n"phe_presentation_abort", 1);
  }
  private func Abort(retryAfterUI: Bool) -> Void {
    if this.m_phase == 0 || this.m_phase == 4 { return; }
    this.Cancel(this.m_request);
    PHEVoice.Get(this.GetGameInstance()).Cancel(this.m_request, true, retryAfterUI);
  }

  public func DebugAbort() -> Void { this.Abort(false); }

  public func Step(generation: Int32) -> Void {
    if generation != this.m_generation { return; }
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if !IsDefined(player) { this.Schedule(); return; }
    if this.m_recover { this.Recover(); this.Schedule(); return; }
    if this.m_phase == 0 { return; }
    let now = this.Now();
    if this.m_phase < 4 {
      let reason = PHECompanion.Get(this.GetGameInstance()).QuietReason(player, this.m_request);
      if StrLen(reason) > 0 || !this.Safe(player, this.m_actor) {
        this.Abort(PHECompanion.IsMenuOrPhoneReason(reason));
      }
    }
    if this.m_phase < 4 && this.m_ambient && !this.AmbientUnchanged(player) { this.DebugAbort(); }
    if this.m_phase == 1 {
      if this.Fact(n"phe_presentation_running") > 0 && this.InScene(this.m_actor) {
        this.m_phase = 2;
        // Each scene dispatches only this request's chosen line.
        this.Set(n"phe_presentation_sequence", this.m_request);
        this.Set(n"phe_presentation_go", 1);
      } else if now - this.m_started > 5.0 { this.DebugAbort(); }
    } else if this.m_phase == 2 {
      // Fallback for a lost fact notification, still bounded by one fast callback.
      this.NativeOnset();
      if now - this.m_started > 6.0 { this.DebugAbort(); }
    } else if this.m_phase == 3 {
      if this.Fact(n"phe_presentation_running") == 0 {
        if this.Fact(n"phe_presentation_done") == this.m_doneBefore { this.DebugAbort(); }
        else { this.m_normalRelease = true; this.m_phase = 4; }
      } else if now - this.m_onset > this.m_duration + 3.0 { this.DebugAbort(); }
    }
    if this.m_phase == 4 && this.Fact(n"phe_presentation_running") == 0 && !this.InScene(this.m_actor) {
      if this.Release() { return; }
    }
    if this.m_phase == 4 && now - this.m_started > this.m_duration + 15.0 && !this.m_warned {
      this.m_warned = true;
      PHELog.Warn(this.GetGameInstance(), "presentation", "waiting for native actor release; preserving the original companion.");
    }
    this.Schedule();
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Release() -> Bool {
    let npc = this.m_handle as NpcHandle;
    let current = NCA.NPC().FindHandle(t"Character.Panam");
    let entity: ref<ScriptedPuppet> = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_id) as ScriptedPuppet;
    if !IsDefined(entity) && !GameInstance.GetDynamicEntitySystem().IsManaged(this.m_id)
      && !GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(this.m_id) {
      GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_id, n"phe_partner_dialogue_actor");
      PHELog.Warn(this.GetGameInstance(), "presentation", "original dialogue actor no longer exists; no replacement spawned or modified.");
      this.Clear();
      return true;
    }
    if !IsDefined(npc) || !npc.IsResolved() || NotEquals(npc.entityID, this.m_id) || !IsDefined(entity) { return false; }
    let original: ref<ScriptedPuppet> = npc.GetEntity();
    if !IsDefined(original) || NotEquals(original, entity) || this.InScene(entity) { return false; }
    GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_id, n"phe_partner_dialogue_actor");
    npc.ResumeBehavior();
    if Equals(npc, current) && npc.IsSquad() && this.m_holding { npc.SetHoldPositionBehavior(); }
    PHELog.Info(this.GetGameInstance(), "presentation", "released the same dialogue actor; current NCA handle " + (Equals(npc, current) ? "retained" : "changed") + "; " + EntityID.ToDebugString(this.m_id) + ".");
    this.Clear();
    return true;
  }
  @if(!ModuleExists("NightCityAllies.Npc"))
  private func Release() -> Bool {
    let owner = this.m_handle as PHEStandaloneCompanion;
    if !IsDefined(owner) || !Equals(owner, PHEStandaloneCompanion.Get(this.GetGameInstance())) { return false; }
    if !owner.Release(this.m_id, n"presentation") {
      if !owner.AbandonLostLease(this.m_id, n"presentation") { return false; }
      GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_id, n"phe_partner_dialogue_actor");
      PHELog.Warn(this.GetGameInstance(), "presentation", "original dialogue actor lost; its failed lease was cleared without a replacement.");
      this.Clear();
      return true;
    }
    GameInstance.GetDynamicEntitySystem().UnassignTag(this.m_id, n"phe_partner_dialogue_actor");
    PHELog.Info(this.GetGameInstance(), "presentation", "released the same standalone dialogue actor; " + EntityID.ToDebugString(this.m_id) + ".");
    this.Clear();
    return true;
  }
  private func Clear() -> Void {
    this.m_phase = 0;
    this.m_armed = false;
    this.m_actor = null;
    this.m_handle = null;
    this.m_request = 0;
    this.m_normalRelease = false;
    this.m_ambient = false;
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_epoch += 1;
    this.m_generation += 1;
    this.Clear();
    this.m_restoreStarted = 0.0;
    let tagged = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"phe_partner_dialogue_actor");
    this.m_recover = this.Fact(n"phe_presentation_request") > 0 || this.Fact(n"phe_presentation_running") > 0 || ArraySize(tagged) > 0;
    if this.m_recover { this.Set(n"phe_presentation_abort", 1); this.Schedule(); }
  }
  @if(ModuleExists("NightCityAllies.Npc"))
  private func Recover() -> Void {
    if this.Fact(n"phe_presentation_running") > 0 || this.Fact(n"phe_presentation_request") > 0 { return; }
    let npc = NCA.NPC().FindHandle(t"Character.Panam");
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    if ArraySize(tagged) == 0 { this.m_recover = false; return; }
    let scenes = GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface();
    let i: Int32 = 0;
    while i < ArraySize(tagged) {
      if scenes.IsEntityInScene(tagged[i]) { return; }
      i += 1;
    }
    if this.m_restoreStarted <= 0.0 { this.m_restoreStarted = this.Now(); }
    // Allow NCA's save restoration to resolve its own handle first.
    if this.Now() - this.m_restoreStarted < 5.0 { return; }
    if IsDefined(npc) && ArraySize(tagged) == 1 && Equals(npc.entityID, tagged[0]) {
      if !npc.IsResolved() { return; }
      let entity: ref<ScriptedPuppet> = GameInstance.FindEntityByID(this.GetGameInstance(), tagged[0]) as ScriptedPuppet;
      let currentEntity: ref<ScriptedPuppet> = npc.GetEntity();
      if !IsDefined(entity) || NotEquals(entity, currentEntity) { return; }
      entities.UnassignTag(tagged[0], n"phe_partner_dialogue_actor");
      npc.ResumeBehavior();
    } else {
      // Native ownership has ended. These are our old tags, never the replacement's behavior.
      i = 0;
      while i < ArraySize(tagged) {
        entities.UnassignTag(tagged[i], n"phe_partner_dialogue_actor");
        i += 1;
      }
      PHELog.Warn(this.GetGameInstance(), "presentation", "removed stale dialogue tags after native release; replacement companion left untouched.");
    }
    this.m_recover = false;
  }
  @if(!ModuleExists("NightCityAllies.Npc"))
  private func Recover() -> Void {
    if this.Fact(n"phe_presentation_running") > 0 || this.Fact(n"phe_presentation_request") > 0 { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_partner_dialogue_actor");
    for id in tagged {
      if GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(id) { return; }
      entities.UnassignTag(id, n"phe_partner_dialogue_actor");
    }
    this.m_recover = false;
    PHEStandaloneCompanion.Get(this.GetGameInstance()).Recover();
  }
}

@wrapMethod(PlayerPuppet)
private final func RegisterToFacts() -> Void {
  wrappedMethod();
  GameInstance.GetQuestsSystem(this.GetGame()).RegisterEntity(n"phe_presentation_onset", this.GetEntityID());
}
@wrapMethod(PlayerPuppet)
protected cb func OnFactChangedEvent(evt: ref<FactChangedEvent>) -> Bool {
  let result = wrappedMethod(evt);
  if Equals(evt.GetFactName(), n"phe_presentation_onset") { PHEPartnerPresentation.Get(this.GetGame()).NativeOnset(); }
  return result;
}
