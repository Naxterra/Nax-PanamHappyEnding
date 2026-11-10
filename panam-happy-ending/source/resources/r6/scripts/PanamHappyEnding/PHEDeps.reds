module PanamHappyEnding

@if(ModuleExists("Audioware"))
import Audioware.*

@if(ModuleExists("Codeware.Localization"))
import Codeware.Localization.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

// Every call into another mod goes through this class. Each dependency has a guarded variant
// and a fallback, so the module still compiles when Audioware, Night City Allies or Mod Settings
// is not installed. The companion voice then stays silent and says why in the log, while the
// Happy Ending quest helpers keep working and no other mod's scripts are affected.
public abstract class PHEDeps {
  // ---------------------------------------------------------------- Mod Settings

  @if(ModuleExists("ModSettingsModule"))
  public static func RegisterSettings(config: ref<PHEConfig>) -> Void {
    ModSettings.RegisterListenerToClass(config);
  }

  @if(!ModuleExists("ModSettingsModule"))
  public static func RegisterSettings(config: ref<PHEConfig>) -> Void {}

  @if(ModuleExists("ModSettingsModule"))
  public static func UnregisterSettings(config: ref<PHEConfig>) -> Void {
    ModSettings.UnregisterListenerToClass(config);
  }

  @if(!ModuleExists("ModSettingsModule"))
  public static func UnregisterSettings(config: ref<PHEConfig>) -> Void {}

  // ---------------------------------------------------------------- Audioware

  @if(ModuleExists("Audioware"))
  public static func HasAudioware() -> Bool = true;

  @if(!ModuleExists("Audioware"))
  public static func HasAudioware() -> Bool = false;

  // Queues an Audioware dynamic sound on the speaker's entity. The returned handle lets the
  // caller ask Audioware for the playback position, which is the proof that the line plays.
  @if(ModuleExists("Audioware"))
  public static func StartLine(speaker: ref<GameObject>, entry: CName) -> ref<Event> {
    let sound: ref<DynamicSoundEvent> = DynamicSoundEvent.Create(entry);
    speaker.QueueEvent(sound);
    return sound;
  }

  @if(!ModuleExists("Audioware"))
  public static func StartLine(speaker: ref<GameObject>, entry: CName) -> ref<Event> = null;

  // Playback position in seconds as reported by Audioware. It is -1 when Audioware has no playback
  // for this handle (never started or rejected) or did not answer within 30 ms.
  @if(ModuleExists("Audioware"))
  public static func Position(handle: ref<Event>) -> Float {
    let sound: ref<DynamicSoundEvent> = handle as DynamicSoundEvent;
    if !IsDefined(sound) {
      return -1.0;
    }
    return sound.Position();
  }

  @if(!ModuleExists("Audioware"))
  public static func Position(handle: ref<Event>) -> Float = -1.0;

  @if(ModuleExists("Audioware"))
  public static func StopLine(handle: ref<Event>) -> Void {
    let sound: ref<DynamicSoundEvent> = handle as DynamicSoundEvent;
    if IsDefined(sound) {
      sound.Stop();
    }
  }

  @if(!ModuleExists("Audioware"))
  public static func StopLine(handle: ref<Event>) -> Void {}

  // Length of a bank entry in seconds, or -1 when Audioware does not know the entry.
  @if(ModuleExists("Audioware"))
  public static func Duration(game: GameInstance, entry: CName) -> Float {
    return GameInstance.GetAudioSystemExt(game).Duration(entry);
  }

  @if(!ModuleExists("Audioware"))
  public static func Duration(game: GameInstance, entry: CName) -> Float = -1.0;

  // ---------------------------------------------------------------- Night City Allies

  @if(ModuleExists("NightCityAllies.Npc"))
  public static func HasNightCityAllies() -> Bool = true;

  @if(!ModuleExists("NightCityAllies.Npc"))
  public static func HasNightCityAllies() -> Bool = false;

  // Panam's entity while she is a Night City Allies squad companion. When she is not, the result
  // is null and state says why.
  @if(ModuleExists("NightCityAllies.Npc"))
  public static func FindPanam(out state: String) -> ref<ScriptedPuppet> {
    let npcs: ref<NpcManager> = NCA.NPC();
    if !IsDefined(npcs) {
      state = "Night City Allies is not ready";
      return null;
    }
    let handle: ref<NpcHandle> = npcs.FindHandle(t"Character.Panam");
    if !IsDefined(handle) {
      state = "not registered in Night City Allies";
      return null;
    }
    if !handle.IsSpawned() || !IsDefined(handle.GetEntity()) {
      state = "not spawned";
      return null;
    }
    if !handle.IsSquad() {
      state = "spawned but not in your squad";
      return null;
    }
    let entity: ref<ScriptedPuppet> = handle.GetEntity();
    if entity.IsDead() || ScriptedPuppet.IsDefeated(entity) {
      state = "down";
      return null;
    }
    state = "in your squad";
    return entity;
  }

