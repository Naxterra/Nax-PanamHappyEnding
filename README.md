# Nax-PanamHappyEnding

A private Cyberpunk 2077 mod by Naxterra for male V and Panam Palmer. It adds a Tower route leading into a shared epilogue ("The Open Road"), a commitment conversation and a persistent married state. The Star and Sun endings stay vanilla. Panam's partner systems add recorded field dialogue, conversations, moods and shared evenings.

This is an alpha. The [current state](panam-happy-ending/docs/current-state.md) lists the behaviors that have passed in game and the checks still open. The [master plan](panam-happy-ending/docs/master-plan.md) and [roadmap](panam-happy-ending/docs/roadmap.md) cover the relationship from the first meeting and earned romance to home, work, the Tower continuation and a week of married life.

## Requirements

The mod needs Cyberpunk 2077 2.x with RED4ext, Redscript, Cyber Engine Tweaks, ArchiveXL, TweakXL, Codeware and Audioware. Night City Allies is optional: when absent, the mod uses its own persistent Panam and native follower AI. Mod Settings is optional and shows the mod's switches. The build needs PowerShell 7, Python 3, the .NET SDK and the WolvenKit CLI.

## Companion controls

After the Basilisk romance, standalone Panam joins V when V is on foot, gameplay is free and nearby ground is clear. Look directly at her within 3.5 m to see Follow me, Wait here, Go home and affection choices. Scroll to select and use the normal interaction button. Existing quest, vehicle and loot prompts take priority. The CET overlay also has a Panam window for calling her or sending her home; optional hotkeys are in CET Bindings.

Only the mod's own tagged actor can be borrowed by its scenes. Camp and apartment Panams retain their own activity. Companion movement yields to detected native scenes and supported dates; complete apartment actor coordination remains open. Switches are in Settings > Mods > Panam Happy Ending. One More Minute roadside encounters and standing hand-holding default on for new settings, while existing saved preferences are preserved. Automatic scene binding checks and vehicle boarding have separate switches.

Run `GetMod("PanamHappyEnding").Status()` in CET for companion, scene and activity diagnostics. Automatic binding checks are capped at three attempts, with increasing delays. `GetMod("PanamHappyEnding").VerifyAffection()` requests a manual check when gameplay is free, without replaying a refused affection moment. An unknown outside date keeps its reservation; its timeout abandons only this mod's booking, and the overlay exposes explicit recovery when native gameplay allows it.

Evenings, raid celebration campfires, missed-promise make-up talks, morning appointments and the epilogue commitment use the marked quiet spot on the west side of camp. You can confirm an away evening invitation through Panam's companion menu when ready, or spend a planned raid celebration night by the fire without forcing unconfirmed texts into a grievance. Morning Before We Go exchanges repeat across both H10 and camp mornings on a two-day cooldown and include a married morning variation. The Tower reunion guides V to the exact loaded native Panam. Arrival requires a stable actor, close distance and the same floor. Its kiss is offered only when the paired placement and transition have clear space; the spoken response remains available in cramped locations.

Available activities include an H10 evening, a raid on an unfinished scanner activity, independent coast or bar dates, and an optional married morning drive along the open road. Home nights use the native bed. Existing home visits and other activities keep control when they already own the scene. Target practice is retired.

After a shared gig or scanner job, look at Panam once combat and fixer calls end. With recorded partner dialogue enabled, she can bring up a quiet job, a fight, or a drop in V's health she witnessed. You can choose a reply, say “Another time,” or still use the basic companion commands. A saved reply stays with the same job and companion. Older saves and jobs with limited observations can still offer the general post-job dialogue.

Private time requires a separate invitation and confirmation. It gives a short affectionate moment followed by a normal gameplay return. The standing hand-hold has its own setting and requires clear paired space.

The supportive Mitch credits call and Panam's Tower messages lead into the separate continuation. At a playable checkpoint from the same earned Tower run, choose **Continue Panam's story after the Tower** in her controls. The standing camp reunion offers a spoken response. Its kiss becomes available only with clear paired placement. A focused outdoor test showed both of V's hands and normal gameplay return. The attachment diagnostic timed out during that run. See the [current state](panam-happy-ending/docs/current-state.md) for the observed result and its limits.

Independent supply and wanted-message features defer to the installed Panam Gift and Romance Voicemail providers. See the [compatibility notes](panam-happy-ending/docs/compatibility.md) and [roadmap](panam-happy-ending/docs/roadmap.md) for the coexistence and removal checks still open.

## Building

Tell the scripts where the game is installed, either with the environment variable `PHE_GAME_DIR` or with a `local.settings.json` file in the repository root:

```json
{ "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
```

Then run `scripts\build.ps1` to generate, validate, compile and pack the mod, and `scripts\install-alpha.ps1 -ReplaceExisting` to install it. `scripts\build-voice-bank.ps1` rebuilds the voice bank from the game files.

Before uninstalling, load each save you intend to keep using and run `GetMod("PanamHappyEnding").PrepareUninstall()` until it confirms the owned actor is removed. Save afterwards and close the game. Then run `scripts\uninstall-alpha.ps1 -PreparedSave`. Older unprepared saves can still contain the persistent companion; removing files cannot clean those saves.

The scene builders read scene exports from `research\`, which is not part of the repository because it holds extracted game data.

## License

This software is under the Nax Source-Available License 1.1. You may install and use the official release builds, privately and at work, and you may read the source code. Modifying the software, redistributing it and selling it need the written permission of the owner. See [LICENSE](LICENSE).

