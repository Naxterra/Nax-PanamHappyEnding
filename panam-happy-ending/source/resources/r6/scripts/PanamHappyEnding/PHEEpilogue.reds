module PanamHappyEnding

// The shared epilogue, "The Open Road". It starts after either ending route and runs in stages:
//   1 leave     Rest at the camp until the convoy leaves at dawn (the next 06:00 of game time).
//   2 rehab     Three game days of recovery, one text from Panam per day. The last one confirms
//               that the Relic is gone and the damage is stable.
//   3 campfire  Join the clan at the fire after dark (20:00 to 04:00, near the camp spot).
//   4 commit    Stay by the fire with Panam. When she is right next to V in the camp, her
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
  private let m_closeTicks: Int32;
  private let m_sceneRunning: Bool;
  private let m_lastHint: Float;
  private let m_queue: array<String>;
  private let m_queueCategory: CName;
  private let m_lastStage: Int32;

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

  // Queues one line per category entry. The lines are spoken one after another on Panam while she
  // is within 25 m of V. If she is not, SpeakQueued skips the rest of the queue.
  private func QueueCategory(category: CName) -> Void {
    let lines: array<String> = PHEVoiceBank.Category(category);
    let i: Int32 = 0;
    while i < ArraySize(lines) {
      ArrayPush(this.m_queue, lines[i]);
      i += 1;
    }
    this.m_queueCategory = category;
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
  private func MustStayQuiet(player: ref<PlayerPuppet>) -> Bool {
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    return IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0;
  }

  private func SpeakQueued(player: ref<PlayerPuppet>) -> Void {
    if ArraySize(this.m_queue) == 0 {
      return;
    }
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if voice.IsBusy() || this.MustStayQuiet(player) {
      return;
    }
    // Her lines are only spoken by Panam herself. Without her nearby they are skipped and the
    // texts tell the story, so no line ever comes out of V's own position.
    let speaker: ref<GameObject> = this.PanamWithin(player, 25.0);
    if !IsDefined(speaker) {
      this.Log("skipped voiced " + NameToString(this.m_queueCategory) + " lines: Panam is not with V. The texts tell the story instead.");
      ArrayClear(this.m_queue);
      return;
    }
    let line: String = this.m_queue[0];
    ArrayErase(this.m_queue, 0);
    voice.Say(speaker, line, this.m_queueCategory);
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
    }
  }

  private func Finish() -> Void {
    this.FinishObjective("meet_panam_quiet", "phe_quiet_marker");
    this.SetEntry(PHEEpilogue.QuestPath(), "gameJournalQuest", gameJournalEntryState.Succeeded);
    this.SetFactValue(n"phe_married", 1);
    this.SetFactValue(n"phe_shared_epilogue_done", 1);
    this.SetFactValue(n"phe_epilogue_stage", 5);
    this.Text("phe_road_msg_08");
    this.Log("finished: phe_married=1 and phe_shared_epilogue_done=1.");
    // Normally Panam is already with V. After the manual fallback she may not be, so Night City
    // Allies brings her to V.
    if PHEConfig.Get(this.GetGameInstance()).rejoinAfterCommitment && !PHEDeps.CompanionPanamSpawned() {
      if PHEDeps.CallPanamCompanion(1) {
        this.Log("asked Night City Allies to bring Panam to V as companion.");
      } else {
        PHELog.Warn(this.GetGameInstance(), "epilogue", "Night City Allies did not accept the call for Panam. Call her from the phone instead.");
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
    if this.Fact(n"phe_epilogue_active") > 0 {
      // The Tower reunion scene sets this lock while it runs, and it always ends before the
      // epilogue starts. During the epilogue a set lock can only be left over from the dropped
      // cliff scene in a save made with an earlier build, so it is released.
      if stage >= 1 {
        this.SetFactValue(n"phe_epilogue_active", 0);
        PHELog.Warn(game, "epilogue", "released a scene lock left over from the dropped cliff scene of an earlier build.");
      } else {
        this.m_sceneRunning = true;
        return; // A mod scene is running. Nothing else happens, and no queued line plays over it.
      }
    }
    this.m_sceneRunning = false;
    this.SpeakQueued(player);

    if stage == 0 {
      let towerDone: Bool = this.Fact(n"phe_tower_reunion_scene_done") > 0;
      let sunDone: Bool = this.Fact(n"phe_route_selected") == 1 && this.Fact(n"phe_panam_reconciled") > 0;
      if (towerDone || sunDone) && this.Fact(n"phe_married") == 0 {
        this.Log("starting after the " + (towerDone ? "Tower" : "Sun") + " route.");
        this.Enter(1);
      }
      return;
    }

    let startDay: Int32 = this.Fact(n"phe_epilogue_stage_day");
    let today: Int32 = this.Today();
    let hour: Int32 = this.Hour();
    let distance: Float = Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition());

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
      if night && distance <= 30.0 {
        this.m_closeTicks += 1;
      } else {
        this.m_closeTicks = 0;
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
  }

  // Stage 4: V and Panam by the fire. phe_commitment_fire is 1 once her lines were queued, so a
  // reload never plays them twice; the epilogue then finishes as soon as nothing is left to say.
  private func TickCommitment(player: ref<PlayerPuppet>, distance: Float) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if this.Fact(n"phe_commitment_fire") > 0 {
      if ArraySize(this.m_queue) == 0 && !PHEVoice.Get(game).IsBusy() {
        this.Finish();
      }
      return;
    }
    let busy: Bool = ArraySize(this.m_queue) > 0 || PHEVoice.Get(game).IsBusy() || this.MustStayQuiet(player);
    let withHer: Bool = IsDefined(this.PanamWithin(player, 6.0));
    if distance <= 40.0 && withHer && !busy {
      this.m_closeTicks += 1;
    } else {
      this.m_closeTicks = 0;
    }
    if distance <= 40.0 && !withHer && this.Now() - this.m_lastHint > 60.0 {
      this.m_lastHint = this.Now();
      if PHEDeps.CompanionPanamSpawned() {
        PHEDeps.Notify(game, "Stay close to Panam by the fire.");
      } else {
        PHEDeps.Notify(game, "Call Panam in Night City Allies. She will meet you by the fire.");
      }
      this.Log("waiting by the fire for Panam to be with V.");
    }
    // A few seconds side by side, so the moment does not start while V just walks past her.
    if this.m_closeTicks >= 5 {
      this.SetFactValue(n"phe_commitment_fire", 1);
      this.QueueCategory(n"commitment");
      this.Log("V and Panam are together by the fire. Her commitment lines play now.");
    }
  }

  // ---------------------------------------------------------------- test entry points

  public func Status() -> String {
    return "stage " + IntToString(this.Fact(n"phe_epilogue_stage")) + " since game day " + IntToString(this.Fact(n"phe_epilogue_stage_day"))
      + " (today " + IntToString(this.Today()) + ", " + IntToString(this.Hour()) + ":00)"
      + ", rehab texts " + IntToString(this.Fact(n"phe_epilogue_rehab_texts"))
      + ", commitment lines queued " + IntToString(this.Fact(n"phe_commitment_fire"))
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
      PHELog.Warn(this.GetGameInstance(), "epilogue", "fallback refused: only possible while V waits by the fire (" + this.Status() + ").");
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
