# Installed-mod compatibility

This matrix reflects the audited installation used for development.

| Mod | Relevant behavior | Strategy |
| --- | --- | --- |
| Non-Canon Romances Enhanced | Replaces `q203_02d_panam.scene` and adds gender-swapped animation support | Not touched. The Sun ending stays vanilla, so the mod ships no q203 scene |
| Path of Glory Afterlife Scene Fixes | Replaces `q203_05_afterlife.scene` | Do not replace; branch before it and preserve the normal route |
| Path of Glory Shuttle Scene Restore | Replaces `q203_06_cosmos.scene` | Do not replace; branch before it and preserve the normal route |
| Panam Romanced Enhanced | Modifies Panam default dialogue and apartment/camp interactions | Avoid default dialogue resources and reuse existing romance facts |
| Encore | Adds `panam_continued` journal and continuation content | Use unique journal paths, IDs, and a different location |
| Go on a Date (Panam) | Runs Panam messages, map pins, prefabs, and date events | Gate overlapping activity while the epilogue is active |
| Romance Hangouts Enhanced | Replaces mq055 journal, scenes, and phases | Do not touch mq055 |
| Hangout Romances | Replaces mq055 scenes, which Romance Hangouts Enhanced overrides again | Remain isolated from both systems |
| Romance Voicemail | Adds its own Panam message/audio flow | Use unique message IDs and controlled timing |
| Night City Allies | Hooks phone UI; English localization currently fails to load | Use native journal/localization resources rather than NCA UI |
| Endgame Rewards Expanded | Reads `q203_done` | Preserve the fact and normal reward flow |
| StealthRunner | Prepares ending data on `q203_done` | Preserve the fact and completion timing |
| Cyberpunk Story Quest Fixes | Detects q115/q307 ending state | Use unique facts and ArchiveXL phase injection |

## Sun ending

The mod no longer ships a Sun hand-off scene. Its copy of `q203_02d_panam.scene` was shadowed by Non-Canon Romances Enhanced, whose archive sorts first and therefore wins, and the Sun ending stays vanilla by the owner's decision.

## Night City Allies romance routines

Only with the switch "Experimental kiss, hug and embrace" on (off by default since 3 November 2026, because the clips were made for other poses and clip in game), the mod changes Night City Allies' "Kiss" and "Hold hand" routines in memory to Panam's own clips and adds a "Hug". Night City Allies' files stay untouched, and the switch puts the original clips back. Other female companions would get the same clips, which is acceptable because the owner uses Night City Allies only for Panam.

## Existing baseline issues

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

Kisses, affectionate interactions, and optional adult scenes are implemented under Panam Happy Ending's own resource root. Love scenes in the installed mods (Encore, Really Want To Stay At Your House) remain untouched until the mod replaces them. Any date or hangout overlap is paused only while a Panam Happy Ending epilogue or intimacy scene is active.

## Phone and localization isolation

The Sun and Tower phone threads live under unique `contacts/panam/phe_*` paths in `panam_happy_ending\journal\panam_happy_ending.journal`. They do not extend Encore's `panam_continued.journal` and do not reuse Romance Voicemail or Night City Allies message IDs. Only the new English localization resource is registered.
