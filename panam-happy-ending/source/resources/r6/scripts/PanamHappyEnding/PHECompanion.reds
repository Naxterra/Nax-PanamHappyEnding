module PanamHappyEnding

// Panam as a field companion. She reacts to what happens around V with her own recorded lines.
//
// Design rules taken from the Ride-Along review:
// - The player state blackboard is fetched fresh on every tick and never cached, so loading a
//   save, a braindance or a scene cannot leave the system holding a dead reference.
// - Lines are tied to an event (greeting, fight start and end, injury, kill, stealth). There
//   are no random timers; each event has a cooldown so she does not repeat herself.
// - Once V and Panam are together (PHEPartner.IsPartner), she also talks as V's partner, again
//   tied to a situation: a reunion after a long time apart, the road while V drives, the first
//   time together in the morning and at night, after a fight, worry while V is hurt, and a quiet
//   stretch of five minutes without any line. With everyday talk on, PHEDirector picks the pool of
//   each quiet line in turn: her quiet lines, the place (camp, Badlands, city), the moment (rain, a
//   late night, teasing) and, once married, her married lines. She also swears in longer fights,
//   says something when a ride starts, nudges V when he stands around, and hands him a gift once a
//   game day.
// - Every decision is logged. Whether a line actually played is decided by PHEVoice, which
//   reports the outcome back. Cooldowns and the pending greeting are only used up by a
//   confirmed line. A failed line may be retried after 10 seconds.
// - A watchdog (Kick, called by the CET helper every few seconds) restarts the tick loop if it
//   ever stops, and logs that it did.
public class PHECompanionTickCallback extends DelayCallback {
  public let companion: wref<PHECompanion>;
  public let generation: Int32;

  public func Call() -> Void {
    if IsDefined(this.companion) {
      this.companion.OnTick(this.generation);
    }
  }
}

public class PHECompanion extends ScriptableSystem {
  private let m_generation: Int32;
  private let m_attachedAt: Float;
  private let m_lastTickAt: Float;
  private let m_tickCount: Int32;
  private let m_externalDate: Bool;
  private let m_externalMenu: Bool;
  private let m_externalSeen: Float;
  private let m_externalAudioUntil: Float;
  private let m_nativePanamCheckAt: Float;
  private let m_nativePanamReason: String;

  private let m_panamState: String;
  private let m_distance: Float;
  private let m_withV: Bool;
  private let m_awaySince: Float;
  private let m_greetPending: Bool;

  private let m_combatState: Int32;
  private let m_fightActive: Bool;
  private let m_hardFight: Bool;
  private let m_inFlight: CName;
  private let m_inFlightCooldown: Float;
  private let m_warnedNoLog: Bool;
  private let m_restartCount: Int32;
  private let m_greetFailures: Int32;
  private let m_blockedReason: String;

  private let m_lastLineAt: Float;
  private let m_withVSince: Float;
  private let m_awayLong: Bool;
  private let m_driving: Bool;
  private let m_drivingSince: Float;
  private let m_morningDay: Int32;
  private let m_nightDay: Int32;
  private let m_afterFightTurn: Bool;
  private let m_lowHealthSince: Float;
  private let m_protectLogged: Bool;
  private let m_pendingEnd: CName;
  private let m_sharingSince: Float;
  private let m_affectionSaid: Bool;
  private let m_pendingEndUntil: Float;
  private let m_quietTurn: Int32;
  private let m_fightStartedAt: Float;
  private let m_driveGreeted: Bool;
  private let m_stillSince: Float;
  private let m_stillPosition: Vector4;
  private let m_giftLine: CName;
  private let m_giftLineUntil: Float;
  private let m_giftPending: Bool;
  private let m_marriedTurn: Int32;
  private let m_fieldRequest: Int32;
  private let m_fieldCategory: CName;
  private persistent let m_blockedLines: array<CName>;
  private let m_priorityReaction: CName;
  private let m_priorityReactionUntil: Float;
  private let m_combatPraiseUntil: Float;
  private let m_combatPraiseHoldUntil: Float;
  private let m_fightTainted: Bool;

  private let m_cooldownKeys: array<CName>;
  private let m_cooldownUntil: array<Float>;
  private let m_recent: array<String>;
  private let m_fieldAmbientTopic: CName;
  private persistent let m_ambientTopics: array<CName>;
  private persistent let m_ambientHeardAt: array<Int32>;

