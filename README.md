# Nax-PanamHappyEnding

A private Cyberpunk 2077 mod by Naxterra for male V and Panam Palmer. It adds a Tower route leading into a shared epilogue ("The Open Road"), a commitment conversation and a persistent married state. The Star and Sun endings stay vanilla. Panam's partner systems add recorded field dialogue, conversations, moods and shared evenings.

This is an alpha. Standalone game tests cover all four affection handoffs, wait/follow, gaze menu input, clear-ground arrival, saved actor identity and stopped-car passenger boarding/exit. Opening and Ghost Town checkpoint checks confirmed that companion features stayed gated. A camp evening, a simulated sleep receipt retained through reload, its morning conversation and the full 22-line commitment controller also completed with standalone control. Epilogue waiting periods were shortened for testing. Real bed completion with the new provider, road driving/combat, normal player car-camera transitions, gigs, a complete Tower playthrough and a fresh whole campaign remain unverified. Clothing fit and complete apartment coordination remain open.

## Requirements

The mod needs Cyberpunk 2077 2.x with RED4ext, Redscript, Cyber Engine Tweaks, ArchiveXL, TweakXL, Codeware and Audioware. Night City Allies is optional: when absent, the mod uses its own persistent Panam and native follower AI. Mod Settings is optional and shows the mod's switches. The build needs PowerShell 7, Python 3, the .NET SDK and the WolvenKit CLI.

## Companion controls

After the Basilisk romance, standalone Panam joins V when V is on foot, gameplay is free and nearby ground is clear. Look directly at her within 3.5 m to see Follow me, Wait here, Go home and affection choices. Scroll to select and use the normal interaction button. Existing quest, vehicle and loot prompts take priority. The CET overlay also has a Panam window for calling her or sending her home; optional hotkeys are in CET Bindings.

Only the mod's own tagged actor can be borrowed by its scenes. Camp and apartment Panams retain their own activity. Companion movement yields to detected native scenes and supported dates; complete apartment actor coordination remains open. Switches are in Settings > Mods > Panam Happy Ending. Standing hand-holding defaults off for new settings; existing preferences are preserved. Automatic scene binding checks and vehicle boarding have separate switches.

Run `GetMod("PanamHappyEnding").Status()` in CET for companion, scene and activity diagnostics. Automatic binding checks are capped at three attempts, with increasing delays. `GetMod("PanamHappyEnding").VerifyAffection()` requests a manual check when gameplay is free, without replaying a refused affection moment. An unknown outside date keeps its reservation; its timeout abandons only this mod's booking, and the overlay exposes explicit recovery when native gameplay allows it.

Evenings, morning appointments and the epilogue commitment use the marked quiet spot on the west side of camp. The Tower reunion keeps its original trailer marker. A native camp resident can appear separately; the quiet meeting spot is behind the tanker from her observed camp position.

Waiting-position preservation is enabled. A native movement action restores the recorded point and facing on the original actor when AI resumes, then confirms the pose before resuming the waiting role. A cold-load case and a separate fresh wait-point save/reload passed. The fresh-point check reloaded within the same running game. Native activity handoffs have a separate switch and still need their scene-transition checks.

Accepted raid preparation can finish after 04:00 and resume from its saved dialogue cursor. An already playing home morning conversation can finish after 12:00. These clock-boundary repairs have source review and guard regression coverage; their native acceptance remains open. A controlled saved-Wait check confirmed that the original actor yields offscreen for the story before its movement action is issued, retaining the saved Wait identity. Explicit Tower continuation retires pending camp invitations, morning appointments and wake conversations. A direct native cleanup check preserved grudges and completed reward receipts; the earned ending-to-reunion sequence remains unverified. Companion placement polling also tolerates native handles becoming unavailable during menu transitions and retries on later updates; recovery has Lua regression coverage.

All 232 selected Panam recordings have matching facial assets, including combat and driving lines. Quiet ambient lines wait for one second of standing readiness before their standing presentation. Other indexed reactions use a facial-only performance even while stationary, leaving companion movement in control. A stationary after-fight check confirmed native facial onset, actual audio playback and visible mouth movement, followed by release on the same actor without borrowing companion control or leaving facial tags. A prior walking check also confirmed native onset and audio. Neither check establishes frame-accurate lip sync. Combat and moving-car presentation still need native acceptance. Appointment timing, duplicate morning rewards and queued epilogue playback have also received repairs.

