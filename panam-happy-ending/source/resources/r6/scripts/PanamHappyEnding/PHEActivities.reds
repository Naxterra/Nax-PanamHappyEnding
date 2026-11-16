module PanamHappyEnding

// Player-chosen shared plans. Only project journal entries and receipts change;
// native jobs, beds and date actors retain their original owners.
public class PHERaidTarget extends IScriptable {
  public let hash: Uint32;
  public let variant: Int32;
  public let position: Vector4;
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

  public static func Get(game: GameInstance) -> ref<PHEActivities> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEActivities") as PHEActivities;
  }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  private func Fact(name: CName) -> Int32 { return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name); }
  private func Set(name: CName, value: Int32) -> Void { GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value); }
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
    if Equals(kind, n"home") {
      this.Entry(kind, "evening", gameJournalEntryState.Inactive);
      this.Entry(kind, "sleep", gameJournalEntryState.Inactive);
      this.Entry(kind, "morning", gameJournalEntryState.Inactive);
    } else if Equals(kind, n"raid") {
      this.Entry(kind, "prepare", gameJournalEntryState.Inactive);
      this.Entry(kind, "job", gameJournalEntryState.Inactive);
      this.Entry(kind, "celebrate", gameJournalEntryState.Inactive);
    }
    journal.ChangeEntryState(this.Path(kind), "gameJournalQuest", gameJournalEntryState.Active, JournalNotifyOption.Notify);
    journal.ChangeEntryState(this.Path(kind) + "/together", "gameJournalQuestPhase", gameJournalEntryState.Active, JournalNotifyOption.DoNotNotify);
    this.Entry(kind, objective, gameJournalEntryState.Active);
  }
  private func EndJournal(success: Bool) -> Void {
    if !Equals(this.m_kind, n"home") && !Equals(this.m_kind, n"raid") && !Equals(this.m_kind, n"date") { return; }
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(this.Path(this.m_kind), "gameJournalQuest",
      success ? gameJournalEntryState.Succeeded : gameJournalEntryState.Inactive, JournalNotifyOption.Notify);
  }
  public static func AtHome(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) { return false; }
    let prevention = player.GetPreventionSystem();
    let district: ref<District> = IsDefined(prevention) ? prevention.GetCurrentDistrict() : null;
    return IsDefined(district) && Equals(district.GetDistrictRecord().Type(), gamedataDistrict.LittleChina_VApartment);
  }
  private func Ready(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    return PHEPartner.IsPartner(this.GetGameInstance()) && IsDefined(player) && IsDefined(actor)
      && !PHERelationship.Get(this.GetGameInstance()).IsCold() && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor)
      && PHEVoice.AmbientStill(player, actor) && PHEVoice.AvailablePanam(this.GetGameInstance(), actor)
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 6.0
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0
      && (!PHEConfig.Get(this.GetGameInstance()).partnerPresentation || PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(actor));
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
  public func CanDate() -> Bool {
    return !this.Active() && this.m_dateAvailable && this.Now() - this.m_dateStatusAt <= 2.0
      && !this.m_dateBusy && PHEConfig.Get(this.GetGameInstance()).sharedDates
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
    this.Open(n"date", "arrange");
    this.Hint("Panam is arranging a date. Look away briefly so her travelling actor can yield to the activity.");
    return true;
  }
  public func DateReady() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    return Equals(this.m_kind, n"date") && this.m_phase == 20 && !this.m_dateDispatched && this.m_dateAvailable && !this.m_dateBusy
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
  public func UpdateDateProvider(available: Bool, busy: Bool) -> Void {
    this.m_dateStatusAt = this.Now();
    this.m_dateKnown = true;
    this.m_dateWarned = false;
    this.m_dateAvailable = available;
    this.m_dateBusy = busy;
    if !Equals(this.m_kind, n"date") || !this.Active() { return; }
    if busy && !this.m_dateDispatched {
      this.m_dateSeen = true;
      this.m_phase = 22;
      this.EndJournal(false);
      return;
    }
    if busy && this.m_dateDispatched {
      if !this.m_dateSeen && this.m_phase != 22 {
        this.m_dateSeen = true;
        this.Entry(n"date", "arrange", gameJournalEntryState.Succeeded);
        // Booking is confirmed. Provider idle is not a date-success receipt.
        this.EndJournal(true);
        this.Log("supported date provider accepted the booking; no completion reward granted.");
      }
    } else if !busy && (this.m_dateSeen || this.m_phase == 22) {
      this.Log("the supported date activity ended; releasing only the travelling-actor reservation.");
      this.Clear();
    }
  }
  public func DateFailed() -> Void {
    if Equals(this.m_kind, n"date") && !this.m_dateBusy && !this.m_dateSeen { this.Cancel(); }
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
    data.debugCaption = "Raid with Panam";
    this.m_pin = GameInstance.GetMappinSystem(this.GetGameInstance()).RegisterMappin(data, this.m_position);
  }
  public func OnSharedJob(hash: Uint32, actor: EntityID) -> Void {
    if !Equals(this.m_kind, n"raid") || this.m_phase != 11 || hash != this.m_target || NotEquals(actor, this.m_actor) { return; }
    this.m_phase = 12;
    this.ClearPin();
    this.Entry(n"raid", "job", gameJournalEntryState.Succeeded);
    this.Entry(n"raid", "celebrate", gameJournalEntryState.Active);
    PHEPartner.Get(this.GetGameInstance()).InviteAfterRaid();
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
  public func OnCampEveningCompleted() -> Void {
    if !Equals(this.m_kind, n"raid") || this.m_phase != 12 { return; }
    this.Entry(n"raid", "celebrate", gameJournalEntryState.Succeeded);
    this.Set(n"phe_raids_together", this.Fact(n"phe_raids_together") + 1);
    this.EndJournal(true);
    this.Clear();
  }
  public func ObserveBedStart(player: ref<PlayerPuppet>) -> Void {
    this.m_nativeBedArmed = Equals(this.m_kind, n"home") && this.m_phase == 3 && PHEActivities.AtHome(player)
      && this.Fact(n"mq055_02_megabuilding_panam_active") > 0 && this.Fact(n"mq055_sleeping_done") == 0;
  }
  public func OnBedSleep(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, wakeMinute: Int32) -> Void {
    if !Equals(this.m_kind, n"home") || this.m_phase != 3 || !PHEActivities.AtHome(player) { return; }
    this.m_sleepActor = actor.GetEntityID();
    this.m_wakeDay = wakeMinute / 1440 + 1;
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
  public func Status() -> String {
    if !this.Active() { return "No shared plan is waiting."; }
    if Equals(this.m_kind, n"home") { return this.m_phase < 3 ? "An evening at home is planned." : this.m_phase == 3 ? "Stay the night together using the apartment bed." : "Share the morning after waking up."; }
    if Equals(this.m_kind, n"raid") { return this.m_phase == 10 ? "Prepare with Panam for tonight's raid." : this.m_phase == 11 ? "Complete the marked raid together." : "Celebrate together at camp."; }
    if Equals(this.m_kind, n"date") { return this.m_dateSeen ? "Your arranged date has control until its activity ends." : "Panam is arranging a date."; }
    return "A conversation with Panam is waiting for a quiet moment.";
  }
  private func Clear() -> Void {
    this.ClearPin();
    this.m_kind = n"";
    this.m_phase = 0;
    this.m_cursor = 0;
    this.m_talkActive = false;
    this.m_nativeMorningArmed = false;
    this.m_nativeBedArmed = false;
    this.m_dateDispatched = false;
    this.m_dateSeen = false;
  }
  public func Cancel() -> Void {
    if !this.Active() { return; }
    this.EndJournal(false);
    if Equals(this.m_kind, n"date") && (this.m_dateBusy
      || (!this.m_dateKnown || this.Now() - this.m_dateStatusAt > 2.0) && (this.m_dateSeen || this.m_dateDispatched)) {
      this.m_phase = 22;
      this.Log("own date plan cancelled; retaining the actor reservation until the active provider releases.");
      return;
    }
    if Equals(this.m_kind, n"tower_catchup") { this.m_towerPending = false; }
    if Equals(this.m_kind, n"arrival") { this.Set(StringToName("phe_job_arrival_abandoned_" + ToString(this.m_target)), 1); }
    let token = this.m_sequence;
    this.Clear();
    PHEPartner.Get(this.GetGameInstance()).CancelActivityTalk(token);
    this.Log("shared plan cancelled; native jobs, beds and external activities left untouched.");
  }
  public func RecoverTravellingActor() -> Bool {
    if !this.CanRecoverTravellingActor() { return false; }
    this.EndJournal(false);
    this.Clear();
    this.Log("explicit recovery released the project reservation after native free-gameplay and actor checks; external date untouched.");
    return true;
  }
  public func CanRecoverTravellingActor() -> Bool {
    return Equals(this.m_kind, n"date") && this.Now() - this.m_dateStatusAt > 5.0
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).CanRecoverActivityReservation();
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
    this.m_talkActive = PHEPartner.Get(this.GetGameInstance()).StartActivityTalk(this.m_kind, actor, category, this.m_sequence, this.m_cursor);
  }
  public func TalkContext(token: Int32, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !this.Active() || token != this.m_sequence || !IsDefined(player) || !IsDefined(actor)
      || NotEquals(actor.GetEntityID(), this.m_actor) { return false; }
    if Equals(this.m_kind, n"home") { return PHEActivities.AtHome(player); }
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
    let towerDone = this.Fact(n"phe_tower_reunion_scene_done") > 0;
    if !this.m_towerInitialized { this.m_towerInitialized = true; this.m_towerWasDone = towerDone; }
    if towerDone && !this.m_towerWasDone && this.Fact(n"phe_tower_catchup_done") == 0 { this.m_towerPending = true; }
    this.m_towerWasDone = towerDone;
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
        && GameInstance.GetCameraSystem(this.GetGameInstance()).IsInCameraFrustum(actor, 2.0, 0.8) {
        this.Begin(n"tower_catchup", 30, actor);
      } else if this.m_arrival != 0u && IsDefined(actor) && Equals(actor.GetEntityID(), this.m_arrivalActor)
        && this.Ready(player, actor) && !PHEPartner.Get(this.GetGameInstance()).IsTalking() {
        this.Begin(n"arrival", 31, actor);
        this.m_target = this.m_arrival;
        this.m_position = this.m_arrivalPosition;
        this.m_arrival = 0u;
      } else { return; }
    }
    if Equals(this.m_kind, n"date") {
      if !this.m_dateKnown || this.Now() - this.m_dateStatusAt > 5.0 {
        this.m_dateAvailable = false;
        if !this.m_dateSeen && !this.m_dateDispatched { this.Cancel(); return; }
        if !this.m_dateWarned {
          this.m_dateWarned = true;
          this.Log("date-provider heartbeat expired; retaining the actor reservation until fresh idle status or explicit native-safe recovery.");
        }
        return;
      }
      if !this.m_dateBusy && !this.m_dateSeen && this.Now() - this.m_startedAt > 60.0 { this.Cancel(); }
      return;
    }
    let original = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_actor) as ScriptedPuppet;
    let entities = GameInstance.GetDynamicEntitySystem();
    if IsDefined(original) && original.IsDead()
      || this.Now() - this.m_startedAt > 8.0 && entities.IsReady() && !entities.IsManaged(this.m_actor) && !IsDefined(original) {
      this.Cancel(); return;
    }
    if Equals(this.m_kind, n"home") {
      if this.m_phase == 3 && (this.Today() > this.m_day || this.Today() == this.m_day && this.Hour() >= 12) { this.Cancel(); return; }
      if this.m_phase == 1 && this.NightDay() > this.m_day { this.Cancel(); return; }
      if this.Today() + 1 > this.m_day + 1 || this.m_phase == 4 && (this.Today() + 1 > this.m_wakeDay || this.Hour() >= 12) { this.Cancel(); return; }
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
      if this.m_phase == 10 && this.NightDay() > this.m_day { this.Cancel(); return; }
      if this.m_phase == 10 && (this.Hour() >= 19 || this.Hour() < 4) && this.Ready(player, actor)
        && Equals(actor.GetEntityID(), this.m_actor) { this.Talk(n"raid_prepare", actor); }
      if this.m_phase == 11 { this.PinRaid(); }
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
    this.m_talkActive = false;
    this.m_retryAt = 0.0;
    this.m_failures = 0;
    this.m_startedAt = this.Now();
    this.m_dateAvailable = false;
    this.m_dateKnown = false;
    this.m_dateBusy = false;
    this.m_pin = new NewMappinID(0ul);
    this.m_arrival = 0u;
    if Equals(this.m_kind, n"date") { this.m_dateDispatched = this.m_phase == 21; }
  }
  private func OnDetach() -> Void { this.ClearPin(); }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    this.ClearPin();
    this.m_talkActive = false;
    this.m_arrival = 0u;
    this.m_dateAvailable = false;
    this.m_dateKnown = false;
  }
}
