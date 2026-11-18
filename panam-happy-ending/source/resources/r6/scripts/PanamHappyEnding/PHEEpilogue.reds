module PanamHappyEnding

// The shared epilogue, "The Open Road". New runs start after the Tower reunion:
//   1 leave     Rest at the camp until the convoy leaves at dawn (the next 06:00 of game time).
//   2 rehab     Three game days of recovery, one text from Panam per day. The last one confirms
//               that the Relic is gone and the damage is stable.
//   3 campfire  Join the clan at the quiet camp spot after dark (20:00 to 04:00, near the camp spot).
//   4 commit    Stay at the quiet camp spot with Panam. When she is right next to V in the camp, her
//               commitment lines play in her own voice.
//   5 done      phe_married=1 and phe_shared_epilogue_done=1. Both stay set for good.
//
// The commitment was first built as the native q114 "quiet place" scene on the cliff. Its marker
// lives in a q114 world part that only loads during q114, so the scene never spawned Panam in three
// attempts (1 November 2026), and it was dropped. Stage 4 now uses the Night City Allies companion,
// whose lines are proven in game.
//
// The stage and its start day live in facts, so the epilogue survives saving and loading. Every
// stage change, text and voiced line is logged. GetMod("PanamHappyEnding").EpilogueFallback()
// finishes stage 4 when Panam cannot be with V.
public class PHEEpilogue extends ScriptableSystem {
  private let m_queueFailures: Int32;
  private let m_queueLineStarted: Bool;
  private let m_queueRequest: Int32;
  private let m_closeTicks: Int32;
  private let m_sceneRunning: Bool;
  private let m_lastHint: Float;
  private persistent let m_queue: array<CName>;
  private persistent let m_queueCategory: CName;
  private let m_lastStage: Int32;
  private let m_cliffChecked: Bool;
  private let m_lineStarted: Bool;
  private let m_lineRequest: Int32;
  private let m_lastSayFailure: Float;

