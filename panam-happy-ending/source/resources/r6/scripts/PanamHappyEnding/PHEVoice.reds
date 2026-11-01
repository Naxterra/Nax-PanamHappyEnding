module PanamHappyEnding

// Plays Panam's recorded lines from the Audioware bank and proves that they play.
//
// A line counts as confirmed only when Audioware reports a playback position above zero for the
// queued sound, which means Audioware's playhead is moving. This proves Audioware is playing it;
// whether it is audible still depends on the dialogue volume, so the in-game check stays part of
// every test. A line that Audioware does not confirm within about 1.5 seconds is stopped, logged
// as FAILED and its subtitle is removed. The matching Audioware log entry, if any, explains why.
// The result is reported back to the companion system so cooldowns follow the real outcome.
public class PHEVoiceCheckCallback extends DelayCallback {
  public let voice: wref<PHEVoice>;
  public let request: Int32;
  public let attempt: Int32;

  public func Call() -> Void {
    if IsDefined(this.voice) {
      this.voice.CheckPlayback(this.request, this.attempt);
    }
  }
}

public class PHESubtitleHideCallback extends DelayCallback {
  public let game: GameInstance;
  public let lineId: CRUID;

  public func Call() -> Void {
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.game).Get(GetAllBlackboardDefs().UIGameData);
    board.SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant([this.lineId]), true);
  }
}

public class PHEVoice extends ScriptableSystem {
  private let m_request: Int32;
  private let m_outcomeRequest: Int32;
  private let m_outcomeValue: Int32;
  private let m_handle: ref<Event>;
  private let m_entry: String;
  private let m_text: String;
  private let m_reason: String;
  private let m_category: CName;
  private let m_duration: Float;
  private let m_startedAt: Float;
  private let m_busyUntil: Float;
  private let m_subtitleId: CRUID;
  private let m_subtitleShown: Bool;
  private let m_confirmedCount: Int32;
  private let m_failedCount: Int32;
  private let m_lastResult: String;

