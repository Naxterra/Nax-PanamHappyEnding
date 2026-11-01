module PanamHappyEnding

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
// Her field talk (driving, morning, night, quiet moments, worry, reunions) lives in PHECompanion.
public class PHEPartner extends ScriptableSystem {
  private let m_apartSince: Float;
  private let m_wasWithV: Bool;
  private let m_closeTicks: Int32;
  private let m_evening: array<String>;
  private let m_eveningSpeaker: wref<ScriptedPuppet>;
  private let m_lineStarted: Bool;
  private let m_lineRequest: Int32;
  private let m_lastHint: Float;

  public final static func Get(game: GameInstance) -> ref<PHEPartner> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEPartner") as PHEPartner;
  }

  public static func QuestPath() -> String { return "quests/main_quest/prologue/phe_evenings"; }
  public static func ObjectivePath() -> String { return "quests/main_quest/prologue/phe_evenings/together/evening_at_camp"; }
  public static func TextsPath() -> String { return "contacts/panam/phe_partner_texts"; }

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

  // True once V and Panam are together: the night in the Basilisk happened, or they are married.
  public static func IsPartner(game: GameInstance) -> Bool {
    let quests: ref<QuestsSystem> = GameInstance.GetQuestsSystem(game);
    return quests.GetFact(n"sq027_panam_lover") > 0 || quests.GetFact(n"phe_married") > 0;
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

  private func Hour() -> Int32 {
    return GameTime.Hours(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "partner", text);
  }

  private func SetEntry(path: String, className: String, state: gameJournalEntryState) -> Void {
    GameInstance.GetJournalManager(this.GetGameInstance()).ChangeEntryState(path, className, state, JournalNotifyOption.Notify);
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_apartSince = 0.0;
    this.m_wasWithV = false;
    this.m_closeTicks = 0;
    ArrayClear(this.m_evening);
    this.m_lineStarted = false;
  }

  // ---------------------------------------------------------------- tick

  // Called once per second by the companion tick. withV is true while the Night City Allies
  // companion Panam is within 25 m of V.
  public func Tick(player: ref<PlayerPuppet>, withV: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if !IsDefined(player) || !PHEPartner.IsPartner(game) {
      return;
    }
    let config: ref<PHEConfig> = PHEConfig.Get(game);
    if withV {
      this.m_wasWithV = true;
      this.m_apartSince = 0.0;
    } else if this.m_wasWithV || this.m_apartSince <= 0.0 {
      this.m_wasWithV = false;
      this.m_apartSince = this.Now();
    }
    if config.partnerTexts && !withV {
      this.TickTexts();
    }
    if config.partnerEvenings {
      this.TickEvening(player);
    }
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
    this.SetEntry(PHEPartner.TextsPath(), "gameJournalPhoneConversation", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.TextsPath() + "/" + id, "gameJournalPhoneMessage", gameJournalEntryState.Active);
    this.SetFactValue(n"phe_partner_text_index", sent + 1);
    this.SetFactValue(n"phe_partner_text_day", today + 1);
    this.Log("Panam texted " + id + " (" + IntToString(sent + 1) + " of " + IntToString(ArraySize(ids)) + ").");
    if StrContains(id, "invite") && PHEConfig.Get(this.GetGameInstance()).partnerEvenings {
      this.Invite(today);
    }
  }

  // ---------------------------------------------------------------- evenings

  // phe_evening_invite_day holds the invited game day + 1 (0 means no open invitation).
  private func Invite(today: Int32) -> Void {
    this.SetFactValue(n"phe_evening_invite_day", today + 1);
    this.SetEntry(PHEPartner.QuestPath(), "gameJournalQuest", gameJournalEntryState.Active);
    this.SetEntry("quests/main_quest/prologue/phe_evenings/together", "gameJournalQuestPhase", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.ObjectivePath(), "gameJournalQuestObjective", gameJournalEntryState.Active);
    this.SetEntry(PHEPartner.ObjectivePath() + "/phe_evening_marker", "gameJournalQuestMapPin", gameJournalEntryState.Active);
    this.Log("Panam invited V to the camp tonight.");
  }

  private func CloseInvitation(state: gameJournalEntryState, reason: String) -> Void {
    this.SetFactValue(n"phe_evening_invite_day", 0);
    this.SetEntry(PHEPartner.ObjectivePath() + "/phe_evening_marker", "gameJournalQuestMapPin", gameJournalEntryState.Inactive);
    this.SetEntry(PHEPartner.ObjectivePath(), "gameJournalQuestObjective", state);
    ArrayClear(this.m_evening);
    this.m_lineStarted = false;
    this.Log(reason);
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
      this.CloseInvitation(gameJournalEntryState.Inactive, "the evening invitation passed without V coming to the camp.");
      return;
    }
    if !tonight {
      return;
    }
    if ArraySize(this.m_evening) > 0 {
      this.SpeakEvening(player);
      return;
    }
    let atCamp: Bool = Vector4.Distance(player.GetWorldPosition(), PHETowerArrival.MarkerPosition()) <= 40.0;
    let panam: ref<ScriptedPuppet> = this.PanamNear(player, 6.0);
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    let quiet: Bool = IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0;
    if atCamp && IsDefined(panam) && !quiet && !PHEVoice.Get(this.GetGameInstance()).IsBusy() {
      this.m_closeTicks += 1;
    } else {
      this.m_closeTicks = 0;
    }
    if atCamp && !IsDefined(panam) && this.Now() - this.m_lastHint > 120.0 {
      this.m_lastHint = this.Now();
      PHEDeps.Notify(this.GetGameInstance(), "Panam is somewhere in the camp tonight. Find her and stay with her for a moment.");
    }
    if this.m_closeTicks >= 5 {
      this.m_closeTicks = 0;
      this.m_eveningSpeaker = panam;
      this.m_evening = this.PlanEvening();
      this.Log("V and Panam spend the evening together at the camp (" + IntToString(ArraySize(this.m_evening)) + " lines).");
    }
  }

  // Any Panam close to V: the companion, or the camp's own Panam if she is not following V.
  private func PanamNear(player: ref<PlayerPuppet>, range: Float) -> ref<ScriptedPuppet> {
    let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(this.GetGameInstance(), player, range);
    let i: Int32 = 0;
    while i < ArraySize(found) {
      if !found[i].IsDead() {
        return found[i];
      }
      i += 1;
    }
    return null;
  }

  // One line that she is glad V came, then two quieter lines (her married lines once married).
  private func PlanEvening() -> array<String> {
    let plan: array<String>;
    let welcome: array<String> = PHEVoiceBank.Category(n"evening_invite");
    let quiet: array<String> = PHEPartner.IsMarried(this.GetGameInstance()) ? PHEVoiceBank.Category(n"married") : PHEVoiceBank.Category(n"quiet_moment");
    if ArraySize(welcome) > 0 {
      ArrayPush(plan, welcome[RandRange(0, ArraySize(welcome))]);
    }
    let count: Int32 = ArraySize(quiet);
    if count > 0 {
      let first: Int32 = RandRange(0, count);
      ArrayPush(plan, quiet[first]);
      if count > 1 {
        ArrayPush(plan, quiet[(first + 1 + RandRange(0, count - 1)) % count]);
      }
    }
    return plan;
  }

  // Speaks the evening lines one by one on the Panam V found. A line only counts once Audioware
  // confirmed it; a refused line is dropped and logged, because the evening is not a story step.
  private func SpeakEvening(player: ref<PlayerPuppet>) -> Void {
    let voice: ref<PHEVoice> = PHEVoice.Get(this.GetGameInstance());
    if voice.IsBusy() {
      return;
    }
    if this.m_lineStarted {
      this.m_lineStarted = false;
      let outcome: Int32 = voice.OutcomeOf(this.m_lineRequest);
      if outcome < 0 {
        PHELog.Warn(this.GetGameInstance(), "partner", "an evening line did not play.");
      }
      ArrayErase(this.m_evening, 0);
      if ArraySize(this.m_evening) == 0 {
        let evenings: Int32 = this.Fact(n"phe_evenings_together") + 1;
        this.SetFactValue(n"phe_evenings_together", evenings);
        this.CloseInvitation(gameJournalEntryState.Succeeded, "the evening together is done (" + IntToString(evenings) + " so far).");
        return;
      }
    }
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    if IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0 {
      return;
    }
    let speaker: ref<ScriptedPuppet> = this.m_eveningSpeaker;
    if !IsDefined(speaker) || Vector4.Distance(player.GetWorldPosition(), speaker.GetWorldPosition()) > 10.0 {
      return; // She waits for V to come back to her.
    }
    if voice.Say(speaker, this.m_evening[0], n"evening") {
      this.m_lineStarted = true;
      this.m_lineRequest = voice.CurrentRequest();
    } else {
      ArrayErase(this.m_evening, 0);
    }
  }

  // ---------------------------------------------------------------- test entry points

  public func Status() -> String {
    let game: GameInstance = this.GetGameInstance();
    let ids: array<String> = PHEPartner.TextIds();
    return "partner " + (PHEPartner.IsPartner(game) ? "yes" : "no") + ", married " + (PHEPartner.IsMarried(game) ? "yes" : "no")
      + ", texts sent " + IntToString(this.Fact(n"phe_partner_text_index")) + " of " + IntToString(ArraySize(ids))
      + ", invitation " + (this.Fact(n"phe_evening_invite_day") > 0 ? "open for game day " + IntToString(this.Fact(n"phe_evening_invite_day") - 1) : "none")
      + ", evenings together " + IntToString(this.Fact(n"phe_evenings_together"))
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

  // Opens an invitation for tonight and moves the clock to 20:00, for test sessions.
  public func DebugInvite() -> Void {
    this.Invite(this.Today());
    GameInstance.GetTimeSystem(this.GetGameInstance()).SetGameTimeByHMS(20, 0, 0);
  }
}
