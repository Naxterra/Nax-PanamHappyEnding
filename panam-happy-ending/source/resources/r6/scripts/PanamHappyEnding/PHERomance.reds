module PanamHappyEnding

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Npc.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Animation.*

@if(ModuleExists("NightCityAllies.Npc"))
import NightCityAllies.Modules.*

// Panam's own romance animations in Night City Allies' interaction menu.
//
// Night City Allies plays the same generic routines for every female companion. Its kiss is a
// "woman leans against a wall" clip, so without a wall it lands on her cheek, and its "hold hand"
// is So Mi's Phantom Liberty clip in which V holds Songbird by the neck. Night City Allies' own
// workspot already contains Panam's real clips, so while the switch is on this file changes Night
// City Allies' routines in memory (never its files):
// - "Kiss" (kiss_pm) plays her kiss from the camp wake-up (sq027_09) and ends after V's part.
// - "Hold hand" (talk_pm) becomes "Hold her close": V's arm around her from the camping night
//   (sq027_04a), played three times in a row (about 19 seconds) so it ends by itself.
// - "Hug" (phe_hug) is added: her goodbye hug from the camp (panam_default).
// The owner uses Night City Allies only for Panam, so changing the shared routines is acceptable;
// another female companion would get the same clips. The original clips and placements are kept
// and put back when the switch is turned off. A method wrap of Night City Allies' handle could not
// be compiled from this mod (three attempts on 2 November 2026), which is why the routines
// themselves are changed. The placements come from the scenes' own data. RomanceOffset in the CET
// console adjusts them in game.
public class PHERomance extends ScriptableSystem {
  private let m_applied: Bool;
  private let m_saved: Bool;
  private let m_performing: Bool;
  private let m_startedAt: Float;
  private let m_checked: Bool;
  private let m_lastAttempt: Float;

  // The original clips, as clip, duration and V's clip per animation, so this class does not
  // need Night City Allies' types in its fields.
  private let m_kissClips: array<String>;
  private let m_kissDurations: array<Float>;
  private let m_kissPartnerClips: array<String>;
  private let m_holdClips: array<String>;
  private let m_holdDurations: array<Float>;
  private let m_holdPartnerClips: array<String>;
  private let m_kissOffset: array<Float>;
  private let m_holdOffset: array<Float>;
  private let m_kissPlayback: Int32;
  private let m_holdPlayback: Int32;
  private let m_holdLabel: CName;

