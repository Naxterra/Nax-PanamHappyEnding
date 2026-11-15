module PanamHappyEnding

public abstract class PHEFacts {
  public static func IsPanamRomanced(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"sq027_panam_lover") > 0;
  }

  public static func IsSunComplete(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"q203_done") > 0;
  }

  public static func IsTowerStarted(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"q307_point_of_no_return") > 0;
  }

  public static func IsPanamReconciled(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_panam_reconciled") > 0;
  }

  public static func IsEpilogueActive(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_epilogue_active") > 0;
  }

  public static func IsSunEpilogueReady(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_sun_epilogue_ready") > 0;
  }

  public static func IsTowerFollowupReady(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_tower_followup_ready") > 0;
  }

  public static func IsTowerReunionStarted(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_tower_reunion_started") > 0;
  }

  public static func IsTowerReunionObjectiveActive(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_tower_reunion_objective_active") > 0;
  }

  public static func IsTowerReunionComplete(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_tower_reunion_scene_done") > 0;
  }

  public static func IsIntimacyOptedIn(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_intimacy_opt_in") > 0;
  }

  public static func IsIntimacySceneActive(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_intimacy_scene_active") > 0;
  }

  public static func CanStartIntimacyScene(game: GameInstance) -> Bool {
    return PHEFacts.IsPanamRomanced(game)
      && PHEFacts.IsPanamReconciled(game)
      && PHEFacts.IsIntimacyOptedIn(game)
      && !PHEFacts.IsIntimacySceneActive(game);
  }

  public static func SetIntimacyOptIn(game: GameInstance, enabled: Bool) -> Void {
    GameInstance.GetQuestsSystem(game).SetFact(n"phe_intimacy_opt_in", enabled ? 1 : 0);
  }

  public static func SetIntimacySceneActive(game: GameInstance, active: Bool) -> Void {
    GameInstance.GetQuestsSystem(game).SetFact(n"phe_intimacy_scene_active", active ? 1 : 0);
  }
}

public static exec func PHEStatus(game: GameInstance) -> Void {
  let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
  let panamRomanced: Int32 = quests.GetFact(n"sq027_panam_lover");
  let sunComplete: Int32 = quests.GetFact(n"q203_done");
  let towerStarted: Int32 = quests.GetFact(n"q307_point_of_no_return");
  let route: Int32 = quests.GetFact(n"phe_route_selected");
  let reconciled: Int32 = quests.GetFact(n"phe_panam_reconciled");
  let sunEpilogueReady: Int32 = quests.GetFact(n"phe_sun_epilogue_ready");
  let towerFollowupReady: Int32 = quests.GetFact(n"phe_tower_followup_ready");
  let towerReunionStarted: Int32 = quests.GetFact(n"phe_tower_reunion_started");
  let towerReunionObjectiveActive: Int32 = quests.GetFact(n"phe_tower_reunion_objective_active");
  let towerReunionArrived: Int32 = quests.GetFact(n"phe_tower_reunion_arrived");
  let towerReunionSceneDone: Int32 = quests.GetFact(n"phe_tower_reunion_scene_done");
  let intimacyOptIn: Int32 = quests.GetFact(n"phe_intimacy_opt_in");
  let intimacySceneActive: Int32 = quests.GetFact(n"phe_intimacy_scene_active");

  PHELog.Info(game, "quest", s"romance=\(panamRomanced), q203_done=\(sunComplete), q307_ponr=\(towerStarted), route=\(route), reconciled=\(reconciled), sun_epilogue_ready=\(sunEpilogueReady), tower_followup_ready=\(towerFollowupReady), tower_reunion_started=\(towerReunionStarted), tower_objective_active=\(towerReunionObjectiveActive), tower_arrived=\(towerReunionArrived), tower_scene_done=\(towerReunionSceneDone), intimacy_opt_in=\(intimacyOptIn), intimacy_active=\(intimacySceneActive)");
}

// One-command development entry for a clean save. It bypasses only the
// already-validated Tower ending/phone handoff and leaves the playable quest,
// camp marker, arrival detection, scene, choice, and completion path intact.
// It never writes the base game romance fact and never resets a reunion that already happened.
public static exec func PHEStartTower(game: GameInstance) -> Void {
  let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
  if quests.GetFact(n"sq027_panam_lover") == 0 {
    PHELog.Warn(game, "quest", "Tower test start refused: Panam is not romanced in this save. Load a save where she is.");
    return;
  }
  if quests.GetFact(n"phe_tower_reunion_scene_done") > 0 {
    PHELog.Warn(game, "quest", "Tower test start refused: the Tower reunion already happened in this save.");
    return;
  }
  if quests.GetFact(n"phe_tower_reunion_arrived") > 0 || quests.GetFact(n"phe_epilogue_active") > 0 {
    PHELog.Warn(game, "quest", "Tower test start refused: a reunion has already entered its native scene. Its state is preserved.");
    return;
  }

  quests.SetFact(n"phe_tower_reunion_arrived", 0);
  quests.SetFact(n"phe_route_selected", 2);
  quests.SetFact(n"phe_tower_followup_ready", 1);
  quests.SetFact(n"phe_panam_reconciled", 1);

  PHELog.Info(game, "quest", "Tower playable test started. Track No More Goodbyes and follow its camp marker.");
}

// Re-arm the arrival watcher without bypassing native actor release or stable
// gameplay checks. A running or suspended native reunion is never restarted.
public static exec func PHEStartTowerScene(game: GameInstance) -> Void {
  let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
  if quests.GetFact(n"sq027_panam_lover") == 0 || quests.GetFact(n"phe_tower_reunion_scene_done") > 0
    || quests.GetFact(n"phe_tower_reunion_arrived") > 0 || quests.GetFact(n"phe_epilogue_active") > 0 {
    PHELog.Warn(game, "quest", "Tower arrival recovery refused: romance eligibility is missing or the reunion has already entered/completed. Its native scene is preserved.");
    return;
  }
  quests.SetFact(n"phe_tower_reunion_started", 1);
  quests.SetFact(n"phe_tower_reunion_objective_active", 1);
  quests.SetFact(n"phe_tower_reunion_arrival_watch", 1);

  PHELog.Info(game, "quest", "Tower camp arrival watcher re-armed; waiting for the guarded arrival.");
}