  public final static func Get(game: GameInstance) -> ref<PHEEpilogue> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEEpilogue") as PHEEpilogue;
  }

  public static func QuestPath() -> String { return "quests/main_quest/prologue/phe_open_road"; }
  public static func PhasePath() -> String { return "quests/main_quest/prologue/phe_open_road/epilogue"; }
  public static func TextsPath() -> String { return "contacts/panam/phe_open_road_texts"; }


  // ---------------------------------------------------------------- facts and time

  private func Quests() -> ref<QuestsSystem> {
    return GameInstance.GetQuestsSystem(this.GetGameInstance());
  }

  private func Fact(name: CName) -> Int32 {
    return this.Quests().GetFact(name);
  }

  private func SetFactValue(name: CName, value: Int32) -> Void {
    this.Quests().SetFact(name, value);
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Today() -> Int32 {
    return GameTime.Days(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Hour() -> Int32 {
    return GameTime.Hours(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "epilogue", text);
  }

  // ---------------------------------------------------------------- journal

  private func SetEntry(path: String, className: String, state: gameJournalEntryState) -> Void {
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(path, className, state, JournalNotifyOption.Notify);
  }

  private func StartObjective(id: String, pin: String) -> Void {
    let journal: ref<JournalManager> = GameInstance.GetJournalManager(this.GetGameInstance());
    let path: String = PHEEpilogue.PhasePath() + "/" + id;
    this.SetEntry(PHEEpilogue.QuestPath(), "gameJournalQuest", gameJournalEntryState.Active);
    this.SetEntry(PHEEpilogue.PhasePath(), "gameJournalQuestPhase", gameJournalEntryState.Active);
    this.SetEntry(path, "gameJournalQuestObjective", gameJournalEntryState.Active);
    if StrLen(pin) > 0 {
      this.SetEntry(path + "/" + pin, "gameJournalQuestMapPin", gameJournalEntryState.Active);
    }
    let entry: wref<JournalEntry> = journal.GetEntryByString(path, "gameJournalQuestObjective");
    if IsDefined(entry) {
      journal.TrackEntry(entry);
    }
    this.Log("objective active: " + id + ".");
  }

  private func FinishObjective(id: String, pin: String) -> Void {
    let path: String = PHEEpilogue.PhasePath() + "/" + id;
    if StrLen(pin) > 0 {
      this.SetEntry(path + "/" + pin, "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
    }
    this.SetEntry(path, "gameJournalQuestObjective", gameJournalEntryState.Succeeded);
    this.Log("objective done: " + id + ".");
  }

  private func Text(id: String) -> Void {
    this.SetEntry(PHEEpilogue.TextsPath(), "gameJournalPhoneConversation", gameJournalEntryState.Active);
    this.SetEntry(PHEEpilogue.TextsPath() + "/" + id, "gameJournalPhoneMessage", gameJournalEntryState.Active);
    this.Log("Panam texted " + id + ".");
  }

  // ---------------------------------------------------------------- voice

  private func ClearQueue() -> Void {
    ArrayClear(this.m_queue);
    this.m_queueCategory = n"";
    this.m_queueFailures = 0;
    this.m_queueLineStarted = false;
    this.m_queueRequest = 0;
  }

  // Each optional exchange belongs to one stage. A new scene may wait for
  // the previous request to finish, but cannot inherit its unsaid lines.
  private func QueueCategory(category: CName) -> Void {
    this.ClearQueue();
    let selected: array<String> = PHEVoiceBank.Category(category);
    let lines: array<String> = PHEVoice.Usable(this.GetGameInstance(), selected);
    let i: Int32 = 0;
    while i < ArraySize(lines) {
      ArrayPush(this.m_queue, StringToName(lines[i]));
      i += 1;
    }
    this.m_queueCategory = category;
  }

  private func QueueMatchesStage() -> Bool {
    let stage = this.Fact(n"phe_epilogue_stage");
    return stage == 1 && Equals(this.m_queueCategory, n"epilogue_leave")
      || stage == 2 && Equals(this.m_queueCategory, n"epilogue_road")
      || stage == 4 && Equals(this.m_queueCategory, n"epilogue_welcome");
  }

  private func WaitingForQueuedSpeaker() -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    return owner.Enabled() && (owner.Mode() == 1 || owner.Mode() == 0)
      && (owner.Spawned() || !Equals(this.m_queueCategory, n"epilogue_welcome"));
  }

  private func PanamWithin(player: ref<PlayerPuppet>, range: Float) -> ref<ScriptedPuppet> {
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if IsDefined(panam) && Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= range {
      return panam;
    }
    return null;
  }

  // True while nothing else should be heard: any scene, braindance or menu, like for her field lines.
  private func MustStayQuiet(player: ref<PlayerPuppet>, opt presentationRequest: Int32) -> Bool {
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    return IsDefined(companion) && StrLen(companion.QuietReason(player, presentationRequest)) > 0;
  }

  // Saved progress reserves the whole moment, including V's replies and the
  // gaps between native actor leases. Keep this independent of voice/quiet
  // checks: those paths also consult the menu and affection availability.
  public func ReservesCommitmentControls(player: ref<PlayerPuppet>) -> Bool {
    return PHEConfig.Get(this.GetGameInstance()).epilogue && this.Fact(n"phe_epilogue_stage") == 4
      && this.Fact(n"phe_commitment_fire") > 0 && this.Fact(n"phe_married") == 0
      && this.Fact(n"phe_shared_epilogue_done") == 0 && IsDefined(player) && !player.IsDead()
      && Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 8.0;
  }

  // Gathering and the gaps between lines belong to the earned commitment too.
  // The campfire journey is earned only at night; stage 4 keeps its ordinary
  // clock rules. Actor identity and suspension receipts stay with the provider.
  public func CommitmentJourneyReady(player: ref<PlayerPuppet>, opt request: Int32) -> Bool {
    let game = this.GetGameInstance();
    let stage = this.Fact(n"phe_epilogue_stage");
    let hour = this.Hour();
    if !PHEConfig.Get(game).epilogue || (stage != 4 && (stage != 3 || !(hour >= 20 || hour < 4)))
      || this.Fact(n"phe_tower_reunion_scene_done") <= 0 || this.Fact(n"phe_tower_native_actor_handoff") != 0
      || this.Fact(n"phe_epilogue_active") > 0 || this.Fact(n"phe_married") > 0
      || this.Fact(n"phe_shared_epilogue_done") > 0 || !PHEPartner.IsPartner(game)
      || !IsDefined(player) || player.IsDead() || player.IsInCombat()
      || Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 25.0 { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    let workspots = GameInstance.GetWorkspotSystem(game);
    return IsDefined(state) && IsDefined(scenes) && IsDefined(workspots)
      && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat)
      && !IsDefined(GetMountedVehicle(player)) && !workspots.IsActorInWorkspot(player)
      && !scenes.IsEntityInDialogue(player.GetEntityID())
      && !this.MustStayQuiet(player, request);
  }

  public func ReservesCommitmentJourney(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !IsDefined(player) || !IsDefined(actor) || !actor.IsAttached() || actor.IsDead()
      || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 25.0 { return false; }
    let owner = PHEStandaloneCompanion.Get(game);
    let original = owner.Actor();
    if !owner.Enabled() || owner.Mode() != 1 || !IsDefined(original) || NotEquals(actor, original)
      || !owner.Owns(actor.GetEntityID()) { return false; }
    let voice = PHEVoice.Get(game);
    let request = this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest ? this.m_lineRequest : 0;
    return this.CommitmentJourneyReady(player, request) && !IsDefined(GetMountedVehicle(actor))
      && !GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(actor)
      && !GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInDialogue(actor.GetEntityID());
  }

  private func CampfireReady(player: ref<PlayerPuppet>, distance: Float) -> Bool {
    let game = this.GetGameInstance();
    if distance > 5.0 || !this.CommitmentJourneyReady(player) { return false; }
    let actor = this.PanamWithin(player, 6.0);
    return IsDefined(actor) && PHEVoice.AvailablePanam(game, actor)
      && (!PHEConfig.Get(game).partnerPresentation || PHEPartnerPresentation.Get(game).Supports(actor));
  }

  private func SpeakQueued(player: ref<PlayerPuppet>) -> Void {
    if ArraySize(this.m_queue) == 0 {
      return;
    }
    if !this.QueueMatchesStage() { this.ClearQueue(); return; }
    if !PHEDeps.HasAudioware() {
      this.Log("optional epilogue audio is unavailable; its texts remain active.");
      this.ClearQueue();
      return;
    }
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if voice.IsBusy() { return; }
    if this.m_queueLineStarted {
      let outcome = voice.OutcomeOf(this.m_queueRequest);
      if outcome == 0 { return; }
      this.m_queueLineStarted = false;
      if outcome > 0 {
        ArrayErase(this.m_queue, 0);
        this.m_queueFailures = 0;
      } else {
        this.m_queueFailures += 1;
        if this.m_queueFailures >= 3 {
          PHELog.Warn(this.GetGameInstance(), "epilogue", "optional queued audio failed three playback attempts; continuing through its existing texts.");
          this.ClearQueue();
        }
      }
      if ArraySize(this.m_queue) == 0 { return; }
    }
    if this.MustStayQuiet(player) { return; }
    // Follow may be pending while native camp Panam still owns the reunion,
    // before the standalone controller can register a travelling companion.
    let speaker: ref<GameObject> = this.PanamWithin(player, 25.0);
    if !IsDefined(speaker) {
      if this.WaitingForQueuedSpeaker() { return; }
      this.Log("skipped voiced " + NameToString(this.m_queueCategory) + " lines: Panam is not with V. The texts tell the story instead.");
      this.ClearQueue();
      return;
    }
    let line: String = NameToString(this.m_queue[0]);
    // Native actor ownership is temporary and must not spend the failure budget.
    if !PHEVoice.AvailablePanam(this.GetGameInstance(), speaker as ScriptedPuppet) { return; }
    if PHEVoice.IsVLine(line) { speaker = player; }
    if PHEConfig.Get(this.GetGameInstance()).partnerPresentation && !PHEVoice.IsVLine(line)
      && !PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(speaker as ScriptedPuppet) { return; }
    if voice.Say(speaker, line, this.m_queueCategory) {
      this.m_queueLineStarted = true;
      this.m_queueRequest = voice.CurrentRequest();
    } else {
      this.m_queueFailures += 1;
      if this.m_queueFailures >= 3 {
        PHELog.Warn(this.GetGameInstance(), "epilogue", "optional queued audio failed three starts; continuing through its existing texts.");
        this.ClearQueue();
      }
    }
  }

  // ---------------------------------------------------------------- stages

  private func Enter(stage: Int32) -> Void {
    this.SetFactValue(n"phe_epilogue_stage", stage);
    this.SetFactValue(n"phe_epilogue_stage_day", this.Today());
    this.SetFactValue(n"phe_epilogue_stage_hour", this.Hour());
    this.m_closeTicks = 0;
    this.Log("stage " + IntToString(stage) + " started on game day " + IntToString(this.Today()) + ".");
    if stage == 1 {
      this.StartObjective("leave_city", "");
      this.Text("phe_road_msg_01");
      this.QueueCategory(n"epilogue_leave");
    } else if stage == 2 {
      this.StartObjective("rehab", "");
      this.Text("phe_road_msg_03");
      this.SetFactValue(n"phe_epilogue_rehab_texts", 1);
    } else if stage == 3 {
      this.StartObjective("campfire", "phe_campfire_marker");
      this.Text("phe_road_msg_06");
    } else if stage == 4 {
      this.StartObjective("meet_panam_quiet", "phe_quiet_marker");
      this.SetFactValue(n"phe_commitment_fire", 0);
      this.m_lastHint = 0.0;
      this.m_lineStarted = false;
      this.m_lastSayFailure = 0.0;
    }
  }

  // Every loaded save is checked once for leftovers of the dropped cliff build.
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_cliffChecked = false;
    this.m_lineStarted = false;
    this.m_queueLineStarted = false;
    this.m_queueRequest = 0;
    this.m_queueFailures = 0;
    // Older saves could append a category while an earlier queue was
    // pending. Retain only the unsaid lines belonging to the saved stage.
    if ArraySize(this.m_queue) == 0 { return; }
    if !this.QueueMatchesStage() { this.ClearQueue(); return; }
    let allowed = PHEVoiceBank.Category(this.m_queueCategory);
    let i = ArraySize(this.m_queue) - 1;
    while i >= 0 {
      if !ArrayContains(allowed, NameToString(this.m_queue[i])) { ArrayErase(this.m_queue, i); }
      i = i - 1;
    }
    this.m_lastSayFailure = 0.0;
  }

  // A save made with the dropped cliff build can still hold its facts (phe_commitment_ready or
  // phe_commitment_fallback), the scene lock it set, and the slow breathing or closed eyes of the
  // scene. A lock during the epilogue is also stale once the Tower scene is done or on the Sun
  // route, where the Tower scene never runs. Only then is it released, so a running Tower scene is
  // never touched. The check runs once per loaded save.
  private func CleanUpCliffBuild() -> Void {
    if this.m_cliffChecked {
      return;
    }
    this.m_cliffChecked = true;
    let oldFacts: Bool = this.Fact(n"phe_commitment_ready") > 0 || this.Fact(n"phe_commitment_fallback") > 0;
    let staleLock: Bool = this.Fact(n"phe_epilogue_active") > 0 && this.Fact(n"phe_epilogue_stage") >= 1
      && (this.Fact(n"phe_tower_reunion_scene_done") > 0 || this.Fact(n"phe_route_selected") == 1);
    if !oldFacts && !staleLock {
      return;
    }
    this.SetFactValue(n"phe_commitment_ready", 0);
    this.SetFactValue(n"phe_commitment_fallback", 0);
    this.SetFactValue(n"phe_epilogue_active", 0);
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance());
    if IsDefined(player) {
      StatusEffectHelper.RemoveStatusEffect(player, t"BaseStatusEffect.BreathingLow");
      GameObjectEffectHelper.StopEffectEvent(player, n"eyes_closing_slow");
    }
    PHELog.Warn(this.GetGameInstance(), "epilogue", oldFacts
      ? "cleaned up the state of the dropped cliff scene from a save made with an earlier build."
      : "released a scene lock that was still set during the epilogue, where no mod scene runs.");
  }

  private func Finish() -> Void {
    this.FinishObjective("meet_panam_quiet", "phe_quiet_marker");
    this.SetEntry(PHEEpilogue.QuestPath(), "gameJournalQuest", gameJournalEntryState.Succeeded);
    this.SetFactValue(n"phe_married", 1);
    this.SetFactValue(n"phe_shared_epilogue_done", 1);
    this.SetFactValue(n"phe_epilogue_stage", 5);
    // She has never recorded the words, so her vow comes in writing right after the fire, and the
    // family makes it official.
    this.Text("phe_road_msg_vow");
    this.Text("phe_road_msg_08");
    this.Log("finished: phe_married=1 and phe_shared_epilogue_done=1.");
    // Normally Panam is already in V's squad. After the manual fallback she may not be, so Night
    // City Allies brings her to V.
    if PHEConfig.Get(this.GetGameInstance()).rejoinAfterCommitment && !PHEDeps.CompanionPanamInSquad() {
      if PHEDeps.CallPanamCompanion(1) {
        this.Log("asked companion control to bring Panam to V.");
      } else {
        PHELog.Warn(this.GetGameInstance(), "epilogue", "companion control did not accept Panam's return. Use Call Panam when gameplay is free.");
      }
    }
  }

  // Called once per second by the companion tick.
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if !IsDefined(player) || !PHEConfig.Get(game).epilogue {
      return;
    }

    let stage: Int32 = this.Fact(n"phe_epilogue_stage");
    if stage != this.m_lastStage {
      this.m_lastStage = stage;
      this.m_closeTicks = 0;
    }
    this.CleanUpCliffBuild();
    if this.Fact(n"phe_epilogue_active") > 0 {
      this.m_sceneRunning = true;
      return; // A mod scene is running. Nothing else happens, and no queued line plays over it.
    }
    this.m_sceneRunning = false;

    if stage == 0 {
      let towerDone: Bool = this.Fact(n"phe_tower_reunion_scene_done") > 0;
      if towerDone && this.Fact(n"phe_married") == 0 {
        this.Log("starting after the Tower route.");
        this.Enter(1);
      }
      return;
    }

    let startDay: Int32 = this.Fact(n"phe_epilogue_stage_day");
    let today: Int32 = this.Today();
    let hour: Int32 = this.Hour();
    let distance: Float = Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition());

    if stage == 1 {
      // The convoy leaves at the next 06:00. Started before 06:00, that is the same game day.
      let dawnDay: Int32 = this.Fact(n"phe_epilogue_stage_hour") < 6 ? startDay : startDay + 1;
      if today > dawnDay || (today == dawnDay && hour >= 6) {
        this.FinishObjective("leave_city", "");
        this.Text("phe_road_msg_02");
        this.QueueCategory(n"epilogue_road");
        this.Enter(2);
      }
    } else if stage == 2 {
      let sent: Int32 = this.Fact(n"phe_epilogue_rehab_texts");
      if sent == 1 && today >= startDay + 1 {
        this.Text("phe_road_msg_04");
        this.SetFactValue(n"phe_epilogue_rehab_texts", 2);
      } else if sent == 2 && today >= startDay + 2 {
        this.Text("phe_road_msg_05");
        this.SetFactValue(n"phe_epilogue_rehab_texts", 3);
        this.FinishObjective("rehab", "");
        this.Enter(3);
      }
    } else if stage == 3 {
      let night: Bool = hour >= 20 || hour < 4;
      if night && this.CampfireReady(player, distance) {
        this.m_closeTicks += 1;
      } else {
        this.m_closeTicks = 0;
        if night { this.HintCampfireDeparture(player, distance); }
      }
      if this.m_closeTicks >= 5 {
        this.FinishObjective("campfire", "phe_campfire_marker");
        this.QueueCategory(n"epilogue_welcome");
        this.Text("phe_road_msg_07");
        this.Enter(4);
      }
    } else if stage == 4 {
      this.TickCommitment(player, distance);
    }
    this.SpeakQueued(player);
  }

  // Stage 4: V and Panam at the quiet camp spot. phe_commitment_fire is 0 before the moment and 1 + the index
  // of her next line once it started. It only moves on after Audioware confirmed a line and the
  // line has finished, so a reload during a line plays that line again instead of losing it, and
  // a line that is refused or never plays is retried every 30 s instead of being skipped. If she
  // steps away, leaves the squad, or V leaves the camp or enters combat/stealth, the moment waits.
  // An interrupted line keeps its saved index and plays again on return. Only the manual
  // fallback finishes without her lines.
  private func CommitmentContextReady(player: ref<PlayerPuppet>, distance: Float) -> Bool {
    let voice = PHEVoice.Get(this.GetGameInstance());
    // Only the current commitment line may use its own native actor lease.
    // Phone, date, menu and gameplay checks still run through QuietReason.
    let request: Int32 = this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest ? this.m_lineRequest : 0;
    if distance > 8.0 || !IsDefined(player) || this.MustStayQuiet(player, request) {
      return false;
    }
    let state: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    return IsDefined(state) && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat)
      && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      && !IsDefined(GetMountedVehicle(player)) && !GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(player);
  }

  private func PauseCommitment(voice: ref<PHEVoice>) -> Void {
    this.m_closeTicks = 0;
    if this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest && voice.IsBusy() {
      // Keep m_lineStarted until the matching interrupted outcome is consumed. Confirmation
      // proves a line began; Cancel marks even a confirmed request incomplete when cut short.
      voice.Cancel(this.m_lineRequest);
    }
  }

  private func TickCommitment(player: ref<PlayerPuppet>, distance: Float) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let progress: Int32 = this.Fact(n"phe_commitment_fire");
    let voice: ref<PHEVoice> = PHEVoice.Get(game);
    if !this.CommitmentContextReady(player, distance) {
      this.PauseCommitment(voice);
      return;
    }
    if progress > 0 {
      let panam: ref<ScriptedPuppet> = this.PanamWithin(player, 10.0);
      if !IsDefined(panam) {
        this.PauseCommitment(voice);
        this.HintTogether(game, "waiting for Panam to come back to V at the quiet camp spot before her next line.");
        return;
      }
      if voice.IsBusy() {
        return;
      }
      if this.m_lineStarted {
        let outcome: Int32 = voice.OutcomeOf(this.m_lineRequest);
        if outcome == 0 {
          return; // Audioware has not answered yet.
        }
        this.m_lineStarted = false;
        if outcome > 0 {
          progress += 1;
          this.SetFactValue(n"phe_commitment_fire", progress);
        } else {
          this.m_lastSayFailure = this.Now();
          PHELog.Warn(game, "epilogue", "Audioware did not play commitment line " + IntToString(progress) + ". It is retried in 30 s; the moment does not move on without it.");
        }
      }
      // Her recorded lines, then the vow and "I love you" from the owner's voice pack.
      let recorded: array<String> = PHEVoiceBank.Category(n"commitment");
      let lines: array<String> = PHEVoice.Usable(game, recorded);
      if progress - 1 >= ArraySize(lines) {
        this.Finish();
        return;
      }
      if PHEConfig.Get(game).partnerPresentation && !PHEPartnerPresentation.Get(game).Supports(panam) { return; }
      let sinceFailure: Float = this.Now() - this.m_lastSayFailure;
      if this.MustStayQuiet(player) || (this.m_lastSayFailure > 0.0 && sinceFailure >= 0.0 && sinceFailure < 30.0) {
        return;
      }
      // The conversation holds a few of V's own replies; those come from V, the rest from her.
      let line: String = lines[progress - 1];
      let speaker: ref<GameObject> = PHEVoice.IsVLine(line) ? player : panam;
      if voice.Say(speaker, line, n"commitment") {
        this.m_lineStarted = true;
        this.m_lineRequest = voice.CurrentRequest();
      } else {
        this.m_lastSayFailure = this.Now();
        PHELog.Warn(game, "epilogue", "the voice system refused commitment line " + IntToString(progress) + ". It is retried in 30 s; the moment does not move on without it.");
      }
      return;
    }
    let busy: Bool = ArraySize(this.m_queue) > 0 || voice.IsBusy() || this.MustStayQuiet(player);
    let nearby = this.PanamWithin(player, 6.0);
    let withHer: Bool = IsDefined(nearby) && PHEVoice.AvailablePanam(game, nearby)
      && (!PHEConfig.Get(game).partnerPresentation || PHEPartnerPresentation.Get(game).Supports(nearby));
    if distance <= 5.0 && withHer && !busy {
      this.m_closeTicks += 1;
    } else {
      this.m_closeTicks = 0;
    }
    if distance <= 5.0 && !withHer {
      this.HintTogether(game, "waiting at the quiet camp spot for Panam to be with V.");
    }
    // A few seconds side by side, so the moment does not start while V just walks past her.
    if this.m_closeTicks >= 5 {
      this.SetFactValue(n"phe_commitment_fire", 1);
      this.Log("V and Panam are together at the quiet camp spot. Her commitment lines play now.");
    }
  }

  private func HintCampfireDeparture(player: ref<PlayerPuppet>, distance: Float) -> Void {
    if distance > 5.0 || player.IsDead() || player.IsInCombat() || this.MustStayQuiet(player) { return; }
    let game = this.GetGameInstance();
    let owner = PHEStandaloneCompanion.Get(game);
    if IsDefined(owner) && owner.Enabled() && owner.NativeCampReturnBlocked(player) && this.TakeTogetherHint() {
      PHEDeps.Notify(game, "Leave camp so Panam is out of view. Call her, then return together.");
    }
  }

  private func TakeTogetherHint() -> Bool {
    let now = this.Now();
    if this.m_lastHint > 0.0 && now >= this.m_lastHint && now - this.m_lastHint < 60.0 { return false; }
    this.m_lastHint = now;
    return true;
  }

  // At most once a minute, tells V what is missing for the moment at the quiet camp spot. Night City Allies
  // only lets a companion in V's squad speak, so a Panam who waits or idles nearby is asked to
  // follow first.
  private func HintTogether(game: GameInstance, logText: String) -> Void {
    if !this.TakeTogetherHint() { return; }
    if PHEDeps.CompanionPanamInSquad() {
      PHEDeps.Notify(game, "Stay close to Panam at the quiet camp spot.");
    } else if PHEDeps.CompanionPanamSpawned() {
      PHEDeps.Notify(game, "Ask Panam to follow you, then stay close to her at the quiet camp spot.");
    } else {
      PHEDeps.Notify(game, "Call Panam. She will meet you at the quiet camp spot when her current activity ends.");
    }
    this.Log(logText);
  }

  // ---------------------------------------------------------------- test entry points

  public func Status() -> String {
    return "stage " + IntToString(this.Fact(n"phe_epilogue_stage")) + " since game day " + IntToString(this.Fact(n"phe_epilogue_stage_day"))
      + " (today " + IntToString(this.Today()) + ", " + IntToString(this.Hour()) + ":00)"
      + ", rehab texts " + IntToString(this.Fact(n"phe_epilogue_rehab_texts"))
      + ", commitment progress " + IntToString(this.Fact(n"phe_commitment_fire"))
      + ", married " + IntToString(this.Fact(n"phe_married"))
      + ", queued lines " + IntToString(ArraySize(this.m_queue));
  }

  // Lists every Panam near V with her position, for test sessions.
  public func NearbyPanams() -> String {
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return "V is not loaded";
    }
    return PHEDeps.DescribeNearbyPanams(this.GetGameInstance(), player, 120.0);
  }

  // Starts the epilogue in a test save without playing a route first.
  public func DebugStart() -> Void {
    if this.Fact(n"phe_epilogue_stage") > 0 {
      PHELog.Warn(this.GetGameInstance(), "epilogue", "test start refused: the epilogue already runs (" + this.Status() + ").");
      return;
    }
    this.Log("test start requested.");
    this.Enter(1);
  }

  // Finishes stage 4 when Panam cannot be with V. Her lines are skipped and the texts tell the
  // story; Night City Allies is then asked to bring her to V.
  public func DebugFallback() -> Void {
    if this.Fact(n"phe_epilogue_stage") != 4 {
      PHELog.Warn(this.GetGameInstance(), "epilogue", "fallback refused: only possible while V waits at the quiet camp spot (" + this.Status() + ").");
      return;
    }
    PHELog.Warn(this.GetGameInstance(), "epilogue", "manual fallback requested: the commitment finishes without her lines.");
    ArrayClear(this.m_queue);
    this.Finish();
  }

  // Skips the waiting part of the current stage, so a test does not need to wait game days.
  public func DebugNext() -> Void {
    let stage: Int32 = this.Fact(n"phe_epilogue_stage");
    this.Log("test skip requested in stage " + IntToString(stage) + ".");
    if stage == 1 {
      this.SetFactValue(n"phe_epilogue_stage_day", this.Today() - 1);
      GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(8, 0, 0);
    } else if stage == 2 {
      this.SetFactValue(n"phe_epilogue_stage_day", this.Today() - 2);
    } else if stage == 3 {
      GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(21, 0, 0);
      this.Log("it is now 21:00. Walk to the camp spot to continue.");
    } else {
      this.Log("nothing to skip. Stage 4 continues when Panam stands right next to V in the camp for five seconds.");
    }
  }
}
