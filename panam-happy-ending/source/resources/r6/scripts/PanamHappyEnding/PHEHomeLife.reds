module PanamHappyEnding

// Supplies go to an opened native home stash. Concern texts follow an observed
// wanted incident. Installed providers retain these features until removed.
public class PHEHomeLife extends ScriptableSystem {
  private persistent let m_giftDue: Int32;
  private persistent let m_gifts: Int32;
  private persistent let m_giftText: Int32;
  private persistent let m_wantedDue: Int32;
  private persistent let m_wantedUntil: Int32;
  private persistent let m_wantedReceipt: Int32;
  private persistent let m_wantedTexts: Int32;
  private persistent let m_privateInvite: Bool;
  private persistent let m_privateInviteDue: Int32;
  private persistent let m_privateInviteCount: Int32;
  private let m_ownersKnown: Bool;
  private let m_ownersAt: Float;
  private let m_giftProvider: Bool;
  private let m_wantedProvider: Bool;
  private let m_heatArmed: Bool;
  private let m_wasWanted: Bool;
  private let m_wantedAt: Float;
  private let m_wantedQueued: Bool;
  private let m_settleUntil: Float;

  public static func Get(game: GameInstance) -> ref<PHEHomeLife> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEHomeLife") as PHEHomeLife;
  }
  private func Now() -> Float { return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())); }
  private func Minute() -> Int32 {
    let time = GameInstance.GetTimeSystem(this.GetGameInstance()).GetGameTime();
    return GameTime.Days(time) * 1440 + GameTime.Hours(time) * 60 + GameTime.Minutes(time);
  }
  public func QueuePrivateInvite() -> Void {
    if PHEConfig.Get(this.GetGameInstance()).privateMoments && this.Minute() >= this.m_privateInviteDue {
      this.m_privateInvite = true;
    }
  }
  public func UpdateProviders(gifts: Bool, wanted: Bool) -> Void {
    this.m_ownersKnown = true;
    this.m_ownersAt = this.Now();
    this.m_giftProvider = gifts;
    this.m_wantedProvider = wanted;
  }
  private func ProvidersFresh() -> Bool {
    return this.m_ownersKnown && this.Now() >= this.m_ownersAt && this.Now() - this.m_ownersAt <= 2.0;
  }
  public static func TextID(kind: CName, index: Int32) -> String {
    return "phe_" + NameToString(kind) + "_" + IntToString(index % 4 + 1);
  }
  private func Send(kind: CName, index: Int32) -> Void {
    let journal = GameInstance.GetJournalManager(this.GetGameInstance());
    let path = "contacts/panam/phe_" + NameToString(kind);
    journal.ChangeEntryState(path, "gameJournalPhoneConversation", gameJournalEntryState.Active, JournalNotifyOption.DoNotNotify);
    let message = path + "/" + PHEHomeLife.TextID(kind, index);
    // Reusing an authored message must produce a new notification after cooldown.
    journal.ChangeEntryState(message, "gameJournalPhoneMessage", gameJournalEntryState.Inactive, JournalNotifyOption.DoNotNotify);
    journal.ChangeEntryState(message, "gameJournalPhoneMessage", gameJournalEntryState.Active, JournalNotifyOption.Notify);
    PHELog.Info(this.GetGameInstance(), "home life", "activated " + message + ".");
  }
  private func Free(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) || player.IsDead() || player.IsInCombat() || !PHEPartner.IsPartner(this.GetGameInstance()) { return false; }
    let board = player.GetPlayerStateMachineBlackboard();
    let companion = PHECompanion.Get(this.GetGameInstance());
    // The idle H10 default scene keeps ordinary apartment gameplay at tier2.
    // Reuse its positive native-identity proof; other scenes still defer.
    return IsDefined(board) && (board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      || companion.HomeAmbientGameplay(player)) && StrLen(companion.QuietReason(player)) == 0;
  }
  private func Apart(player: ref<PlayerPuppet>, withV: Bool) -> Bool {
    if withV { return false; }
    let owner = PHEStandaloneCompanion.Get(this.GetGameInstance());
    // A following companion who falls behind is still travelling with V.
    if owner.Enabled() && owner.Mode() == 1 { return false; }
    let nearby = PHEDeps.NearbyPanams(this.GetGameInstance(), player, 30.0);
    return ArraySize(nearby) == 0;
  }
  private func DeliveryPlace(player: ref<PlayerPuppet>) -> Bool {
    return IsDefined(player) && (PHEActivities.AtHome(player)
      || PHEDirector.Place(player) == PHEDirector.PlaceCamp());
  }
  public func DeliveryReady(player: ref<PlayerPuppet>, stash: ref<Stash>) -> Bool {
    let config = PHEConfig.Get(this.GetGameInstance());
    return this.ProvidersFresh() && !this.m_giftProvider && config.apartmentGifts && config.gifts && config.partnerTexts
      && this.m_giftDue > 0 && this.Minute() >= this.m_giftDue && this.Free(player) && this.DeliveryPlace(player)
      && !PHERelationship.Get(this.GetGameInstance()).IsCold()
      && IsDefined(stash) && stash.IsPlayerStash()
      && Vector4.Distance(player.GetWorldPosition(), stash.GetWorldPosition()) <= 5.0;
  }
  public func OnStashOpened(stash: ref<Stash>, wasReady: Bool, previous: ref<StorageUserData>) -> Void {
    if !wasReady || !this.ProvidersFresh() || this.m_giftProvider || this.Minute() < this.m_giftDue { return; }
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) || !IsDefined(stash) || !this.DeliveryPlace(player)
      || !stash.IsPlayerStash() || Vector4.Distance(player.GetWorldPosition(), stash.GetWorldPosition()) > 5.0 { return; }
    let storage = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().StorageBlackboard);
    if !IsDefined(storage) { return; }
    let data: ref<StorageUserData> = FromVariant<ref<StorageUserData>>(storage.GetVariant(GetAllBlackboardDefs().StorageBlackboard.StorageData));
    // Opening creates a new native data object. A leftover entry for the same
    // stash is not proof that this open action actually reached native storage.
    if !IsDefined(data) || Equals(data, previous) || !IsDefined(data.storageObject)
      || NotEquals(data.storageObject.GetEntityID(), stash.GetEntityID()) { return; }
    let item = ItemID.FromTDBID(PHEDirector.GiftItem(this.m_gifts));
    if !GameInstance.GetTransactionSystem(game).GiveItem(stash, item, 1) {
      PHELog.Warn(game, "home life", "the stash refused the supplies; delivery remains due.");
      return;
    }
    this.m_gifts += 1;
    this.m_giftDue = this.Minute() + 3 * 1440;
    this.m_giftText = this.m_gifts;
    GameInstance.GetQuestsSystem(game).SetFact(n"phe_home_gifts", this.m_gifts);
    PHELog.Info(game, "home life", "delivered one nomad supply item to the native opened stash; receipt " + IntToString(this.m_gifts) + ".");
  }
  public func Tick(player: ref<PlayerPuppet>, withV: Bool) -> Void {
    if !IsDefined(player) { return; }
    let board = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(board) || board.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) < 1 { return; }
    let config = PHEConfig.Get(this.GetGameInstance());
    let minute = this.Minute();
    if this.m_giftDue <= 0 && PHEPartner.IsPartner(this.GetGameInstance()) { this.m_giftDue = minute + 2 * 1440; }
    if this.m_settleUntil <= 0.0 { this.m_settleUntil = this.Now() + 8.0; }
    let heat = player.GetPreventionSystem().GetHeatStageAsInt();
    if this.Now() >= this.m_settleUntil {
      if !this.m_heatArmed {
        this.m_heatArmed = true;
        this.m_wasWanted = heat > 0u;
        // Existing heat in a loaded save is history, not a new incident.
        this.m_wantedQueued = heat > 0u;
      } else if heat == 0u {
        this.m_wasWanted = false;
        this.m_wantedQueued = false;
        this.m_wantedAt = 0.0;
      } else {
        if !this.m_wasWanted { this.m_wasWanted = true; this.m_wantedAt = this.Now(); }
        if !config.wantedTexts || !config.partnerTexts || this.ProvidersFresh() && this.m_wantedProvider {
          this.m_wantedQueued = true;
        }
        if heat >= 2u && !this.m_wantedQueued && this.Now() - this.m_wantedAt >= 8.0
          && this.ProvidersFresh() && !this.m_wantedProvider && config.wantedTexts && config.partnerTexts
          && PHEPartner.IsPartner(this.GetGameInstance()) && minute >= this.m_wantedReceipt {
          if this.Apart(player, withV) {
            this.m_wantedQueued = true;
            this.m_wantedDue = minute + 1;
            this.m_wantedUntil = minute + 180;
            this.m_wantedReceipt = minute + 1440;
            PHELog.Info(this.GetGameInstance(), "home life", "queued concern after a newly observed wanted incident while apart.");
          }
        }
      }
    }
    if !config.partnerTexts || !this.ProvidersFresh() || !this.Free(player) { return; }
    if this.m_privateInvite && config.privateMoments && this.Apart(player, withV)
      && !PHERelationship.Get(this.GetGameInstance()).IsCold() {
      this.m_privateInvite = false;
      this.m_privateInviteDue = minute + 2 * 1440;
      this.Send(n"private_invitation", this.m_privateInviteCount);
      this.m_privateInviteCount += 1;
      return;
    }
    if this.m_wantedDue > 0 {
      if !config.wantedTexts || this.m_wantedProvider || minute > this.m_wantedUntil {
        this.m_wantedDue = 0;
      } else if minute >= this.m_wantedDue && this.Apart(player, withV) {
        this.m_wantedDue = 0;
        this.Send(n"wanted_concern", this.m_wantedTexts);
        this.m_wantedTexts += 1;
        return;
      }
    }
    if this.m_giftText > 0 && config.apartmentGifts && config.gifts && !this.m_giftProvider {
      let receipt = this.m_giftText;
      this.m_giftText = 0;
      this.Send(n"home_delivery", receipt - 1);
    }
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_ownersKnown = false;
    this.m_heatArmed = false;
    this.m_settleUntil = 0.0;
    this.m_wantedAt = 0.0;
  }
  private final func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    if IsDefined(request.owner as PlayerPuppet) { this.m_ownersKnown = false; this.m_heatArmed = false; this.m_settleUntil = 0.0; }
  }
}

@wrapMethod(Stash)
protected cb func OnOpenStash(evt: ref<OpenStash>) -> Bool {
  let life = PHEHomeLife.Get(this.GetGame());
  let ready = life.DeliveryReady(GetPlayer(this.GetGame()), this);
  let previous: ref<StorageUserData>;
  if ready {
    let storage = GameInstance.GetBlackboardSystem(this.GetGame()).Get(GetAllBlackboardDefs().StorageBlackboard);
    if IsDefined(storage) {
      previous = FromVariant<ref<StorageUserData>>(storage.GetVariant(GetAllBlackboardDefs().StorageBlackboard.StorageData));
    } else { ready = false; }
  }
  let result = wrappedMethod(evt);
  life.OnStashOpened(this, ready, previous);
  return result;
}
