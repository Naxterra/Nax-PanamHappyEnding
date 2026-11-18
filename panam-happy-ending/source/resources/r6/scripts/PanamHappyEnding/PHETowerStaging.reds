module PanamHappyEnding

// Movement and acquisition stay in the native scene graph. The coordinator
// publishes its scene conditions and checks V's equipment during the kiss.
public class PHETowerStaging extends ScriptableSystem {
  private persistent let m_armed: Bool;
  private persistent let m_actor: EntityID;
  private persistent let m_entryBefore: Int32;
  private persistent let m_completedBefore: Int32;
  private persistent let m_failedBefore: Int32;
  private persistent let m_playerOrigin: Vector4;
  private persistent let m_retryBlocked: Bool;
  private persistent let m_retryOrigin: Vector4;
  private persistent let m_kissStepOrigin: Vector4;
  private let m_stableTicks: Int32;
  private let m_closeInvalidSince: Float;
  private let m_kissStepStarted: Float;
  private let m_kissStepFallback: Bool;
  private let m_position: Vector4;
  private let m_yaw: Float;
  private let m_entryWaitSince: Float;
  private let m_entryWaitNotified: Bool;
  private let m_kissArmsPending: ItemID;
  private let m_kissArmChecksRemaining: Int32;

  public static func Get(game: GameInstance) -> ref<PHETowerStaging> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHETowerStaging") as PHETowerStaging;
  }
  private func Fact(name: CName) -> Int32 {
    return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name);
  }
  private func SetFact(name: CName, value: Int32) -> Void {
    let q = GameInstance.GetQuestsSystem(this.GetGameInstance());
    if q.GetFact(name) != value { q.SetFact(name, value); }
  }
  private func ArrivalGate() -> ref<PHETowerArrivalGate> {
    return GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"PanamHappyEnding.PHETowerArrivalGate") as PHETowerArrivalGate;
  }
  private func ApproachHint() -> Void {
    PHEDeps.Notify(this.GetGameInstance(), "Find a clear spot near Panam and approach her again.");
  }
  private func ReadyLog() -> Void {
    PHELog.Info(this.GetGameInstance(), "quest", "Tower native approach reached V with the same resident and a clear, stable conversation space.");
  }
  public func CanArm(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) { return false; }
    if this.m_retryBlocked && Vector4.Distance(player.GetWorldPosition(), this.m_retryOrigin) >= 2.0 {
      this.m_retryBlocked = false;
    }
    return !this.m_retryBlocked;
  }
  public func Arm(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Void {
    this.m_actor = actor.GetEntityID();
    this.m_playerOrigin = player.GetWorldPosition();
    this.m_entryBefore = this.Fact(n"phe_tower_scene_entered_count");
    this.m_completedBefore = this.Fact(n"phe_tower_stage_completed_count");
    this.m_failedBefore = this.Fact(n"phe_tower_stage_failed_count");
    this.m_stableTicks = 0;
    this.m_closeInvalidSince = 0.0;
    this.m_kissStepStarted = 0.0;
    this.m_kissStepFallback = false;
    this.m_armed = true;
    this.m_entryWaitSince = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
    this.m_entryWaitNotified = false;
    this.m_kissArmChecksRemaining = 0;
    this.SetFact(n"phe_tower_stage_abort", 0);
    this.SetFact(n"phe_tower_stage_ready", 0);
    this.SetFact(n"phe_tower_stage_move_done", 0);
    this.SetFact(n"phe_tower_stage_route", 0);
    this.SetFact(n"phe_tower_kiss_arms_check", 0);
  }
  private func Abort(reason: String) -> Void {
    if this.Fact(n"phe_tower_stage_abort") == 0 {
      this.SetFact(n"phe_tower_stage_abort", 1);
      PHELog.Info(this.GetGameInstance(), "quest", "Tower approach released without reunion credit: " + reason);
    }
    this.SetFact(n"phe_tower_stage_ready", 0);
    this.m_stableTicks = 0;
  }
  public func Completed(actor: ref<ScriptedPuppet>) -> Bool {
    return IsDefined(actor) && Equals(actor.GetEntityID(), this.m_actor) && this.StageReceiptComplete();
  }
  private func StageReceiptComplete() -> Bool {
    return this.m_armed && this.Fact(n"phe_tower_scene_entered_count") == this.m_entryBefore + 1
      && this.Fact(n"phe_tower_stage_completed_count") == this.m_completedBefore + 1
      && this.Fact(n"phe_tower_stage_abort") == 0;
  }
  private func FacesPlayer(player: ref<PlayerPuppet>, actor: ref<ScriptedPuppet>) -> Bool {
    let delta = player.GetWorldPosition() - actor.GetWorldPosition();
    let horizontal = new Vector4(delta.X, delta.Y, 0.0, 0.0);
    if Vector4.Length(horizontal) < 0.001 { return false; }
    // Forty degrees gives her head room to track V without a body turn.
    return Vector4.Dot(Vector4.Normalize(horizontal), actor.GetWorldForward()) >= 0.766;
  }
  private func RestoreMissingKissArms(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) || !player.IsAttached() || player.IsDead() || player.IsReplacer() { return; }
    let game = this.GetGameInstance();
    let state = player.GetPlayerStateMachineBlackboard();
    if !IsDefined(state) || state.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 4 { return; }
    let resident = PHEPartner.NativeCampPanam(game);
    if !IsDefined(resident) || NotEquals(resident.GetEntityID(), this.m_actor) || !resident.IsAttached() { return; }
    let scene = GameInstance.GetSceneSystem(game).GetScriptInterface();
    if !IsDefined(scene) || !scene.IsEntityInScene(player.GetEntityID()) || !scene.IsEntityInScene(this.m_actor) { return; }

    // An item may still be spawning after the cinematic holsters a weapon.
    // Respect both weapon slots and an existing right-arm item or pending spawn.
    let transaction = GameInstance.GetTransactionSystem(game);
    let armSlot = t"AttachmentSlots.RightArm";
    let rightWeapon = t"AttachmentSlots.WeaponRight";
    let leftWeapon = t"AttachmentSlots.WeaponLeft";
    if !IsDefined(transaction) || !transaction.IsSlotEmpty(player, armSlot) || transaction.IsSlotSpawningAnyItem(player, armSlot)
      || !transaction.IsSlotEmpty(player, rightWeapon) || transaction.IsSlotSpawningAnyItem(player, rightWeapon)
      || !transaction.IsSlotEmpty(player, leftWeapon) || transaction.IsSlotSpawningAnyItem(player, leftWeapon) { return; }

    let equipment = EquipmentSystem.GetData(player);
    if !IsDefined(equipment) || equipment.IsEquipPending() { return; }
    let arms = equipment.GetActiveItem(gamedataEquipmentArea.ArmsCW);
    if !ItemID.IsValid(arms) { arms = equipment.GetItemInEquipSlot(gamedataEquipmentArea.BaseFists, 0); }
    if !ItemID.IsValid(arms) { return; }
    let weapon = TweakDBInterface.GetWeaponItemRecord(ItemID.GetTDBID(arms));
    if !IsDefined(weapon) { return; }
    let holstered = weapon.HolsteredItem();
    if !IsDefined(holstered) { return; }
    let selected = equipment.GetItemInEquipSlot(gamedataEquipmentArea.RightArm, 0);
    let expected = holstered.GetID();
    if !ItemID.IsValid(selected) || NotEquals(ItemID.GetTDBID(selected), expected)
      || !transaction.HasItem(player, selected) { return; }

    // The loadout already has this item. Restore only its physical attachment
    // using the native arm slot, once per selected kiss.
    this.SetFact(n"phe_tower_kiss_arms_check", 0);
    if !transaction.AddItemToSlot(player, armSlot, selected) {
      PHELog.Info(game, "quest", "Tower kiss holstered-arm attachment was refused.");
      return;
    }
    this.m_kissArmsPending = selected;
    this.m_kissArmChecksRemaining = 3;
  }
  private func CheckKissArmsAttachment(player: ref<PlayerPuppet>) -> Void {
    if this.m_kissArmChecksRemaining <= 0 { return; }
    this.m_kissArmChecksRemaining = this.m_kissArmChecksRemaining - 1;
    if !IsDefined(player) || !player.IsAttached() { return; }
    let game = this.GetGameInstance();
    let transaction = GameInstance.GetTransactionSystem(game);
    let armSlot = t"AttachmentSlots.RightArm";
    if !IsDefined(transaction) { return; }
    if transaction.IsSlotSpawningItem(player, armSlot, this.m_kissArmsPending) {
      if this.m_kissArmChecksRemaining == 0 {
        PHELog.Info(game, "quest", "Tower kiss holstered-arm attachment was still pending after three checks.");
      }
      return;
    }
    let attached = transaction.GetItemInSlot(player, armSlot);
    let isAttached = IsDefined(attached) && Equals(attached.GetItemID(), this.m_kissArmsPending);
    this.m_kissArmChecksRemaining = 0;
    PHELog.Info(game, "quest", "Tower kiss observed the requested holstered arms in the native slot: " + ToString(isAttached) + ".");
  }
  public func Check(player: ref<PlayerPuppet>) -> Void {
    this.CheckKissArmsAttachment(player);
    if !this.m_armed { return; }
    let game = this.GetGameInstance();
    if this.Fact(n"phe_tower_stage_failed_count") != this.m_failedBefore {
      this.m_armed = false;
      this.m_retryBlocked = true;
      this.m_retryOrigin = this.m_playerOrigin;
      if IsDefined(player) { this.m_retryOrigin = player.GetWorldPosition(); }
      this.SetFact(n"phe_tower_stage_ready", 0);
      this.SetFact(n"phe_tower_kiss_arms_check", 0);
      this.ApproachHint();
      return;
    }
    if this.Fact(n"phe_tower_reunion_scene_done") > 0 || this.Fact(n"phe_tower_reunion_started") == 0 {
      this.m_armed = false;
      this.m_retryBlocked = false;
      this.SetFact(n"phe_tower_stage_ready", 0);
      this.SetFact(n"phe_tower_kiss_arms_check", 0);
      return;
    }
    let entered = this.Fact(n"phe_tower_scene_entered_count");
    if entered == this.m_entryBefore {
      let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
      if this.m_entryWaitSince <= 0.0 || now < this.m_entryWaitSince { this.m_entryWaitSince = now; }
      if !this.m_entryWaitNotified && now - this.m_entryWaitSince >= 10.0 {
        this.m_entryWaitNotified = true;
        PHEDeps.Notify(game, "Waiting for Panam to become free. Stay close while the reunion starts.");
        PHELog.Info(game, "quest", "Tower native entry is still pending; retained the single queued reunion without clearing its arrival or requesting another scene.");
      }
      return;
    }
    if entered != this.m_entryBefore + 1 { this.Abort("the scene entry changed"); return; }
    // Native INT suspends this owned scene. Do not inspect a foreign scene's
    // actor pose, cancel its AI, or publish permission while it is suspended.
    if this.Fact(n"phe_epilogue_active") == 0 {
      this.SetFact(n"phe_tower_stage_ready", 0);
      this.m_stableTicks = 0;
      this.m_closeInvalidSince = 0.0;
      this.m_kissStepStarted = 0.0;
      return;
    }
    // The native graph has already acknowledged this exact entry's approach.
    // Its later performance and release cannot retroactively fail the approach.
    if this.StageReceiptComplete() {
      if this.Fact(n"phe_tower_kiss_arms_check") > 0 { this.RestoreMissingKissArms(player); }
      return;
    }
    let actor = PHEPartner.NativeCampPanam(game);
    if !IsDefined(player) || !IsDefined(actor) || NotEquals(actor.GetEntityID(), this.m_actor)
      || !actor.IsAttached() || !player.IsAttached() || !PHEConfig.Get(game).towerArrival
      || player.IsDead() || actor.IsDead() || ScriptedPuppet.IsDefeated(actor)
      || player.IsInCombat() || NPCPuppet.IsInCombat(actor)
      || IsDefined(GetMountedVehicle(player)) || IsDefined(GetMountedVehicle(actor))
      || !PHETowerArrival.InCampArea(player, actor)
      || StrLen(PHEStandaloneCompanion.Get(game).NativeEndingReason()) > 0
      || StrLen(PHECompanion.Get(game).ExternalActivityReason()) > 0 {
      this.Abort("the exact resident or free camp context became unavailable"); return;
    }
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    if !IsDefined(scenes) || !scenes.IsEntityInScene(actor.GetEntityID()) { this.Abort("native acquisition was lost"); return; }
    if this.Fact(n"phe_tower_stage_abort") > 0 { return; }
    let playerPosition = player.GetWorldPosition();
    // V can meet her halfway. Only leaving the original approach area cancels
    // the bounded walk; the final distance and clearance are checked separately.
    if Vector4.Distance(playerPosition, this.m_playerOrigin) > 8.0 {
      this.Abort("V moved away during the approach"); return;
    }
    let gate = this.ArrivalGate();
    if !IsDefined(gate) { return; }
    let route = this.Fact(n"phe_tower_stage_route");
    // Only the acquired native graph requests a route. Older saves already
    // staging a walk still wait for that graph's normal move receipt.
    if route == 1 {
      let selectedRoute = 3;
      if Vector4.Distance(actor.GetWorldPosition(), playerPosition) <= 1.65
        && this.FacesPlayer(player, actor) && gate.ConversationSpaceIsClear(player, actor) {
        selectedRoute = 2;
        if Vector4.Distance(playerPosition, this.m_playerOrigin) <= 0.35
          && !gate.KissSpaceIsClear(player, actor) && gate.KissStepIsClear(player, actor) {
          this.m_kissStepOrigin = actor.GetWorldPosition();
          selectedRoute = 4;
          PHELog.Info(game, "quest", "Tower staging requests a short native step away from the obstructed kiss position.");
        }
      }
      this.SetFact(n"phe_tower_stage_route", selectedRoute);
      return;
    }
    let closeRoute = route == 2 || route == 4;
    let moveDone = this.Fact(n"phe_tower_stage_move_done") > 0;
    if !closeRoute && !moveDone { return; }
    if route == 4 && !this.m_kissStepFallback {
      let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
      if this.m_kissStepStarted <= 0.0 || now < this.m_kissStepStarted { this.m_kissStepStarted = now; }
      // The native graph cuts this move before releasing to conversation.
      // An early movement receipt alone cannot authorize the kiss position.
      let landed = moveDone && gate.KissSpaceIsClear(player, actor);
      if !landed {
        this.m_stableTicks = 0;
        this.SetFact(n"phe_tower_stage_ready", 0);
        if now - this.m_kissStepStarted < 4.0 && Vector4.Distance(playerPosition, this.m_playerOrigin) <= 0.35 { return; }
        let displacement = Vector4.Distance(actor.GetWorldPosition(), this.m_kissStepOrigin);
        PHELog.Info(game, "quest", "Tower short step ended without verified kiss placement. Native move receipt: "
          + ToString(moveDone) + "; resident moved " + FloatToStringPrec(displacement, 2) + " m.");
        this.m_kissStepFallback = true;
      }
    }
    let position = actor.GetWorldPosition();
    let orientation = Quaternion.ToEulerAngles(actor.GetWorldOrientation());
    if Vector4.Distance(position, playerPosition) > 2.0
      || AbsF(position.Z - playerPosition.Z) > 0.5
      || !gate.ConversationSpaceIsClear(player, actor)
      || closeRoute && !this.FacesPlayer(player, actor) {
      this.m_stableTicks = 0;
      if closeRoute {
        this.SetFact(n"phe_tower_stage_ready", 0);
        let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
        if this.m_closeInvalidSince <= 0.0 || now < this.m_closeInvalidSince { this.m_closeInvalidSince = now; }
        if now - this.m_closeInvalidSince >= 2.0 { this.Abort("Panam and V lost the close conversation position"); }
      }
      return;
    }
    this.m_closeInvalidSince = 0.0;
    if this.m_stableTicks == 0 || Vector4.Distance(position, this.m_position) > 0.05
      || AbsF(AngleNormalize180(orientation.Yaw - this.m_yaw)) > 2.0 {
      this.m_stableTicks = 1;
      this.m_position = position;
      this.m_yaw = orientation.Yaw;
      return;
    }
    this.m_stableTicks = this.m_stableTicks + 1;
    if this.m_stableTicks >= 2 {
      this.SetFact(n"phe_tower_stage_ready", 1);
      this.ReadyLog();
    }
  }
  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_stableTicks = 0;
    this.m_closeInvalidSince = 0.0;
    this.m_kissStepStarted = 0.0;
    this.m_kissStepFallback = false;
    this.m_entryWaitSince = 0.0;
    this.m_entryWaitNotified = false;
    this.m_kissArmChecksRemaining = 0;
    this.SetFact(n"phe_tower_kiss_arms_check", 0);
    // A saved positive readiness needs current native evidence again. The
    // completed graph receipt remains useful for an already performed scene.
    if this.m_armed && this.Fact(n"phe_tower_stage_completed_count") == this.m_completedBefore {
      this.SetFact(n"phe_tower_stage_ready", 0);
    }
  }
}
