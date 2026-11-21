module PanamHappyEnding

// A witnessed job belongs to the exact companion who completed it. Requests
// and weak references are transient and are discarded when a save is restored.
public class PHESharedJobReaction extends IScriptable {
  public let speaker: wref<ScriptedPuppet>;
  public let actor: EntityID;
  public let category: CName;
  public let until: Float;
  public let retryAt: Float;
  public let request: Int32;
}

// Panam as V's partner from the night in the Basilisk on. The base game fact sq027_panam_lover
// marks that night; it is only ever read here. The married state of the epilogue (phe_married)
// deepens what she says. This system covers the time V and Panam spend apart and together at the
// camp:
// - Texts when apart: while she has not been with V for a while, she sends the next text of her
//   own conversation, at most one per game day between 09:00 and 22:00. The conversation is one
//   ordered thread, so the phone always shows it in the order it was sent.
// - Evenings together: some of her texts invite V to the camp. That evening (19:00 to 04:00) V
//   finds her at the camp, and once they stand together for five seconds she says a few of her
//   own lines. The journal tracks the invitation as "Evenings with Panam".
// - Nights together: when V sleeps in a bed (the game's time-skip menu opened from a bed, not the
//   menu's "Wait") with Panam within 12 m, they slept together. When V wakes up in the morning, she
//   starts one of the morning conversations wherever they are, in V's apartment as in her tent.
// Her field talk (driving, morning, night, quiet moments, worry, reunions) lives in PHECompanion.
public class PHEPartner extends ScriptableSystem {
  private let m_apartSince: Float;
  private let m_wasWithV: Bool;
  private let m_closeTicks: Int32;
  private let m_talk: array<String>;
  private let m_talkKind: CName;
  private let m_roadside: ref<PHERoadsideRide>;
  private let m_roadsideUntil: Float;
  private let m_roadsideNight: Int32;
  private let m_roadsideChoices: Bool;
  private let m_roadsideChoiceSeconds: Float;
  private let m_roadsideChoiceSample: Float;
  private let m_roadsideChoiceVisible: Bool;
  private let m_roadsideChoiceSeen: Bool;
  private let m_roadsideQuietUntil: Float;
  private let m_roadsideHoldQueued: Bool;
  private let m_roadsideHolding: Bool;
  private let m_roadsideReturned: Bool;
  private let m_reportedRoadsideAssets: Bool;
  private persistent let m_lastRoadsideNight: Int32;
  private let m_talkSpeaker: wref<ScriptedPuppet>;
  private let m_talkActor: EntityID;
  private let m_talkFulfillsCampMorning: Bool;
  private let m_talkDay: Int32;
  private let m_talkCampTopic: CName;
  private let m_talkCampNight: Int32;
  private persistent let m_lastCasualChatNight: Int32;
  private persistent let m_starsHeardNight: Int32;
  private persistent let m_trainsHeardNight: Int32;
  private persistent let m_jobTalkSequence: Int32;
  private persistent let m_jobTalkActor: EntityID;
  private persistent let m_jobTalkMinute: Int32;
  private persistent let m_jobTalkContext: PHEJobTalkContext;
  private persistent let m_jobTalkPhase: Int32;
  private persistent let m_jobTalkCursor: Int32;
  private persistent let m_jobTalkFailures: Int32;
  private let m_playingJobScene: Int32;
  private let m_jobTalkRetryAt: Float;
  private persistent let m_lastDiscussedJob: Int32;
  private persistent let m_lastJobTopic: CName;
  private persistent let m_lastJobTopicMinute: Int32;
  private let m_talkingAboutJob: Int32;
  private let m_talkJobTopic: CName;
  private let m_talkRaidToken: Int32;
  private let m_talkAwaySince: Float;
  private let m_lineStarted: Bool;
  private let m_lineRequest: Int32;
  private let m_preTalkTurnActor: EntityID;
  private let m_preTalkTurnUntil: Float;
  private let m_activityToken: Int32;
  private let m_lastHint: Float;
  private let m_jobReaction: ref<PHESharedJobReaction>;
  private let m_celebrateReaction: ref<PHESharedJobReaction>;
  private let m_celebrateAt: Float;
  private let m_celebrateInvited: Bool;
  private let m_wakeTogether: Bool;
  private let m_wakeSpeaker: wref<ScriptedPuppet>;
  private persistent let m_pendingWake: Bool;
  private persistent let m_pendingWakeActor: EntityID;
  private persistent let m_pendingWakeMinute: Int32;
  private persistent let m_pendingWakeNeedsFloorCredit: Bool;
  private persistent let m_eveningInvitePromised: Bool;
  private persistent let m_owePhase: Int32;
  private persistent let m_oweActor: EntityID;
  private persistent let m_oweReadyDay: Int32;
  private persistent let m_oweDeadlineDay: Int32;
  private persistent let m_oweDeferredNight: Int32;
  private persistent let m_oweOpenNight: Int32;
  private let m_oweChoiceUntil: Float;
  private let m_oweMissingActorSince: Float;
  private let m_oweCloseJournalOnRestore: Bool;
  private let m_wakeUntil: Float;
  private let m_h10WakeLookTicks: Int32;
  private let m_h10WakeBlockedLogged: Bool;
  private let m_wakeAtMinute: Int32;
  private let m_affectionTalkUntil: Float;
  private let m_affectionTalkNextAt: Float;
  private let m_lastAffectionResponse: Int32;
  private let m_pendingAffectionResponse: Int32;
  private let m_eveningDrops: Int32;
  private persistent let m_eveningRaidToken: Int32;
  private let m_raidDwellActor: EntityID;
  private let m_eveningArrivalReadyAt: Float;
  private let m_eveningArrivalCheckAt: Float;
  private let m_eveningArrivalStatus: CName;
  private let m_campArrivalAppointment: Int32;
  private let m_campArrivalMorning: Bool;
  private let m_morningObjectiveDay: Int32;
  private persistent let m_morningDrops: Int32;
  private persistent let m_campMorningDay: Int32;
  private persistent let m_campMorningActor: EntityID;
  private persistent let m_campMorningPlan: array<CName>;
  private persistent let m_campMorningCursor: Int32;
  private persistent let m_campMorningPack: Bool;
  private persistent let m_campMorningProvider: Bool;

