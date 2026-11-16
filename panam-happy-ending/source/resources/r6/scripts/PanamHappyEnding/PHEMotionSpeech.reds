module PanamHappyEnding

public class PHEMotionSpeechCallback extends DelayCallback {
  public let owner: wref<PHEMotionSpeech>;
  public let generation: Int32;
  public func Call() -> Void {
    if IsDefined(this.owner) { this.owner.Step(this.generation); }
  }
}

// An isolated voiceset performance on the exact existing companion. This path
// has no AI lease, role changes, body animation, camera or player scene tier.
public class PHEMotionSpeech extends ScriptableSystem {
  private let m_actor: wref<ScriptedPuppet>;
  private let m_id: EntityID;
  private let m_request: Int32;
  private let m_generation: Int32;
  private let m_phase: Int32;
  private let m_started: Float;
  private let m_onset: Float;
  private let m_duration: Float;
  private let m_doneBefore: Int32;
  private let m_recover: Bool;

  public static func Get(game: GameInstance) -> ref<PHEMotionSpeech> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEMotionSpeech") as PHEMotionSpeech;
  }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  private func Fact(name: CName) -> Int32 { return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name); }
  private func Set(name: CName, value: Int32) -> Void { GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value); }
  public func IsBusy() -> Bool { return this.m_phase > 0 || this.m_recover; }
  public func AllowsVoice(request: Int32) -> Bool {
    return request > 0 && request == this.m_request && this.m_phase == 3;
  }
  public static func Moving(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(player) && IsDefined(actor) && (player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || Vector4.Length2D(player.GetVelocity()) > 0.1 || Vector4.Length2D(actor.GetVelocity()) > 0.1);
  }
  private func Safe() -> Bool {
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    let state: String;
    let companion = PHEDeps.FindPanam(state);
    let actor: ref<ScriptedPuppet> = this.m_actor;
    return IsDefined(player) && IsDefined(actor) && Equals(companion, actor)
      && PHEStandaloneCompanion.Get(this.GetGameInstance()).CanSpeakWhileMoving(this.m_id)
      && !this.m_actor.IsDead() && !ScriptedPuppet.IsDefeated(this.m_actor)
      && Vector4.Distance(player.GetWorldPosition(), this.m_actor.GetWorldPosition()) <= 30.0
      && StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) == 0;
  }
  public func Begin(actor: ref<ScriptedPuppet>, line: Int32, request: Int32, duration: Float) -> Bool {
    let entities = GameInstance.GetDynamicEntitySystem();
    let tagged = entities.GetTaggedIDs(n"phe_motion_speech_actor");
    if this.IsBusy() || !IsDefined(actor) || request <= 0 || line <= 0
      || line > PHEPartnerPresentationBank.Count() || duration <= 0.0 || !entities.IsReady()
      || !entities.IsManaged(actor.GetEntityID()) || ArraySize(tagged) > 0
      || !PHEVoice.AvailablePanam(this.GetGameInstance(), actor)
      || GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(actor) && !IsDefined(GetMountedVehicle(actor)) { return false; }
    this.m_actor = actor;
    this.m_id = actor.GetEntityID();
    if !this.Safe() { this.m_actor = null; return false; }
    entities.AssignTag(this.m_id, n"phe_motion_speech_actor");
    tagged = entities.GetTaggedIDs(n"phe_motion_speech_actor");
    if ArraySize(tagged) != 1 || NotEquals(tagged[0], this.m_id) {
      entities.UnassignTag(this.m_id, n"phe_motion_speech_actor"); this.m_actor = null; return false;
    }
    this.m_request = request;
    this.m_duration = duration;
    this.m_started = this.Now();
    this.m_onset = 0.0;
    this.m_phase = 1;
    this.m_generation += 1;
    this.m_doneBefore = this.Fact(n"phe_motion_done");
    this.Set(n"phe_motion_go", 0);
    this.Set(n"phe_motion_onset", 0);
    this.Set(n"phe_motion_abort", 0);
    this.Set(n"phe_motion_line", line);
    this.Set(n"phe_motion_request", 1);
    this.Schedule();
    return true;
  }
  private func Schedule() -> Void {
    let callback = new PHEMotionSpeechCallback();
    callback.owner = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, 0.03, false);
  }
  public func Cancel(request: Int32) -> Void {
    if request != this.m_request || this.m_phase == 0 { return; }
    this.m_phase = 4;
    this.Set(n"phe_motion_abort", 1);
  }
  private func Fail() -> Void {
    this.Cancel(this.m_request);
    PHEVoice.Get(this.GetGameInstance()).Cancel(this.m_request, true);
  }
  public func Step(generation: Int32) -> Void {
    if generation != this.m_generation { return; }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !entities.IsReady() { this.Schedule(); return; }
    if this.m_recover {
      if this.Fact(n"phe_motion_running") == 0 && this.Fact(n"phe_motion_request") == 0 {
        let tagged = entities.GetTaggedIDs(n"phe_motion_speech_actor");
        for id in tagged { entities.UnassignTag(id, n"phe_motion_speech_actor"); }
        this.m_recover = false;
      } else { this.Schedule(); }
      return;
    }
    if this.m_phase == 0 { return; }
    let now = this.Now();
    if this.m_phase < 4 && !this.Safe() { this.Fail(); }
    if this.m_phase == 1 {
      if this.Fact(n"phe_motion_running") > 0 {
        this.m_phase = 2;
        this.Set(n"phe_motion_sequence", this.m_request);
        this.Set(n"phe_motion_go", 1);
      } else if now - this.m_started > 5.0 { this.Fail(); }
    } else if this.m_phase == 2 {
      if this.Fact(n"phe_motion_onset") == 1 && this.Fact(n"phe_motion_sequence") == this.m_request {
        this.m_phase = 3;
        this.m_onset = now;
        PHEVoice.Get(this.GetGameInstance()).StartPresentedLine(this.m_request, this.m_actor);
        PHELog.Info(this.GetGameInstance(), "motion-speech", "native facial onset on the existing companion; request " + IntToString(this.m_request) + ".");
      } else if now - this.m_started > 6.0 { this.Fail(); }
    } else if this.m_phase == 3 {
      if this.Fact(n"phe_motion_running") == 0 {
        if this.Fact(n"phe_motion_done") == this.m_doneBefore { this.Fail(); }
        else { this.m_phase = 4; }
      } else if now - this.m_onset > this.m_duration + 3.0 { this.Fail(); }
    }
    if this.m_phase == 4 && this.Fact(n"phe_motion_request") == 0 && this.Fact(n"phe_motion_running") == 0 {
      entities.UnassignTag(this.m_id, n"phe_motion_speech_actor");
      this.m_actor = null;
      this.m_phase = 0;
      PHELog.Info(this.GetGameInstance(), "motion-speech", "facial performance released; companion AI was not borrowed.");
      return;
    }
    this.Schedule();
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_generation += 1;
    this.m_phase = 0;
    this.m_actor = null;
    this.m_recover = true;
    this.Set(n"phe_motion_abort", 1);
    this.Schedule();
  }
  private func OnDetach() -> Void {
    this.Cancel(this.m_request);
    this.m_generation += 1;
    this.m_recover = true;
  }
  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if !IsDefined(request.owner as PlayerPuppet) { return; }
    this.m_generation += 1;
    this.m_phase = 0;
    this.m_actor = null;
    this.m_recover = true;
    this.Set(n"phe_motion_abort", 1);
    this.Schedule();
  }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.OnDetach(); }
  }
}
