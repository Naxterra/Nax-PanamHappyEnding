# Nax-PanamHappyEnding

A private Cyberpunk 2077 mod by Naxterra for male V and Panam Palmer. It adds a Tower route leading into a shared epilogue ("The Open Road"), a commitment conversation and a persistent married state. The Star and Sun endings stay vanilla. Panam's partner systems add recorded field dialogue, conversations, moods and shared evenings.

This is an alpha. Standalone game tests cover all four affection handoffs, wait/follow, gaze menu input, clear-ground arrival, saved actor identity and stopped-car passenger boarding/exit. Earlier tests covered the commitment controller, bed sleep and one NCPD completion with the previous companion provider. Road driving/combat, normal player car-camera transitions, gigs, sleep/morning and a complete Tower playthrough still need standalone verification. Clothing fit and complete apartment coordination remain open.

## Requirements

The mod needs Cyberpunk 2077 2.x with RED4ext, Redscript, Cyber Engine Tweaks, ArchiveXL, TweakXL, Codeware and Audioware. Night City Allies is optional: when absent, the mod uses its own persistent Panam and native follower AI. Mod Settings is optional and shows the mod's switches. The build needs PowerShell 7, Python 3, the .NET SDK and the WolvenKit CLI.

## Companion controls

After the Basilisk romance, standalone Panam joins V when V is on foot, gameplay is free and nearby ground is clear. Look directly at her within 3.5 m to see Follow me, Wait here, Go home and affection choices. Scroll to select and use the normal interaction button. Existing quest, vehicle and loot prompts take priority. The CET overlay also has a Panam window for calling her or sending her home; optional hotkeys are in CET Bindings.

Only the mod's own tagged actor can be borrowed by its scenes. Camp and apartment Panams retain their own activity. Companion movement yields to detected native scenes and supported dates; complete apartment actor coordination remains open. Send standalone Panam home and save before removing this mod. Switches are in Settings > Mods > Panam Happy Ending.

## Building

Tell the scripts where the game is installed, either with the environment variable `PHE_GAME_DIR` or with a `local.settings.json` file in the repository root:

```json
{ "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
```

Then run `scripts\build.ps1` to generate, validate, compile and pack the mod, and `scripts\install-alpha.ps1 -ReplaceExisting` to install it. `scripts\uninstall-alpha.ps1` removes it again. `scripts\build-voice-bank.ps1` rebuilds the voice bank from the game files.

The scene builders read scene exports from `research\`, which is not part of the repository because it holds extracted game data.

## License

This software is under the Nax Source-Available License 1.0. You may install and use the official release builds, privately and at work, and you may read the source code. Modifying the software, redistributing it and selling it need the written permission of the owner. See [LICENSE](LICENSE).

