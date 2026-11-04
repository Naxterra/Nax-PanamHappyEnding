module PanamHappyEnding

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

// A kiss, a hug or the greeting kiss with Panam anywhere, played as a real scene.
//
// Night City Allies plays romance clips as workspots on V's body, which leaves V's camera and
// framing wrong. The game's own scenes drive V properly (cinematic first-person tier, camera
// blending, V anchored to Panam's entity), which is why the installed Panam mods' scene kisses look
// right. So this file starts the mod's own scene panam_happy_ending\scenes\phe_affection.scene
// through the quest phase phe_affection.questphase, which plays around V wherever he is.
//
// A scene cannot take over Night City Allies' Panam, so the companion is swapped for the scene's
// Panam and back:
// 1. Checks: she is in V's squad and near, nothing else is going on, no scene is running.
// 2. The request fact starts the scene, which fades out and spawns its own Panam
//    ("phe_affection_panam"). A quarter second later, behind the fade, Night City Allies' Panam is
//    despawned (her handle and squad place stay).
// 3. The scene spawns its Panam at V and the game does not let a script move her (seen in game on
//    4 November 2026), so V is moved instead: behind the fade he stands in front of her, facing
//    her, at the distance the clip needs, and she wears the companion's outfit. Once V is there,
//    phe_affection_go lets the moment play.
// 4. As soon as the scene stops running, Night City Allies' Panam is spawned again where the
//    scene's Panam stood.
// Timeouts end the scene and bring her back if anything goes wrong. Every step is logged, including
// whether the scene owns its Panam, how many Panams are near, and the camera's distance to her head
// during the moment, which shows in numbers whether V and Panam share the screen.
public class PHEAffectionCallback extends DelayCallback {
  public let system: wref<PHEAffection>;
  public let generation: Int32;

  public func Call() -> Void {
    if IsDefined(this.system) {
      this.system.Step(this.generation);
    }
  }
}

public class PHEAffection extends ScriptableSystem {
  private let m_generation: Int32;
  private let m_phase: Int32;
  private let m_kind: Int32;
  private let m_startedAt: Float;
  private let m_phaseAt: Float;
  private let m_doneBefore: Int32;
  private let m_appearance: CName;
  private let m_homePosition: Vector4;
  private let m_homeOrientation: Quaternion;
  private let m_scenePanam: wref<ScriptedPuppet>;
  private let m_lastPosition: Vector4;
  private let m_lastOrientation: Quaternion;
  private let m_lastFramingLog: Float;
  private let m_closestCamera: Float;
  private let m_otherPanams: array<EntityID>;
  private let m_restoreCheck: Bool;
  private let m_returnCheckAt: Float;
  private let m_companionTaken: Bool;
  private let m_target: Vector4;
  private let m_facing: EulerAngles;
  private let m_placeTries: Int32;
  private let m_vStart: Vector4;
  private let m_vStartFacing: EulerAngles;

