module PanamHappyEnding

// What V does that Panam reacts to, detected from the game's own data. Every detection is logged.
//
// - A paid joytoy: the payment of one of the game's four joytoys (Jig-Jig Street and the Glen,
//   female and male). Their payments carry their own economic assignments, so other payments
//   never count, and the Skye and Angel dolls in Automatic Love (q105) do not either, because the
//   story pays them through the quest's own assignment. Joytoys added by other mods are not seen.
// - Another romance: the facts the other romances' own scenes set at their milestones (Kerry for
//   male V; Judy and River for female V are watched as well). The 2.0 "slept with" counters are
//   left out, because it is not known whether the game also sets them from earlier history, which
//   would blame V for something before the Basilisk night. Flirting sets no fact and cannot be
//   detected. Meredith Stout is left out on purpose, because she belongs to a story quest before
//   the Basilisk night.
// - Violence: V kills civilians or police while Panam is with V. A non-lethal takedown never
//   counts, and police count only while V is wanted, so police who are a quest's enemies do not.
//   One kill gets a sharp line from her, a second within ten minutes makes her angry for a while.
// The reactions themselves live in PHERelationship (grudge, mood, texts) and PHECompanion (her
// line). Relationship penalties and criticism require the Basilisk relationship and the
// "jealousy" switch. Neutral praise exclusions apply to every field companion.
public class PHEFactWatch extends IScriptable {
  public let fact: CName;
  public let id: Uint32;
  public let events: wref<PHEEvents>;

  public func OnChange(value: Int32) -> Void {
    if IsDefined(this.events) {
      this.events.OnRivalFact(this.fact, value);
    }
  }
}

public class PHEEvents extends ScriptableSystem {
  private let m_watches: array<ref<PHEFactWatch>>;
  private let m_policePendingAt: Float;
  private let m_policePendingMoral: Bool;
  private let m_killTimes: array<Float>;

  public final static func Get(game: GameInstance) -> ref<PHEEvents> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEEvents") as PHEEvents;
  }

  // The same classification is used by moral reactions and combat praise. A
  // passer-by can become hostile after V attacks; hostility does not make that
  // character a gang enemy. The prevention exemption still gates moral counts
  // in OnKillRewardEvent, separately from whether a kill deserves praise.
  public static func IsCivilianVictim(victim: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(victim) && !victim.IsCharacterGanger()
      && (victim.IsCharacterCivilian() || victim.IsCrowd() || victim.IsVendor());
  }

  public static func ExcludesKillPraise(victim: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(victim) && (victim.IsPrevention() || PHEEvents.IsCivilianVictim(victim));
  }

  // The milestone facts of the other romances. Each one rises when the moment happens.
  public static func RivalFacts() -> array<CName> {
    let facts: array<CName>;
    ArrayPush(facts, n"sq017_kerry_kiss");
    ArrayPush(facts, n"sq028_05_sex_scene_started");
    ArrayPush(facts, n"sq028_kerry_sex");
    ArrayPush(facts, n"sq030_sex_done");
    ArrayPush(facts, n"sq029_river_had_sex");
    return facts;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "events", text);
  }

  private func Active() -> Bool {
    let game: GameInstance = this.GetGameInstance();
    return PHEConfig.Get(game).jealousy && PHEPartner.IsPartner(game);
  }

  // ---------------------------------------------------------------- lifecycle

  // Fact listeners only fire on a change, so a save that already has a fact set never counts. They
  // are registered again for every new player, and removed when the player goes away.
  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) {
      return;
    }
    this.Unwatch();
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(this.GetGameInstance());
    let facts: array<CName> = PHEEvents.RivalFacts();
    let i: Int32 = 0;
    while i < ArraySize(facts) {
      let watch: ref<PHEFactWatch> = new PHEFactWatch();
      watch.fact = facts[i];
      watch.events = this;
      watch.id = quests.RegisterListener(facts[i], watch, n"OnChange");
      ArrayPush(this.m_watches, watch);
      i += 1;
    }
    this.m_policePendingAt = 0.0;
    this.m_policePendingMoral = false;
    ArrayClear(this.m_killTimes);
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) {
      this.Unwatch();
    }
  }

  private func Unwatch() -> Void {
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(this.GetGameInstance());
    let i: Int32 = 0;
    while i < ArraySize(this.m_watches) {
      quests.UnregisterListener(this.m_watches[i].fact, this.m_watches[i].id);
      i += 1;
    }
    ArrayClear(this.m_watches);
  }

  // ---------------------------------------------------------------- detections

  public func OnRivalFact(fact: CName, value: Int32) -> Void {
    if value <= 0 {
      return;
    }
    this.Log("another romance: " + NameToString(fact) + " -> " + IntToString(value) + ".");
    if !this.Active() {
      return;
    }
    let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
    if IsDefined(relationship) {
      relationship.OnJealousy(4, "V was with another romance (" + NameToString(fact) + ")");
    }
  }

  public func OnJoytoyPaid(assignment: TweakDBID) -> Void {
    this.Log("joytoy paid: " + TDBID.ToStringDEBUG(assignment) + ".");
    if !this.Active() {
      return;
    }
    let game: GameInstance = this.GetGameInstance();
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if IsDefined(relationship) {
      relationship.OnJealousy(3, "V paid a joytoy");
    }
    // If she is close enough to see it, she says so at once.
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if IsDefined(companion) {
      companion.SpeakNow(n"jealous", 60.0);
    }
  }

  // Praise suppression is observational and always applies. Moral penalties and
  // criticism require the relationship setting and exclude quest-exempt victims.
  public func OnInnocentKilled(victim: ref<ScriptedPuppet>, police: Bool, opt moralExempt: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if !IsDefined(victim) || !IsDefined(companion) || !companion.IsWithV() {
      return;
    }
    if police {
      // A police kill counts only once V is wanted, which the next tick checks.
      if this.m_policePendingAt <= 0.0 {
        this.m_policePendingMoral = false;
      }
      this.m_policePendingAt = this.Now();
      this.m_policePendingMoral = this.m_policePendingMoral || (!moralExempt && this.Active());
      companion.HoldCombatPraise(6.0);
      return;
    }
    companion.SuppressViolencePraise();
    if !moralExempt && this.Active() {
      this.CountKill("a civilian (" + TDBID.ToStringDEBUG(victim.GetRecordID()) + ")");
    }
  }

  private func CountKill(what: String) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let now: Float = this.Now();
    this.Log("V killed " + what + " with Panam along.");
    let i: Int32 = ArraySize(this.m_killTimes) - 1;
    while i >= 0 {
      if now - this.m_killTimes[i] > 600.0 {
        ArrayErase(this.m_killTimes, i);
      }
      i -= 1;
    }
    ArrayPush(this.m_killTimes, now);
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if IsDefined(companion) {
      companion.OnWitnessedViolence();
    }
    if ArraySize(this.m_killTimes) >= 2 {
      let relationship: ref<PHERelationship> = PHERelationship.Get(game);
      if IsDefined(relationship) {
        relationship.OnViolence("V killed innocent people with her along");
      }
      ArrayClear(this.m_killTimes);
    }
  }

  // Called every second by the companion tick.
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if this.m_policePendingAt <= 0.0 || !IsDefined(player) {
      return;
    }
    let wanted: Bool = player.GetPreventionSystem().GetHeatStageAsInt() > 0u;
    if wanted {
      this.m_policePendingAt = 0.0;
      let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
      if IsDefined(companion) {
        companion.SuppressViolencePraise();
      }
      if this.m_policePendingMoral && this.Active() {
        this.CountKill("a police officer while wanted");
      }
      this.m_policePendingMoral = false;
    } else if this.Now() - this.m_policePendingAt > 5.0 {
      this.m_policePendingAt = 0.0;
      this.m_policePendingMoral = false;
      this.Log("V killed a police officer, but no wanted state was observed within 5 s, so it does not count as wanted police violence.");
    }
  }

  // ---------------------------------------------------------------- test entry points

  public func DebugJoytoy() -> Void {
    this.OnJoytoyPaid(t"EconomicAssignment.cheap_female_prostitute");
  }

  public func DebugRival() -> Void {
    this.OnRivalFact(n"sq028_kerry_sex", 1);
  }

  public func DebugViolence() -> Void {
    if this.Active() {
      this.CountKill("a civilian (test)");
    }
  }
}

