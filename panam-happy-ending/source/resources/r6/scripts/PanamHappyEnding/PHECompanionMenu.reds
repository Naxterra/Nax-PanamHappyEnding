module PanamHappyEnding

// A transient native dialogue hub. It is never written into another quest's
// choices and yields whenever a native hub or interaction takes precedence.
public class PHECompanionMenu extends ScriptableSystem {
  private let m_shown: Bool;
  private let m_nextUpdate: Float;
  private let m_index: Int32;
  private let m_listener: ref<PHECompanionInput>;
  private let m_player: wref<PlayerPuppet>;
  private let m_reopenAt: Float;
  private let m_rowCount: Int32;
  public static func Get(game: GameInstance) -> ref<PHECompanionMenu> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHECompanionMenu") as PHECompanionMenu;
  }
  public static func HubID() -> Int32 = 1346913536;
  public func Attach(player: ref<PlayerPuppet>) -> Void {
    this.Detach();
    this.m_player = player;
    this.m_listener = new PHECompanionInput();
    this.m_listener.owner = this;
    player.RegisterInputListener(this.m_listener, n"ChoiceApply");
    player.RegisterInputListener(this.m_listener, n"ChoiceScrollUp");
    player.RegisterInputListener(this.m_listener, n"ChoiceScrollDown");
  }
  public func Detach() -> Void {
    if IsDefined(this.m_player) && IsDefined(this.m_listener) {
      this.m_player.UnregisterInputListener(this.m_listener, n"ChoiceApply");
      this.m_player.UnregisterInputListener(this.m_listener, n"ChoiceScrollUp");
      this.m_player.UnregisterInputListener(this.m_listener, n"ChoiceScrollDown");
    }
    this.m_listener = null;
    this.m_player = null;
    this.Hide();
  }
  private func Hide() -> Void {
    let bb = this.Board();
    this.m_shown = false;
    if bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID) == PHECompanionMenu.HubID() {
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, -1, true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, 0, true);
    }
    bb.SetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs,
      bb.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs), true);
  }
  private func Board() -> ref<IBlackboard> {
    return GameInstance.GetBlackboardSystem(this.GetGameInstance()).Get(GetAllBlackboardDefs().UIInteractions);
  }
  public func Focused() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let provider = PHEStandaloneCompanion.Get(this.GetGameInstance());
    let actor = provider.Actor();
    if !provider.Enabled() || !IsDefined(player) || !IsDefined(actor) || provider.Mode() == 3
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 3.5
      || StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) > 0 { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(state) || state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 1
      || state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat)
      || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(actor.GetEntityID()) { return false; }
    let target = GameInstance.GetTargetingSystem(this.GetGameInstance()).GetLookAtObject(player, true, true);
    return IsDefined(target) && Equals(target.GetEntityID(), actor.GetEntityID());
  }
  public func Tick() -> Void {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    if now < this.m_nextUpdate { return; }
    this.m_nextUpdate = now + 0.1;
    let bb = this.Board();
    let shown = now >= this.m_reopenAt && this.Focused() && this.NativeFree();
    let count = PHERelationship.Get(this.GetGameInstance()).RefusesAffection() ? 3 : 7;
    let changed = NotEquals(shown, this.m_shown) || count != this.m_rowCount;
    this.m_rowCount = count;
    if shown {
      if !this.m_shown {
        this.m_index = 0;
      }
      if PHERelationship.Get(this.GetGameInstance()).RefusesAffection() { this.m_index = Min(this.m_index, 2); }
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, PHECompanionMenu.HubID(), true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, this.m_index, true);
    } else if this.m_shown && bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID) == PHECompanionMenu.HubID() {
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, -1, true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, 0, true);
    }
    this.m_shown = shown;
    if !changed { return; }
    bb.SetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs,
      bb.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs), true);
  }
  private func NativeFree() -> Bool {
    let bb = this.Board();
    let data: DialogChoiceHubs = FromVariant<DialogChoiceHubs>(bb.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs));
    let button: InteractionChoiceHubData = FromVariant<InteractionChoiceHubData>(bb.GetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub));
    let loot: LootData = FromVariant<LootData>(bb.GetVariant(GetAllBlackboardDefs().UIInteractions.LootData));
    let active = bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    return (active == -1 || active == PHECompanionMenu.HubID()) && ArraySize(data.choiceHubs) == 0
      && !(button.active && ArraySize(button.choices) > 0) && !loot.isActive;
  }
  public func YieldToNative() -> Void {
    if this.m_shown && !this.NativeFree() { this.Hide(); }
  }
  private func Choice(label: String) -> ListChoiceData {
    let row: ListChoiceData;
    row.localizedName = label;
    ChoiceTypeWrapper.SetType(row.type, gameinteractionsChoiceType.Blueline);
    return row;
  }
  public func Augment(value: Variant) -> Variant {
    let data: DialogChoiceHubs = FromVariant<DialogChoiceHubs>(value);
    if ArraySize(data.choiceHubs) != 0 || !this.m_shown || !this.Focused() || !this.NativeFree() { return value; }
    let button: InteractionChoiceHubData = FromVariant<InteractionChoiceHubData>(this.Board().GetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub));
    if button.active && ArraySize(button.choices) > 0 { return value; }
    let hub: ListChoiceHubData;
    hub.id = PHECompanionMenu.HubID();
    hub.title = "Panam";
    hub.activityState = EVisualizerActivityState.Active;
    ArrayPush(hub.choices, this.Choice("Follow me"));
    ArrayPush(hub.choices, this.Choice("Wait here"));
    ArrayPush(hub.choices, this.Choice("Go home"));
    if !PHERelationship.Get(this.GetGameInstance()).RefusesAffection() {
      ArrayPush(hub.choices, this.Choice("Kiss"));
      ArrayPush(hub.choices, this.Choice("Hug"));
      ArrayPush(hub.choices, this.Choice("Hold hands"));
      ArrayPush(hub.choices, this.Choice("Greet"));
    }
    ArrayPush(data.choiceHubs, hub);
    return ToVariant(data);
  }
  public func Handle(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if !this.m_shown || !this.Focused() || !this.NativeFree()
      || NotEquals(ListenerAction.GetType(action), gameinputActionType.BUTTON_PRESSED) { return false; }
    let bb = this.Board();
    let active = bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    // Native navigation clears an unregistered virtual hub before notifying
    // listeners. Retain our local cursor only while its fresh context is ours.
    if active != -1 && active != PHECompanionMenu.HubID() { return false; }
    let actionName = ListenerAction.GetName(action);
    if Equals(actionName, n"ChoiceScrollUp") || Equals(actionName, n"ChoiceScrollDown") {
      let count = PHERelationship.Get(this.GetGameInstance()).RefusesAffection() ? 3 : 7;
      this.m_index = (this.m_index + (Equals(actionName, n"ChoiceScrollDown") ? 1 : count - 1)) % count;
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, PHECompanionMenu.HubID(), true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, this.m_index, true);
      ListenerActionConsumer.Consume(consumer);
      return true;
    }
    if NotEquals(actionName, n"ChoiceApply") { return false; }
    let index = this.m_index;
    if index >= 3 && PHERelationship.Get(this.GetGameInstance()).RefusesAffection() { return false; }
    let provider = PHEStandaloneCompanion.Get(this.GetGameInstance());
    switch index {
      case 0: provider.Call(); break;
      case 1: provider.WaitHere(); break;
      case 2: provider.Dismiss(); break;
      case 3: provider.QueueAffection(1); break;
      case 4: provider.QueueAffection(2); break;
      case 5: provider.QueueAffection(4); break;
      case 6: provider.QueueAffection(3); break;
      default: return false;
    }
    ListenerActionConsumer.Consume(consumer);
    this.m_reopenAt = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())) + 1.0;
    this.Hide();
    return true;
  }
}

public class PHECompanionInput extends IScriptable {
  public let owner: wref<PHECompanionMenu>;
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if IsDefined(this.owner) { return this.owner.Handle(action, consumer); }
    return false;
  }
}

@wrapMethod(InteractionUIBase)
protected cb func OnDialogsData(value: Variant) -> Bool {
  PHECompanionMenu.Get(GetGameInstance()).YieldToNative();
  return wrappedMethod(PHECompanionMenu.Get(GetGameInstance()).Augment(value));
}
@wrapMethod(InteractionUIBase)
protected cb func OnInteractionData(value: Variant) -> Bool {
  PHECompanionMenu.Get(GetGameInstance()).YieldToNative();
  return wrappedMethod(value);
}
@wrapMethod(InteractionUIBase)
protected cb func OnLootingData(value: Variant) -> Bool {
  PHECompanionMenu.Get(GetGameInstance()).YieldToNative();
  return wrappedMethod(value);
}
@wrapMethod(PlayerPuppet)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  PHECompanionMenu.Get(this.GetGame()).Attach(this);
  return result;
}