  public final static func Get(game: GameInstance) -> ref<PHEVoice> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEVoice") as PHEVoice;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  public func IsBusy() -> Bool {
    return this.Now() < this.m_busyUntil;
  }

  public func LastResult() -> String {
    return this.m_lastResult + " (confirmed " + IntToString(this.m_confirmedCount) + ", failed " + IntToString(this.m_failedCount) + ")";
  }

  // V's gender decides which recording to use when a line has a separate take for male V.
  public static func IsMaleV(game: GameInstance) -> Bool {
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    return IsDefined(player) && Equals(player.GetResolvedGenderName(), n"Male");
  }

  // True for V's own replies in the bank. They are spoken from V's position, Panam's from hers.
  public static func IsVLine(stringId: String) -> Bool {
    let ids: array<String> = PHEVoiceBank.Ids();
    let byV: array<Bool> = PHEVoiceBank.SpokenByV();
    let index: Int32 = ArrayFindFirst(ids, stringId);
    return index >= 0 && byV[index];
  }

  // Returns false without side effects when the line cannot be started.
  public func Say(speaker: ref<GameObject>, stringId: String, category: CName) -> Bool {
    let reason: String = NameToString(category);
    let game: GameInstance = this.GetGameInstance();
    if !PHEDeps.HasAudioware() {
      PHELog.Warn(game, "voice", "Audioware is not installed, so " + reason + " cannot be spoken.");
      return false;
    }
    if !IsDefined(speaker) {
      PHELog.Trace(game, "voice", reason + " not spoken: no speaker entity.");
      return false;
    }
    // Array results are stored in locals before ArrayFindFirst, ArraySize or indexing touch them.
    // In game, ArrayFindFirst and ArraySize applied straight to the PHEVoiceBank.Ids call saw an
    // empty array, while Category, which callers stored in a local first, worked.
    let ids: array<String> = PHEVoiceBank.Ids();
    let maleRecordings: array<Bool> = PHEVoiceBank.HasMaleVRecording();
    let textsMaleV: array<String> = PHEVoiceBank.TextsMaleV();
    let textsFemaleV: array<String> = PHEVoiceBank.TextsFemaleV();
    let index: Int32 = ArrayFindFirst(ids, stringId);
    if index < 0 {
      PHELog.Warn(game, "voice", "Line " + stringId + " is not in the voice bank (" + reason + ").");
      return false;
    }
    if this.IsBusy() {
      PHELog.Trace(game, "voice", reason + " not spoken: her previous line has not finished.");
      return false;
    }

    let maleV: Bool = PHEVoice.IsMaleV(game);
    let useMaleRecording: Bool = maleV && maleRecordings[index];
    let entry: String = PHEVoiceBank.EntryPrefix() + stringId + (useMaleRecording ? "_m" : "");
    let text: String = maleV ? textsMaleV[index] : textsFemaleV[index];
    let duration: Float = PHEDeps.Duration(game, StringToName(entry));
    if duration <= 0.0 {
      this.m_failedCount += 1;
      this.m_lastResult = "FAILED " + entry + ": Audioware does not know this entry";
      PHELog.Warn(game, "voice", "FAILED " + entry + " (" + reason + "): Audioware reports no such bank entry. Check the audioware log for manifest errors.");
      return false;
    }

    // A previous line that never confirmed is stopped and reported as failed, so that two lines
    // cannot overlap and no line ends without a result in the log.
    if IsDefined(this.m_handle) {
      PHEDeps.StopLine(this.m_handle);
      this.HideSubtitle();
      this.m_failedCount += 1;
      this.m_lastResult = "FAILED " + this.m_entry;
      PHELog.Warn(game, "voice", "FAILED " + this.m_entry + " (" + this.m_reason + "): replaced by a new line before Audioware confirmed it.");
      this.m_handle = null;
      this.ReportOutcome(false);
    }

    this.m_request += 1;
    this.m_entry = entry;
    this.m_text = text;
    this.m_reason = reason;
    this.m_category = category;
    this.m_duration = duration;
    this.m_startedAt = this.Now();
    // Busy until the line has ended and, for very short lines, until the last playback check
    // (1.5 s) has produced a result, so no new line can cut off an unconfirmed one.
    this.m_busyUntil = this.m_startedAt + MaxF(duration + 0.6, 1.7);
    this.m_handle = PHEDeps.StartLine(speaker, StringToName(entry));

    PHELog.Info(game, "voice", "requested " + entry + " for " + reason + ": \"" + text + "\" (" + FloatToStringPrec(duration, 2) + " s, "
      + (useMaleRecording ? "male V recording" : (maleV ? "shared recording, male V" : "female V recording")) + "). Waiting for Audioware to confirm.");

    if PHEConfig.Get(game).subtitles {
      this.ShowSubtitle(speaker, stringId, text, duration);
    }
    this.ScheduleCheck(0.3, 1);
    return true;
  }

  private func ScheduleCheck(delay: Float, attempt: Int32) -> Void {
    let callback: ref<PHEVoiceCheckCallback> = new PHEVoiceCheckCallback();
    callback.voice = this;
    callback.request = this.m_request;
    callback.attempt = attempt;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }

  public func CheckPlayback(request: Int32, attempt: Int32) -> Void {
    if request != this.m_request || !IsDefined(this.m_handle) {
      return;
    }
    let game: GameInstance = this.GetGameInstance();
    let position: Float = PHEDeps.Position(this.m_handle);
    if position > 0.0 {
      this.m_confirmedCount += 1;
      this.m_lastResult = "CONFIRMED " + this.m_entry;
      PHELog.Info(game, "voice", "CONFIRMED " + this.m_entry + " is playing: Audioware reports position " + FloatToStringPrec(position, 2)
        + " s of " + FloatToStringPrec(this.m_duration, 2) + " s (check " + IntToString(attempt) + ").");
      this.m_handle = null;
      this.ReportOutcome(true);
      return;
    }
    if attempt < 5 {
      this.ScheduleCheck(0.3, attempt + 1);
      return;
    }
    // Stop it in case Audioware was only slow to answer, so a late start cannot overlap the next line.
    PHEDeps.StopLine(this.m_handle);
    this.m_failedCount += 1;
    this.m_lastResult = "FAILED " + this.m_entry;
    PHELog.Warn(game, "voice", "FAILED " + this.m_entry + " (" + this.m_reason + "): Audioware reported no playback after "
      + FloatToStringPrec(this.Now() - this.m_startedAt, 2) + " s (last position " + FloatToStringPrec(position, 2)
      + "). Look for \"cannot play sound\" with this name in the audioware log.");
    this.m_handle = null;
    this.m_busyUntil = this.Now() + 1.0;
    this.HideSubtitle();
    this.ReportOutcome(false);
  }

  // The request number of the line Say started last.
  public func CurrentRequest() -> Int32 {
    return this.m_request;
  }

  // 1 when Audioware confirmed the given request, -1 when it failed or was replaced, 0 while its
  // result is still pending.
  public func OutcomeOf(request: Int32) -> Int32 {
    if request == this.m_outcomeRequest {
      return this.m_outcomeValue;
    }
    return request == this.m_request ? 0 : -1;
  }

  private func ReportOutcome(confirmed: Bool) -> Void {
    this.m_outcomeRequest = this.m_request;
    this.m_outcomeValue = confirmed ? 1 : -1;
    let companion: ref<PHECompanion> = PHECompanion.Get(this.GetGameInstance());
    if IsDefined(companion) {
      companion.OnLineOutcome(this.m_category, confirmed);
    }
  }

  private func ShowSubtitle(speaker: ref<GameObject>, stringId: String, text: String, duration: Float) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let line: scnDialogLineData;
    line.id = CreateCRUID(StringToUint64(stringId) + Cast<Uint64>(this.m_request));
    line.duration = duration;
    line.isPersistent = false;
    line.speaker = speaker;
    line.speakerName = "Panam";
    line.text = text;
    line.type = scnDialogLineType.Regular;
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    board.SetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, ToVariant([line]), true);
    this.m_subtitleId = line.id;
    this.m_subtitleShown = true;

    let hide: ref<PHESubtitleHideCallback> = new PHESubtitleHideCallback();
    hide.game = game;
    hide.lineId = line.id;
    GameInstance.GetDelaySystem(game).DelayCallback(hide, duration + 0.3, false);
  }

  private func HideSubtitle() -> Void {
    if !this.m_subtitleShown {
      return;
    }
    this.m_subtitleShown = false;
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(GetAllBlackboardDefs().UIGameData);
    board.SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant([this.m_subtitleId]), true);
  }
}
