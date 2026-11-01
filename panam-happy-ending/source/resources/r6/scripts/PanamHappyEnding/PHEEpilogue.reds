module PanamHappyEnding

// The shared epilogue, "The Open Road". It starts after either ending route and runs in stages:
//   1 leave     Rest at the camp until the convoy leaves at dawn (the next 06:00 of game time).
//   2 rehab     Three game days of recovery, one text from Panam per day. The last one confirms
//               that the Relic is gone and the damage is stable.
//   3 campfire  Join the clan at the fire after dark (20:00 to 04:00, near the camp spot).
//   4 commit    Meet Panam at the campfire. The commitment scene (Panam's part of the
//               Aldecaldo initiation, "Welcome to the family.") is started by the quest phase
//               commitment_scene.questphase at the initiation marker once this script sets
//               phe_commitment_ready.
//   5 done      phe_married=1 and phe_shared_epilogue_done=1. Both stay set for good.
//
// The stage and its start day live in facts, so the epilogue survives saving and loading. Every
// stage change, text and voiced line is logged. If the commitment quest phase does not even pass
// its gate within 25 seconds, Panam's three commitment lines are played through the voice system
// instead. Once the phase has set its lock, its scene may still start, so the fallback then waits:
// V gets hints with the recovery command, and only after 10 minutes does it run by itself. Either
// way the epilogue can always finish.
public class PHEEpilogue extends ScriptableSystem {
  private let m_closeTicks: Int32;
  private let m_readySince: Float;
  private let m_sceneSeen: Bool;
  private let m_sceneRunning: Bool;
  private let m_activeSince: Float;
  private let m_lastStuckHint: Float;
  private let m_companionGoneSince: Float;
  private let m_stuckHints: Int32;
  private let m_inCampSince: Float;
  private let m_spotPin: NewMappinID;
  private let m_spotPinShown: Bool;
  private let m_lastDismissHint: Float;
  private let m_fallbackStarted: Bool;
  private let m_queue: array<String>;
  private let m_queueCategory: CName;
  private let m_lastStage: Int32;

