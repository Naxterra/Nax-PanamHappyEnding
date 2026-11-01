# Technical design

## Route facts

All custom facts use the `phe_` prefix.

| Fact | Meaning |
| --- | --- |
| `phe_route_selected` | `0` none, `1` Sun, `2` Tower |
| `phe_epilogue_active` | Shared epilogue is running |
| `phe_panam_reconciled` | Panam and V completed reconciliation |
| `phe_shared_epilogue_done` | Shared epilogue completed |
| `phe_sun_choice_available` | New q203 dialogue choice may be shown |
| `phe_sun_epilogue_ready` | q203 completed after the selected Sun/Panam branch; custom Sun epilogue may begin |
| `phe_tower_followup_ready` | Mitch/Panam follow-up may begin |
| `phe_tower_reunion_started` | Tower reunion quest and phase have been activated |
| `phe_tower_reunion_objective_active` | The camp meeting objective has been activated |
| `phe_tower_reunion_arrival_watch` | The camp-arrival watcher is active |
| `phe_tower_reunion_arrived` | V reached the new-camp reunion area |
| `phe_tower_reunion_scene_done` | The in-person Tower reconciliation scene completed |
| `phe_intimacy_opt_in` | Player preference for optional adult intimate scenes |
| `phe_intimacy_scene_active` | Custom intimate scene is running and overlap protection is active |

## Sun injection

Installed compatibility assets replace these base resources:

- Non-Canon Romances Enhanced: `q203_02d_panam.scene`
- Path of Glory Afterlife Scene Fixes: `q203_05_afterlife.scene`
- Path of Glory Shuttle Scene Restore: `q203_06_cosmos.scene`

The compatibility build uses the installed Non-Canon scene as its editing base and retains the added gender-swapped animation set. The selected Panam branch runs one added FactsDB node that sets `phe_route_selected=1`, then returns to the original scene outputs.

An ArchiveXL coordinator is attached to `base\quest\cyberpunk2077.quest`. It waits for both `phe_route_selected>0` and the normal `q203_done>0`, then sets `phe_sun_epilogue_ready=1`. It does not replace q203 phases or alter the installed q203_05 and q203_06 fixes.

After readiness, the coordinator activates the custom `contacts/panam/phe_sun_reconciliation` phone thread. V must select the reconciliation response; Panam's reply then sets `phe_panam_reconciled=1`.

## Tower injection

The Tower route uses:

- `q307_03a_friends_holocall.scene` for the unanswered Panam voicemail setup.
- `q307_ending_board.questphase` and `q307_ending_03_mitch.scene` for the original negative resolution.
- A new custom phase registered once at `base\quest\cyberpunk2077.quest`. It waits for the expansion fact `q307_done>0` and `sq027_panam_lover>0`, then sets `phe_tower_followup_ready=1`. Registering it once prevents duplicate future messages or scenes when multiple expansion roots are active.

No installed archive currently replaces these q307 resources. The first handoff does not modify the Mitch scene, ending board, or cleanup phase; the later reconciliation phase is registered separately through ArchiveXL.

The Tower coordinator activates `contacts/panam/phe_tower_reconciliation`. The thread acknowledges Mitch's corrected explanation of the coma and surgery. V's explicit reconciliation response unlocks Panam's reply and sets `phe_panam_reconciled=1`.

A separate `tower_reunion_quest.questphase` waits for `phe_panam_reconciled>0` and `phe_tower_followup_ready>0`. It activates the unique minor quest `quests/main_quest/prologue/phe_tower_reunion`, its `meet_panam` phase, and the objective `meet_panam_at_camp`. The objective map pin uses the vanilla `#sq027_09_sm_new_camp_wakeup` marker. It does not reuse Encore's quest IDs, safehouse marker, or Kerry-villa scene location.

