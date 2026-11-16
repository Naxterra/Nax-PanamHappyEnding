# Nax-PanamHappyEnding

A private Cyberpunk 2077 mod by Naxterra for male V and Panam Palmer. It adds a Tower route leading into a shared epilogue ("The Open Road"), a commitment conversation and a persistent married state. The Star and Sun endings stay vanilla. Panam's partner systems add recorded field dialogue, conversations, moods and shared evenings.

This is an alpha. Standalone game tests cover all four affection handoffs, wait/follow, gaze menu input, clear-ground arrival, saved actor identity and stopped-car passenger boarding/exit. A camp evening, a simulated sleep receipt retained through reload, its morning conversation and the full 22-line commitment controller also completed with standalone control. Epilogue waiting periods were shortened for testing. Real bed completion with the new provider, road driving/combat, normal player car-camera transitions, gigs and a complete Tower playthrough remain unverified. Clothing fit and complete apartment coordination remain open.

## Requirements

The mod needs Cyberpunk 2077 2.x with RED4ext, Redscript, Cyber Engine Tweaks, ArchiveXL, TweakXL, Codeware and Audioware. Night City Allies is optional: when absent, the mod uses its own persistent Panam and native follower AI. Mod Settings is optional and shows the mod's switches. The build needs PowerShell 7, Python 3, the .NET SDK and the WolvenKit CLI.

## Companion controls

After the Basilisk romance, standalone Panam joins V when V is on foot, gameplay is free and nearby ground is clear. Look directly at her within 3.5 m to see Follow me, Wait here, Go home and affection choices. Scroll to select and use the normal interaction button. Existing quest, vehicle and loot prompts take priority. The CET overlay also has a Panam window for calling her or sending her home; optional hotkeys are in CET Bindings.

Only the mod's own tagged actor can be borrowed by its scenes. Camp and apartment Panams retain their own activity. Companion movement yields to detected native scenes and supported dates; complete apartment actor coordination remains open. Send standalone Panam home and save before removing this mod. Switches are in Settings > Mods > Panam Happy Ending.

Evenings, morning appointments and the epilogue commitment use the marked quiet spot on the west side of camp. The Tower reunion keeps its original trailer marker. A native camp resident can appear separately; the quiet meeting spot is behind the tanker from her observed camp position.

Waiting-position preservation is enabled. A native movement action restores the recorded point and facing on the original actor when AI resumes, then confirms the pose before resuming the waiting role. A cold-load case and a separate fresh wait-point save/reload passed. The fresh-point check reloaded within the same running game. Native activity handoffs have a separate switch and still need their scene-transition checks.

Everyday greetings and morning/night/reunion responses now have facial animation, including married and cold variants. Quiet on-foot delivery waits for both actors to settle; disabled or deferred greetings no longer block unrelated field dialogue. Appointment timing, duplicate morning rewards and queued epilogue playback have also received repairs. These changes have file and compiler validation; their new visible behavior remains unverified in game.

Look at Panam to arrange an evening at V's H10 apartment, plan a raid on an unfinished combat scanner activity, or book a supported installed date. Plans retain their dialogue progress through loading. Home nights require the real bed; raids require the same companion's observed participation and native job completion. Existing home visits keep their own actor and wake sequence. The CET window also shows the current plan and allows cancellation.

Date booking currently uses Go on a Date (Panam). It confirms booking, yields the travelling actor before starting, and grants no success reward from an activity merely ending. Independent date replacement and the complete Tower-to-married-life acceptance run remain unfinished. This remains an alpha.

Supplies at home and concern texts have independent implementations. After two game days as partners, opening a native home or camp stash can receive one small nomad supply item, at most every three days. A successful delivery gets a phone message when gameplay is quiet again. New two-star police pursuits while apart can prompt a concern text, at most once a game day. These features defer to the installed Panam Gift and Romance Voicemail mods. They have file validation and source review, with native takeover testing still open; keep the existing providers installed for now.

A bundled standalone game check confirmed a fresh wait position through save/reload and all four saved affection bindings returning the same companion actor. Standing hand contact was visible. Raid preparation played all three lines and changed Wait to Follow. Full raid completion, the new apartment evening/bed/wake sequence, every interruption and remaining clothing intersections are not covered by that check.

## Building

Tell the scripts where the game is installed, either with the environment variable `PHE_GAME_DIR` or with a `local.settings.json` file in the repository root:

```json
{ "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
```

Then run `scripts\build.ps1` to generate, validate, compile and pack the mod, and `scripts\install-alpha.ps1 -ReplaceExisting` to install it. `scripts\uninstall-alpha.ps1` removes it again. `scripts\build-voice-bank.ps1` rebuilds the voice bank from the game files.

The scene builders read scene exports from `research\`, which is not part of the repository because it holds extracted game data.

## License

This software is under the Nax Source-Available License 1.0. You may install and use the official release builds, privately and at work, and you may read the source code. Modifying the software, redistributing it and selling it need the written permission of the owner. See [LICENSE](LICENSE).

