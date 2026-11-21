module PanamHappyEnding

// The relationship model: one place that decides how Panam feels about V, so everything she says
// and does follows the same state instead of a set of separate scenes.
//
// - Stage: lover from the night in the Basilisk (sq027_panam_lover, only read), partner after the
//   Tower reunion, married after the epilogue (phe_married).
// - Closeness, 0 to 100 (phe_closeness holds the value + 1, so 0 means "not started yet" and the
//   model starts at 60). It rises with time together, evenings, mornings and jobs, and falls with
//   missed invitations and long absences.
// - Mood (phe_mood): calm, happy, worried, annoyed, angry or hurt. Happy, worried and annoyed fade
//   back to calm at the game minute stored in phe_mood_until. Angry and hurt stay while she holds a
//   grudge.
// - Grudges: things she remembers until a make-up evening at the camp ends them: a missed evening
//   invitation (phe_grudge_missed), three game days without seeing her (phe_grudge_absence), a paid
//   joytoy (phe_grudge_joytoy) and a night with another romance (phe_grudge_rival). Each grudge
//   sends one text of its own thread that also invites V to the camp tonight, which is the way to
//   make up. PHEEvents detects the joytoy and the other romance.
// While she is annoyed, angry or hurt, her tender lines become short, cold ones, she greets V
// coldly, her sweet texts wait, and she will not kiss, hug or hold V (the Night City Allies menu
// hides them). The switch "moods" turns all of this off; she is then always calm.
public class PHERelationship extends ScriptableSystem {
  private let m_togetherSeconds: Float;
  private let m_lastTick: Float;
  private let m_scanTick: Int32;
  private let m_nearHer: Bool;

