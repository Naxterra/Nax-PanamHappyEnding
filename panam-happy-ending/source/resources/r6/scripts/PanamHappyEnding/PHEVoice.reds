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
  public let voice: wref<PHEVoice>;
  public let request: Int32;

  public func Call() -> Void {
    if IsDefined(this.voice) { this.voice.HideSubtitleForRequest(this.request); }
  }
}

// Ends her look at V once the line is over, or logs the look-at the engine accepted.
public class PHELookAtCallback extends DelayCallback {
  public let voice: wref<PHEVoice>;
  public let request: Int32;
  public let release: Bool;

  public func Call() -> Void {
    if IsDefined(this.voice) {
      this.voice.OnLookAtCallback(this.request, this.release);
    }
  }
}

public class PHEVoice extends ScriptableSystem {
  private let m_request: Int32;
  private let m_pendingPresentation: Bool;
  private let m_uiInterruptedRequest: Int32;
  private let m_source: wref<GameObject>;
  private let m_sourceID: EntityID;
  private let m_outcomeRequests: array<Int32>;
  private let m_outcomeValues: array<Int32>;
  private let m_handle: ref<Event>;
  private let m_confirmed: Bool;
  private let m_entry: String;
  private let m_stringId: String;
  private let m_text: String;
  private let m_reason: String;
  private let m_category: CName;
  private let m_duration: Float;
  private let m_startedAt: Float;
  private let m_confirmedEndAt: Float;
  private let m_busyUntil: Float;
  private let m_subtitleId: CRUID;
  private let m_subtitleShown: Bool;
  private let m_confirmedCount: Int32;
  private let m_failedCount: Int32;
  private let m_lastResult: String;
  private let m_lookAt: ref<LookAtAddEvent>;
  private let m_lookAtOwner: wref<GameObject>;
  private let m_lookAtRequest: Int32;
  private let m_ambientActor: EntityID;
  private let m_ambientPlayerPosition: Vector4;
  private let m_ambientActorPosition: Vector4;
  private let m_ambientSince: Float;
  private let m_ambientObserved: Bool;

