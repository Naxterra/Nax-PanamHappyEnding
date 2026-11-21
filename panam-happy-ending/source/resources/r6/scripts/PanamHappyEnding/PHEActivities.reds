module PanamHappyEnding

// Player-chosen shared plans. Only project journal entries and receipts change;
// native jobs, beds and date actors retain their original owners.
public class PHERaidTarget extends IScriptable {
  public let hash: Uint32;
  public let variant: Int32;
  public let position: Vector4;
}

public enum PHEBeforeWeGoPhase {
  Opening = 60,
  Choice = 61,
  Quiet = 62,
  Settle = 63,
  FollowV = 64,
  LeadIntro = 65,
  LeadWalk = 66,
  LeadArrival = 67,
  LeadRecover = 68
}

public enum PHEMarriedRoadPhase {
  Opening = 70,
  Choice = 71,
  OptIn = 72,
  Decline = 73,
  Driving = 74,
  Finish = 75
}

public class PHEActivities extends ScriptableSystem {
  private persistent let m_kind: CName;
  private persistent let m_phase: Int32;
  private persistent let m_day: Int32;
  private persistent let m_actor: EntityID;
  private persistent let m_target: Uint32;
  private persistent let m_variant: Int32;
  private persistent let m_position: Vector4;
  private persistent let m_sequence: Int32;
  private persistent let m_cursor: Int32;
  private persistent let m_packState: Bool;
  private persistent let m_wakeDay: Int32;
  private persistent let m_nativeMorningArmed: Bool;
  private persistent let m_sleepActor: EntityID;
  private persistent let m_untilMinute: Int32;
  private persistent let m_dateSeconds: Float;
  private persistent let m_beachMoment: Bool;
  private persistent let m_drinkObserved: Bool;
  private persistent let m_privateReturned: Bool;
  private persistent let m_resumeHome: Bool;
  private persistent let m_savedHomeDay: Int32;
  private persistent let m_savedHomeActor: EntityID;
  private let m_dateTickAt: Float;
  private let m_retiredTargetsCleaned: Bool;
  private let m_privateConsent: Bool;
  private let m_talkActive: Bool;
  private let m_retryAt: Float;
  private let m_failures: Int32;
  private let m_dateAvailable: Bool;
  private let m_dateBusy: Bool;
  private persistent let m_dateSeen: Bool;
  private let m_dateDispatched: Bool;
  private let m_dateStatusAt: Float;
  private let m_dateKnown: Bool;
  private let m_dateWarned: Bool;
  private let m_dateSettleUntil: Float;
  private let m_dateProviderRemoved: Bool;
  private persistent let m_dateRecoveryMinute: Int32;
  private persistent let m_dateRecoveryClockMinute: Int32;
  private persistent let m_dateRecoveryFailed: Bool;
  private let m_unavailableSince: Float;
  private let m_startedAt: Float;
  private let m_pin: NewMappinID;
  private let m_nativeBedArmed: Bool;
  private let m_arrival: Uint32;
  private let m_arrivalActor: EntityID;
  private let m_arrivalAt: Float;
  private let m_arrivalPosition: Vector4;
  private persistent let m_towerInitialized: Bool;
  private persistent let m_towerWasDone: Bool;
  private persistent let m_towerPending: Bool;
  private persistent let m_raidCelebrationUntil: Int32;
  private persistent let m_raidCelebrationOfferedNight: Int32;
  private let m_raidCelebrationSpeaker: EntityID;
  private persistent let m_beforeWeGoBedDay: Int32;
  private persistent let m_beforeWeGoBedActor: EntityID;
  private persistent let m_beforeWeGoOffered: Bool;
  private persistent let m_beforeWeGoAtCamp: Bool;
  private persistent let m_beforeWeGoMarriedVariant: Bool;
  private persistent let m_roadCallback: Bool;
  private persistent let m_roadStartPos: Vector4;
  private persistent let m_roadDrivingStarted: Bool;
  private persistent let m_roadMoved: Bool;
  private persistent let m_roadMountSeconds: Float;
  private let m_roadTickAt: Float;
  private let m_roadLastPos: Vector4;
  private let m_roadHasLastPos: Bool;
  private let m_beforeWeGoSettleUntil: Float;
  private let m_beforeWeGoAudioReportedDay: Int32;
  private persistent let m_beforeWeGoWalkStarted: Bool;
  private let m_beforeWeGoWalkUntil: Float;
  private let m_beforeWeGoWalkRetryAt: Float;
  private let m_beforeWeGoWalkFailures: Int32;
  private let m_beforeWeGoWalkProgressAt: Float;
  private let m_beforeWeGoWalkStartDistance: Float;
  private let m_beforeWeGoWalkReplanned: Bool;
  private let m_beforeWeGoBestDoorDistance: Float;
  private let m_beforeWeGoMeetUntil: Float;
  private let m_beforeWeGoWalkPaused: Bool;