// The game's joytoys are paid through a blueline payment with their own economic assignment.
@addMethod(PaymentBalanced_ScriptConditionType)
public func PHEAssignment() -> TweakDBID {
  return this.m_questAssignment;
}

@wrapMethod(PaymentConditionTypeBase)
public func ExecuteBluelineAction(playerObject: ref<GameObject>) -> Void {
  wrappedMethod(playerObject);
  let balanced: ref<PaymentBalanced_ScriptConditionType> = this as PaymentBalanced_ScriptConditionType;
  if !IsDefined(balanced) || !IsDefined(playerObject) || this.IsInverted() || !this.IsPaidWhenSucceeded() {
    return;
  }
  let id: TweakDBID = balanced.PHEAssignment();
  if id == t"EconomicAssignment.cheap_female_prostitute" || id == t"EconomicAssignment.cheap_male_prostitute"
    || id == t"EconomicAssignment.expensive_female_prostitute" || id == t"EconomicAssignment.expensive_male_prostitute" {
    let events: ref<PHEEvents> = PHEEvents.Get(playerObject.GetGame());
    if IsDefined(events) {
      events.OnJoytoyPaid(id);
    }
  }
}

// Kills the game credits to V. Defeat (a non-lethal takedown) never counts. Gangers are never
// civilians. The game's "do not trigger the police" tag excludes moral penalties,
// while observational praise suppression remains independent of that exemption.
@wrapMethod(ScriptedPuppet)
protected cb func OnKillRewardEvent(evt: ref<KillRewardEvent>) -> Bool {
  let result: Bool = wrappedMethod(evt);
  if !IsDefined(evt) || !Equals(evt.killType, gameKillType.Normal) || !IsDefined(this as PlayerPuppet) {
    return result;
  }
  let victim: ref<ScriptedPuppet> = evt.victim as ScriptedPuppet;
  if !IsDefined(victim) || victim.GetRecordID() == t"Character.Panam" {
    return result;
  }
  let events: ref<PHEEvents> = PHEEvents.Get(this.GetGame());
  if !IsDefined(events) {
    return result;
  }
  let moralExempt: Bool = NPCManager.HasTag(victim.GetRecordID(), n"DoNotTriggerPrevention");
  if victim.IsPrevention() {
    events.OnInnocentKilled(victim, true, moralExempt);
  } else if PHEEvents.IsCivilianVictim(victim) {
    events.OnInnocentKilled(victim, false, moralExempt);
  }
  return result;
}
