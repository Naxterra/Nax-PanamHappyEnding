module PanamHappyEnding

public enum PHEJobTalkContext {
  Unknown = 0,
  Quiet = 1,
  Fight = 2,
  Hurt = 3
}

public class PHEJobWitness extends IScriptable {
  public let hash: Uint32;
  public let actor: EntityID;
  public let seconds: Float;
  public let seenAt: Float;
  public let combat: Bool;
  public let site: Vector4;
  public let siteSeenAt: Float;
  public let poi: Bool;
  public let poiVariant: Int32;
  public let poiPhase: Int32;
  public let talkSeenAt: Float;
  public let talkSeconds: Float;
  public let talkHealth: Float;
  public let talkFightPeak: Float;
  public let talkCombat: Bool;
  public let talkHurt: Bool;

  public func ResetTalk() -> Void {
    this.talkSeenAt = 0.0;
    this.talkSeconds = 0.0;
    this.talkHealth = 0.0;
    this.talkFightPeak = 0.0;
    this.talkCombat = false;
    this.talkHurt = false;
  }

  public func ObserveTalk(now: Float, combat: Bool, health: Float) -> Void {
    let elapsed = now - this.talkSeenAt;
    let continuous = this.talkSeenAt > 0.0 && elapsed > 0.0 && elapsed <= 3.5;
    if !continuous { this.talkSeconds = 0.0; }
    if !continuous || !combat { this.talkFightPeak = 0.0; }
    if continuous {
      this.talkSeconds += elapsed;
      if combat {
        this.talkFightPeak = MaxF(this.talkFightPeak, this.talkHealth);
        if health > 0.0 && health <= 35.0 && this.talkFightPeak >= 50.0 { this.talkHurt = true; }
      }
    }
    this.talkCombat = this.talkCombat || combat;
    this.talkSeenAt = now;
    this.talkHealth = health;
  }

  public func TalkContext() -> PHEJobTalkContext {
    if this.talkHurt { return PHEJobTalkContext.Hurt; }
    if this.talkCombat { return PHEJobTalkContext.Fight; }
    if !this.combat && this.talkSeconds >= 5.0 { return PHEJobTalkContext.Quiet; }
    return PHEJobTalkContext.Unknown;
  }
}

public class PHEJobCompletion extends IScriptable {
  public let id: String;
  public let hash: Uint32;
  public let actor: EntityID;
  public let category: CName;
  public let talkContext: PHEJobTalkContext;
}

// Read-only journal observation. Only this mod's reward receipts are written.
public class PHEJobs extends ScriptableSystem {
  private let m_seen: array<ref<PHEJobWitness>>;
  private let m_completed: array<ref<PHEJobCompletion>>;
  private let m_nextScan: Float;
  private let m_distanceBudget: Int32;
  private let m_haveScanned: Bool;
  private let m_traceScan: Bool;
  private let m_scanNodes: Int32;
  private let m_scanDistanceCalls: Int32;
  private let m_scanPositionCalls: Int32;
  private let m_scanChildCalls: Int32;
  private let m_scanMapEntries: Int32;
  private let m_scanPoiCandidates: Int32;
  private let m_scanSavedQueries: Int32;
  private let m_talkCandidate: wref<PHEJobWitness>;
  private let m_talkAmbiguous: Bool;