  public final static func Get(game: GameInstance) -> ref<PHERomance> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHERomance") as PHERomance;
  }

  public static func KissClip() -> String { return "synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_female_average"; }
  public static func HoldClip() -> String { return "synced__sq027_04a_camping__player_embrancing_panam__look_at_stairs__01__panam"; }
  public static func HugClip() -> String { return "synced__v_panam_final_goodbye_hug__01__panam"; }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }

  private func Log(text: String) -> Void {
    PHELog.Info(this.GetGameInstance(), "romance", text);
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    this.m_performing = false;
    this.m_lastAttempt = 0.0;
  }

  // ---------------------------------------------------------------- Night City Allies routines

  @if(ModuleExists("NightCityAllies.Npc"))
  private func Routine(tag: CName) -> ref<NCARoutine> {
    let animations: ref<NCAAnimationSystem> = NCA.Animation();
    if !IsDefined(animations) {
      return null;
    }
    return animations.GetRoutine(n"standing", tag);
  }

  // True while a routine plays the given clip as its first animation.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func Plays(routine: ref<NCARoutine>, clip: String) -> Bool {
    return IsDefined(routine) && ArraySize(routine.animations) > 0 && Equals(routine.animations[0].animation, clip);
  }

  // Keeps the routines in one of three states: her clips (switch on), Night City Allies' own
  // (switch off), or none at all while she refuses affection because she is cold, which hides
  // kiss, hug and hold from the menu. Checked every ten seconds, because Night City Allies may
  // register its routines again after a load.
  @if(ModuleExists("NightCityAllies.Npc"))
  public func Apply() -> Void {
    if this.m_lastAttempt > 0.0 && this.Now() - this.m_lastAttempt < 10.0 {
      return;
    }
    this.m_lastAttempt = this.Now();
    let kiss: ref<NCARoutine> = this.Routine(n"kiss_pm");
    let hold: ref<NCARoutine> = this.Routine(n"talk_pm");
    if !IsDefined(kiss) || !IsDefined(hold) {
      return;
    }
    let relationship: ref<PHERelationship> = PHERelationship.Get(this.GetGameInstance());
    let refuse: Bool = IsDefined(relationship) && relationship.RefusesAffection();
    let on: Bool = PHEConfig.Get(this.GetGameInstance()).experimentalRomanceAnimations;
    let hidden: Bool = ArraySize(kiss.animations) == 0 && ArraySize(hold.animations) == 0;
    let hers: Bool = this.Plays(kiss, PHERomance.KissClip()) && this.Plays(hold, PHERomance.HoldClip());
    if refuse {
      if !hidden {
        this.Save(kiss, hold);
        ArrayClear(kiss.animations);
        ArrayClear(hold.animations);
        this.EnsureHug(false);
        this.Log("she will not kiss, hug or hold V while she is cold, so the Night City Allies menu hides them.");
      }
      return;
    }
    if on && !hers {
      this.Save(kiss, hold);
      ArrayClear(kiss.animations);
      ArrayPush(kiss.animations, NCAAnimation(PHERomance.KissClip(), 6.0, "synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_man_player_1", "", ""));
      kiss.SetPartnerOffset(0.55, -0.005, 0.008, 172.2);
      kiss.playback = NCARoutinePlayback.Linear;
      ArrayClear(hold.animations);
      let i: Int32 = 0;
      while i < 3 {
        ArrayPush(hold.animations, NCAAnimation(PHERomance.HoldClip(), 6.367, "synced__sq027_04a_camping__player_embrancing_panam__look_at_stairs__01__player", "", ""));
        i += 1;
      }
      hold.SetPartnerOffset(-0.17, 0.46, 0.0, -10.0);
      hold.playback = NCARoutinePlayback.Linear;
      hold.label = n"Hold her close";
      this.EnsureHug(true);
      this.m_applied = true;
      this.Log("Panam's own kiss, hug and embrace are in the Night City Allies menu.");
    } else if !on && (this.m_applied || hidden) {
      this.Restore(kiss, hold);
      this.EnsureHug(false);
      this.m_applied = false;
      this.Log("the Night City Allies menu has its own kiss and hold hand again.");
    } else if on {
      this.m_applied = true;
    }
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  public func Apply() -> Void {}

  // The originals are saved before the first change. Routines that already play her clips or
  // were emptied (for example after a load in the same game session) are never saved as originals.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func Save(kiss: ref<NCARoutine>, hold: ref<NCARoutine>) -> Void {
    if this.Plays(kiss, PHERomance.KissClip()) || this.Plays(hold, PHERomance.HoldClip())
      || ArraySize(kiss.animations) == 0 || ArraySize(hold.animations) == 0 {
      return;
    }
    this.SaveClips(kiss, this.m_kissClips, this.m_kissDurations, this.m_kissPartnerClips);
    this.SaveClips(hold, this.m_holdClips, this.m_holdDurations, this.m_holdPartnerClips);
    this.m_kissOffset = [kiss.partnerOffsetForward, kiss.partnerOffsetRight, kiss.partnerOffsetUp, kiss.partnerOffsetYaw];
    this.m_holdOffset = [hold.partnerOffsetForward, hold.partnerOffsetRight, hold.partnerOffsetUp, hold.partnerOffsetYaw];
    this.m_kissPlayback = EnumInt(kiss.playback);
    this.m_holdPlayback = EnumInt(hold.playback);
    this.m_holdLabel = hold.label;
    this.m_saved = true;
  }

  // Without saved originals (the routines already held her clips or were empty when this system
  // started, for example after a load), Night City Allies' own definitions from its
  // SyncedStandingAnimationsModule are put back.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func Restore(kiss: ref<NCARoutine>, hold: ref<NCARoutine>) -> Void {
    if !this.m_saved {
      ArrayClear(kiss.animations);
      ArrayPush(kiss.animations, NCAAnimation("synced__lean_wall_female_kiss_player__01_female_average", 6.3, "synced__lean_wall_female_kiss_player__01_man_player", "", ""));
      kiss.SetPartnerOffset(0.75, 0.0, 0.0, 180.0);
      kiss.playback = NCARoutinePlayback.Linear;
      ArrayClear(hold.animations);
      ArrayPush(hold.animations, NCAAnimation("synced__player_stand_with_somi__talk__01_somi", 9.8, "synced__player_stand_with_somi__talk__01_player", "", ""));
      ArrayPush(hold.animations, NCAAnimation("synced__player_stand_with_somi__idle__01_somi", 5.0667, "synced__player_stand_with_somi__idle__01_player", "", ""));
      hold.SetPartnerOffset(0.32, 0.21, 0.0, 154.5);
      hold.playback = NCARoutinePlayback.InfiniteRandomized;
      hold.label = n"Hold hand";
      return;
    }
    this.RestoreClips(kiss, this.m_kissClips, this.m_kissDurations, this.m_kissPartnerClips);
    this.RestoreClips(hold, this.m_holdClips, this.m_holdDurations, this.m_holdPartnerClips);
    kiss.SetPartnerOffset(this.m_kissOffset[0], this.m_kissOffset[1], this.m_kissOffset[2], this.m_kissOffset[3]);
    hold.SetPartnerOffset(this.m_holdOffset[0], this.m_holdOffset[1], this.m_holdOffset[2], this.m_holdOffset[3]);
    kiss.playback = IntEnum<NCARoutinePlayback>(this.m_kissPlayback);
    hold.playback = IntEnum<NCARoutinePlayback>(this.m_holdPlayback);
    hold.label = this.m_holdLabel;
  }

  // Night City Allies' own routines have no animation groups (see its SyncedStandingAnimationsModule),
  // so clip, duration and V's clip are all there is to keep.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func SaveClips(routine: ref<NCARoutine>, out clips: array<String>, out durations: array<Float>, out partnerClips: array<String>) -> Void {
    ArrayClear(clips);
    ArrayClear(durations);
    ArrayClear(partnerClips);
    let i: Int32 = 0;
    while i < ArraySize(routine.animations) {
      ArrayPush(clips, routine.animations[i].animation);
      ArrayPush(durations, routine.animations[i].duration);
      ArrayPush(partnerClips, routine.animations[i].partnerAnimation);
      i += 1;
    }
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func RestoreClips(routine: ref<NCARoutine>, clips: array<String>, durations: array<Float>, partnerClips: array<String>) -> Void {
    ArrayClear(routine.animations);
    let i: Int32 = 0;
    while i < ArraySize(clips) {
      ArrayPush(routine.animations, NCAAnimation(clips[i], durations[i], partnerClips[i], "", ""));
      i += 1;
    }
  }

  // The hug is a routine of its own. Night City Allies cannot remove a routine, so switching off
  // empties its clips, which hides it from the menu.
  @if(ModuleExists("NightCityAllies.Npc"))
  private func EnsureHug(on: Bool) -> Void {
    let hug: ref<NCARoutine> = this.Routine(n"phe_hug");
    if !IsDefined(hug) {
      if !on {
        return;
      }
      NCA.R().Routine(n"standing", n"phe_hug", "base\\characters\\base_entities\\woman_base\\woman_base.rig")
        .Partner("base\\characters\\entities\\player\\player_man_skeleton.rig")
        .Label(n"Hug")
        .Icon("ChoiceCaptionParts.NCALoveIcon")
        .FreeCamera()
        .Playback("linear")
        .PartnerOffset(0.95, -0.08, 0.03, 194.0)
        .EntryEffect(n"player_effect", "blink_slow")
        .ExitEffect(n"love+")
        .Factor(n"min_love", "30")
        .Factor(n"love");
      hug = this.Routine(n"phe_hug");
    }
    if !IsDefined(hug) {
      return;
    }
    ArrayClear(hug.animations);
    if on {
      ArrayPush(hug.animations, NCAAnimation(PHERomance.HugClip(), 7.5, "synced__v_panam_final_goodbye_hug__01__player", "", ""));
    }
  }

  @if(ModuleExists("NightCityAllies.Npc"))
  private func PerformingWithV() -> Bool {
    let npcs: ref<NpcManager> = NCA.NPC();
    if !IsDefined(npcs) {
      return false;
    }
    let handle: ref<NpcHandle> = npcs.FindHandle(t"Character.Panam");
    return IsDefined(handle) && handle.IsPerformingWithPlayer();
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  private func PerformingWithV() -> Bool = false;

  // Moves V's placement in one of her routines ("kiss", "hug" or "hold"), for tuning in game. It
  // applies from the next time the routine starts, until the game is restarted.
  @if(ModuleExists("NightCityAllies.Npc"))
  public func SetOffset(name: String, forward: Float, right: Float, up: Float, yaw: Float) -> String {
    let tag: CName = n"";
    if Equals(name, "kiss") {
      tag = n"kiss_pm";
    } else if Equals(name, "hold") {
      tag = n"talk_pm";
    } else if Equals(name, "hug") {
      tag = n"phe_hug";
    }
    let routine: ref<NCARoutine> = IsNameValid(tag) ? this.Routine(tag) : null;
    if !IsDefined(routine) {
      return "no routine " + name + " (use kiss, hug or hold, with the switch on)";
    }
    routine.SetPartnerOffset(forward, right, up, yaw);
    let text: String = name + " now places V " + FloatToStringPrec(forward, 3) + " m forward, " + FloatToStringPrec(right, 3) + " m right, "
      + FloatToStringPrec(up, 3) + " m up, turned " + FloatToStringPrec(yaw, 1) + " degrees";
    this.Log(text + ".");
    return text;
  }

  @if(!ModuleExists("NightCityAllies.Npc"))
  public func SetOffset(name: String, forward: Float, right: Float, up: Float, yaw: Float) -> String = "Night City Allies is not installed";

  // ---------------------------------------------------------------- what happens while it plays

  // Called every second by the companion tick. Keeps the routines in place and logs every shared
  // animation with Panam: its start, where V and she stand after two seconds, and its end.
  public func Tick(player: ref<PlayerPuppet>) -> Void {
    if !IsDefined(player) {
      return;
    }
    this.Apply();
    let game: GameInstance = this.GetGameInstance();
    let performing: Bool = this.PerformingWithV();
    if performing && !this.m_performing {
      this.m_startedAt = this.Now();
      this.m_checked = false;
      this.Log("V and Panam started a shared animation from the Night City Allies menu.");
    }
    if !performing && this.m_performing {
      this.Log("the shared animation ended after " + FloatToStringPrec(this.Now() - this.m_startedAt, 1) + " s.");
    }
    this.m_performing = performing;
    if performing && !this.m_checked && this.Now() - this.m_startedAt >= 2.0 {
      this.m_checked = true;
      let state: String;
      let panam: ref<ScriptedPuppet> = PHEDeps.FindPanam(state);
      let workspots: ref<WorkspotGameSystem> = GameInstance.GetWorkspotSystem(game);
      let text: String = "after 2 s: V " + (workspots.IsActorInWorkspot(player) ? "in" : "not in") + " the animation";
      if IsDefined(panam) {
        text += ", Panam " + (workspots.IsActorInWorkspot(panam) ? "in" : "not in") + " the animation, "
          + FloatToStringPrec(Vector4.Distance(player.GetWorldPosition(), panam.GetWorldPosition()), 2) + " m apart";
      }
      this.Log(text + ".");
    }
  }

  public func Status() -> String {
    return "romance animations " + (PHEConfig.Get(this.GetGameInstance()).experimentalRomanceAnimations ? "on" : "off")
      + ", her clips " + (this.m_applied ? "in place" : "not in place (Night City Allies not ready, or switched off)")
      + ", shared animation " + (this.m_performing ? "running for " + FloatToStringPrec(this.Now() - this.m_startedAt, 1) + " s" : "none");
  }
}

public static exec func PHERomanceStatus(game: GameInstance) -> Void {
  PHELog.Info(game, "status", PHERomance.Get(game).Status());
}