  public final static func Get(game: GameInstance) -> ref<PHEEpilogue> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEEpilogue") as PHEEpilogue;
  }

  public static func QuestPath() -> String { return "quests/main_quest/prologue/phe_open_road"; }
  public static func PhasePath() -> String { return "quests/main_quest/prologue/phe_open_road/epilogue"; }
  public static func TextsPath() -> String { return "contacts/panam/phe_open_road_texts"; }

  // Where the commitment scene's Panam stands, measured in game on 1 November 2026.
  public static func CommitmentSpot() -> Vector4 { return new Vector4(1820.24, 2253.59, 180.20, 1.0); }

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

  // Queues one line per category entry. The lines are spoken one after another on Panam when she
  // is with V, or on V's own entity when allowFallbackSpeaker is set (commitment fallback only).
  private func QueueCategory(category: CName) -> Void {
    let lines: array<String> = PHEVoiceBank.Category(category);
    let i: Int32 = 0;
    while i < ArraySize(lines) {
      ArrayPush(this.m_queue, lines[i]);
      i += 1;
    }
    this.m_queueCategory = category;
  }

  private func PanamNearby(player: ref<PlayerPuppet>) -> ref<ScriptedPuppet> {
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if IsDefined(panam) && Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= 25.0 {
      return panam;
    }
    return null;
  }

  private func SpeakQueued(player: ref<PlayerPuppet>) -> Void {
    if ArraySize(this.m_queue) == 0 {
      return;
    }
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if voice.IsBusy() {
      return;
    }
    let speaker: ref<GameObject> = this.PanamNearby(player);
    if !IsDefined(speaker) {
      if Equals(this.m_queueCategory, n"commitment") {
        speaker = player;
      } else {
        this.Log("skipped voiced " + NameToString(this.m_queueCategory) + " lines: Panam is not with V. The texts tell the story instead.");
        ArrayClear(this.m_queue);
        return;
      }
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
      this.StartObjective("meet_panam_quiet", "");
      this.m_readySince = 0.0;
      this.m_sceneSeen = false;
      this.m_fallbackStarted = false;
      this.m_lastDismissHint = -100.0;
      this.m_companionGoneSince = 0.0;
      this.m_inCampSince = 0.0;
      this.m_stuckHints = 0;
      this.m_lastStuckHint = 0.0;
    }
  }

  private func Finish() -> Void {
    this.HideSpotPin();
    // Saves from an earlier build activated a map pin for this objective. The current journal no
    // longer defines it, but its state may still be stored, so it is switched off explicitly.
    this.SetEntry(PHEEpilogue.PhasePath() + "/meet_panam_quiet/phe_quiet_marker", "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
    this.FinishObjective("meet_panam_quiet", "");
    this.SetEntry(PHEEpilogue.QuestPath(), "gameJournalQuest", gameJournalEntryState.Succeeded);
    this.SetFactValue(n"phe_married", 1);
    this.SetFactValue(n"phe_shared_epilogue_done", 1);
    this.SetFactValue(n"phe_epilogue_stage", 5);
    this.Text("phe_road_msg_08");
    this.Log("finished: phe_married=1 and phe_shared_epilogue_done=1.");
    // The scene removes its own Panam when it ends. Night City Allies then brings her back to V as
    // the companion after one game minute, so she stays with V and there is never a second Panam.
    if PHEConfig.Get(this.GetGameInstance()).rejoinAfterCommitment {
      if PHEDeps.CallPanamCompanion(1) {
        this.Log("asked Night City Allies to bring Panam back to V as companion.");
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
      this.m_sceneSeen = true;
      if !this.m_sceneRunning {
        this.m_sceneRunning = true;
        this.m_activeSince = this.Now();
      }
      // The commitment phase sets phe_epilogue_active right before its scene node. From then on the
      // scene can still start at any time (for example once its campfire marker streams in), and
      // clearing facts would not stop it, so an early fallback could let the commitment play twice.
      // The scene took 23 seconds in game. After 90 seconds without completion V gets up to five
      // hints, one per minute, naming the recovery command. After 10 minutes the lock counts as
      // dead and the fallback runs by itself; the small chance of a later second play is logged.
      if stage == 4 && this.Fact(n"phe_commitment_scene_done") == 0 && !this.m_fallbackStarted {
        let stuckFor: Float = this.Now() - this.m_activeSince;
        if stuckFor > 600.0 {
          this.SetFactValue(n"phe_epilogue_active", 0);
          this.StartFallback("the commitment scene was still not finished after 10 minutes. If it starts later after all, it plays once more");
        } else if stuckFor > 90.0 && this.m_stuckHints < 5 && this.Now() - this.m_lastStuckHint > 60.0 {
          this.m_lastStuckHint = this.Now();
          this.m_stuckHints += 1;
          PHEDeps.Notify(game, "Panam is waiting at the campfire. If nothing happens, run GetMod(\"PanamHappyEnding\").EpilogueFallback() in the CET console.");
          PHELog.Warn(game, "epilogue", "the commitment scene has not finished " + FloatToStringPrec(stuckFor, 0)
            + " s after its quest phase started. Hint " + IntToString(this.m_stuckHints) + " of 5. The fallback runs by itself after 10 minutes.");
        }
      }
      return; // A mod scene is running. Nothing else happens, and no queued line plays over it.
    }
    if this.m_sceneRunning {
      this.m_sceneRunning = false;
      // The scene ended. If it ended without the done fact, allow the fallback again.
      if stage == 4 && this.Fact(n"phe_commitment_scene_done") == 0 && !this.m_fallbackStarted {
        PHELog.Warn(game, "epilogue", "the commitment scene ended without completing. The fallback starts in 25 s unless the scene runs again.");
        this.m_sceneSeen = false;
        this.m_readySince = this.Now();
      }
    }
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
      if this.Fact(n"phe_commitment_scene_done") > 0 {
        this.Log("the commitment scene completed.");
        this.Finish();
        return;
      }
      if this.m_fallbackStarted {
        // The gate stays cleared. Finish once the three lines have been spoken.
        if ArraySize(this.m_queue) == 0 && !PHEVoice.Get(game).IsBusy() {
          this.Finish();
        }
        return;
      }
      if this.Fact(n"phe_commitment_ready") == 0 {
        this.ShowSpotPin();
        if distance > 40.0 {
          // Leaving the camp restarts both waits, so a companion dismissed just outside the camp
          // still gets her 20 seconds to walk away.
          this.m_companionGoneSince = 0.0;
          this.m_inCampSince = 0.0;
          return;
        }
        if ArraySize(this.m_queue) > 0 || PHEVoice.Get(game).IsBusy() {
          return;
        }
        // The scene spawns its own Panam. While Night City Allies still has its Panam in the world
        // (in the squad or waiting nearby), the scene waits, because two Panams in one place
        // happened alongside the crash on 1 November. After she is gone from Night City Allies
        // the scene waits 20 more seconds, because a dismissed Panam still walks away for a while
        // (seen in game on 1 November). A Panam placed by quests or other mods is not detected.
        if PHEDeps.CompanionPanamSpawned() {
          this.m_companionGoneSince = 0.0;
          if this.Now() - this.m_lastDismissHint > 20.0 {
            this.m_lastDismissHint = this.Now();
            PHEDeps.Notify(game, "Send Panam home in Night City Allies first. She is waiting for you at the campfire.");
            this.Log("waiting at the campfire: Night City Allies still has Panam in the world.");
          }
          return;
        }
        if this.m_companionGoneSince <= 0.0 {
          this.m_companionGoneSince = this.Now();
        }
        if this.Now() - this.m_companionGoneSince < 20.0 {
          return;
        }
        // The scene plays at the native initiation marker, and Panam stands at the spot measured
        // in game. It starts only when V stands with her, so she speaks to V and not past V.
        let toPanam: Float = Vector4.Distance(player.GetWorldPosition(), PHEEpilogue.CommitmentSpot());
        // A script map pin marks the spot, because the journal pin could only point at the
        // initiation marker inside a garage. The scene starts at once within 5 m, or after 20
        // seconds within 12 m, which is still close enough to see her. A two-minute rule that
        // started it anywhere in the camp made V miss the scene from 27 m away (1 November).
        if toPanam <= 12.0 {
          if this.m_inCampSince <= 0.0 {
            this.m_inCampSince = this.Now();
          }
        } else {
          this.m_inCampSince = 0.0;
        }
        let nearLongEnough: Bool = this.m_inCampSince > 0.0 && this.Now() - this.m_inCampSince > 20.0;
        if toPanam > 5.0 && !nearLongEnough {
          if this.Now() - this.m_lastDismissHint > 30.0 {
            this.m_lastDismissHint = this.Now();
            PHEDeps.Notify(game, "Panam is waiting for you by the fire. Follow the marker.");
          }
          return;
        }
        this.HideSpotPin();
        this.SetFactValue(n"phe_commitment_ready", 1);
        this.m_readySince = this.Now();
        this.Log("V is " + FloatToStringPrec(toPanam, 1) + " m from Panam's spot at the fire, phe_commitment_ready=1. Waiting for the scene.");
        return;
      }
      if this.m_readySince <= 0.0 {
        this.m_readySince = this.Now(); // Ready was set in an earlier session.
      }
      if !this.m_sceneSeen && this.Now() - this.m_readySince > 25.0 {
        this.StartFallback("the commitment scene did not start within 25 s");
      }
    }
  }

  // A quest-style map pin at Panam's spot by the fire. It lives only in memory, so it is shown
  // again after a load while stage 4 waits, and removed when the scene is armed.
  private func ShowSpotPin() -> Void {
    if this.m_spotPinShown {
      return;
    }
    let data: MappinData;
    data.mappinType = t"Mappins.QuestStaticMappinDefinition";
    data.variant = gamedataMappinVariant.ExclamationMarkVariant;
    data.visibleThroughWalls = true;
    this.m_spotPin = GameInstance.GetMappinSystem(this.GetGameInstance()).RegisterMappin(data, PHEEpilogue.CommitmentSpot());
    this.m_spotPinShown = true;
    this.Log("map marker placed at Panam's spot by the fire.");
  }

  private func HideSpotPin() -> Void {
    if !this.m_spotPinShown {
      return;
    }
    GameInstance.GetMappinSystem(this.GetGameInstance()).UnregisterMappin(this.m_spotPin);
    this.m_spotPinShown = false;
  }

  // Plays Panam's three commitment lines through the voice system instead of the scene. The
  // automatic path only runs while the quest phase has not passed its gate (no lock seen), so
  // clearing the ready fact keeps the scene from starting later.
  private func StartFallback(reason: String) -> Void {
    this.HideSpotPin();
    this.m_fallbackStarted = true;
    this.SetFactValue(n"phe_commitment_ready", 0);
    PHELog.Warn(this.GetGameInstance(), "epilogue", reason + ". Panam's lines are played through the voice system instead, and phe_commitment_ready is cleared.");
    ArrayClear(this.m_queue);
    this.QueueCategory(n"commitment");
  }

  // ---------------------------------------------------------------- test entry points

  public func Status() -> String {
    return "stage " + IntToString(this.Fact(n"phe_epilogue_stage")) + " since game day " + IntToString(this.Fact(n"phe_epilogue_stage_day"))
      + " (today " + IntToString(this.Today()) + ", " + IntToString(this.Hour()) + ":00)"
      + ", rehab texts " + IntToString(this.Fact(n"phe_epilogue_rehab_texts"))
      + ", commitment ready " + IntToString(this.Fact(n"phe_commitment_ready"))
      + ", scene done " + IntToString(this.Fact(n"phe_commitment_scene_done"))
      + ", married " + IntToString(this.Fact(n"phe_married"))
      + ", queued lines " + IntToString(ArraySize(this.m_queue));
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

  // Manual recovery for a commitment scene that never starts. It releases the scene lock and plays
  // her lines instead. If the pending scene does start later, it plays once more; the log says so.
  public func DebugFallback() -> Void {
    if this.Fact(n"phe_epilogue_stage") != 4 || this.Fact(n"phe_commitment_scene_done") > 0 || this.m_fallbackStarted {
      PHELog.Warn(this.GetGameInstance(), "epilogue", "fallback refused: only possible in stage 4 before the commitment finished (" + this.Status() + ").");
      return;
    }
    this.SetFactValue(n"phe_epilogue_active", 0);
    this.StartFallback("manual fallback requested. If the pending commitment scene starts later, it will play once more");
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
      this.Log("nothing to skip. Stage 4 continues 20 s after Panam is sent home, once V stands within 5 m of her spot by the fire (or 20 seconds within 12 m). A map marker shows the spot.");
    }
  }
}