The Tower credits have a supportive Mitch call for romanced V, with four custom recordings and matching facial clips; the original call remains available through its setting. A native credits check retained the first two lines, played all four replacements with correct captions and visible mouth-shape changes, and continued normally into Reed's call. Completing the Tower records an earned receipt tied to the mod's saved playthrough identity. At a playable checkpoint from that same playthrough, choose **Continue Panam's story after the Tower** in her controls to begin the separate follow-up. Original ending facts are preserved. Checkpoints saved before the mod assigned its identity cannot use a different timeline's receipt. Returning from the Tower ending to a playable checkpoint and completing the reunion still requires native acceptance.

Look at Panam to arrange an evening at V's H10 apartment, plan a raid on an unfinished combat scanner activity, or choose a coast or bar date. Plans retain their dialogue progress through loading. Home nights require the real bed; raids require the same companion's observed participation and native job completion. Existing home visits keep their own actor and wake sequence. The CET window also shows the current plan and allows cancellation.

Dates now have independent controllers and use the existing travelling Panam. Travel to the marker together, share the arrival exchange and complete the chosen activity before the closing conversation. The bar requires a completed drink action, with alcohol optional. The coast visit requires a completed kiss, hug or hand-hold with normal companion return, plus nearby shared time while free to move. It is available with scene affection enabled. Target practice has been removed; loading an old practice plan cancels that plan and removes its project-owned target without awarding completion. These paths require no external date mod. Legacy outside-date booking is available when independent dates are switched off; active external scenes still retain ownership.

At home or camp, choose some time alone, hear the invitation and separately choose whether to stay. The project provides an affectionate kiss, a brief implied private interval and a native gameplay handback. There is no automatic consent, forced time skip or bed-sleep reward. Private time can fit between an accepted H10 evening and real bed sleep without losing that home plan. Successful dates can also queue a written private invitation for a later quiet moment apart. Native checks covered coast and bar completion, normal private-time completion and an abort during the fade. Interrupted save/reload and resuming an H10 evening still need acceptance.

Hand-holding fits male V's longer fingers to the native paired grasp and gives the reaching wrists extra sleeve clearance. The performance ends before the native neck-height gesture and releases into quiet standing. Its camera uses a brief glance capped at 29 degrees, keeping her face in view during the sustained grasp. The kiss camera aims at her native reference lip midpoint while retaining the body animation and camera handback. Imported resources and player-control graph checks cover these changes; their rendered camera blending, hand contact and clothing fit remain unverified in this revision. All affection scenes also check a body volume against static geometry and vehicles before starting. The complete Tower-to-married-life acceptance run remains open. This remains an alpha.

Supplies at home and concern texts have independent implementations. After two game days as partners, opening a native home or camp stash can receive one small nomad supply item, at most every three days. A successful delivery gets a phone message when gameplay is quiet again. New two-star police pursuits while apart can prompt a concern text, at most once a game day. These features defer to the installed Panam Gift and Romance Voicemail mods. They have file validation and source review, with native takeover testing still open; keep the existing providers installed for now.

A bundled standalone game check confirmed a fresh wait position through save/reload and all four saved affection bindings returning the same companion actor. Standing hand contact was visible. Raid preparation played all three lines and changed Wait to Follow. Full raid completion, the new apartment evening/bed/wake sequence, every interruption and remaining clothing intersections are not covered by that check.

## Building

Tell the scripts where the game is installed, either with the environment variable `PHE_GAME_DIR` or with a `local.settings.json` file in the repository root:

```json
{ "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
```

Then run `scripts\build.ps1` to generate, validate, compile and pack the mod, and `scripts\install-alpha.ps1 -ReplaceExisting` to install it. `scripts\build-voice-bank.ps1` rebuilds the voice bank from the game files.

Before uninstalling, load each save you intend to keep using and run `GetMod("PanamHappyEnding").PrepareUninstall()` until it confirms the owned actor is removed. Save afterwards and close the game. Then run `scripts\uninstall-alpha.ps1 -PreparedSave`. Older unprepared saves can still contain the persistent companion; removing files cannot clean those saves.

The scene builders read scene exports from `research\`, which is not part of the repository because it holds extracted game data.

## License

This software is under the Nax Source-Available License 1.0. You may install and use the official release builds, privately and at work, and you may read the source code. Modifying the software, redistributing it and selling it need the written permission of the owner. See [LICENSE](LICENSE).

