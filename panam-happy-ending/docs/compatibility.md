# Installed-mod compatibility

This matrix reflects the audited installation used for development.

| Mod | Relevant behavior | Strategy |
| --- | --- | --- |
| Non-Canon Romances Enhanced | Replaces `q203_02d_panam.scene` and adds gender-swapped animation support | Use its active scene as the Sun compatibility base |
| Path of Glory Afterlife Scene Fixes | Replaces `q203_05_afterlife.scene` | Do not replace; branch before it and preserve the normal route |
| Path of Glory Shuttle Scene Restore | Replaces `q203_06_cosmos.scene` | Do not replace; branch before it and preserve the normal route |
| Panam Romanced Enhanced | Modifies Panam default dialogue and apartment/camp interactions | Avoid default dialogue resources and reuse existing romance facts |
| Encore | Adds `panam_continued` journal and continuation content | Use unique journal paths, IDs, and a different location |
| Go on a Date (Panam) | Runs Panam messages, map pins, prefabs, and date events | Gate overlapping activity while the epilogue is active |
| Romance Hangouts Enhanced | Replaces mq055 journal, scenes, and phases | Do not touch mq055 |
| Hangout Romances | Replaces mq055 scenes and is already warned about by Hotscenes | Remain isolated from both systems |
| Hotscenes | Adds q203 penthouse destinations and mq055 integration | Do not use the penthouse for the shared epilogue |
| Romance Voicemail | Adds its own Panam message/audio flow | Use unique message IDs and controlled timing |
| Night City Allies | Hooks phone UI; English localization currently fails to load | Use native journal/localization resources rather than NCA UI |
| Endgame Rewards Expanded | Reads `q203_done` | Preserve the fact and normal reward flow |
| StealthRunner | Prepares ending data on `q203_done` | Preserve the fact and completion timing |
| Cyberpunk Story Quest Fixes | Detects q115/q307 ending state | Use unique facts and ArchiveXL phase injection |

## Current Sun compatibility asset

The initial Sun handoff deliberately replaces only `q203_02d_panam.scene`. It was generated from the currently active Non-Canon Romances Enhanced version so that mod's gender-swapped animation support remains in the resulting asset. In Vortex, Panam Happy Ending must load after Non-Canon Romances Enhanced; it must not replace `q203_05_afterlife.scene` or `q203_06_cosmos.scene`.

If Non-Canon Romances Enhanced updates its q203 scene, rebuild the compatibility asset with `scripts\prepare-sun-scene.ps1` from a newly audited extraction before deploying an update.

## Existing baseline issues

- Hotscenes reports a known potential conflict with Hangout Romances.
- Night City Allies fails to load its `en-us` and `de-de` ArchiveXL localization files, although the Panam module initializes.
- The current installation contains unrelated ArchiveXL/TweakXL errors for vendor pins, cosmetics, pose packs, and item definitions.

These issues predate this project and must remain distinguishable in regression-test logs.

## Verified alpha loader baseline

The direct alpha deployment was tested on July 11, 2026 against game version 2.31 and the audited mod stack:

- RED4ext loaded all eight plugins and invoked the script compiler successfully.
- Redscript registered `PanamHappyEnding\PanamHappyEnding.reds` and completed compilation.
- ArchiveXL loaded `zz_PanamHappyEnding_alpha.archive.xl` with zero Panam Happy Ending errors.
- The Sun and Tower coordinator phases each merged once per base-quest load cycle. Two matching merge pairs in the validation log reflected two normal load cycles in the same game process, not duplicate manifest registrations.
- The pre-existing ArchiveXL errors remained unrelated to Panam Happy Ending.
- The later message-flow alpha also registered the custom English localization and journal resources with zero project-specific errors. The complete choice/reply graphs compiled and loaded; their runtime timing remains scheduled for q203/q307 ending-state save tests.
- The Tower message, player choice, and Panam reply were subsequently validated end-to-end in the phone UI. All temporary debug phases and CET triggers were then removed from the clean alpha.

## Tower reunion objective isolation

The Tower reunion uses `quests/main_quest/prologue/phe_tower_reunion` and the native Aldecaldo new-camp scene marker `#sq027_09_sm_new_camp_wakeup`. It does not reuse Encore's `nq_panam_sex`, `re_panam_sex`, `#encore_quest_door_tr`, or Kerry-villa scene marker. The later conversation scene remains under the `panam_happy_ending` depot root.

The reunion scene spawns and despawns its own temporary `Character.Panam` actor. It does not require the persistent `#panam` spawn set to be visible and does not change `panam_default_on`, preventing the installed Panam romance/date mods from hiding or relocating the reunion actor.

## Romance-scene isolation

Kisses, affectionate interactions, and optional adult scenes are implemented under Panam Happy Ending's own resource root. Hotscenes' locations, destinations, and controls remain untouched. Any date or hangout overlap is paused only while a Panam Happy Ending epilogue or intimacy scene is active.

## Phone and localization isolation

The Sun and Tower phone threads live under unique `contacts/panam/phe_*` paths in `panam_happy_ending\journal\panam_happy_ending.journal`. They do not extend Encore's `panam_continued.journal` and do not reuse Romance Voicemail or Night City Allies message IDs. Only the new English localization resource is registered.
