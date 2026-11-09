# Nax-PanamHappyEnding

A private Cyberpunk 2077 mod by Naxterra for male V and Panam Palmer. It adds a Tower route leading into a shared epilogue ("The Open Road"), a commitment conversation and a persistent married state. The Star and Sun endings stay vanilla. Panam's partner systems add recorded field dialogue, conversations, moods and shared evenings.

This is an alpha. Compilation and archive validation do not establish that a feature works in game. Affection framing, scene recovery and the complete ending-to-married-life flow still need in-game verification. Night City Allies remains the companion framework.

## Requirements

The mod needs Cyberpunk 2077 2.x with RED4ext, Redscript, Cyber Engine Tweaks, ArchiveXL, TweakXL, Codeware, Audioware and Night City Allies. Mod Settings is optional and shows the mod's switches. The build needs PowerShell 7, Python 3, the .NET SDK and the WolvenKit CLI.

## Building

Tell the scripts where the game is installed, either with the environment variable `PHE_GAME_DIR` or with a `local.settings.json` file in the repository root:

```json
{ "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
```

Then run `scripts\build.ps1` to generate, validate, compile and pack the mod, and `scripts\install-alpha.ps1 -ReplaceExisting` to install it. `scripts\uninstall-alpha.ps1` removes it again. `scripts\build-voice-bank.ps1` rebuilds the voice bank from the game files.

The scene builders read scene exports from `research\`, which is not part of the repository because it holds extracted game data.

## License

This software is under the Nax Source-Available License 1.0. You may install and use the official release builds, privately and at work, and you may read the source code. Modifying the software, redistributing it and selling it need the written permission of the owner. See [LICENSE](LICENSE).