  public final static func Get(game: GameInstance) -> ref<PHERelationship> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHERelationship") as PHERelationship;
  }

  public static func MoodCalm() -> Int32 { return 0; }
  public static func MoodHappy() -> Int32 { return 1; }
  public static func MoodWorried() -> Int32 { return 2; }
  public static func MoodAnnoyed() -> Int32 { return 3; }
  public static func MoodAngry() -> Int32 { return 4; }
  public static func MoodHurt() -> Int32 { return 5; }

  public static func MoodName(mood: Int32) -> String {
    switch mood {
      case 1: return "happy";
      case 2: return "worried";
      case 3: return "annoyed";
      case 4: return "angry";
      case 5: return "hurt";
      default: return "calm";
    }
  }

  // The threads of her mood texts, in the order of the grudge numbers below. Each id containing
  // "invite" also invites V to the camp tonight. The ids match source\epilogue\epilogue.json
  // (mood_conversations).
  public static func ThreadIds(grudge: Int32) -> array<String> {
    let ids: array<String>;
    if grudge == 1 {
      ArrayPush(ids, "phe_mood_missed_invite_01");
      ArrayPush(ids, "phe_mood_missed_invite_02");
      ArrayPush(ids, "phe_mood_missed_invite_03");
    } else if grudge == 2 {
      ArrayPush(ids, "phe_mood_absence_invite_01");
      ArrayPush(ids, "phe_mood_absence_invite_02");
      ArrayPush(ids, "phe_mood_absence_invite_03");
    } else if grudge == 3 {
      ArrayPush(ids, "phe_mood_joytoy_invite_01");
      ArrayPush(ids, "phe_mood_joytoy_invite_02");
      ArrayPush(ids, "phe_mood_joytoy_invite_03");
    } else if grudge == 4 {
      ArrayPush(ids, "phe_mood_rival_invite_01");
      ArrayPush(ids, "phe_mood_rival_invite_02");
      ArrayPush(ids, "phe_mood_rival_invite_03");
    } else if grudge == PHERelationship.MakeUpThread() {
      ArrayPush(ids, "phe_mood_makeup_01");
      ArrayPush(ids, "phe_mood_makeup_02");
      ArrayPush(ids, "phe_mood_makeup_03");
    }
    return ids;
  }

  public static func ThreadPath(grudge: Int32) -> String {
    switch grudge {
      case 1: return "contacts/panam/phe_mood_missed";
      case 2: return "contacts/panam/phe_mood_absence";
      case 3: return "contacts/panam/phe_mood_joytoy";
      case 4: return "contacts/panam/phe_mood_rival";
      default: return "contacts/panam/phe_mood_makeup";
    }
  }

  public static func GrudgeFact(grudge: Int32) -> CName {
    switch grudge {
      case 1: return n"phe_grudge_missed";
      case 2: return n"phe_grudge_absence";
      case 3: return n"phe_grudge_joytoy";
      case 4: return n"phe_grudge_rival";
      default: return n"";
    }
  }

  public static func GrudgeName(grudge: Int32) -> String {
    switch grudge {
      case 1: return "a missed evening";
      case 2: return "days without seeing her";
      case 3: return "a joytoy";
      case 4: return "another romance";
      default: return "nothing";
    }
  }

  public static func GrudgeCount() -> Int32 { return 4; }

  // Each grudge thread has its own pending flag, so a newer grudge never swallows the text of an
  // older one that has not gone out yet.
  public static func PendingFact(grudge: Int32) -> CName {
    return StringToName("phe_mood_text_pending_" + IntToString(grudge));
  }

  // The thread of texts she sends the morning after a make-up evening.
  public static func MakeUpThread() -> Int32 { return 9; }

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

  // Minutes since the start of the game clock, which keeps counting across days.
  private func GameMinute() -> Int32 {
    let time: GameTime = GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime();
    return GameTime.Days(time) * 1440 + GameTime.Hours(time) * 60 + GameTime.Minutes(time);
  }

  private func Hour() -> Int32 {
    return GameTime.Hours(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Today() -> Int32 {
    return GameTime.Days(GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime());
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "relationship", text);
  }

  private func Enabled() -> Bool {
    return PHEConfig.Get(this.GetGameInstance()).moods && PHEPartner.IsPartner(this.GetGameInstance());
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_togetherSeconds = 0.0;
    this.m_lastTick = 0.0;
    this.m_nearHer = false;
  }

  // ---------------------------------------------------------------- the model

  // 1 lover, 2 partner, 3 married, 0 not together.
  public func Stage() -> Int32 {
    if this.Fact(n"phe_married") > 0 {
      return 3;
    }
    if this.Fact(n"phe_tower_reunion_scene_done") > 0 || this.Fact(n"phe_panam_reconciled") > 0 {
      return 2;
    }
    return this.Fact(n"sq027_panam_lover") > 0 ? 1 : 0;
  }

  public static func StageName(stage: Int32) -> String {
    switch stage {
      case 1: return "lovers";
      case 2: return "partners";
      case 3: return "married";
      default: return "not together";
    }
  }

  public func Closeness() -> Int32 {
    let stored: Int32 = this.Fact(n"phe_closeness");
    return stored > 0 ? stored - 1 : 60;
  }

  public func ChangeCloseness(delta: Int32, reason: String) -> Void {
    let before: Int32 = this.Closeness();
    let after: Int32 = Max(0, Min(100, before + delta));
    this.SetFactValue(n"phe_closeness", after + 1);
    if after != before {
      this.Log("closeness " + IntToString(before) + " -> " + IntToString(after) + " (" + reason + ").");
    }
  }

  // Her mood. With the switch off, or before the Basilisk night, she is always calm.
  public func Mood() -> Int32 {
    if !this.Enabled() {
      return PHERelationship.MoodCalm();
    }
    return this.Fact(n"phe_mood");
  }

  // Sets her mood for the given game hours; zero clears the timed expiry.
  public func SetMood(mood: Int32, hours: Int32, reason: String) -> Void {
    let before: Int32 = this.Fact(n"phe_mood");
    this.SetFactValue(n"phe_mood", mood);
    this.SetFactValue(n"phe_mood_until", hours > 0 ? this.GameMinute() + hours * 60 + 1 : 0);
    this.Log("mood " + PHERelationship.MoodName(before) + " -> " + PHERelationship.MoodName(mood)
      + (hours > 0 ? " for " + IntToString(hours) + " game hours" : "") + " (" + reason + ").");
  }

  public func HasGrudge() -> Bool {
    if !this.Enabled() {
      return false;
    }
    let i: Int32 = 1;
    while i <= PHERelationship.GrudgeCount() {
      if this.Fact(PHERelationship.GrudgeFact(i)) > 0 {
        return true;
      }
      i += 1;
    }
    return false;
  }

  public func OnlyMissedEveningGrudge() -> Bool {
    if !this.Enabled() { return false; }
    if this.Fact(n"phe_grudge_missed") <= 0 { return false; }
    if this.Fact(n"phe_grudge_absence") > 0 { return false; }
    if this.Fact(n"phe_grudge_joytoy") > 0 { return false; }
    if this.Fact(n"phe_grudge_rival") > 0 { return false; }
    return true;
  }

  public func ResolveMissedEveningFollowUp() -> Void {
    if !this.Enabled() { return; }
    this.SetFactValue(n"phe_last_together", this.GameMinute() + 1);
    this.SetFactValue(n"phe_grudge_missed", 0);
    this.SetFactValue(PHERelationship.PendingFact(1), 0);
    this.ChangeCloseness(8, "V kept his word at the camp");
    this.SetMood(PHERelationship.MoodHappy(), 12, "V kept his word at the camp");
    this.SetFactValue(n"phe_mood_makeup_due", this.Today() + 2);
  }

  // Annoyed, angry or hurt.
  public func IsCold() -> Bool {
    return this.Mood() >= PHERelationship.MoodAnnoyed();
  }

  // She will not kiss, hug or hold V while she is cold.
  public func RefusesAffection() -> Bool {
    return this.IsCold();
  }

  // The voice category she uses instead of the asked one, or n"" when she stays silent. Cold, her
  // tender lines become short ones, greetings become cold greetings, and invitations to celebrate
  // or tender morning lines are left out. Fight, injury and stealth lines never change.
  public func Filter(category: CName) -> CName {
    if !this.IsCold() {
      return category;
    }
    if Equals(category, n"quiet_moment") || Equals(category, n"married") || Equals(category, n"drive_together")
      || Equals(category, n"morning") || Equals(category, n"night") || Equals(category, n"affection")
      || Equals(category, n"dir_tease") || Equals(category, n"dir_camp") {
      return n"cold";
    }
    if Equals(category, n"greeting") || Equals(category, n"reunion") {
      return n"cold_greeting";
    }
    if Equals(category, n"after_fight") || Equals(category, n"job_done") || StrBeginsWith(NameToString(category), "partner_job_") {
      return n"combat_end";
    }
    if Equals(category, n"celebrate") || Equals(category, n"good_morning") || Equals(category, n"evening_invite")
      || Equals(category, n"drive_start") || Equals(category, n"gift") || Equals(category, n"gift_food") || Equals(category, n"gift_drink") {
      return n"";
    }
    return category;
  }

  // Seconds between her quiet lines: more often when they are close, less when they are not.
  public func QuietInterval() -> Float {
    let closeness: Int32 = this.Closeness();
    if !this.Enabled() {
      return 300.0;
    }
    if closeness < 30 {
      return 600.0;
    }
    return closeness >= 80 ? 240.0 : 300.0;
  }

  // ---------------------------------------------------------------- events

  // An evening together at the camp. With a grudge open, it is the make-up: every grudge ends,
  // she is happy again and texts V the next morning.
  public func OnEveningTogether() -> Void {
    if !this.Enabled() {
      return;
    }
    this.SetFactValue(n"phe_last_together", this.GameMinute() + 1);
    if this.HasGrudge() {
      let i: Int32 = 1;
      while i <= PHERelationship.GrudgeCount() {
        this.SetFactValue(PHERelationship.GrudgeFact(i), 0);
        this.SetFactValue(PHERelationship.PendingFact(i), 0);
        i += 1;
      }
      this.ChangeCloseness(8, "they made up at the camp");
      this.SetMood(PHERelationship.MoodHappy(), 12, "they made up at the camp");
      // Due the next morning: phe_mood_makeup_due holds tomorrow + 1.
      this.SetFactValue(n"phe_mood_makeup_due", this.Today() + 2);
      return;
    }
    this.ChangeCloseness(5, "an evening together");
    this.SetMood(PHERelationship.MoodHappy(), 8, "an evening together");
  }

  // A night side by side. It does not end a grudge; only talking it out at the camp does.
  public func OnSleptTogether() -> Void {
    if !this.Enabled() {
      return;
    }
    this.ChangeCloseness(3, "a night together");
    if this.Mood() == PHERelationship.MoodCalm() {
      this.SetMood(PHERelationship.MoodHappy(), 6, "a night together");
    }
  }

  public func OnMorningTogether() -> Void {
    if this.Enabled() {
      this.ChangeCloseness(3, "the morning after");
    }
  }

  public func OnJobTogether() -> Void {
    if !this.Enabled() {
      return;
    }
    this.ChangeCloseness(2, "a job done together");
    if this.Mood() == PHERelationship.MoodCalm() {
      this.SetMood(PHERelationship.MoodHappy(), 4, "a job done together");
    }
  }

  // She invited V and V did not come.
  public func OnMissedInvitation() -> Void {
    if !this.Enabled() {
      return;
    }
    this.StartGrudge(1, PHERelationship.MoodAnnoyed(), -5);
  }

  // V paid a joytoy (kind 3) or spent a night with another romance (kind 4) while together with
  // her. She is angry until they make up.
  public func OnJealousy(kind: Int32, what: String) -> Void {
    if !this.Enabled() {
      return;
    }
    this.Log("she found out: " + what + ".");
    if kind == 3 {
      this.StartGrudge(3, PHERelationship.MoodAngry(), -15);
    } else {
      this.StartGrudge(4, PHERelationship.MoodAngry(), -10);
    }
  }

  // V killed civilians or police with her along. She is angry for six game hours, but it is not
  // a grudge: it passes on its own.
  public func OnViolence(what: String) -> Void {
    if !this.Enabled() {
      return;
    }
    this.ChangeCloseness(-3, what);
    // With a grudge open, the anger lasts until they make up like the grudge itself.
    if this.Fact(n"phe_mood") < PHERelationship.MoodAngry() {
      this.SetMood(PHERelationship.MoodAngry(), this.HasGrudge() ? 0 : 6, what);
    } else if this.HasGrudge() {
      this.SetFactValue(n"phe_mood_until", 0);
    }
  }

  private func StartGrudge(grudge: Int32, mood: Int32, closeness: Int32) -> Void {
    this.SetFactValue(PHERelationship.GrudgeFact(grudge), this.Today() + 1);
    this.ChangeCloseness(closeness, PHERelationship.GrudgeName(grudge));
    // A hurt or angry mood is never softened by a milder grudge, and a kept mood loses any end
    // time, because a grudge holds the mood until they make up.
    if this.Fact(n"phe_mood") < mood || this.Fact(n"phe_mood") < PHERelationship.MoodAnnoyed() {
      this.SetMood(mood, 0, PHERelationship.GrudgeName(grudge));
    } else {
      this.SetFactValue(n"phe_mood_until", 0);
    }
    this.SetFactValue(PHERelationship.PendingFact(grudge), 1);
    this.Log("she holds a grudge: " + PHERelationship.GrudgeName(grudge) + ".");
  }

  // ---------------------------------------------------------------- tick

  // Called every second by the partner tick. withV is true while the companion Panam is within
  // 25 m of V.
  public func Tick(player: ref<PlayerPuppet>, withV: Bool) -> Void {
    let game: GameInstance = this.GetGameInstance();
    if !IsDefined(player) || !PHEPartner.IsPartner(game) {
      return;
    }
    let now: Float = this.Now();
    let minute: Int32 = this.GameMinute();
    // When V last saw her is kept even while the switch is off, so turning it back on never
    // mistakes days spent together for days apart.
    if withV || this.m_nearHer || this.Fact(n"phe_last_together") == 0 {
      this.SetFactValue(n"phe_last_together", minute + 1);
    }
    if !this.Enabled() {
      this.m_scanTick += 1;
      if this.m_scanTick % 5 == 0 {
        let near: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 10.0);
        this.m_nearHer = ArraySize(near) > 0;
      }
      this.m_lastTick = now;
      return;
    }
    if this.Fact(n"phe_closeness") == 0 {
      this.SetFactValue(n"phe_closeness", 61);
      this.Log("the relationship model starts: closeness 60, calm.");
    }

    // Seeing her counts when the companion is near V, or every five seconds any Panam within 10 m
    // (for example the camp's own Panam).
    this.m_scanTick += 1;
    if this.m_scanTick % 5 == 0 {
      let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 10.0);
      this.m_nearHer = ArraySize(found) > 0;
    }
    let together: Bool = withV || this.m_nearHer;
    if together {
      this.SetFactValue(n"phe_last_together", minute + 1);
      if this.m_lastTick > 0.0 && now - this.m_lastTick < 5.0 {
        this.m_togetherSeconds += now - this.m_lastTick;
      }
      if this.m_togetherSeconds >= 900.0 {
        this.m_togetherSeconds = 0.0;
        this.ChangeCloseness(1, "a quarter of an hour together");
      }
    }
    this.m_lastTick = now;

    // Three game days apart, outside the epilogue, become a grudge.
    let last: Int32 = this.Fact(n"phe_last_together") - 1;
    let epilogue: Bool = this.Fact(n"phe_epilogue_active") > 0 || (this.Fact(n"phe_epilogue_stage") >= 1 && this.Fact(n"phe_epilogue_stage") < 5);
    if last >= 0 && minute - last >= 3 * 1440 && this.Fact(n"phe_grudge_absence") == 0 && !epilogue {
      this.StartGrudge(2, PHERelationship.MoodHurt(), -10);
    }

    // Moods with an end fade back to calm. Angry and hurt without a grudge fade after a day.
    let mood: Int32 = this.Fact(n"phe_mood");
    let until: Int32 = this.Fact(n"phe_mood_until") - 1;
    if mood != PHERelationship.MoodCalm() {
      if until >= 0 && minute >= until && this.HasGrudge() && mood >= PHERelationship.MoodAnnoyed() {
        this.SetFactValue(n"phe_mood_until", 0);
        this.Log("her mood stays " + PHERelationship.MoodName(mood) + ", because a grudge is still open.");
      } else if until >= 0 && minute >= until {
        this.SetMood(PHERelationship.MoodCalm(), 0, "the mood passed");
      } else if until < 0 && !this.HasGrudge() && mood >= PHERelationship.MoodAnnoyed() {
        this.SetMood(mood, 24, "no grudge is left");
      }
    }
    this.TickTexts();
  }

  // Between 09:00 and 22:00: while a grudge is open, an invitation to the camp once a game day.
  // With the texts switch on, a pending mood text goes out, one per tick, the most serious grudge
  // first (joytoy, another romance, absence, missed evening). The make-up text waits for the
  // morning after. Each thread is sent in order, and a thread that has run out sends nothing more.
  private func TickTexts() -> Void {
    let hour: Int32 = this.Hour();
    if hour < 9 || hour >= 22 {
      return;
    }
    let config: ref<PHEConfig> = PHEConfig.Get(this.GetGameInstance());
    // While a grudge is open she asks V to the camp once a game day, also after her thread has run
    // out or after V missed her last invitation, so there is always a way to make up.
    let today: Int32 = this.Today();
    let partner: ref<PHEPartner> = PHEPartner.Get(this.GetGameInstance());
    if this.HasGrudge() && config.partnerEvenings && IsDefined(partner) && !partner.HasOweInProgress()
      && this.Fact(n"phe_evening_invite_day") == 0 && this.Fact(n"phe_grudge_invite_day") != today + 1 {
      this.SetFactValue(n"phe_grudge_invite_day", today + 1);
      partner.InviteTonight("she wants to talk it out at the camp tonight");
    }
    // Her mood texts belong to her texts and follow the same switch.
    if !config.partnerTexts {
      return;
    }
    let order: array<Int32> = [3, 4, 2, 1];
    let i: Int32 = 0;
    while i < ArraySize(order) {
      if this.Fact(PHERelationship.PendingFact(order[i])) > 0 {
        this.SetFactValue(PHERelationship.PendingFact(order[i]), 0);
        this.SendThreadText(order[i]);
        return;
      }
      i += 1;
    }
    let due: Int32 = this.Fact(n"phe_mood_makeup_due") - 1;
    if due >= 0 && this.Today() >= due {
      this.SetFactValue(n"phe_mood_makeup_due", 0);
      this.SendThreadText(PHERelationship.MakeUpThread());
    }
  }

  private func SendThreadText(thread: Int32) -> Void {
    let ids: array<String> = PHERelationship.ThreadIds(thread);
    let indexFact: CName = StringToName("phe_mood_thread_" + IntToString(thread));
    let sent: Int32 = this.Fact(indexFact);
    if sent >= ArraySize(ids) {
      this.Log("no text left in her thread for " + PHERelationship.GrudgeName(thread) + ", so she only asks V to the camp.");
      return;
    }
    let id: String = ids[sent];
    let journal: ref<JournalManager> = GameInstance.GetJournalManager(this.GetGameInstance());
    journal.ChangeEntryState(PHERelationship.ThreadPath(thread), "gameJournalPhoneConversation", gameJournalEntryState.Active, JournalNotifyOption.Notify);
    journal.ChangeEntryState(PHERelationship.ThreadPath(thread) + "/" + id, "gameJournalPhoneMessage", gameJournalEntryState.Active, JournalNotifyOption.Notify);
    this.SetFactValue(indexFact, sent + 1);
    this.Log("Panam texted " + id + ".");
  }

  // ---------------------------------------------------------------- test entry points

  public func Status() -> String {
    let grudges: String = "";
    let i: Int32 = 1;
    while i <= PHERelationship.GrudgeCount() {
      if this.Fact(PHERelationship.GrudgeFact(i)) > 0 {
        grudges += (StrLen(grudges) > 0 ? ", " : "") + PHERelationship.GrudgeName(i);
      }
      i += 1;
    }
    let until: Int32 = this.Fact(n"phe_mood_until") - 1;
    let last: Int32 = this.Fact(n"phe_last_together") - 1;
    return "moods " + (PHEConfig.Get(this.GetGameInstance()).moods ? "on" : "off") + ", " + PHERelationship.StageName(this.Stage())
      + ", closeness " + IntToString(this.Closeness()) + ", mood " + PHERelationship.MoodName(this.Mood())
      + (until >= 0 ? " for " + IntToString(Max(0, until - this.GameMinute())) + " more game minutes" : "")
      + ", grudges " + (StrLen(grudges) > 0 ? grudges : "none")
      + ", last together " + (last >= 0 ? IntToString((this.GameMinute() - last) / 60) + " game hours ago" : "never");
  }

  public func DebugSetMood(mood: Int32, hours: Int32) -> Void {
    this.SetMood(Max(0, Min(5, mood)), hours, "set from the console");
  }

  public func DebugSetCloseness(value: Int32) -> Void {
    this.ChangeCloseness(value - this.Closeness(), "set from the console");
  }

  // Starts the grudge for days without seeing her, as if three game days had passed.
  public func DebugAbsence() -> Void {
    if this.Enabled() {
      this.StartGrudge(2, PHERelationship.MoodHurt(), -10);
    }
  }

  public func DebugMissed() -> Void {
    this.OnMissedInvitation();
  }

  public func DebugMakeUp() -> Void {
    this.OnEveningTogether();
  }
}
