module PanamHappyEnding

// Eligibility is supplied by the companion's own local receipt store. A receipt
// only offers a choice; it never imports progress merely because a save loaded.
public class PHEEndingBridge extends ScriptableSystem {
  private let m_hi: Int32;
  private let m_lo: Int32;
  private let m_verified: Bool;

  public static func Get(game: GameInstance) -> ref<PHEEndingBridge> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEEndingBridge") as PHEEndingBridge;
  }

  public func SetVerified(hi: Int32, lo: Int32, verified: Bool) -> Void {
    this.m_hi = hi;
    this.m_lo = lo;
    this.m_verified = verified && hi > 0 && lo > 0;
  }

  public func CanIdentifyTimeline() -> Bool {
    let game = this.GetGameInstance();
    let q = GameInstance.GetQuestsSystem(game);
    let player = GetPlayer(game) as PlayerPuppet;
    if !IsDefined(player) || q.GetFact(n"q307_done") > 0 || q.GetFact(n"q307_point_of_no_return") > 0 { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    return IsDefined(board) && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1;
  }

  public func RefreshCallPreference() -> Void {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    let disabled = PHEConfig.Get(this.GetGameInstance()).mitchHappyCall ? 0 : 1;
    if q.GetFact(n"phe_mitch_happy_call_disabled") != disabled {
      q.SetFact(n"phe_mitch_happy_call_disabled", disabled);
    }
  }

  // A confirmed native save selection can identify an older campaign even in
  // its ending. This permits only our identity, never a completion receipt.
  public func CanIdentifyObservedTimeline() -> Bool {
    let player = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if !IsDefined(player) || !player.IsAttached() { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    return IsDefined(board) && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) >= 1;
  }

  public func CanContinue() -> Bool {
    let game = this.GetGameInstance();
    let q = GameInstance.GetQuestsSystem(game);
    let player = GetPlayer(game) as PlayerPuppet;
    // A verified credits receipt identifies the playthrough, not a release
    // from a native Tower segment which this checkpoint is still running.
    if q.GetFact(n"q307_point_of_no_return") > 0 && q.GetFact(n"q307_done") == 0 { return false; }
    if !this.m_verified || !IsDefined(player) || player.IsDead()
      || !PHEConfig.Get(game).towerContinuation
      || q.GetFact(n"phe_timeline_hi") != this.m_hi || q.GetFact(n"phe_timeline_lo") != this.m_lo
      || q.GetFact(n"sq027_panam_lover") <= 0 || q.GetFact(n"phe_tower_continue") > 0
      || q.GetFact(n"phe_tower_reunion_scene_done") > 0 || q.GetFact(n"phe_married") > 0
      || PHEActivities.Get(game).Active() || PHEVoice.Get(game).IsBusy()
      || PHEAffection.Get(game).SuppressesCompanionSpawn() || q.GetFact(n"phe_affection_request") > 0
      || PHEPartner.Get(game).IsTalking()
      || IsDefined(GetMountedVehicle(player)) || player.IsInCombat()
      || GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player)
      || StrLen(PHECompanion.Get(game).QuietReason(player)) > 0 { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    return IsDefined(board) && board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1;
  }

  public func Continue() -> Bool {
    if !this.CanContinue() { return false; }
    if !PHEPartner.Get(this.GetGameInstance()).PrepareTowerContinuation() { return false; }
    // This explicit choice begins only our own follow-up. The checkpoint's
    // native q307_done, romance, inventory and native quest state stay intact.
    GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(n"phe_tower_continue", 1);
    PHELog.Info(this.GetGameInstance(), "ending", "earned Tower continuation accepted for this saved timeline; original ending facts unchanged.");
    PHEDeps.Notify(this.GetGameInstance(), "Panam's Tower follow-up is now available in her messages.");
    return true;
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_verified = false;
    this.RefreshCallPreference();
  }

  private final func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.RefreshCallPreference(); }
  }

  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    this.m_verified = false;
  }
}