  public final static func Get(game: GameInstance) -> ref<PHEAffection> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEAffection") as PHEAffection;
  }

  // Phases of one moment.
  public static func Idle() -> Int32 { return 0; }
  public static func WaitingForScene() -> Int32 { return 1; }
  public static func Playing() -> Int32 { return 2; }
  public static func PlacingV() -> Int32 { return 3; }

  public static func KindName(kind: Int32) -> String {
    switch kind {
      case 1: return "kiss";
      case 2: return "hug";
      case 3: return "greeting";
      default: return "nothing";
    }
  }

  // How far in front of V the scene's Panam stands, so V's clip barely has to move him.
  public static func Distance(kind: Int32) -> Float {
    switch kind {
      case 2: return 0.95;
      case 3: return 1.84;
      default: return 0.55;
    }
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Fact(name: CName) -> Int32 {
    return GameInstance.GetQuestsSystem(this.GetGameInstance()).GetFact(name);
  }

  private func SetFactValue(name: CName, value: Int32) -> Void {
    GameInstance.GetQuestsSystem(this.GetGameInstance()).SetFact(name, value);
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "affection", text);
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    // A save made during a moment must not keep the scene waiting or the companion missing.
    this.m_generation += 1;
    this.m_phase = PHEAffection.Idle();
    if this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 {
      this.SetFactValue(n"phe_affection_abort", 1);
      this.SetFactValue(n"phe_affection_request", 0);
      this.SetFactValue(n"phe_affection_go", 0);
      // The companion was despawned when the save was made. Tick puts her back once V exists.
      this.m_restoreCheck = true;
    }
  }

  // Called every second by the companion tick: after a load during a moment, the companion is put
  // back next to V if Night City Allies still has her despawned, and a return is confirmed.
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) {
      return;
    }
    if this.m_restoreCheck {
      this.m_restoreCheck = false;
      let back: Vector4 = player.GetWorldPosition() - player.GetWorldForward() * 1.5;
      this.m_lastPosition = back;
      this.m_lastOrientation = player.GetWorldOrientation();
      if !this.CompanionSpawned() {
        this.Log("the save was made during a moment, so Panam is put back next to V.");
        this.ReturnCompanion();
      }
    }
    if this.m_returnCheckAt > 0.0 && this.Now() >= this.m_returnCheckAt {
      this.m_returnCheckAt = 0.0;
      if this.CompanionSpawned() {
        this.Log("Panam is back as your companion.");
      } else {
        PHELog.Warn(this.GetGameInstance(), "affection", "Night City Allies did not spawn Panam again within 3 s. Call her with the phone if she stays away.");
      }
    }
  }

  // ---------------------------------------------------------------- Night City Allies

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Handle() -> ref<NpcHandle> {
    let npcs: ref<NpcManager> = NCA.NPC();
    return IsDefined(npcs) ? npcs.FindHandle(t"Character.Panam") : null;
  }

  // Remembers where the companion stands and what she wears. She is removed later, behind the fade.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) || !handle.IsSquad() {
      return false;
    }
    this.m_appearance = panam.GetCurrentAppearanceName();
    this.m_homePosition = panam.GetWorldPosition();
    this.m_homeOrientation = panam.GetWorldOrientation();
    this.m_lastPosition = this.m_homePosition;
    this.m_lastOrientation = this.m_homeOrientation;
    this.m_companionTaken = false;
    return true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func TakeCompanion(panam: ref<ScriptedPuppet>) -> Bool = false;

  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReleaseCompanion() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    if IsDefined(handle) && handle.IsSpawned() {
      handle.Despawn(true);
    }
    this.m_companionTaken = true;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReleaseCompanion() -> Void {}

  // Puts the companion back where the scene's Panam stood last.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func ReturnCompanion() -> Void {
    let handle: ref<NpcHandle> = this.Handle();
    if !IsDefined(handle) {
      PHELog.Warn(this.GetGameInstance(), "affection", "Night City Allies has no Panam handle any more, so she cannot be put back.");
      return;
    }
    handle.SpawnAt(this.m_lastPosition, this.m_lastOrientation);
    // Success is only logged once Tick sees her spawned.
    this.m_returnCheckAt = this.Now() + 3.0;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func ReturnCompanion() -> Void {}

  @if(ModuleExists("NightCityAllies.Npc"))
  private func CompanionSpawned() -> Bool {
    let handle: ref<NpcHandle> = this.Handle();
    return !IsDefined(handle) || handle.IsSpawned();
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func CompanionSpawned() -> Bool = true;

  // ---------------------------------------------------------------- start

  // Starts a moment: 1 kiss, 2 hug, 3 greeting. Returns why it did not start, or "".
  public func Request(kind: Int32) -> String {
    let game: GameInstance = this.GetGameInstance();
    let reason: String = this.Refusal(kind);
    if StrLen(reason) > 0 {
      this.Log(PHEAffection.KindName(kind) + " not started: " + reason + ".");
      return reason;
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    let near: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 30.0);
    // A field of a call result reads garbage in Redscript, so positions are stored first.
    let vPosition: Vector4 = player.GetWorldPosition();
    let pPosition: Vector4 = panam.GetWorldPosition();
    this.Log("request " + PHEAffection.KindName(kind) + ": Panam " + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()), 2)
      + " m from V, height V " + FloatToStringPrec(vPosition.Z, 2) + " Panam " + FloatToStringPrec(pPosition.Z, 2)
      + ", " + IntToString(ArraySize(near)) + " Panam(s) within 30 m.");
    if !this.TakeCompanion(panam) {
      this.Log(PHEAffection.KindName(kind) + " not started: Night City Allies did not let her go.");
      return "Night City Allies did not let her go";
    }
    this.m_kind = kind;
    this.m_generation += 1;
    this.m_phase = PHEAffection.WaitingForScene();
    this.m_startedAt = this.Now();
    this.m_phaseAt = this.Now();
    this.m_doneBefore = this.Fact(n"phe_affection_done");
    this.m_closestCamera = 99.0;
    this.m_scenePanam = null;
    this.m_placeTries = 0;
    // Every Panam already near V belongs to someone else (the camp, another mod's scene), so only a
    // Panam that appears after this moment started and is owned by a scene can be the scene's own.
    ArrayClear(this.m_otherPanams);
    let others: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 60.0);
    let o: Int32 = 0;
    while o < ArraySize(others) {
      ArrayPush(this.m_otherPanams, others[o].GetEntityID());
      o += 1;
    }
    this.SetFactValue(n"phe_affection_go", 0);
    this.SetFactValue(n"phe_affection_abort", 0);
    this.SetFactValue(n"phe_affection_request", kind);
    this.Schedule(0.1);
    return "";
  }

  private func Refusal(kind: Int32) -> String {
    let game: GameInstance = this.GetGameInstance();
    if kind < 1 || kind > 3 {
      return "unknown moment";
    }
    if !PHEConfig.Get(game).sceneAffection {
      return "the switch is off";
    }
    if !PHEPartner.IsPartner(game) {
      return "V and Panam are not together yet";
    }
    if this.m_phase != PHEAffection.Idle() || this.Fact(n"phe_affection_running") > 0 || this.Fact(n"phe_affection_request") > 0 {
      return "a moment is already running";
    }
    let relationship: ref<PHERelationship> = PHERelationship.Get(game);
    if IsDefined(relationship) && relationship.RefusesAffection() {
      return "she is cold right now";
    }
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    let state: String;
    let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if !IsDefined(player) || !IsDefined(panam) {
      return "Panam is " + state;
    }
    if Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()) > 5.0 {
      return "she is more than 5 m away";
    }
    // The scene spawns its Panam at V and V is moved to her, so this only keeps out a companion on
    // another floor or far down a slope.
    // A field of a call result reads garbage in Redscript (seen in game), so positions are stored first.
    let vPosition: Vector4 = player.GetWorldPosition();
    let pPosition: Vector4 = panam.GetWorldPosition();
    let height: Float = AbsF(vPosition.Z - pPosition.Z);
    if height > 1.5 {
      return "she is " + FloatToStringPrec(height, 2) + " m above or below V";
    }
    let companion: ref<PHECompanion> = PHECompanion.Get(game);
    if IsDefined(companion) && StrLen(companion.QuietReason(player)) > 0 {
      return companion.QuietReason(player);
    }
    if VehicleComponent.IsMountedToVehicle(game, player) {
      return "V is in a vehicle";
    }
    let psm: ref<IBlackboard> = player.GetPlayerStateMachineBlackboard();
    if IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) == EnumInt(gamePSMCombat.InCombat) {
      return "V is in a fight";
    }
    if GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(player) {
      return "V is in another animation";
    }
    // The scene's Panam spawns at V, so V will stand about this far in front of where he stands now.
    let ahead: Vector4 = player.GetWorldForward();
    ahead.Z = 0.0;
    ahead = Vector4.Normalize(ahead);
    if !this.SpotIsFree(player, vPosition, vPosition + ahead * PHEAffection.Distance(kind)) {
      return "there is no free floor " + FloatToStringPrec(PHEAffection.Distance(kind), 2) + " m in front of V (a wall, an edge or an object)";
    }
    return "";
  }

  // True when the spot is on the walkable navmesh and no wall stands between V and it, so moving
  // V there can never put him inside geometry or over an edge.
  private func SpotIsFree(player: ref<PlayerPuppet>, from: Vector4, spot: Vector4) -> Bool {
    let navigation: ref<AINavigationSystem> = GameInstance.GetAINavigationSystem(this.GetGameInstance());
    if !IsDefined(navigation) || !navigation.IsPointOnNavmesh(player, spot, 0.3) {
      return false;
    }
    let wall: ref<NavigationFindWallResult> = navigation.FindWallInLineForCharacter(from, spot, 0.3, player);
    return !IsDefined(wall) || !wall.isHit;
  }

  // ---------------------------------------------------------------- the moment

  private func Schedule(delay: Float) -> Void {
    let callback: ref<PHEAffectionCallback> = new PHEAffectionCallback();
    callback.system = this;
    callback.generation = this.m_generation;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(callback, delay, false);
  }

  public func Step(generation: Int32) -> Void {
    if generation != this.m_generation || this.m_phase == PHEAffection.Idle() {
      return;
    }
    let game: GameInstance = this.GetGameInstance();
    let player: ref<PlayerPuppet> = GetPlayer(game) as PlayerPuppet;
    if !IsDefined(player) {
      return;
    }
    let now: Float = this.Now();
    if this.m_phase == PHEAffection.WaitingForScene() {
      if !this.m_companionTaken {
        if now - this.m_startedAt >= 0.25 {
          this.ReleaseCompanion();
        }
        this.Schedule(0.1);
        return;
      }
      let panam: ref<ScriptedPuppet> = this.FindScenePanam(player);
      if IsDefined(panam) {
        this.m_scenePanam = panam;
        this.Aim(panam);
        this.m_placeTries = 0;
        this.m_vStart = player.GetWorldPosition();
        let startRotation: Quaternion = player.GetWorldOrientation();
        this.m_vStartFacing = Quaternion.ToEulerAngles(startRotation);
        if !this.SpotIsFree(player, this.m_vStart, this.m_target) {
          this.Fail("there is no free floor in front of the scene's Panam");
          return;
        }
        this.MoveV(player);
        this.m_phase = PHEAffection.PlacingV();
        this.m_phaseAt = now;
        let at: Vector4 = panam.GetWorldPosition();
        let vAt: Vector4 = player.GetWorldPosition();
        this.Log("the scene owns its Panam after " + FloatToStringPrec(now - this.m_startedAt, 1) + " s, V "
          + (this.InScene(player) ? "is" : "is not") + " in the scene. She stands " + FloatToStringPrec(Vector4.Distance(at, vAt), 2)
          + " m from V; V is moved in front of her.");
      } else if now - this.m_startedAt > 5.0 {
        this.Fail("the scene did not spawn its Panam within 5 s");
        return;
      }
    } else if this.m_phase == PHEAffection.PlacingV() {
      if this.Fact(n"phe_affection_running") == 0 {
        this.Fail("the scene stopped while V was moved into place");
        return;
      }
      // Each move gets 0.3 s to take effect before V's position is judged. V counts as in place
      // within 0.25 m of the spot. Up to three moves, then the moment plays anyway, so it can never
      // hang here.
      if now - this.m_phaseAt < 0.3 {
        this.Schedule(0.1);
        return;
      }
      let vAt: Vector4 = player.GetWorldPosition();
      let off: Float = Vector4.Distance(vAt, this.m_target);
      if off <= 0.25 || this.m_placeTries >= 3 {
        if off > 0.25 {
          PHELog.Warn(this.GetGameInstance(), "affection", "V is still " + FloatToStringPrec(off, 2) + " m from his spot after three moves. The moment plays anyway.");
        }
        let panam: ref<ScriptedPuppet> = this.m_scenePanam;
        if IsDefined(panam) && IsNameValid(this.m_appearance) && NotEquals(panam.GetCurrentAppearanceName(), this.m_appearance) {
          panam.ScheduleAppearanceChange(this.m_appearance);
        }
        this.m_phase = PHEAffection.Playing();
        this.m_phaseAt = now;
        this.SetFactValue(n"phe_affection_go", 1);
        this.Log("V stands " + FloatToStringPrec(off, 2) + " m from his spot in front of her. The " + PHEAffection.KindName(this.m_kind) + " plays now.");
      } else {
        this.m_phaseAt = now;
        this.MoveV(player);
      }
    } else {
      // The scene's Panam vanishes with the scene, so the companion returns as soon as it stops.
      let done: Bool = this.Fact(n"phe_affection_done") != this.m_doneBefore || this.Fact(n"phe_affection_running") == 0 && now - this.m_phaseAt > 0.5;
      let panam: ref<ScriptedPuppet> = this.m_scenePanam;
      if IsDefined(panam) {
        this.m_lastPosition = panam.GetWorldPosition();
        this.m_lastOrientation = panam.GetWorldOrientation();
        this.LogFraming(player, panam, now);
      }
      if done {
        this.Finish();
        return;
      }
      if now - this.m_phaseAt > 25.0 {
        this.Fail("the scene still ran after 25 s");
        return;
      }
    }
    this.Schedule(0.1);
  }

  private func InScene(entity: ref<GameObject>) -> Bool {
    return GameInstance.GetSceneSystem(this.GetGameInstance()).GetScriptInterface().IsEntityInScene(entity.GetEntityID());
  }

  // The Panam the scene spawned: a Panam near V that did not exist when the moment started and that
  // a scene owns.
  private func FindScenePanam(player: ref<PlayerPuppet>) -> ref<ScriptedPuppet> {
    let near: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(this.GetGameInstance(), player, 40.0);
    let i: Int32 = 0;
    while i < ArraySize(near) {
      if !near[i].IsDead() && !ArrayContains(this.m_otherPanams, near[i].GetEntityID()) && this.InScene(near[i]) {
        return near[i];
      }
      i += 1;
    }
    return null;
  }

  // The spot in front of her where V's clip starts, facing her. The clip's own offset then needs
  // almost no blend.
  private func Aim(panam: ref<ScriptedPuppet>) -> Void {
    let forward: Vector4 = panam.GetWorldForward();
    forward.Z = 0.0;
    forward = Vector4.Normalize(forward);
    let at: Vector4 = panam.GetWorldPosition();
    this.m_target = at + forward * PHEAffection.Distance(this.m_kind);
    this.m_facing = Vector4.ToRotation(-forward);
    this.m_lastPosition = at;
    this.m_lastOrientation = panam.GetWorldOrientation();
  }

  private func MoveV(player: ref<PlayerPuppet>) -> Void {
    this.m_placeTries += 1;
    GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(player, this.m_target, this.m_facing);
  }

  // Twice a second: how far the camera is from her head and how far off the view's centre she is.
  private func LogFraming(player: ref<PlayerPuppet>, panam: ref<ScriptedPuppet>, now: Float) -> Void {
    let cameras: ref<CameraSystem> = GameInstance.GetCameraSystem(this.GetGameInstance());
    let transform: Transform;
    if !cameras.GetActiveCameraWorldTransform(transform) {
      return;
    }
    let head: Vector4 = panam.GetWorldPosition();
    head.Z += 1.62;
    let camera: Vector4 = Transform.GetPosition(transform);
    let toHead: Vector4 = head - camera;
    let distance: Float = Vector4.Length(toHead);
    let angle: Float = Vector4.GetAngleBetween(cameras.GetActiveCameraForward(), toHead);
    this.m_closestCamera = MinF(this.m_closestCamera, distance);
    if now - this.m_lastFramingLog >= 0.5 {
      this.m_lastFramingLog = now;
      PHELog.Trace(this.GetGameInstance(), "affection", "framing at " + FloatToStringPrec(now - this.m_phaseAt, 1) + " s: camera "
        + FloatToStringPrec(distance, 2) + " m from her head, " + FloatToStringPrec(angle, 0) + " degrees off the view's centre.");
    }
  }

  private func Finish() -> Void {
    this.m_phase = PHEAffection.Idle();
    this.m_generation += 1;
    this.Log("the " + PHEAffection.KindName(this.m_kind) + " ended after " + FloatToStringPrec(this.Now() - this.m_phaseAt, 1)
      + " s. The camera came within " + FloatToStringPrec(this.m_closestCamera, 2) + " m of her head.");
    this.ReturnCompanion();
    let partner: ref<PHEPartner> = PHEPartner.Get(this.GetGameInstance());
    if IsDefined(partner) && this.m_kind != 3 {
      partner.AfterAffection();
    }
  }

  private func Fail(reason: String) -> Void {
    PHELog.Warn(this.GetGameInstance(), "affection", "the " + PHEAffection.KindName(this.m_kind) + " was stopped: " + reason + ".");
    this.SetFactValue(n"phe_affection_abort", 1);
    // The quest phase resets these when it ends the scene. Reset here as well, so a missing or
    // stuck phase can never lock the moments for the rest of the save.
    this.SetFactValue(n"phe_affection_request", 0);
    this.SetFactValue(n"phe_affection_go", 0);
    // A V moved for a moment that did not play goes back to where he stood.
    let player: ref<PlayerPuppet> = GetPlayer(this.GetGameInstance()) as PlayerPuppet;
    if this.m_placeTries > 0 && IsDefined(player) {
      GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(player, this.m_vStart, this.m_vStartFacing);
    }
    this.m_placeTries = 0;
    this.m_phase = PHEAffection.Idle();
    this.m_generation += 1;
    if this.m_companionTaken {
      this.ReturnCompanion();
    }
  }

  public func Status() -> String {
    return "scene moments " + (PHEConfig.Get(this.GetGameInstance()).sceneAffection ? "on" : "off")
      + ", now " + (this.m_phase == PHEAffection.Idle() ? "idle" : PHEAffection.KindName(this.m_kind) + (this.m_phase == PHEAffection.WaitingForScene() ? " waiting for the scene" : (this.m_phase == PHEAffection.PlacingV() ? " moving V into place" : " running")))
      + ", facts request " + IntToString(this.Fact(n"phe_affection_request")) + " running " + IntToString(this.Fact(n"phe_affection_running"))
      + " go " + IntToString(this.Fact(n"phe_affection_go")) + " done " + IntToString(this.Fact(n"phe_affection_done"));
  }

  // Ends a stuck moment from the console and brings the companion back.
  public func DebugAbort() -> Void {
    this.SetFactValue(n"phe_affection_abort", 1);
    if this.m_phase != PHEAffection.Idle() {
      this.Fail("stopped from the console");
    }
  }
}
