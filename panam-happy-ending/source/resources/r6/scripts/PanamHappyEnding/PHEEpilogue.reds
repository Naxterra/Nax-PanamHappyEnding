module PanamHappyEnding

// The shared epilogue, "The Open Road". It starts after either ending route and runs in stages:
//   1 leave     Rest at the camp until the convoy leaves at dawn (the next 06:00 of game time).
//   2 rehab     Three game days of recovery, one text from Panam per day. The last one confirms
//               that the Relic is gone and the damage is stable.
//   3 campfire  Join the clan at the fire after dark (20:00 to 04:00, near the camp spot).
//   4 commit    Meet Panam on the cliff above the camp. The commitment scene (the native q114
//               "quiet place": she and V sit together, and V can hug her) is started by the quest
//               phase commitment_scene.questphase once this script sets phe_commitment_ready.
//   5 done      phe_married=1 and phe_shared_epilogue_done=1. Both stay set for good.
//
// The stage and its start day live in facts, so the epilogue survives saving and loading. Every
// stage change, text and voiced line is logged. If the commitment quest phase does not even pass
// its gate within 25 seconds, Night City Allies is asked to bring Panam to V, and her commitment
// lines play through the voice system once she is within 25 m. Once the phase has set its lock,
// its Panam waits on the cliff for as long as V takes, so nothing is triggered automatically then.
// GetMod("PanamHappyEnding").EpilogueFallback() is the manual recovery if the scene never starts.
public class PHEEpilogue extends ScriptableSystem {
  private let m_closeTicks: Int32;
  private let m_readySince: Float;
  private let m_sceneSeen: Bool;
  private let m_sceneRunning: Bool;
  private let m_activeSince: Float;
  private let m_quietPinEnsured: Bool;
  private let m_lastStuckHint: Float;
  private let m_companionGoneSince: Float;
  private let m_stuckHints: Int32;
  private let m_lastDismissHint: Float;
  private let m_fallbackStarted: Bool;
  private let m_fallbackQueued: Bool;
  private let m_spawnChecked: Bool;
  private let m_herPin: NewMappinID;
  private let m_herPinActive: Bool;
  private let m_pinnedPanam: wref<ScriptedPuppet>;
  private let m_lastPanamSearch: Float;
  private let m_fallbackSince: Float;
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
    // During any scene, braindance or menu the queue waits, like her field lines do.
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    if IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0 {
      return;
    }
    // Her lines are only spoken by Panam herself. Without her nearby they are skipped and the
    // texts tell the story, so no line ever comes out of V's own position.
    let speaker: ref<GameObject> = this.PanamNearby(player);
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
      this.m_readySince = 0.0;
      this.m_sceneSeen = false;
      this.m_fallbackStarted = false;
      this.m_fallbackQueued = false;
      this.SetFactValue(n"phe_commitment_fallback", 0);
      this.m_lastDismissHint = -100.0;
      this.m_companionGoneSince = 0.0;
      this.m_stuckHints = 0;
      this.m_lastStuckHint = 0.0;
    }
  }

  // Saves that reached stage 4 with an earlier build have the objective without its map pin. The
  // pin is switched on once per session while stage 4 runs, so the marker is always there. The flag
  // is reset after every save load and stage change, so a newly loaded save gets its pin as well.
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_quietPinEnsured = false;
    this.m_herPinActive = false;
    this.m_pinnedPanam = null;
  }

  // Panam's seat on the cliff above the camp. It is the scene's seat workspot (7.18, 24.88, 10.56
  // from the quiet-place marker) placed at the marker V measured in the garage (1828.56, 2283.85,
  // 180.16), with the marker turned by 90 degrees. The q114 scene light of the quiet place
  // (1853.07, 2271.16) lies within six metres of it, which supports the estimate.
  public static func CliffSeat() -> Vector4 { return new Vector4(1853.4, 2276.7, 190.7, 1.0); }

  // True for a Panam who sits on or near the cliff seat. Only the commitment scene puts Panam
  // there, so a companion walking off, a hangout Panam or a quest Panam in the camp below never
  // matches.
  private func IsOnCliff(panam: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(panam) && !panam.IsDead() && Vector4.Distance(panam.GetWorldPosition(), PHEEpilogue.CliffSeat()) <= 15.0;
  }

  // The journal pin can only point at the scene's anchor marker, which sits in the garage below
  // the cliff. Once a Panam sits on the cliff, a pin that follows her replaces it. The pin is
  // checked every tick and moved back to the journal pin as soon as she leaves the cliff.
  private func PinScenePanam(player: ref<PlayerPuppet>) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 150.0);
    let i: Int32 = 0;
    while i < ArraySize(found) {
      if this.IsOnCliff(found[i]) {
        this.m_pinnedPanam = found[i];
        this.m_herPin = PHEDeps.PinOnNpc(game, found[i]);
        this.m_herPinActive = true;
        this.m_quietPinEnsured = true;
        this.SetEntry(PHEEpilogue.PhasePath() + "/meet_panam_quiet/phe_quiet_marker", "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
        let position: Vector4 = found[i].GetWorldPosition();
        this.Log("the map marker now follows the Panam on the cliff at " + FloatToStringPrec(position.X, 1) + ", " + FloatToStringPrec(position.Y, 1) + ", "
          + FloatToStringPrec(position.Z, 1) + ".");
        return;
      }
      i += 1;
    }
  }

  // Removes the pin that follows her. While stage 4 still waits for the commitment, the journal pin
  // comes back on, so V is never left without a marker.
  private func RemoveHerPin(restoreJournalPin: Bool) -> Void {
    if !this.m_herPinActive {
      return;
    }
    PHEDeps.RemovePin(this.GetGameInstance(), this.m_herPin);
    this.m_herPinActive = false;
    this.m_pinnedPanam = null;
    if restoreJournalPin && this.Fact(n"phe_epilogue_stage") == 4 {
      this.m_quietPinEnsured = false;
      this.EnsureQuietPin();
    }
  }

  private func EnsureQuietPin() -> Void {
    if this.m_quietPinEnsured || this.Fact(n"phe_epilogue_stage") != 4 {
      return;
    }
    this.m_quietPinEnsured = true;
    this.SetEntry(PHEEpilogue.PhasePath() + "/meet_panam_quiet/phe_quiet_marker", "gameJournalQuestMapPin", gameJournalEntryState.Active);
  }

  // The quiet-place scene makes V breathe slowly while sitting and closes V's eyes in its final
  // fade. In the original quest the next morning clears both. Here gameplay continues, so both are
  // cleared when the scene ends. Clearing them when they are not active does nothing.
  private func ClearSceneEffects() -> Void {
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) {
      return;
    }
    StatusEffectHelper.RemoveStatusEffect(player, t"BaseStatusEffect.BreathingLow");
    GameObjectEffectHelper.StopEffectEvent(player, n"eyes_closing_slow");
  }

  private func Finish() -> Void {
    this.RemoveHerPin(false);
    this.ClearSceneEffects();
    this.FinishObjective("meet_panam_quiet", "phe_quiet_marker");
    this.SetEntry(PHEEpilogue.QuestPath(), "gameJournalQuest", gameJournalEntryState.Succeeded);
    this.SetFactValue(n"phe_married", 1);
    this.SetFactValue(n"phe_shared_epilogue_done", 1);
    this.SetFactValue(n"phe_epilogue_stage", 5);
    this.Text("phe_road_msg_08");
    this.Log("finished: phe_married=1 and phe_shared_epilogue_done=1.");
    // The scene removes its own Panam when it ends. Night City Allies then brings her back to V as
    // the companion after one game minute, so she stays with V and there is never a second Panam.
    // An automatic fallback already called her at its start. After the manual fallback the scene's
    // Panam may still sit on the cliff, so no companion is called then.
    if PHEConfig.Get(this.GetGameInstance()).rejoinAfterCommitment && !this.m_fallbackStarted {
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
      this.m_quietPinEnsured = false;
    }
    if this.Fact(n"phe_epilogue_active") > 0 {
      this.m_sceneSeen = true;
      if !this.m_sceneRunning {
        this.m_sceneRunning = true;
        this.m_activeSince = this.Now();
        this.m_spawnChecked = false;
      }
      // Ten seconds after the scene was armed, log whether its Panam exists and where.
      if !this.m_spawnChecked && this.Now() - this.m_activeSince > 10.0 {
        this.m_spawnChecked = true;
        this.Log("commitment scene armed 10 s ago: " + PHEDeps.DescribeNearbyPanams(game, player, 120.0) + ".");
      }
      // The commitment phase sets phe_epilogue_active right before its scene node. On the cliff the
      // scene's Panam then sits and waits until V walks up, which can legitimately take any amount
      // of time. So there is no automatic fallback here: it would add a companion Panam while the
      // scene's Panam still sits on the cliff, and the scene would still play later. V only gets up
      // to five hints, one every two minutes, pointing to the marker. The last hint names the manual
      // recovery command in case the scene really never starts.
      this.EnsureQuietPin();
      // The pin follows her only while she is on the cliff and V is not yet next to her, so no pin
      // hangs over the scene. Whenever it is removed, the journal pin comes back, so V always has
      // a marker even if the search later misses her.
      let nearSeat: Bool = Vector4.Distance(player.GetWorldPosition(), PHEEpilogue.CliffSeat()) <= 8.0;
      if this.m_herPinActive && (nearSeat || !this.IsOnCliff(this.m_pinnedPanam)) {
        this.RemoveHerPin(true);
      }
      if stage == 4 && !nearSeat && !this.m_herPinActive && this.Now() - this.m_lastPanamSearch > 5.0 {
        this.m_lastPanamSearch = this.Now();
        this.PinScenePanam(player);
      }
      if stage == 4 && this.Fact(n"phe_commitment_scene_done") == 0 && this.Now() - this.m_activeSince > 90.0
          && this.m_stuckHints < 5 && this.Now() - this.m_lastStuckHint > 120.0 {
        this.m_lastStuckHint = this.Now();
        this.m_stuckHints += 1;
        if this.m_stuckHints < 5 {
          PHEDeps.Notify(game, "Panam is waiting for you up on the cliff. Follow the marker.");
        } else {
          PHEDeps.Notify(game, "Panam is waiting for you up on the cliff. If she is not there, run GetMod(\"PanamHappyEnding\").EpilogueFallback() in the CET console.");
        }
        this.Log("Panam waits on the cliff (" + FloatToStringPrec(this.Now() - this.m_activeSince, 0) + " s since the scene was armed). Hint "
          + IntToString(this.m_stuckHints) + " of 5. " + PHEDeps.DescribeNearbyPanams(game, player, 120.0) + ".");
      }
      return; // A mod scene is running. Nothing else happens, and no queued line plays over it.
    }
    if this.m_sceneRunning {
      this.m_sceneRunning = false;
      this.RemoveHerPin(true);
      this.ClearSceneEffects();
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
      this.EnsureQuietPin();
      if this.Fact(n"phe_commitment_scene_done") > 0 {
        this.Log("the commitment scene completed.");
        this.Finish();
        return;
      }
      if !this.m_fallbackStarted && this.Fact(n"phe_commitment_fallback") > 0 {
        // A fallback was chosen before this save was loaded. Its fact survives saving, the fields
        // do not, so it resumes here: wait for Panam near V, then play her lines. The fact is 3
        // once her lines were queued, so they are never played a second time; the epilogue then
        // finishes on the next tick.
        this.m_fallbackStarted = true;
        this.m_fallbackQueued = this.Fact(n"phe_commitment_fallback") == 3;
        this.m_fallbackSince = this.Now();
        this.Log("resuming the commitment fallback that was chosen before the save was loaded.");
        if this.Fact(n"phe_commitment_fallback") == 1 && PHEConfig.Get(game).rejoinAfterCommitment && !PHEDeps.CompanionPanamSpawned() {
          PHEDeps.CallPanamCompanion(1);
        }
      }
      if this.m_fallbackStarted {
        // The gate stays cleared. The automatic fallback first waits up to two minutes for the
        // called companion to reach V, so her lines come from her and not from nowhere.
        if !this.m_fallbackQueued {
          if IsDefined(this.PanamNearby(player)) {
            this.m_fallbackQueued = true;
            this.SetFactValue(n"phe_commitment_fallback", 3);
            this.QueueCategory(n"commitment");
            this.Log("Panam reached V. Her commitment lines play now.");
          } else if this.Now() - this.m_fallbackSince > 120.0 {
            PHELog.Warn(game, "epilogue", "Panam did not reach V within two minutes. Her commitment lines are skipped and the texts tell the story.");
            this.Finish();
          }
          return;
        }
        // Finish once the queue is done. Lines are skipped if she walks more than 25 m away.
        if ArraySize(this.m_queue) == 0 && !PHEVoice.Get(game).IsBusy() {
          this.Finish();
        }
        return;
      }
      if this.Fact(n"phe_commitment_ready") == 0 {
        // V may wait in the camp or already up on the cliff.
        if distance > 40.0 && Vector4.Distance(player.GetWorldPosition(), PHEEpilogue.CliffSeat()) > 30.0 {
          // Leaving the camp restarts the wait, so a companion dismissed just outside the camp
          // still gets her 20 seconds to walk away.
          this.m_companionGoneSince = 0.0;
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
            PHEDeps.Notify(game, "Send Panam home in Night City Allies first. She will wait for you up on the cliff.");
            this.Log("waiting in the camp: Night City Allies still has Panam in the world.");
          }
          return;
        }
        if this.m_companionGoneSince <= 0.0 {
          this.m_companionGoneSince = this.Now();
        }
        if this.Now() - this.m_companionGoneSince < 20.0 {
          return;
        }
        // The scene plays at its own marker on the cliff above the camp. Panam is spawned there
        // sitting and waits until V walks up and takes a seat, so the scene can start while V is
        // still in the camp. The journal pin points at the cliff.
        this.SetFactValue(n"phe_commitment_ready", 1);
        this.m_readySince = this.Now();
        this.Log("V is in the camp, phe_commitment_ready=1. Panam waits up on the cliff.");
        return;
      }
      if this.m_readySince <= 0.0 {
        this.m_readySince = this.Now(); // Ready was set in an earlier session.
      }
      if !this.m_sceneSeen && this.Now() - this.m_readySince > 25.0 {
        this.StartFallback("the commitment scene did not start within 25 s", true);
      }
    }
  }

  // Plays Panam's commitment lines through the voice system instead of the scene. The automatic
  // path only runs while the quest phase has not passed its gate (no lock seen), so clearing the
  // ready fact keeps the scene from starting later. At that point Panam was sent home, so the
  // automatic path calls her back first and queues the lines when she is near V (see Tick).
  private func StartFallback(reason: String, automatic: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    this.RemoveHerPin(false);
    this.m_fallbackStarted = true;
    this.m_fallbackQueued = false;
    this.m_fallbackSince = this.Now();
    this.SetFactValue(n"phe_commitment_fallback", automatic ? 1 : 2);
    this.SetFactValue(n"phe_commitment_ready", 0);
    PHELog.Warn(game, "epilogue", reason + ". Panam's lines are played through the voice system instead, and phe_commitment_ready is cleared.");
    ArrayClear(this.m_queue);
    if automatic && PHEConfig.Get(game).rejoinAfterCommitment {
      if PHEDeps.CallPanamCompanion(1) {
        this.Log("asked Night City Allies to bring Panam to V for her lines.");
        return;
      }
      PHELog.Warn(game, "epilogue", "Night City Allies did not accept the call for Panam. Her lines play only if she is near V.");
    }
    this.m_fallbackQueued = true;
    this.SetFactValue(n"phe_commitment_fallback", 3);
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

  // Manual recovery for a commitment scene that never starts. It releases the scene lock and plays
  // her lines instead. If the pending scene does start later, it plays once more; the log says so.
  public func DebugFallback() -> Void {
    if this.Fact(n"phe_epilogue_stage") != 4 || this.Fact(n"phe_commitment_scene_done") > 0 || this.m_fallbackStarted {
      PHELog.Warn(this.GetGameInstance(), "epilogue", "fallback refused: only possible in stage 4 before the commitment finished (" + this.Status() + ").");
      return;
    }
    this.SetFactValue(n"phe_epilogue_active", 0);
    this.StartFallback("manual fallback requested. If the pending commitment scene starts later, it will play once more", false);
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
      this.Log("nothing to skip. Stage 4 continues 20 s after Panam is sent home while V is in the camp. Then she waits up on the cliff; the map marker shows where.");
    }
  }
}