  public final static func Get(game: GameInstance) -> ref<PHEVoice> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEVoice") as PHEVoice;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func ResetPlayback() -> Void {
    let presentation = PHEPartnerPresentation.Get(this.GetGameInstance());
    if IsDefined(presentation) { presentation.Cancel(this.m_request); }
    PHEMotionSpeech.Get(this.GetGameInstance()).Cancel(this.m_request);
    if IsDefined(this.m_handle) { PHEDeps.StopLine(this.m_handle); }
    this.HideSubtitle();
    this.ReleaseLookAt();
    if this.m_request > 0 { this.StoreOutcome(this.m_request, -1); }
    // Delayed audio and look-at callbacks from the previous player must not
    // complete a new request after loading or a player lifecycle transition.
    this.m_request += 1;
    this.m_uiInterruptedRequest = 0;
    this.m_pendingPresentation = false;
    this.m_handle = null;
    this.m_source = null;
    this.m_sourceID = new EntityID();
    this.m_confirmed = false;
    this.m_busyUntil = 0.0;
    this.m_ambientObserved = false;
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void { this.ResetPlayback(); }
  private func OnDetach() -> Void { this.ResetPlayback(); }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.ResetPlayback(); }
  }

  public func IsBusy() -> Bool {
    let presentation = PHEPartnerPresentation.Get(this.GetGameInstance());
    return this.m_pendingPresentation || this.Now() < this.m_busyUntil || IsDefined(presentation) && presentation.IsBusy()
      || PHEMotionSpeech.Get(this.GetGameInstance()).IsBusy();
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

  private static func Entry(stringId: String, useMaleRecording: Bool) -> String {
    let entry = PHEVoiceBank.EntryPrefix() + stringId;
    if useMaleRecording { return entry + "_m"; }
    return entry;
  }

  public static func HasRecording(game: GameInstance, stringId: String) -> Bool {
    let ids = PHEVoiceBank.Ids();
    let recordings = PHEVoiceBank.HasMaleVRecording();
    let index = ArrayFindFirst(ids, stringId);
    return index >= 0 && PHEDeps.Duration(game, StringToName(PHEVoice.Entry(stringId, PHEVoice.IsMaleV(game) && recordings[index]))) > 0.0;
  }

  // True for a line of the owner's voice pack (docs\new-voice-lines.md), which the game never
  // recorded.
  public static func IsPackLine(stringId: String) -> Bool {
    return StrBeginsWith(stringId, "phe_new_");
  }

  public static func RequiresPackLines(stringId: String) -> Bool {
    // V's original promise answers the optional authored vow, so both share its switch.
    return PHEVoice.IsPackLine(stringId) || Equals(stringId, "1795123087040704512");
  }

  public static func IsConversation(category: CName) -> Bool {
    let name = NameToString(category);
    return StrBeginsWith(name, "partner_") || StrBeginsWith(name, "epilogue_") || Equals(category, n"commitment");
  }

  public static func IsAmbientPresentation(category: CName) -> Bool {
    return Equals(category, n"greeting") || Equals(category, n"morning")
      || Equals(category, n"night") || Equals(category, n"reunion")
      || PHEVoice.IsStationaryFieldPresentation(category);
  }

  public static func IsStationaryFieldPresentation(category: CName) -> Bool {
    return Equals(category, n"quiet_moment") || Equals(category, n"dir_city")
      || Equals(category, n"stealth_start") || Equals(category, n"dir_badlands")
      || Equals(category, n"dir_tease") || Equals(category, n"dir_camp")
      || Equals(category, n"dir_tired") || Equals(category, n"dir_nudge")
      || Equals(category, n"married");
  }

  // Quiet ambient lines wait for the existing companion to settle. Urgent,
  // moving, combat and vehicle speech must not borrow or stop the companion.
  public func WantsAmbientPresentation(category: CName, player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !PHEConfig.Get(this.GetGameInstance()).partnerPresentation || !PHEVoice.IsAmbientPresentation(category)
      || !IsDefined(player) || !IsDefined(actor) || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || PHEMotionSpeech.Moving(player, actor) { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    return IsDefined(state) && (state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      || PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player));
  }

  public static func AmbientStill(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    if !IsDefined(player) || !IsDefined(actor) || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || Vector4.Length2D(player.GetVelocity()) > 0.1 || Vector4.Length2D(actor.GetVelocity()) > 0.1 { return false; }
    let workspots = GameInstance.GetWorkspotSystem(player.GetGame());
    return !workspots.IsActorInWorkspot(player) && !workspots.IsActorInWorkspot(actor);
  }

  public func ObserveAmbientContext(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    if !this.WantsAmbientPresentation(n"greeting", player, actor) || !PHEVoice.AmbientStill(player, actor)
      || !PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(actor)
      || StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) > 0 {
      this.m_ambientObserved = false;
      return;
    }
    let playerPosition = player.GetWorldPosition();
    let actorPosition = actor.GetWorldPosition();
    if !this.m_ambientObserved || NotEquals(this.m_ambientActor, actor.GetEntityID())
      || Vector4.Distance(playerPosition, this.m_ambientPlayerPosition) > 0.025
      || Vector4.Distance(actorPosition, this.m_ambientActorPosition) > 0.025 {
      this.m_ambientSince = this.Now();
      this.m_ambientPlayerPosition = playerPosition;
      this.m_ambientActorPosition = actorPosition;
    }
    this.m_ambientActor = actor.GetEntityID();
    this.m_ambientObserved = true;
  }

  public func AmbientPresentationReady(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    return this.m_ambientObserved && IsDefined(actor) && Equals(this.m_ambientActor, actor.GetEntityID())
      && this.Now() - this.m_ambientSince >= 1.0 && PHEVoice.AmbientStill(player, actor)
      && Vector4.Distance(player.GetWorldPosition(), this.m_ambientPlayerPosition) <= 0.025
      && Vector4.Distance(actor.GetWorldPosition(), this.m_ambientActorPosition) <= 0.025
      && PHEPartnerPresentation.Get(this.GetGameInstance()).Supports(actor);
  }

  public static func AvailablePanam(game: GameInstance, actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(actor) && actor.IsAttached() && PHEDeps.IsPanam(actor) && !actor.IsDead() && !ScriptedPuppet.IsDefeated(actor)
      && !GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInScene(actor.GetEntityID());
  }

  public static func SpeakerAvailable(game: GameInstance, source: ref<GameObject>) -> Bool {
    if !IsDefined(source) || !source.IsAttached() { return false; }
    let puppet = source as ScriptedPuppet;
    return IsDefined(puppet) && !puppet.IsDead() && !ScriptedPuppet.IsDefeated(puppet)
      && Equals(GameInstance.FindEntityByID(game, source.GetEntityID()), source);
  }

  private func PlaybackBlockReason() -> String {
    let game = this.GetGameInstance();
    let player = GetPlayer(game) as PlayerPuppet;
    let source: ref<GameObject> = this.m_source;
    if !IsDefined(player) || !player.IsAttached() || player.IsDead()
      || !PHEVoice.SpeakerAvailable(game, source) || NotEquals(source.GetEntityID(), this.m_sourceID)
      || PHEVoice.RequiresPackLines(this.m_stringId) && !PHEConfig.Get(game).packLines { return "the playback source or line is unavailable"; }
    return PHECompanion.Get(game).QuietReason(player, this.m_request);
  }

  private func CancelIfPlaybackBlocked(request: Int32) -> Bool {
    let reason = this.PlaybackBlockReason();
    if StrLen(reason) == 0 { return false; }
    this.Cancel(request, true, PHECompanion.IsMenuOrPhoneReason(reason));
    return true;
  }

  public func RetryAfterNativeUI(request: Int32) -> Bool {
    return request > 0 && request == this.m_uiInterruptedRequest;
  }

  // The lines without the voice-pack lines while the switch "packLines" is off.
  public static func Usable(game: GameInstance, lines: array<String>) -> array<String> {
    if PHEConfig.Get(game).packLines {
      return lines;
    }
    let kept: array<String>;
    let i: Int32 = 0;
    while i < ArraySize(lines) {
      if !PHEVoice.RequiresPackLines(lines[i]) {
        ArrayPush(kept, lines[i]);
      }
      i += 1;
    }
    return kept;
  }

  // True means an audio submission or owned presentation was accepted.
  // Audioware confirms actual playback separately.
  public func Say(speaker: ref<GameObject>, stringId: String, category: CName, opt keepFollowing: Bool) -> Bool {
    let reason: String = NameToString(category);
    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if !IsDefined(player) || PHEPartner.AwaitingTowerReunion(game)
      || IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0 {
      return false;
    }
    if !PHEDeps.HasAudioware() {
      PHELog.Warn(game, "voice", "Audioware is not installed, so " + reason + " cannot be spoken.");
      return false;
    }
    if !PHEVoice.SpeakerAvailable(game, speaker) {
      PHELog.Trace(game, "voice", reason + " not spoken: no speaker entity.");
      return false;
    }
    if PHEVoice.RequiresPackLines(stringId) && !PHEConfig.Get(game).packLines { return false; }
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
    let entry: String = PHEVoice.Entry(stringId, useMaleRecording);
    let text: String = maleV ? textsMaleV[index] : textsFemaleV[index];
    let duration: Float = PHEDeps.Duration(game, StringToName(entry));
    if duration <= 0.0 {
      this.m_failedCount += 1;
      this.m_lastResult = "FAILED " + entry + ": Audioware does not know this entry";
      PHELog.Warn(game, "voice", "FAILED " + entry + " (" + reason + "): Audioware reports no such bank entry. Check the audioware log for manifest errors.");
      return false;
    }

    // Every request keeps the caller's exact actor, including moving field lines.
    // A nearby quest or resident Panam never substitutes for the travelling companion.
    let source: ref<GameObject> = speaker;
    if !IsDefined(source) { return false; }
    let panam = source as ScriptedPuppet;
    if PHEDeps.IsPanam(panam) && !PHEVoice.AvailablePanam(game, panam) { return false; }
    let indexPresentation: Int32 = PHEPartnerPresentationBank.Index(stringId);
    let ambient = this.WantsAmbientPresentation(category, player, panam);
    if ambient && !this.AmbientPresentationReady(player, panam) { return false; }
    // A configured native performance cannot quietly degrade to a motionless
    // camp resident or an unavailable companion. The caller can wait and retry.
    if !keepFollowing && PHEConfig.Get(game).partnerPresentation && PHEVoice.IsConversation(category)
      && PHEDeps.IsPanam(panam) && indexPresentation > 0
      && !PHEPartnerPresentation.Get(game).Supports(panam) { return false; }

    // A previous line that never confirmed is stopped and reported as failed, so that two lines
    // cannot overlap and no line ends without a result in the log.
    if IsDefined(this.m_handle) {
      PHEDeps.StopLine(this.m_handle);
      this.HideSubtitle();
      if !this.m_confirmed {
        this.m_failedCount += 1;
        this.m_lastResult = "FAILED " + this.m_entry;
        PHELog.Warn(game, "voice", "FAILED " + this.m_entry + " (" + this.m_reason + "): replaced by a new line before Audioware confirmed it.");
        this.ReportOutcome(false);
      }
      this.m_handle = null;
    }

    this.ReleaseLookAt();

    this.m_request += 1;
    this.m_confirmed = false;
    this.m_entry = entry;
    this.m_stringId = stringId;
    this.m_text = text;
    this.m_reason = reason;
    this.m_category = category;
    this.m_duration = duration;
    this.m_startedAt = this.Now();
    // Busy until the line has ended and, for very short lines, until the last playback check
    // (1.5 s) has produced a result, so no new line can cut off an unconfirmed one.
    this.m_busyUntil = this.m_startedAt + MaxF(duration + 0.6, 1.7);
    this.m_source = source;
    this.m_sourceID = source.GetEntityID();
    if !keepFollowing && PHEConfig.Get(game).partnerPresentation && !PHEVoice.IsConversation(category)
      && PHEStandaloneCompanion.Get(game).UsesStandalone()
      && indexPresentation > 0 && (PHEMotionSpeech.Moving(player, panam) || !PHEVoice.IsAmbientPresentation(category)) {
      this.m_pendingPresentation = true;
      this.m_busyUntil = this.m_startedAt + duration + 6.0;
      if PHEMotionSpeech.Get(game).Begin(panam, indexPresentation, this.m_request, duration) {
        PHELog.Info(game, "voice", "reserved " + entry + " for a facial-only field performance; request " + IntToString(this.m_request) + ".");
        return true;
      }
      this.m_pendingPresentation = false;
      this.m_busyUntil = this.Now();
      this.ReportOutcome(false);
      return false;
    }
    // An explicitly unstaged follow exchange uses positional audio and
    // subtitles without a presentation lease that would stop the companion.
    if !keepFollowing && PHEConfig.Get(game).partnerPresentation && (PHEVoice.IsConversation(category) || ambient) && PHEDeps.IsPanam(source as ScriptedPuppet)
      && indexPresentation > 0 && PHEPartnerPresentation.Get(game).Supports(source as ScriptedPuppet) {
      this.m_pendingPresentation = true;
      this.m_busyUntil = this.m_startedAt + duration + 6.0;
      if PHEPartnerPresentation.Get(game).Begin(source as ScriptedPuppet, indexPresentation, this.m_request, duration) {
        if ambient { PHEPartnerPresentation.Get(game).MarkAmbient(this.m_request); }
        PHELog.Info(game, "voice", "reserved " + entry + " for native partner presentation; request " + IntToString(this.m_request) + ".");
        return true;
      }
      this.m_pendingPresentation = false;
      this.m_busyUntil = this.Now();
      this.m_lastResult = "FAILED " + entry + ": native presentation could not acquire the existing companion";
      this.ReportOutcome(false);
      return false;
    }
    return this.StartAudio(source);
  }

  public func StartPresentedLine(request: Int32, actor: ref<ScriptedPuppet>) -> Void {
    let source: ref<ScriptedPuppet> = this.m_source as ScriptedPuppet;
    if request != this.m_request || !this.m_pendingPresentation { return; }
    if this.CancelIfPlaybackBlocked(request) { return; }
    if NotEquals(source, actor) { return; }
    this.m_pendingPresentation = false;
    this.StartAudio(actor);
  }

  private func StartAudio(source: ref<GameObject>) -> Bool {
    let game = this.GetGameInstance();
    let expected: ref<GameObject> = this.m_source;
    if NotEquals(source, expected) { this.Cancel(this.m_request, true); return false; }
    if this.CancelIfPlaybackBlocked(this.m_request) { return false; }
    this.m_startedAt = this.Now();
    this.m_busyUntil = this.m_startedAt + MaxF(this.m_duration + 0.6, 1.7);
    this.m_handle = PHEDeps.StartLine(source, StringToName(this.m_entry));
    if !IsDefined(this.m_handle) {
      this.m_failedCount += 1;
      this.m_lastResult = "FAILED " + this.m_entry + ": no audio handle";
      this.m_busyUntil = this.Now();
      PHEPartnerPresentation.Get(game).Cancel(this.m_request);
      PHEMotionSpeech.Get(game).Cancel(this.m_request);
      PHELog.Warn(game, "voice", this.m_lastResult);
      this.ReportOutcome(false);
      return false;
    }
    if !PHEMotionSpeech.Get(game).AllowsVoice(this.m_request) { this.FaceV(source, this.m_duration); }
    PHELog.Info(game, "voice", "requested " + this.m_entry + " for " + this.m_reason + ": \"" + this.m_text + "\" ("
      + FloatToStringPrec(this.m_duration, 2) + " s). Waiting for Audioware to confirm.");
    let presentation = PHEPartnerPresentation.Get(game);
    if PHEConfig.Get(game).subtitles && !presentation.AllowsVoice(this.m_request)
      && !PHEMotionSpeech.Get(game).AllowsVoice(this.m_request) {
      this.ShowSubtitle(source, this.m_stringId, this.m_text, this.m_duration);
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
    if this.m_confirmed && this.Now() >= this.m_busyUntil {
      PHEDeps.StopLine(this.m_handle);
      this.m_handle = null;
      return;
    }
    // A positive playhead belongs to this exact live source. Losing it during
    // an active line invalidates that request. Once the line's existing end
    // boundary has passed, later actor changes cannot revoke its old receipt.
    if this.CancelIfPlaybackBlocked(request) { return; }
    if this.m_confirmed {
      this.ScheduleCheck(0.1, attempt);
      return;
    }
    let position: Float = PHEDeps.Position(this.m_handle);
    if position > 0.0 {
      this.m_confirmedCount += 1;
      this.m_lastResult = "CONFIRMED " + this.m_entry;
      PHELog.Info(game, "voice", "CONFIRMED " + this.m_entry + " is playing: Audioware reports position " + FloatToStringPrec(position, 2)
        + " s of " + FloatToStringPrec(this.m_duration, 2) + " s (check " + IntToString(attempt) + ").");
      this.m_confirmed = true;
      if Equals(this.m_category, n"partner_casual_chat") {
        this.m_confirmedEndAt = this.Now() + MaxF(this.m_duration - position, 0.0);
        this.m_busyUntil = MaxF(this.m_busyUntil, this.m_confirmedEndAt + 0.6);
      }
      PHEPartnerPresentation.Get(game).LogPlayhead(request, position);
      this.ReportOutcome(true);
      this.ScheduleCheck(0.1, attempt);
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
    PHEPartnerPresentation.Get(game).Cancel(request);
    PHEMotionSpeech.Get(game).Cancel(request);
    this.HideSubtitle();
    this.ReleaseLookAt();
    this.ReportOutcome(false);
  }

  // Retain the handle after confirmation so a new scene can silence an already playing line.
  public func Cancel(request: Int32, opt invalidateConfirmed: Bool, opt retryAfterUI: Bool) -> Void {
    if request != this.m_request { return; }
    let pending: Bool = this.m_pendingPresentation;
    let active = pending || IsDefined(this.m_handle);
    let casualUI = retryAfterUI && Equals(this.m_category, n"partner_casual_chat");
    // The confirmed playhead accounts for a delayed audio start. The
    // channel can remain busy briefly after the recording itself ends.
    let finished = casualUI && this.m_confirmed && this.Now() >= this.m_confirmedEndAt;
    this.m_pendingPresentation = false;
    let presentation = PHEPartnerPresentation.Get(this.GetGameInstance());
    if IsDefined(presentation) { presentation.Cancel(request); }
    PHEMotionSpeech.Get(this.GetGameInstance()).Cancel(request);
    if !pending && !IsDefined(this.m_handle) && !invalidateConfirmed { return; }
    if IsDefined(this.m_handle) { PHEDeps.StopLine(this.m_handle); }
    this.m_handle = null;
    this.m_busyUntil = this.Now();
    this.HideSubtitle();
    this.ReleaseLookAt();
    if finished { return; }
    // The exact request keeps this reason even if the call closes before the
    // partner tick. Only an interrupted line is eligible to start again.
    if casualUI && active { this.m_uiInterruptedRequest = request; }
    this.m_lastResult = "INTERRUPTED " + this.m_entry;
    PHELog.Info(this.GetGameInstance(), "voice", this.m_lastResult + " (" + this.m_reason + ").");
    // A line Audioware already confirmed has reported its outcome once. Its interruption is only
    // recorded for OutcomeOf, so the companion's cooldowns and greeting count are not overwritten.
    if this.m_confirmed {
      this.StoreOutcome(this.m_request, -1);
      return;
    }
    this.ReportOutcome(false);
  }

  // She turns her head and shoulders to V for the length of the line, out of combat only, so it
  // never spoils her aim. Her own look-at is separate from Night City Allies' and is removed when
  // the line ends or fails, or when the next line starts.
  private func FaceV(source: ref<GameObject>, duration: Float) -> Void {
    let game: GameInstance = this.GetGameInstance();
    let panam: ref<ScriptedPuppet> = source as ScriptedPuppet;
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    if !PHEDeps.IsPanam(panam) || !IsDefined(player) || !PHEConfig.Get(game).faceV {
      return;
    }
    let state: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    if IsDefined(state) && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.InCombat) {
      return;
    }
    let look: ref<LookAtAddEvent> = new LookAtAddEvent();
    look.SetEntityTarget(player, n"pla_default_tgt", Vector4.EmptyVector());
    look.SetStyle(animLookAtStyle.Normal);
    look.SetOutTransitionStyle(animLookAtStyle.Slow);
    look.request.limits.softLimitDegrees = 360.0;
    look.request.limits.hardLimitDegrees = 270.0;
    look.request.limits.backLimitDegrees = 210.0;
    look.request.limits.hardLimitDistance = GetLookAtLimitDistanceValue(animLookAtLimitDistanceType.None);
    look.request.calculatePositionInParentSpace = true;
    look.bodyPart = n"Eyes";
    let parts: array<LookAtPartRequest>;
    let head: LookAtPartRequest;
    head.partName = n"Head";
    head.weight = 1.0;
    head.suppress = 1.0;
    ArrayPush(parts, head);
    if !VehicleComponent.IsMountedToVehicle(game, panam) {
      let chest: LookAtPartRequest;
      chest.partName = n"Chest";
      chest.weight = 0.45;
      chest.suppress = 0.65;
      ArrayPush(parts, chest);
    }
    look.SetAdditionalPartsArray(parts);
    panam.QueueEvent(look);
    this.m_lookAt = look;
    this.m_lookAtOwner = panam;
    this.m_lookAtRequest = this.m_request;
    this.ScheduleLookAt(0.2, false);
    this.ScheduleLookAt(duration + 0.3, true);
  }

  private func ScheduleLookAt(delay: Float, release: Bool) -> Void {
    let callback: ref<PHELookAtCallback> = new PHELookAtCallback();
    callback.voice = this;
    callback.request = this.m_request;
    callback.release = release;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }

  public func OnLookAtCallback(request: Int32, release: Bool) -> Void {
    if request != this.m_lookAtRequest || !IsDefined(this.m_lookAt) {
      return;
    }
    if release {
      this.ReleaseLookAt();
    } else {
      PHELog.Trace(this.GetGameInstance(), "voice", "look-at request registered for V (reference " + IntToString(this.m_lookAt.outLookAtRef.id) + "); visible tracking needs observation.");
    }
  }

  private func ReleaseLookAt() -> Void {
    if !IsDefined(this.m_lookAt) {
      return;
    }
    let owner: ref<GameObject> = this.m_lookAtOwner;
    if IsDefined(owner) && owner.IsAttached() {
      LookAtRemoveEvent.QueueRemoveLookatEvent(owner, this.m_lookAt);
    }
    this.m_lookAt = null;
    this.m_lookAtOwner = null;
  }

  // The request number of the line Say started last.
  public func CurrentRequest() -> Int32 {
    return this.m_request;
  }

  // 1 when Audioware confirmed the given request, -1 when it failed or was replaced, 0 while its
  // result is still pending.
  public func OutcomeOf(request: Int32) -> Int32 {
    let index = ArrayFindFirst(this.m_outcomeRequests, request);
    if index >= 0 { return this.m_outcomeValues[index]; }
    return request == this.m_request ? 0 : -1;
  }

  private func StoreOutcome(request: Int32, value: Int32) -> Void {
    let index = ArrayFindFirst(this.m_outcomeRequests, request);
    if index >= 0 { this.m_outcomeValues[index] = value; return; }
    // A later reaction must not overwrite the result a conversation has not
    // consumed yet. Bound history so long play sessions do not grow it forever.
    if ArraySize(this.m_outcomeRequests) >= 16 {
      ArrayErase(this.m_outcomeRequests, 0);
      ArrayErase(this.m_outcomeValues, 0);
    }
    ArrayPush(this.m_outcomeRequests, request);
    ArrayPush(this.m_outcomeValues, value);
  }

  private func ReportOutcome(confirmed: Bool) -> Void {
    this.StoreOutcome(this.m_request, confirmed ? 1 : -1);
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
    line.speakerName = IsDefined(speaker as PlayerPuppet) ? "V" : "Panam";
    line.text = text;
    line.type = scnDialogLineType.Regular;
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    if !IsDefined(board) { return; }
    board.SetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, ToVariant([line]), true);
    this.m_subtitleId = line.id;
    this.m_subtitleShown = true;

    let hide: ref<PHESubtitleHideCallback> = new PHESubtitleHideCallback();
    hide.voice = this;
    hide.request = this.m_request;
    GameInstance.GetDelaySystem(game).DelayCallback(hide, duration + 0.3, false);
  }

  public func HideSubtitleForRequest(request: Int32) -> Void {
    if request == this.m_request { this.HideSubtitle(); }
  }

  private func HideSubtitle() -> Void {
    if !this.m_subtitleShown {
      return;
    }
    this.m_subtitleShown = false;
    let board: ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(GetAllBlackboardDefs().UIGameData);
    if IsDefined(board) {
      board.SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant([this.m_subtitleId]), true);
    }
  }
}