  public final static func Get(game: GameInstance) -> ref<PHEPartner> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEPartner") as PHEPartner;
  }

  public static func QuestPath() -> String { return "quests/main_quest/prologue/phe_evenings"; }
  public static func ObjectivePath() -> String { return "quests/main_quest/prologue/phe_evenings/together/evening_at_camp"; }
  public static func MorningObjectivePath() -> String { return "quests/main_quest/prologue/phe_evenings/together/morning_after"; }
  public static func MeetingPosition() -> Vector4 { return new Vector4(1762.9629, 2248.6345, 180.4496, 1.0); }
  public static func TextsPath() -> String { return "contacts/panam/phe_partner_texts"; }

  // Resolve the same explicit community entry used by the native wake-up
  // scene. Proximity and appearance never identify ownership of a quest actor.
  public static func NativeCampPanam(game: GameInstance) -> ref<ScriptedPuppet> {
    let names: array<CName>;
    ArrayPush(names, n"panam");
    let reference = CreateEntityReference("#panam", names);
    let ids: array<EntityID>;
    GetFixedEntityIdsFromEntityReference(reference, game, ids);
    if ArraySize(ids) != 1 { return null; }
    let actor = GameInstance.FindEntityByID(game, ids[0]) as ScriptedPuppet;
    if !IsDefined(actor) || !actor.IsAttached() || actor.GetRecordID() != t"Character.Panam" { return null; }
    return actor;
  }

  public static func NativeCampReunionReady(game: GameInstance) -> Bool {
    let actor = PHEPartner.NativeCampPanam(game);
    // The native scene acquires/releases its own camp entry and idle workspot.
    // No script stops a foreign workspot or replaces the resident's AI role.
    // A resident may remain in a nonterminating default-dialogue scene while
    // idle. Native spawn-set arbitration, not its broad scene flag, owns
    // this handoff; active dialogue still defers the requested reunion.
    return IsDefined(actor) && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor)
      && !NPCPuppet.IsInCombat(actor) && !IsDefined(GetMountedVehicle(actor))
      && !GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInDialogue(actor.GetEntityID());
  }

  // An older save may already be inside the reunion without the new return
  // receipt. This defers only our later companion return. It makes no claim
  // about whether the restored scene acquired a native or legacy scene actor.
  public static func PreservePendingTowerHandoff(game: GameInstance) -> Void {
    let q = GameInstance.GetQuestsSystem(game);
    if q.GetFact(n"phe_tower_reunion_started") > 0 && q.GetFact(n"phe_tower_reunion_arrived") > 0
      && q.GetFact(n"phe_tower_reunion_scene_done") == 0 && q.GetFact(n"phe_tower_native_actor_handoff") == 0 {
      q.SetFact(n"phe_tower_native_actor_handoff", 1);
      PHELog.Info(game, "quest", "preserved the pending reunion's companion-return deferral; its current native scene ownership is unchanged.");
    }
  }

  // Choosing the Tower follow-up retires appointments from the playable
  // checkpoint. The story must not later punish V for a meeting it prevented.
  public func PrepareTowerContinuation() -> Bool {
    if this.IsTalking() { return false; }
    if this.Fact(n"phe_evening_invite_day") > 0 {
      this.CloseInvitation(gameJournalEntryState.Inactive, "closed the pending camp invitation for the chosen Tower follow-up, without a missed-meeting penalty.");
    }
    let morning = this.Fact(n"phe_morning_after_day");
    if morning > 0 {
      this.CloseMorning(this.MorningCompleted(morning - 1) ? gameJournalEntryState.Succeeded : gameJournalEntryState.Inactive);
    }
    this.ClearWake();
    this.m_campArrivalAppointment = 0;
    this.m_campArrivalMorning = false;
    this.m_eveningArrivalReadyAt = 0.0;
    this.m_eveningArrivalCheckAt = 0.0;
    this.m_eveningArrivalStatus = n"";
    this.m_morningObjectiveDay = 0;
    this.m_closeTicks = 0;
    return true;
  }

  // Her texts in the order she sends them. An id containing "invite" also invites V to the camp
  // that evening. The ids match source\epilogue\epilogue.json (partner_conversation).
  public static func TextIds() -> array<String> {
    let ids: array<String>;
    ArrayPush(ids, "phe_partner_msg_01");
    ArrayPush(ids, "phe_partner_msg_02");
    ArrayPush(ids, "phe_partner_invite_03");
    ArrayPush(ids, "phe_partner_msg_04");
    ArrayPush(ids, "phe_partner_msg_05");
    ArrayPush(ids, "phe_partner_msg_06");
    ArrayPush(ids, "phe_partner_invite_07");
    ArrayPush(ids, "phe_partner_msg_08");
    ArrayPush(ids, "phe_partner_msg_09");
    ArrayPush(ids, "phe_partner_msg_10");
    ArrayPush(ids, "phe_partner_invite_11");
    ArrayPush(ids, "phe_partner_msg_12");
    ArrayPush(ids, "phe_partner_msg_13");
    ArrayPush(ids, "phe_partner_msg_14");
    ArrayPush(ids, "phe_partner_invite_15");
    ArrayPush(ids, "phe_partner_msg_16");
    ArrayPush(ids, "phe_partner_msg_17");
    ArrayPush(ids, "phe_partner_msg_18");
    ArrayPush(ids, "phe_partner_invite_19");
    ArrayPush(ids, "phe_partner_msg_20");
    ArrayPush(ids, "phe_partner_msg_21");
    ArrayPush(ids, "phe_partner_msg_22");
    ArrayPush(ids, "phe_partner_invite_23");
    ArrayPush(ids, "phe_partner_msg_24");
    return ids;
  }

  // The Tower's historical romance fact survives the coma. It is not permission
  // to summon a partner before the separate reconciliation and reunion finish.
  public static func AwaitingTowerReunion(game: GameInstance) -> Bool {
    let quests = GameInstance.GetQuestsSystem(game);
    return (quests.GetFact(n"q307_done") > 0 || quests.GetFact(n"phe_tower_continue") > 0)
      && quests.GetFact(n"phe_tower_reunion_scene_done") == 0
      && quests.GetFact(n"phe_married") == 0;
  }

  public static func IsPartner(game: GameInstance) -> Bool {
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    return !PHEPartner.AwaitingTowerReunion(game)
      && (quests.GetFact(n"sq027_panam_lover") > 0 || quests.GetFact(n"phe_married") > 0);
  }

  public static func IsMarried(game: GameInstance) -> Bool {
    return GameInstance.GetQuestsSystem(game).GetFact(n"phe_married") > 0;
  }

  // ---------------------------------------------------------------- helpers

  private func Fact(name: CName) -> Int32 {
    return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name);
  }

  private func SetFactValue(name: CName, value: Int32) -> Void {
    GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value);
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Today() -> Int32 {
    return GameTime.Days(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  // Minutes since the start of the game clock.
  private func GameMinute() -> Int32 {
    let time: GameTime = GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime();
    return GameTime.Days(time) * 1440 + GameTime.Hours(time) * 60 + GameTime.Minutes(time);
  }

  private func Hour() -> Int32 {
    return GameTime.Hours(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "partner", text);
  }

  private func SetEntry(path: String, className: String, state: gameJournalEntryState) -> Void {
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(path, className, state, JournalNotifyOption.Notify);
  }

  // ---------------------------------------------------------------- jobs together

  private func OnAttach() -> Void {
    this.m_lastAffectionResponse = -1;
    this.m_pendingAffectionResponse = -1;
    this.m_affectionTalkNextAt = 0.0;
    GameInstance.GetJournalManager(this.GetGameInstance()).RegisterScriptCallback(this, n"OnJournalStateChanged", gameJournalListenerType.State);
  }

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) {
      this.m_lastAffectionResponse = -1;
      this.m_pendingAffectionResponse = -1;
      this.m_affectionTalkNextAt = 0.0;
      this.m_affectionTalkUntil = 0.0;
    }
  }

  private func OnDetach() -> Void {
    GameInstance.GetJournalManager(this.GetGameInstance()).UnregisterScriptCallback(this, n"OnJournalStateChanged");
  }

  // A supported job needs observed shared participation before success. Her
  // line waits up to two minutes for a fixer call or another conversation. Every third job
  // together she also suggests celebrating, and invites V to the camp tonight if no invitation is
  // open. The mod's own quests do not count.
  protected cb func OnJournalStateChanged(hash: Uint32, className: CName, notifyOption: JournalNotifyOption, changeType: JournalChangeType) -> Bool {
    let game: GameInstance = this.GetGameInstance();
    if NotEquals(className, n"gameJournalQuest") || !PHEPartner.IsPartner(game) || !PHEConfig.Get(game).partnerJobs {
      return false;
    }
    let journal: ref<JournalManager> = GameInstance.GetJournalManager(game);
    let quest: ref<JournalQuest> = journal.GetEntry(hash) as JournalQuest;
    if !IsDefined(quest) || NotEquals(journal.GetEntryState(quest), gameJournalEntryState.Succeeded) || StrBeginsWith(quest.GetId(), "phe_") {
      return false;
    }
    let player: ref<PlayerPuppet> = GetPlayer(game);
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) || Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 25.0 {
      return false;
    }
    let context: PHEJobTalkContext;
    let category = PHEJobs.Get(game).Complete(quest, hash, player, panam, context);
    if !IsNameValid(category) { return false; }
    this.RecordSharedJob(quest.GetId(), category, panam, panam.GetEntityID(), context);
    return true;
  }

  private func NewJobReaction(category: CName, speaker: ref<ScriptedPuppet>, actor: EntityID, until: Float) -> ref<PHESharedJobReaction> {
    if !IsDefined(speaker) || !speaker.IsAttached() || speaker.IsDead() || !PHEDeps.IsPanam(speaker)
      || NotEquals(speaker.GetEntityID(), actor) { return null; }
    let reaction = new PHESharedJobReaction();
    reaction.speaker = speaker;
    reaction.actor = actor;
    reaction.category = category;
    reaction.until = until;
    return reaction;
  }

  private func CancelJobReaction(reaction: ref<PHESharedJobReaction>, opt unconfirmedOnly: Bool) -> Void {
    if !IsDefined(reaction) || reaction.request <= 0 { return; }
    let voice = PHEVoice.Get(this.GetGameInstance());
    // A second earned job may supersede its queue while a confirmed line is
    // audible. Let that line finish; identity/expiry cancellation stays strict.
    if unconfirmedOnly && voice.OutcomeOf(reaction.request) > 0 { return; }
    // Never cancel a newer conversation, even if its category is the same.
    if voice.CurrentRequest() == reaction.request && voice.IsBusy() { voice.Cancel(reaction.request); }
  }

  private func JobReactionActorValid(reaction: ref<PHESharedJobReaction>) -> Bool {
    if !IsDefined(reaction) { return false; }
    let speaker: ref<ScriptedPuppet> = reaction.speaker;
    if !IsDefined(speaker) || !speaker.IsAttached() || speaker.IsDead() || ScriptedPuppet.IsDefeated(speaker)
      || NotEquals(speaker.GetEntityID(), reaction.actor) { return false; }
    let original = GameInstance.FindEntityByID(this.GetGameInstance(), reaction.actor) as ScriptedPuppet;
    if NotEquals(original, speaker) { return false; }
    let state: String;
    let current = PHEDeps.FindPanam(state);
    // A temporarily unavailable provider may recover within the deadline. A
    // replacement companion cannot inherit the previous actor's reaction.
    return !IsDefined(current) || Equals(current, speaker) && Equals(current.GetEntityID(), reaction.actor);
  }

  // True retires a confirmed or no-longer-deliverable reaction, not an
  // accepted request. Failed audio retries at most once per ten seconds.
  private func TickJobReaction(reaction: ref<PHESharedJobReaction>, withV: Bool) -> Bool {
    if !IsDefined(reaction) { return true; }
    let now = this.Now();
    if now > reaction.until || !this.JobReactionActorValid(reaction) {
      this.CancelJobReaction(reaction);
      return true;
    }
    let voice = PHEVoice.Get(this.GetGameInstance());
    if reaction.request > 0 {
      let outcome = voice.OutcomeOf(reaction.request);
      if outcome > 0 { return true; }
      if outcome == 0 { return false; }
      reaction.request = 0;
      reaction.retryAt = now + 10.0;
    }
    if !withV || now < reaction.retryAt { return false; }
    reaction.retryAt = now + 10.0;
    reaction.request = PHECompanion.Get(this.GetGameInstance()).RequestSharedJobLine(reaction.category, reaction.speaker, reaction.actor);
    return false;
  }

  private func RecordSharedJob(id: String, category: CName, speaker: ref<ScriptedPuppet>, actor: EntityID,
    context: PHEJobTalkContext) -> Void {
    let game = this.GetGameInstance();
    let jobs: Int32 = this.Fact(n"phe_jobs_together") + 1;
    this.SetFactValue(n"phe_jobs_together", jobs);
    if Equals(category, n"partner_job_gig") || Equals(category, n"partner_job_ncpd") {
      let owner = PHEStandaloneCompanion.Get(game);
      if IsDefined(speaker) && Equals(owner.Actor(), speaker) && Equals(speaker.GetEntityID(), actor) {
        this.m_jobTalkSequence = jobs;
        this.m_jobTalkActor = actor;
        this.m_jobTalkMinute = this.GameMinute();
        this.m_jobTalkContext = context;
        this.m_jobTalkPhase = 0;
        this.m_jobTalkCursor = 0;
        this.m_jobTalkFailures = 0;
        this.m_jobTalkRetryAt = 0.0;
      }
    }
    this.CancelJobReaction(this.m_jobReaction, true);
    this.m_jobReaction = this.NewJobReaction(category, speaker, actor, this.Now() + 120.0);
    if jobs % 3 == 0 {
      this.CancelJobReaction(this.m_celebrateReaction, true);
      this.m_celebrateReaction = this.NewJobReaction(n"celebrate", speaker, actor, this.Now() + 150.0);
      this.m_celebrateAt = this.Now() + 25.0;
      this.m_celebrateInvited = false;
    }
    this.Log("V and Panam finished " + id + " together (" + IntToString(jobs) + " jobs together).");
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if IsDefined(relationship) {
      relationship.OnJobTogether();
    }
  }

  private func TickJobs(withV: Bool) -> Void {
    let now: Float = this.Now();
    if IsDefined(this.m_jobReaction) {
      if this.TickJobReaction(this.m_jobReaction, withV) {
        this.m_jobReaction = null;
        if this.m_celebrateAt > 0.0 { this.m_celebrateAt = now + 2.0; }
      }
      return;
    }
    if this.m_celebrateAt > 0.0 && now >= this.m_celebrateAt {
      // The earned invitation is independent of speech. The original actor
      // alone can say its line, within the fixed window from job completion.
      if !this.m_celebrateInvited {
        this.m_celebrateInvited = true;
        this.InviteToCelebrate();
      }
      if IsDefined(this.m_celebrateReaction) && now <= this.m_celebrateReaction.until
        && this.JobReplyTakesPriority(this.m_celebrateReaction.actor) { return; }
      if this.TickJobReaction(this.m_celebrateReaction, withV) {
        this.m_celebrateReaction = null;
        this.m_celebrateAt = 0.0;
        this.m_celebrateInvited = false;
      }
    }
  }

  // Before 04:00 the night that is still running counts as tonight.
  private func InviteToCelebrate() -> Void {
    if !PHEConfig.Get(this.GetGameInstance()).partnerEvenings || this.Fact(n"phe_evening_invite_day") > 0 || this.Cold() {
      return;
    }
    let today: Int32 = this.Today();
    this.Invite(this.Hour() < 4 ? today - 1 : today);
    PHEDeps.Notify(this.GetGameInstance(), "Panam wants to celebrate with you at the camp tonight.");
  }

  public func InviteAfterRaid(token: Int32) -> Bool {
    let game = this.GetGameInstance();
    if token <= 0 || !PHEConfig.Get(game).partnerEvenings || this.Cold() || this.IsTalking()
      || this.Fact(n"phe_evening_invite_day") > 0 || this.Fact(n"phe_morning_after_day") > 0 { return false; }
    let day = this.Today();
    if this.Hour() < 4 { day = day - 1; }
    this.Invite(day, false, token);
    PHEDeps.Notify(game, "Celebrate the raid with Panam at camp between 19:00 and 04:00.");
    return true;
  }

  public func IsRaidCelebrationInProgress(token: Int32) -> Bool {
    return token > 0 && token == this.m_eveningRaidToken && token == this.m_talkRaidToken && this.IsTalking();
  }

  public func CancelRaidCelebration(token: Int32) -> Void {
    if token <= 0 || token != this.m_eveningRaidToken { return; }
    if this.IsRaidCelebrationInProgress(token) { this.DropTalk("the raid celebration was cancelled"); }
    if token == this.m_eveningRaidToken {
      this.CloseInvitation(gameJournalEntryState.Inactive, "the raid celebration invitation was closed.");
    }
  }

  // Opens an invitation for tonight unless one is open already. Used by the relationship model
  // when she wants to talk a grudge out.
  public func InviteTonight(reason: String) -> Void {
    if this.Fact(n"phe_evening_invite_day") > 0 {
      this.SetFactValue(n"phe_evening_invite_grudge", 1);
      return;
    }
    let today: Int32 = this.Today();
    this.Invite(this.Hour() < 4 ? today - 1 : today, true);
    this.Log("the invitation is because " + reason + ".");
  }

  private func Cold() -> Bool {
    let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
    return IsDefined(relationship) && relationship.IsCold();
  }

  public func HasOweInProgress() -> Bool {
    let rel: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
    return this.m_owePhase != 0 && IsDefined(rel) && rel.OnlyMissedEveningGrudge();
  }

  private func CloseOweJournal() -> Void {
    this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/talk", "gameJournalQuestObjective", gameJournalEntryState.Inactive);
    this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/followup", "gameJournalQuestObjective", gameJournalEntryState.Inactive);
    this.SetEntry("quests/main_quest/prologue/phe_owe_each_other", "gameJournalQuest", gameJournalEntryState.Inactive);
  }

  private func ResetOweState() -> Void {
    if this.m_owePhase == 0 && !EntityID.IsDefined(this.m_oweActor) && this.m_oweReadyDay == 0
      && this.m_oweDeadlineDay == 0 && this.m_oweDeferredNight == 0 && this.m_oweOpenNight == 0 { return; }
    this.m_owePhase = 0;
    this.m_oweActor = new EntityID();
    this.m_oweReadyDay = 0;
    this.m_oweDeadlineDay = 0;
    this.m_oweDeferredNight = 0;
    this.m_oweOpenNight = 0;
    this.m_oweMissingActorSince = 0.0;
    this.m_oweChoiceUntil = 0.0;
    this.CloseOweJournal();
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_preTalkTurnActor = new EntityID();
    this.m_preTalkTurnUntil = 0.0;
    this.ClearRoadside();
    this.m_reportedRoadsideAssets = false;
    if this.m_owePhase == 6 {
      this.m_owePhase = 4;
    }
    if this.m_owePhase == 1 || this.m_owePhase == 3 || this.m_owePhase == 5 {
      if this.m_owePhase == 3 || this.m_owePhase == 5 { this.m_oweCloseJournalOnRestore = true; }
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweDeferredNight = 0;
      this.m_oweOpenNight = 0;
    }
    this.m_oweChoiceUntil = 0.0;
    this.m_oweMissingActorSince = 0.0;
    this.m_lastAffectionResponse = -1;
    this.m_pendingAffectionResponse = -1;
    this.m_affectionTalkNextAt = 0.0;
    this.m_affectionTalkUntil = 0.0;
    this.m_jobReaction = null;
    this.m_playingJobScene = 0;
    this.m_jobTalkRetryAt = 0.0;
    this.m_celebrateReaction = null;
    this.m_celebrateAt = 0.0;
    this.m_celebrateInvited = false;
    this.m_wakeTogether = this.m_pendingWake;
    this.m_wakeAtMinute = this.m_pendingWakeMinute;
    this.m_wakeSpeaker = null;
    this.m_h10WakeBlockedLogged = false;
    this.m_wakeUntil = 0.0;
    this.m_h10WakeLookTicks = 0;
    this.m_apartSince = 0.0;
    this.m_wasWithV = false;
    this.m_closeTicks = 0;
    this.m_eveningArrivalReadyAt = 0.0;
    this.m_eveningArrivalCheckAt = 0.0;
    this.m_eveningArrivalStatus = n"";
    this.m_morningObjectiveDay = 0;
    ArrayClear(this.m_talk);
    this.m_talkSpeaker = null;
    this.m_talkActor = new EntityID();
    this.m_talkKind = n"";
    this.m_talkRaidToken = 0;
    this.m_talkCampTopic = n"";
    this.m_talkCampNight = 0;
    this.m_talkingAboutJob = 0;
    this.m_talkJobTopic = n"";
    this.m_talkFulfillsCampMorning = false;
    this.m_talkDay = 0;
    this.m_talkAwaySince = 0.0;
    this.m_lineStarted = false;
    this.m_lineRequest = 0;
    this.m_activityToken = 0;
  }

  // ---------------------------------------------------------------- tick

  // Called once per second by the companion tick. withV is true while the Night City Allies
  // companion Panam is within 25 m of V.
  public func Tick(player: ref<PlayerPuppet>, withV: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if !IsDefined(player) {
      return;
    }
    if this.m_oweCloseJournalOnRestore {
      this.m_oweCloseJournalOnRestore = false;
      this.CloseOweJournal();
    }
    if !PHEPartner.IsPartner(game) {
      if ArraySize(this.m_talk) > 0 {
        this.DropTalk("V and Panam are no longer together");
      }
      this.ClearRoadside();
      this.ResetOweState();
      return;
    }
    let config: ref<PHEConfig> = PHEConfig.Get(game);
    PHEHomeLife.Get(game).Tick(player, withV);
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if IsDefined(relationship) {
      relationship.Tick(player, withV);
    }
    if withV {
      this.m_wasWithV = true;
      this.m_apartSince = 0.0;
    } else if this.m_wasWithV || this.m_apartSince <= 0.0 {
      this.m_wasWithV = false;
      this.m_apartSince = this.Now();
    }
    // Participation observation continues while a conversation is paused by
    // combat; the queued conversation still has priority over new speech.
    if config.partnerJobs || config.questCommentary || PHEActivities.Get(game).NeedsJobObservation() {
      let observer = PHEJobs.Get(game);
      observer.Observe(player);
      let completed = observer.TakeCompleted();
      for job in completed {
        PHEActivities.Get(game).OnSharedJob(job.hash, job.actor);
        if config.partnerJobs {
          let speaker = GameInstance.FindEntityByID(game, job.actor) as ScriptedPuppet;
          this.RecordSharedJob(job.id, job.category, speaker, job.actor, job.talkContext);
        }
      }
    }
    // A conversation in progress comes first and runs to its end, whatever the clock says.
    if ArraySize(this.m_talk) > 0 {
      this.SpeakTalk(player);
      return;
    }
    // Her sweet texts wait while she is cold. Her mood texts come from the relationship model.
    if config.partnerTexts && !withV && !this.Cold() {
      this.TickTexts();
    }
    if config.partnerJobs {
      this.TickJobs(withV);
    }
    if config.partnerEvenings {
      this.TickEvening(player);
      this.TickMorning(player);
      this.TickOweFollowUp(player);
    }
    if !config.partnerEvenings {
      this.ResetOweState();
    }
    if config.homeNights {
      this.TickWake(player);
    }
    this.TickAfterAffection(player);
    if !this.IsTalking() { this.TickRoadside(player); }
    if !this.IsTalking() && config.partnerJobs { this.TickJobConversation(player); }
  }

  // The next text goes out once she has been apart from V for 20 minutes, between 09:00 and 22:00,
  // and at most once per game day. phe_partner_text_index counts the texts sent so far.
  private func TickTexts() -> Void {
    let ids: array<String> = PHEPartner.TextIds();
    let sent: Int32 = this.Fact(n"phe_partner_text_index");
    if sent >= ArraySize(ids) || this.Now() - this.m_apartSince < 1200.0 {
      return;
    }
    let hour: Int32 = this.Hour();
    let today: Int32 = this.Today();
    if hour < 9 || hour >= 22 || this.Fact(n"phe_partner_text_day") == today + 1 {
      return;
    }
    let id: String = ids[sent];
    let opensEvening = StrContains(id, "invite") && PHEConfig.Get(this.GetGameInstance()).partnerEvenings;
    if opensEvening && this.Fact(n"phe_evening_invite_day") > 0 { return; }
    this.SetEntry(PHEPartner.TextsPath(), "gameJournalPhoneConversation", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.TextsPath() + "/" + id, "gameJournalPhoneMessage", gameJournalEntryState.Active);
    this.SetFactValue(n"phe_partner_text_index", sent + 1);
    this.SetFactValue(n"phe_partner_text_day", today + 1);
    this.Log("Panam texted " + id + " (" + IntToString(sent + 1) + " of " + IntToString(ArraySize(ids)) + ").");
    if opensEvening { this.Invite(today); }
  }

  // ---------------------------------------------------------------- evenings and mornings

  // phe_evening_invite_day holds the invited game day + 1 (0 means no open invitation).
  private func Invite(today: Int32, opt grudge: Bool, opt raidToken: Int32) -> Void {
    this.m_eveningRaidToken = raidToken;
    this.m_eveningInvitePromised = raidToken > 0;
    this.SetFactValue(n"phe_evening_invite_day", today + 1);
    this.SetFactValue(n"phe_evening_invite_grudge", grudge ? 1 : 0);
    this.SetFactValue(n"phe_evening_arrival_requested_day", 0);
    this.SetFactValue(n"phe_evening_attended_day", 0);
    this.m_eveningArrivalReadyAt = 0.0;
    this.m_eveningArrivalCheckAt = 0.0;
    this.m_eveningArrivalStatus = n"";
    this.m_eveningDrops = 0;
    this.m_closeTicks = 0;
    this.SetEntry(PHEPartner.QuestPath(), "gameJournalQuest", gameJournalEntryState.Active);
    this.SetEntry("quests/main_quest/prologue/phe_evenings/together", "gameJournalQuestPhase", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.ObjectivePath(), "gameJournalQuestObjective", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.ObjectivePath() + "/phe_evening_marker", "gameJournalQuestMapPin", gameJournalEntryState.Active);
    this.Log("Panam invited V to the camp tonight.");
  }

  private func CloseInvitation(state: gameJournalEntryState, reason: String) -> Void {
    this.m_eveningDrops = 0;
    this.m_eveningRaidToken = 0;
    this.m_eveningInvitePromised = false;
    this.SetFactValue(n"phe_evening_invite_day", 0);
    this.SetFactValue(n"phe_evening_invite_grudge", 0);
    this.SetEntry(PHEPartner.ObjectivePath() + "/phe_evening_marker", "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
    this.SetEntry(PHEPartner.ObjectivePath(), "gameJournalQuestObjective", state);
    if this.Fact(n"phe_morning_after_day") <= 0 {
      this.SetEntry("quests/main_quest/prologue/phe_evenings/together", "gameJournalQuestPhase", state);
      this.SetEntry(PHEPartner.QuestPath(), "gameJournalQuest", state);
    }
    this.Log(reason);
  }

  // True once V and a Panam have stood together at the camp for five seconds with nothing else
  // going on. Shared by the evening and the morning after.
  private func OutOfCombat(player: ref<PlayerPuppet>) -> Bool {
    let board: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    return IsDefined(board) && (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat)
      || PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player));
  }

  private func TogetherAtCamp(player: ref<PlayerPuppet>, out panam: ref<ScriptedPuppet>, opt expected: EntityID) -> Bool {
    let atCamp: Bool = Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 5.0;
    panam = this.PanamNear(player, 6.0, expected);
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    let quiet: Bool = !this.OutOfCombat(player) || VehicleComponent.IsMountedToVehicle(this.GetGameInstance(), player)
      || (IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0);
    if atCamp && IsDefined(panam) && !quiet && this.ReadyToTalk(panam) && !PHEVoice.Get(this.GetGameInstance()).IsBusy() {
      this.m_closeTicks += 1;
    } else {
      this.m_closeTicks = 0;
    }
    if this.m_closeTicks >= 5 {
      this.m_closeTicks = 0;
      return true;
    }
    return false;
  }

  private static func InCampArrivalArea(player: ref<PlayerPuppet>) -> Bool {
    return Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= 40.0;
  }

  // Wait for camp streaming and a quiet, on-foot arrival. The accepted call and
  // attendance are facts so reloading cannot repeatedly summon or penalize V.
  private func PrepareCampArrival(player: ref<PlayerPuppet>, invitation: Int32, eligible: Bool, morning: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    let atCamp: Bool = PHEPartner.InCampArrivalArea(player);
    let busy: Bool = !this.OutOfCombat(player) || (IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0);
    if !eligible || !atCamp || busy || VehicleComponent.IsMountedToVehicle(game, player) {
      this.m_eveningArrivalReadyAt = 0.0;
      return;
    }
    let now: Float = this.Now();
    if this.m_campArrivalAppointment != invitation || NotEquals(this.m_campArrivalMorning, morning) {
      this.m_campArrivalAppointment = invitation;
      this.m_campArrivalMorning = morning;
      this.m_eveningArrivalReadyAt = 0.0;
      this.m_eveningArrivalCheckAt = 0.0;
      this.m_eveningArrivalStatus = n"";
    }
    if this.m_eveningArrivalReadyAt <= 0.0 {
      this.m_eveningArrivalReadyAt = now + 5.0;
      return;
    }
    if now < this.m_eveningArrivalReadyAt || now < this.m_eveningArrivalCheckAt { return; }
    this.m_eveningArrivalCheckAt = now + 5.0;
    if !morning {
      let oweLocked = this.m_eveningRaidToken == 0 && this.HasOweInProgress();
      if !oweLocked { this.SetFactValue(n"phe_evening_attended_day", invitation); }
    }
    let requestedFact: CName = morning ? n"phe_morning_arrival_requested_day" : n"phe_evening_arrival_requested_day";

    let present: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 80.0);
    let status: CName;
    if !PHEDeps.HasNightCityAllies() {
      let provider = PHEStandaloneCompanion.Get(game);
      let state: String;
      let owned = provider.Find(state);
      let foreignNearby: Bool;
      let playerPosition = player.GetWorldPosition();
      for other in present {
        let otherPosition = other.GetWorldPosition();
        if !provider.Owns(other.GetEntityID())
          && Vector4.Distance(playerPosition, otherPosition) <= PHECompanion.NativePanamActivityRadius()
          && AbsF(playerPosition.Z - otherPosition.Z) <= 3.0 { foreignNearby = true; }
      }
      if foreignNearby {
        status = n"native_activity";
      } else if IsDefined(owned) && Vector4.Distance(player.GetWorldPosition(), owned.GetWorldPosition()) <= 6.0 {
        status = n"nearby";
      } else if this.Fact(requestedFact) != invitation && provider.Call() {
        this.SetFactValue(requestedFact, invitation);
        status = n"commuting";
        this.Log("requested Panam's " + (morning ? "morning" : "evening") + " arrival through standalone companion control.");
      } else {
        status = provider.Mode() == 1 ? n"commuting" : n"call_needed";
      }
    } else if ArraySize(present) > 0 {
      status = IsDefined(this.PanamNear(player, 80.0)) ? n"nearby" : n"unavailable";
    } else {
      status = PHEDeps.EveningCompanionStatus();
      if Equals(status, n"available") {
        if this.Fact(requestedFact) == invitation {
          status = n"call_needed";
        } else if PHEDeps.RequestEveningCompanion() {
          this.SetFactValue(requestedFact, invitation);
          status = n"commuting";
          this.Log("requested Panam's arrival for the " + (morning ? "morning" : "evening") + " through Night City Allies.");
        }
      }
    }
    if NotEquals(status, this.m_eveningArrivalStatus) {
      this.m_eveningArrivalStatus = status;
      this.Log((morning ? "morning" : "evening") + " companion availability: " + NameToString(status) + ".");
    }
    if !morning && this.m_eveningRaidToken > 0 { return; }
    if !IsDefined(this.PanamNear(player, 6.0)) && now - this.m_lastHint > 120.0 {
      this.m_lastHint = now;
      let message: String;
      if Equals(status, n"nearby") {
        message = "Panam is nearby. Join her at the quiet camp spot.";
      } else if Equals(status, n"commuting") {
        let resident = PHEPartner.NativeCampPanam(game);
        if !PHEDeps.HasNightCityAllies() && IsDefined(resident) && GameInstance.GetCameraSystem(game).IsInCameraFrustum(resident, 2.0, 0.8) {
          message = "Look away from the main camp for a moment so Panam can join you at the quiet camp spot.";
        } else {
          message = "Panam is on her way. Wait with her at the quiet camp spot when she arrives.";
        }
      } else if Equals(status, n"live_elsewhere") {
        message = "Panam is still away from the campfire. Bring her here through Night City Allies.";
      } else if Equals(status, n"native_activity") {
        message = "Panam is busy nearby. Give her space and meet her at the camp meeting point.";
      } else if !PHEDeps.HasNightCityAllies() {
        message = "Use Call Panam to join you at the camp meeting point when she is free.";
      } else {
        message = "Panam cannot join you yet. Call her through Night City Allies when she is available.";
      }
      PHEDeps.Notify(game, message);
    }
  }

  // Day+1 keeps the same positive night key on both sides of midnight.
  private func CampNight() -> Int32 {
    let hour = this.Hour();
    if hour < 4 { return this.Today(); }
    if hour >= 19 { return this.Today() + 1; }
    return 0;
  }

  private func CampTopicFresh(topic: CName, night: Int32) -> Bool {
    let heard = Equals(topic, n"camp_stars") ? this.m_starsHeardNight : this.m_trainsHeardNight;
    return heard <= 0 || night < heard || night - heard >= 3;
  }

  private func CasualTalkPair(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(player) && IsDefined(panam)
      && panam.IsAttached() && !panam.IsDead() && !ScriptedPuppet.IsDefeated(panam)
      && Equals(PHEStandaloneCompanion.Get(this.GetGameInstance()).Actor(), panam)
      && !IsDefined(GetMountedVehicle(player)) && !IsDefined(GetMountedVehicle(panam));
  }

  public func CanStartCasualTalk(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>) -> Bool {
    return !PHEActivities.Get(this.GetGameInstance()).Active() && this.CanStartConversation(player, panam);
  }

  private func CanStartConversation(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    return config.companionVoice && config.partnerTalk && config.everydayTalk
      && PHEPartner.IsPartner(game) && !PHEPartner.AwaitingTowerReunion(game)
      && !this.IsTalking() && !this.Cold()
      && this.CasualTalkPair(player, panam) && this.OutOfCombat(player) && !NPCPuppet.IsInCombat(panam)
      && Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= 3.5;
  }

  private func JobConversationBlocked(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) { return true; }
    let activities = PHEActivities.Get(this.GetGameInstance());
    // A completed raid owns the camp handoff, leaving the debrief available at the job site.
    return activities.Active() && (!activities.AwaitingRaidCelebration() || PHEPartner.InCampArrivalArea(player));
  }

  private static func IsJobTalkTopic(topic: CName) -> Bool {
    return Equals(topic, n"job_chat_thanks") || Equals(topic, n"job_chat_tease");
  }

  private func RecentJobReceipt(panam: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(panam) || !PHEConfig.Get(this.GetGameInstance()).partnerJobs
      || IsDefined(this.m_jobReaction) || this.m_jobTalkSequence <= this.m_lastDiscussedJob
      || this.m_jobTalkSequence != this.Fact(n"phe_jobs_together")
      || NotEquals(panam.GetEntityID(), this.m_jobTalkActor) { return false; }
    let jobAge = this.GameMinute() - this.m_jobTalkMinute;
    return jobAge >= 0 && jobAge < 60;
  }

  private func HasRecentSharedJob(panam: ref<ScriptedPuppet>, topic: CName) -> Bool {
    if !this.RecentJobReceipt(panam) || this.m_jobTalkPhase != 0 || this.JobSceneReady() { return false; }
    let topicAge = this.GameMinute() - this.m_lastJobTopicMinute;
    return NotEquals(topic, this.m_lastJobTopic) || topicAge < 0 || topicAge >= 120;
  }

  private static func JobSceneCategory(context: PHEJobTalkContext, phase: Int32) -> CName {
    let prefix: String;
    switch context {
      case PHEJobTalkContext.Quiet: prefix = "job_quiet"; break;
      case PHEJobTalkContext.Fight: prefix = "job_fight"; break;
      case PHEJobTalkContext.Hurt: prefix = "job_hurt"; break;
      default: return n"";
    }
    switch phase {
      case 0: return StringToName(prefix + "_open");
      case 2: return StringToName(prefix + "_first");
      case 3: return StringToName(prefix + "_second");
    }
    return n"";
  }

  private func JobSceneLines(phase: Int32) -> array<String> {
    return PHEVoiceBank.Category(PHEPartner.JobSceneCategory(this.m_jobTalkContext, phase));
  }

  private func JobSceneRoleReady(phase: Int32) -> Bool {
    let game = this.GetGameInstance();
    let lines = this.JobSceneLines(phase);
    let usable = PHEVoice.Usable(game, lines);
    let count = phase == 0 ? 1 : 2;
    if ArraySize(lines) != count || ArraySize(usable) != count { return false; }
    let index = 0;
    for line in lines {
      let byV = phase != 0 && index == 0;
      if NotEquals(byV, PHEVoice.IsVLine(line)) || !PHEVoice.HasRecording(game, line)
        || !byV && PHEPartnerPresentationBank.Index(line) <= 0 { return false; }
      index += 1;
    }
    return true;
  }

  private func JobSceneReady() -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    return NotEquals(this.m_jobTalkContext, PHEJobTalkContext.Unknown) && this.m_jobTalkFailures < 2
      && config.companionVoice && config.partnerTalk && config.everydayTalk && config.partnerPresentation
      && config.packLines && PHEVoice.IsMaleV(game)
      && this.JobSceneRoleReady(0) && this.JobSceneRoleReady(2) && this.JobSceneRoleReady(3);
  }

  public func WaitingForJobReply() -> Bool {
    if this.m_jobTalkPhase != 1 { return false; }
    let actor = PHEStandaloneCompanion.Get(this.GetGameInstance()).Actor();
    return this.RecentJobReceipt(actor) && this.JobSceneReady();
  }

  public func HasJobReplyPage(player: ref<PlayerPuppet>) -> Bool {
    return this.WaitingForJobReply() && !this.JobConversationBlocked(player) && !this.WaitingForOweChoice();
  }

  private func JobReplyTakesPriority(expected: EntityID) -> Bool {
    if this.m_jobTalkPhase < 1 || this.m_jobTalkPhase > 3 || NotEquals(expected, this.m_jobTalkActor) { return false; }
    let actor = PHEStandaloneCompanion.Get(this.GetGameInstance()).Actor();
    return this.RecentJobReceipt(actor) && this.JobSceneReady();
  }

  public func CanChooseJobReply(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    return this.m_jobTalkPhase == 1 && this.RecentJobReceipt(actor) && this.JobSceneReady()
      && !this.JobConversationBlocked(player) && this.CanStartConversation(player, actor)
      && this.ReadyToTalk(actor) && !PHEVoice.Get(this.GetGameInstance()).IsBusy()
      && !this.WaitingForRoadsideChoice() && !this.WaitingForOweChoice()
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0;
  }

  public func JobChoiceLabel(first: Bool) -> String {
    let lines = this.JobSceneLines(first ? 2 : 3);
    if ArraySize(lines) != 2 { return ""; }
    let ids = PHEVoiceBank.Ids();
    let texts = PHEVoiceBank.TextsMaleV();
    let index = ArrayFindFirst(ids, lines[0]);
    return index >= 0 && index < ArraySize(texts) ? texts[index] : "";
  }

  public func ChooseJobReply(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, first: Bool) -> Bool {
    if !this.CanChooseJobReply(player, actor) || !PHECompanionMenu.Get(this.GetGameInstance()).CanOfferConversation() { return false; }
    this.m_jobTalkPhase = 3;
    if first { this.m_jobTalkPhase = 2; }
    this.m_jobTalkCursor = 0;
    this.m_jobTalkRetryAt = 0.0;
    this.Log("V chose reply " + IntToString(this.m_jobTalkPhase - 1) + " for shared job " + IntToString(this.m_jobTalkSequence) + ".");
    this.StartJobScene(actor);
    return true;
  }

  public func DeferJobReply(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if this.JobConversationBlocked(player) || this.m_jobTalkPhase != 1 || !this.RecentJobReceipt(actor)
      || !this.JobSceneReady() || !PHECompanionMenu.Get(this.GetGameInstance()).CanOfferConversation() { return false; }
    this.m_jobTalkPhase = 4;
    this.m_jobTalkCursor = 0;
    this.Log("V passed on the conversation about shared job " + IntToString(this.m_jobTalkSequence) + ".");
    return true;
  }

  private func TickJobConversation(player: ref<PlayerPuppet>) -> Void {
    if this.m_jobTalkSequence <= this.m_lastDiscussedJob || this.m_jobTalkPhase == 1 || this.m_jobTalkPhase > 3
      || this.Now() < this.m_jobTalkRetryAt || this.WaitingForChoice() { return; }
    let game = this.GetGameInstance();
    let actor = PHEStandaloneCompanion.Get(game).Actor();
    if !this.RecentJobReceipt(actor) || this.JobConversationBlocked(player) || !this.CanStartConversation(player, actor)
      || PHEVoice.Get(game).IsBusy() || !this.ReadyToTalk(actor) || !this.JobSceneReady()
      || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 { return; }
    // Only the unprompted opening needs the look-at menu. A selected reply
    // keeps its own checkpoint through a menu cooldown, call or reload.
    if this.m_jobTalkPhase == 0 && !PHECompanionMenu.Get(game).CanOfferConversation() { return; }
    this.StartJobScene(actor);
  }

  private func StartJobScene(actor: ref<ScriptedPuppet>) -> Void {
    let lines = this.JobSceneLines(this.m_jobTalkPhase);
    if this.m_jobTalkCursor < 0 || this.m_jobTalkCursor >= ArraySize(lines) { return; }
    let index = 0;
    while index < this.m_jobTalkCursor {
      ArrayErase(lines, 0);
      index += 1;
    }
    this.StartTalk(n"casual_chat", actor, lines);
    this.m_playingJobScene = this.m_jobTalkSequence;
  }

  private func JobScenePlayingContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    let companion = PHECompanion.Get(game);
    return this.m_playingJobScene == this.m_jobTalkSequence && this.RecentJobReceipt(actor)
      && config.companionVoice && config.partnerTalk && config.everydayTalk && config.partnerPresentation && config.packLines
      && this.CasualTalkPair(player, actor) && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 6.0
      && !this.Cold() && !this.JobConversationBlocked(player) && this.OutOfCombat(player) && !NPCPuppet.IsInCombat(actor)
      && StrLen(companion.QuietReason(player, this.m_lineStarted ? this.m_lineRequest : 0)) == 0;
  }

  private func CheckpointJobSceneLine() -> Bool {
    if this.m_playingJobScene <= 0 { return true; }
    let lines = this.JobSceneLines(this.m_jobTalkPhase);
    let cursor = this.m_jobTalkCursor;
    if this.m_playingJobScene != this.m_jobTalkSequence || NotEquals(this.m_jobTalkActor, this.m_talkActor)
      || cursor < 0 || cursor >= ArraySize(lines) || ArraySize(this.m_talk) == 0
      || NotEquals(lines[cursor], this.m_talk[0]) { return false; }
    this.m_jobTalkCursor += 1;
    return true;
  }

  private func PauseJobScene(voice: ref<PHEVoice>) -> Void {
    // A finished line can be confirmed before the next partner tick. Keep
    // that checkpoint even when a call or vehicle has taken over in between.
    if this.m_lineStarted && !voice.IsBusy() && voice.OutcomeOf(this.m_lineRequest) > 0 && this.CheckpointJobSceneLine() {
      this.m_lineStarted = false;
      ArrayErase(this.m_talk, 0);
      if ArraySize(this.m_talk) == 0 {
        this.FinishTalk();
        return;
      }
    }
    this.DropTalk("the job conversation paused for the current activity", true);
  }

  public func CanDiscussTopic(player: ref<PlayerPuppet>, topic: CName, opt panam: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) { return false; }
    if PHEPartner.IsJobTalkTopic(topic) { return this.HasRecentSharedJob(panam, topic); }
    let night = this.CampNight();
    if night <= 0 || this.m_lastCasualChatNight == night { return false; }
    let game = this.GetGameInstance();
    let place = PHEDirector.Place(player);
    if place == PHEDirector.PlaceCamp() && PHEConfig.Get(game).partnerEvenings
      && this.Fact(n"phe_evening_invite_day") == night { return false; }
    let campOrBadlands = place == PHEDirector.PlaceCamp() || place == PHEDirector.PlaceBadlands();
    if Equals(topic, n"camp_stars") {
      return campOrBadlands && !IsEntityInInteriorArea(player)
        && !PHEDirector.Raining(game) && this.CampTopicFresh(topic, night);
    }
    return Equals(topic, n"camp_trains") && (campOrBadlands || place == PHEDirector.PlaceHome())
      && this.CampTopicFresh(topic, night);
  }

  public func StartCasualTalk(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, topic: CName) -> Bool {
    let game = this.GetGameInstance();
    if !this.CanStartCasualTalk(player, panam) || !this.CanDiscussTopic(player, topic, panam)
      || PHEVoice.Get(game).IsBusy() || !this.ReadyToTalk(panam)
      || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 { return false; }
    let all = PHEVoiceBank.Category(topic);
    let lines = PHEVoice.Usable(game, all);
    if ArraySize(lines) == 0 || ArraySize(lines) != ArraySize(all) { return false; }
    this.StartTalk(n"casual_chat", panam, lines);
    if PHEPartner.IsJobTalkTopic(topic) {
      this.m_talkingAboutJob = this.m_jobTalkSequence;
      this.m_talkJobTopic = topic;
      return this.IsTalking();
    }
    this.m_talkCampTopic = topic;
    this.m_talkCampNight = this.CampNight();
    return this.IsTalking();
  }

  private static func IsRoadsideTalk(kind: CName) -> Bool {
    return StrBeginsWith(NameToString(kind), "roadside_");
  }

  private func ClearRoadside() -> Void {
    if this.m_roadsideChoices { this.m_roadsideQuietUntil = this.Now() + 300.0; }
    this.m_roadside = null;
    this.m_roadsideUntil = 0.0;
    this.m_roadsideNight = 0;
    this.m_roadsideChoices = false;
    this.m_roadsideChoiceSeconds = 0.0;
    this.m_roadsideChoiceSample = 0.0;
    this.m_roadsideChoiceVisible = false;
    this.m_roadsideChoiceSeen = false;
    this.m_roadsideHoldQueued = false;
    this.m_roadsideHolding = false;
    this.m_roadsideReturned = false;
  }

  // Admit the invitation only when all of its replies have been authored.
  // Missing facial performances must not leave Panam speaking motionlessly.
  private func RoadsideLines(kind: CName) -> array<String> {
    let lines = PHEVoiceBank.Category(kind);
    let usable = PHEVoice.Usable(this.GetGameInstance(), lines);
    let missing: array<String>;
    let reply = Equals(kind, n"roadside_routes") || Equals(kind, n"roadside_hold") || Equals(kind, n"roadside_later");
    let expected = reply || Equals(kind, n"roadside_invite") ? 2 : 1;
    if ArraySize(lines) != expected || ArraySize(usable) != expected { return missing; }
    let first = true;
    for line in lines {
      let byV = reply && first;
      if NotEquals(PHEVoice.IsVLine(line), byV) || !PHEVoice.HasRecording(this.GetGameInstance(), line)
        || !byV && PHEPartnerPresentationBank.Index(line) <= 0 { return missing; }
      first = false;
    }
    return lines;
  }

  private func RoadsideContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    let owner = PHEStandaloneCompanion.Get(game);
    return IsDefined(this.m_roadside) && this.Now() <= this.m_roadsideUntil
      && config.roadsideMoments && config.companionVoice && config.partnerTalk && config.everydayTalk
      && this.Fact(n"sq027_panam_lover") > 0 && !PHEPartner.AwaitingTowerReunion(game)
      && !this.Cold() && owner.Enabled() && owner.Mode() == 1
      && this.CasualTalkPair(player, actor) && this.OutOfCombat(player) && !NPCPuppet.IsInCombat(actor)
      && !PHEActivities.Get(game).ReservesNativeActor() && !PHEEpilogue.Get(game).ReservesCommitmentControls(player)
      && this.m_roadside.StillAtStop(game, player, actor);
  }

  public func HasRoadsideChoices(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    return this.m_roadsideChoices && this.RoadsideContext(player, actor)
      && this.CanStartCasualTalk(player, actor) && this.ReadyToTalk(actor) && !PHEVoice.Get(game).IsBusy()
      && StrLen(PHECompanion.Get(game).QuietReason(player)) == 0;
  }

  public func WaitingForRoadsideChoice() -> Bool {
    return this.m_roadsideChoices && this.Now() <= this.m_roadsideUntil;
  }

  // Only time with the actual reply page supplied to the native hub spends
  // the reading window. Looking elsewhere or yielding to another interaction
  // does not turn an unheard choice into Follow. The separate 90-second stop
  // deadline still bounds an abandoned exchange.
  public func ObserveRoadsideChoicePage(visible: Bool) -> Void {
    if !this.WaitingForRoadsideChoice() { return; }
    let now = this.Now();
    let elapsed = now - this.m_roadsideChoiceSample;
    if visible && this.m_roadsideChoiceVisible && elapsed > 0.0 && elapsed <= 0.5 {
      this.m_roadsideChoiceSeconds = MaxF(0.0, this.m_roadsideChoiceSeconds - elapsed);
    }
    this.m_roadsideChoiceSample = now;
    this.m_roadsideChoiceVisible = visible;
    if visible && !this.m_roadsideChoiceSeen {
      this.m_roadsideChoiceSeen = true;
      this.m_lastRoadsideNight = this.m_roadsideNight;
      this.Log("the roadside reply page is available on the original companion.");
    }
    if this.m_roadsideChoiceSeconds <= 0.0 {
      this.Log("the roadside reply window ended without a selection.");
      this.ClearRoadside();
    }
  }

  public func RoadsideAmbientCoolingDown() -> Bool {
    return this.Now() < this.m_roadsideQuietUntil;
  }

  // Reserve ambient chatter for the whole bounded exchange, including a
  // temporarily unavailable reply and the closing line after hand-holding.
  public func ReservesRoadsideAmbient(actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    return IsDefined(player) && IsDefined(actor) && IsDefined(this.m_roadside) && this.Now() <= this.m_roadsideUntil
      && this.m_roadside.IsOriginalActor(actor) && !player.IsInCombat() && !NPCPuppet.IsInCombat(actor)
      && this.m_roadside.StillAtStop(game, player, actor);
  }

  public func RoadsideOfferReady() -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    let night = this.CampNight();
    return night > 0 && night != this.m_lastRoadsideNight && PHEVoice.IsMaleV(game) && PHEDeps.HasAudioware()
      && config.roadsideMoments && config.companionVoice && config.partnerTalk && config.everydayTalk
      && this.Fact(n"sq027_panam_lover") > 0 && !this.Cold() && this.RoadsideAssetsReady();
  }

  private func RoadsideAssetsReady() -> Bool {
    let kinds: array<CName> = [n"roadside_invite", n"roadside_routes", n"roadside_hold", n"roadside_later", n"roadside_after", n"roadside_blocked"];
    for kind in kinds {
      let lines = this.RoadsideLines(kind);
      if ArraySize(lines) == 0 { this.ReportRoadsideAssetGap(kind); return false; }
    }
    return true;
  }

  private func TickRoadside(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    let owner = PHEStandaloneCompanion.Get(game);
    if IsDefined(this.m_roadside) {
      if this.m_roadsideHolding && PHEAffection.Get(game).RoadsideHoldActive() { return; }
      if this.Now() > this.m_roadsideUntil { this.ClearRoadside(); return; }
      let actor = owner.Actor();
      if !this.RoadsideContext(player, actor) { this.ClearRoadside(); return; }
      let quiet = StrLen(PHECompanion.Get(game).QuietReason(player)) == 0;
      if this.m_roadsideReturned {
        // Scene release can precede the player's return to normal gameplay.
        if quiet && !PHEVoice.Get(game).IsBusy() && this.ReadyToTalk(actor) {
          this.m_roadsideReturned = false;
          this.StartTalk(n"roadside_after", actor, this.RoadsideLines(n"roadside_after"));
        }
      } else if !quiet {
        this.ClearRoadside();
      }
      return;
    }
    if this.WaitingForJobReply() || this.WaitingForOweChoice() { return; }
    let ride = owner.RoadsideRide();
    let night = this.CampNight();
    if !IsDefined(ride) || !this.RoadsideOfferReady() { return; }
    let actor = owner.Actor();
    let now = this.Now();
    if !ride.CanOffer(actor, now) || !this.CanStartCasualTalk(player, actor) || !this.ReadyToTalk(actor)
      || PHEVoice.Get(game).IsBusy() || PHEMotionSpeech.Moving(player, actor)
      || !PHECompanionMenu.Get(game).CanOfferConversation()
      || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0
      || !ride.StillAtStop(game, player, actor) || PHEEpilogue.Get(game).ReservesCommitmentControls(player) { return; }
    let invite = this.RoadsideLines(n"roadside_invite");
    owner.ConsumeRoadsideRide();
    this.m_roadside = ride;
    this.m_roadsideUntil = now + 25.0;
    this.m_roadsideNight = night;
    this.StartTalk(n"roadside_invite", actor, invite);
  }

  private func ReportRoadsideAssetGap(kind: CName) -> Void {
    if this.m_reportedRoadsideAssets { return; }
    this.m_reportedRoadsideAssets = true;
    this.Log("One More Minute is inactive because the voice or facial performance is unavailable for " + NameToString(kind) + ".");
  }

  public func TakeRoadsideChoice(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, kind: CName) -> Bool {
    if !this.HasRoadsideChoices(player, actor)
      || !Equals(kind, n"roadside_routes") && !Equals(kind, n"roadside_hold") && !Equals(kind, n"roadside_later") { return false; }
    let config = PHEConfig.Get(this.GetGameInstance());
    if Equals(kind, n"roadside_hold") && (!config.sceneAffection || !config.handHolding) { return false; }
    let lines = this.RoadsideLines(kind);
    if ArraySize(lines) == 0 { this.ClearRoadside(); return false; }
    this.m_roadsideChoices = false;
    this.Log("V selected " + NameToString(kind) + " at the roadside stop.");
    this.m_roadsideUntil = this.Now() + 25.0;
    this.StartTalk(kind, actor, lines);
    return this.IsTalking();
  }

  private func FinishRoadsideTalk(kind: CName, actor: ref<ScriptedPuppet>) -> Void {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !this.RoadsideContext(player, actor) || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 {
      this.ClearRoadside();
      return;
    }
    if Equals(kind, n"roadside_invite") {
      this.m_roadsideChoices = true;
      this.m_roadsideUntil = this.Now() + 90.0;
      this.m_roadsideChoiceSeconds = 25.0;
      this.m_roadsideChoiceSample = 0.0;
      this.m_roadsideChoiceVisible = false;
      this.m_roadsideChoiceSeen = false;
      PHEDeps.Notify(game, "Look at Panam to reply.");
    } else if Equals(kind, n"roadside_hold") {
      this.m_roadsideHoldQueued = true;
      this.m_roadsideUntil = this.Now() + 5.0;
    } else {
      if Equals(kind, n"roadside_routes") || Equals(kind, n"roadside_after") || Equals(kind, n"roadside_blocked") {
        this.SetFactValue(n"phe_roadside_moment_done", 1);
      }
      this.ClearRoadside();
    }
  }

  public func HasSharedRoadsideNight() -> Bool {
    return this.Fact(n"phe_roadside_moment_done") > 0;
  }

  // The CET poll uses the ordinary paired-scene path and its camera/body lease.
  public func TakeRoadsideHold() -> ref<ScriptedPuppet> {
    if !this.m_roadsideHoldQueued { return null; }
    this.m_roadsideHoldQueued = false;
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let actor = PHEStandaloneCompanion.Get(game).Actor();
    if this.IsTalking() || !this.RoadsideContext(player, actor) || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 {
      this.ClearRoadside();
      return null;
    }
    this.m_roadsideHolding = true;
    this.m_roadsideUntil = this.Now() + 45.0;
    return actor;
  }

  public func OnRoadsideHoldRefused(actor: ref<ScriptedPuppet>) -> Void {
    if !this.m_roadsideHolding { return; }
    this.m_roadsideHolding = false;
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if this.IsTalking() || !this.RoadsideContext(player, actor) || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 {
      this.ClearRoadside();
      return;
    }
    this.m_roadsideUntil = this.Now() + 12.0;
    this.StartTalk(n"roadside_blocked", actor, this.RoadsideLines(n"roadside_blocked"));
  }

  public func OnRoadsideHoldReturn(id: EntityID, completed: Bool) -> Void {
    if !this.m_roadsideHolding { return; }
    this.m_roadsideHolding = false;
    let game = this.GetGameInstance();
    let actor = PHEStandaloneCompanion.Get(game).Actor();
    if !completed || !IsDefined(actor) || NotEquals(actor.GetEntityID(), id) || this.IsTalking() {
      this.ClearRoadside();
      return;
    }
    this.m_roadsideUntil = this.Now() + 12.0;
    this.m_roadsideReturned = true;
  }

  private func TickEvening(player: ref<PlayerPuppet>) -> Void {
    let invited: Int32 = this.Fact(n"phe_evening_invite_day") - 1;
    if invited < 0 {
      return;
    }
    let today: Int32 = this.Today();
    let hour: Int32 = this.Hour();
    let tonight: Bool = (today == invited && hour >= 19) || (today == invited + 1 && hour < 4);
    let over: Bool = today > invited + 1 || (today == invited + 1 && hour >= 4);
    if over {
      if this.m_eveningRaidToken > 0 {
        let grudge = this.Fact(n"phe_evening_invite_grudge") > 0;
        let promised = this.m_eveningInvitePromised;
        let finalRaidNight = PHEActivities.Get(this.GetGameInstance()).RaidCelebrationExpired(this.m_eveningRaidToken);
        this.CloseInvitation(gameJournalEntryState.Inactive, "the raid celebration did not finish tonight.");
        let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
        if IsDefined(relationship) && promised && finalRaidNight && !grudge {
          relationship.OnMissedInvitation();
        }
        if grudge {
          this.Invite(today, true);
          PHEDeps.Notify(this.GetGameInstance(), "Panam still wants to talk it out at camp tonight.");
        }
        return;
      }
      if this.Fact(n"phe_evening_attended_day") == invited + 1 {
        let keepPromised = this.m_eveningInvitePromised;
        this.Invite(today, this.Fact(n"phe_evening_invite_grudge") > 0);
        if keepPromised { this.m_eveningInvitePromised = true; }
        this.Log("V reached the camp but the evening did not finish; rescheduled for tonight without a missed-invitation penalty.");
        PHEDeps.Notify(this.GetGameInstance(), "The evening could not finish. Meet Panam at the camp tonight between 19:00 and 04:00.");
        return;
      }
      let grudgeTalk: Bool = this.Fact(n"phe_evening_invite_grudge") > 0;
      let promised: Bool = this.m_eveningInvitePromised;
      this.CloseInvitation(gameJournalEntryState.Inactive, "the evening invitation passed without V coming to the camp.");
      let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
      if IsDefined(relationship) && promised && !grudgeTalk {
        relationship.OnMissedInvitation();
      }
      return;
    }
    if !tonight { return; }
    let expected: EntityID;
    let raid = this.m_eveningRaidToken > 0;
    let activities = PHEActivities.Get(this.GetGameInstance());
    if raid {
      if !activities.RaidCelebrationPending(this.m_eveningRaidToken) { this.CancelRaidCelebration(this.m_eveningRaidToken); return; }
      expected = activities.RaidCelebrationActor(this.m_eveningRaidToken);
      if !EntityID.IsDefined(expected) || NotEquals(expected, this.m_raidDwellActor) {
        this.m_closeTicks = 0;
        this.m_raidDwellActor = expected;
      }
    }
    this.PrepareCampArrival(player, invited + 1, true, false);
    let panam: ref<ScriptedPuppet>;
    if (!raid || EntityID.IsDefined(expected)) && this.TogetherAtCamp(player, panam, expected) {
      if raid && !activities.AdmitRaidCelebrationSpeaker(this.m_eveningRaidToken, panam.GetEntityID()) { return; }
      let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
      let oweOnly = !raid && IsDefined(relationship) && relationship.OnlyMissedEveningGrudge();
      if oweOnly && (this.m_owePhase != 0 || this.m_oweDeferredNight == invited + 1 || this.WaitingForChoice()) { return; }
      if oweOnly && this.OweAssetsReady() {
        this.SetFactValue(n"phe_evening_attended_day", invited + 1);
        this.m_oweActor = panam.GetEntityID();
        this.m_owePhase = 1;
        this.m_oweOpenNight = invited + 1;
        this.StartTalk(n"owe_open", panam, PHEVoiceBank.Category(n"owe_open"));
        return;
      }
      this.SetFactValue(n"phe_evening_attended_day", invited + 1);
      let cold: Bool = this.Cold();
      if raid && !cold && this.RaidCampfireReady() {
        this.StartTalk(n"evening", panam, PHEVoiceBank.Category(n"raid_campfire"));
        return;
      }
      // A welcome line, then one of the three evening conversations in turn. With a grudge open,
      // the evening starts cold and V apologises first. That is how they make up.
      let plan: array<String>;
      let welcome: array<String> = cold ? PHEVoiceBank.Category(n"cold_meeting") : PHEVoiceBank.Category(n"evening_invite");
      if ArraySize(welcome) > 0 {
        ArrayPush(plan, welcome[RandRange(0, ArraySize(welcome))]);
      }
      if cold {
        let makeUp: array<String> = PHEVoiceBank.Category(n"makeup_talk_1");
        let m: Int32 = 0;
        while m < ArraySize(makeUp) {
          ArrayPush(plan, makeUp[m]);
          m += 1;
        }
      }
      let evenings: Int32 = this.Fact(n"phe_evenings_together");
      // The automatic meeting does not stage whiskey or glasses. Retain that
      // recorded exchange for a matched drinking scene, not this standing talk.
      let index = 1 + evenings % 2;
      let topic = index == 1 ? n"camp_stars" : n"camp_trains";
      let other = index == 1 ? n"camp_trains" : n"camp_stars";
      if !this.CampTopicFresh(topic, invited + 1) && this.CampTopicFresh(other, invited + 1) {
        index = 3 - index;
        topic = other;
      }
      let all = PHEVoiceBank.Category(index == 1 ? n"evening_talk_2" : n"evening_talk_3");
      let talk = PHEVoice.Usable(this.GetGameInstance(), all);
      let i: Int32 = 0;
      while i < ArraySize(talk) {
        ArrayPush(plan, talk[i]);
        i += 1;
      }
      // From the voice pack: married, how she sees their life, and every other evening the moment
      // she pulls V close for the night.
      if PHEPartner.IsMarried(this.GetGameInstance()) {
        this.AddLines(plan, n"married_evening");
      }
      if !cold && evenings % 2 == 0 {
        this.AddLines(plan, n"evening_love");
      }
      this.StartTalk(n"evening", panam, plan);
      if this.IsTalking() && ArraySize(talk) > 0 && ArraySize(talk) == ArraySize(all) {
        this.m_talkCampTopic = topic;
        this.m_talkCampNight = invited + 1;
      }
    } else if raid && !IsDefined(panam)
      && Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 5.0
      && this.OutOfCombat(player) && this.Now() - this.m_lastHint > 60.0
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0 {
      this.m_lastHint = this.Now();
      let hint: String;
      if PHEDeps.HasNightCityAllies() {
        hint = "Ask Panam to rejoin your squad, then meet her at the campfire.";
      } else if PHEStandaloneCompanion.Get(this.GetGameInstance()).Mode() == 1 {
        hint = "Look away from the main camp for a moment so Panam can join you at the campfire.";
      } else {
        hint = "Call Panam to resume following, then meet her at the campfire.";
      }
      PHEDeps.Notify(this.GetGameInstance(), hint);
    }
  }

  // The morning after an evening together (phe_morning_after_day holds that game day + 1), from
  // 06:00 to noon at the camp, one of the two morning conversations plays.
  private func TickMorning(player: ref<PlayerPuppet>) -> Void {
    let day: Int32 = this.Fact(n"phe_morning_after_day") - 1;
    if day < 0 {
      return;
    }
    let today: Int32 = this.Today();
    let hour: Int32 = this.Hour();
    if today > day || (today == day && hour >= 12) {
      this.CloseMorning(gameJournalEntryState.Inactive);
      this.Log("the morning after passed without a completed conversation.");
      return;
    }
    if this.CloseRetiredCampMorning() { return; }
    this.TrackMorning();
    if today == day && hour >= 6 {
      this.PrepareCampArrival(player, day + 1, true, true);
    }
    let panam: ref<ScriptedPuppet>;
    if today == day && hour >= 6 && !this.Cold() && this.TogetherAtCamp(player, panam) {
      if this.MorningCompleted(day) {
        this.CloseMorning(gameJournalEntryState.Succeeded);
      } else {
        this.StartTalk(n"morning", panam, this.MorningPlan(this.Fact(n"phe_evenings_together")), true);
      }
    }
  }

  private func MorningCompleted(day: Int32) -> Bool {
    return this.Fact(n"phe_morning_completed_day") >= day + 1;
  }

  private func TrackMorning() -> Void {
    let pending: Int32 = this.Fact(n"phe_morning_after_day");
    if pending <= 0 || this.m_morningObjectiveDay == pending { return; }
    this.m_morningObjectiveDay = pending;
    if this.m_campMorningDay != pending { this.m_morningDrops = 0; }
    this.SetEntry(PHEPartner.QuestPath(), "gameJournalQuest", gameJournalEntryState.Active);
    this.SetEntry("quests/main_quest/prologue/phe_evenings/together", "gameJournalQuestPhase", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.MorningObjectivePath(), "gameJournalQuestObjective", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.MorningObjectivePath() + "/phe_morning_marker", "gameJournalQuestMapPin", gameJournalEntryState.Active);
  }

  private func CloseMorning(state: gameJournalEntryState) -> Void {
    this.ClearCampMorningPlan();
    this.SetFactValue(n"phe_morning_after_day", 0);
    this.SetEntry(PHEPartner.MorningObjectivePath() + "/phe_morning_marker", "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
    this.SetEntry(PHEPartner.MorningObjectivePath(), "gameJournalQuestObjective", state);
    if this.Fact(n"phe_evening_invite_day") <= 0 {
      this.SetEntry("quests/main_quest/prologue/phe_evenings/together", "gameJournalQuestPhase", state);
      this.SetEntry(PHEPartner.QuestPath(), "gameJournalQuest", state);
    }
  }

  // ---------------------------------------------------------------- nights together

  // Retained for the explicit console simulation. Native bed completion uses
  // the observed controller lifecycle instead of the replaceable Apply chain.
  public func OnSleep(hours: Int32, fromBed: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if !PHEPartner.IsPartner(game) || !PHEConfig.Get(game).homeNights {
      return;
    }
    if !fromBed {
      PHELog.Trace(game, "partner", "V waited " + IntToString(hours) + " h from the menu, not in a bed.");
      return;
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let panam: ref<ScriptedPuppet> = IsDefined(player) ? this.PanamNear(player, 12.0) : null;
    if !IsDefined(panam) {
      this.Log("V slept " + IntToString(hours) + " h in a bed without Panam nearby.");
      return;
    }
    this.RecordSharedSleep(panam, hours * 60, this.GameMinute() + hours * 60, false, true);
  }

  public func BedSleepCompanion(player: ref<PlayerPuppet>) -> ref<ScriptedPuppet> {
    let game = this.GetGameInstance();
    if !IsDefined(player) || !PHEPartner.IsPartner(game) || !PHEConfig.Get(game).homeNights { return null; }
    // Observation only: a native bed scene may own the resident Panam. It must
    // not be borrowed or excluded merely because our follower yielded to it.
    let nearby = PHEDeps.NearbyPanams(game, player, 12.0);
    let candidate: ref<ScriptedPuppet>;
    let playerPosition = player.GetWorldPosition();
    for panam in nearby {
      let panamPosition = panam.GetWorldPosition();
      if !panam.IsDead() && !ScriptedPuppet.IsDefeated(panam) && !IsDefined(GetMountedVehicle(panam))
        && AbsF(playerPosition.Z - panamPosition.Z) <= 2.0 {
        if IsDefined(candidate) { return null; } // ambiguous duplicate, never guess
        candidate = panam;
      }
    }
    return candidate;
  }

  public static func SharedBedSleepMinutes(elapsed: Float) -> Int32 {
    // Round only the sub-minute alignment at the selected target. A quarter-hour
    // skip or ordinary real-time passage does not become a shared night.
    let minutes = FloorF(elapsed / 60.0 + 0.5);
    return minutes >= 60 && minutes <= 1441 ? minutes : 0;
  }

  public func CompleteBedSleep(player: ref<PlayerPuppet>, recorded: ref<ScriptedPuppet>, elapsed: Float) -> Bool {
    let minutes = PHEPartner.SharedBedSleepMinutes(elapsed);
    let current = this.BedSleepCompanion(player);
    if minutes == 0 || !IsDefined(recorded) || !IsDefined(current)
      || NotEquals(current, recorded) || NotEquals(current.GetEntityID(), recorded.GetEntityID()) { return false; }
    let game = this.GetGameInstance();
    let owner = PHEStandaloneCompanion.Get(game);
    let sharedNight = true;
    if Equals(owner.Actor(), recorded) && (PHEHomeArea.NearNativeBed(player) || PHEActivities.AtHome(player)) {
      sharedNight = PHEHomeArea.Get(game).SharesBedFloor(player, recorded);
    }
    this.RecordSharedSleep(recorded, minutes, this.GameMinute(), true, sharedNight);
    return true;
  }

  private func RecordSharedSleep(panam: ref<ScriptedPuppet>, minutes: Int32, wakeAt: Int32, nativeBed: Bool, sharedNight: Bool) -> Void {
    let game = this.GetGameInstance();
    if nativeBed { PHEActivities.Get(game).OnBedSleep(GetPlayer(game), panam, wakeAt); }
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    let cold: Bool = IsDefined(relationship) && relationship.IsCold();
    let prefix = "native bed sleep confirmed: ";
    if !nativeBed { prefix = "simulated bed sleep: "; }
    let message = prefix + "V slept " + IntToString(minutes / 60) + " h " + IntToString(minutes % 60) + " min";
    if sharedNight {
      message += " next to Panam";
      if cold { message += ", but she is still cold, so there is no morning talk"; }
    }
    if !sharedNight {
      message += ". Shared-night credit requires Panam on the connected H10 floor";
    }
    this.Log(message + ".");
    let wakeDay = wakeAt / 1440 + 1;
    if sharedNight && IsDefined(relationship) && this.Fact(n"phe_shared_sleep_reward_day") < wakeDay {
      this.SetFactValue(n"phe_shared_sleep_reward_day", wakeDay);
      relationship.OnSleptTogether();
    }
    this.m_pendingWakeNeedsFloorCredit = nativeBed && !sharedNight;
    if !cold && !this.MorningCompleted(wakeAt / 1440) {
      this.m_pendingWake = true;
      this.m_pendingWakeActor = panam.GetEntityID();
      this.m_pendingWakeMinute = wakeAt;
      this.m_wakeTogether = true;
      this.m_wakeSpeaker = panam;
      this.m_h10WakeBlockedLogged = false;
      this.m_wakeAtMinute = wakeAt;
      this.m_wakeUntil = 0.0;
      this.m_h10WakeLookTicks = 0;
    }
  }

  private func ClearWake() -> Void {
    this.m_pendingWake = false;
    this.m_pendingWakeActor = new EntityID();
    this.m_pendingWakeMinute = 0;
    this.m_pendingWakeNeedsFloorCredit = false;
    this.m_wakeTogether = false;
    this.m_wakeSpeaker = null;
    this.m_h10WakeBlockedLogged = false;
    this.m_wakeUntil = 0.0;
    this.m_h10WakeLookTicks = 0;
  }

  private func AbandonWake(day: Int32) -> Void {
    this.ClearWake();
    PHEActivities.Get(this.GetGameInstance()).OnMorningAbandoned(day);
  }

  public func HasPendingSharedWake() -> Bool {
    return this.m_pendingWake;
  }

  public func CompletedSharedMorningToday() -> Bool {
    return this.MorningCompleted(this.Today());
  }

  private func WaitForH10WakeLook(panam: ref<ScriptedPuppet>) -> Bool {
    // TickWake runs once per companion tick, roughly once per second.
    // Only an eligible wake can consume this short presentation grace.
    if this.m_h10WakeLookTicks >= 7 { return false; }
    let camera = GameInstance.GetCameraSystem(this.GetGameInstance());
    let view: Transform;
    if !IsDefined(camera) || !camera.GetActiveCameraWorldTransform(view) { return false; }
    let head = panam.GetWorldPosition();
    head.Z += 1.50;
    let offset = head - Transform.GetPosition(view);
    if Vector4.Length(offset) <= 0.10
      || Vector4.Dot(Vector4.Normalize(offset), camera.GetActiveCameraForward()) > 0.65 { return false; }
    if this.m_h10WakeLookTicks == 0 {
      PHELog.Trace(this.GetGameInstance(), "sleep", "H10 morning: waiting briefly for V to look toward Panam.");
    }
    this.m_h10WakeLookTicks += 1;
    return true;
  }

  // After a night together, she starts a morning conversation once the skip is over, the menu
  // and the bed scene have closed and V is free, if it is morning (05:00 to noon). She waits up to
  // two minutes of free gameplay; a native activity cannot consume the grace.
  private func TickWake(player: ref<PlayerPuppet>) -> Void {
    if !this.m_wakeTogether || ArraySize(this.m_talk) > 0 {
      return;
    }
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    let busy: Bool = !this.OutOfCombat(player) || (IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0);
    let minute = this.GameMinute();
    if minute < this.m_wakeAtMinute - 5 {
      return;
    }
    let today = this.Today();
    let hour: Int32 = this.Hour();
    let wakeHour: Int32 = (this.m_wakeAtMinute % 1440) / 60;
    if today != this.m_wakeAtMinute / 1440 || hour < 5 || hour >= 12
      || wakeHour < 5 || wakeHour >= 12 || this.Cold() || this.MorningCompleted(this.Today()) {
      this.AbandonWake(this.m_wakeAtMinute / 1440 + 1);
      this.Log("The shared morning has passed or Panam wants space; no morning talk starts.");
      return;
    }
    if busy { this.m_wakeUntil = 0.0; return; }
    let now = this.Now();
    if this.m_wakeUntil <= 0.0 { this.m_wakeUntil = now + 120.0; }
    if now > this.m_wakeUntil {
      this.AbandonWake(this.m_wakeAtMinute / 1440 + 1);
      this.Log("the wake-up conversation could not start within its safe-context window; closed without a morning reward.");
      return;
    }
    let panam: ref<ScriptedPuppet> = this.m_wakeSpeaker;
    if !IsDefined(panam) && EntityID.IsDefined(this.m_pendingWakeActor) {
      panam = GameInstance.FindEntityByID(this.GetGameInstance(), this.m_pendingWakeActor) as ScriptedPuppet;
    }
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    if owner.PrepareH10Wake(player, panam, this.m_pendingWakeActor, this.m_wakeAtMinute) { return; }
    if !IsDefined(panam) || panam.IsDead() || !this.ReadyToTalk(panam)
      || Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 6.0 {
      // Native sleep ownership can end with the resident remaining in her own
      // quest. Only our exact provider may take over the PHE morning dialogue.
      let state: String;
      panam = PHEDeps.FindPanam(state);
    }
    if !IsDefined(panam) || !this.ReadyToTalk(panam)
      || Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 6.0 {
      return;
    }
    let game = this.GetGameInstance();
    let homeWake = PHEActivities.Get(game).HasH10BedWake(this.Today() + 1, this.m_pendingWakeActor);
    if homeWake || PHEActivities.AtHome(player) {
      let blocked = PHEHomeArea.Get(game).WakeRoomBlockReason(player, panam);
      if StrLen(blocked) > 0 {
        // Keep the wake pending while Follow or recovery settles.
        if !this.m_h10WakeBlockedLogged {
          this.m_h10WakeBlockedLogged = true;
          PHELog.Trace(game, "sleep", "H10 morning dialogue waiting: " + blocked + ".");
        }
        return;
      }
      // Leave room for seven eligible ticks and the following start tick.
      // In the final in-game minute, deliver as soon as the speaker is ready.
      if now + 8.0 < this.m_wakeUntil && minute < today * 1440 + 11 * 60 + 59
        && Equals(panam.GetEntityID(), this.m_pendingWakeActor) && Equals(owner.Actor(), panam)
        && this.WaitForH10WakeLook(panam) { return; }
    }
    let mornings: Int32 = this.Fact(n"phe_mornings_together");
    let pending: Int32 = this.Fact(n"phe_morning_after_day");
    let campMorning: Bool = pending > 0 && this.Today() == pending - 1 && this.Hour() >= 6 && this.Hour() < 12
      && Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 5.0;
    this.StartTalk(n"morning", panam, this.MorningPlan(mornings), campMorning);
  }

  // Waking up together from the voice pack ("Good morning, beautiful."), then one of her recorded
  // morning conversations.
  private func MorningPlan(index: Int32) -> array<String> {
    let plan: array<String>;
    this.AddLines(plan, index % 2 == 0 ? n"morning_love_1" : n"morning_love_2");
    let talk: array<String> = this.Conversation(n"morning", index % 2);
    let i: Int32 = 0;
    while i < ArraySize(talk) {
      ArrayPush(plan, talk[i]);
      i += 1;
    }
    return plan;
  }

  // After a scene kiss or hug she can reply once the companion is back next to V
  // (within 15 seconds). Rapid scenes leave room for a quiet moment between replies.
  public func AfterAffection() -> Void {
    if this.Now() < this.m_affectionTalkNextAt {
      this.m_affectionTalkUntil = 0.0;
      return;
    }
    this.m_affectionTalkUntil = this.Now() + 15.0;
  }

  private func TickAfterAffection(player: ref<PlayerPuppet>) -> Void {
    if this.m_affectionTalkUntil <= 0.0 {
      return;
    }
    if this.Now() < this.m_affectionTalkNextAt {
      this.m_affectionTalkUntil = 0.0;
      return;
    }
    let facts: ref<QuestsSystem> = GameInstance.GetQuestsSystem(this.GetGameInstance());
    if facts.GetFact(n"phe_affection_request") > 0 || facts.GetFact(n"phe_affection_running") > 0 || facts.GetFact(n"phe_affection_return") > 0 {
      return;
    }
    if this.Now() > this.m_affectionTalkUntil {
      this.m_affectionTalkUntil = 0.0;
      PHELog.Trace(this.GetGameInstance(), "partner", "no affection talk after the moment: Panam was not within 3 m of V in time.");
      return;
    }
    let panam: ref<ScriptedPuppet> = this.PanamNear(player, 3.0);
    if IsDefined(panam) && this.StartAffection(panam) {
      this.m_affectionTalkUntil = 0.0;
    }
  }

  // True while one of the recorded conversations is running.
  public func IsTalking() -> Bool {
    return ArraySize(this.m_talk) > 0;
  }

  public func ReservesChoiceActor(actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !this.WaitingForChoice() || !IsDefined(actor) || !actor.IsAttached()
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor) || NPCPuppet.IsInCombat(actor)
      || !IsDefined(player) || player.IsInCombat()
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 10.0 { return false; }
    let id = actor.GetEntityID();
    if this.WaitingForOweChoice() && (!EntityID.IsDefined(this.m_oweActor) || Equals(id, this.m_oweActor)) { return true; }
    if this.WaitingForRoadsideChoice() && IsDefined(this.m_roadside) && this.m_roadside.IsOriginalActor(actor) { return true; }
    if this.HasJobReplyPage(player) && Equals(id, this.m_jobTalkActor) { return true; }
    let activities = PHEActivities.Get(game);
    return IsDefined(activities) && activities.ReservesChoiceActor(id);
  }

  public func WantsConversationHold(actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(actor) || !IsDefined(player)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor)) { return false; }
    if this.ReservesChoiceActor(actor) { return true; }
    return this.ReservesConversationActor(actor)
      && !PHEActivities.Get(game).BeforeWeGoFollowV(this.m_activityToken);
  }

  // Keep this exact speaker through the quiet gaps between confirmed lines.
  // The controller may ignore only distant resident proximity for this intent;
  // calls, native dialogue, combat and story ownership still take priority.
  public func ReservesConversationActor(actor: ref<ScriptedPuppet>) -> Bool {
    let original: ref<ScriptedPuppet> = this.m_talkSpeaker;
    let player = GetPlayer(this.GetGameInstance());
    return this.IsTalking() && IsNameValid(this.m_talkKind) && IsDefined(actor) && IsDefined(original)
      && Equals(actor, original) && Equals(actor.GetEntityID(), original.GetEntityID()) && actor.IsAttached()
      && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor) && !NPCPuppet.IsInCombat(actor)
      && IsDefined(player) && !player.IsInCombat()
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 10.0;
  }

  // A finished affectionate moment gets a warm reply, rather than an invitation
  // to begin another moment or an unrelated fragment of a quest conversation.
  public func StartAffection(panam: ref<ScriptedPuppet>) -> Bool {
    if ArraySize(this.m_talk) > 0 || this.Cold() {
      return false;
    }
    let pack: Bool = PHEConfig.Get(this.GetGameInstance()).packLines;
    let first: Int32 = pack ? 0 : 3;
    let count: Int32 = pack ? 3 : 2;
    let previous: Int32 = this.m_lastAffectionResponse - first;
    let index: Int32;
    if previous >= 0 && previous < count {
      // Draw from the remaining choices without rerolling or biasing a neighbor.
      index = RandRange(0, count - 1);
      if index >= previous {
        index += 1;
      }
    } else {
      index = RandRange(0, count);
    }
    index += first;
    let all: array<String> = PHEVoiceBank.Category(PHEPartner.AffectionResponse(index));
    let lines: array<String> = PHEVoice.Usable(this.GetGameInstance(), all);
    if ArraySize(lines) == 0 {
      return false;
    }
    this.StartTalk(n"affection", panam, lines);
    if ArraySize(this.m_talk) == 0 {
      return false;
    }
    this.m_pendingAffectionResponse = index;
    this.m_affectionTalkNextAt = this.Now() + 90.0;
    return true;
  }

  private static func AffectionResponse(index: Int32) -> CName {
    if index == 0 { return n"affection_response_love"; }
    if index == 1 { return n"affection_response_tease"; }
    if index == 2 { return n"affection_response_mine"; }
    if index == 3 { return n"affection_response_needed"; }
    return n"affection_response_together";
  }

  // The recorded conversations of one kind, by number. Each is a voice category in the selection
  // (evening_talk_1 to 3, morning_talk_1 and 2, affection_talk_1 to 5) holding her and V's lines in
  // the order they were recorded.
  private func Conversation(kind: CName, index: Int32) -> array<String> {
    let lines: array<String> = PHEVoiceBank.Category(StringToName(NameToString(kind) + "_talk_" + IntToString(index + 1)));
    return PHEVoice.Usable(this.GetGameInstance(), lines);
  }

  // Lines of the owner's voice pack added to a conversation, in their order, when the switch is
  // on (Usable leaves them out otherwise).
  private func AddLines(out plan: array<String>, category: CName) -> Void {
    let all: array<String> = PHEVoiceBank.Category(category);
    let lines: array<String> = PHEVoice.Usable(this.GetGameInstance(), all);
    let i: Int32 = 0;
    while i < ArraySize(lines) {
      ArrayPush(plan, lines[i]);
      i += 1;
    }
  }

  // Any Panam close to V: the companion, or the camp's own Panam if she is not following V.
  private func PanamNear(player: ref<PlayerPuppet>, range: Float, opt expected: EntityID) -> ref<ScriptedPuppet> {
    // Conversations always use the provider's exact actor. A camp resident is
    // never silently selected for audio without the matching native animation.
    if EntityID.IsDefined(expected) || !PHEDeps.HasNightCityAllies() {
      let state: String;
      let actor = PHEDeps.FindPanam(state);
      if IsDefined(actor) && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= range
        && (!EntityID.IsDefined(expected) || Equals(actor.GetEntityID(), expected))
        && PHEVoice.AvailablePanam(this.GetGameInstance(), actor) { return actor; }
      return null;
    }
    let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(this.GetGameInstance(), player, range);
    let i: Int32 = 0;
    while i < ArraySize(found) {
      let actor = found[i];
      if PHEVoice.AvailablePanam(this.GetGameInstance(), actor) {
        return actor;
      }
      i += 1;
    }
    return null;
  }

  private func StartTalk(kind: CName, panam: ref<ScriptedPuppet>, lines: array<String>, opt campMorning: Bool) -> Void {
    if !IsDefined(panam) { return; }
    if campMorning && !this.PrepareCampMorning(panam, lines) { return; }
    this.m_activityToken = 0;
    this.m_talkRaidToken = Equals(kind, n"evening") ? this.m_eveningRaidToken : 0;
    if Equals(kind, n"morning") { this.m_wakeTogether = false; }
    this.m_talkFulfillsCampMorning = campMorning;
    this.m_talkDay = Equals(kind, n"morning") ? this.Today() + 1 : this.Fact(n"phe_evening_invite_day");
    if !campMorning { this.m_talk = lines; }
    this.m_talkKind = kind;
    this.m_talkCampTopic = n"";
    this.m_talkCampNight = 0;
    this.m_talkingAboutJob = 0;
    this.m_talkJobTopic = n"";
    this.m_talkSpeaker = panam;
    this.m_talkActor = panam.GetEntityID();
    this.m_preTalkTurnActor = new EntityID();
    this.m_preTalkTurnUntil = 0.0;
    this.m_talkAwaySince = 0.0;
    this.m_lineStarted = false;
    this.Log("a " + NameToString(kind) + " conversation with Panam starts (" + IntToString(ArraySize(this.m_talk)) + " lines).");
    if ArraySize(this.m_talk) == 0 {
      this.DropTalk("there are no usable lines");
    }
  }

  // Interrupted conversations leave the invitation open for another try and grant no relationship
  // rewards. In particular, meeting her without finishing the apology must not clear her grudges.
  private func DropTalk(reason: String, opt nativeYield: Bool) -> Void {
    let activityToken = this.m_activityToken;
    this.m_activityToken = 0;
    this.m_talkRaidToken = 0;
    let campMorning: Bool = this.m_talkFulfillsCampMorning;
    this.m_talkFulfillsCampMorning = false;
    let kind: CName = this.m_talkKind;
    let talkDay = this.m_talkDay;
    let jobScene = this.m_playingJobScene > 0;
    if jobScene && this.m_playingJobScene == this.m_jobTalkSequence {
      if !nativeYield { this.m_jobTalkFailures += 1; }
      this.m_jobTalkRetryAt = this.Now() + 3.0;
    }
    this.m_playingJobScene = 0;
    if PHEPartner.IsRoadsideTalk(kind) { this.ClearRoadside(); }
    this.m_talkCampTopic = n"";
    this.m_talkCampNight = 0;
    this.m_talkingAboutJob = 0;
    this.m_talkJobTopic = n"";
    PHELog.Warn(this.GetGameInstance(), "partner", "the " + NameToString(kind) + " conversation stopped early: " + reason + ".");
    if this.m_lineStarted {
      PHEVoice.Get(this.GetGameInstance()).Cancel(this.m_lineRequest, jobScene && nativeYield);
    }
    ArrayClear(this.m_talk);
    this.m_talkKind = n"";
    this.m_talkSpeaker = null;
    this.m_talkActor = new EntityID();
    this.m_preTalkTurnActor = new EntityID();
    this.m_preTalkTurnUntil = 0.0;
    this.m_talkDay = 0;
    this.m_lineStarted = false;
    this.m_pendingAffectionResponse = -1;
    this.m_closeTicks = 0;
    if activityToken > 0 { PHEActivities.Get(this.GetGameInstance()).OnTalkStopped(activityToken); }
    if nativeYield && campMorning && talkDay == this.m_campMorningDay {
      this.ClearWake();
      this.Log("the camp morning paused for native ownership; its unheard lines remain with the original actor and day.");
      return;
    }
    if Equals(kind, n"owe_open") {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweOpenNight = 0;
    }
    if Equals(kind, n"owe_accept") {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweOpenNight = 0;
      this.CloseOweJournal();
    }
    if Equals(kind, n"owe_defer") {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweDeferredNight = 0;
      this.m_oweOpenNight = 0;
      this.CloseOweJournal();
    }
    if Equals(kind, n"owe_resolve") {
      this.m_owePhase = 4;
    }
    // A dropped evening may start again while V stays with her, but after the second drop the
    // invitation is closed, so a line that keeps failing can never restart the conversation all
    // night. It closes without the evening's reward: no evening counted, no morning after, and an
    // open grudge stays open, because the conversation (and any apology) never finished.
    if Equals(kind, n"evening") {
      this.m_eveningDrops += 1;
      if this.m_eveningDrops >= 2 {
        this.CloseInvitation(gameJournalEntryState.Inactive, "the evening conversation stopped twice, so tonight's invitation is closed without counting the evening.");
      }
    } else if Equals(kind, n"morning") && campMorning && this.Fact(n"phe_morning_after_day") > 0 {
      this.ClearWake();
      this.m_morningDrops += 1;
      if this.m_morningDrops >= 2 {
        this.CloseMorning(gameJournalEntryState.Inactive);
        this.Log("the morning conversation stopped twice; closed without counting a morning together.");
      }
    } else if Equals(kind, n"morning") {
      // An explicitly failed/cancelled home conversation must not resurrect
      // solely because the player later reloads. Camp retries use their quest.
      this.AbandonWake(talkDay);
    }
  }

  // What a finished conversation leaves behind: an evening closes its invitation and sets up the
  // morning after.
  private func FinishTalk() -> Void {
    let activityToken = this.m_activityToken;
    this.m_activityToken = 0;
    let campMorning: Bool = this.m_talkFulfillsCampMorning;
    this.m_talkFulfillsCampMorning = false;
    let kind: CName = this.m_talkKind;
    let speaker: ref<ScriptedPuppet> = this.m_talkSpeaker;
    let talkDay = this.m_talkDay;
    let raidToken = this.m_talkRaidToken == this.m_eveningRaidToken ? this.m_talkRaidToken : 0;
    let talkActor = this.m_talkActor;
    if this.m_playingJobScene > 0 && this.m_playingJobScene == this.m_jobTalkSequence {
      if this.m_jobTalkPhase == 0 {
        this.m_jobTalkPhase = 1;
        this.m_jobTalkCursor = 0;
        this.Log("Panam offered two replies about shared job " + IntToString(this.m_jobTalkSequence) + ".");
      } else {
        this.m_lastDiscussedJob = this.m_jobTalkSequence;
        this.Log("Panam and V finished the debrief about shared job " + IntToString(this.m_jobTalkSequence) + ".");
      }
      this.m_jobTalkFailures = 0;
    }
    this.m_playingJobScene = 0;
    if Equals(this.m_talkCampTopic, n"camp_stars") { this.m_starsHeardNight = this.m_talkCampNight; }
    if Equals(this.m_talkCampTopic, n"camp_trains") { this.m_trainsHeardNight = this.m_talkCampNight; }
    if Equals(kind, n"casual_chat") && this.m_talkCampNight > 0 { this.m_lastCasualChatNight = this.m_talkCampNight; }
    if Equals(kind, n"casual_chat") && this.m_talkingAboutJob > 0 {
      this.m_lastDiscussedJob = this.m_talkingAboutJob;
      this.m_lastJobTopic = this.m_talkJobTopic;
      this.m_lastJobTopicMinute = this.GameMinute();
    }
    this.m_talkingAboutJob = 0;
    this.m_talkJobTopic = n"";
    this.m_talkCampTopic = n"";
    this.m_talkCampNight = 0;
    this.m_talkRaidToken = 0;
    if Equals(kind, n"affection") && this.m_pendingAffectionResponse >= 0 {
      this.m_lastAffectionResponse = this.m_pendingAffectionResponse;
    }
    this.m_pendingAffectionResponse = -1;
    ArrayClear(this.m_talk);
    this.m_talkKind = n"";
    this.m_talkSpeaker = null;
    this.m_talkActor = new EntityID();
    this.m_preTalkTurnActor = new EntityID();
    this.m_preTalkTurnUntil = 0.0;
    this.m_talkDay = 0;
    this.m_lineStarted = false;
    if PHEPartner.IsRoadsideTalk(kind) {
      this.Log("the " + NameToString(kind) + " conversation is done.");
      this.FinishRoadsideTalk(kind, speaker);
      return;
    }
    if Equals(kind, n"evening") {
      let evenings: Int32 = this.Fact(n"phe_evenings_together") + 1;
      this.SetFactValue(n"phe_evenings_together", evenings);
      // Invitation stores the evening's day+1, which is the actual next
      // morning's day. Finishing after04:00 must not shift it to tomorrow.
      let morning: Int32 = talkDay > 0 ? talkDay : this.Hour() < 4 ? this.Today() : this.Today() + 1;
      this.SetFactValue(n"phe_morning_after_day", morning + 1);
      this.SetFactValue(n"phe_morning_arrival_requested_day", 0);
      this.CloseInvitation(gameJournalEntryState.Succeeded, "the evening together is done (" + IntToString(evenings) + " so far). The morning after is game day " + IntToString(morning) + ".");
      this.TrackMorning();
      PHEDeps.Notify(this.GetGameInstance(), "Rest, then spend the morning with Panam at camp between 06:00 and 12:00.");
      let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
      if IsDefined(relationship) {
        relationship.OnEveningTogether();
      }
      if raidToken > 0 { PHEActivities.Get(this.GetGameInstance()).OnCampEveningCompleted(raidToken, talkActor); }
    } else if Equals(kind, n"morning") {
      let bedActor = this.m_pendingWakeActor;
      let bedDay = this.m_pendingWakeMinute / 1440 + 1;
      let needsFloorCredit = this.m_pendingWakeNeedsFloorCredit;
      let matchedBed = !campMorning && this.m_pendingWake && talkDay == bedDay && Equals(talkActor, bedActor);
      this.ClearWake();
      if campMorning && this.Fact(n"phe_morning_after_day") > 0 { this.CloseMorning(gameJournalEntryState.Succeeded); }
      let completedDay = talkDay > 0 ? talkDay : this.Today() + 1;
      if this.Fact(n"phe_morning_completed_day") < completedDay {
        this.SetFactValue(n"phe_morning_completed_day", completedDay);
        this.SetFactValue(n"phe_mornings_together", this.Fact(n"phe_mornings_together") + 1);
        let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
        if IsDefined(relationship) { relationship.OnMorningTogether(); }
      }
      if matchedBed && needsFloorCredit && this.Fact(n"phe_shared_sleep_reward_day") < bedDay {
        let bedPuppet = GameInstance.FindEntityByID(this.GetGameInstance(), bedActor) as ScriptedPuppet;
        if IsDefined(bedPuppet) && PHEHomeArea.Get(this.GetGameInstance()).ActorSharesH10BedFloor(GetPlayer(this.GetGameInstance()), bedPuppet) {
          this.SetFactValue(n"phe_shared_sleep_reward_day", bedDay);
          let floorRel: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
          if IsDefined(floorRel) { floorRel.OnSleptTogether(); }
        }
      }
      this.Log("the morning conversation is done.");
      let activities = PHEActivities.Get(this.GetGameInstance());
      activities.OnMorningCompleted(completedDay);
      if matchedBed { activities.ArmBeforeWeGo(completedDay, talkActor); }
      if campMorning { activities.ArmCampBeforeWeGo(completedDay, talkActor); }
    } else if Equals(kind, n"owe_open") {
      this.m_owePhase = 2;
      this.m_oweChoiceUntil = this.Now() + 90.0;
      this.CloseOweJournal();
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other", "gameJournalQuest", gameJournalEntryState.Active);
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together", "gameJournalQuestPhase", gameJournalEntryState.Active);
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/talk", "gameJournalQuestObjective", gameJournalEntryState.Active);
      PHEDeps.Notify(this.GetGameInstance(), "Look at Panam to respond.");
    } else if Equals(kind, n"owe_accept") {
      let earliestDay: Int32 = this.Hour() < 4 ? this.Today() : this.Today() + 1;
      this.m_owePhase = 4;
      this.m_oweOpenNight = 0;
      this.m_oweDeferredNight = 0;
      this.m_oweReadyDay = earliestDay + 1;
      this.m_oweDeadlineDay = earliestDay + 4;
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/talk", "gameJournalQuestObjective", gameJournalEntryState.Succeeded);
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/followup", "gameJournalQuestObjective", gameJournalEntryState.Active);
      if this.Fact(n"phe_evening_invite_day") > 0 {
        this.CloseInvitation(gameJournalEntryState.Inactive, "Panam gave V a chance to keep his word at camp before dark.");
      }
      this.Log("V promised to come back to camp before dark so they can clear the air.");
    } else if Equals(kind, n"owe_defer") {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweOpenNight = 0;
      this.CloseOweJournal();
      this.Log("V asked for a minute before settling the missed evening.");
    } else if Equals(kind, n"owe_resolve") {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweReadyDay = 0;
      this.m_oweDeadlineDay = 0;
      this.m_oweDeferredNight = 0;
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other/together/followup", "gameJournalQuestObjective", gameJournalEntryState.Succeeded);
      this.SetEntry("quests/main_quest/prologue/phe_owe_each_other", "gameJournalQuest", gameJournalEntryState.Succeeded);
      if this.Fact(n"phe_evening_invite_day") > 0 {
        this.CloseInvitation(gameJournalEntryState.Succeeded, "V kept his word at camp before dark.");
      }
      let rel: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
      if IsDefined(rel) { rel.ResolveMissedEveningFollowUp(); }
      this.Log("Panam and V settled their missed-evening grievance at camp.");
    } else {
      this.Log("the " + NameToString(kind) + " conversation is done.");
    }
    if activityToken > 0 { PHEActivities.Get(this.GetGameInstance()).OnTalkCompleted(activityToken); }
  }

  private func WaitForTalkContext(timeoutReason: String) -> Void {
    let now = this.Now();
    if this.m_talkAwaySince <= 0.0 {
      this.m_talkAwaySince = now;
      return;
    }
    if now - this.m_talkAwaySince > 60.0 { this.DropTalk(timeoutReason); }
  }

  private func YieldTalkBetweenLines(player: ref<PlayerPuppet>, companion: ref<PHECompanion>) -> Bool {
    if !IsDefined(companion) { return false; }
    let reason = companion.QuietReason(player);
    if StrLen(reason) == 0 { return false; }
    if PHEPartner.IsRoadsideTalk(this.m_talkKind) {
      this.DropTalk("native activity took priority at the roadside stop");
      return true;
    }
    if NotEquals(this.m_talkKind, n"casual_chat") { return true; }
    if PHECompanion.IsMenuOrPhoneReason(reason) {
      this.WaitForTalkContext("the menu or call remained open for a minute");
      return true;
    }
    this.DropTalk("native activity took priority");
    return true;
  }

  // Speaks the conversation line by line. Her lines come from the Panam V found, V's replies from
  // V. Every line must be confirmed; a failed or interrupted line cancels the conversation rather
  // than granting the rewards for an unheard exchange. She waits while V steps away or is busy.
  private func SpeakTalk(player: ref<PlayerPuppet>) -> Void {
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    let config = PHEConfig.Get(this.GetGameInstance());
    if this.m_talkFulfillsCampMorning && (!config.partnerEvenings || !Equals(config.packLines, this.m_campMorningPack)) {
      this.DropTalk("the camp morning voice settings changed");
      if this.Fact(n"phe_morning_after_day") > 0 { this.CloseMorning(gameJournalEntryState.Inactive); }
      return;
    }
    let original: ref<ScriptedPuppet> = this.m_talkSpeaker;
    let preemption = PHECompanion.Get(this.GetGameInstance());
    if this.m_playingJobScene > 0 && !this.JobScenePlayingContext(player, original) {
      this.PauseJobScene(voice);
      return;
    }
    if this.m_talkFulfillsCampMorning && this.m_talkDay == this.m_campMorningDay
      && (PHEStandaloneCompanion.Get(this.GetGameInstance()).DefersPartnerTalk(this.m_campMorningActor)
        || StrLen(preemption.ExternalActivityReason()) > 0 || StrLen(preemption.NativePanamActivityReason(player)) > 0
        || player.IsInCombat() || IsDefined(original) && NPCPuppet.IsInCombat(original)) {
      // Drop only the transient presentation. The persistent exact plan/cursor
      // resumes through normal camp readiness, never through a native takeover.
      this.PauseCampMorning(voice);
      return;
    }
    if this.m_activityToken > 0 && !PHEActivities.Get(this.GetGameInstance()).TalkContext(this.m_activityToken, player, this.m_talkSpeaker) {
      if this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest && voice.IsBusy() {
        voice.Cancel(this.m_lineRequest, true);
        this.m_lineStarted = false;
      }
      if this.m_talkAwaySince <= 0.0 { this.m_talkAwaySince = this.Now(); }
      else if this.Now() - this.m_talkAwaySince > 60.0 { this.DropTalk("the shared plan's location or original actor is unavailable"); }
      return;
    }
    // V's replies have V as their audio source, so voice validation alone
    // cannot notice that the conversation's Panam was replaced or detached.
    // Keep the protected camp-yield checkpoint above this check, but require
    // the original live conversation actor before consuming any other line.
    let roadside = PHEPartner.IsRoadsideTalk(this.m_talkKind);
    if !this.TalkActorAvailable() {
      this.DropTalk("the conversation's original Panam left the world");
      return;
    }
    if roadside && !this.RoadsideContext(player, original) {
      this.DropTalk("the original roadside stop is no longer available");
      return;
    }
    // Post-job scenes already passed their checkpoint-aware playback guard above.
    if this.m_playingJobScene <= 0 && Equals(this.m_talkKind, n"casual_chat") && (!this.CasualTalkPair(player, original)
      || this.Cold() || !config.partnerTalk || !config.everydayTalk || !config.companionVoice
      || this.m_talkingAboutJob > 0 && !config.partnerJobs
      || PHEActivities.Get(this.GetGameInstance()).Active() || !this.OutOfCombat(player)
      || NPCPuppet.IsInCombat(original)) {
      this.DropTalk("the optional conversation lost its context");
      return;
    }
    if !this.OutOfCombat(player) {
      if this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest && voice.IsBusy() {
        voice.Cancel(this.m_lineRequest);
        this.m_lineStarted = false; // retain this line for a quiet retry
      }
      return;
    }
    if voice.IsBusy() {
      return;
    }
    if this.m_lineStarted && voice.RetryAfterNativeUI(this.m_lineRequest) {
      if roadside { this.DropTalk("a menu or call interrupted the roadside conversation"); return; }
      this.m_lineStarted = false;
    }
    if this.m_lineStarted {
      this.m_lineStarted = false;
      if voice.OutcomeOf(this.m_lineRequest) <= 0 {
        this.DropTalk("a line did not play to its end");
        return;
      }
      if !this.CheckpointCampMorningLine() {
        this.DropTalk("the saved camp morning line no longer matches its original plan");
        return;
      }
      if !this.CheckpointJobSceneLine() {
        this.DropTalk("the saved job dialogue line no longer matches its original reply");
        return;
      }
      if this.m_activityToken > 0 { PHEActivities.Get(this.GetGameInstance()).OnTalkLine(this.m_activityToken); }
      ArrayErase(this.m_talk, 0);
      if ArraySize(this.m_talk) == 0 {
        this.FinishTalk();
        return;
      }
    }
    if this.YieldTalkBetweenLines(player, preemption) { return; }
    // She waits up to a minute for V to come back to her. If her puppet is gone (despawned, or
    // Night City Allies spawned a new one) or V stays away, the conversation is dropped, so it can
    // never keep her other lines silent.
    let panam: ref<ScriptedPuppet> = this.m_talkSpeaker;
    if !IsDefined(panam) || panam.IsDead() || ScriptedPuppet.IsDefeated(panam) {
      this.DropTalk("Panam is no longer there");
      return;
    }
    let keepFollowing = PHEActivities.Get(this.GetGameInstance()).BeforeWeGoFollowV(this.m_activityToken);
    if Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 10.0
      || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(panam.GetEntityID())
      || !this.ReadyToTalk(panam, keepFollowing) {
      this.WaitForTalkContext("the conversation's Panam remained unavailable for a minute");
      return;
    }
    this.m_talkAwaySince = 0.0;
    let line: String = this.m_talk[0];
    let speaker: ref<GameObject> = PHEVoice.IsVLine(line) ? player : panam;
    if !PHEVoice.IsVLine(line) && !keepFollowing && config.partnerPresentation {
      let provider = PHEStandaloneCompanion.Get(this.GetGameInstance());
      if provider.UsesStandalone() && provider.EnsureDialogueFacing(player, panam, this.m_preTalkTurnActor, this.m_preTalkTurnUntil) {
        return;
      }
    }
    this.m_preTalkTurnActor = new EntityID();
    this.m_preTalkTurnUntil = 0.0;
    if voice.Say(speaker, line, StringToName("partner_" + NameToString(this.m_talkKind)), keepFollowing) {
      this.m_lineStarted = true;
      this.m_lineRequest = voice.CurrentRequest();
    } else {
      // A native activity can become visible between admission and submission.
      // Keep the unheard line; a quiet refusal is not an audio-failure attempt.
      if StrLen(preemption.QuietReason(player)) > 0 { return; }
      this.DropTalk("a line could not be started");
    }
  }

  private func ReadyToTalk(panam: ref<ScriptedPuppet>, opt keepFollowing: Bool) -> Bool {
    return PHEVoice.AvailablePanam(this.GetGameInstance(), panam)
      && !PHEStandaloneCompanion.Get(this.GetGameInstance()).DefersPartnerTalk(panam.GetEntityID())
      && (keepFollowing || !PHEConfig.Get(this.GetGameInstance()).partnerPresentation
        || PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(panam));
  }

  private func TalkActorAvailable() -> Bool {
    let actor: ref<ScriptedPuppet> = this.m_talkSpeaker;
    return IsDefined(actor) && actor.IsAttached() && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor)
      && Equals(actor.GetEntityID(), this.m_talkActor)
      && Equals(GameInstance.FindEntityByID(this.GetGameInstance(), this.m_talkActor), actor);
  }

  private func ClearCampMorningPlan() -> Void {
    this.m_campMorningDay = 0;
    this.m_campMorningActor = new EntityID();
    ArrayClear(this.m_campMorningPlan);
    this.m_campMorningCursor = 0;
    this.m_campMorningPack = false;
    this.m_campMorningProvider = false;
    this.m_morningDrops = 0;
  }

  // Called only after the standalone controller confirms its own deletion.
  // This also gives an older saved plan a positive ownership receipt.
  public func MarkOwnedCampMorningRetired(actor: EntityID) -> Void {
    if this.m_campMorningDay > 0 && Equals(actor, this.m_campMorningActor) {
      this.m_campMorningProvider = true;
    }
  }

  private func CloseRetiredCampMorning() -> Bool {
    if this.m_campMorningDay <= 0 || !this.m_campMorningProvider || this.IsTalking() { return false; }
    let game = this.GetGameInstance();
    let entities = GameInstance.GetDynamicEntitySystem();
    let sceneSystem = GameInstance.GetSceneSystem(game);
    if !IsDefined(entities) || !entities.IsReady() || !IsDefined(sceneSystem) { return false; }
    let scenes = sceneSystem.GetScriptInterface();
    if !IsDefined(scenes) || entities.IsManaged(this.m_campMorningActor)
      || entities.IsSpawning(this.m_campMorningActor) || entities.IsSpawned(this.m_campMorningActor)
      || IsDefined(GameInstance.FindEntityByID(game, this.m_campMorningActor))
      || scenes.IsEntityInScene(this.m_campMorningActor) { return false; }
    let state: String;
    let current = PHEDeps.FindPanam(state);
    if !IsDefined(current) || Equals(current.GetEntityID(), this.m_campMorningActor)
      || !current.IsAttached() || current.IsDead() || ScriptedPuppet.IsDefeated(current)
      || NotEquals(GameInstance.FindEntityByID(game, current.GetEntityID()), current) { return false; }
    // The original registration was retired, not temporarily yielded or hidden.
    // A different provider actor cannot inherit this partially heard exchange.
    this.CloseMorning(gameJournalEntryState.Inactive);
    this.ClearWake();
    this.Log("the saved camp morning's original actor was retired; closed without a completion reward.");
    PHEDeps.Notify(game, "Panam's earlier morning conversation has ended. Another evening together can lead to a new morning.");
    return true;
  }

  // The exact saved appointment bounds normal provider gathering/resume.
  // Native ownership and offscreen placement remain the provider's checks.
  private func LineSetReady(category: CName, count: Int32) -> Bool {
    let game = this.GetGameInstance();
    let lines = PHEVoiceBank.Category(category);
    let usable = PHEVoice.Usable(game, lines);
    if ArraySize(lines) != count || ArraySize(usable) != count { return false; }
    for line in lines {
      if !PHEVoice.HasRecording(game, line) { return false; }
      if !PHEVoice.IsVLine(line) && PHEPartnerPresentationBank.Index(line) <= 0 { return false; }
    }
    return true;
  }

  private func RaidCampfireReady() -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !config.packLines || !config.partnerPresentation || !PHEVoice.IsMaleV(game) { return false; }
    return this.LineSetReady(n"raid_campfire", 6);
  }

  private func OweAssetsReady() -> Bool {
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !config.packLines || !config.partnerPresentation || !PHEVoice.IsMaleV(game) { return false; }
    return this.LineSetReady(n"owe_open", 1) && this.LineSetReady(n"owe_accept", 3)
      && this.LineSetReady(n"owe_defer", 2) && this.LineSetReady(n"owe_resolve", 3);
  }

  public func CanPromiseEveningTonight(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if !IsDefined(player) || !IsDefined(actor) || !PHEPartner.IsPartner(game) { return false; }
    if !PHEConfig.Get(game).partnerEvenings || this.IsTalking() || this.Cold() { return false; }
    if this.m_eveningRaidToken > 0 || this.m_eveningInvitePromised { return false; }
    if this.Fact(n"phe_evening_invite_grudge") > 0 { return false; }
    let invited = this.Fact(n"phe_evening_invite_day") - 1;
    if invited < 0 { return false; }
    let today = this.Today();
    let hour = this.Hour();
    if !(today == invited || (today == invited + 1 && hour < 4)) { return false; }
    return this.CasualTalkPair(player, actor);
  }

  public func PromiseEveningTonight() -> Bool {
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let actor = PHEStandaloneCompanion.Get(game).Actor();
    if !this.CanPromiseEveningTonight(player, actor) { return false; }
    this.m_eveningInvitePromised = true;
    this.Log("V promised to meet Panam at camp tonight.");
    PHEDeps.Notify(game, "You promised to meet Panam at camp tonight.");
    return true;
  }

  public func WaitingForOweChoice() -> Bool {
    let game = this.GetGameInstance();
    return this.m_owePhase == 2 && PHEPartner.IsPartner(game) && PHEConfig.Get(game).partnerEvenings;
  }

  public func WaitingForChoice() -> Bool {
    let game = this.GetGameInstance();
    let activities = PHEActivities.Get(game);
    return this.WaitingForRoadsideChoice() || this.WaitingForOweChoice()
      || this.HasJobReplyPage(GetPlayer(game))
      || IsDefined(activities) && (activities.WaitingForBeforeWeGoChoice() || activities.WaitingForMarriedRoadChoice());
  }

  public func CanChooseOweReply(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let game = this.GetGameInstance();
    if this.m_owePhase != 2 || !IsDefined(player) || !IsDefined(actor) || !this.OweAssetsReady() { return false; }
    if PHEVoice.Get(game).IsBusy() || this.IsTalking() || !this.OutOfCombat(player) { return false; }
    if EntityID.IsDefined(this.m_oweActor) && NotEquals(actor.GetEntityID(), this.m_oweActor) { return false; }
    if !this.ReadyToTalk(actor) || !this.CasualTalkPair(player, actor) { return false; }
    return Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 12.0
      && Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) <= 10.0;
  }

  public func ChooseOweReply(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>, accept: Bool) -> Bool {
    if !this.CanChooseOweReply(player, actor) { return false; }
    if accept {
      this.m_owePhase = 3;
      this.StartTalk(n"owe_accept", actor, PHEVoiceBank.Category(n"owe_accept"));
      return this.IsTalking();
    }
    this.m_owePhase = 5;
    if this.m_oweOpenNight > 0 { this.m_oweDeferredNight = this.m_oweOpenNight; }
    if this.m_oweOpenNight <= 0 { this.m_oweDeferredNight = this.Fact(n"phe_evening_invite_day"); }
    this.m_oweOpenNight = 0;
    this.StartTalk(n"owe_defer", actor, PHEVoiceBank.Category(n"owe_defer"));
    return this.IsTalking();
  }

  public func CampEveningGatheringReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    if !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() { return false; }
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !config.partnerEvenings || !PHEPartner.IsPartner(game) || !this.HasRegisteredCampCompanion(actor) { return false; }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 12.0 { return false; }
    let rel: ref<PHERelationship> = PHERelationship.Get(game);
    let oweOnly = IsDefined(rel) && rel.OnlyMissedEveningGrudge();
    if this.WaitingForOweChoice() {
      if !oweOnly || !this.OweAssetsReady() { return false; }
      return !EntityID.IsDefined(this.m_oweActor) || Equals(actor, this.m_oweActor);
    }
    let night = this.CampNight();
    if night <= 0 || this.Fact(n"phe_morning_after_day") > 0 || this.Fact(n"phe_evening_invite_day") != night
      || this.m_eveningRaidToken > 0 || this.m_owePhase != 0 || this.WaitingForChoice() { return false; }
    if oweOnly && this.m_oweDeferredNight == night { return false; }
    return true;
  }

  public func OweFollowUpGatheringReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    let game = this.GetGameInstance();
    if this.m_owePhase != 4 || !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() { return false; }
    if !PHEPartner.IsPartner(game) || !PHEConfig.Get(game).partnerEvenings || !this.OweAssetsReady() { return false; }
    let rel: ref<PHERelationship> = PHERelationship.Get(game);
    if !IsDefined(rel) || !rel.OnlyMissedEveningGrudge() { return false; }
    let day = this.Today() + 1;
    let hour = this.Hour();
    if day < this.m_oweReadyDay || day > this.m_oweDeadlineDay || hour < 6 || hour >= 19 { return false; }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 5.0 { return false; }
    if EntityID.IsDefined(this.m_oweActor) && NotEquals(actor, this.m_oweActor) && this.HasRegisteredCampCompanion(this.m_oweActor) { return false; }
    return this.HasRegisteredCampCompanion(actor);
  }

  private func TickOweFollowUp(player: ref<PlayerPuppet>) -> Void {
    let game = this.GetGameInstance();
    let rel: ref<PHERelationship> = PHERelationship.Get(game);
    if this.m_owePhase == 2 {
      let state: String;
      let actor = PHEDeps.FindPanam(state);
      if !IsDefined(actor) {
        if this.m_oweMissingActorSince <= 0.0 { this.m_oweMissingActorSince = this.Now(); }
        if this.Now() - this.m_oweMissingActorSince >= 20.0 {
          this.m_owePhase = 0;
          this.m_oweActor = new EntityID();
          this.m_oweMissingActorSince = 0.0;
          if this.m_oweOpenNight > 0 { this.m_oweDeferredNight = this.m_oweOpenNight; }
          if this.m_oweOpenNight <= 0 { this.m_oweDeferredNight = this.Fact(n"phe_evening_invite_day"); }
          this.m_oweOpenNight = 0;
          this.CloseOweJournal();
        }
        return;
      }
      this.m_oweMissingActorSince = 0.0;
      if this.m_oweChoiceUntil <= 0.0 { this.m_oweChoiceUntil = this.Now() + 90.0; }
      if this.Now() > this.m_oweChoiceUntil
        || Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 12.0
        || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 10.0
        || !this.OweAssetsReady() || !IsDefined(rel) || !rel.OnlyMissedEveningGrudge() {
        this.m_owePhase = 0;
        this.m_oweActor = new EntityID();
        this.m_oweChoiceUntil = 0.0;
        if this.m_oweOpenNight > 0 { this.m_oweDeferredNight = this.m_oweOpenNight; }
        if this.m_oweOpenNight <= 0 { this.m_oweDeferredNight = this.Fact(n"phe_evening_invite_day"); }
        this.m_oweOpenNight = 0;
        this.CloseOweJournal();
      }
      return;
    }
    if this.m_owePhase != 4 { return; }
    if !IsDefined(rel) || !rel.OnlyMissedEveningGrudge() {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweReadyDay = 0;
      this.m_oweDeadlineDay = 0;
      this.CloseOweJournal();
      return;
    }
    let day = this.Today() + 1;
    let hour = this.Hour();
    if day > this.m_oweDeadlineDay || (day == this.m_oweDeadlineDay && hour >= 19) {
      this.m_owePhase = 0;
      this.m_oweActor = new EntityID();
      this.m_oweReadyDay = 0;
      this.m_oweDeadlineDay = 0;
      this.CloseOweJournal();
      this.Log("V missed the camp follow-through before dark; Panam remains hurt.");
      return;
    }
    if day < this.m_oweReadyDay || hour < 6 || hour >= 19 || this.IsTalking() || !this.OweAssetsReady() { return; }
    let expected: EntityID;
    if EntityID.IsDefined(this.m_oweActor) && this.HasRegisteredCampCompanion(this.m_oweActor) {
      expected = this.m_oweActor;
    }
    let panam: ref<ScriptedPuppet>;
    if this.TogetherAtCamp(player, panam, expected) {
      this.m_owePhase = 6;
      this.StartTalk(n"owe_resolve", panam, PHEVoiceBank.Category(n"owe_resolve"));
    }
  }

  public func RaidCelebrationGatheringReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    if !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() { return false; }
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    let night = this.CampNight();
    return config.sharedRaids && config.partnerEvenings && PHEPartner.IsPartner(game)
      && this.Fact(n"phe_morning_after_day") <= 0 && night > 0 && this.Fact(n"phe_evening_invite_day") == night
      && PHEActivities.Get(game).RaidCelebrationPending(this.m_eveningRaidToken)
      && Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) <= 5.0
      && this.HasRegisteredCampCompanion(actor);
  }

  public func CampMorningReturnReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    let config = PHEConfig.Get(this.GetGameInstance());
    let day = this.Today() + 1;
    if !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() || !PHEPartner.IsPartner(this.GetGameInstance())
      || !config.partnerEvenings || this.Cold() || this.Fact(n"phe_evenings_together") <= 0
      || this.Fact(n"phe_morning_after_day") != day || this.Hour() < 6 || this.Hour() >= 12
      || this.MorningCompleted(this.Today())
      || Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 5.0 { return false; }
    if this.m_campMorningDay > 0 {
      return this.m_campMorningDay == day && Equals(actor, this.m_campMorningActor)
        && Equals(config.packLines, this.m_campMorningPack) && this.m_campMorningCursor >= 0
        && this.m_campMorningCursor < ArraySize(this.m_campMorningPlan);
    }
    // An earned appointment gathers its existing companion before the five
    // quiet seconds that select a conversation. No plan, actor or completion
    // is created here, and a saved plan can never fall back to this admission.
    if this.m_campMorningDay != 0 || this.m_campMorningCursor != 0 || ArraySize(this.m_campMorningPlan) != 0 { return false; }
    return this.HasRegisteredCampCompanion(actor);
  }

  public func CampRestGatheringReady(player: ref<PlayerPuppet>, actor: EntityID) -> Bool {
    if !IsDefined(player) || !EntityID.IsDefined(actor) || player.IsDead() || player.IsInCombat() { return false; }
    let game = this.GetGameInstance();
    let config = PHEConfig.Get(game);
    if !config.partnerEvenings || !PHEPartner.IsPartner(game) || this.Cold() || this.Fact(n"phe_evenings_together") <= 0 { return false; }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 12.0 { return false; }
    let morningDay: Int32 = this.Fact(n"phe_morning_after_day");
    if morningDay <= 0 { return false; }
    let today: Int32 = this.Today();
    let hour: Int32 = this.Hour();
    if !((today + 2 == morningDay && hour >= 19) || (today + 1 == morningDay && hour < 6)) { return false; }
    return this.HasRegisteredCampCompanion(actor);
  }

  public func CanSpawnCampGatheringCompanion(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) || player.IsDead() || player.IsInCombat() { return false; }
    let game = this.GetGameInstance();
    if !PHEPartner.IsPartner(game) { return false; }
    if Vector4.Distance(player.GetWorldPosition(), PHEPartner.MeetingPosition()) > 5.0 { return false; }
    let config = PHEConfig.Get(game);
    let today: Int32 = this.Today();
    let day: Int32 = today + 1;
    let hour: Int32 = this.Hour();
    let cold: Bool = this.Cold();
    let morningDay: Int32 = this.Fact(n"phe_morning_after_day");
    if config.partnerEvenings && !cold && this.Fact(n"phe_evenings_together") > 0 {
      if morningDay == day && hour >= 6 && hour < 12 && !this.MorningCompleted(today)
        && this.m_campMorningDay == 0 && this.m_campMorningCursor == 0 && ArraySize(this.m_campMorningPlan) == 0 {
        return true;
      }
      if morningDay > 0 && ((today + 2 == morningDay && hour >= 19) || (day == morningDay && hour < 6)) {
        return true;
      }
    }
    let night: Int32 = this.CampNight();
    if night > 0 && morningDay <= 0 && config.partnerEvenings {
      if config.sharedRaids && this.Fact(n"phe_evening_invite_day") == night
        && PHEActivities.Get(game).RaidCelebrationPending(this.m_eveningRaidToken) {
        return true;
      }
      let rel: ref<PHERelationship> = PHERelationship.Get(game);
      let oweOnly: Bool = IsDefined(rel) && rel.OnlyMissedEveningGrudge();
      if this.Fact(n"phe_evening_invite_day") == night && this.m_eveningRaidToken == 0
        && this.m_owePhase == 0 && !this.WaitingForChoice() && !(oweOnly && this.m_oweDeferredNight == night) {
        return true;
      }
    }
    if config.partnerEvenings && this.m_owePhase == 4 && this.OweAssetsReady() {
      let rel: ref<PHERelationship> = PHERelationship.Get(game);
      if IsDefined(rel) && rel.OnlyMissedEveningGrudge()
        && day >= this.m_oweReadyDay && day <= this.m_oweDeadlineDay && hour >= 6 && hour < 19
        && (!EntityID.IsDefined(this.m_oweActor) || !this.HasRegisteredCampCompanion(this.m_oweActor)) {
        return true;
      }
    }
    return false;
  }

  public func HasRegisteredCampCompanion(actor: EntityID) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    if !IsDefined(entities) || !entities.IsReady() { return false; }
    let ids = entities.GetTaggedIDs(n"phe_owned_companion");
    return ArraySize(ids) == 1 && Equals(ids[0], actor) && entities.IsManaged(actor);
  }

  private func PrepareCampMorning(panam: ref<ScriptedPuppet>, lines: array<String>) -> Bool {
    let day = this.Today() + 1;
    if !IsDefined(panam) || this.Fact(n"phe_morning_after_day") != day { return false; }
    let pack = PHEConfig.Get(this.GetGameInstance()).packLines;
    if this.m_campMorningDay > 0 && this.m_campMorningDay != day { this.ClearCampMorningPlan(); }
    if this.m_campMorningDay == 0 {
      if !this.SaveCampMorningPlan(lines) { return false; }
      this.m_campMorningDay = day;
      this.m_campMorningActor = panam.GetEntityID();
      this.m_campMorningCursor = 0;
      this.m_campMorningPack = pack;
    }
    // A native camp resident can stream out without being retired. Record
    // provider provenance only while this exact live provider actor is here.
    let providerState: String;
    let providerActor = PHEDeps.FindPanam(providerState);
    if IsDefined(providerActor) && Equals(providerActor, panam) && providerActor.IsAttached()
      && Equals(panam.GetEntityID(), this.m_campMorningActor) {
      this.m_campMorningProvider = true;
    }
    if !Equals(this.m_campMorningPack, pack) || this.m_campMorningCursor < 0
      || this.m_campMorningCursor >= ArraySize(this.m_campMorningPlan) {
      this.CloseMorning(gameJournalEntryState.Inactive);
      this.ClearWake();
      this.Log("the saved camp morning plan is unavailable; closed without a completion reward.");
      return false;
    }
    if NotEquals(panam.GetEntityID(), this.m_campMorningActor) { return false; }
    // Saved authored IDs, rather than a newly filtered or alternate plan,
    // define what this cursor has already confirmed.
    let restored: array<String>;
    let i = 0;
    while i < ArraySize(this.m_campMorningPlan) {
      let line = this.CampMorningLineId(this.m_campMorningPlan[i]);
      if StrLen(line) == 0 {
        this.CloseMorning(gameJournalEntryState.Inactive);
        this.ClearWake();
        this.Log("a saved camp morning line is no longer in the authored bank; closed without a completion reward.");
        return false;
      }
      ArrayPush(restored, line);
      i += 1;
    }
    this.m_talk = restored;
    i = 0;
    while i < this.m_campMorningCursor { ArrayErase(this.m_talk, 0); i += 1; }
    return ArraySize(this.m_talk) > 0;
  }

  private func SaveCampMorningPlan(lines: array<String>) -> Bool {
    if ArraySize(lines) == 0 { return false; }
    let saved: array<CName>;
    let i = 0;
    while i < ArraySize(lines) {
      let key = StringToName(lines[i]);
      if !IsNameValid(key) || NotEquals(this.CampMorningLineId(key), lines[i]) { return false; }
      ArrayPush(saved, key);
      i += 1;
    }
    this.m_campMorningPlan = saved;
    return true;
  }

  private func CampMorningLineId(key: CName) -> String {
    // Native saves persist CName hashes, not a guaranteed runtime spelling.
    // Resolve only through this bank's canonical authored IDs; an unknown or
    // ambiguous key cannot select another conversation or earn completion.
    let known = PHEVoiceBank.Ids();
    let found: String = "";
    let i = 0;
    while i < ArraySize(known) {
      if Equals(StringToName(known[i]), key) {
        if StrLen(found) > 0 { return ""; }
        found = known[i];
      }
      i += 1;
    }
    return found;
  }

  private func CheckpointCampMorningLine() -> Bool {
    if !this.m_talkFulfillsCampMorning { return true; }
    let speaker: ref<ScriptedPuppet> = this.m_talkSpeaker;
    if this.m_talkDay != this.m_campMorningDay || NotEquals(this.m_talkActor, this.m_campMorningActor)
      || IsDefined(speaker) && NotEquals(speaker.GetEntityID(), this.m_campMorningActor) || this.m_campMorningCursor < 0
      || this.m_campMorningCursor >= ArraySize(this.m_campMorningPlan) || ArraySize(this.m_talk) == 0
      || NotEquals(this.m_talk[0], this.CampMorningLineId(this.m_campMorningPlan[this.m_campMorningCursor])) { return false; }
    this.m_campMorningCursor += 1;
    return true;
  }

  private func PauseCampMorning(voice: ref<PHEVoice>) -> Void {
    // A just-finished line is already heard even if native ownership changed
    // before this tick. A cancelled/playing line stays at the same cursor.
    if this.m_lineStarted && !voice.IsBusy() && voice.OutcomeOf(this.m_lineRequest) > 0 {
      if !this.CheckpointCampMorningLine() {
        this.DropTalk("the paused camp morning no longer matches its saved line");
        return;
      }
      this.m_lineStarted = false;
      ArrayErase(this.m_talk, 0);
      if ArraySize(this.m_talk) == 0 { this.FinishTalk(); return; }
    }
    this.DropTalk("companion control yielded to a protected native activity", true);
  }

  // Saved activity cursors refer to heard lines. Re-enter a reply together
  // with its authored prompt, without restarting unrelated completed topics.
  public func ActivityResumeCursor(category: CName, cursor: Int32) -> Int32 {
    let all = PHEVoiceBank.Category(category);
    let lines = PHEVoice.Usable(this.GetGameInstance(), all);
    if cursor < 0 || cursor >= ArraySize(lines) { return -1; }
    let anchor = PHEVoiceBank.ResumeFrom(category, lines[cursor]);
    return ArrayFindFirst(lines, anchor);
  }

  public func StartActivityTalk(kind: CName, panam: ref<ScriptedPuppet>, category: CName, token: Int32, cursor: Int32) -> Bool {
    let keepFollowing = PHEActivities.Get(this.GetGameInstance()).BeforeWeGoFollowV(token);
    if token <= 0 || cursor < 0 || this.IsTalking() || this.Cold() || !this.ReadyToTalk(panam, keepFollowing)
      || PHEVoice.Get(this.GetGameInstance()).IsBusy() || this.ActivityResumeCursor(category, cursor) != cursor { return false; }
    let all = PHEVoiceBank.Category(category);
    let lines = PHEVoice.Usable(this.GetGameInstance(), all);
    if cursor >= ArraySize(lines) { return false; }
    let i = 0;
    while i < cursor { ArrayErase(lines, 0); i += 1; }
    this.StartTalk(kind, panam, lines);
    this.m_activityToken = token;
    return this.IsTalking();
  }

  public func CancelActivityTalk(token: Int32) -> Void {
    if token > 0 && token == this.m_activityToken && this.IsTalking() { this.DropTalk("the shared plan was cancelled"); }
  }

  // ---------------------------------------------------------------- test entry points

  private func JobReactionState(reaction: ref<PHESharedJobReaction>) -> String {
    if !IsDefined(reaction) { return "none"; }
    let outcome: Int32 = 0;
    if reaction.request > 0 { outcome = PHEVoice.Get(this.GetGameInstance()).OutcomeOf(reaction.request); }
    return EntityID.ToDebugString(reaction.actor) + ",request=" + IntToString(reaction.request)
      + ",outcome=" + IntToString(outcome)
      + ",remaining=" + FloatToStringPrec(MaxF(0.0, reaction.until - this.Now()), 1);
  }

  // Read-only support diagnostics; observing a conversation grants no credit.
  public func DebugState() -> String {
    let speaker: EntityID;
    if IsDefined(this.m_talkSpeaker) { speaker = this.m_talkSpeaker.GetEntityID(); }
    return "m_talkKind=" + NameToString(this.m_talkKind) + "|m_activityToken=" + IntToString(this.m_activityToken)
      + "|m_talkDay=" + IntToString(this.m_talkDay) + "|m_lineStarted=" + (this.m_lineStarted ? "1" : "0")
      + "|m_lineRequest=" + IntToString(this.m_lineRequest) + "|m_pendingWake=" + (this.m_pendingWake ? "1" : "0")
      + "|m_pendingWakeMinute=" + IntToString(this.m_pendingWakeMinute) + "|m_talkSpeaker=" + EntityID.ToDebugString(speaker)
      + "|jobReaction=" + this.JobReactionState(this.m_jobReaction)
      + "|celebrateReaction=" + this.JobReactionState(this.m_celebrateReaction)
      + "|campMorningDay=" + IntToString(this.m_campMorningDay) + "|campMorningActor=" + EntityID.ToDebugString(this.m_campMorningActor)
      + "|campMorningCursor=" + IntToString(this.m_campMorningCursor) + "|campMorningLines=" + IntToString(ArraySize(this.m_campMorningPlan));
  }
  public func Status() -> String {
    let game: GameInstance = this.GetGameInstance();
    let ids: array<String> = PHEPartner.TextIds();
    return "partner " + (PHEPartner.IsPartner(game) ? "yes" : "no") + ", married " + (PHEPartner.IsMarried(game) ? "yes" : "no")
      + ", texts sent " + IntToString(this.Fact(n"phe_partner_text_index")) + " of " + IntToString(ArraySize(ids))
      + ", invitation " + (this.Fact(n"phe_evening_invite_day") > 0 ? "open for game day " + IntToString(this.Fact(n"phe_evening_invite_day") - 1) : "none")
      + ", now game day " + IntToString(this.Today()) + " at " + IntToString(this.Hour()) + ":00"
      + ", evening arrival " + NameToString(this.m_eveningArrivalStatus)
      + ", evenings together " + IntToString(this.Fact(n"phe_evenings_together"))
      + ", pending wake " + (this.m_pendingWake ? "minute " + IntToString(this.m_pendingWakeMinute) : "none")
      + ", apart for " + (this.m_apartSince > 0.0 ? FloatToStringPrec(this.Now() - this.m_apartSince, 0) + " s" : "no");
  }

  // Sends her next text now, for test sessions.
  public func DebugNextText() -> Void {
    this.m_apartSince = this.Now() - 1300.0;
    this.SetFactValue(n"phe_partner_text_day", 0);
    if this.Hour() < 9 || this.Hour() >= 22 {
      GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(12, 0, 0);
    }
    this.TickTexts();
  }

  // Acts as if V had just slept in a bed: with her near, the morning conversation follows.
  public func DebugSleep() -> Void {
    if this.Hour() < 5 || this.Hour() >= 12 {
      GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(8, 0, 0);
    }
    this.OnSleep(8, true);
    // This helper simulates an already completed night rather than advancing the clock.
    this.m_wakeAtMinute = this.GameMinute();
    if this.m_pendingWake { this.m_pendingWakeMinute = this.m_wakeAtMinute; }
  }

  // Opens an invitation for tonight and moves the clock to 20:00, for test sessions.
  public func DebugInvite() -> Void {
    this.Invite(this.Today());
    GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(20, 0, 0);
  }
}