  public final static func Get(game: GameInstance) -> ref<PHECompanion> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHECompanion") as PHECompanion;
  }

  // ---------------------------------------------------------------- lifecycle

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) {
      return;
    }
    this.m_generation += 1;
    this.m_externalDate = false;
    this.m_externalMenu = false;
    this.m_externalSeen = -100.0;
    this.m_externalAudioUntil = 0.0;
    this.m_attachedAt = this.Now();
    this.m_tickCount = 0;
    this.m_panamState = "";
    this.m_distance = -1.0;
    this.m_withV = false;
    this.m_awaySince = this.Now();
    this.m_greetPending = false;
    this.m_restartCount = 0;
    this.m_combatState = -1;
    this.m_fightActive = false;
    this.m_hardFight = false;
    this.m_inFlight = n"";
    this.m_fieldRequest = 0;
    this.m_fieldCategory = n"";
    this.m_priorityReaction = n"";
    this.m_priorityReactionUntil = 0.0;
    this.m_combatPraiseUntil = 0.0;
    this.m_combatPraiseHoldUntil = 0.0;
    this.m_fightTainted = false;
    this.m_pendingEnd = n"";
    this.m_pendingEndUntil = 0.0;
    this.m_lastTickAt = this.Now();
    this.m_fieldAmbientTopic = n"";
    this.m_blockedReason = "";
    ArrayClear(this.m_cooldownKeys);
    ArrayClear(this.m_cooldownUntil);
    PHELog.Info(this.GetGameInstance(), "companion", "player attached (session " + IntToString(this.m_generation)
      + "). Audioware " + (PHEDeps.HasAudioware() ? "found" : "MISSING") + ", Night City Allies "
      + (PHEDeps.HasNightCityAllies() ? "found" : "absent; standalone companion selected") + ", voice bank " + IntToString(PHECompanion.BankSize()) + " lines.");
    this.ScheduleTick(2.0);
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    // Only the player puppet ends the tick loop. Other owners must not stop it.
    if IsDefined(request.owner as PlayerPuppet) {
      PHECompanionMenu.Get(this.GetGameInstance()).Detach();
      this.m_generation += 1;
    }
  }

  // Watchdog. Restarts the tick loop when it has not run for more than 5 seconds of game time
  // while a player exists. Called by the CET helper and by Status.
  public func Kick() -> Void {
    if !IsDefined(this.Player()) || this.m_generation == 0 {
      return;
    }
    let silentFor: Float = this.Now() - this.m_lastTickAt;
    if silentFor > 5.0 {
      this.m_generation += 1;
      this.m_lastTickAt = this.Now();
      // m_restartCount counts restarts within one stall and is reset by the next tick that runs.
      // The first restart of every stall is logged, then every twelfth, so a stall that keeps
      // going does not flood the log and a new stall is always visible.
      this.m_restartCount += 1;
      if this.m_restartCount == 1 || this.m_restartCount % 12 == 0 {
        PHELog.Warn(this.GetGameInstance(), "companion", "tick loop had stopped for " + FloatToStringPrec(silentFor, 1)
          + " s, restarted it (restart " + IntToString(this.m_restartCount) + " of this stall).");
      }
      this.ScheduleTick(0.1);
    }
  }

  private func ScheduleTick(delay: Float) -> Void {
    let callback: ref<PHECompanionTickCallback> = new PHECompanionTickCallback();
    callback.companion = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }

  // ---------------------------------------------------------------- helpers

  // The bank is stored in a local first. ArraySize applied straight to the call reported 0 in game.
  public static func BankSize() -> Int32 {
    let ids: array<String> = PHEVoiceBank.Ids();
    return ArraySize(ids);
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Player() -> ref<PlayerPuppet> {
    return GetPlayer(this.GetGameInstance()) as PlayerPuppet;
  }

  // Fetched fresh every time on purpose. Never store this reference.
  private func PlayerState(player: ref<PlayerPuppet>) -> ref<IBlackboard> {
    if !IsDefined(player) {
      return null;
    }
    return player.GetPlayerStateMachineBlackboard();
  }

  private func HealthPercent(entity: ref<GameObject>) -> Float {
    if !IsDefined(entity) {
      return 100.0;
    }
    return GameInstance.GetStatPoolsSystem(this.GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(entity.GetEntityID()), gamedataStatPoolType.Health, true);
  }

  private func InBraindance() -> Bool {
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(GetAllBlackboardDefs().Braindance);
    return IsDefined(board) && board.GetBool(GetAllBlackboardDefs().Braindance.IsActive);
  }

  private func InMenu() -> Bool {
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(GetAllBlackboardDefs().UI_System);
    return IsDefined(board) && board.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu);
  }

  public static func IsMenuOrPhoneReason(reason: String) -> Bool {
    return Equals(reason, "a menu is open") || Equals(reason, "a phone call is active");
  }

  // Separate from own scene/tier checks, so an active affection scene can yield
  // to an incoming activity without treating its own ownership as an interruption.
  public func ExternalActivityReason() -> String {
    let phone = GameInstance.GetPhoneManager(this.GetGameInstance());
    if IsDefined(phone) && phone.IsPhoneCallActive() { return "a phone call is active"; }
    return this.ExternalModActivityReason();
  }

  public func ExternalModActivityReason() -> String {
    if PHEConfig.Get(this.GetGameInstance()).activityCompatibility {
      let age = this.Now() - this.m_externalSeen;
      if age >= 0.0 && age <= 2.0 {
        if this.m_externalDate { return "another Panam date is active"; }
        if this.m_externalMenu { return "a voicemail or custom call menu is open"; }
      }
      if this.Now() < this.m_externalAudioUntil { return "a supported voicemail or custom call recording was requested"; }
    }
    return "";
  }

  // Read-only native ownership near V. A selected hangout partner or global
  // controller fact alone does not prove that a visit is currently happening.
  public static func NativePanamActivityRadius() -> Float { return 12.0; }

  public func NativePanamActivityReason(player: ref<PlayerPuppet>, opt nativeCamp: EntityID) -> String {
    let permitted = new EntityID();
    if EntityID.IsDefined(nativeCamp) && PHETowerArrival.PermitsIdleCampActor(this.GetGameInstance(), player, nativeCamp) {
      permitted = nativeCamp;
    }
    return this.NativePanamActivityReasonFor(player, permitted);
  }

  private func NativePanamActivityReasonFor(player: ref<PlayerPuppet>, nativeCamp: EntityID) -> String {
    let game = this.GetGameInstance();
    if !IsDefined(player) || !PHEConfig.Get(game).activityCompatibility { return ""; }
    let provider = PHEStandaloneCompanion.Get(game);
    if !provider.UsesStandalone() { return ""; }
    let now = this.Now();
    let scoped = EntityID.IsDefined(nativeCamp);
    // A permissive arrival result is never stored in the ordinary speech cache.
    if !scoped && now < this.m_nativePanamCheckAt && now >= this.m_nativePanamCheckAt - 0.25 { return this.m_nativePanamReason; }
    if !scoped {
      this.m_nativePanamCheckAt = now + 0.25;
      this.m_nativePanamReason = "";
    }
    let permitted = scoped;
    let position = player.GetWorldPosition();
    let nearby = PHEDeps.NearbyPanams(game, player, PHECompanion.NativePanamActivityRadius());
    for actor in nearby {
      let actorPosition = actor.GetWorldPosition();
      if !provider.Owns(actor.GetEntityID()) && AbsF(position.Z - actorPosition.Z) <= 3.0
        && !(permitted && Equals(nativeCamp, actor.GetEntityID()))
        && (GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInScene(actor.GetEntityID())
          || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor)) {
        if !scoped { this.m_nativePanamReason = "Panam is in a nearby native activity"; }
        return "Panam is in a nearby native activity";
      }
    }
    return "";
  }

  // The native default scene binds V while Johnny idles at home. Resolve its
  // exact dynamic scene actor, not any Silverhand placed by a story or mod.
  // An unresolved or ambiguous reference cannot authorize a scene exception.
  public func NativeHomeJohnny() -> ref<ScriptedPuppet> {
    let names: array<CName>;
    let reference = CreateEntityReference("", names);
    reference.dynamicEntityUniqueName = n"a_johnny_default_Johnny";
    let ids: array<EntityID>;
    GetFixedEntityIdsFromEntityReference(reference, this.GetGameInstance(), ids);
    if ArraySize(ids) != 1 { return null; }
    let actor = GameInstance.FindEntityByID(this.GetGameInstance(), ids[0]) as ScriptedPuppet;
    if !IsDefined(actor) || !actor.IsAttached() || actor.GetRecordID() != t"Character.Silverhand" { return null; }
    return actor;
  }

  // Apartment Toys keeps its invisible H10 sleigh controller in a scene while
  // idle. Recognize only that exact dynamic actor, never the generic record.
  // Its public loading/flight facts and live actor state must remain idle.
  public func IdleHomeSleigh(actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !IsDefined(actor) || !actor.IsAttached() || actor.GetRecordID() != t"Character.invisible_npc"
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(actor)) { return false; }
    let q = GameInstance.GetQuestsSystem(game);
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    let workspots = GameInstance.GetWorkspotSystem(game);
    if !IsDefined(q) || !IsDefined(scenes) || !IsDefined(workspots)
      || q.GetFact(n"av_toy_flying") != 0 || q.GetFact(n"av_toy_loading") != 0
      || !scenes.IsEntityInScene(actor.GetEntityID()) || scenes.IsEntityInDialogue(actor.GetEntityID())
      || workspots.IsActorInWorkspot(actor) { return false; }
    let names: array<CName>;
    let reference = CreateEntityReference("", names);
    reference.dynamicEntityUniqueName = n"invis_sleigh_h10";
    let ids: array<EntityID>;
    GetFixedEntityIdsFromEntityReference(reference, game, ids);
    if ArraySize(ids) != 1 { return false; }
    if NotEquals(ids[0], actor.GetEntityID()) { return false; }
    let original = GameInstance.FindEntityByID(game, ids[0]) as ScriptedPuppet;
    return IsDefined(original) && Equals(original, actor);
  }

  // Only ordinary H10 free movement under the positively identified idle
  // default scene is compatible. No foreign actor, workspot, tier or fact is
  // stopped or changed. All callers recheck this during their own performance.
  public func HomeAmbientGameplay(player: ref<PlayerPuppet>, opt allowNativeCall: Bool) -> Bool {
    let game = this.GetGameInstance();
    let owner = PHEStandaloneCompanion.Get(game);
    if !IsDefined(player) || !PHEActivities.AtHome(player) || !owner.UsesStandalone()
      || !PHEConfig.Get(game).activityCompatibility
      || player.IsDead() || player.IsInCombat() || IsDefined(GetMountedVehicle(player))
      || this.InMenu() || this.InBraindance() || StrLen(this.ExternalModActivityReason()) > 0
      || StrLen(owner.NativeEndingReason()) > 0 { return false; }
    let board = this.PlayerState(player);
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 2 { return false; }
    let blackboards = GameInstance.GetBlackboardSystem(game);
    let phone = GameInstance.GetPhoneManager(game);
    if !IsDefined(phone) || !allowNativeCall && phone.IsPhoneCallActive()
      || !IsDefined(blackboards.Get(GetAllBlackboardDefs().UI_System))
      || !IsDefined(blackboards.Get(GetAllBlackboardDefs().Braindance)) { return false; }
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    let workspots = GameInstance.GetWorkspotSystem(game);
    if !IsDefined(scenes) || !IsDefined(workspots) || !scenes.IsEntityInScene(player.GetEntityID())
      || scenes.IsEntityInDialogue(player.GetEntityID()) || workspots.IsActorInWorkspot(player) { return false; }
    let q = GameInstance.GetQuestsSystem(game);
    if q.GetFact(n"johnny_default_first_time_intro_active") > 0 || q.GetFact(n"johnny_default_sit_active") > 0
      || q.GetFact(n"holo_setup_started") > 0 || q.GetFact(n"av_toy_flying") != 0
      || q.GetFact(n"av_toy_loading") != 0 { return false; }
    let johnny = this.NativeHomeJohnny();
    let position = player.GetWorldPosition();
    if !IsDefined(johnny) { return false; }
    let johnnyPosition = johnny.GetWorldPosition();
    if johnny.IsDead() || ScriptedPuppet.IsDefeated(johnny) || NPCPuppet.IsInCombat(johnny)
      || Vector4.Distance(position, johnnyPosition) > 20.0
      || AbsF(position.Z - johnnyPosition.Z) > 2.0
      || !scenes.IsEntityInScene(johnny.GetEntityID()) || scenes.IsEntityInDialogue(johnny.GetEntityID())
      || !workspots.IsActorInWorkspot(johnny) || IsDefined(GetMountedVehicle(johnny)) { return false; }
    let nearby: array<ref<NPCPuppet>> = player.GetNPCsAroundObject(20.0);
    // Do not infer an empty/partial actor observation to mean native freedom.
    if ArraySize(nearby) == 0 || ArraySize(nearby) > 64 { return false; }
    let observedJohnny = false;
    for actor in nearby {
      if !IsDefined(actor) || !actor.IsAttached() { return false; }
      let actorPosition = actor.GetWorldPosition();
      if AbsF(position.Z - actorPosition.Z) <= 2.0 {
        let id = actor.GetEntityID();
        if Equals(id, johnny.GetEntityID()) {
          observedJohnny = true;
        } else if !PHEPartnerPresentation.Get(game).OwnsHomePerformance(actor) && !this.IdleHomeSleigh(actor) {
          if scenes.IsEntityInDialogue(id) || scenes.IsEntityInScene(id) || NPCPuppet.IsInCombat(actor) { return false; }
        }
      }
    }
    return observedJohnny;
  }

  // Why she must stay quiet right now, or an empty string when she may speak.
  public func QuietReason(player: ref<PlayerPuppet>, opt presentationRequest: Int32, opt presentationReservation: EntityID, opt nativeCamp: EntityID) -> String {
    if EntityID.IsDefined(nativeCamp) && !PHETowerArrival.PermitsIdleCampActor(this.GetGameInstance(), player, nativeCamp) {
      return "the native camp handoff is not ready";
    }
    return this.QuietReasonFor(player, presentationRequest, presentationReservation, nativeCamp);
  }

  // Journey observation may survive our exact binding probe. This does not
  // permit speech or a new scene, and retains every other quiet/context guard.
  public func RoadsideObservationReason(player: ref<PlayerPuppet>, id: EntityID) -> String {
    let none: EntityID;
    return this.QuietReasonFor(player, 0, none, none, id);
  }

  private func QuietReasonFor(player: ref<PlayerPuppet>, presentationRequest: Int32, presentationReservation: EntityID, nativeCamp: EntityID, opt bindingObservation: EntityID) -> String {
    let external = this.ExternalActivityReason();
    if StrLen(external) > 0 { return external; }
    let nativeActivity = this.NativePanamActivityReasonFor(player, nativeCamp);
    if StrLen(nativeActivity) > 0 { return nativeActivity; }
    let quests = GameInstance.GetQuestsSystem(this.GetGameInstance());
    let observingProbe = EntityID.IsDefined(bindingObservation)
      && PHEAffection.Get(this.GetGameInstance()).BindingProbeOwns(bindingObservation)
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).HasLease(bindingObservation, n"affection");
    if !observingProbe && (quests.GetFact(n"phe_affection_request") > 0 || quests.GetFact(n"phe_affection_running") > 0
      || quests.GetFact(n"phe_affection_return") > 0) {
      return "a moment with Panam is running or returning the companion";
    }
    let presentation = PHEPartnerPresentation.Get(this.GetGameInstance());
    if IsDefined(presentation) && presentation.IsBusy() && !presentation.AllowsVoice(presentationRequest)
      && !presentation.OwnsReservation(presentationReservation) {
      return "a partner conversation is using Panam's scene actor";
    }
    let state: ref<IBlackboard> = this.PlayerState(player);
    if !IsDefined(state) {
      return "player state is not available yet";
    }
    let tier: Int32 = state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier);
    if tier < 1 { return "gameplay is still loading"; }
    if tier > 2 {
      return "a scene is running (scene tier " + IntToString(tier) + ")";
    }
    // IsEntityInScene(player) alone reported V as owned by a scene while he stood around freely
    // (9 November 2026), which silenced her and refused every moment. Together with a scene tier
    // above full gameplay it still catches dialogues at tier 2 that the tier check above lets through.
    if tier == 2 && GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(player.GetEntityID())
      && !this.HomeAmbientGameplay(player)
      && !EntityID.IsDefined(nativeCamp) {
      return "a dialogue scene owns V (scene tier " + IntToString(tier) + ")";
    }
    if this.InBraindance() {
      return "a braindance is running";
    }
    if this.InMenu() {
      return "a menu is open";
    }
    return "";
  }

  // CET only reports exported activity state. A missing polling helper expires
  // after two seconds, so a reload cannot leave all conversation muted forever.
  public func UpdateExternalActivities(date: Bool, menu: Bool) -> Void {
    if this.m_externalDate && !date || !this.m_externalDate && date
      || this.m_externalMenu && !menu || !this.m_externalMenu && menu {
      PHELog.Info(this.GetGameInstance(), "compatibility", "external date " + (date ? "active" : "inactive") + ", call menu " + (menu ? "open" : "closed") + ".");
    }
    this.m_externalDate = date;
    this.m_externalMenu = menu;
    this.m_externalSeen = this.Now();
  }

  // This is an observed request, not playback confirmation. Use the registered
  // recording's duration instead of guessing how long a foreign UI stays quiet.
  public func OnExternalVoice(entry: CName, label: String) -> Void {
    let duration = PHEDeps.Duration(this.GetGameInstance(), entry);
    if duration <= 0.0 || duration > 300.0 {
      PHELog.Warn(this.GetGameInstance(), "compatibility", "no usable duration for external recording " + label + ".");
      return;
    }
    this.m_externalAudioUntil = MaxF(this.m_externalAudioUntil, this.Now() + duration + 0.25);
    PHELog.Info(this.GetGameInstance(), "compatibility", "observed external recording request " + label + "; allowing " + FloatToStringPrec(duration, 2) + " s before own speech.");
  }

  private func CooldownReady(key: CName) -> Bool {
    let i: Int32 = ArrayFindFirst(this.m_cooldownKeys, key);
    return i < 0 || this.Now() >= this.m_cooldownUntil[i];
  }

  private func SetCooldown(key: CName, seconds: Float) -> Void {
    let until: Float = this.Now() + seconds;
    let i: Int32 = ArrayFindFirst(this.m_cooldownKeys, key);
    if i < 0 {
      ArrayPush(this.m_cooldownKeys, key);
      ArrayPush(this.m_cooldownUntil, until);
    } else {
      this.m_cooldownUntil[i] = until;
    }
  }

  // Urgent and earned reactions still have a fallback. Idle talk can wait for a fresh subject.
  private func Pick(category: CName, ambient: Bool) -> String {
    let all: array<String> = PHEVoiceBank.Category(category);
    let usable: array<String> = PHEVoice.Usable(this.GetGameInstance(), all);
    let lines: array<String>;
    for line in usable {
      if !ArrayContains(this.m_blockedLines, StringToName(line)) { ArrayPush(lines, line); }
    }
    let count: Int32 = ArraySize(lines);
    if count == 0 {
      return "";
    }
    let start: Int32 = RandRange(0, count);
    let i: Int32 = 0;
    while i < count {
      let candidate: String = lines[(start + i) % count];
      if ambient {
        if this.AmbientTopicFresh(PHEDirector.AmbientTopic(category, candidate)) { return candidate; }
      } else if !ArrayContains(this.m_recent, candidate) {
        this.Remember(candidate);
        return candidate;
      }
      i += 1;
    }
    if ambient { return ""; }
    this.Remember(lines[start]);
    return lines[start];
  }
  public func BlockLine(id: String, blocked: Bool) -> Bool {
    let ids = PHEVoiceBank.Ids();
    if !ArrayContains(ids, id) { return false; }
    let key = StringToName(id);
    let index = ArrayFindFirst(this.m_blockedLines, key);
    if blocked && index < 0 { ArrayPush(this.m_blockedLines, key); }
    if !blocked && index >= 0 { ArrayErase(this.m_blockedLines, index); }
    return true;
  }

  private func Remember(stringId: String) -> Void {
    ArrayPush(this.m_recent, stringId);
    if ArraySize(this.m_recent) > 12 {
      ArrayErase(this.m_recent, 0);
    }
  }

  private func AmbientMinute() -> Int32 {
    let time = GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime();
    return GameTime.Days(time) * 1440 + GameTime.Hours(time) * 60 + GameTime.Minutes(time);
  }

  private func AmbientTopicFresh(topic: CName) -> Bool {
    let index = ArrayFindFirst(this.m_ambientTopics, topic);
    if index < 0 || index >= ArraySize(this.m_ambientHeardAt) { return true; }
    let elapsed = this.AmbientMinute() - this.m_ambientHeardAt[index];
    return elapsed < 0 || elapsed >= 180;
  }

  private func RememberAmbientTopic(topic: CName) -> Void {
    if ArraySize(this.m_ambientTopics) != ArraySize(this.m_ambientHeardAt) {
      ArrayClear(this.m_ambientTopics);
      ArrayClear(this.m_ambientHeardAt);
    }
    let index = ArrayFindFirst(this.m_ambientTopics, topic);
    if index >= 0 {
      ArrayErase(this.m_ambientTopics, index);
      ArrayErase(this.m_ambientHeardAt, index);
    }
    if ArraySize(this.m_ambientTopics) >= 64 {
      ArrayErase(this.m_ambientTopics, 0);
      ArrayErase(this.m_ambientHeardAt, 0);
    }
    ArrayPush(this.m_ambientTopics, topic);
    ArrayPush(this.m_ambientHeardAt, this.AmbientMinute());
  }

  private func Blocked(text: String) -> Void {
    if NotEquals(text, this.m_blockedReason) {
      this.m_blockedReason = text;
      PHELog.Trace(this.GetGameInstance(), "companion", text);
    }
  }

  private func HoldsHomeAmbient(category: CName, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>,
    partner: ref<PHEPartner>) -> Bool {
    let voluntary = Equals(category, n"gift") || Equals(category, n"affection") || Equals(category, this.m_giftLine)
      || PHEVoice.IsAmbientPresentation(category) && NotEquals(category, n"stealth_start");
    if !voluntary || !IsDefined(actor) || !PHEActivities.AtHome(player) { return false; }
    if IsDefined(partner) && partner.HasPendingSharedWake() {
      this.Blocked("H10 companion dialogue waiting for the shared morning.");
      return true;
    }
    if !this.CooldownReady(n"h10_ambient_sight") { return true; }
    let reason = PHEHomeArea.Get(player.GetGame()).WakeRoomBlockReason(player, actor);
    if StrLen(reason) == 0 { return false; }
    this.SetCooldown(n"h10_ambient_sight", 2.0);
    this.Blocked("H10 companion dialogue waiting: " + reason + ".");
    return true;
  }

  // Tries to speak a line of the category. Logs every reason for staying silent.
  private func TrySpeak(category: CName, switchOn: Bool, cooldown: Float, panam: ref<ScriptedPuppet>,
    player: ref<PlayerPuppet>, opt homeSightChecked: Bool) -> Bool {
    if PHEPartner.AwaitingTowerReunion(this.GetGameInstance()) { return false; }
    let ride = PHEStandaloneCompanion.Get(this.GetGameInstance()).RoadsideRide();
    let partner = PHEPartner.Get(this.GetGameInstance());
    if PHEVoice.IsAmbientPresentation(category) && (partner.IsTalking() || partner.WaitingForRoadsideChoice()
      || partner.RoadsideAmbientCoolingDown() || partner.ReservesRoadsideAmbient(panam)
      || IsDefined(ride) && ride.AwaitingInvitation(panam, this.Now()) && partner.RoadsideOfferReady()) {
      this.Blocked(NameToString(category) + " waiting: a partner conversation takes priority.");
      return false;
    }
    let name: String = NameToString(category);
    let config: ref<PHEConfig> = PHEConfig.Get(this.GetGameInstance());
    if !config.companionVoice || !switchOn {
      this.Blocked(name + " skipped: switched off in the settings.");
      return false;
    }
    if PHECompanion.IsCombatPraise(category) && !this.PraiseAllowed() {
      this.Blocked(name + " skipped: civilian violence or a police-kill check takes priority.");
      return false;
    }
    if IsNameValid(this.m_priorityReaction) && NotEquals(category, this.m_priorityReaction)
      && this.Now() <= this.m_priorityReactionUntil && config.jealousy {
      this.Blocked(name + " skipped: a witnessed-violence reaction is waiting.");
      return false;
    }
    let quiet: String = this.QuietReason(player);
    if StrLen(quiet) > 0 {
      this.Blocked("speech paused: " + quiet + ".");
      return false;
    }
    if !this.CooldownReady(category) {
      this.Blocked(name + " skipped: on cooldown.");
      return false;
    }
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if voice.IsBusy() {
      this.Blocked(name + " skipped: she is still speaking.");
      return false;
    }
    if !homeSightChecked && this.HoldsHomeAmbient(category, player, panam, partner) { return false; }
    if voice.WantsAmbientPresentation(category, player, panam) && !voice.AmbientPresentationReady(player, panam) {
      this.Blocked(name + " waiting: V and Panam need a quiet stationary moment.");
      return false;
    }
    // Married, every other line of a situation comes from her married lines of the voice pack.
    // Her mood decides which lines she uses. Cold, her tender lines become short ones.
    let source: CName = category;
    let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
    if IsDefined(relationship) {
      source = relationship.Filter(category);
    }
    if !IsNameValid(source) {
      this.Blocked(name + " skipped: she is not in the mood (" + PHERelationship.MoodName(relationship.Mood()) + ").");
      return false;
    }
    if Equals(source, category) {
      source = this.MarriedVariant(category, player);
    }
    let ambient = PHEDirector.TracksAmbientTopic(category);
    let line = this.Pick(source, ambient);
    if StrLen(line) == 0 {
      if ambient {
        this.SetCooldown(category, 30.0);
        this.Blocked(name + " skipped: no fresh ambient topic.");
      } else {
        this.Blocked(name + " skipped: no lines in this category.");
      }
      return false;
    }
    let previousRequest = voice.CurrentRequest();
    if voice.Say(panam, line, category) {
      // The cooldown is committed in OnLineOutcome once Audioware confirmed or failed the line.
      this.m_inFlight = category;
      this.m_inFlightCooldown = cooldown;
      this.m_fieldRequest = voice.CurrentRequest();
      this.m_fieldCategory = category;
      this.m_fieldAmbientTopic = ambient ? PHEDirector.AmbientTopic(source, line) : n"";
      this.m_blockedReason = "";
      return true;
    }
    // The line could not even start (Say logged why). Count it as a failure, so the category
    // waits 10 seconds and a greeting gives up after two tries instead of retrying every tick.
    this.RecordRejectedFieldLine(voice, previousRequest, category);
    return false;
  }

  private func RecordRejectedFieldLine(voice: ref<PHEVoice>, previousRequest: Int32, category: CName) -> Void {
    let request = voice.CurrentRequest();
    // Submission failures already publish an outcome. Preflight refusals do
    // not create a request and still need their one local failure receipt.
    if request != previousRequest && voice.OutcomeOf(request) != 0 { return; }
    this.OnLineOutcome(category, false);
  }

  // Called by PHEVoice for every line that was started.
  public func OnLineOutcome(category: CName, confirmed: Bool) -> Void {
    if IsNameValid(this.m_fieldAmbientTopic) && Equals(category, this.m_fieldCategory)
      && PHEVoice.Get(this.GetGameInstance()).CurrentRequest() == this.m_fieldRequest {
      if confirmed { this.RememberAmbientTopic(this.m_fieldAmbientTopic); }
      this.m_fieldAmbientTopic = n"";
    }
    let cooldown: Float = Equals(category, this.m_inFlight) ? this.m_inFlightCooldown : 30.0;
    this.m_inFlight = n"";
    if Equals(category, n"gift") && this.m_giftPending {
      this.m_giftPending = false;
      if confirmed {
        this.GiveGift();
      }
    }
    let greeting: Bool = Equals(category, n"greeting") || Equals(category, n"reunion");
    if confirmed {
      if Equals(category, this.m_priorityReaction) {
        this.m_priorityReaction = n"";
        this.m_priorityReactionUntil = 0.0;
      }
      this.SetCooldown(category, cooldown);
      this.m_lastLineAt = this.Now();
      if greeting {
        this.m_greetPending = false;
      }
    } else {
      this.SetCooldown(category, 10.0);
      // A greeting is tried at most twice per arrival, so a broken entry cannot repeat forever.
      if greeting {
        this.m_greetFailures += 1;
        if this.m_greetFailures >= 2 {
          this.m_greetPending = false;
          PHELog.Warn(this.GetGameInstance(), "companion", "greeting failed twice, giving up until she arrives again.");
        }
      }
    }
  }

  // ---------------------------------------------------------------- tick

  public func OnTick(generation: Int32) -> Void {
    if generation != this.m_generation {
      return;
    }
    this.ScheduleTick(1.0);
    this.m_lastTickAt = this.Now();
    this.m_tickCount += 1;
    this.m_restartCount = 0;

    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = this.Player();
    if !IsDefined(player) {
      return;
    }
    PHEEndingBridge.Get(game).RefreshCallPreference();
    let standalone = PHEStandaloneCompanion.Get(game);
    standalone.Tick(player);
    standalone.ObserveRoadsideRide(player);

    // Runs on every tick, whether or not Panam is a companion right now.
    PHETowerArrival.Check(game, player);
    let romance: ref<PHERomance> = PHERomance.Get(game);
    if IsDefined(romance) {
      romance.Tick(player);
    }
    let events: ref<PHEEvents> = PHEEvents.Get(game);
    if IsDefined(events) {
      events.Tick(player);
    }
    let affection: ref<PHEAffection> = PHEAffection.Get(game);
    if IsDefined(affection) {
      affection.Tick(player);
    }
    let epilogue: ref<PHEEpilogue> = PHEEpilogue.Get(game);
    if IsDefined(epilogue) {
      epilogue.Tick(player);
    }

    // Every two seconds, no Panam near V can be grabbed or taken down, whether she follows V,
    // was just sent home, or belongs to the camp.
    // Turning the setting off switches the prompts back on for the Panams near V once.
    let protect: Bool = PHEConfig.Get(game).protectPanam;
    if protect && this.m_tickCount % 2 == 0 {
      let covered: Int32 = PHEDeps.ProtectNearbyPanams(game, player, true);
      if covered > 0 && !this.m_protectLogged {
        this.m_protectLogged = true;
        PHELog.Info(game, "companion", "requested switching off the grab and takedown prompts on " + IntToString(covered) + " Panam(s) near V.");
      }
    } else if !protect && this.m_protectLogged {
      this.m_protectLogged = false;
      PHEDeps.ProtectNearbyPanams(game, player, false);
      PHELog.Info(game, "companion", "requested switching the grab and takedown prompts on Panam back on, because the setting was turned off.");
    }

    let sink: ref<PHELogSink> = PHELogSink.Get(game);
    if this.m_tickCount == 30 && !this.m_warnedNoLog && IsDefined(sink) && !sink.IsReady() {
      this.m_warnedNoLog = true;
      PHEDeps.Notify(game, "Panam Happy Ending: the CET helper is not running, so nothing is written to PanamHappyEnding.log.");
    }

    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    let distance: Float = IsDefined(panam) ? Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) : -1.0;
    let withV: Bool = IsDefined(panam) && distance <= 25.0;
    this.m_distance = distance;
    // The exact distance is not part of the state, so the log only gets a line when she joins or
    // leaves V, not once per second while she walks. Status() reports the current distance.
    if IsDefined(panam) && !withV {
      state = "in your squad but more than 25 m away";
    }
    if NotEquals(state, this.m_panamState) {
      this.m_panamState = state;
      PHELog.Info(game, "companion", "Panam: " + state + ".");
    }

    if withV && !this.m_withV {
      // She counts as newly arrived after at least a minute apart (or after a load). After half
      // an hour apart, a partner greets V with a reunion line instead.
      this.m_withVSince = this.Now();
      this.m_awayLong = this.m_awaySince > 0.0 && this.Now() - this.m_awaySince > 1800.0;
      if this.Now() - this.m_awaySince > 60.0 || this.m_tickCount < 30 {
        this.m_greetPending = true;
        this.m_greetFailures = 0;
      }
    }
    if !withV && this.m_withV {
      this.m_awaySince = this.Now();
    }
    this.m_withV = withV;
    PHEVoice.Get(game).ObserveAmbientContext(player, panam);
    let partner: ref<PHEPartner> = PHEPartner.Get(game);
    if IsDefined(partner) {
      // Clear a stale arrival greeting before the shared wake can complete
      // and clear its pending flag in the partner tick.
      if this.m_greetPending && (partner.HasPendingSharedWake()
        || this.m_tickCount < 30 && partner.CompletedSharedMorningToday()) && PHEActivities.AtHome(player) {
        this.m_greetPending = false;
      }
      partner.Tick(player, withV);
    }
    PHEActivities.Get(game).Tick(player);
    if !withV {
      // Forget the fight state while she is away, so she never comments on a fight she missed.
      this.m_greetPending = false;
      this.m_combatState = -1;
      this.m_fightActive = false;
      this.m_hardFight = false;
      this.m_pendingEnd = n"";
      return;
    }

    let playerState: ref<IBlackboard> = this.PlayerState(player);
    let combat: Int32 = IsDefined(playerState) ? playerState.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) : -1;
    let config: ref<PHEConfig> = PHEConfig.Get(game);
    if combat != this.m_combatState {
      this.OnCombatChanged(this.m_combatState, combat, panam, player);
      this.m_combatState = combat;
    }

    if this.TickPriorityReaction(panam, player) {
      return;
    }

    if combat == EnumInt(gamePSMCombat.InCombat) {
      if this.HealthPercent(player) < 35.0 {
        this.m_hardFight = true;
        this.TrySpeak(n"v_hurt", config.injuryCallouts, 45.0, panam, player);
      } else if this.HealthPercent(panam) < 35.0 {
        this.TrySpeak(n"panam_hurt", config.injuryCallouts, 90.0, panam, player);
      } else if this.m_fightActive && this.Now() - this.m_fightStartedAt > 15.0 {
        // During a longer fight she swears and taunts, at most every 40 seconds.
        this.TrySpeak(n"combat_bark", config.combatCallouts && config.everydayTalk, 40.0, panam, player);
      }
      return;
    }

    if IsNameValid(this.m_pendingEnd) {
      if this.Now() > this.m_pendingEndUntil {
        this.m_pendingEnd = n"";
      } else {
        if !PHEVoice.Get(game).IsBusy() && this.TrySpeak(this.m_pendingEnd, config.combatCallouts, 30.0, panam, player) {
          this.m_pendingEnd = n"";
        }
        return;
      }
    }

    // A disabled greeting is skipped. A pending greeting keeps its place while
    // Panam walks into range, without blocking unrelated field reactions.
    let together: Bool = config.partnerTalk && PHEPartner.IsPartner(game);
    if !config.greeting { this.m_greetPending = false; }
    if this.m_greetPending {
      if distance <= 12.0 {
        let greeting: CName = together && this.m_awayLong ? n"reunion" : n"greeting";
        if this.TrySpeak(greeting, config.greeting, 600.0, panam, player) { return; }
      }
    }
    if together {
      this.TickPartnerTalk(panam, player);
    }
  }

  // Lets the partner system ask for one of her lines (for example after a finished job) through the
  // same checks, cooldowns and outcome handling as her field lines. Only while she is with V, out
  // of combat and stealth, and not while an end-of-fight line is still waiting.
  public func SpeakPartnerLine(category: CName, switchOn: Bool, cooldown: Float) -> Bool {
    let player: ref<PlayerPuppet> = this.Player();
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) || !this.m_withV {
      return false;
    }
    if this.m_combatState != EnumInt(gamePSMCombat.OutOfCombat) || IsNameValid(this.m_pendingEnd) {
      return false;
    }
    return this.TrySpeak(category, switchOn, cooldown, panam, player);
  }

  // Shared-job reactions retain both the witnessed object and its ID. Returning
  // a request means accepted only; the partner polls that request's outcome.
  public func RequestSharedJobLine(category: CName, original: ref<ScriptedPuppet>, actor: EntityID) -> Int32 {
    let player = this.Player();
    if !IsDefined(player) || !IsDefined(original) || !original.IsAttached() || original.IsDead()
      || ScriptedPuppet.IsDefeated(original) || NotEquals(original.GetEntityID(), actor) || !this.m_withV { return 0; }
    let state: String;
    let current = PHEDeps.FindPanam(state);
    if !IsDefined(current) || NotEquals(current, original) || NotEquals(current.GetEntityID(), actor)
      || Vector4.Distance(player.GetWorldPosition(), original.GetWorldPosition()) > 25.0
      || this.m_combatState != EnumInt(gamePSMCombat.OutOfCombat) || IsNameValid(this.m_pendingEnd) { return 0; }
    if !this.TrySpeak(category, PHEConfig.Get(this.GetGameInstance()).partnerJobs, 60.0, original, player) { return 0; }
    return PHEVoice.Get(this.GetGameInstance()).CurrentRequest();
  }

  // The married counterpart of a situation, every other time she speaks in it, while she is warm
  // and the pack lines are on. In the Badlands, every other married road line is the desert one.
  private func MarriedVariant(category: CName, player: ref<PlayerPuppet>) -> CName {
    let game: GameInstance = this.GetGameInstance();
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if !PHEConfig.Get(game).packLines || !PHEPartner.IsMarried(game) || (IsDefined(relationship) && relationship.IsCold()) {
      return category;
    }
    let married: CName = n"";
    if Equals(category, n"morning") {
      married = n"married_morning";
    } else if Equals(category, n"night") {
      married = n"married_night";
    } else if Equals(category, n"reunion") {
      married = n"married_reunion";
    } else if Equals(category, n"after_fight") {
      if this.m_hardFight { married = n"married_after_fight"; }
    } else if Equals(category, n"combat_start") {
      married = n"married_combat_start";
    } else if Equals(category, n"combat_end") {
      let hour = GameTime.Hours(GameInstance.GetTimeSystem(game).GetGameTime());
      married = hour >= 20 || hour < 4 ? n"married_combat_end" : n"married_combat_end_day";
    } else if Equals(category, n"combat_end_hard") {
      married = n"married_combat_end_hard";
    } else if Equals(category, n"job_done") {
      married = n"married_job_done";
    } else if Equals(category, n"drive_together") {
      married = n"married_drive";
    }
    if !IsNameValid(married) {
      return category;
    }
    this.m_marriedTurn += 1;
    return this.m_marriedTurn % 2 == 1 ? married : category;
  }

  // True while the companion Panam is within 25 m of V.
  public func IsWithV() -> Bool {
    return this.m_withV;
  }

  // A reaction she says at once, also during a fight, for example when V kills a passer-by in
  // front of her. Only while she is with V.
  public func SpeakNow(category: CName, cooldown: Float) -> Bool {
    let player: ref<PlayerPuppet> = this.Player();
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) || !this.m_withV {
      return false;
    }
    return this.TrySpeak(category, PHEConfig.Get(this.GetGameInstance()).jealousy, cooldown, panam, player);
  }

  private static func IsCombatPraise(category: CName) -> Bool {
    return Equals(category, n"kill_by_v") || Equals(category, n"combat_bark")
      || Equals(category, n"combat_start") || Equals(category, n"stealth_blown")
      || Equals(category, n"after_fight") || Equals(category, n"combat_end") || Equals(category, n"combat_end_hard")
      || Equals(category, n"job_done") || Equals(category, n"celebrate") || StrBeginsWith(NameToString(category), "partner_job_");
  }

  public func PraiseAllowed() -> Bool {
    return !this.m_fightTainted && this.Now() >= this.m_combatPraiseUntil && this.Now() >= this.m_combatPraiseHoldUntil;
  }

  // Police are assessed for up to five seconds by PHEEvents. Hold praise while
  // that classification is unresolved, without treating a quest officer as a crime.
  public func HoldCombatPraise(seconds: Float) -> Void {
    this.m_combatPraiseHoldUntil = MaxF(this.m_combatPraiseHoldUntil, this.Now() + seconds);
  }

  // Neutral observation is independent of the relationship/jealousy setting:
  // a non-partner should not cheer a passer-by's death either.
  public func SuppressViolencePraise() -> Void {
    this.m_fightTainted = this.m_fightActive;
    this.m_combatPraiseUntil = this.Now() + 60.0;
    this.m_pendingEnd = n"";
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if IsDefined(voice) && voice.IsBusy() && voice.CurrentRequest() == this.m_fieldRequest
      && PHECompanion.IsCombatPraise(this.m_fieldCategory) {
      voice.Cancel(this.m_fieldRequest);
    }
  }

  public func OnWitnessedViolence() -> Void {
    this.SuppressViolencePraise();
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    // Only a field line requested by this controller can be interrupted here.
    // A partner/epilogue conversation has a different request and is left alone.
    if IsDefined(voice) && voice.IsBusy() && voice.CurrentRequest() == this.m_fieldRequest
      && NotEquals(this.m_fieldCategory, n"violence") {
      voice.Cancel(this.m_fieldRequest);
    }
    if !IsNameValid(this.m_priorityReaction) && this.CooldownReady(n"violence") {
      this.m_priorityReaction = n"violence";
      this.m_priorityReactionUntil = this.Now() + 20.0;
    }
    if IsNameValid(this.m_priorityReaction) {
      this.SpeakNow(this.m_priorityReaction, 30.0);
    }
  }

  private func TickPriorityReaction(panam: ref<ScriptedPuppet>, player: ref<PlayerPuppet>) -> Bool {
    if !IsNameValid(this.m_priorityReaction) {
      return false;
    }
    let config: ref<PHEConfig> = PHEConfig.Get(this.GetGameInstance());
    if !config.jealousy || !config.companionVoice || this.Now() > this.m_priorityReactionUntil {
      this.m_priorityReaction = n"";
      this.m_priorityReactionUntil = 0.0;
      return false;
    }
    this.TrySpeak(this.m_priorityReaction, true, 30.0, panam, player);
    return true;
  }

  private static func SharingVehicle(game: GameInstance, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>) -> Bool {
    if !VehicleComponent.IsMountedToVehicle(game, player) {
      return false;
    }
    let mounting = GameInstance.GetMountingFacility(game);
    let playerMount: MountingInfo = mounting.GetMountingInfoSingleWithObjects(player);
    let panamMount: MountingInfo = mounting.GetMountingInfoSingleWithObjects(panam);
    return EntityID.IsDefined(playerMount.parentId) && Equals(playerMount.parentId, panamMount.parentId);
  }

  // Her partner lines out of combat. Each one belongs to a situation, and at most one is tried
  // per tick. A quiet stretch only counts after two minutes together and five minutes without
  // any line, so she never talks over herself or rambles.
  private func TickPartnerTalk(panam: ref<ScriptedPuppet>, player: ref<PlayerPuppet>) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let now: Float = this.Now();
    let gameTime: GameTime = GameInstance.GetTimeSystem(game).GetGameTime();
    let hour: Int32 = GameTime.Hours(gameTime);
    let day: Int32 = GameTime.Days(gameTime);

    // A shared ride starts only once both actors occupy the same vehicle.
    // Waiting on foot nearby must not trigger passenger conversation.
    let driving: Bool = PHECompanion.SharingVehicle(game, player, panam);
    if driving && !this.m_driving {
      this.m_drivingSince = now;
    }
    this.m_driving = driving;

    // Nothing is said in between while one of the recorded conversations is running, and the
    // pause before her next own line starts when the conversation ends.
    let partner: ref<PHEPartner> = PHEPartner.Get(game);
    if IsDefined(partner) && (partner.IsTalking() || partner.WaitingForRoadsideChoice()) {
      this.m_lastLineAt = now;
      return;
    }

    // Affection: while V and Panam share an animation within 2.5 m (her kiss, hug or embrace from
    // the Night City Allies menu, or sitting together), she reacts after two seconds, once per shared moment
    // and at most once a minute.
    let workspots: ref<WorkspotGameSystem> = GameInstance.GetWorkspotSystem(game);
    // Vehicle seats are workspots too. They belong to ride dialogue, not affection.
    let sharing: Bool = !VehicleComponent.IsMountedToVehicle(game, player)
      && !VehicleComponent.IsMountedToVehicle(game, panam)
      && Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= 2.5
      && workspots.IsActorInWorkspot(player) && workspots.IsActorInWorkspot(panam);
    if !sharing {
      this.m_sharingSince = 0.0;
      this.m_affectionSaid = false;
    } else {
      if this.m_sharingSince <= 0.0 {
        this.m_sharingSince = now;
      }
      // A short recorded exchange with V's reply when the partner system is free, otherwise one
      // of her single affection lines.
      if !this.m_affectionSaid && now - this.m_sharingSince > 2.0 && this.CooldownReady(n"affection") {
        if this.HoldsHomeAmbient(n"affection", player, panam, partner) { return; }
        if IsDefined(partner) && partner.StartAffection(panam) {
          this.m_affectionSaid = true;
          this.SetCooldown(n"affection", 60.0);
        } else if this.TrySpeak(n"affection", true, 60.0, panam, player, true) {
          this.m_affectionSaid = true;
        }
      }
      return;
    }

    if this.HealthPercent(player) < 50.0 {
      if this.m_lowHealthSince <= 0.0 {
        this.m_lowHealthSince = now;
      }
      if now - this.m_lowHealthSince > 10.0 {
        this.TrySpeak(n"worried", true, 300.0, panam, player);
        return;
      }
    } else {
      this.m_lowHealthSince = 0.0;
    }

    let config: ref<PHEConfig> = PHEConfig.Get(game);
    if driving {
      // A word when the ride starts, then the road. In the rain she worries about the storm.
      if !this.m_driveGreeted && now - this.m_drivingSince > 2.0 {
        this.m_driveGreeted = true;
        if now - this.m_drivingSince < 10.0 && this.TrySpeak(n"drive_start", config.everydayTalk, 600.0, panam, player) {
          return;
        }
      }
      if now - this.m_drivingSince > 30.0 && now - this.m_lastLineAt > 240.0 {
        this.TrySpeak(n"drive_together", true, 360.0, panam, player);
      }
      return;
    }
    this.m_driveGreeted = false;

    // The line after a gift follows as soon as she is free.
    if IsNameValid(this.m_giftLine) {
      if now > this.m_giftLineUntil {
        this.m_giftLine = n"";
      } else if !PHEVoice.Get(game).IsBusy() && this.TrySpeak(this.m_giftLine, config.gifts, 0.0, panam, player) {
        this.m_giftLine = n"";
      }
      return;
    }

    if now - this.m_withVSince < 20.0 || now - this.m_lastLineAt < 20.0 {
      return;
    }
    if hour >= 6 && hour < 10 && this.m_morningDay != day + 1 {
      if IsDefined(partner) && partner.CompletedSharedMorningToday() {
        this.m_morningDay = day + 1;
      }
      if this.m_morningDay != day + 1 && this.TrySpeak(n"morning", true, 60.0, panam, player) {
        this.m_morningDay = day + 1;
        return;
      }
    }
    // The night runs from 22:00 to 03:00 and belongs to the day it started on.
    let nightOf: Int32 = hour < 3 ? day : day + 1;
    if (hour >= 22 || hour < 3) && this.m_nightDay != nightOf {
      if this.TrySpeak(n"night", true, 60.0, panam, player) {
        this.m_nightDay = nightOf;
        return;
      }
    }

    // A gift once per game day, after three quarters of an hour together.
    if config.gifts && now - this.m_withVSince > 2700.0 && this.TryGift(panam, player, day) {
      return;
    }

    // V standing around for a minute and a half in the daytime away from the camp gets a nudge.
    if Vector4.Distance(player.GetWorldPosition(), this.m_stillPosition) > 1.0 {
      this.m_stillPosition = player.GetWorldPosition();
      this.m_stillSince = now;
    } else if config.everydayTalk && now - this.m_stillSince > 90.0 && hour >= 8 && hour < 22
      && PHEDirector.Place(player) != PHEDirector.PlaceCamp() && PHEDirector.Place(player) != PHEDirector.PlaceHome()
      && this.TrySpeak(n"dir_nudge", true, 1200.0, panam, player) {
      this.m_stillSince = now;
      return;
    }

    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    let interval: Float = IsDefined(relationship) ? relationship.QuietInterval() : 300.0;
    if now - this.m_withVSince > 120.0 && now - this.m_lastLineAt > interval {
      // The director picks the pool: her quiet lines, the place, the moment, her married lines.
      let category: CName = n"quiet_moment";
      if config.everydayTalk {
        category = PHEDirector.QuietCategory(this.m_quietTurn, PHEPartner.IsMarried(game), PHEDirector.Place(player), PHEDirector.Raining(game), hour);
      } else if PHEPartner.IsMarried(game) && this.m_quietTurn % 2 == 1 {
        category = n"married";
      }
      this.m_quietTurn += 1;
      if this.TrySpeak(category, true, 240.0, panam, player) {
        PHELog.Trace(game, "companion", "quiet line from " + NameToString(category) + " in " + PHEDirector.PlaceName(PHEDirector.Place(player)) + ".");
      }
    }
  }

  // She hands V something from her own supplies: once per game day (phe_gift_day holds that day
  // + 1), her line first, then the item, then a remark or a toast.
  private func TryGift(panam: ref<ScriptedPuppet>, player: ref<PlayerPuppet>, day: Int32) -> Bool {
    let game: GameInstance = this.GetGameInstance();
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    if quests.GetFact(n"phe_gift_day") == day + 1 {
      return false;
    }
    if this.m_giftPending || !this.TrySpeak(n"gift", true, 600.0, panam, player) {
      return false;
    }
    // The item follows in OnLineOutcome once Audioware confirmed her line. A refused line spends
    // nothing, so she tries again later.
    this.m_giftPending = true;
    return true;
  }

  private func GiveGift() -> Void {
    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = this.Player();
    if !IsDefined(player) {
      return;
    }
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    let day: Int32 = GameTime.Days(GameInstance.GetTimeSystem(game).GetGameTime());
    let index: Int32 = quests.GetFact(n"phe_gifts_given");
    let item: TweakDBID = PHEDirector.GiftItem(index);
    let given: Bool = PHEDirector.Give(game, player, item);
    if given {
      quests.SetFact(n"phe_gift_day", day + 1);
      quests.SetFact(n"phe_gifts_given", index + 1);
    }
    PHELog.Info(game, "companion", "Panam gave V " + TDBID.ToStringDEBUG(item) + (given ? "." : ", but the game refused the item."));
    // Adding an inventory item proves neither drinking nor tasting. The voiced
    // offer already accompanied the real gift; no consumption reply is invented.
    this.m_giftLine = n"";
    this.m_giftLineUntil = 0.0;
  }

  private func OnCombatChanged(previous: Int32, current: Int32, panam: ref<ScriptedPuppet>, player: ref<PlayerPuppet>) -> Void {
    if previous < 0 {
      return;
    }
    let config: ref<PHEConfig> = PHEConfig.Get(this.GetGameInstance());
    let inCombat: Int32 = EnumInt(gamePSMCombat.InCombat);
    let stealth: Int32 = EnumInt(gamePSMCombat.Stealth);
    let outOfCombat: Int32 = EnumInt(gamePSMCombat.OutOfCombat);
    if current != outOfCombat {
      this.m_pendingEnd = n""; // A new fight or stealth makes a waiting end-of-fight line stale.
    }
    if current == inCombat {
      if this.m_fightActive {
        return; // Back from a stealth break inside the same fight.
      }
      this.m_fightActive = true;
      this.m_fightTainted = this.Now() < this.m_combatPraiseUntil;
      this.m_fightStartedAt = this.Now();
      this.m_hardFight = false;
      if previous == stealth {
        this.TrySpeak(n"stealth_blown", config.stealthCallouts, 60.0, panam, player);
      } else {
        this.TrySpeak(n"combat_start", config.combatCallouts, 60.0, panam, player);
      }
    } else if current == stealth && !this.m_fightActive {
      this.TrySpeak(n"stealth_start", config.stealthCallouts, 180.0, panam, player);
    } else if current == outOfCombat && this.m_fightActive {
      if this.m_fightTainted {
        this.m_pendingEnd = n"";
        this.m_fightActive = false;
        this.m_hardFight = false;
        this.m_fightTainted = false;
        this.Blocked("end-of-fight praise skipped: V harmed an innocent person in this fight.");
        return;
      }
      // Only a real end of the fight. Losing sight of the enemies (stealth) is not the end. As
      // partners, every other fight ends with one of her partner lines instead.
      let together: Bool = config.partnerTalk && PHEPartner.IsPartner(this.GetGameInstance());
      if together {
        this.m_afterFightTurn = !this.m_afterFightTurn;
      }
      // The end-of-fight line waits up to eight seconds if she is still finishing a kill line.
      if this.m_hardFight {
        this.m_pendingEnd = n"combat_end_hard";
      } else if together && this.m_afterFightTurn {
        this.m_pendingEnd = n"after_fight";
      } else {
        this.m_pendingEnd = n"combat_end";
      }
      this.m_pendingEndUntil = this.Now() + 8.0;
      if this.TrySpeak(this.m_pendingEnd, config.combatCallouts, 30.0, panam, player) {
        this.m_pendingEnd = n"";
      }
      this.m_fightActive = false;
      this.m_hardFight = false;
    }
  }

  // Called from the NPCPuppet death hook below.
  public func OnEnemyKilledByV(victim: ref<NPCPuppet>) -> Void {
    let player: ref<PlayerPuppet> = this.Player();
    if !IsDefined(player) || !this.m_withV || !this.m_fightActive {
      return;
    }
    if PHEEvents.ExcludesKillPraise(victim) {
      return;
    }
    if NotEquals(GameObject.GetAttitudeBetween(victim, player), EAIAttitude.AIA_Hostile) {
      return;
    }
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(panam) || Equals(victim.GetEntityID(), panam.GetEntityID()) {
      return;
    }
    this.TrySpeak(n"kill_by_v", PHEConfig.Get(this.GetGameInstance()).killReactions, 30.0, panam, player);
  }

  // ---------------------------------------------------------------- test entry points

  // Plays one line on demand, bypassing cooldowns but not the safety checks.
  public func TestLine(variant: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = this.Player();
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    let line: String = variant ? PHEVoiceBank.VariantTestLine() : PHEVoiceBank.TestLine();
    if !IsDefined(panam) {
      PHELog.Warn(game, "test", "Voice test not run: Panam is " + state + ". Call her to join V first.");
      return;
    }
    let quiet: String = this.QuietReason(player);
    if StrLen(quiet) > 0 {
      PHELog.Warn(game, "test", "Voice test not run: " + quiet + ".");
      return;
    }
    PHEVoice.Get(game).Say(panam, line, variant ? n"voice_test_variant" : n"voice_test");
  }

  public func Status() -> String {
    let player: ref<PlayerPuppet> = this.Player();
    let quiet: String = this.QuietReason(player);
    return "session " + IntToString(this.m_generation) + ", ticks " + IntToString(this.m_tickCount)
      + ", last tick " + FloatToStringPrec(this.Now() - this.m_lastTickAt, 1) + " s ago"
      + ", Panam " + this.m_panamState
      + (this.m_distance >= 0.0 ? " (" + FloatToStringPrec(this.m_distance, 0) + " m)" : "")
      + ", greeting " + (this.m_greetPending ? "pending" : "not pending")
      + ", voice bank " + IntToString(PHECompanion.BankSize()) + " lines"
      + ", may speak: " + (StrLen(quiet) == 0 ? "yes" : "no, " + quiet)
      + ", V is " + (PHEVoice.IsMaleV(this.GetGameInstance()) ? "male" : "female")
      + ", last line: " + PHEVoice.Get(this.GetGameInstance()).LastResult();
  }
}

@wrapMethod(NPCPuppet)
protected cb func OnDeath(evt: ref<gameDeathEvent>) -> Bool {
  let result: Bool = wrappedMethod(evt);
  if IsDefined(evt) && IsDefined(evt.instigator) && evt.instigator.IsPlayer() {
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGame());
    if IsDefined(companion) {
      companion.OnEnemyKilledByV(this);
    }
  }
  return result;
}

// Console and CET entry points. In the CET console: GetMod("PanamHappyEnding").VoiceTest(),
// .VoiceTestVariant() and .VoiceStatus().
public static exec func PHEVoiceTest(game: GameInstance) -> Void {
  PHECompanion.Get(game).TestLine(false);
}

public static exec func PHEVoiceTestVariant(game: GameInstance) -> Void {
  PHECompanion.Get(game).TestLine(true);
}

public static exec func PHEVoiceStatus(game: GameInstance) -> Void {
  PHELog.Info(game, "status", PHECompanion.Get(game).Status());
}