  public static func Get(game: GameInstance) -> ref<PHEActivities> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEActivities") as PHEActivities;
  }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  private func Fact(name: CName) -> Int32 { return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name); }
  private func Set(name: CName, value: Int32) -> Void { GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value); }
  private func Minute() -> Int32 {
    let time = GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime();
    return GameTime.Days(time) * 1440 + GameTime.Hours(time) * 60 + GameTime.Minutes(time);
  }
  private func Today() -> Int32 { return GameTime.Days(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime()); }
  private func Hour() -> Int32 { return GameTime.Hours(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime()); }
  private func NightDay() -> Int32 { return this.Today() + (this.Hour() < 4 ? 0 : 1); }
  public func Active() -> Bool { return this.m_phase > 0; }
  public func ReservesNativeActor() -> Bool { return Equals(this.m_kind, n"date") && this.Active(); }
  public func NeedsJobObservation() -> Bool { return Equals(this.m_kind, n"raid") && this.Active(); }
  public func Kind() -> CName { return this.m_kind; }
  private func Hint(text: String) -> Void { PHEDeps.Notify(this.GetGameInstance(), text); }
  private func Log(text: String) -> Void { PHELog.Info(this.GetGameInstance(), "activities", text); }
  private func Path(kind: CName) -> String { return "quests/main_quest/prologue/phe_" + NameToString(kind); }
  private func Entry(kind: CName, objective: String, state: gameJournalEntryState) -> Void {
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(this.Path(kind) + "/together/" + objective,
      "gameJournalQuestObjective", state, JournalNotifyOption.Notify);
  }
  private func Open(kind: CName, objective: String) -> Void {
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    if PHEOutings.IsDate(kind) || Equals(kind, n"private") {
      this.Entry(kind, "arrive", gameJournalEntryState.Inactive);
      this.Entry(kind, "share", gameJournalEntryState.Inactive);
      this.Entry(kind, "finish", gameJournalEntryState.Inactive);
    }
    if Equals(kind, n"home") {
      this.Entry(kind, "evening", gameJournalEntryState.Inactive);
      this.Entry(kind, "sleep", gameJournalEntryState.Inactive);
      this.Entry(kind, "morning", gameJournalEntryState.Inactive);
    }
    if Equals(kind, n"raid") {
      this.Entry(kind, "prepare", gameJournalEntryState.Inactive);
      this.Entry(kind, "job", gameJournalEntryState.Inactive);
      this.Entry(kind, "celebrate", gameJournalEntryState.Inactive);
    }
    if Equals(kind, n"married_road") {
      this.Entry(kind, "offer", gameJournalEntryState.Inactive);
      this.Entry(kind, "drive", gameJournalEntryState.Inactive);
      this.Entry(kind, "finish", gameJournalEntryState.Inactive);
    }
    if Equals(kind, n"before_we_go") {
      this.Entry(kind, "offer", gameJournalEntryState.Inactive);
      this.Entry(kind, "quiet", gameJournalEntryState.Inactive);
      this.Entry(kind, "fallback", gameJournalEntryState.Inactive);
      this.Entry(kind, "door", gameJournalEntryState.Inactive);
    }
    journal.ChangeEntryState(this.Path(kind), "gameJournalQuest", gameJournalEntryState.Active, JournalNotifyOption.Notify);
    journal.ChangeEntryState(this.Path(kind) + "/together", "gameJournalQuestPhase", gameJournalEntryState.Active, JournalNotifyOption.DoNotNotify);
    this.Entry(kind, objective, gameJournalEntryState.Active);
  }
  private func EndJournal(success: Bool) -> Void {
    if !Equals(this.m_kind, n"home") && !Equals(this.m_kind, n"raid") && !Equals(this.m_kind, n"date")
      && !PHEOutings.IsDate(this.m_kind) && !Equals(this.m_kind, n"private")
      && !Equals(this.m_kind, n"before_we_go") && !Equals(this.m_kind, n"married_road") { return; }
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(this.Path(this.m_kind), "gameJournalQuest",
      success ? gameJournalEntryState.Succeeded : gameJournalEntryState.Inactive, JournalNotifyOption.Notify);
  }
  public static func AtHome(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) { return false; }
    let room = PHEHomeArea.Get(player.GetGame());
    return IsDefined(room) && room.Contains(player);
  }
  private func Ready(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, opt allowMoving: Bool) -> Bool {
    return PHEPartner.IsPartner(this.GetGameInstance()) && IsDefined(player) && IsDefined(actor)
      && !PHERelationship.Get(this.GetGameInstance()).IsCold() && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor)
      && (allowMoving || PHEVoice.AmbientStill(player, actor)) && PHEVoice.AvailablePanam(this.GetGameInstance(), actor)
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= (allowMoving ? 10.0 : 6.0)
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0
      && (allowMoving || !PHEConfig.Get(this.GetGameInstance()).partnerPresentation
        || PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(actor));
  }
  private func Begin(kind: CName, phase: Int32, actor: ref<ScriptedPuppet>) -> Void {
    this.m_kind = kind;
    this.m_phase = phase;
    this.m_actor = actor.GetEntityID();
    this.m_day = this.NightDay();
    this.m_sequence += 1;
    this.m_cursor = 0;
    this.m_packState = PHEConfig.Get(this.GetGameInstance()).packLines;
    this.m_failures = 0;
    this.m_retryAt = 0.0;
    this.m_startedAt = this.Now();
    this.m_unavailableSince = 0.0;
    this.m_talkActive = false;
    this.Log("accepted " + NameToString(kind) + " plan, sequence " + IntToString(this.m_sequence) + ".");
  }
  public func CanHome(player: ref<PlayerPuppet>) -> Bool {
    return !this.Active() && PHEConfig.Get(this.GetGameInstance()).homeEvenings && PHEActivities.AtHome(player)
      && this.Fact(n"phe_evening_invite_day") == 0 && this.Fact(n"phe_home_evening_day") != this.NightDay();
  }
  public func StartHome() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if !this.CanHome(player) || !this.Ready(player, actor) { return false; }
    this.Begin(n"home", 1, actor);
    this.Open(n"home", "evening");
    this.Hint("Spend the evening with Panam at home between 19:00 and 04:00. Sleep in the bed afterwards if you want to stay together.");
    return true;
  }
  public func StartRaid() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if this.Active() || !PHEConfig.Get(this.GetGameInstance()).sharedRaids
      || !PHEConfig.Get(this.GetGameInstance()).partnerEvenings || !this.Ready(player, actor) { return false; }
    let target = PHEJobs.Get(this.GetGameInstance()).PlanRaid(player);
    if !IsDefined(target) { this.Hint("No unfinished combat scanner activity is available nearby. Pick another area first."); return false; }
    this.Begin(n"raid", 10, actor);
    this.m_target = target.hash;
    this.m_variant = target.variant;
    this.m_position = target.position;
    this.Open(n"raid", "prepare");
    this.Hint("Your raid is planned for tonight. Talk with Panam after 19:00, then follow the shared raid marker.");
    return true;
  }
  public func CanRaid() -> Bool {
    return !this.Active() && PHEConfig.Get(this.GetGameInstance()).sharedRaids
      && PHEConfig.Get(this.GetGameInstance()).partnerEvenings;
  }
  public func CanOuting(kind: CName) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    return PHEOutings.IsDate(kind) && !this.Active() && PHEConfig.Get(this.GetGameInstance()).independentDates
      && (!Equals(kind, n"out_beach") || PHEConfig.Get(this.GetGameInstance()).sceneAffection)
      && owner.Enabled() && owner.UsesStandalone() && (owner.Mode() == 1 || owner.Mode() == 2);
  }
  public func StartOuting(kind: CName) -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if !this.CanOuting(kind) || !this.Ready(player, actor) || PHEPartner.Get(this.GetGameInstance()).IsTalking() { return false; }
    if !PHEStandaloneCompanion.Get(this.GetGameInstance()).Call() { return false; }
    this.Begin(kind, 40, actor);
    this.m_position = PHEOutings.Position(kind);
    this.m_untilMinute = this.Minute() + 2 * 1440;
    this.m_dateSeconds = 0.0;
    this.m_beachMoment = false;
    this.m_drinkObserved = false;
    this.Open(kind, "arrive");
    this.PinRaid();
    this.Hint("Travel together to the marked meeting place. You can cancel your plan whenever you want.");
    return true;
  }
  public func CanPrivate(player: ref<PlayerPuppet>) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    return (!this.Active() || Equals(this.m_kind, n"home") && this.m_phase == 3)
      && PHEConfig.Get(this.GetGameInstance()).privateMoments
      && PHEConfig.Get(this.GetGameInstance()).sceneAffection && PHEVoice.IsMaleV(this.GetGameInstance())
      && owner.Enabled() && owner.UsesStandalone() && PHEOutings.PrivatePlace(player);
  }
  public func StartPrivate() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if !this.CanPrivate(player) || !this.Ready(player, actor) || PHEPartner.Get(this.GetGameInstance()).IsTalking()
      || this.Active() && NotEquals(actor.GetEntityID(), this.m_actor) { return false; }
    this.m_resumeHome = Equals(this.m_kind, n"home") && this.m_phase == 3;
    if this.m_resumeHome { this.m_savedHomeDay = this.m_day; this.m_savedHomeActor = this.m_actor; }
    this.Begin(n"private", 50, actor);
    this.m_position = player.GetWorldPosition();
    this.m_untilMinute = this.Minute() + 180;
    this.m_privateConsent = false;
    this.m_privateReturned = false;
    this.Open(n"private", "arrive");
    return true;
  }
  public func CanConfirmPrivate() -> Bool {
    return Equals(this.m_kind, n"private") && this.m_phase == 51 && !this.m_talkActive
      && this.Minute() <= this.m_untilMinute && PHEConfig.Get(this.GetGameInstance()).privateMoments
      && PHEConfig.Get(this.GetGameInstance()).sceneAffection;
  }
  public func ConfirmPrivate() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if !this.CanConfirmPrivate() || !this.Ready(player, actor) || !this.OwnedVenue(player, actor) { return false; }
    this.m_privateConsent = true;
    this.m_phase = 52;
    this.m_startedAt = this.Now();
    PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), true);
    PHEStandaloneCompanion.Get(this.GetGameInstance()).QueueAffection(6);
    return true;
  }
  public func PrivateAuthorized(actor: EntityID) -> Bool {
    return Equals(this.m_kind, n"private") && this.m_phase == 52 && this.m_privateConsent
      && Equals(actor, this.m_actor) && this.Minute() <= this.m_untilMinute
      && PHEConfig.Get(this.GetGameInstance()).privateMoments && PHEConfig.Get(this.GetGameInstance()).sceneAffection;
  }
  public func OnPrivateReturn(actor: EntityID, completed: Bool) -> Void {
    if !Equals(this.m_kind, n"private") || this.m_phase != 52 || NotEquals(actor, this.m_actor) { return; }
    this.m_privateConsent = false;
    if !completed { this.Cancel(); return; }
    this.m_privateReturned = true;
    this.m_phase = 53;
    this.m_cursor = 0;
    this.Entry(n"private", "share", gameJournalEntryState.Succeeded);
    this.Entry(n"private", "finish", gameJournalEntryState.Active);
  }
  private func OwnedVenue(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || NotEquals(actor.GetEntityID(), this.m_actor)
      || !PHEStandaloneCompanion.Get(this.GetGameInstance()).Owns(this.m_actor) { return false; }
    if Equals(this.m_kind, n"private") { return PHEOutings.PrivatePlace(player)
      && Vector4.Distance(player.GetWorldPosition(), this.m_position) <= 10.0; }
    return Vector4.Distance(player.GetWorldPosition(), this.m_position) <= 35.0
      && Vector4.Distance(actor.GetWorldPosition(), this.m_position) <= 40.0;
  }
  public func OnDateMoment(actorID: EntityID, kind: Int32, completed: Bool) -> Bool {
    if !Equals(this.m_kind, n"out_beach") || this.m_phase != 42 || !completed
      || (kind != 1 && kind != 2 && kind != 4) || NotEquals(actorID, this.m_actor) { return false; }
    let actor = GameInstance.FindEntityByID(this.GetGameInstance(), actorID) as ScriptedPuppet;
    if !this.OwnedVenue(GetPlayer(this.GetGameInstance()), actor) { return false; }
    this.m_beachMoment = true;
    this.Log("the coast date's affectionate beat completed and returned the exact companion at the venue.");
    return true;
  }
  public func OnDateDrink(player: ref<PlayerPuppet>) -> Void {
    if !Equals(this.m_kind, n"out_bar") || this.m_phase != 42 { return; }
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if this.OwnedVenue(player, actor) && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor)
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 8.0 {
      this.m_drinkObserved = true;
      this.Log("observed a completed native drink consumption with the exact date companion at the venue.");
    }
  }
  // Only cleanup remains for saves made before target practice was retired.
  private func ClearRetiredPracticeTargets() -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !entities.IsReady() { return; }
    let ids = entities.GetTaggedIDs(n"phe_date_practice_target");
    for id in ids { if entities.IsManaged(id) { entities.DeleteEntity(id); } }
    this.m_retiredTargetsCleaned = true;
  }
  private func RetirePracticePlan() -> Void {
    let token = this.m_sequence;
    // Retain the old journal descriptor only so a loaded objective can vanish.
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(this.Path(n"out_range"),
      "gameJournalQuest", gameJournalEntryState.Inactive, JournalNotifyOption.DoNotNotify);
    this.Clear();
    PHEPartner.Get(this.GetGameInstance()).CancelActivityTalk(token);
    this.Log("retired the saved practice plan without awarding completion; other activities and native quests are untouched.");
  }
  private func TickOwnedPlan(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let now = this.Now();
    let elapsed = this.m_dateTickAt > 0.0 ? ClampF(now - this.m_dateTickAt, 0.0, 1.0) : 0.0;
    this.m_dateTickAt = now;
    if Equals(this.m_kind, n"out_beach") && !PHEConfig.Get(this.GetGameInstance()).sceneAffection { this.Cancel(); return; }
    if this.Minute() > this.m_untilMinute || !PHEConfig.Get(this.GetGameInstance()).independentDates && PHEOutings.IsDate(this.m_kind)
      || Equals(this.m_kind, n"private") && (!PHEConfig.Get(this.GetGameInstance()).privateMoments
        || !PHEConfig.Get(this.GetGameInstance()).sceneAffection)
      || PHERelationship.Get(this.GetGameInstance()).IsCold() { this.Cancel(); return; }
    if !IsDefined(actor) || NotEquals(actor.GetEntityID(), this.m_actor) {
      if this.m_unavailableSince <= 0.0 { this.m_unavailableSince = now; }
      if now - this.m_unavailableSince > 120.0 { this.Cancel(); }
      return;
    }
    this.m_unavailableSince = 0.0;
    if this.m_phase == 52 {
      if now - this.m_startedAt > 15.0 && !PHEAffection.Get(this.GetGameInstance()).SuppressesCompanionSpawn() {
        this.m_privateConsent = false;
        PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), false);
        this.m_phase = 51;
        this.Hint("Private time could not start here. Move to clear ground, then choose to stay together again.");
      }
      return;
    }
    if PHEOutings.IsDate(this.m_kind) && this.m_phase == 40 { this.PinRaid(); }
    if !this.OwnedVenue(player, actor) { return; }
    if this.m_phase == 42 {
      if player.IsInCombat() || NPCPuppet.IsInCombat(actor) || IsDefined(GetMountedVehicle(player))
        || IsDefined(GetMountedVehicle(actor)) || !PHEVoice.AvailablePanam(this.GetGameInstance(), actor)
        || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 8.0
        || StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) > 0 { return; }
    } else if !this.Ready(player, actor) { return; }
    if this.m_phase == 40 {
      this.ClearPin();
      this.m_phase = 41;
      this.Entry(this.m_kind, "arrive", gameJournalEntryState.Succeeded);
      this.Entry(this.m_kind, "share", gameJournalEntryState.Active);
    }
    if this.m_phase == 41 { this.Talk(PHEOutings.ArrivalTalk(this.m_kind), actor); return; }
    if this.m_phase == 50 { this.Talk(n"private_invite", actor); return; }
    if this.m_phase == 53 { this.Talk(n"private_after", actor); return; }
    if this.m_phase == 43 { this.Talk(n"date_finish", actor); return; }
    if this.m_phase != 42 { return; }
    this.m_dateSeconds += elapsed;
    if Equals(this.m_kind, n"out_beach") && this.m_beachMoment && this.m_dateSeconds >= 90.0
      || Equals(this.m_kind, n"out_bar") && this.m_drinkObserved && this.m_dateSeconds >= 20.0 {
      this.m_phase = 43;
      this.m_cursor = 0;
      this.Entry(this.m_kind, "share", gameJournalEntryState.Succeeded);
      this.Entry(this.m_kind, "finish", gameJournalEntryState.Active);
    }
  }
  public func CanDate() -> Bool {
    return !this.Active() && this.m_dateAvailable && this.Now() - this.m_dateStatusAt <= 2.0
      && !this.m_dateBusy && PHEConfig.Get(this.GetGameInstance()).sharedDates
      && !PHEConfig.Get(this.GetGameInstance()).independentDates
      && PHEConfig.Get(this.GetGameInstance()).nativeActorCoordination
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).UsesStandalone()
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).Mode() == 1;
  }
  public func StartDate() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if !this.CanDate() || !this.Ready(player, actor) || PHEPartner.Get(this.GetGameInstance()).IsTalking() { return false; }
    this.Begin(n"date", 20, actor);
    this.m_dateDispatched = false;
    this.m_dateSeen = false;
    this.m_dateRecoveryMinute = 0;
    this.m_dateRecoveryClockMinute = 0;
    this.m_dateRecoveryFailed = false;
    this.Open(n"date", "arrange");
    this.Hint("Panam is arranging a date. Look away briefly so her travelling actor can yield to the activity.");
    return true;
  }
  public func DateReady() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    return Equals(this.m_kind, n"date") && this.m_phase == 20 && !this.m_dateDispatched && this.m_dateAvailable && !this.m_dateBusy
      && this.Now() - this.m_startedAt <= 60.0
      && IsDefined(player) && !player.IsInCombat() && !IsDefined(GetMountedVehicle(player))
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).NativeStoryActorReleased();
  }
  public func DispatchDate() -> Bool {
    if !this.DateReady() { return false; }
    this.m_dateDispatched = true;
    this.m_phase = 21;
    this.m_startedAt = this.Now();
    return true;
  }
  public func UpdateDateProvider(available: Bool, busy: Bool, inGame: Bool) -> Void {
    this.m_dateStatusAt = this.Now();
    this.m_dateKnown = true;
    this.m_dateWarned = false;
    this.m_dateSettleUntil = 0.0;
    this.m_dateProviderRemoved = false;
    this.m_dateAvailable = available;
    this.m_dateBusy = busy;
    // A busy report during teardown protects the actor. Only the loaded
    // provider session can confirm or close a booking in this save.
    if !inGame { return; }
    if !this.m_dateRecoveryFailed {
      this.m_dateRecoveryMinute = 0;
      this.m_dateRecoveryClockMinute = 0;
    }
    if !Equals(this.m_kind, n"date") || !this.Active() { return; }
    if busy && this.m_phase == 20 { this.HoldUnconfirmedDate(); return; }
    if !busy && (this.m_dateSeen || this.m_phase == 22) {
      this.Log("the supported date activity ended; releasing only the travelling-actor reservation.");
      this.Clear();
    }
  }
  public func ConfirmDateBooking() -> Bool {
    // Only the bridge call that just dispatched and confirmed an activity can
    // acknowledge its booking. Busy state can survive loading a different save.
    if !Equals(this.m_kind, n"date") || this.m_phase != 21 || !this.m_dateDispatched
      || !this.m_dateBusy || this.m_dateSeen { return false; }
    this.m_dateSeen = true;
    this.Entry(n"date", "arrange", gameJournalEntryState.Succeeded);
    this.EndJournal(true);
    this.Log("supported date provider accepted the booking; no completion reward granted.");
    return true;
  }
  public func DateFailed() -> Void {
    if !Equals(this.m_kind, n"date") || this.m_phase != 21 || this.m_dateSeen { return; }
    if this.m_dateBusy { this.HoldUnconfirmedDate(); return; }
    this.Cancel();
  }
  private func HoldUnconfirmedDate() -> Void {
    this.m_phase = 22;
    this.EndJournal(false);
    this.Log("closed an unconfirmed booking while the outside date holds the companion.");
    this.Hint("An outside date is active. This booking is closed. You can make a new plan with Panam when that date ends.");
  }
  public func OnDateProviderRemoved() -> Void {
    if this.ReservesNativeActor() { this.m_dateProviderRemoved = true; }
  }
  private func ReleaseRemovedDate() -> Void {
    if !PHEStandaloneCompanion.Get(this.GetGameInstance()).CanRecoverActivityReservation() { return; }
    // An accepted booking already has its journal result. Phase 22 also
    // retains a reservation after the shared journal has been closed.
    if !this.m_dateSeen && this.m_phase != 22 { this.EndJournal(false); }
    this.Clear();
    this.Log("the outside date provider is no longer loaded; released the saved reservation without date credit.");
    this.Hint("The old date booking is closed. You can now make a new plan with Panam.");
  }
  private func ClearPin() -> Void {
    if this.m_pin.value != 0ul { GameInstance.GetMappinSystem(this.GetGameInstance()).UnregisterMappin(this.m_pin); }
    this.m_pin = new NewMappinID(0ul);
  }
  private func PinRaid() -> Void {
    if this.m_pin.value != 0ul { return; }
    let data: MappinData;
    data.mappinType = t"Mappins.DefaultStaticMappin";
    data.variant = gamedataMappinVariant.CustomPositionVariant;
    data.active = true;
    data.visibleThroughWalls = true;
    data.debugCaption = PHEOutings.IsDate(this.m_kind) ? PHEOutings.Title(this.m_kind) : "Raid with Panam";
    this.m_pin = GameInstance.GetMappinSystem(this.GetGameInstance()).RegisterMappin(data, this.m_position);
  }
  public func OnSharedJob(hash: Uint32, actor: EntityID) -> Void {
    if !Equals(this.m_kind, n"raid") || this.m_phase != 11 || hash != this.m_target || NotEquals(actor, this.m_actor) { return; }
    this.m_phase = 12;
    this.m_raidCelebrationUntil = this.NightDay() + 1;
    this.ClearPin();
    this.Entry(n"raid", "job", gameJournalEntryState.Succeeded);
    this.Entry(n"raid", "celebrate", gameJournalEntryState.Active);
    if this.Fact(n"phe_morning_after_day") > 0 {
      this.Hint("Raid complete. Panam will invite you to celebrate after the pending camp morning.");
    }
    this.TickRaidCelebration();
    this.Log("the planned native raid completed with the original companion's qualified participation.");
  }
  public func OnJobScanComplete() -> Void {
    // Called only after the participation observer has delivered its qualified
    // result. A faster activity tick must never race that two-second scan.
    if !Equals(this.m_kind, n"raid") || this.m_phase != 11 { return; }
    let phase: Uint16;
    let variant: Uint16;
    let active: Bool;
    if GameInstance.GetMappinSystem(this.GetGameInstance()).GetPointOfInterestMappinSavedState(this.m_target, phase, variant, active)
      && (Cast<Int32>(phase) == EnumInt(gamedataMappinPhase.CompletedPhase) || Cast<Int32>(variant) != this.m_variant) { this.Cancel(); }
  }
  public func AwaitingRaidCelebration() -> Bool {
    return this.RaidCelebrationPending(this.m_sequence);
  }
  public func RaidCelebrationPending(token: Int32) -> Bool {
    return token > 0 && token == this.m_sequence && Equals(this.m_kind, n"raid") && this.m_phase == 12;
  }
  public func RaidCelebrationExpired(token: Int32) -> Bool {
    return this.RaidCelebrationPending(token) && this.NightDay() > this.m_raidCelebrationUntil;
  }
  public func RaidCelebrationActor(token: Int32) -> EntityID {
    if !this.RaidCelebrationPending(token) { return new EntityID(); }
    // Native job participation is already earned. A later reload or recall
    // can register a new body for the same provider's companion. Only the
    // companion can participate in a fresh celebration, never a camp resident.
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if IsDefined(actor) && actor.IsAttached() { return actor.GetEntityID(); }
    return new EntityID();
  }
  public func AdmitRaidCelebrationSpeaker(token: Int32, actor: EntityID) -> Bool {
    if !EntityID.IsDefined(actor) || !Equals(actor, this.RaidCelebrationActor(token)) { return false; }
    this.m_raidCelebrationSpeaker = actor;
    return true;
  }
  public func OnCampEveningCompleted(raidToken: Int32, actor: EntityID) -> Void {
    // The conversation checked this exact live speaker through its final
    // line. A squad toggle in the meantime cannot erase the exchange.
    if !this.RaidCelebrationPending(raidToken) {
      this.Log("raid conversation completed without credit because plan " + IntToString(raidToken) + " was no longer pending.");
      return;
    }
    if !EntityID.IsDefined(actor) || NotEquals(actor, this.m_raidCelebrationSpeaker) {
      this.Log("raid conversation completed without credit because its actor did not match the admitted speaker.");
      return;
    }
    this.Entry(n"raid", "celebrate", gameJournalEntryState.Succeeded);
    this.Set(n"phe_raids_together", this.Fact(n"phe_raids_together") + 1);
    this.EndJournal(true);
    this.Clear();
  }
  private func TickRaidCelebration() -> Void {
    let partner = PHEPartner.Get(this.GetGameInstance());
    let night = this.NightDay();
    // A saved phase-12 plan from an older build gets a fresh opportunity.
    // An unmarked ordinary invitation from that save still has its own outcome.
    if this.m_raidCelebrationUntil == 0 {
      this.m_raidCelebrationUntil = night + 1;
      if this.Fact(n"phe_evening_invite_day") > 0 {
        this.Hint("Finish the current evening first. The saved raid still needs its own celebration.");
      }
    }
    if night > this.m_raidCelebrationUntil {
      if partner.IsRaidCelebrationInProgress(this.m_sequence) { return; }
      this.Cancel();
      this.Hint("The raid is done, but the camp celebration expired.");
      return;
    }
    if this.m_raidCelebrationOfferedNight < night && partner.InviteAfterRaid(this.m_sequence) {
      this.m_raidCelebrationOfferedNight = night;
    }
  }
  public func ObserveBedStart(player: ref<PlayerPuppet>) -> Void {
    this.m_nativeBedArmed = Equals(this.m_kind, n"home") && this.m_phase == 3 && PHEActivities.AtHome(player)
      && this.Fact(n"mq055_02_megabuilding_panam_active") > 0 && this.Fact(n"mq055_sleeping_done") == 0;
  }
  public func OnBedSleep(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, wakeMinute: Int32) -> Void {
    if !PHEActivities.AtHome(player) { return; }
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    let sleepDay = wakeMinute / 1440 + 1;
    if this.BeforeWeGoDayEligible(sleepDay) && IsDefined(actor) && Equals(owner.Actor(), actor) {
      this.m_beforeWeGoBedDay = sleepDay;
      this.m_beforeWeGoBedActor = actor.GetEntityID();
      this.m_beforeWeGoOffered = false;
      this.m_beforeWeGoAtCamp = false;
    }
    if !Equals(this.m_kind, n"home") || this.m_phase != 3 { return; }
    this.m_sleepActor = actor.GetEntityID();
    this.m_wakeDay = sleepDay;
    this.m_nativeMorningArmed = this.m_nativeBedArmed;
    this.m_nativeBedArmed = false;
    this.m_phase = 4;
    this.Entry(n"home", "sleep", gameJournalEntryState.Succeeded);
    this.Entry(n"home", "morning", gameJournalEntryState.Active);
  }
  public func OnMorningCompleted(day: Int32) -> Void {
    if !Equals(this.m_kind, n"home") || this.m_phase != 4 || day != this.m_wakeDay { return; }
    this.Entry(n"home", "morning", gameJournalEntryState.Succeeded);
    this.EndJournal(true);
    this.Clear();
  }
  public func HasH10BedWake(day: Int32, actor: EntityID) -> Bool {
    return day > 0 && EntityID.IsDefined(actor) && !this.m_nativeMorningArmed
      && (Equals(this.m_kind, n"home") && this.m_phase == 4 && day == this.m_wakeDay && Equals(actor, this.m_sleepActor)
        || day == this.m_beforeWeGoBedDay && Equals(actor, this.m_beforeWeGoBedActor));
  }
  private func BeforeWeGoDayEligible(day: Int32) -> Bool {
    let last = this.Fact(n"phe_before_we_go_last_day");
    if last <= 0 { return true; }
    return day > 0 && (day - last >= 2 || day < last);
  }
  public func ArmBeforeWeGo(day: Int32, actor: EntityID) -> Void {
    if day != this.Today() + 1 || this.Hour() >= 12 || day != this.m_beforeWeGoBedDay
      || NotEquals(actor, this.m_beforeWeGoBedActor) || !this.BeforeWeGoDayEligible(day) { return; }
    this.m_beforeWeGoOffered = true;
    this.m_beforeWeGoAtCamp = false;
  }
  public func ArmCampBeforeWeGo(day: Int32, actor: EntityID) -> Void {
    if day != this.Today() + 1 || this.Hour() < 6 || this.Hour() >= 12
      || !EntityID.IsDefined(actor) || !this.BeforeWeGoDayEligible(day) { return; }
    this.m_beforeWeGoBedDay = day;
    this.m_beforeWeGoBedActor = actor;
    this.m_beforeWeGoOffered = true;
    this.m_beforeWeGoAtCamp = true;
  }
  private func CampBeforeWeGoContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, expected: EntityID) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    if !IsDefined(player) || !IsDefined(actor) || actor.IsDead() || !owner.Enabled() || owner.Mode() == 3
      || NotEquals(owner.Actor(), actor) || NotEquals(actor.GetEntityID(), expected) {
      return false;
    }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 20.0 { return false; }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    return AbsF(playerPosition.Z - actorPosition.Z) <= 2.5
      && Vector4.Distance(playerPosition, actorPosition) <= 10.0;
  }
  private func BeforeWeGoEnabled() -> Bool {
    let config = PHEConfig.Get(this.GetGameInstance());
    return config.homeEvenings && config.companionVoice && config.partnerTalk && config.packLines
      && config.partnerPresentation && PHEVoice.IsMaleV(this.GetGameInstance());
  }
  private func BeforeWeGoAudio(category: CName, count: Int32) -> Bool {
    let game = this.GetGameInstance();
    let lines = PHEVoiceBank.Category(category);
    if ArraySize(lines) != count { return false; }
    for line in lines {
      if !PHEVoice.HasRecording(game, line)
        || !PHEVoice.IsVLine(line) && PHEPartnerPresentationBank.Index(line) <= 0 { return false; }
    }
    return true;
  }
  private func BeforeWeGoContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, expected: EntityID, opt allowExit: Bool) -> Bool {
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    if !IsDefined(player) || !IsDefined(actor) || actor.IsDead() || !owner.Enabled() || owner.Mode() == 3
      || NotEquals(owner.Actor(), actor) || NotEquals(actor.GetEntityID(), expected)
      || allowExit && owner.Mode() != 1
      || !(PHEActivities.AtHome(player) || allowExit && PHEHomeArea.NearExit(player)) {
      return false;
    }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    let maxDistance = 10.0;
    if this.BeforeWeGoWalking(expected) { maxDistance = 18.0; }
    return AbsF(playerPosition.Z - actorPosition.Z) <= 1.5
      && Vector4.Distance(playerPosition, actorPosition) <= maxDistance;
  }
  private func UseMarriedBeforeWeGoVariant(atCamp: Bool) -> Bool {
    return PHEPartner.IsMarried(this.GetGameInstance()) && this.BeforeWeGoAudio(n"before_we_go_married_open", 1)
      && this.BeforeWeGoAudio(n"before_we_go_married_quiet", 4)
      && (atCamp || this.Fact(n"phe_mornings_together") % 2 == 1);
  }
  private func BeforeWeGoLinesReady(atCamp: Bool) -> Bool {
    let baseReady = this.BeforeWeGoAudio(n"before_we_go_open", 1) && this.BeforeWeGoAudio(n"before_we_go_quiet", 4);
    return (this.UseMarriedBeforeWeGoVariant(atCamp) || baseReady) && this.BeforeWeGoAudio(n"before_we_go_follow_v", 2);
  }
  public func CampBeforeWeGoGatheringReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    if !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() { return false; }
    let game = this.GetGameInstance();
    if !this.BeforeWeGoEnabled() || !PHEPartner.IsPartner(game) || !PHEPartner.Get(game).HasRegisteredCampCompanion(actor) { return false; }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 20.0 { return false; }
    if Equals(this.m_kind, n"before_we_go") && this.m_variant == 1 && this.m_phase > 0 {
      return this.BeforeWeGoWindowOpen() && Equals(actor, this.m_actor);
    }
    let day = this.Today() + 1;
    return this.m_beforeWeGoOffered && this.m_beforeWeGoAtCamp && day == this.m_beforeWeGoBedDay
      && this.Hour() < 12 && Equals(actor, this.m_beforeWeGoBedActor) && this.BeforeWeGoDayEligible(day)
      && this.BeforeWeGoLinesReady(true);
  }
  private func StartBeforeWeGo(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !this.m_beforeWeGoOffered { return false; }
    if this.m_beforeWeGoBedDay != this.Today() + 1 || this.Hour() >= 12 || !this.BeforeWeGoDayEligible(this.m_beforeWeGoBedDay) {
      this.m_beforeWeGoOffered = false;
      this.m_beforeWeGoAtCamp = false;
      this.m_beforeWeGoBedDay = 0;
      this.m_beforeWeGoBedActor = new EntityID();
      return false;
    }
    if !this.BeforeWeGoEnabled() { return false; }
    let validContext = false;
    if this.m_beforeWeGoAtCamp {
      validContext = this.CampBeforeWeGoContext(player, actor, this.m_beforeWeGoBedActor);
    }
    if !this.m_beforeWeGoAtCamp {
      validContext = this.BeforeWeGoContext(player, actor, this.m_beforeWeGoBedActor);
    }
    if !validContext { return false; }
    let game = this.GetGameInstance();
    let partner = PHEPartner.Get(game);
    if partner.IsTalking() || partner.WaitingForChoice()
      || PHEVoice.Get(game).IsBusy()
      || !PHECompanionMenu.Get(game).CanOfferConversation() || !this.Ready(player, actor) { return false; }
    let marriedVariant = this.UseMarriedBeforeWeGoVariant(this.m_beforeWeGoAtCamp);
    if !this.BeforeWeGoLinesReady(this.m_beforeWeGoAtCamp) {
      if this.m_beforeWeGoAudioReportedDay != this.m_beforeWeGoBedDay {
        this.m_beforeWeGoAudioReportedDay = this.m_beforeWeGoBedDay;
        this.Log("Before We Go is waiting for its complete voice and facial performance bank.");
      }
      return false;
    }
    let atCamp = this.m_beforeWeGoAtCamp;
    this.Begin(n"before_we_go", EnumInt(PHEBeforeWeGoPhase.Opening), actor);
    this.m_day = this.m_beforeWeGoBedDay;
    this.m_beforeWeGoMarriedVariant = marriedVariant;
    this.m_variant = 0;
    if atCamp { this.m_variant = 1; }
    this.m_beforeWeGoOffered = false;
    this.m_beforeWeGoAtCamp = false;
    this.m_beforeWeGoBedDay = 0;
    this.m_beforeWeGoBedActor = new EntityID();
    return true;
  }
  public func WaitingForBeforeWeGoChoice() -> Bool {
    return Equals(this.m_kind, n"before_we_go") && this.m_phase == EnumInt(PHEBeforeWeGoPhase.Choice);
  }
  public func CanChooseBeforeWeGo(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let validContext = false;
    if this.m_variant == 1 { validContext = this.CampBeforeWeGoContext(player, actor, this.m_actor); }
    if this.m_variant != 1 { validContext = this.BeforeWeGoContext(player, actor, this.m_actor); }
    return this.WaitingForBeforeWeGoChoice() && this.BeforeWeGoWindowOpen() && this.BeforeWeGoEnabled() && validContext
      && !PHEVoice.Get(this.GetGameInstance()).IsBusy() && this.Ready(player, actor);
  }
  public func ChooseBeforeWeGo(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, stay: Bool) -> Bool {
    if !this.CanChooseBeforeWeGo(player, actor) { return false; }
    let phase = EnumInt(PHEBeforeWeGoPhase.Quiet);
    let objective = "quiet";
    if !stay {
      let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
      if !owner.Call() { return false; }
      phase = EnumInt(PHEBeforeWeGoPhase.FollowV);
      objective = "fallback";
      let target: Vector4;
      if owner.CanLeadToDoor(actor) && this.BeforeWeGoAudio(n"before_we_go_lead", 2)
        && this.BeforeWeGoAudio(n"before_we_go_destination", 1)
        && PHEHomeArea.Get(this.GetGameInstance()).FindDoorLeadTarget(player, actor, target) {
        phase = EnumInt(PHEBeforeWeGoPhase.LeadIntro);
        objective = "door";
        this.m_position = target;
        this.m_beforeWeGoWalkStarted = false;
        this.Log("Before We Go found a route inside H10 for the original companion.");
      }
    }
    this.m_phase = phase;
    this.Entry(n"before_we_go", "offer", gameJournalEntryState.Succeeded);
    this.Entry(n"before_we_go", objective, gameJournalEntryState.Active);
    return true;
  }
  private func FinishBeforeWeGo(objective: String) -> Void {
    this.Entry(n"before_we_go", objective, gameJournalEntryState.Succeeded);
    this.EndJournal(true);
    this.Set(n"phe_before_we_go_done", 1);
    this.Set(n"phe_before_we_go_last_day", this.m_day);
    this.Log("Before We Go finished on the " + objective + " branch.");
    this.Clear();
  }
  public func BeforeWeGoWalking(id: EntityID) -> Bool {
    return Equals(this.m_kind, n"before_we_go") && this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadWalk)
      && Equals(this.m_actor, id);
  }
  private func BeforeWeGoDeparture() -> Bool {
    return this.m_phase >= EnumInt(PHEBeforeWeGoPhase.FollowV);
  }
  public func BeforeWeGoFollowV(token: Int32) -> Bool {
    return token > 0 && token == this.m_sequence && Equals(this.m_kind, n"before_we_go")
      && (this.m_phase == EnumInt(PHEBeforeWeGoPhase.FollowV) || this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadRecover));
  }
  private func GiveUpDoorLead() -> Void {
    this.m_phase = EnumInt(PHEBeforeWeGoPhase.LeadRecover);
    PHEStandaloneCompanion.Get(this.GetGameInstance()).StopDoorLead(this.m_actor);
    this.Entry(n"before_we_go", "door", gameJournalEntryState.Inactive);
    this.Entry(n"before_we_go", "fallback", gameJournalEntryState.Active);
    this.Hint("Take the lead. Panam will follow you.");
    this.Log("Before We Go returned the door walk to ordinary Follow.");
  }
  private func TickBeforeWeGoWalk(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let now = this.Now();
    let game = this.GetGameInstance();
    let owner = PHEStandaloneCompanion.Get(game);
    let leased = owner.HasLease(this.m_actor, n"before_we_go");
    let doorDistance = Vector4.Distance(actor.GetWorldPosition(), this.m_position);
    let atDoor = this.m_beforeWeGoWalkStarted && doorDistance <= 1.1;
    if leased && (this.m_beforeWeGoWalkPaused || !owner.DoorLeadCanContinue(actor)) {
      if !this.m_beforeWeGoWalkPaused {
        this.m_beforeWeGoWalkPaused = true;
        this.Log("Before We Go paused the door walk when companion control became unavailable.");
      }
      owner.StopDoorLead(this.m_actor);
      this.m_beforeWeGoWalkRetryAt = now + 1.5;
      return;
    }
    this.m_beforeWeGoWalkPaused = false;
    if atDoor {
      if this.m_beforeWeGoMeetUntil <= 0.0 { this.m_beforeWeGoMeetUntil = now + 60.0; }
      if Vector4.Distance(player.GetWorldPosition(), this.m_position) <= 2.8 && (leased || owner.CanLeadToDoor(actor)) {
        this.m_phase = EnumInt(PHEBeforeWeGoPhase.LeadArrival);
        owner.StopDoorLead(this.m_actor);
        this.Log("Before We Go: the original companion reached the H10 door and V joined her.");
        return;
      }
      if now >= this.m_beforeWeGoMeetUntil { this.GiveUpDoorLead(); }
      return;
    }
    if this.m_beforeWeGoWalkUntil <= 0.0 { this.m_beforeWeGoWalkUntil = now + 24.0; }
    if now >= this.m_beforeWeGoWalkUntil { this.GiveUpDoorLead(); return; }
    if leased {
      // The command state can end before the original actor finishes moving.
      // Keep ownership while she still makes physical progress toward the door.
      if this.m_beforeWeGoBestDoorDistance - doorDistance >= 0.20 {
        this.m_beforeWeGoBestDoorDistance = doorDistance;
        this.m_beforeWeGoWalkProgressAt = now;
      }
      // Replan from her moving position once she is clear of the starting pose.
      // The first H10 walk can stop on the approach despite a valid full path.
      if !this.m_beforeWeGoWalkReplanned && doorDistance > 2.8
        && this.m_beforeWeGoWalkStartDistance - doorDistance >= 1.3
        && Vector4.Length2D(actor.GetVelocity()) >= 0.7 {
        this.m_beforeWeGoWalkReplanned = true;
        if PHEHomeArea.Get(game).CanWalkToDoorTarget(player, actor, this.m_position) {
          owner.StopDoorLead(this.m_actor);
          if owner.StartDoorLead(actor, this.m_position) {
            this.m_beforeWeGoBestDoorDistance = doorDistance;
            this.m_beforeWeGoWalkProgressAt = now;
            this.Log("Before We Go replanned the original companion's walk from the H10 approach.");
            return;
          }
          this.m_beforeWeGoWalkFailures += 1;
          this.m_beforeWeGoWalkRetryAt = now + 1.5;
          this.Log("Before We Go: the companion controller refused the replanned door walk.");
          return;
        }
        this.Log("Before We Go: the approach became blocked before the door walk could replan.");
      }
      let stallLimit = 4.0;
      if owner.DoorLeadMoving(actor) { stallLimit = 6.0; }
      if now - this.m_beforeWeGoWalkProgressAt >= stallLimit {
        this.m_beforeWeGoWalkFailures += 1;
        owner.StopDoorLead(this.m_actor);
        this.m_beforeWeGoWalkRetryAt = now + 1.5;
        this.Log("Before We Go: the companion stopped making progress with " + FloatToStringPrec(doorDistance, 2) + " m left.");
      }
      return;
    }
    if now < this.m_beforeWeGoWalkRetryAt || !owner.CanLeadToDoor(actor) || PHEVoice.Get(game).IsBusy()
      || PHEPartner.Get(game).IsTalking() { return; }
    if this.m_beforeWeGoWalkFailures >= 2 { this.GiveUpDoorLead(); return; }
    this.m_beforeWeGoWalkRetryAt = now + 1.5;
    let routeAvailable = PHEHomeArea.Get(game).CanWalkToDoorTarget(player, actor, this.m_position);
    if routeAvailable && owner.StartDoorLead(actor, this.m_position) {
      this.m_beforeWeGoWalkStarted = true;
      this.m_beforeWeGoWalkStartDistance = doorDistance;
      this.m_beforeWeGoWalkReplanned = false;
      this.m_beforeWeGoBestDoorDistance = doorDistance;
      this.m_beforeWeGoWalkProgressAt = now;
      this.Log("Before We Go started the original companion's native walk "
        + FloatToStringPrec(doorDistance, 2) + " m from the H10 door.");
      return;
    }
    this.m_beforeWeGoWalkFailures += 1;
    this.Log(routeAvailable ? "Before We Go: the companion controller refused the door walk."
      : "Before We Go: the checked route to the door is no longer clear.");
  }
  private func BeforeWeGoWindowOpen() -> Bool {
    return this.Today() + 1 == this.m_day
      && (this.Hour() < 12 || this.m_phase > EnumInt(PHEBeforeWeGoPhase.Choice));
  }
  private func BeforeWeGoContextExpired(inContext: Bool) -> Bool {
    if inContext { this.m_unavailableSince = 0.0; return false; }
    // The plan's age says nothing about how long the original actor was missing.
    let now = this.Now();
    if this.m_unavailableSince <= 0.0 { this.m_unavailableSince = now; }
    return now - this.m_unavailableSince >= 12.0;
  }
  private func TickBeforeWeGo(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let walking = this.BeforeWeGoWalking(this.m_actor);
    let inContext = false;
    if this.m_variant == 1 { inContext = this.CampBeforeWeGoContext(player, actor, this.m_actor); }
    if this.m_variant != 1 { inContext = this.BeforeWeGoContext(player, actor, this.m_actor, this.BeforeWeGoDeparture()); }
    if walking && !inContext { PHEStandaloneCompanion.Get(this.GetGameInstance()).StopDoorLead(this.m_actor); }
    if this.m_phase == EnumInt(PHEBeforeWeGoPhase.Settle) {
      if !inContext || this.Now() >= this.m_beforeWeGoSettleUntil { this.FinishBeforeWeGo("quiet"); }
      return;
    }
    if !this.BeforeWeGoEnabled() { this.Cancel(); return; }
    if !this.BeforeWeGoWindowOpen() {
      if this.m_phase >= EnumInt(PHEBeforeWeGoPhase.Choice) { this.Hint("The morning has passed."); }
      this.Cancel();
      return;
    }
    if this.BeforeWeGoContextExpired(inContext) {
      this.Cancel();
      this.Hint("Your morning conversation with Panam ended.");
      return;
    }
    if !inContext { return; }
    if walking {
      this.TickBeforeWeGoWalk(player, actor);
      return;
    }
    if this.m_talkActive || this.Now() < this.m_retryAt || !this.Ready(player, actor, this.BeforeWeGoFollowV(this.m_sequence)) { return; }
    let category: CName;
    let count: Int32;
    let openCategory = n"before_we_go_open";
    let quietCategory = n"before_we_go_quiet";
    if this.m_beforeWeGoMarriedVariant {
      openCategory = n"before_we_go_married_open";
      quietCategory = n"before_we_go_married_quiet";
    }
    if this.m_phase == EnumInt(PHEBeforeWeGoPhase.Opening) { category = openCategory; count = 1; }
    else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.Quiet) { category = quietCategory; count = 4; }
    else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.FollowV) { category = n"before_we_go_follow_v"; count = 2; }
    else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadIntro) { category = n"before_we_go_lead"; count = 2; }
    else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadArrival) || this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadRecover) {
      // Giving V the next destination also works when he takes the lead.
      category = n"before_we_go_destination"; count = 1;
    }
    if count <= 0 { return; }
    if this.BeforeWeGoAudio(category, count) { this.Talk(category, actor); }
    else { this.Cancel(); }
  }

  private func MarriedRoadPlace(player: ref<PlayerPuppet>) -> Bool {
    if PHEActivities.AtHome(player) { return true; }
    return Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 15.0;
  }

  private func MarriedRoadAudioReady(callback: Bool) -> Bool {
    let openReady = false;
    if callback { openReady = this.BeforeWeGoAudio(n"open_road_open_callback", 3); }
    if !openReady { openReady = this.BeforeWeGoAudio(n"open_road_open", 2); }
    return openReady && this.BeforeWeGoAudio(n"open_road_yes", 2)
      && this.BeforeWeGoAudio(n"open_road_no", 2) && this.BeforeWeGoAudio(n"open_road_finish", 1);
  }

  private func StartMarriedRoadIfReady(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if this.Active() || !PHEPartner.IsMarried(this.GetGameInstance()) { return false; }
    let config = PHEConfig.Get(this.GetGameInstance());
    if !config.companionVoice || !config.partnerTalk || !config.packLines || !config.partnerPresentation { return false; }
    if !PHEVoice.IsMaleV(this.GetGameInstance()) { return false; }
    let hour = this.Hour();
    if hour < 8 || hour >= 17 { return false; }
    let day = this.Today() + 1;
    let lastRoad = this.Fact(n"phe_married_road_last_day");
    if lastRoad > 0 && day >= lastRoad && day - lastRoad < 3 { return false; }
    if this.m_beforeWeGoOffered || this.Fact(n"phe_before_we_go_last_day") == day { return false; }
    if this.Fact(n"phe_morning_after_day") == day { return false; }
    let partner = PHEPartner.Get(this.GetGameInstance());
    if partner.IsTalking() || partner.WaitingForChoice() { return false; }
    if PHEVoice.Get(this.GetGameInstance()).IsBusy() || !PHECompanionMenu.Get(this.GetGameInstance()).CanOfferConversation() { return false; }
    if !this.MarriedRoadPlace(player) || !this.Ready(player, actor) { return false; }
    if !GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8) { return false; }
    let hasCallback = partner.HasSharedRoadsideNight() && this.BeforeWeGoAudio(n"open_road_open_callback", 3);
    if !hasCallback && !this.BeforeWeGoAudio(n"open_road_open", 2) { return false; }
    if !this.BeforeWeGoAudio(n"open_road_yes", 2) || !this.BeforeWeGoAudio(n"open_road_no", 2) || !this.BeforeWeGoAudio(n"open_road_finish", 1) { return false; }
    this.Begin(n"married_road", EnumInt(PHEMarriedRoadPhase.Opening), actor);
    this.m_day = day;
    this.m_roadCallback = hasCallback;
    this.m_roadDrivingStarted = false;
    this.m_roadMoved = false;
    this.m_roadMountSeconds = 0.0;
    this.m_roadTickAt = 0.0;
    this.m_roadHasLastPos = false;
    return true;
  }

  public func WaitingForMarriedRoadChoice() -> Bool {
    return Equals(this.m_kind, n"married_road") && this.m_phase == EnumInt(PHEMarriedRoadPhase.Choice);
  }

  public func ReservesChoiceActor(id: EntityID) -> Bool {
    return (this.WaitingForBeforeWeGoChoice() || this.WaitingForMarriedRoadChoice())
      && EntityID.IsDefined(id) && Equals(id, this.m_actor);
  }

  public func CanChooseMarriedRoad(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !this.WaitingForMarriedRoadChoice() || !IsDefined(player) || !IsDefined(actor) { return false; }
    if NotEquals(actor.GetEntityID(), this.m_actor) || PHEVoice.Get(this.GetGameInstance()).IsBusy() { return false; }
    return PHEPartner.IsMarried(this.GetGameInstance()) && this.Ready(player, actor);
  }

  public func ChooseMarriedRoad(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, accept: Bool) -> Bool {
    if !this.CanChooseMarriedRoad(player, actor) { return false; }
    this.m_cursor = 0;
    if accept {
      let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
      if !owner.Call() { return false; }
      this.m_phase = EnumInt(PHEMarriedRoadPhase.OptIn);
      this.Entry(n"married_road", "offer", gameJournalEntryState.Succeeded);
      this.Entry(n"married_road", "drive", gameJournalEntryState.Active);
      return true;
    }
    this.m_phase = EnumInt(PHEMarriedRoadPhase.Decline);
    return true;
  }

  private func TickMarriedRoad(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !PHEPartner.IsMarried(game) || PHERelationship.Get(game).IsCold() || !config.companionVoice
      || !config.partnerTalk || !config.packLines || !config.partnerPresentation || !PHEVoice.IsMaleV(game) {
      this.Cancel();
      return;
    }
    let validActor = IsDefined(actor) && Equals(actor.GetEntityID(), this.m_actor) && !actor.IsDead();
    if !validActor {
      if this.m_unavailableSince <= 0.0 { this.m_unavailableSince = this.Now(); }
      if this.Now() - this.m_unavailableSince >= 120.0 { this.Cancel(); }
      return;
    }
    this.m_unavailableSince = 0.0;
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.Choice) {
      if this.Today() + 1 > this.m_day || this.Hour() >= 19 || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 12.0 {
        this.Cancel();
      }
      return;
    }
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.Driving) {
      if this.Today() + 1 > this.m_day || this.Hour() >= 21 {
        this.Cancel();
        return;
      }
      let now = this.Now();
      let firstSample = !this.m_roadHasLastPos || this.m_roadTickAt <= 0.0;
      let dt = 0.0;
      if !firstSample { dt = ClampF(now - this.m_roadTickAt, 0.0, 2.0); }
      this.m_roadTickAt = now;
      let pos = player.GetWorldPosition();
      let stepDist = 0.0;
      if !firstSample { stepDist = Vector4.Distance(pos, this.m_roadLastPos); }
      this.m_roadLastPos = pos;
      this.m_roadHasLastPos = true;
      let pVeh = GetMountedVehicle(player);
      let aVeh = GetMountedVehicle(actor);
      if IsDefined(pVeh) && IsDefined(aVeh) && Equals(pVeh, aVeh) {
        if !this.m_roadDrivingStarted {
          this.m_roadDrivingStarted = true;
          this.m_roadStartPos = pos;
        }
        let speed = AbsF(pVeh.GetCurrentSpeed());
        let moving = !firstSample && speed >= 1.0 && stepDist >= dt * 0.75 && stepDist <= MaxF(speed, 1.0) * dt * 2.0 + 5.0;
        if moving {
          this.m_roadMountSeconds += dt;
        }
        let fromStart = Vector4.Distance(pos, this.m_roadStartPos);
        if !this.m_roadMoved && moving && fromStart >= 30.0 && (fromStart >= 250.0 || this.m_roadMountSeconds >= 25.0) {
          this.m_roadMoved = true;
          this.Hint("Stop whenever you are ready to step out with Panam.");
        }
      }
      if this.m_roadMoved && !IsDefined(pVeh) && !IsDefined(aVeh) && this.Ready(player, actor) {
        this.m_phase = EnumInt(PHEMarriedRoadPhase.Finish);
        this.m_cursor = 0;
        this.Entry(n"married_road", "drive", gameJournalEntryState.Succeeded);
        this.Entry(n"married_road", "finish", gameJournalEntryState.Active);
      }
      return;
    }
    if this.m_talkActive || this.Now() < this.m_retryAt || !this.Ready(player, actor) { return; }
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.Opening) {
      let openCat = n"open_road_open";
      let openCnt = 2;
      if this.m_roadCallback && this.BeforeWeGoAudio(n"open_road_open_callback", 3) {
        openCat = n"open_road_open_callback";
        openCnt = 3;
      }
      if this.BeforeWeGoAudio(openCat, openCnt) { this.Talk(openCat, actor); }
      else { this.Cancel(); }
      return;
    }
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.OptIn) {
      if this.BeforeWeGoAudio(n"open_road_yes", 2) { this.Talk(n"open_road_yes", actor); }
      else { this.Cancel(); }
      return;
    }
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.Decline) {
      if this.BeforeWeGoAudio(n"open_road_no", 2) { this.Talk(n"open_road_no", actor); }
      else { this.Cancel(); }
      return;
    }
    if this.m_phase == EnumInt(PHEMarriedRoadPhase.Finish) {
      if this.BeforeWeGoAudio(n"open_road_finish", 1) { this.Talk(n"open_road_finish", actor); }
      else { this.Cancel(); }
    }
  }
  public func OnMorningAbandoned(day: Int32) -> Void {
    // Only an unheard PHE morning can abandon this matching home receipt.
    // A native hangout retains its independent observed wake acknowledgement.
    if !Equals(this.m_kind, n"home") || this.m_phase != 4 || day <= 0 || day != this.m_wakeDay
      || this.m_nativeMorningArmed { return; }
    this.Cancel();
  }
  // Read-only support diagnostics; no activity state or receipts are changed.
  public func DebugState() -> String {
    return "m_phase=" + IntToString(this.m_phase) + "|m_day=" + IntToString(this.m_day)
      + "|m_sequence=" + IntToString(this.m_sequence) + "|m_cursor=" + IntToString(this.m_cursor)
      + "|m_target=" + ToString(this.m_target) + "|m_talkActive=" + (this.m_talkActive ? "1" : "0")
      + "|m_wakeDay=" + IntToString(this.m_wakeDay) + "|m_nativeMorningArmed=" + (this.m_nativeMorningArmed ? "1" : "0")
      + "|m_actor=" + EntityID.ToDebugString(this.m_actor);
  }
  public func Status() -> String {
    if !this.Active() { return "No shared plan is waiting."; }
    if PHEOutings.IsDate(this.m_kind) { return PHEOutings.Title(this.m_kind) + ": " + (this.m_phase <= 41 ? "travel to your marker and talk together." : this.m_phase == 43 ? "talk with Panam before leaving." : Equals(this.m_kind, n"out_bar") ? "have a drink together here." : "share a kiss, hug or hold, and a quiet moment by the water."); }
    if Equals(this.m_kind, n"private") { return this.m_phase == 51 ? "Look at Panam and choose whether to stay together." : this.m_phase == 52 ? "A private moment together." : "Share a quiet conversation with Panam."; }
    if Equals(this.m_kind, n"home") { return this.m_phase < 3 ? "An evening at home is planned." : this.m_phase == 3 ? "Stay the night together using the apartment bed." : "Share the morning after waking up."; }
    if Equals(this.m_kind, n"raid") { return this.m_phase == 10 ? "Prepare with Panam for tonight's raid." : this.m_phase == 11 ? "Complete the marked raid together." : "Celebrate together at camp."; }
    if Equals(this.m_kind, n"date") { return this.RecoveryStatus(); }
    if Equals(this.m_kind, n"before_we_go") { return "Before We Go: spend the morning with Panam."; }
    if Equals(this.m_kind, n"married_road") { return "The Open Road: spend a drive together while the light is good."; }
    return "A conversation with Panam is waiting for a quiet moment.";
  }
  private func Clear() -> Void {
    if Equals(this.m_kind, n"before_we_go") {
      this.m_beforeWeGoWalkStarted = false;
      this.m_beforeWeGoWalkUntil = 0.0;
      this.m_beforeWeGoWalkRetryAt = 0.0;
      this.m_beforeWeGoWalkFailures = 0;
      this.m_beforeWeGoWalkProgressAt = 0.0;
      this.m_beforeWeGoBestDoorDistance = 0.0;
      this.m_beforeWeGoMeetUntil = 0.0;
      this.m_beforeWeGoWalkPaused = false;
      this.m_beforeWeGoAtCamp = false;
      this.m_beforeWeGoMarriedVariant = false;
      this.m_variant = 0;
      PHEStandaloneCompanion.Get(this.GetGameInstance()).StopDoorLead(this.m_actor);
    }
    this.m_roadCallback = false;
    this.m_roadDrivingStarted = false;
    this.m_roadMoved = false;
    this.m_roadMountSeconds = 0.0;
    this.m_roadTickAt = 0.0;
    this.m_roadHasLastPos = false;
    this.ClearPin();
    this.ClearRetiredPracticeTargets();
    this.m_privateConsent = false;
    this.m_dateTickAt = 0.0;
    this.m_kind = n"";
    this.m_phase = 0;
    this.m_cursor = 0;
    this.m_talkActive = false;
    this.m_nativeMorningArmed = false;
    this.m_nativeBedArmed = false;
    this.m_dateDispatched = false;
    this.m_dateSeen = false;
    this.m_dateSettleUntil = 0.0;
    this.m_dateProviderRemoved = false;
    this.m_dateRecoveryMinute = 0;
    this.m_dateRecoveryClockMinute = 0;
    this.m_dateRecoveryFailed = false;
    this.m_raidCelebrationUntil = 0;
    this.m_raidCelebrationOfferedNight = 0;
    this.m_raidCelebrationSpeaker = new EntityID();
    if this.m_resumeHome {
      this.m_resumeHome = false;
      this.m_kind = n"home";
      this.m_phase = 3;
      this.m_actor = this.m_savedHomeActor;
      this.m_day = this.m_savedHomeDay;
      this.m_sequence += 1;
      this.m_startedAt = this.Now();
      this.m_unavailableSince = 0.0;
      this.Hint("Your evening at home continues. Use the real bed when you are ready to sleep.");
    }
  }
  public func Cancel() -> Void {
    if !this.Active() { return; }
    let unshownBeforeWeGo = Equals(this.m_kind, n"before_we_go") && this.m_phase < EnumInt(PHEBeforeWeGoPhase.Choice);
    let unshownRoad = Equals(this.m_kind, n"married_road") && this.m_phase < EnumInt(PHEMarriedRoadPhase.Choice);
    if !unshownBeforeWeGo && !unshownRoad {
      this.EndJournal(false);
    }
    if Equals(this.m_kind, n"before_we_go") && this.m_phase >= EnumInt(PHEBeforeWeGoPhase.Choice) {
      this.Entry(n"before_we_go", "offer", gameJournalEntryState.Inactive);
      this.Entry(n"before_we_go", "quiet", gameJournalEntryState.Inactive);
      this.Entry(n"before_we_go", "fallback", gameJournalEntryState.Inactive);
      this.Entry(n"before_we_go", "door", gameJournalEntryState.Inactive);
    }
    if Equals(this.m_kind, n"married_road") && this.m_phase >= EnumInt(PHEMarriedRoadPhase.Choice) {
      this.Entry(n"married_road", "offer", gameJournalEntryState.Inactive);
      this.Entry(n"married_road", "drive", gameJournalEntryState.Inactive);
      this.Entry(n"married_road", "finish", gameJournalEntryState.Inactive);
    }
    if Equals(this.m_kind, n"private") {
      PHEAffection.Get(this.GetGameInstance()).AbortPrivate(this.m_actor);
      PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), false);
    }
    if Equals(this.m_kind, n"date") && (this.m_dateBusy
      || (!this.m_dateKnown || this.Now() - this.m_dateStatusAt > 2.0)
        && (this.m_dateSeen || this.m_dateDispatched || this.m_phase == 22)) {
      this.m_phase = 22;
      this.Log("own date plan cancelled; retaining the actor reservation until the active provider releases.");
      return;
    }
    if Equals(this.m_kind, n"tower_catchup") { this.m_towerPending = false; }
    if Equals(this.m_kind, n"arrival") { this.Set(StringToName("phe_job_arrival_abandoned_" + ToString(this.m_target)), 1); }
    let token = this.m_sequence;
    let raidCelebration = Equals(this.m_kind, n"raid") && this.m_phase == 12;
    this.Clear();
    let partner = PHEPartner.Get(this.GetGameInstance());
    if raidCelebration { partner.CancelRaidCelebration(token); }
    partner.CancelActivityTalk(token);
    this.Log("shared plan cancelled; native jobs, beds and external activities left untouched.");
  }
  public func RecoverTravellingActor() -> Bool {
    if !this.CanRecoverTravellingActor() { return false; }
    this.EndJournal(false);
    this.Clear();
    this.Log("explicit player recovery released the project reservation after native checks; external date outcome and state untouched.");
    this.Hint("The shared-plan hold is released. The outside date's outcome is unconfirmed; its state was not changed.");
    return true;
  }
  private func DateStatusStale() -> Bool {
    return !this.m_dateKnown || this.Now() - this.m_dateStatusAt > 5.0;
  }
  public func CanRecoverTravellingActor() -> Bool {
    return this.ReservesNativeActor() && !this.m_dateProviderRemoved && this.DateStatusStale()
      && this.Now() >= this.m_dateSettleUntil
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).CanRecoverActivityReservation();
  }
  public func RecoveryStatus() -> String {
    if !this.ReservesNativeActor() { return "No outside-date reservation needs recovery."; }
    if this.m_dateProviderRemoved {
      return "The old date provider is gone. Finish any active scene or move away from another Panam so the booking can close.";
    }
    if this.Now() < this.m_dateSettleUntil { return "Checking whether your outside date can resume."; }
    if !this.DateStatusStale() {
      return this.m_dateBusy ? "The outside date still has control. Finish or leave it using that activity's own controls."
        : "Panam is arranging a date.";
    }
    if this.m_dateRecoveryFailed {
      return "The shared booking was abandoned, but the outside date may still be running. Its reservation remains until confirmed idle. After finishing that activity, use Resume travelling together in the Panam Happy Ending overlay for explicit recovery when native checks allow it.";
    }
    return "The outside-date status is unavailable. After ten game minutes the shared booking is abandoned, but its reservation remains until confirmed idle or explicit recovery. Finish the outside activity, then use Resume travelling together in the Panam Happy Ending overlay when native checks allow it.";
  }
  private func DateRecoveryDeadlineReached() -> Bool {
    let minute = this.Minute();
    if this.m_dateRecoveryMinute == 0 {
      this.m_dateRecoveryMinute = minute + 10;
      this.m_dateRecoveryClockMinute = minute;
    }
    // Saves preserve the remaining game-time allowance. A backwards clock
    // change rebases that remainder instead of granting another full window.
    if minute < this.m_dateRecoveryClockMinute {
      this.m_dateRecoveryMinute = minute + Clamp(this.m_dateRecoveryMinute - this.m_dateRecoveryClockMinute, 0, 10);
    }
    this.m_dateRecoveryClockMinute = minute;
    return minute >= this.m_dateRecoveryMinute;
  }
  private func RecoverStaleDate() -> Void {
    if this.Now() < this.m_dateSettleUntil { return; }
    this.m_dateAvailable = false;
    if !this.m_dateSeen && !this.m_dateDispatched && this.m_phase != 22 { this.Cancel(); return; }
    if !this.m_dateWarned {
      this.m_dateWarned = true;
      this.Log("date-provider heartbeat expired; external ownership is unknown, not idle.");
      this.Hint("The outside date stopped reporting its status and may still be running. Finish it first; Resume travelling together in the Panam Happy Ending overlay offers explicit recovery when native checks allow it.");
    }
    if !this.DateRecoveryDeadlineReached() { return; }
    if !this.m_dateRecoveryFailed {
      this.m_dateRecoveryFailed = true;
      this.m_phase = 22;
      this.EndJournal(false);
      this.Log("outside-date status remained unknown for ten game minutes; own booking abandoned without a completion reward.");
      this.Hint("The shared booking could not be verified. If Panam stays unavailable, finish any outside activity, move away from another Panam, then choose Resume travelling together in the Panam Happy Ending overlay.");
    }
    // Neither a deadline nor an empty nearby-actor query proves that a distant
    // provider is idle. A fresh idle heartbeat, confirmed provider removal or
    // explicit player recovery can clear this reservation; expiry never does.
  }
  public func OnTalkLine(token: Int32) -> Void {
    if this.Active() && token == this.m_sequence { this.m_cursor += 1; }
  }
  public func OnTalkStopped(token: Int32) -> Void {
    if !this.Active() || token != this.m_sequence { return; }
    this.m_talkActive = false;
    this.m_retryAt = this.Now() + 30.0;
    this.m_failures += 1;
    if this.m_failures >= 3 { this.Cancel(); }
  }
  public func OnTalkCompleted(token: Int32) -> Void {
    if !this.Active() || token != this.m_sequence { return; }
    this.m_talkActive = false;
    this.m_cursor = 0;
    if Equals(this.m_kind, n"married_road") {
      if this.m_phase == EnumInt(PHEMarriedRoadPhase.Opening) {
        this.m_phase = EnumInt(PHEMarriedRoadPhase.Choice);
        this.Set(n"phe_married_road_last_day", this.m_day);
        this.Open(n"married_road", "offer");
        return;
      }
      if this.m_phase == EnumInt(PHEMarriedRoadPhase.OptIn) {
        this.m_phase = EnumInt(PHEMarriedRoadPhase.Driving);
        this.m_roadStartPos = GetPlayer(this.GetGameInstance()).GetWorldPosition();
        this.m_roadLastPos = this.m_roadStartPos;
        this.m_roadHasLastPos = true;
        this.m_roadDrivingStarted = false;
        this.m_roadMoved = false;
        this.m_roadMountSeconds = 0.0;
        this.m_roadTickAt = 0.0;
        this.Entry(n"married_road", "offer", gameJournalEntryState.Succeeded);
        this.Entry(n"married_road", "drive", gameJournalEntryState.Active);
        this.Hint("Take a drive together before dark.");
        return;
      }
      if this.m_phase == EnumInt(PHEMarriedRoadPhase.Decline) {
        this.EndJournal(false);
        this.Clear();
        return;
      }
      if this.m_phase == EnumInt(PHEMarriedRoadPhase.Finish) {
        this.Entry(n"married_road", "finish", gameJournalEntryState.Succeeded);
        this.Set(n"phe_married_road_done", this.Fact(n"phe_married_road_done") + 1);
        this.EndJournal(true);
        this.Log("The Open Road finished cleanly.");
        this.Clear();
      }
      return;
    }
    if Equals(this.m_kind, n"before_we_go") {
      if this.m_phase == EnumInt(PHEBeforeWeGoPhase.Opening) {
        this.m_phase = EnumInt(PHEBeforeWeGoPhase.Choice);
        this.Open(n"before_we_go", "offer");
      } else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.Quiet) {
        this.m_phase = EnumInt(PHEBeforeWeGoPhase.Settle);
        this.m_beforeWeGoSettleUntil = this.Now() + 3.0;
      } else if this.BeforeWeGoFollowV(this.m_sequence) {
        this.FinishBeforeWeGo("fallback");
      } else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadIntro) {
        this.m_phase = EnumInt(PHEBeforeWeGoPhase.LeadWalk);
      } else if this.m_phase == EnumInt(PHEBeforeWeGoPhase.LeadArrival) {
        this.FinishBeforeWeGo("door");
      }
      return;
    }
    if PHEOutings.IsDate(this.m_kind) {
      if this.m_phase == 41 {
        this.m_phase = 42;
        this.m_dateTickAt = 0.0;
        this.Hint(Equals(this.m_kind, n"out_bar") ? "Have a drink from your inventory here. Alcohol is optional." : "Stay together by the coast and share a kiss, hug or hand-hold from her menu. You remain free to walk and look around.");
      } else if this.m_phase == 43 {
        this.Entry(this.m_kind, "finish", gameJournalEntryState.Succeeded);
        this.Set(n"phe_dates_together", this.Fact(n"phe_dates_together") + 1);
        PHERelationship.Get(this.GetGameInstance()).OnEveningTogether();
        PHEHomeLife.Get(this.GetGameInstance()).QueuePrivateInvite();
        this.EndJournal(true);
        this.Clear();
      }
      return;
    }
    if Equals(this.m_kind, n"private") {
      if this.m_phase == 50 {
        this.m_phase = 51;
        this.Entry(n"private", "arrive", gameJournalEntryState.Succeeded);
        this.Entry(n"private", "share", gameJournalEntryState.Active);
        this.Hint("Choose whether to stay together. Another time is always fine.");
      } else if this.m_phase == 53 && this.m_privateReturned {
        this.Entry(n"private", "finish", gameJournalEntryState.Succeeded);
        this.Set(n"phe_private_moments", this.Fact(n"phe_private_moments") + 1);
        PHERelationship.Get(this.GetGameInstance()).OnEveningTogether();
        PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), false);
        this.EndJournal(true);
        this.Clear();
      }
      return;
    }
    if Equals(this.m_kind, n"home") && this.m_phase == 2 {
      this.m_phase = 3;
      this.Set(n"phe_home_evening_day", this.m_day);
      this.Set(n"phe_home_evenings_together", this.Fact(n"phe_home_evenings_together") + 1);
      PHERelationship.Get(this.GetGameInstance()).OnEveningTogether();
      this.Entry(n"home", "evening", gameJournalEntryState.Succeeded);
      this.Entry(n"home", "sleep", gameJournalEntryState.Active);
      this.Hint("Stay the night if you want. Use the apartment's bed; ordinary menu Wait does not count as sleep together.");
    } else if Equals(this.m_kind, n"raid") && this.m_phase == 10 {
      let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
      // Accepting the prepared adventure replaces a previous Wait intent.
      // Native dialogue release has completed before this callback runs.
      if owner.UsesStandalone() && !owner.Call() { this.Cancel(); return; }
      this.m_phase = 11;
      this.Entry(n"raid", "prepare", gameJournalEntryState.Succeeded);
      this.Entry(n"raid", "job", gameJournalEntryState.Active);
      this.PinRaid();
    } else if Equals(this.m_kind, n"arrival") {
      this.Set(StringToName("phe_job_arrival_" + ToString(this.m_target)), 1);
      this.Clear();
    } else if Equals(this.m_kind, n"tower_catchup") {
      this.Set(n"phe_tower_catchup_done", 1);
      this.m_towerPending = false;
      this.Clear();
    }
  }
  private func Talk(category: CName, actor: ref<ScriptedPuppet>) -> Void {
    if this.m_talkActive || this.Now() < this.m_retryAt { return; }
    let partner = PHEPartner.Get(this.GetGameInstance());
    let cursor = partner.ActivityResumeCursor(category, this.m_cursor);
    if cursor < 0 {
      this.Log("the " + NameToString(category) + " dialogue cannot resume from its saved position; retrying without a completion reward.");
      if this.m_failures >= 2 { this.Hint("This plan ended because its remaining dialogue is unavailable. You can make a new plan with Panam."); }
      this.OnTalkStopped(this.m_sequence);
      return;
    }
    if partner.StartActivityTalk(this.m_kind, actor, category, this.m_sequence, cursor) {
      this.m_cursor = cursor;
      this.m_talkActive = true;
    }
  }
  public func TalkContext(token: Int32, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !this.Active() || token != this.m_sequence || !IsDefined(player) || !IsDefined(actor)
      || NotEquals(actor.GetEntityID(), this.m_actor) { return false; }
    if PHEOutings.IsDate(this.m_kind) || Equals(this.m_kind, n"private") { return this.OwnedVenue(player, actor); }
    if Equals(this.m_kind, n"home") { return PHEActivities.AtHome(player); }
    if Equals(this.m_kind, n"before_we_go") {
      let bwgValid = false;
      if this.m_variant == 1 { bwgValid = this.CampBeforeWeGoContext(player, actor, this.m_actor); }
      if this.m_variant != 1 { bwgValid = this.BeforeWeGoContext(player, actor, this.m_actor, this.BeforeWeGoDeparture()); }
      return this.BeforeWeGoEnabled() && this.BeforeWeGoWindowOpen() && bwgValid;
    }
    if Equals(this.m_kind, n"married_road") {
      return PHEPartner.IsMarried(this.GetGameInstance()) && !PHERelationship.Get(this.GetGameInstance()).IsCold()
        && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 12.0;
    }
    if Equals(this.m_kind, n"arrival") { return this.ArrivalActive(this.m_target) && Vector4.Distance(player.GetWorldPosition(), this.m_position) <= 80.0; }
    return true;
  }
  private func ArrivalActive(hash: Uint32) -> Bool {
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    let entry = journal.GetEntry(hash);
    if !IsDefined(entry) || NotEquals(journal.GetEntryState(entry), gameJournalEntryState.Active) { return false; }
    if IsDefined(entry as JournalPointOfInterestMappin) {
      let phase: Uint16;
      let variant: Uint16;
      let active: Bool;
      return GameInstance.GetMappinSystem(this.GetGameInstance()).GetPointOfInterestMappinSavedState(hash, phase, variant, active)
        && active && Cast<Int32>(phase) != EnumInt(gamedataMappinPhase.CompletedPhase);
    }
    return true;
  }
  public func ObserveArrival(hash: Uint32, actor: EntityID, position: Vector4) -> Void {
    if this.m_arrival != 0u && !this.ArrivalActive(this.m_arrival) { this.m_arrival = 0u; }
    if !PHEConfig.Get(this.GetGameInstance()).questCommentary || this.Active() || this.m_arrival != 0u
      || this.Fact(StringToName("phe_job_arrival_abandoned_" + ToString(hash))) > 0
      || this.Fact(StringToName("phe_job_arrival_" + ToString(hash))) > 0 { return; }
    this.m_arrival = hash;
    this.m_arrivalActor = actor;
    this.m_arrivalPosition = position;
    this.m_arrivalAt = this.Now();
  }
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) { return; }
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 { return; }
    if !this.m_retiredTargetsCleaned { this.ClearRetiredPracticeTargets(); }
    if Equals(this.m_kind, n"out_range") {
      if GameInstance.GetDynamicEntitySystem().IsReady() { this.RetirePracticePlan(); }
      return;
    }
    let towerDone = this.Fact(n"phe_tower_reunion_scene_done") > 0;
    if !this.m_towerInitialized { this.m_towerInitialized = true; this.m_towerWasDone = towerDone; }
    if towerDone && !this.m_towerWasDone && this.Fact(n"phe_tower_catchup_done") == 0 { this.m_towerPending = true; }
    this.m_towerWasDone = towerDone;
    if this.m_dateProviderRemoved && this.ReservesNativeActor() { this.ReleaseRemovedDate(); return; }
    let config = PHEConfig.Get(this.GetGameInstance());
    let state: String;
    let actor = PHEDeps.FindPanam(state);
    if this.Active() && (!PHEPartner.IsPartner(this.GetGameInstance())
      || !Equals(this.m_kind, n"date") && NotEquals(this.m_packState, config.packLines)
      || Equals(this.m_kind, n"home") && !config.homeEvenings || Equals(this.m_kind, n"raid") && !config.sharedRaids
      || Equals(this.m_kind, n"raid") && !config.partnerEvenings
      || Equals(this.m_kind, n"date") && !config.sharedDates && this.m_phase != 22
      || Equals(this.m_kind, n"arrival") && !config.questCommentary) { this.Cancel(); return; }
    if !this.Active() {
      if this.m_arrival != 0u && (!this.ArrivalActive(this.m_arrival) || this.Now() - this.m_arrivalAt > 120.0
        || Vector4.Distance(player.GetWorldPosition(), this.m_arrivalPosition) > 120.0) { this.m_arrival = 0u; }
      if this.m_towerPending && config.packLines && this.Ready(player, actor)
        && !PHEPartner.Get(this.GetGameInstance()).IsTalking()
        && !PHEPartner.Get(this.GetGameInstance()).WaitingForChoice()
        && GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8) {
        this.Begin(n"tower_catchup", 30, actor);
      } else if this.m_arrival != 0u && IsDefined(actor) && Equals(actor.GetEntityID(), this.m_arrivalActor)
        && this.Ready(player, actor) && !PHEPartner.Get(this.GetGameInstance()).IsTalking()
        && !PHEPartner.Get(this.GetGameInstance()).WaitingForChoice() {
        this.Begin(n"arrival", 31, actor);
        this.m_target = this.m_arrival;
        this.m_position = this.m_arrivalPosition;
        this.m_arrival = 0u;
      } else if !this.StartBeforeWeGo(player, actor) && !this.StartMarriedRoadIfReady(player, actor) { return; }
    }
    if Equals(this.m_kind, n"before_we_go") {
      this.TickBeforeWeGo(player, actor);
      return;
    }
    if Equals(this.m_kind, n"married_road") {
      this.TickMarriedRoad(player, actor);
      return;
    }
    if Equals(this.m_kind, n"date") {
      if this.DateStatusStale() { this.RecoverStaleDate(); return; }
      if !this.m_dateBusy && !this.m_dateSeen && this.Now() - this.m_startedAt > 60.0 { this.Cancel(); }
      return;
    }
    let original = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_actor) as ScriptedPuppet;
    let entities = GameInstance.GetDynamicEntitySystem();
    let raidCelebration = Equals(this.m_kind, n"raid") && this.m_phase == 12;
    // The exact raid actor is required until the job is earned. After that
    // the celebration can wait for the provider to restore its companion.
    if !raidCelebration && (IsDefined(original) && original.IsDead()
      || this.Now() - this.m_startedAt > 8.0 && entities.IsReady()
        && !entities.IsManaged(this.m_actor) && !IsDefined(original)) {
      this.Cancel();
      return;
    }
    if PHEOutings.IsDate(this.m_kind) || Equals(this.m_kind, n"private") {
      this.TickOwnedPlan(player, actor);
      return;
    }
    if Equals(this.m_kind, n"home") {
      // Let a queued partner conversation settle before expiring the wake
      // receipt. Only its matching morning callback can finish the objective.
      let settlingMorning = this.m_phase == 4 && PHEPartner.Get(this.GetGameInstance()).IsTalking();
      if this.m_phase == 3 && (this.Today() > this.m_day || this.Today() == this.m_day && this.Hour() >= 12) { this.Cancel(); return; }
      if this.m_phase == 1 && this.NightDay() > this.m_day { this.Cancel(); return; }
      if !settlingMorning && (this.Today() + 1 > this.m_day + 1
        || this.m_phase == 4 && (this.Today() + 1 > this.m_wakeDay || this.Hour() >= 12)) { this.Cancel(); return; }
      if this.m_phase == 4 && this.m_nativeMorningArmed && this.Fact(n"mq055_sleeping_done") > 0
        && this.Today() + 1 == this.m_wakeDay && this.Hour() >= 5 && this.Hour() < 12 && PHEActivities.AtHome(player) {
        let sleeper = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_sleepActor) as ScriptedPuppet;
        if this.Fact(n"mq055_02_megabuilding_panam_active") > 0 && IsDefined(sleeper) && !sleeper.IsDead()
          && Vector4.Distance(player.GetWorldPosition(), sleeper.GetWorldPosition()) <= 12.0 {
          this.Log("the observed native home sleep reached its wake animation; the home objective acknowledges waking together, not an unheard conversation.");
          this.OnMorningCompleted(this.m_wakeDay);
          return;
        }
      }
      if this.m_phase == 1 && this.NightDay() == this.m_day && (this.Hour() >= 19 || this.Hour() < 4)
        && PHEActivities.AtHome(player) && this.Ready(player, actor) && Equals(actor.GetEntityID(), this.m_actor) {
        this.Talk(n"home_evening", actor);
        if this.m_talkActive { this.m_phase = 2; }
      }
      if this.m_phase == 2 && this.m_cursor == 0 && !this.m_talkActive && this.NightDay() > this.m_day { this.Cancel(); return; }
      if this.m_phase == 2 && PHEActivities.AtHome(player) && this.Ready(player, actor) && Equals(actor.GetEntityID(), this.m_actor) { this.Talk(n"home_evening", actor); }
      return;
    }
    if Equals(this.m_kind, n"raid") {
      // The night window gates a new preparation, not an accepted exchange.
      // A saved cursor resumes only its unheard lines after interruption/load.
      if this.m_phase == 10 && this.NightDay() > this.m_day && this.m_cursor == 0 && !this.m_talkActive { this.Cancel(); return; }
      if this.m_phase == 10 && (this.Hour() >= 19 || this.Hour() < 4 || this.m_cursor > 0) && this.Ready(player, actor)
        && Equals(actor.GetEntityID(), this.m_actor) { this.Talk(n"raid_prepare", actor); }
      if this.m_phase == 11 { this.PinRaid(); }
      if this.m_phase == 12 { this.TickRaidCelebration(); }
      return;
    }
    if Equals(this.m_kind, n"arrival") && (!this.ArrivalActive(this.m_target)
      || Vector4.Distance(player.GetWorldPosition(), this.m_position) > 120.0 || this.Now() - this.m_startedAt > 180.0) { this.Cancel(); return; }
    if !IsDefined(actor) || NotEquals(actor.GetEntityID(), this.m_actor) {
      if this.m_unavailableSince <= 0.0 { this.m_unavailableSince = this.Now(); }
      if this.Now() - this.m_unavailableSince > 120.0 { this.Cancel(); }
      return;
    }
    this.m_unavailableSince = 0.0;
    if this.Ready(player, actor) && Equals(actor.GetEntityID(), this.m_actor) {
      this.Talk(Equals(this.m_kind, n"tower_catchup") ? n"tower_catchup" : n"quest_arrival", actor);
    }
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_retiredTargetsCleaned = false;
    this.m_talkActive = false;
    this.m_raidCelebrationSpeaker = new EntityID();
    this.m_privateConsent = false;
    this.m_dateTickAt = 0.0;
    this.m_roadTickAt = 0.0;
    this.m_roadHasLastPos = false;
    this.m_beforeWeGoSettleUntil = 0.0;
    this.m_beforeWeGoWalkUntil = 0.0;
    this.m_beforeWeGoWalkRetryAt = 0.0;
    this.m_beforeWeGoWalkFailures = 0;
    this.m_beforeWeGoWalkProgressAt = 0.0;
    this.m_beforeWeGoBestDoorDistance = 0.0;
    this.m_beforeWeGoMeetUntil = 0.0;
    this.m_beforeWeGoWalkPaused = false;
    this.m_unavailableSince = 0.0;
    // Restored consent cannot start another private scene. A genuinely completed
    // return may resume its closing exchange; an interrupted moment asks again.
    if Equals(this.m_kind, n"private") && this.m_phase == 52 {
      this.m_phase = 51;
      PHEFacts.SetIntimacyOptIn(this.GetGameInstance(), false);
    }
    this.m_retryAt = 0.0;
    this.m_failures = 0;
    this.m_startedAt = this.Now();
    this.m_dateAvailable = false;
    this.m_dateKnown = false;
    this.m_dateBusy = false;
    this.m_dateSettleUntil = this.m_startedAt + 5.0;
    this.m_dateProviderRemoved = false;
    this.m_pin = new NewMappinID(0ul);
    this.m_arrival = 0u;
    if Equals(this.m_kind, n"date") { this.m_dateDispatched = this.m_phase == 21; }
  }
  private func OnDetach() -> Void { this.ClearPin(); this.ClearRetiredPracticeTargets(); }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    this.ClearPin();
    this.ClearRetiredPracticeTargets();
    this.m_privateConsent = false;
    this.m_talkActive = false;
    this.m_arrival = 0u;
    this.m_dateAvailable = false;
    this.m_dateKnown = false;
    this.m_dateProviderRemoved = false;
  }
}
