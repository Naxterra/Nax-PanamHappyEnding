module PanamHappyEnding

// One transient observation per native popup. No third-party time-skip state is
// changed, and no reward is granted until the native completion callback.
public class PHEBedSleepObservation extends IScriptable {
  public let fromBed: Bool;
  public let actor: wref<ScriptedPuppet>;
  public let actorID: EntityID;
  public let playerID: EntityID;
  public let prepared: Bool;
  public let committed: Bool;
  public let consumed: Bool;
  public let beforeTime: Float;
  public let beforeSim: Float;
}

@addField(TimeskipGameController)
private let m_pheBedSleep: ref<PHEBedSleepObservation>;

@wrapMethod(TimeskipGameController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();
  let player = this.m_player as PlayerPuppet;
  let observation = new PHEBedSleepObservation();
  this.m_pheBedSleep = observation;
  if !IsDefined(player) { return result; }
  observation.playerID = player.GetEntityID();
  let inWorkspot = GameInstance.GetWorkspotSystem(this.m_gameInstance).IsActorInWorkspot(player);
  let bedFact = GameInstance.GetQuestsSystem(this.m_gameInstance).GetFact(n"v_using_apartment_bed") > 0;
  let state = player.GetPlayerStateMachineBlackboard();
  let tier = IsDefined(state) ? state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) : -1;
  // Bed scenes may supply custom popup data. Their explicit native bed fact and
  // cinematic tier remain distinct from the hub's ordinary Wait popup.
  observation.fromBed = !IsDefined(this.m_data) && inWorkspot || bedFact && tier >= 3;
  let partner = PHEPartner.Get(this.m_gameInstance);
  if observation.fromBed && IsDefined(partner) {
    PHEActivities.Get(this.m_gameInstance).ObserveBedStart(player);
    observation.actor = partner.BedSleepCompanion(player);
    if IsDefined(observation.actor) { observation.actorID = observation.actor.GetEntityID(); }
  }
  PHELog.Trace(this.m_gameInstance, "sleep", "popup opened: data " + (IsDefined(this.m_data) ? "present" : "absent")
    + ", bed fact " + (bedFact ? "yes" : "no") + ", player workspot " + (inWorkspot ? "yes" : "no")
    + ", tier " + IntToString(tier) + ", recorded companion " + (IsDefined(observation.actor) ? "yes" : "no") + ".");
  return result;
}

@wrapMethod(TimeskipGameController)
protected cb func OnGlobalInput(event: ref<inkPointerEvent>) -> Bool {
  let observation = this.m_pheBedSleep;
  if IsDefined(observation) && !observation.consumed && this.m_inputEnabled && !event.IsHandled()
    && (event.IsAction(n"click") || event.IsAction(n"one_click_confirm")) {
    observation.prepared = false;
    let player = this.m_player as PlayerPuppet;
    let partner = PHEPartner.Get(this.m_gameInstance);
    let current: ref<ScriptedPuppet>;
    if IsDefined(partner) { current = partner.BedSleepCompanion(player); }
    let recorded: ref<ScriptedPuppet> = observation.actor;
    if observation.fromBed && IsDefined(current) && Equals(current, recorded)
      && Equals(current.GetEntityID(), observation.actorID) && Equals(player.GetEntityID(), observation.playerID) {
      // Sample immediately before the real confirm handler can change time.
      // Popup-open time would falsely include time spent waiting in this UI.
      observation.beforeTime = this.m_timeSystem.GetGameTimeStamp();
      observation.beforeSim = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_gameInstance));
      observation.prepared = true;
    }
  }
  return wrappedMethod(event);
}

@wrapMethod(TimeskipGameController)
private final func PlayTictocAnimation() -> Void {
  let observation = this.m_pheBedSleep;
  if IsDefined(observation) && observation.prepared && !observation.consumed && !this.m_inputEnabled
    && EngineTime.ToFloat(GameInstance.GetSimTime(this.m_gameInstance)) - observation.beforeSim <= 1.0 {
    observation.committed = true;
    PHELog.Trace(this.m_gameInstance, "sleep", "native bed time skip started; waiting for completed clock advance.");
  }
  wrappedMethod();
}

@addMethod(TimeskipGameController)
private func PHESettleBedSleep() -> Void {
  let observation = this.m_pheBedSleep;
  if !IsDefined(observation) || observation.consumed { return; }
  // Consume before callbacks can close/reenter this controller.
  observation.consumed = true;
  if !observation.fromBed || !observation.prepared || !observation.committed { return; }
  let age = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_gameInstance)) - observation.beforeSim;
  if age < 0.0 || age > 120.0 { return; }
  let player = this.m_player as PlayerPuppet;
  if !IsDefined(player) || NotEquals(player.GetEntityID(), observation.playerID) || !IsDefined(observation.actor)
    || NotEquals(observation.actor.GetEntityID(), observation.actorID) { return; }
  let elapsed = this.m_timeSystem.GetGameTimeStamp() - observation.beforeTime;
  let partner = PHEPartner.Get(this.m_gameInstance);
  if IsDefined(partner) && partner.CompleteBedSleep(player, observation.actor, elapsed) { return; }
  PHELog.Trace(this.m_gameInstance, "sleep", "completed popup granted no shared-sleep credit: clock advance "
    + FloatToStringPrec(elapsed, 1) + " s or recorded companion context did not qualify.");
}

@wrapMethod(TimeskipGameController)
protected cb func OnCloseAfterFinishing(proxy: ref<inkAnimProxy>) -> Bool {
  this.PHESettleBedSleep();
  return wrappedMethod(proxy);
}

@wrapMethod(TimeskipGameController)
protected cb func OnCloseAfterCanceling(proxy: ref<inkAnimProxy>) -> Bool {
  this.m_pheBedSleep = null;
  return wrappedMethod(proxy);
}

@wrapMethod(TimeskipGameController)
protected cb func OnUninitialize() -> Bool {
  this.m_pheBedSleep = null;
  return wrappedMethod();
}