  public final static func Get(game: GameInstance) -> ref<PHEJobs> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEJobs") as PHEJobs;
  }

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    ArrayClear(this.m_seen);
    ArrayClear(this.m_completed);
    this.m_nextScan = 0.0;
    this.m_haveScanned = false;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  public static func Receipt(hash: Uint32) -> CName {
    return StringToName("phe_job_counted_" + ToString(hash));
  }

  public static func Category(job: ref<JournalQuest>) -> CName {
    if !IsDefined(job) || StrBeginsWith(job.GetId(), "phe_") { return n""; }
    switch job.GetType() {
      case gameJournalQuestType.StreetStory: return n"partner_job_gig";
      case gameJournalQuestType.Contract: return n"partner_job_ncpd";
      case gameJournalQuestType.SideQuest:
        // The recovered Badlands cab has a verified positive native outcome.
        // Other story quests may end in loss and receive no generic celebration.
        if Equals(job.GetId(), "sq025c06_mean") { return n"partner_job_story"; }
    }
    return n"";
  }

  private func ObjectiveDistance(journal: ref<JournalManager>, entry: ref<JournalEntry>, origin: Vector4, depth: Int32) -> Float {
    if !IsDefined(entry) || depth > 6 || this.m_distanceBudget <= 0 { return -1.0; }
    this.m_distanceBudget -= 1;
    this.m_scanNodes += 1;
    let filter: JournalRequestStateFilter;
    filter.active = true;
    let nearest: Float = -1.0;
    let objective = entry as JournalQuestObjective;
    if IsDefined(objective) {
      // The journal's cached distance can be unavailable for an untracked
      // objective even when its actual world mappin positions are registered.
      let positions: array<Vector3>;
      this.m_scanPositionCalls += 1;
      if GameInstance.GetMappinSystem(this.GetGameInstance()).GetQuestMappinPositionsByObjective(Cast<Uint32>(journal.GetEntryHash(objective)), positions) {
        let index: Int32 = 0;
        while index < ArraySize(positions) && index < 16 {
          let point = positions[index];
          let distance = Vector4.Distance(origin, new Vector4(point.X, point.Y, point.Z, 1.0));
          if distance >= 0.0 && (nearest < 0.0 || distance < nearest) { nearest = distance; }
          index += 1;
        }
      }
      if nearest < 0.0 {
        this.m_scanDistanceCalls += 1;
        let cached = journal.GetDistanceToNearestMappin(objective, filter);
        if cached >= 0.0 { nearest = cached; }
      }
    }
    let container = entry as JournalContainerEntry;
    if !IsDefined(container) { return nearest; }
    let children: array<wref<JournalEntry>>;
    this.m_scanChildCalls += 1;
    journal.GetChildren(container, filter, children);
    for child in children {
      let distance = this.ObjectiveDistance(journal, child, origin, depth + 1);
      if distance >= 0.0 && (nearest < 0.0 || distance < nearest) { nearest = distance; }
    }
    return nearest;
  }

  private func Witness(hash: Uint32) -> ref<PHEJobWitness> {
    for seen in this.m_seen {
      if seen.hash == hash { return seen; }
    }
    return null;
  }

  private static func ScannerVariant(variant: gamedataMappinVariant) -> Bool {
    // The native minimap's scanner classification excludes cyberpsychos,
    // resources, vendors and the other generic world-map activities.
    return Equals(variant, gamedataMappinVariant.MinorActivityVariant)
      || Equals(variant, gamedataMappinVariant.Zzz06_NCPDGigVariant)
      || Equals(variant, gamedataMappinVariant.GangWatchVariant)
      || Equals(variant, gamedataMappinVariant.OutpostVariant)
      || Equals(variant, gamedataMappinVariant.HiddenStashVariant);
  }

  private func NearbyScannerPois(player: ref<PlayerPuppet>) -> array<ref<PointOfInterestMappin>> {
    let result: array<ref<PointOfInterestMappin>>;
    let system = GameInstance.GetMappinSystem(this.GetGameInstance());
    let entries: array<MappinEntry>;
    system.GetMappinEntries(gamemappinsMappinTargetType.Map, entries);
    this.m_scanMapEntries = ArraySize(entries);
    for entry in entries {
      if Vector4.Distance(player.GetWorldPosition(), entry.worldPosition) <= 80.0 {
        let poi = system.GetMappin(entry.id) as PointOfInterestMappin;
        if IsDefined(poi) && poi.IsActive() && PHEJobs.ScannerVariant(poi.GetVariant())
          && NotEquals(poi.GetPhase(), gamedataMappinPhase.CompletedPhase) { ArrayPush(result, poi); }
      }
    }
    this.m_scanPoiCandidates = ArraySize(result);
    return result;
  }

  private func Eligible(seen: ref<PHEJobWitness>, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float) -> Bool {
    return IsDefined(seen) && IsDefined(player) && !player.IsDead() && IsDefined(panam)
      && Equals(seen.actor, panam.GetEntityID()) && now - seen.seenAt <= 5.0
      && (seen.seconds >= 6.0 || seen.combat)
      && Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= 25.0
      && Vector4.Distance(player.GetWorldPosition(), seen.site) <= 120.0
      && !GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(panam.GetEntityID())
      && PHECompanion.Get(this.GetGameInstance()).PraiseAllowed();
  }

  private func PollScannerCompletions(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float) -> Void {
    let game = this.GetGameInstance();
    let mappins = GameInstance.GetMappinSystem(game);
    let journal = GameInstance.GetJournalManager(game);
    let facts = GameInstance.GetQuestsSystem(game);
    let i = ArraySize(this.m_seen) - 1;
    while i >= 0 {
      let seen = this.m_seen[i];
      if seen.poi {
        let phase: Uint16;
        let variant: Uint16;
        let active: Bool;
        this.m_scanSavedQueries += 1;
        // CompletedPhase is zero. Unavailable state must never look complete.
        if mappins.GetPointOfInterestMappinSavedState(seen.hash, phase, variant, active)
          && Cast<Int32>(phase) == EnumInt(gamedataMappinPhase.CompletedPhase) {
          let entry = journal.GetEntry(seen.hash) as JournalPointOfInterestMappin;
          let actorMatches = IsDefined(panam) && Equals(seen.actor, panam.GetEntityID());
          let companionDistance = IsDefined(panam) ? Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) : -1.0;
          let actorInScene = IsDefined(panam) && GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInScene(panam.GetEntityID());
          PHELog.Trace(game, "jobs", "scanner completion observed for hash " + ToString(seen.hash)
            + ": entry " + (IsDefined(entry) ? "present" : "missing")
            + ", age " + FloatToStringPrec(now - seen.seenAt, 2) + " s, participation "
            + FloatToStringPrec(seen.seconds, 1) + " s, V combat observed " + (seen.combat ? "yes" : "no")
            + ", same actor " + (actorMatches ? "yes" : "no") + ", companion distance "
            + FloatToStringPrec(companionDistance, 1) + " m, site distance "
            + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), seen.site), 1)
            + " m, actor in scene " + (actorInScene ? "yes" : "no")
            + ", praise allowed " + (PHECompanion.Get(game).PraiseAllowed() ? "yes" : "no")
            + ", previous phase " + IntToString(seen.poiPhase) + ", variant " + IntToString(Cast<Int32>(variant))
            + "/" + IntToString(seen.poiVariant) + ", receipt " + IntToString(facts.GetFact(PHEJobs.Receipt(seen.hash)))
            + ", queued " + IntToString(ArraySize(this.m_completed)) + ".");
          if IsDefined(entry) && seen.poiPhase != EnumInt(gamedataMappinPhase.CompletedPhase)
            && Cast<Int32>(variant) == seen.poiVariant && this.Eligible(seen, player, panam, now)
            && facts.GetFact(PHEJobs.Receipt(seen.hash)) == 0 && ArraySize(this.m_completed) < 32 {
            let completed = new PHEJobCompletion();
            completed.id = entry.GetId();
            completed.hash = seen.hash;
            completed.actor = seen.actor;
            completed.category = n"partner_job_ncpd";
            completed.talkContext = seen.TalkContext();
            facts.SetFact(PHEJobs.Receipt(seen.hash), 1);
            ArrayPush(this.m_completed, completed);
            PHEActivities.Get(game).OnSharedJob(seen.hash, seen.actor);
            PHELog.Info(game, "jobs", "shared scanner completion " + entry.GetId() + ", actor "
              + EntityID.ToDebugString(seen.actor) + ", observed " + FloatToStringPrec(seen.seconds, 1) + " s.");
          }
          // Retire the transition even when ineligible. A later arrival cannot
          // turn an already completed activity into shared participation.
          ArrayErase(this.m_seen, i);
        }
      }
      i -= 1;
    }
  }

  public func TakeCompleted() -> array<ref<PHEJobCompletion>> {
    let completed: array<ref<PHEJobCompletion>>;
    for entry in this.m_completed { ArrayPush(completed, entry); }
    ArrayClear(this.m_completed);
    return completed;
  }

  public func PlanRaid(player: ref<PlayerPuppet>) -> ref<PHERaidTarget> {
    if !IsDefined(player) { return null; }
    let system = GameInstance.GetMappinSystem(this.GetGameInstance());
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    let entries: array<MappinEntry>;
    system.GetMappinEntries(gamemappinsMappinTargetType.Map, entries);
    let result: ref<PHERaidTarget>;
    let nearest = 3000.0;
    for entry in entries {
      let distance = Vector4.Distance(player.GetWorldPosition(), entry.worldPosition);
      if distance < nearest {
        let poi = system.GetMappin(entry.id) as PointOfInterestMappin;
        if IsDefined(poi) && poi.IsActive() && (Equals(poi.GetVariant(), gamedataMappinVariant.OutpostVariant)
          || Equals(poi.GetVariant(), gamedataMappinVariant.GangWatchVariant)) {
          let hash = poi.GetJournalPathHash();
          let record = journal.GetEntry(hash) as JournalPointOfInterestMappin;
          let linked = journal.GetEntry(poi.GetJournalQuestPathHash()) as JournalQuest;
          let phase: Uint16;
          let variant: Uint16;
          let active: Bool;
          if IsDefined(record) && Equals(journal.GetEntryState(record), gameJournalEntryState.Active)
            && !IsNameValid(PHEJobs.Category(linked)) && !Equals(poi.GetPhase(), gamedataMappinPhase.CompletedPhase)
            && GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(PHEJobs.Receipt(hash)) == 0
            && system.GetPointOfInterestMappinSavedState(hash, phase, variant, active) && active
            && Cast<Int32>(phase) != EnumInt(gamedataMappinPhase.CompletedPhase)
            && Cast<Int32>(variant) == EnumInt(poi.GetVariant()) {
            result = new PHERaidTarget();
            result.hash = hash;
            result.variant = Cast<Int32>(variant);
            result.position = entry.worldPosition;
            nearest = distance;
          }
        }
      }
    }
    return result;
  }

  public func Observe(player: ref<PlayerPuppet>) -> Void {
    let now = this.Now();
    if now < this.m_nextScan || !IsDefined(player) { return; }
    this.m_nextScan = now + 2.0;
    let game = this.GetGameInstance();
    let state: String;
    let panam = PHEDeps.FindPanam(state);
    this.m_scanSavedQueries = 0;
    // Observe completed transitions even while Panam is absent, so she cannot
    // acquire retroactive credit when she returns to an already finished site.
    this.PollScannerCompletions(player, panam, now);
    PHEActivities.Get(game).OnJobScanComplete();
    let i = ArraySize(this.m_seen) - 1;
    while i >= 0 {
      if now - this.m_seen[i].seenAt > 180.0 { ArrayErase(this.m_seen, i); }
      i -= 1;
    }
    if player.IsDead() || !IsDefined(panam) || Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 25.0
      || GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInScene(panam.GetEntityID()) { return; }
    this.m_traceScan = !this.m_haveScanned;
    this.m_haveScanned = true;
    this.m_scanNodes = 0;
    this.m_scanDistanceCalls = 0;
    this.m_scanPositionCalls = 0;
    this.m_scanChildCalls = 0;
    this.m_scanMapEntries = 0;
    this.m_scanPoiCandidates = 0;
    this.m_talkCandidate = null;
    this.m_talkAmbiguous = false;
    if this.m_traceScan { PHELog.Trace(game, "jobs", "starting the first active-job scan."); }
    let journal = GameInstance.GetJournalManager(game);
    // Distance filtering can omit a markerless exit/call objective. Refresh
    // already earned evidence independently, with a fixed time/site bound.
    for seen in this.m_seen {
      let known = journal.GetEntry(seen.hash);
      let activeQuest = !seen.poi && IsDefined(known as JournalQuest);
      let activePoi = seen.poi && IsDefined(known as JournalPointOfInterestMappin);
      if (activeQuest || activePoi) && IsDefined(known) && Equals(journal.GetEntryState(known), gameJournalEntryState.Active)
        && Equals(seen.actor, panam.GetEntityID()) && (seen.seconds >= 6.0 || seen.combat)
        && now - seen.seenAt <= 4.0 && now - seen.siteSeenAt <= 180.0
        && Vector4.Distance(player.GetWorldPosition(), seen.site) <= 120.0 { seen.seenAt = now; }
    }
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    // Filtered enumeration caused a native watchdog hang. Enumerate active
    // entries first, then measure objective distance outside that query.
    if this.m_traceScan { PHELog.Trace(game, "jobs", "requesting the active journal entries without a native distance filter."); }
    let entries: array<wref<JournalEntry>>;
    journal.GetQuests(context, entries);
    if this.m_traceScan { PHELog.Trace(game, "jobs", "received " + IntToString(ArraySize(entries)) + " active entries."); }
    let board = player.GetPlayerStateMachineBlackboard();
    let combat: Bool = IsDefined(board) && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.InCombat);
    let talkRange = 12.0;
    if combat { talkRange = 25.0; }
    let nearby = Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) <= talkRange;
    for entry in entries {
      this.ObserveQuest(entry as JournalQuest, journal, player, panam, now, combat, nearby);
    }
    this.ObserveTrackedStory(journal, player, panam, now, combat);
    let pois = this.NearbyScannerPois(player);
    for poi in pois { this.ObservePoi(poi, journal, player, panam, now, combat, nearby); }
    if IsDefined(this.m_talkCandidate) && !this.m_talkAmbiguous {
      let health = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(
        Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
      this.m_talkCandidate.ObserveTalk(now, combat, health);
    }
    if this.m_traceScan {
      PHELog.Trace(game, "jobs", "the first active-job scan finished: " + IntToString(this.m_scanNodes)
        + " nodes, " + IntToString(this.m_scanPositionCalls) + " position queries, " + IntToString(this.m_scanDistanceCalls)
        + " cached-distance queries, " + IntToString(this.m_scanChildCalls) + " child queries, "
        + IntToString(this.m_scanMapEntries) + " map entries, " + IntToString(this.m_scanPoiCandidates)
        + " nearby scanner candidates, " + IntToString(this.m_scanSavedQueries) + " saved-state queries.");
    }
  }

  private func ObserveQuest(job: ref<JournalQuest>, journal: ref<JournalManager>, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float, combat: Bool, nearby: Bool) -> Void {
    if this.m_traceScan && IsDefined(job) { PHELog.Trace(this.GetGameInstance(), "jobs", "classifying " + job.GetId() + "."); }
    if !IsNameValid(PHEJobs.Category(job)) { return; }
    if NotEquals(journal.GetEntryState(job), gameJournalEntryState.Active) { return; }
    let hash = Cast<Uint32>(journal.GetEntryHash(job));
    if GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(PHEJobs.Receipt(hash)) > 0 { return; }
    this.m_distanceBudget = 32;
    let distance = this.ObjectiveDistance(journal, job, player.GetWorldPosition(), 0);
    if distance < 0.0 || distance > 80.0 { return; }
    let siteRange = 28.0;
    if combat { siteRange = 50.0; }
    this.RecordWitness(hash, player, panam, now, combat, false, -1, -1, nearby && distance <= siteRange);
  }
  private func ObserveTrackedStory(journal: ref<JournalManager>, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float, combat: Bool) -> Void {
    if !PHEConfig.Get(this.GetGameInstance()).questCommentary { return; }
    let tracked: ref<JournalEntry> = journal.GetTrackedEntry();
    if !IsDefined(tracked) || NotEquals(journal.GetEntryState(tracked), gameJournalEntryState.Active) { return; }
    let parent: ref<JournalEntry> = tracked;
    let depth = 0;
    while IsDefined(parent) && !IsDefined(parent as JournalQuest) && depth < 8 {
      parent = journal.GetParentEntry(parent);
      depth += 1;
    }
    let quest = parent as JournalQuest;
    if !IsDefined(quest) || StrBeginsWith(quest.GetId(), "phe_")
      || !Equals(quest.GetType(), gameJournalQuestType.MainQuest) && !Equals(quest.GetType(), gameJournalQuestType.SideQuest)
      || IsNameValid(PHEJobs.Category(quest)) { return; }
    // Observe only the selected story objective, with its own fixed budget.
    // Unfiltered enumeration and rewards remain unchanged for ordinary jobs.
    this.m_distanceBudget = 32;
    let distance = this.ObjectiveDistance(journal, tracked, player.GetWorldPosition(), 0);
    if distance < 0.0 || distance > 80.0 { return; }
    this.RecordWitness(Cast<Uint32>(journal.GetEntryHash(tracked)), player, panam, now, combat, false, -1, -1);
  }

  private func ObservePoi(poi: ref<PointOfInterestMappin>, journal: ref<JournalManager>, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float, combat: Bool, nearby: Bool) -> Void {
    let linked = journal.GetEntry(poi.GetJournalQuestPathHash()) as JournalQuest;
    if IsNameValid(PHEJobs.Category(linked)) {
      // A linked eligible quest owns its receipt and callback, never both paths.
      this.ObserveQuest(linked, journal, player, panam, now, combat, nearby);
      return;
    }
    let hash = poi.GetJournalPathHash();
    let entry = journal.GetEntry(hash) as JournalPointOfInterestMappin;
    if !IsDefined(entry) || StrBeginsWith(entry.GetId(), "phe_")
      || NotEquals(journal.GetEntryState(entry), gameJournalEntryState.Active)
      || GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(PHEJobs.Receipt(hash)) > 0 { return; }
    let phase: Uint16;
    let variant: Uint16;
    let active: Bool;
    this.m_scanSavedQueries += 1;
    if !GameInstance.GetMappinSystem(this.GetGameInstance()).GetPointOfInterestMappinSavedState(hash, phase, variant, active)
      || Cast<Int32>(phase) != EnumInt(poi.GetPhase()) || Cast<Int32>(variant) != EnumInt(poi.GetVariant())
      || Cast<Int32>(phase) == EnumInt(gamedataMappinPhase.CompletedPhase) { return; }
    let siteRange = 28.0;
    if combat { siteRange = 50.0; }
    let closeToSite = Vector4.Distance(poi.GetWorldPosition(), player.GetWorldPosition()) <= siteRange;
    this.RecordWitness(hash, player, panam, now, combat, true, Cast<Int32>(variant), Cast<Int32>(phase), nearby && closeToSite);
  }

  private func RecordWitness(hash: Uint32, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float, combat: Bool, poi: Bool, variant: Int32, phase: Int32, opt talkCandidate: Bool) -> Void {
    let actorId = panam.GetEntityID();
    let playerPos = player.GetWorldPosition();
    let seen = this.Witness(hash);
    let earnedBefore = IsDefined(seen) && Equals(seen.actor, actorId) && now - seen.seenAt <= 180.0
      && Vector4.Distance(playerPos, seen.site) <= 120.0 && (seen.seconds >= 6.0 || seen.combat);
    if !IsDefined(seen) {
      if ArraySize(this.m_seen) >= 32 { return; }
      seen = new PHEJobWitness();
      seen.hash = hash;
      seen.actor = actorId;
      seen.seenAt = now;
      seen.site = playerPos;
      seen.siteSeenAt = now;
      ArrayPush(this.m_seen, seen);
    }
    let elapsed = now - seen.seenAt;
    let staleSite = seen.siteSeenAt > 0.0 && (now - seen.siteSeenAt > 180.0 || Vector4.Distance(playerPos, seen.site) > 120.0);
    let replacedActor = NotEquals(seen.actor, actorId);
    if replacedActor || staleSite {
      seen.actor = actorId;
      seen.seconds = 0.0;
      seen.combat = false;
      seen.ResetTalk();
    }
    if !replacedActor && !staleSite && elapsed > 0.0 && elapsed <= 4.0 {
      seen.seconds += MinF(elapsed, 2.5);
    }
    seen.seenAt = now;
    seen.combat = seen.combat || combat;
    seen.site = playerPos;
    seen.siteSeenAt = now;
    seen.poi = poi;
    seen.poiVariant = variant;
    seen.poiPhase = phase;
    if talkCandidate {
      if !IsDefined(this.m_talkCandidate) {
        this.m_talkCandidate = seen;
      } else if this.m_talkCandidate.hash != hash {
        // One fight can happen within range of multiple locations. None of
        // those locations can claim the same sample as unique evidence.
        this.m_talkAmbiguous = true;
      }
    }
    if !combat && !seen.combat && seen.seconds >= 6.0 {
      PHEActivities.Get(this.GetGameInstance()).ObserveArrival(hash, seen.actor, seen.site);
    }
    if !earnedBefore && (seen.seconds >= 6.0 || seen.combat) {
      PHELog.Trace(this.GetGameInstance(), "jobs", "shared participation observed for hash " + ToString(hash)
        + ", actor " + EntityID.ToDebugString(seen.actor) + ".");
    }
  }

  // Eligibility is frozen at success. Arriving after the job grants no credit.
  public func Complete(job: ref<JournalQuest>, hash: Uint32, player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, out context: PHEJobTalkContext) -> CName {
    let game = this.GetGameInstance();
    let category = PHEJobs.Category(job);
    let facts = GameInstance.GetQuestsSystem(game);
    let journal = GameInstance.GetJournalManager(game);
    if !IsNameValid(category) || !IsDefined(player) || player.IsDead() || !IsDefined(panam)
      || NotEquals(journal.GetEntryState(job), gameJournalEntryState.Succeeded)
      || Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 25.0
      || facts.GetFact(PHEJobs.Receipt(hash)) > 0 || !PHECompanion.Get(game).PraiseAllowed() { return n""; }
    let seen = this.Witness(hash);
    if !this.Eligible(seen, player, panam, this.Now()) { return n""; }
    if Equals(category, n"partner_job_story") && facts.GetFact(n"sq025_deep_done") <= 0 { return n""; }
    facts.SetFact(PHEJobs.Receipt(hash), 1);
    context = seen.TalkContext();
    PHELog.Info(game, "jobs", "shared completion " + job.GetId() + ", type " + ToString(job.GetType())
      + ", actor " + EntityID.ToDebugString(seen.actor) + ", observed " + FloatToStringPrec(seen.seconds, 1) + " s, V combat observed " + (seen.combat ? "yes" : "no") + ".");
    return category;
  }

  public func Inspect() -> String {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(player) { return "shared job inspection unavailable: no player"; }
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    let entries: array<wref<JournalEntry>>;
    journal.GetQuests(context, entries);
    let text = "shared job witnesses " + IntToString(ArraySize(this.m_seen));
    let listed: Int32 = 0;
    for entry in entries {
      let job = entry as JournalQuest;
      if IsNameValid(PHEJobs.Category(job)) {
        this.m_distanceBudget = 32;
        text += "\n" + job.GetId() + " [" + ToString(job.GetType()) + "] distance " + FloatToStringPrec(this.ObjectiveDistance(journal, job, player.GetWorldPosition(), 0), 1);
        listed += 1;
        if listed >= 16 { return text; }
      }
    }
    let pois = this.NearbyScannerPois(player);
    for poi in pois {
      let hash = poi.GetJournalPathHash();
      let entry = journal.GetEntry(hash) as JournalPointOfInterestMappin;
      if IsDefined(entry) {
        let seen = this.Witness(hash);
        let phase: Uint16;
        let variant: Uint16;
        let active: Bool;
        let saved = GameInstance.GetMappinSystem(this.GetGameInstance()).GetPointOfInterestMappinSavedState(hash, phase, variant, active);
        text += "\n" + entry.GetId() + " [scanner " + ToString(poi.GetVariant()) + "] distance "
          + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), poi.GetWorldPosition()), 1)
          + ", phase " + ToString(poi.GetPhase()) + ", saved "
          + (saved ? IntToString(Cast<Int32>(phase)) + "/" + IntToString(Cast<Int32>(variant)) : "unavailable")
          + (IsDefined(seen) ? ", observed " + FloatToStringPrec(seen.seconds, 1) + " s" : ", not witnessed");
        listed += 1;
        if listed >= 16 { return text; }
      }
    }
    return text;
  }
}
