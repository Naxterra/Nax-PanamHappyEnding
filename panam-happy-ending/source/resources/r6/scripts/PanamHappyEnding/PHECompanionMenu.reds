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
  private let m_actions: array<Int32>;
  private let m_rows: String;
  private let m_waitForLookAway: Bool;
  private let m_replyPageSeen: Bool;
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
    this.m_waitForLookAway = false;
    this.m_replyPageSeen = false;
    ArrayClear(this.m_actions);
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
    if PHEEpilogue.Get(this.GetGameInstance()).ReservesCommitmentControls(player) { return false; }
    if PHEPartner.Get(this.GetGameInstance()).IsTalking() { return false; }
    let provider = PHEStandaloneCompanion.Get(this.GetGameInstance());
    let actor = provider.Actor();
    if !provider.Enabled() || !IsDefined(player) || !IsDefined(actor) || provider.Mode() == 3
      || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || NPCPuppet.IsInCombat(actor) || PHEActivities.Get(this.GetGameInstance()).ReservesNativeActor()
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || Vector4.Distance(player.GetWorldPosition(), actor.GetWorldPosition()) > 3.5
      || StrLen(PHECompanion.Get(this.GetGameInstance()).QuietReason(player)) > 0 { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(state) { return false; }
    let home = state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 2
      && PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player);
    if state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 1 && !home
      || state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.OutOfCombat) && !home
      || GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(actor.GetEntityID()) { return false; }
    return this.LookingAtCompanion();
  }
  private func LookingAtCompanion() -> Bool {
    let player = GetPlayer(this.GetGameInstance());
    let actor = PHEStandaloneCompanion.Get(this.GetGameInstance()).Actor();
    if !IsDefined(player) || !IsDefined(actor) { return false; }
    let target = GameInstance.GetTargetingSystem(this.GetGameInstance()).GetLookAtObject(player, true, true);
    return IsDefined(target) && Equals(target.GetEntityID(), actor.GetEntityID());
  }
  // Use the same gaze, ownership and native-interaction guards as the reply
  // menu before Panam asks a question. No camera turn or foreign hub takeover.
  public func CanOfferConversation() -> Bool {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    return IsDefined(this.m_listener) && now >= this.m_reopenAt && !this.m_waitForLookAway
      && this.Focused() && this.NativeFree();
  }
  private func ChoicePageReady(looking: Bool, waiting: Bool, actions: array<Int32>) -> Bool {
    if !looking {
      this.m_waitForLookAway = false;
      this.m_replyPageSeen = false;
      return false;
    }
    // An unanswered conversation must not turn its selected first reply into
    // Follow while V is still looking at the same person. Native interruptions
    // do not count as looking away.
    let replies = ArrayContains(actions, 21) || ArrayContains(actions, 24) || ArrayContains(actions, 26)
      || ArrayContains(actions, 30) || ArrayContains(actions, 32);
    if replies { this.m_replyPageSeen = true; }
    if this.m_replyPageSeen && !waiting {
      this.m_waitForLookAway = true;
    }
    // A temporary lack of usable replies is not the end of the conversation.
    // Hide it without substituting ordinary controls for the selected reply
    // or consuming the conversation's window.
    if waiting && !replies { return false; }
    return !this.m_waitForLookAway;
  }
  private func WaitingForReply() -> Bool {
    let game = this.GetGameInstance();
    let partner = PHEPartner.Get(game);
    let activities = PHEActivities.Get(game);
    return partner.WaitingForRoadsideChoice() || activities.WaitingForBeforeWeGoChoice()
      || partner.HasJobReplyPage(GetPlayer(game)) || partner.WaitingForOweChoice()
      || activities.WaitingForMarriedRoadChoice();
  }
  public func Tick() -> Void {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    if now < this.m_nextUpdate { return; }
    this.m_nextUpdate = now + 0.1;
    let bb = this.Board();
    let shown = now >= this.m_reopenAt && this.Focused() && this.NativeFree();
    let actions: array<Int32>;
    if shown { actions = this.Actions(); }
    if !this.ChoicePageReady(this.LookingAtCompanion(), this.WaitingForReply(), actions) {
      shown = false;
      ArrayClear(actions);
    }
    let rows: String;
    for item in actions { rows += ":" + IntToString(item); }
    let count = ArraySize(actions);
    let changed = NotEquals(shown, this.m_shown) || NotEquals(rows, this.m_rows);
    if NotEquals(rows, this.m_rows) { this.m_index = 0; }
    this.m_rows = rows;
    this.m_actions = actions;
    this.m_rowCount = count;
    if shown {
      if !this.m_shown {
        this.m_index = 0;
      }
      this.m_index = Min(this.m_index, count - 1);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, PHECompanionMenu.HubID(), true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, this.m_index, true);
    } else if this.m_shown && bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID) == PHECompanionMenu.HubID() {
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, -1, true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, 0, true);
    }
    this.m_shown = shown;
    PHEPartner.Get(this.GetGameInstance()).ObserveRoadsideChoicePage(shown && ArrayContains(actions, 21)
      && bb.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID) == PHECompanionMenu.HubID());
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
  // Match the provider's supported gameplay contexts. The exact idle-home
  // exception already applies to public scene commands through CanBorrow;
  // final action-specific preflight and native interaction priority still run.
  private func SceneControlsReady(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) { return false; }
    let state = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(state) { return false; }
    if state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 2
      && PHECompanion.Get(this.GetGameInstance()).HomeAmbientGameplay(player) { return true; }
    return state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) == 1
      && state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.OutOfCombat);
  }
  private func Actions() -> array<Int32> {
    let actions: array<Int32> = [0, 1, 2];
    let player = GetPlayer(this.GetGameInstance());
    let sceneGameplay = this.SceneControlsReady(player);
    let activities = PHEActivities.Get(this.GetGameInstance());
    let config = PHEConfig.Get(this.GetGameInstance());
    let partner = PHEPartner.Get(this.GetGameInstance());
    let companion = PHEStandaloneCompanion.Get(this.GetGameInstance()).Actor();
    if activities.WaitingForBeforeWeGoChoice() {
      if sceneGameplay && activities.CanChooseBeforeWeGo(player, companion) {
        return [24, 25];
      }
      return [];
    }
    if partner.WaitingForRoadsideChoice() {
      if !sceneGameplay || !partner.HasRoadsideChoices(player, companion) { return []; }
      if config.sceneAffection && config.handHolding { return [21, 22, 23]; }
      return [21, 23];
    }
    if partner.HasJobReplyPage(player) {
      // A call, line or mood can pause speech while the job reply is still
      // valid. Keep the row positions, including the basic commands and defer.
      if sceneGameplay { return [26, 27, 28, 0, 1, 2]; }
      return [];
    }
    if partner.WaitingForOweChoice() {
      if sceneGameplay && partner.CanChooseOweReply(player, companion) { return [30, 31]; }
      return [];
    }
    if activities.WaitingForMarriedRoadChoice() {
      if sceneGameplay && activities.CanChooseMarriedRoad(player, companion) { return [32, 33]; }
      return [];
    }
    if !PHERelationship.Get(this.GetGameInstance()).RefusesAffection() {
      if config.sceneAffection && sceneGameplay {
        ArrayPush(actions, 3); ArrayPush(actions, 4);
        if config.handHolding { ArrayPush(actions, 5); }
        ArrayPush(actions, 6);
      }
      if !activities.Active() {
        if activities.CanHome(GetPlayer(this.GetGameInstance())) { ArrayPush(actions, 7); }
        if activities.CanRaid() { ArrayPush(actions, 8); }
        if activities.CanDate() { ArrayPush(actions, 9); }
        if activities.CanOuting(n"out_beach") { ArrayPush(actions, 11); }
        if activities.CanOuting(n"out_bar") { ArrayPush(actions, 13); }
      }
    }
    if sceneGameplay && !PHERelationship.Get(this.GetGameInstance()).RefusesAffection()
      && activities.CanPrivate(GetPlayer(this.GetGameInstance())) { ArrayPush(actions, 14); }
    if activities.Active() { ArrayPush(actions, 10); }
    if sceneGameplay && activities.CanConfirmPrivate() { ArrayPush(actions, 15); }
    if PHEEndingBridge.Get(this.GetGameInstance()).CanContinue() { ArrayPush(actions, 16); }
    if sceneGameplay {
      if partner.CanStartCasualTalk(player, companion) {
        if partner.CanDiscussTopic(player, n"camp_stars") { ArrayPush(actions, 17); }
        if partner.CanDiscussTopic(player, n"camp_trains") { ArrayPush(actions, 18); }
        if partner.CanDiscussTopic(player, n"job_chat_thanks", companion) { ArrayPush(actions, 19); }
        if partner.CanDiscussTopic(player, n"job_chat_tease", companion) { ArrayPush(actions, 20); }
      }
      if partner.CanPromiseEveningTonight(player, companion) { ArrayPush(actions, 29); }
    }
    return actions;
  }
  private func Label(action: Int32) -> String {
    switch action {
      case 0: return "Follow me";
      case 1: return "Wait here";
      case 2: return "Go home";
      case 3: return "Kiss";
      case 4: return "Hug";
      case 5: return "Hold hands";
      case 6: return "Greet";
      case 7: return "Spend the evening here";
      case 8: return "Plan a raid together";
      case 9: return "Book an outside date";
      case 11: return "Let's go to the coast";
      case 13: return "Let's get a drink";
      case 14: return "Some time alone?";
      case 15: return "Yes. Stay with me";
      case 16: return "Continue Panam's story after the Tower";
      case 17: return "Look at the stars";
      case 18: return "Talk about trains";
      case 19: return "Thanks, Panam.";
      case 20: return "Well, well, not bad.";
      case 24: return "Stay a little longer";
      case 25: return "Head out together";
      case 26: return PHEPartner.Get(this.GetGameInstance()).JobChoiceLabel(true);
      case 27: return PHEPartner.Get(this.GetGameInstance()).JobChoiceLabel(false);
      case 28: return "Another time.";
      case 29: return "Promise to meet at camp tonight";
      case 30: return "I gave you my word. Next time, camp first.";
      case 31: return "Need a minute first.";
      case 32: return "Let's take the road for a while.";
      case 33: return "Catch up with you later.";
      case 21: return "Tell me about the old routes";
      case 22: return "Stay and hold hands";
      case 23: return "Another time";
      default: return PHEActivities.Get(this.GetGameInstance()).CanConfirmPrivate() ? "Another time" : "Cancel our current plan";
    }
  }
  private func ConversationTopic(action: Int32) -> CName {
    switch action {
      case 17: return n"camp_stars";
      case 18: return n"camp_trains";
      case 19: return n"job_chat_thanks";
      case 20: return n"job_chat_tease";
      case 21: return n"roadside_routes";
      case 22: return n"roadside_hold";
      case 23: return n"roadside_later";
    }
    return n"";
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
    for item in this.m_actions { ArrayPush(hub.choices, this.Choice(this.Label(item))); }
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
    if NotEquals(actionName, n"ChoiceApply") && NotEquals(actionName, n"ChoiceScrollUp") && NotEquals(actionName, n"ChoiceScrollDown") { return false; }
    let allowed = this.Actions();
    let waiting = this.WaitingForReply();
    // Input may arrive after expiry but before the next menu update.
    if !this.ChoicePageReady(this.LookingAtCompanion(), waiting, allowed) {
      if Equals(actionName, n"ChoiceApply") && !waiting {
        PHEDeps.Notify(this.GetGameInstance(), "That conversation is unavailable.");
        return this.FinishChoice(consumer);
      }
      ListenerActionConsumer.Consume(consumer);
      this.Hide();
      return true;
    }
    if Equals(actionName, n"ChoiceScrollUp") || Equals(actionName, n"ChoiceScrollDown") {
      let count = ArraySize(this.m_actions);
      if count <= 0 { return false; }
      this.m_index = (this.m_index + (Equals(actionName, n"ChoiceScrollDown") ? 1 : count - 1)) % count;
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, PHECompanionMenu.HubID(), true);
      bb.SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, this.m_index, true);
      ListenerActionConsumer.Consume(consumer);
      return true;
    }
    if NotEquals(actionName, n"ChoiceApply") { return false; }
    if this.m_index < 0 || this.m_index >= ArraySize(this.m_actions) { return false; }
    let index = this.m_actions[this.m_index];
    if !ArrayContains(allowed, index) {
      if index < 21 || index > 33 { return false; }
      PHEDeps.Notify(this.GetGameInstance(), "That conversation is unavailable.");
      return this.FinishChoice(consumer);
    }
    // Record only a validated choice in this hub. Native keys and the two
    // cursors distinguish input bindings from a rendered/dispatch mismatch.
    let nativeKeys: array<Int32> = ListenerAction.GetKey(action);
    let keys: String;
    for key in nativeKeys { keys += (StrLen(keys) > 0 ? "," : "") + IntToString(key); }
    PHELog.Info(this.GetGameInstance(), "input", "companion menu ChoiceApply accepted: keys [" + keys
      + "]; pattern " + NameToString(ListenerAction.GetPatternName(action))
      + "; type " + IntToString(EnumInt(ListenerAction.GetType(action)))
      + "; hub " + IntToString(active)
      + "; native index " + IntToString(bb.GetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex))
      + "; local index " + IntToString(this.m_index) + "; action " + IntToString(index) + ".");
    let provider = PHEStandaloneCompanion.Get(this.GetGameInstance());
    switch index {
      case 0: provider.CallFromPlayer(); break;
      case 1: provider.WaitHere(); break;
      case 2: provider.Dismiss(); break;
      case 3: provider.QueueAffection(1); break;
      case 4: provider.QueueAffection(2); break;
      case 5: provider.QueueAffection(4); break;
      case 6: provider.QueueAffection(3); break;
      case 7: PHEActivities.Get(this.GetGameInstance()).StartHome(); break;
      case 8: PHEActivities.Get(this.GetGameInstance()).StartRaid(); break;
      case 9: PHEActivities.Get(this.GetGameInstance()).StartDate(); break;
      case 10: PHEActivities.Get(this.GetGameInstance()).Cancel(); break;
      case 11: PHEActivities.Get(this.GetGameInstance()).StartOuting(n"out_beach"); break;
      case 13: PHEActivities.Get(this.GetGameInstance()).StartOuting(n"out_bar"); break;
      case 14: PHEActivities.Get(this.GetGameInstance()).StartPrivate(); break;
      case 15: PHEActivities.Get(this.GetGameInstance()).ConfirmPrivate(); break;
      case 16: PHEEndingBridge.Get(this.GetGameInstance()).Continue(); break;
      case 17:
      case 18:
      case 19:
      case 20:
        if !PHEPartner.Get(this.GetGameInstance()).StartCasualTalk(
          GetPlayer(this.GetGameInstance()), provider.Actor(), this.ConversationTopic(index)) {
          PHEDeps.Notify(this.GetGameInstance(), PHEVoice.Get(this.GetGameInstance()).IsBusy()
            ? "Let the current line finish first." : "That conversation is unavailable.");
        }
        break;
      case 24:
      case 25:
        if !PHEActivities.Get(this.GetGameInstance()).ChooseBeforeWeGo(
          GetPlayer(this.GetGameInstance()), provider.Actor(), index == 24) {
          PHEDeps.Notify(this.GetGameInstance(), "That conversation is unavailable.");
        }
        break;
      case 26:
      case 27:
        if !PHEPartner.Get(this.GetGameInstance()).ChooseJobReply(
          GetPlayer(this.GetGameInstance()), provider.Actor(), index == 26) {
          PHEDeps.Notify(this.GetGameInstance(), PHEVoice.Get(this.GetGameInstance()).IsBusy()
            ? "Let the current line finish first." : "That conversation is unavailable.");
        }
        break;
      case 28:
        if !PHEPartner.Get(this.GetGameInstance()).DeferJobReply(GetPlayer(this.GetGameInstance()), provider.Actor()) {
          PHEDeps.Notify(this.GetGameInstance(), "That conversation is unavailable.");
        }
        break;
      case 21:
      case 22:
      case 23:
        if !PHEPartner.Get(this.GetGameInstance()).TakeRoadsideChoice(
          GetPlayer(this.GetGameInstance()), provider.Actor(), this.ConversationTopic(index)) {
          PHEDeps.Notify(this.GetGameInstance(), "That conversation is unavailable.");
        }
        break;
      case 29:
        if !PHEPartner.Get(this.GetGameInstance()).PromiseEveningTonight() {
          PHEDeps.Notify(this.GetGameInstance(), "That invitation is unavailable.");
        }
        break;
      case 30:
      case 31:
        if !PHEPartner.Get(this.GetGameInstance()).ChooseOweReply(
          GetPlayer(this.GetGameInstance()), provider.Actor(), index == 30) {
          PHEDeps.Notify(this.GetGameInstance(), PHEVoice.Get(this.GetGameInstance()).IsBusy()
            ? "Let the current line finish first." : "That conversation is unavailable.");
        }
        break;
      case 32:
      case 33:
        if !PHEActivities.Get(this.GetGameInstance()).ChooseMarriedRoad(
          GetPlayer(this.GetGameInstance()), provider.Actor(), index == 32) {
          PHEDeps.Notify(this.GetGameInstance(), PHEVoice.Get(this.GetGameInstance()).IsBusy()
            ? "Let the current line finish first." : "That conversation is unavailable.");
        }
        break;
      default: return false;
    }
    return this.FinishChoice(consumer);
  }
  private func FinishChoice(consumer: ListenerActionConsumer) -> Bool {
    ListenerActionConsumer.Consume(consumer);
    this.m_reopenAt = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance())) + 1.0;
    this.m_replyPageSeen = false;
    ArrayClear(this.m_actions);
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