In game the quest distance condition never fires, because `#sq027_09_sm_new_camp_wakeup` is a marker and not an entity. `PHETowerArrival.reds` therefore measures V against the marker position read in game (1792.96, 2248.63, 180.15) on every companion tick and sets `phe_tower_reunion_arrived=1` within 3.5 metres. The quest condition stays in place, so a future fix of the condition and the script set the same fact. The reunion scene copies the vanilla scene to a new path, so `scripts\build-tower-lipmap.ps1` writes a one-entry lip-sync map keyed to the FNV-1a 64 hash of `panam_happy_ending\scenes\tower_reunion.scene`, which ArchiveXL merges into the English lip-sync map.

The arrival phase waits until V is within 3.5 metres of `#sq027_09_sm_new_camp_wakeup`, hides the camp marker, and sets `phe_tower_reunion_arrived=1`. The close trigger prevents the dialogue and opening gestures from running while V is still crossing the camp. It uses only mod-owned quest-state gates after the upstream route coordinator has established romance eligibility, preventing mid-session fact-order races. The scene phase then runs `panam_happy_ending\scenes\tower_reunion.scene` at the same marker. It sets `phe_epilogue_active` only for the scene duration, completes the objective and quest, clears the overlap lock, and records `phe_tower_reunion_scene_done=1`.

The playable scene uses the source scene's native English reassurance lines, voice events, lipsync, facial animation, look-at events, idle transitions, and body gestures. The preceding Tower phone thread carries the custom coma/surgery explanation. At camp, Panam promises that she and the Aldecaldos will help V; the player then selects the native Panam/V kiss response or the voiced non-kiss thanks response. The kiss path runs the original parallel dialogue/camera section together with both synchronized actor animations, then restores the normal camera clipping plane. The non-kiss path continues through Panam's approval, turn, walk, and gameplay transition instead of ending on a frozen conversation pose. Both branches retain the complete native choice lifecycle sockets and converge on the same clean quest completion.

Panam actor 0 uses a scene-owned `spawnDespawn` acquisition with the native `Character.Panam` record, the unique runtime name `phe_tower_reunion_panam`, and the new-camp scene marker. Her appearance is prefetched and forced visible for the scene. The scene despawns this temporary actor on exit. It never depends on `#panam`, `panam_default_on`, or a persistent Panam placement controlled by Encore, date, or romance-enhancement mods.

For development saves, the packaged CET helper exposes `GetMod("PanamHappyEnding").StartTower()` to start the complete quest with one command. `GetMod("PanamHappyEnding").StartTowerScene()` recovers an already-consumed alpha arrival watcher in the same game session, and `GetMod("PanamHappyEnding").Status()` prints the full Tower fact chain. These helpers are not used by the production ending trigger.

## Shared epilogue

The epilogue "The Open Road" is driven by `PHEEpilogue.reds`, which is ticked once per second by the companion system. It starts after the Tower reunion scene (`phe_tower_reunion_scene_done`) or after the Sun route (`phe_route_selected=1` and `phe_panam_reconciled`). Its stage lives in `phe_epilogue_stage` with the start day and hour in `phe_epilogue_stage_day` and `phe_epilogue_stage_hour`, so it survives saving and loading.

1. Leave: the objective asks V to rest at the camp, and the stage ends at the next 06:00 of game time.
2. Rehab: one text from Panam per game day for three days. The last one confirms that the Relic is gone and the damage is stable.
3. Campfire: after dark (20:00 to 04:00) and within 30 m of the camp spot, the welcome stage ends. If Panam is with V as a companion, she speaks a welcome line through the voice system.
4. Commitment: once Night City Allies has sent its Panam home and 20 more seconds have passed while V is in the camp, the script sets `phe_commitment_ready`. The quest phase `commitment_scene.questphase` (derived from the Tower scene phase) then plays `panam_happy_ending\scenes\commitment.scene` at `#q114_05_sm_quiet_place`. A journal pin points at that marker.
5. Done: `phe_married=1` and `phe_shared_epilogue_done=1` stay set for good, Panam sends her last text, and the script asks Night City Allies to bring her back to V as companion after one game minute.

