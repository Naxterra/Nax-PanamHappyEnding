module PanamHappyEnding

// All switches of the mod in one place. With Mod Settings installed they appear under
// Settings > Mods > Panam Happy Ending; without it the defaults below apply.
// The Sun and Tower quest content is driven by quest phases in the archive and is not
// switched here. Every companion feature has its own switch.
public class PHEConfig {
  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion")
  @runtimeProperty("ModSettings.displayName", "Standalone companion")
  @runtimeProperty("ModSettings.description", "Let Panam travel with V using native follower AI when Night City Allies is absent. Send her home before disabling or uninstalling.")
  public let standaloneCompanion: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion")
  @runtimeProperty("ModSettings.displayName", "Preserve waiting position")
  @runtimeProperty("ModSettings.description", "Keep Panam where you asked her to wait when loading a save.")
  public let preserveCompanionPosition: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion")
  @runtimeProperty("ModSettings.displayName", "Join V in vehicles")
  @runtimeProperty("ModSettings.description", "Let the travelling Panam board an available passenger seat in V's stopped vehicle.")
  public let vehicleBoarding: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion")
  @runtimeProperty("ModSettings.displayName", "Yield to native Panam activities")
  @runtimeProperty("ModSettings.description", "Let the travelling Panam step out of view during native Panam visits and the Tower reunion, then return when the activity has released her.")
  public let nativeActorCoordination: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner conversations")
  @runtimeProperty("ModSettings.displayName", "Lip sync and gestures")
  @runtimeProperty("ModSettings.description", "Animate Panam while you talk together on foot, using her existing companion actor.")
  public let partnerPresentation: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner conversations")
  @runtimeProperty("ModSettings.displayName", "Roadside conversations")
  @runtimeProperty("ModSettings.description", "Let Panam suggest staying a little longer after you stop together in the Badlands. Requires the complete One More Minute voice and facial recordings.")
  public let roadsideMoments: Bool = false;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner conversations")
  @runtimeProperty("ModSettings.displayName", "Respect other Panam activities")
  @runtimeProperty("ModSettings.description", "Pause this mod's conversations and affection during supported dates and voicemail playback. Native phone calls always pause speech.")
  public let activityCompatibility: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Panam speaks in the field")
  @runtimeProperty("ModSettings.description", "Master switch for all of Panam's field lines while she travels with V.")
  public let companionVoice: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Greeting")
  @runtimeProperty("ModSettings.description", "She greets you once when she reaches you after joining.")
  public let greeting: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Combat callouts")
  @runtimeProperty("ModSettings.description", "Lines when a fight starts and when it ends.")
  public let combatCallouts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Injury callouts")
  @runtimeProperty("ModSettings.description", "Lines when you or she are badly hurt during a fight.")
  public let injuryCallouts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Kill reactions")
  @runtimeProperty("ModSettings.description", "A line when you take down a hostile enemy (at most every 30 seconds).")
  public let killReactions: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Stealth callouts")
  @runtimeProperty("ModSettings.description", "Lines when you sneak together and when the stealth is blown.")
  public let stealthCallouts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Companion voice")
  @runtimeProperty("ModSettings.displayName", "Subtitles")
  @runtimeProperty("ModSettings.description", "Show a subtitle for each of her field lines.")
  public let subtitles: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Quests")
  @runtimeProperty("ModSettings.displayName", "Tower camp arrival")
  @runtimeProperty("ModSettings.description", "Starts the Tower reunion scene when you reach the camp marker of 'No More Goodbyes'.")
  public let towerArrival: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Quests")
  @runtimeProperty("ModSettings.displayName", "Continue Panam's story after the Tower")
  @runtimeProperty("ModSettings.description", "Offers a separate follow-up after a completed Tower ending when you return to a saved checkpoint from the same playthrough. Original ending facts remain unchanged.")
  public let towerContinuation: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Quests")
  @runtimeProperty("ModSettings.displayName", "Mitch's supportive Tower call")
  @runtimeProperty("ModSettings.description", "When Panam is romanced, Mitch's credits call supports their reunion. Disable to retain his original call.")
  public let mitchHappyCall: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Quests")
  @runtimeProperty("ModSettings.displayName", "Shared epilogue")
  @runtimeProperty("ModSettings.description", "Runs 'The Open Road' after the Tower reunion: leaving Night City, rehab, the Aldecaldo welcome and the commitment with Panam.")
  public let epilogue: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Quests")
  @runtimeProperty("ModSettings.displayName", "Panam stays after the commitment")
  @runtimeProperty("ModSettings.description", "When the commitment scene ends, Panam joins V using the active companion provider.")
  public let rejoinAfterCommitment: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Partner talk")
  @runtimeProperty("ModSettings.description", "Once you are together (from the night in the Basilisk on), she talks with you on the road, in the morning and at night, after fights, when she worries about you, when you meet again and in quiet moments.")
  public let partnerTalk: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Texts when apart")
  @runtimeProperty("ModSettings.description", "While she has not been with you for a while, she texts you, at most once a game day.")
  public let partnerTexts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Evenings together")
  @runtimeProperty("ModSettings.description", "Some of her texts invite you to the Aldecaldo camp for the evening. Find her there and spend a moment with her.")
  public let partnerEvenings: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Jobs together")
  @runtimeProperty("ModSettings.description", "She reacts to gigs and NCPD jobs you finish together, waits for fixer calls, and sometimes suggests an evening at camp. Story reactions are limited to supported positive outcomes.")
  public let partnerJobs: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "No grabbing Panam")
  @runtimeProperty("ModSettings.description", "Removes the Grab and takedown prompts from Panam, also right after you send her home.")
  public let protectPanam: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Experimental kiss, hug and embrace")
  @runtimeProperty("ModSettings.description", "Legacy routines for the optional Night City Allies menu. This does not control the standalone paired scenes. Leave it off unless you use that older companion framework.")
  public let experimentalRomanceAnimations: Bool = false;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Her moods")
  @runtimeProperty("ModSettings.description", "Panam remembers how you treat her. Missed evenings and days without a word make her cold until you make up at the camp. Off, she is always calm.")
  public let moods: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Jealousy and anger")
  @runtimeProperty("ModSettings.description", "Panam is angry when you pay a joytoy, spend a night with another romance, or kill passers-by or police with her along. Story moments like Automatic Love do not count. Needs 'Her moods'.")
  public let jealousy: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Everyday talk")
  @runtimeProperty("ModSettings.description", "Her quiet lines follow the place (camp, Badlands, city), the rain and the hour. She teases you, swears in longer fights, says something when a ride starts and nudges you when you stand around.")
  public let everydayTalk: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Her gifts")
  @runtimeProperty("ModSettings.description", "Once a game day, after a while together, she hands you nomad food or a drink from her own supplies.")
  public let gifts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Supplies at home")
  @runtimeProperty("ModSettings.description", "After two game days together, a small nomad supply delivery can arrive when you open a native home stash, at most every three days. Pauses while Panam Gift is installed.")
  public let apartmentGifts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Concern when wanted")
  @runtimeProperty("ModSettings.description", "When you are apart and a new police pursuit reaches two stars, Panam texts in a quiet moment. Once a game day; pauses while Romance Voicemail is installed.")
  public let wantedTexts: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Nights together")
  @runtimeProperty("ModSettings.description", "When you sleep in a bed with Panam nearby, at the camp or at home, she talks with you when you wake up in the morning.")
  public let homeNights: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Evenings at home")
  @runtimeProperty("ModSettings.description", "Spend an evening together in V's H10 apartment, with a bedtime invitation and a morning after actual bed sleep. Existing Panam visits keep their own actor and scenes.")
  public let homeEvenings: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Raids together")
  @runtimeProperty("ModSettings.description", "Plan an evening raid on a real unfinished scanner activity. Shared participation and native completion are required before celebrating together.")
  public let sharedRaids: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Arrange a date")
  @runtimeProperty("ModSettings.description", "Book a supported installed Panam date from her conversation menu. Her travelling actor yields before the date starts and returns after native ownership ends.")
  public let sharedDates: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Dates together")
  @runtimeProperty("ModSettings.description", "Independent coast and bar outings with your travelling Panam. Choose a date from her menu; no date mod is required.")
  public let independentDates: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Private time together")
  @runtimeProperty("ModSettings.description", "Optional affectionate private moments at home or camp, with an invitation, a separate choice to stay, and a brief fade. Does not count as bed sleep.")
  public let privateMoments: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Quest arrival conversations")
  @runtimeProperty("ModSettings.description", "A brief recorded exchange when you and Panam arrive together at a supported job. Waits for free gameplay and never changes the job's facts.")
  public let questCommentary: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Her new lines")
  @runtimeProperty("ModSettings.description", "Lines from your own voice pack that the game never recorded: the vow and 'I love you' by the fire, married life, fights and jobs together, evenings and mornings. Off, she only uses her recorded lines.")
  public let packLines: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "She looks at you when she speaks")
  @runtimeProperty("ModSettings.description", "Panam turns her head and shoulders towards you while she says a line out of combat.")
  public let faceV: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Kiss and hug as scenes")
  @runtimeProperty("ModSettings.description", "Kiss, hug or greet Panam anywhere with the hotkeys from the Cyber Engine Tweaks bindings. They play as real scenes, the way the game plays them at the camp. The game only has these animations for male V.")
  public let sceneAffection: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Diagnostics")
  @runtimeProperty("ModSettings.displayName", "Automatic scene binding check")
  @runtimeProperty("ModSettings.description", "Automatically verify that affection scenes use the exact travelling Panam. Turning this off does not permit scenes with an unverified actor binding.")
  public let autoBindingCheck: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Partner")
  @runtimeProperty("ModSettings.displayName", "Standing hand-holding")
  @runtimeProperty("ModSettings.description", "Experimental standing interaction with an approach, a sustained hold and a release. Enable to try the revised camera and grip. Requires male V and the scene-affection switch.")
  public let handHolding: Bool = false;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Diagnostics")
  @runtimeProperty("ModSettings.displayName", "Verbose log")
  @runtimeProperty("ModSettings.description", "Also log why a line was not spoken. Useful for test sessions.")
  public let verboseLog: Bool = true;

  @runtimeProperty("ModSettings.mod", "Panam Happy Ending")
  @runtimeProperty("ModSettings.category", "Diagnostics")
  @runtimeProperty("ModSettings.displayName", "On-screen log")
  @runtimeProperty("ModSettings.description", "Show every log line on screen as a notification.")
  public let debugNotifications: Bool = false;

  public final static func Get(game: GameInstance) -> ref<PHEConfig> {
    let holder: ref<PHEConfigHolder> = GameInstance.GetScriptableSystemsContainer(game).Get(n"PanamHappyEnding.PHEConfigHolder") as PHEConfigHolder;
    if IsDefined(holder) {
      return holder.Config();
    }
    return new PHEConfig();
  }
}

public class PHEConfigHolder extends ScriptableSystem {
  private let m_config: ref<PHEConfig>;

  private func OnAttach() -> Void {
    this.Config();
  }

  private func OnDetach() -> Void {
    if IsDefined(this.m_config) {
      PHEDeps.UnregisterSettings(this.m_config);
      this.m_config = null;
    }
  }

  public func Config() -> ref<PHEConfig> {
    if !IsDefined(this.m_config) {
      this.m_config = new PHEConfig();
      PHEDeps.RegisterSettings(this.m_config);
    }
    return this.m_config;
  }
}