  // True while Night City Allies has its Panam in the world, in the squad or not (for example
  // waiting at the camp). It does not see a Panam placed by quests or other mods.
  @if(ModuleExists("NightCityAllies.Npc"))
  public static func CompanionPanamSpawned() -> Bool {
    let npcs: ref<NpcManager> = NCA.NPC();
    if !IsDefined(npcs) {
      return false;
    }
    let handle: ref<NpcHandle> = npcs.FindHandle(t"Character.Panam");
    return IsDefined(handle) && handle.IsSpawned();
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  public static func CompanionPanamSpawned() -> Bool = false;

  // True while Panam is in V's Night City Allies squad and able to speak.
  public static func CompanionPanamInSquad() -> Bool {
    let state: String;
    return IsDefined(PHEDeps.FindPanam(state));
  }

  // Calls Panam as a Night City Allies companion, like a phone call: she arrives after the given
  // game minutes and joins the squad. Returns false when Night City Allies refuses.
  @if(ModuleExists("NightCityAllies.Npc"))
  public static func CallPanamCompanion(minutes: Int32) -> Bool {
    let npcs: ref<NpcManager> = NCA.NPC();
    if !IsDefined(npcs) {
      return false;
    }
    return IsDefined(npcs.Commute(t"Character.Panam", minutes));
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  public static func CallPanamCompanion(minutes: Int32) -> Bool = false;

  @if(!ModuleExists("NightCityAllies.Npc"))
  public static func FindPanam(out state: String) -> ref<ScriptedPuppet> {
    state = "Night City Allies is not installed";
    return null;
  }

  // ---------------------------------------------------------------- vanilla helpers

  // Every Panam within the given range of V, whichever system spawned her (Night City Allies, a
  // mod scene or a quest).
  public static func NearbyPanams(game: GameInstance, player: ref<PlayerPuppet>, range: Float) -> array<ref<ScriptedPuppet>> {
    let ids: array<EntityID>;
    let found: array<ref<ScriptedPuppet>>;
    if !IsDefined(player) || range < 0.0 {
      return found;
    }
    // Friendly squad members can be absent from the targeting system even
    // while standing in front of V. Resolve the live companion independently,
    // then retain the targeting search for quest and camp Panams.
    let state: String;
    let companion: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
    if IsDefined(companion) && Vector4.Distance(player.GetWorldPosition(), companion.GetWorldPosition()) <= range {
      ArrayPush(ids, companion.GetEntityID());
      ArrayPush(found, companion);
    }
    let query: TargetSearchQuery = TSQ_NPC();
    query.testedSet = TargetingSet.Complete;
    query.maxDistance = range;
    query.filterObjectByDistance = true;
    query.includeSecondaryTargets = false;
    query.ignoreInstigator = true;
    let parts: array<TS_TargetPartInfo>;
    GameInstance.GetTargetingSystem(game).GetTargetParts(player, query, parts);
    let i: Int32 = 0;
    while i < ArraySize(parts) {
      let component: ref<TargetingComponent> = TS_TargetPartInfo.GetComponent(parts[i]);
      let puppet: ref<ScriptedPuppet>;
      if IsDefined(component) {
        puppet = component.GetEntity() as ScriptedPuppet;
      }
      if IsDefined(puppet) && puppet.GetRecordID() == t"Character.Panam" && !ArrayContains(ids, puppet.GetEntityID()) {
        ArrayPush(ids, puppet.GetEntityID());
        ArrayPush(found, puppet);
      }
      i += 1;
    }
    return found;
  }

  // Lists every Panam near V with her position, for test sessions (FindPanam in the CET console).
  public static func DescribeNearbyPanams(game: GameInstance, player: ref<PlayerPuppet>, range: Float) -> String {
    let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, range);
    if ArraySize(found) == 0 {
      // NCA's companion is checked independently; quest NPCs still depend on
      // the targeting search and may be absent when far outside V's view.
      return "no live NCA companion or targeting result for Panam within " + FloatToStringPrec(range, 0) + " m of V (look towards a quest Panam to check her)";
    }
    let text: String = "";
    let i: Int32 = 0;
    while i < ArraySize(found) {
      let position: Vector4 = found[i].GetWorldPosition();
      text += (i > 0 ? "; " : "") + "Panam at " + FloatToStringPrec(position.X, 1) + ", " + FloatToStringPrec(position.Y, 1) + ", "
        + FloatToStringPrec(position.Z, 1) + " (" + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), position), 0) + " m from V)";
      i += 1;
    }
    return text;
  }

  // Switches off the grab and takedown prompts ("Grab", "Execute", "Knock out") on every Panam
  // near V. Once Night City Allies lets her go, the game treats her as a passer-by and offers
  // them, so the same key press that sent her home could grab her (seen in game on 2 November).
  // The layer names are the ones installed mods (StealthRunner) use for grab and takedowns.
  // With protect=false the prompts are switched back on, for when the setting is turned off.
  // Returns how many Panams were asked.
  public static func ProtectNearbyPanams(game: GameInstance, player: ref<PlayerPuppet>, protect: Bool) -> Int32 {
    let found: array<ref<ScriptedPuppet>> = PHEDeps.NearbyPanams(game, player, 20.0);
    let i: Int32 = 0;
    while i < ArraySize(found) {
      found[i].EnableInteraction(n"Grapple", !protect);
      found[i].EnableInteraction(n"TakedownLayer", !protect);
      found[i].EnableInteraction(n"MassiveTargetTakedownLayer", !protect);
      found[i].EnableInteraction(n"AerialTakedown", !protect);
      i += 1;
    }
    return ArraySize(found);
  }

  public static func Notify(game: GameInstance, text: String) -> Void {
    let message: SimpleScreenMessage;
    message.isShown = true;
    message.duration = 4.0;
    message.message = text;
    GameInstance.GetBlackboardSystem(game)
      .Get(GetAllBlackboardDefs().UI_Notifications)
      .SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(message), true);
  }
}