The commitment scene is built by `scripts\prepare-commitment-scene.ps1` from the native q114_05 "quiet place" scene, a two-person scene on the cliff above the camp. Panam is spawned by the scene (`spawnDespawn` of `Character.Panam`, unique name `phe_commitment_panam`) on her cliff spot, and every workspot step that addressed the world `#panam` addresses her instead. The path is start, Panam sits, the sit choice (with her native reminder "Don't just stand there. Have a seat."), the cliff choice (the hug "I could sit here with you forever.", her story about her first night up there, or heading back), the native fade and the end. The raid talk, the q114 journal and map steps and the wait for the q114 world workspot are not reachable. No node or actor is removed, because the scene's tables point at them by id, and the other actors never spawn. The hug option no longer depends on the q114 romance fact.

If the commitment phase does not pass its gate within 25 seconds, Panam's lines play through the voice system instead when she is nearby. Once the phase has set its lock (`phe_epilogue_active`), its Panam waits on the cliff for as long as V takes, so nothing is triggered automatically. `GetMod("PanamHappyEnding").EpilogueFallback()` is the manual recovery.

Journal entries and texts are defined in `source\epilogue\epilogue.json` and merged into the journal and localization templates by `scripts\build-epilogue-journal.py`, using the primary key ranges `4881732004000` and `4881732005000`. English localization is registered only under `en-us`, and nothing reuses Encore's `panam_continued` resources.

Both mod scenes are copies of vanilla scenes at new paths, so `scripts\build-lipmap.ps1` writes one lipmap with an entry for each, keyed by the FNV-1a 64 hash of the new depot path and holding the vanilla scene's animation sets. ArchiveXL merges it into the English lip-sync map.

The switches `towerArrival`, `epilogue` and `rejoinAfterCommitment` turn the Tower arrival check, the whole epilogue and the companion return off separately.
## Intimacy system

- Kissing and ordinary affectionate interactions unlock only after `phe_panam_reconciled=1`.
- Adult intimate scenes require an explicit opt-in preference and a clear in-game confirmation. Romance-focused play remains the default.
- Every custom scene uses this mod's own quest, scene, and workspot identifiers. It must not replace `mq055`, the default Panam-date scenes, or a Hotscenes resource.
- Set `phe_intimacy_scene_active` only for the duration of a custom scene. Custom date and hangout triggers are suspended only while it or `phe_epilogue_active` is set, then resume normally.
- The first implementation is fade-friendly and subtitle-led. Custom cinematics, animation, and licensed voice work can be added later without changing the route decisions.

## Compatibility invariants

- Never clear or repurpose `sq027_panam_lover`.
- Preserve `q203_done` so Endgame Rewards Expanded and StealthRunner continue working.
- Do not replace `base\quest\default_dialogs.questphase`.
- Do not modify `mq055` hangout phases.
- Suspend custom Panam date events only while `phe_epilogue_active=1` or `phe_intimacy_scene_active=1`.
- Do not use the q203 penthouse as the shared epilogue location.
- Keep original ending outputs available when the new branch is declined.

## Milestones

1. Compile and package the diagnostic redscript foundation.
2. Create the Sun compatibility scene and route phase.
3. Create the Tower follow-up phase and reconciliation scene.
4. Create the shared epilogue and English journal/localization resources.
5. Add repeatable post-epilogue interactions.
6. Run clean-save, existing-save, and mod-stack regression tests.

The package build round-trips all generated CR2W resources and asserts the Tower quest gates, 3.5-metre arrival condition, scene-owned actor visibility/prefetch, native English text descriptors, Panam performance events, both synchronized kiss actors, parallel kiss dialogue/camera events, the animated non-kiss exit, camera reset, scene exits, overlap cleanup, journal registrations, and test helpers. It also compiles the project REDscript against an isolated copy of the installed vanilla cache. Runtime behavior is still verified in-game, but structural, localization, movement, and REDscript failures now stop the build before deployment.
