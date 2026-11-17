# Technical design

The Tower continuation uses PHE-owned timeline facts and a local, redundant completion receipt. Credits observation requires the actual native Tower completion and earned romance. A matching receipt offers an explicit continuation choice at a playable checkpoint; it never restores native ending facts or automatically applies to the next loaded save. The quest coordinator starts from `phe_tower_continue`, set only by that choice. A legacy checkpoint may receive the same PHE identity only after an explicit main-menu save selection, matching native load dispatch and fresh player attachment identify its native campaign. That correlation grants no completion proof, preserves existing identities and refuses conflicting campaigns. Continue, quickload and an unobserved load cannot establish this legacy correlation.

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

## Standalone companion ownership

H10 membership uses `PHEHomeArea`, which asynchronously reads the installed native room sector through Codeware. It matches one setup to the freshly resolved `#mq000_tr_vs_apartment`, requires the native world transform, and tests V against the cooked concave outline with a small wall/floor inset. It never substitutes a cached district or example world coordinates. The retained resource token owns the outline's lifetime; uncertain identity, loading or unsupported geometry refuses membership. Read failures have a bounded log warning and status diagnostic. This location proof does not relax the companion's phone, dialogue, workspot, ending or foreign-actor guards.

Without the `NightCityAllies.Npc` module, `PHEStandaloneCompanion` owns one persistent DynamicEntitySystem actor tagged `phe_owned_companion`. Both state and spawn persistence are enabled. Unresolved registered IDs prevent a replacement spawn. Foreign or camp Panams are never adopted. `phe_companion_mode` records follow (1), wait (2) or dismissed (3); an unset mode joins only after the romance and outside the pending Tower reunion.

Native `AIFollowerRole` handles squad attitudes and combat. An owned follow command enables native distant catch-up behind V. Wait uses an owned indefinite hold command. Vehicle control reserves a specific free passenger seat in V's stopped vehicle, supplies the exact current parent and seat when leaving, and retains only its own mount command. Dismissal waits for a stopped vehicle and native unmount. Scene acquisition rejects mounted actors, mount transitions and workspots.

Repeated Follow preserves an existing following role and its boarding or exit command. Role reapplication waits until the actor is unmounted and its owned transition has finished. If V changes cars, Panam first leaves her previous stopped vehicle, then considers the new passenger seat. Dead or defeated actors receive no new vehicle commands; new boarding also waits through combat and actor workspots. V's normal vehicle workspot remains allowed.

Affection and dialogue exclusively borrow the original actor through their existing scene tags. The provider cancels only its commands, yields the follower role, and restores the desired mode after native scene ownership ends. Normal return neither spawns nor teleports an actor. A lost unmanaged original ID releases a failed lease without reporting a successful same-actor return. Feature switches cannot prevent cleanup of an existing lease.

The gaze menu augments display data only when native dialogue, button interactions and loot are absent. It owns a separate input listener, local selection and hub ID. Native navigation may clear an unregistered virtual hub before dispatch, so its input handler accepts its own ID or the empty ID only behind fresh gaze and native-conflict checks. It dispatches local choices explicitly and clears cursor state only while the active hub remains its own. Native choices are not rewritten. Camp and apartment activity coordination remains limited: movement yields to detected foreign Panams and scenes; the actors are not merged.

Waiting-position preservation stores an independent exact-ID position and orientation immediately on Wait here and during safe waiting ticks. Codeware copies its spec during restoration, so a retained reference cannot update its live registry after loading. An owned Spawned listener and early CET polling queue one native `ActionTeleportScriptProxy` for the original actor, outside scene leases, mounts, combat, workspots and other detected activities. The proxy and actor reference remain native, transient and tied to the current restoration epoch. A terminal action is released without another Stop; only an active action may be stopped on interruption.

Pending correction blocks snapshots and Hold commands until the actual pose remains correct for one simulation second and two further AI updates. An action still pending in visible gameplay is refused; an action queued after loading requires hidden endpoints and has a bounded resumed-gameplay deadline. Failure protects the saved receipt until explicit Follow, Wait here, Dismiss or feature opt-out. Player and system detach release active ownership. There is no saving-lock override, replacement actor or direct root setter, and normal affection returns do not use this correction.

The feature defaults on. One cold-load case confirmed the saved point, facing, original actor and terminal action release without snapback. The first observed resumed AI update already had the target pose; this does not prove atomic loading-overlay timing on every load path. A fresh wait-point save and cold reload remain unverified.

A creation-time spec may still update DES directly during that runtime after an owned-tag roundtrip proves aliasing. This reference is discarded on restore. Native-activity handoffs use a separately recorded native spawn anchor observed before any loading correction, rather than assuming the independent waiting point changed DES's native spawn location.

Native-activity suspension is separate from affection return. Only the owned actor may be disabled, outside the full-body camera frustum and without combat, voice, scene, vehicle or workspot ownership. Persistent receipts track its exact ID through asynchronous disable/enable and loading. Resumption waits for free gameplay, clear native context and a known position behind the actual camera. No replacement is created to resolve an uncertain receipt. The Tower arrival gate requires confirmed release of that owned actor and one attached, living, available native `#panam/panam` camp entry. The reunion uses that entry through the original spawn-set acquisition, without a replacement puppet or script changes to the resident's AI and workspot.

After this reunion, an own pending handoff flag keeps the travelling companion suspended while V remains within 100 metres of the camp marker, or the native resident is within 80 metres or visible. Once V leaves in free gameplay, the flag retires and the existing exact-ID companion resumption can continue the pending catch-up conversation. Loading an already entered but incomplete reunion seeds only this pending flag; completed legacy reunions, existing scene ownership, rewards and saved waiting poses are preserved.

Local foreign-Panam separation uses the same twelve-metre radius for activity recognition, movement yielding, resumption and camp-arrival classification. The camp resident at the original marker therefore stays outside the quiet meeting area thirty metres west. Tower story gates, higher scene tiers and supported date or phone ownership retain their separate guards. Spawning still requires its own twenty-metre clear-arrival area.

Loading tier zero defers follower commands, voice and scene borrowing. Exact-ID waiting-position restoration is the limited loading exception. CET polls that pending correction directly during loading because the simulation delay queue is paused at the continue gate. This callback never drives following, scene acquisition, spawning or native handoffs. A presentation may pass its own quiet guard only for the exact armed actor reservation, before playback and outside recovery; all other activity, combat, vehicle, workspot and native-scene guards still apply. Morning dialogue waits through external activities and rechecks the same wake day, morning hours and current relationship state before starting.

Evening, morning and epilogue meeting pins use an offset from the retained camp marker to the measured west meeting point. Their conversations start only within five metres. The Tower retains its original 3.5-metre trailer arrival and requires three consecutive free on-foot checks. Its phase waits on that guarded arrival fact; no second distance condition can bypass it. Native `Default INT` releases the mod's overlap lock and `Default RET` restores it for the same suspended scene. Neither grants completion or starts a replacement. Test/recovery helpers preserve entered, suspended and completed scenes.

## Sun ending

The Sun ending stays vanilla (decided on 2 November 2026). The earlier Sun hand-off, a copy of `q203_02d_panam.scene` with one added fact node and a coordinator phase, is no longer shipped. The game loads mod archives alphabetically and the first archive that contains a file wins, so Non-Canon Romances Enhanced's copy of the same scene (`#NonCanonRomancesEnhanced.archive`) always shadowed ours anyway. The coordinator template is still converted during the build, because the Tower coordinator is generated from it.

## Tower injection

The Tower route uses:

- `q307_03a_friends_holocall.scene` for the unanswered Panam voicemail setup.
- The unchanged `q307_ending_board.questphase`, with a narrowly scoped replacement of `q307_ending_03_mitch.scene` for romanced V when enabled. It retains the original section and all original scene tables, and selects an added section with four new recordings and matching Mitch facial clips. Both paths use the native staging and cleanup. Unromanced V and the disabled feature select the original call.
- A new custom phase registered once at `base\quest\cyberpunk2077.quest`. It waits for the explicit continuation choice `phe_tower_continue>0` and the earned romance `sq027_panam_lover>0`, then sets `phe_tower_followup_ready=1`. The continuation choice requires a matching local completion receipt from the actual Tower ending and credits. Registering the phase once prevents duplicate future messages or scenes when multiple expansion roots are active.

Only the Mitch call scene and its call-specific English facial bank replace native ending resources. The bank preserves all six original clips and adds four; the native lipmap remains unchanged. Its custom audio uses Audioware scene dialogue registration and one automatic holocall filter; genuine silent Wwise resources provide native speech clocks. The ending board and cleanup phase remain untouched. The later reconciliation phase is registered separately through ArchiveXL.

The Tower coordinator activates `contacts/panam/phe_tower_reconciliation`. The thread acknowledges Mitch's corrected explanation of the coma and surgery. V's explicit reconciliation response unlocks Panam's reply and sets `phe_panam_reconciled=1`.

A separate `tower_reunion_quest.questphase` waits for `phe_panam_reconciled>0` and `phe_tower_followup_ready>0`. It activates the unique minor quest `quests/main_quest/prologue/phe_tower_reunion`, its `meet_panam` phase, and the objective `meet_panam_at_camp`. The objective map pin uses the vanilla `#sq027_09_sm_new_camp_wakeup` marker. It does not reuse Encore's quest IDs, safehouse marker, or Kerry-villa scene location.

The native distance condition cannot measure this marker as an entity. `PHETowerArrival.reds` instead measures V against its observed position (1792.96, 2248.63, 180.15), requires three consecutive free on-foot checks within 3.5 metres and confirms that the owned companion has yielded before setting `phe_tower_reunion_arrived=1`. The arrival phase waits only for that guarded fact. The reunion scene copies the vanilla scene to a new path, so `scripts\build-lipmap.ps1` writes a one-entry lip-sync map keyed to the FNV-1a 64 hash of `panam_happy_ending\scenes\tower_reunion.scene`, which ArchiveXL merges into the English lip-sync map.

The arrival phase hides the camp pin after the guarded fact succeeds. It uses mod-owned quest-state gates after the upstream route coordinator has established romance eligibility. The scene phase runs `panam_happy_ending\scenes\tower_reunion.scene` at the original marker. Normal exit completes the objective and quest, clears the overlap lock and records `phe_tower_reunion_scene_done=1`. Native interruption releases the lock; return restores it for the same suspended scene without granting completion or starting another scene.

The playable scene uses the source scene's native English reassurance lines, voice events, lipsync, facial animation, look-at events, idle transitions, and body gestures. The preceding Tower phone thread carries the custom coma/surgery explanation. At camp, Panam promises that she and the Aldecaldos will help V; the player then selects the native Panam/V kiss response or the voiced non-kiss thanks response. The kiss path runs the original parallel dialogue/camera section together with both synchronized actor animations, then restores the normal camera clipping plane. The non-kiss path continues through Panam's approval, turn, walk, and gameplay transition instead of ending on a frozen conversation pose. Both branches retain the complete native choice lifecycle sockets and converge on the same clean quest completion.

Panam actor 0 uses a scene-owned `spawnDespawn` acquisition with the native `Character.Panam` record, the unique runtime name `phe_tower_reunion_panam`, and the new-camp scene marker. Her appearance is prefetched and forced visible for the scene. The scene despawns this temporary actor on exit. It never depends on `#panam`, `panam_default_on`, or a persistent Panam placement controlled by Encore, date, or romance-enhancement mods.

For development saves, the packaged CET helper exposes `GetMod("PanamHappyEnding").StartTower()` to start the complete quest with one command. `GetMod("PanamHappyEnding").StartTowerScene()` recovers an already-consumed alpha arrival watcher in the same game session, and `GetMod("PanamHappyEnding").Status()` prints the full Tower fact chain. These helpers are not used by the production ending trigger.

## Shared epilogue

The epilogue "The Open Road" is driven by `PHEEpilogue.reds`, which is ticked once per second by the companion system. A new run starts only after the Tower reunion scene (`phe_tower_reunion_scene_done`). Its stage lives in `phe_epilogue_stage` with the start day and hour in `phe_epilogue_stage_day` and `phe_epilogue_stage_hour`, so it survives saving and loading.

1. Leave: the objective asks V to rest at the camp, and the stage ends at the next 06:00 of game time.
2. Rehab: one text from Panam per game day for three days. The last one confirms that the Relic is gone and the damage is stable.
3. Camp welcome: after dark (20:00 to 04:00) and within 5 m of the west meeting point, the welcome stage ends. If Panam is available as a companion, she speaks a welcome line through the voice system.
4. Commitment: V stays at the west meeting point with the selected companion Panam. After five free on-foot checks with her nearby, the conversation starts. `phe_commitment_fire` holds 1 plus the next line's index and advances only after confirmed, completed playback. Interrupted lines retain their index. Refused lines retry after 30 seconds. New indexed Panam lines wait for native presentation support; the active line may retain its own actor lease. Moving beyond 8 m of the meeting point pauses the exchange. Hints explain missing companion or gameplay conditions, and the journal pin marks the meeting point.
5. Done: `phe_married=1` and `phe_shared_epilogue_done=1` stay set for good, and Panam sends her closing texts. If necessary, the selected companion provider is asked to bring her back.

The commitment was first built as the native q114_05 "quiet place" scene on the cliff above the camp. Its marker belongs to the q114 world part `#q114_pr_no_01_community`, which the game only loads while a q114 phase lists it in `phasePrefabs`. Even when a nested phase listed that part, the scene never spawned Panam, so after three attempts in game on 1 November 2026 the cliff scene was removed. Validation now fails if any commitment scene or phase ships again. A save made with that build still holding its facts gets a one-time cleanup: the facts and the scene lock are cleared, and the scene's slow breathing and closed-eyes effects are removed from V. `GetMod("PanamHappyEnding").EpilogueFallback()` finishes stage 4 without her lines when she cannot be with V.

Journal entries and texts are defined in `source\epilogue\epilogue.json` and merged into the journal and localization templates by `scripts\build-epilogue-journal.py`, using the primary key ranges `4881732004000` and `4881732005000`. English localization is registered only under `en-us`, and nothing reuses Encore's `panam_continued` resources.

The switches `towerArrival`, `epilogue` and `rejoinAfterCommitment` turn the Tower arrival check, the whole epilogue and the companion return off separately.

## Partner layer

From the night in the Basilisk on (`sq027_panam_lover`, only ever read) or once married (`phe_married`), Panam is V's partner. `PHEPartner.IsPartner` decides this for all partner features.

Field talk lives in `PHECompanion.reds` and only runs while the selected companion Panam is within 25 m of V and out of combat. Every line belongs to a situation: a reunion line instead of the greeting after more than 30 minutes apart, a road line after 30 seconds of driving and at most every four minutes, a morning line the first time together between 06:00 and 10:00 and a night line between 22:00 and 03:00 once per game day, an after-fight line at the end of every other fight, a worried line after 10 seconds below half health outside a fight, and a quiet line after two minutes together and five minutes without any line. Married, every other quiet line is a married line. No line depends on a random chance.

`PHEPartner.reds` covers time apart and evenings. While she has not been with V for 20 minutes, she sends the next text of the thread `phe_partner_texts`, at most once per game day between 09:00 and 22:00 (`phe_partner_text_index`, `phe_partner_text_day`). Texts whose id contains `invite` open an invitation for that evening (`phe_evening_invite_day`) and activate the objective of the quest "Evenings with Panam" with a pin at the west meeting point. Between 19:00 and 04:00, once V stands within 5 m of that point for five seconds with the selected Panam available nearby, she speaks a welcome line and two quiet or married lines, and the objective succeeds (`phe_evenings_together` counts the evenings). An invitation that passes closes without failing.

The voice catalog now also lists V's recorded lines (`research\voice\v_vo_catalog.json`), and a selection entry marked `"speaker": "v"` is taken from it. The generated bank marks those lines (`PHEVoiceBank.SpokenByV`), and the fire conversation speaks them from V's own position.

The switches `partnerTalk`, `partnerTexts` and `partnerEvenings` turn the three parts off separately.

## Relationship model

`PHERelationship.reds` keeps one model of how Panam feels about V, behind the switch `moods`. The stage comes from facts the mod only reads: lovers from `sq027_panam_lover`, partners after the Tower reunion, married from `phe_married`. Closeness (`phe_closeness`, stored as value + 1, starting at 60) rises by 1 per quarter hour together, 5 per evening, 3 per morning after, 2 per job together and 8 for a make-up evening, and falls by 5 for a missed invitation and 10 for three game days without seeing her. Her mood (`phe_mood`: calm, happy, worried, annoyed, angry, hurt) fades back to calm at the game minute in `phe_mood_until`. Angry and hurt stay while a grudge is open.

A grudge (`phe_grudge_missed`, `phe_grudge_absence`, and from batch 7 `phe_grudge_joytoy` and `phe_grudge_rival`) holds the game day it started. With the texts switch on, it sends the next text of its own thread between 09:00 and 22:00, the most serious grudge first, each thread with its own pending flag. While any grudge is open she invites V to the camp once a game day, also after a thread has run out, so making up is always possible. Missing one of these invitations does not start a new grudge. The evening at the camp is the make-up: she greets V coldly, V apologises with his own recorded line, she answers, and the usual evening conversation follows. When it ends, every grudge is cleared, she is happy for 12 game hours, and the next morning she sends a text of the thread `phe_mood_makeup`.

While she is annoyed, angry or hurt, `PHERelationship.Filter` turns her tender categories into `cold`, greetings into `cold_greeting`, after-fight and job lines into plain fight-end lines, and drops invitations to celebrate. Her sweet texts wait, she does not suggest celebrating, and `PHERomance` empties the kiss, hold and hug routines, which hides them from the Night City Allies menu until she is warm again. Closeness sets how often she starts a quiet line: every 10 minutes below 30, every 4 minutes from 80, otherwise every 5.

## Jealousy and anger

`PHEEvents.reds` detects what V does, behind the switch `jealousy`, and only once V and Panam are together. A paid joytoy is the blueline payment of one of the game's four joytoys (`EconomicAssignment.cheap_female_prostitute`, `cheap_male_prostitute`, `expensive_female_prostitute`, `expensive_male_prostitute`), read in a wrap of `PaymentConditionTypeBase.ExecuteBluelineAction`. The dolls of Automatic Love pay through the quest's own assignment, so they never count. Another romance is a change of one of its milestone facts (Kerry's kiss and his boat scene, and the same scenes for Judy and River; the 2.0 "slept with" counters are left out because the game might set them from earlier history), watched with fact listeners that are registered for each new player and removed when the player goes away. Meredith Stout's story quest is left out. Killing a civilian or police officer is read in a wrap of `ScriptedPuppet.OnKillRewardEvent` for kills the game credits to V. A non-lethal takedown never counts, gangers are never civilians, the game's `DoNotTriggerPrevention` tag is respected, and a police kill only counts if V is wanted within five seconds, which leaves out quest fights.

A joytoy starts the grudge `phe_grudge_joytoy` (angry, closeness minus 15) and another romance `phe_grudge_rival` (angry, closeness minus 10). Each sends the next text of its thread (`phe_mood_joytoy`, `phe_mood_rival`), which tells V plainly not to do it again and invites V to the camp to talk it out. If she is with V at the moment, she says one of her `jealous` lines at once. A civilian or police kill with her along gets one of her `violence` lines, and a second within ten minutes makes her angry for six game hours without a grudge.

## Everyday talk and gifts

`PHEDirector.reds` picks the pool of each quiet line, behind the switch `everydayTalk`. The pools are hand-picked recorded lines that stand on their own outside their quests (categories starting with `dir_` in the selection), chosen from a filtered list of her 2,174 lines that leaves out names, places and quest objects. The turns go in order, with no chance involved: her quiet lines, the place (`dir_camp` within 80 m of the camp marker, `dir_badlands` from the game's district record, `dir_city` otherwise), the moment (`dir_storm` while it rains, `dir_tired` from 23:00 to 04:00, `dir_tease` otherwise), and her married lines once married. In a fight that has run for 15 seconds she swears and taunts (`combat_bark`, at most every 40 seconds). When V starts driving she says a word (`drive_start`), and in the rain she warns about the storm instead of a road line. When V stands still for 90 seconds in the daytime away from the camp, she nudges him (`dir_nudge`, at most every 20 minutes).

The automatic city, Badlands, camp and teasing pools retain complete standalone remarks. They exclude replies to unheard words, unfinished story openings, assumed seating or group targets, family invitations after an established commitment, and unobserved departure, route, storm or car claims. These are content-selection limits; they do not infer those events from location alone.

Behind the switch `gifts`, once a game day (`phe_gift_day`) after 45 minutes together, she says "Now come here! I have a surprise for you!", the game gives V one of the nomad items in turn (her own `Items.PanamFood1`, then the clan's food, drinks and liquor, counted in `phe_gifts_given`), and she follows with a remark about the food or a toast. While she is cold there are no gifts and no teasing.

## Nights together

Behind the switch `homeNights`, the native bed popup's confirmation and completed clock advance establish a shared sleep with the same NCA companion within 12 metres. The observer remains effective when a time-skip replacement bypasses `Apply`; its lifecycle and rejection controls are described under Native bed sleep below. Closeness rises by 3, and she is happy for six game hours if she was calm. A morning wake between 05:00 and noon queues a conversation, which waits for normal gameplay and yields to native hangouts, calls and other scenes. A night together does not end a grudge, and while she is cold there is no morning talk.

## The owner's voice pack

Lines the game never recorded come from the owner's voice pack in `source\voice\pack` (OGG files and `pack.json`, ids `phe_new_*`). The voice bank build takes them from there instead of the game archives, and `-ReuseExport` rebuilds the bank without exporting the game audio again. Lines with a husband and a wife take get the usual `_m` entry for male V. Behind the switch `packLines`, `PHEVoice.Usable` leaves every pack line out wherever lines are played. Married, every other line of a situation (morning, night, reunion, after a fight, fight start and end, job done, the road) comes from its married pack category (`PHECompanion.MarriedVariant`), the evening adds her married lines and every other evening the love lines, the morning conversation starts with waking up together, and the fire conversation ends with the vow and "I love you". The table in `docs\new-voice-lines.md` lists where each line plays.

## Body language and romance animations

Partner conversation discovery starts with the authoritative NCA companion and deduplicates other nearby targeting results by entity ID. A conversation pins its chosen speaker, and voice playback retains that exact actor instead of redirecting to a closer Panam. Ambient lines still use their nearest-speaker selection. A native hangout can own a separate Panam; the project yields to that activity rather than merging or removing its actor.

Out of combat, she turns her head and shoulders towards V for the length of her line (`PHEVoice.FaceV`, switch `faceV`). The look-at is the game's own `LookAtAddEvent`, separate from Night City Allies' reaction look-at, and it is removed at the end of the line, when a line fails, and before the next line starts. In a vehicle only her head turns.

Night City Allies' romance routines are generic for every female companion: its kiss is a "woman leans against a wall" clip, and its "hold hand" is So Mi's Phantom Liberty clip. Only with the switch `experimentalRomanceAnimations` on (off by default since 3 November 2026, because in game the kiss and hug clips turned out to be made for other poses and the hold is a pointing gesture), `PHERomance` changes those routines in memory, never in Night City Allies' files: "Kiss" plays her kiss from the camp wake-up (sq027_09) and ends after V's part, "Hold hand" becomes "Hold her close" with V's arm around her from the camping night (sq027_04a, played three times, about 19 seconds), and a new "Hug" plays her goodbye hug from the camp. The clips are already in Night City Allies' workspot. The placements come from the scenes' data and can be tuned in game with `RomanceOffset`. The owner uses Night City Allies only for Panam, so another female companion would get the same clips. Turning the switch off puts the original clips back. A method wrap of Night City Allies' `NpcHandle` would have limited the change to Panam, but Redscript could not resolve the class from this mod in three attempts.

## Paired scenes and companion ownership

The kiss, hug, greeting, and standing hand-holding use the project's own native scene. Both actors keep the verified scene-local animation placement and camera transitions. The standing hand-holding pair is retargeted for male V.

Panam is acquired with `findInWorld` through `phe_affection_borrowed_companion`, a tag registered by Codeware on the original NCA-managed entity. Her scene spawn configuration is disabled. The controller records the original NCA handle and entity ID, pauses its behavior, verifies native scene ownership before playback, and resumes that same handle only after native ownership releases it. Normal completion creates no actor and performs no return teleport.

The CET bridge protects that exact handle during NCA's Boolean `DespawnAll` overload. It isolates the handle from the native array, calls the original cleanup for the remaining companions, then reinserts the original handle into the fresh array. The installed RTTI exposes the properties as `npcs` and `behaviorPaused`; their native values are checked before borrowing. Native reference equality, native membership queries, and a restoration epoch guard the operation. Deferred dismissals execute after scene release and are discarded across save restoration or handle replacement.

Each restored game session first runs an automatic acquisition/release check with request kind 5. That route has no animation, fade-out, or player-tier change. Affection remains disabled unless acquisition, normal completion, and return of the same live entity are all confirmed. Failure refuses playback and records the reason. The automatic check passed in two game sessions, followed by all four normal affection scenes in each. The second run sampled native identity and scene ownership during playback and confirmed the original entity, handle, squad membership and resumed behavior after every scene. No actor root-position step was measured at scene release. This verifies the normal ownership path, rather than every possible interruption or clothing configuration.

Own cancellation after playback has started uses a distinct native scene exit. It cuts only the active paired section, runs player handback events, and restores Tier1 inside that still-active scene before phase cleanup. The phase keeps request/go latched until that exit, and canceled moments do not increment completion. Pre-playback cancellation and the no-animation probe can still be cut immediately. External quest interruption does not force a gameplay tier or fade over the incoming scene. The CET body and menu leases remain held until native cleanup and companion return finish. The new cancellation route passes graph checks. Native tests confirmed that canceling the hug and hand-holding restored Tier1 and the original companion handle, with no completion increment; a fresh kiss then completed successfully. External quest interruption and every cancellation timing remain outside that live coverage.

The four paired animation/camera payloads are preserved. Interrupted saves can recover a genuinely absent persisted squad companion through NCA, separately from normal same-actor completion. Body visibility and NCA menu suppression remain named, bounded leases. Standing hand-holding is supported; continuous walking hand-in-hand remains unimplemented.

## Intimacy system

- Kissing and ordinary affectionate interactions unlock only after `phe_panam_reconciled=1`.
- Adult intimate scenes require an explicit opt-in preference and a clear in-game confirmation. Romance-focused play remains the default.
- Every custom scene uses this mod's own quest, scene, and workspot identifiers. It must not replace `mq055`, the default Panam-date scenes, or a scene of another installed romance mod.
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

### Partner dialogue context

Standalone conversation discovery resolves only the exact owned companion within the requested distance. The legacy NCA path checks its authoritative companion before nearby targeting results with entity-ID deduplication. This also serves conversations after affection, where targeting alone can miss a companion standing beside V.

Automatic affection replies use complete responses appropriate after contact: three voice-pack plans or two native standalone responses when the pack is disabled. They wait 90 seconds between automatic starts and avoid repeating the last completed choice. Interrupted plans do not count as completed choices. Clock-only morning/night chatter and shared-ride/quiet pools avoid claiming unobserved sleep, nightmares, terrain, or earlier dialogue. Shared-ride timing starts when both actors occupy the same vehicle.

The commitment starts within 5 m of the west meeting point and pauses beyond 8 m, with Panam nearby and V in free on-foot gameplay. Losing that context cancels only the commitment controller's own active voice request. Its persisted line index does not advance on interrupted audio, allowing the same line to play again when the context is valid again.

### Conversation animation

Standing partner conversations use a separate Tier1 scene that borrows the selected provider's existing Panam. It does not spawn an actor, reposition Panam, change V's camera, fade the screen or enter a cinematic player tier. Short native standing gestures accompany selected lines. With presentation enabled, indexed Panam lines wait in unsupported contexts instead of falling back to unanimated audio from another actor.

The same catalog covers Panam's commitment, voiced epilogue, typed job reactions, ordinary greetings, morning/night/reunion lines and their married or cold replacements. Its 123 logical entries use 127 measured facial clips, including separate gender takes, and retain the 30 original clips required by the copied native scene. V's replies still come from V. The commitment controller permits only its matching active voice request to continue through its own actor lease; external activities and other gameplay restrictions still interrupt it. Its opening uses standing-compatible recordings, while the remaining sequence and vows are preserved.

Quiet on-foot greetings and morning/night/reunion lines wait for sampled stationary context before borrowing the exact supplied companion. Quiet moments, city/Badlands/camp suggestions, teasing, tired/nudge reactions, married remarks and stealth-start recordings also have measured facial clips. These field reactions use the standing performance only when both actors are already stationary and ready; urgent moving, combat and vehicle reactions retain immediate audio without borrowing or stopping Panam. Deferral does not spend a greeting attempt or suppress unrelated field reactions. Moving away or changing the companion during an ambient performance cancels its audio and requests normal native release. Disabling native presentation retains ordinary audio. This does not provide facial animation while walking, driving or fighting.

Voice outcomes retain a bounded request history, so a later reaction cannot overwrite a conversation's unconsumed result. Player detach/load clears owned playback, subtitles and look-at requests; stale subtitle callbacks match their request before hiding anything. Optional epilogue queues retain the current line until its playback outcome and scene release, with bounded retries on failure. Evening appointments keep their accepted invitation day across the 04:00 boundary. Morning and shared-sleep rewards each count once per relevant day, including a morning completed at home before returning to camp.

The complete 22-line commitment passed both a presentation rehearsal and the actual epilogue controller in game. The controller completed its objectives, delivered the closing texts and set the permanent married state without the manual fallback. The epilogue's existing test helpers shortened the waiting periods; this verifies its progression and actor lifecycle, not a complete Tower ending playthrough. All three optional epilogue recordings also reached confirmed playback through the native presentation.

Each catalog entry connects a localization ID, measured facial animation, subtitle, silent native voice resource and duration. The native dialogue event drives Panam's facial animation. Its onset fact starts the original controlled Audioware recording, whose advancing playhead is checked separately. The onset comparison is a scheduling diagnostic, not proof that every phoneme is visually synchronized.

Silent native voice resources use encoded Wwise Vorbis with a mono 24 kHz sample clock. An ordinary PCM WAV renamed `.wem` is rejected. The generator checks each variant's exact sample count and the committed asset manifest before reuse. New or changed assets require the explicitly configured, checksum-pinned offline `wav2wem v0.1` authoring tool through `PHE_WEM_ENCODER`; the build never downloads it or installs it with the game. Facial curves and the audible Audioware recordings remain unchanged by encoding the silent clock.

After replacing the invalid PCM placeholders, a cold-load check observed changing mouth shapes during the real bar invitation and its authored closing reply. Both lines used native dialogue presentation on the same companion, with independently confirmed audible playback and normal release. All 127 silent resources also decoded independently with their expected native sample clocks. These sampled observations do not establish phoneme-perfect timing across the catalog or add lip movement to the immediate moving/combat/vehicle audio route.

Scene tables retain their original entries. Screenplay references encode their table slot above the low byte; new entries preserve the native low byte and use their actual appended slot. Validation resolves every reference against the serialized line table. The facial bank also retains the native Panam clips needed by the copied scene's original lines.

Affection and dialogue share one exclusive companion lease. Native ownership must end before the original handle resumes its behavior. Combat, leaving speaking range, an incoming scene or audio failure cancels the owned line and requests native release. Deferred NCA removal preserves permanent dismissal over later temporary cleanup and never targets a replacement handle after restoration.

In-game verification includes visible mouth and arm movement on a custom partner line, a replay after distance interruption, normal return of the same actor, and head/eye tracking after a small sidestep. A simulated sleep event completed the full morning exchange, V's replies and the journal objective. Separate real-bed tests verified native sleep detection, cancellation and menu-Wait rejection. These sampled checks do not establish every line's visual timing, an unblocked apartment morning conversation, clothing fit or interaction with every installed mod.

### Native bed sleep

Bed detection observes the initialized native popup, its confirmation, the shared time-skip animation and successful close. It does not depend on the `Apply` wrapper chain, which an installed time-skip replacement bypasses. Each popup records the exact nearby NCA actor before confirmation and revalidates that identity before completion. It measures the actual absolute clock advance and consumes the observation before the close callback can reenter it. Cancellation, ordinary menu waiting, insufficient clock advance or a changed companion grants no shared-sleep credit. Completed sleep uses the actual wake time when queuing a morning conversation.

A native H10 bed sleep granted one night-together gain. A canceled bed popup and a separate three-hour menu Wait granted none. The native hangout still owned the apartment afterward, so project morning speech correctly remained suppressed. Those checks verify the bed integration with the inspected time-skip mods, not every third-party popup or the entire apartment companionship flow.

### Shared job observation

`PHEJobs` observes active journal entries every two simulation seconds while the living NCA companion is within 25 metres and outside a native scene. It enumerates active entries without the native quest-distance filter, then checks active objective distances with at most 32 journal nodes and six levels per eligible quest. Distances use the objective's actual world mappin positions, capped at 16 per objective, with the journal's cached distance as a fallback. The native distance-filter query was removed after a reproducible watchdog stall; unfiltered enumeration and the explicit-position path subsequently ran in game without that stall. One scanner completion has native coverage; gig and story completion triggers still require separate verification.

Gigs use the native `StreetStory` type and journal-based NCPD jobs use `Contract`. Ordinary scanner activities can instead be `JournalPointOfInterestMappin` entries with no linked quest. Those use the native minimap's scanner-variant whitelist and their saved mappin phase. An active nearby marker must match a successfully read incomplete saved state before it can establish participation. The observer then polls only witnessed hashes for an actual `CompletedPhase` transition. A failed saved-state query grants no credit, even though the enum's completed value is zero. Marker disappearance alone does not count.

An eligible linked quest owns its receipt and completion callback so a scanner marker cannot reward the same job twice. Linked quests still need an objective distance; a markerless linked objective can therefore miss participation. Other story quests receive no generic success praise. The single positive story whitelist is the recovered Badlands Delamain cab, additionally requiring its native successful-recovery fact. Main quests, arbitrary side quests, cyberpsychos and project-owned quests are excluded.

Credit requires the same companion to have been observed near an active objective or scanner marker for six seconds, or near it while V was in combat. Observation continues when combat pauses a conversation. This is proximity evidence, not proof Panam performed an objective. Earned quest evidence can survive a markerless exit or call for up to three minutes while the same actor remains nearby and V stays within 120 metres of the observed site. Completion requires fresh evidence and writes only a project-owned receipt, preventing duplicate rewards after reload. Observed scanner completion retires its witness even when Panam is absent or otherwise ineligible. Arriving after success grants no credit.

Accepted completions queue a typed recorded reaction for up to two minutes so phone calls and other speech can finish. Existing relationship gains and every-third-job invitations remain in use. Five typed reply animations passed a separate playback rehearsal. A genuine GangWatch Assault in Progress evidence-container interaction subsequently produced one shared-job increment, a relationship gain, confirmed playback of a typed NCPD reply and native release of the same actor. Saving and reloading retained its receipt without another increment or repeated cue. A separate run of the same activity retained earned participation across roughly 42 seconds in the ordinary pause menu, then rewarded normal collection once and played another typed response. This covers one scanner activity and that pause route, rather than every scanner variant, gig, story quest or interruption.

Completion traces record the journal entry, observation age and duration, actor identity and range, scene ownership, praise eligibility, phase/variant, receipt and queue size. An uncredited completion was also observed without a captured rejection snapshot. Its cause remains unresolved; the successful runs used unchanged eligibility guards. The stationary pause control preserved the original participation record, so these results do not justify a pause-timing repair or relaxed credit rules.


### Shared plans

`PHEActivities` stores one accepted home, raid, date or queued conversation plan. Dialogue advances its persisted cursor only after the matching completed voice outcome and native release. The actor ID and request sequence remain exact across retries. Cancellation changes only project state and cancels only the plan's voice request. Existing native jobs, beds and third-party activity tables are never rewritten.

Home recognition uses the exact installed native H10 room outline and its fresh world transform through `PHEHomeArea`, rather than the cached prevention district. An explicit evening choice is available when no camp invitation competes. The accepted night remains valid from 19:00 through 04:00 across midnight. A home talk cannot continue in the street. Its completed evening is counted once; the separate sleep objective requires the existing real-bed confirmation observer. Morning completion can acknowledge either the completed project conversation or a witnessed native Panam wake animation after the real sleep, with the exact living recorded sleeper nearby. A native wake acknowledgment does not award an unheard project conversation. The journal describes waking together. Camp and apartment residents retain native ownership.

Raid selection inspects real active unfinished Outpost/GangWatch combat POIs within three kilometres. It retains the native journal hash, variant and world position. Preparation waits until the accepted night; the owned marker then identifies the actual activity. The existing observer must confirm completion with the same companion's participation. Its callback is delivered before terminal-state reconciliation, preventing the faster plan tick from cancelling a valid completion. Generic job rewards may be switched off independently; raid observation still runs. Celebration requires partner evenings and completes through the ordinary camp conversation. Time, proximity alone and pre-existing completion never grant a raid reward.

Quest commentary additionally observes only the currently tracked main/side objective, with a bounded parent walk and an independent 32-node distance budget. It does not enumerate all story objectives or change their facts. Arrival speech requires unexpired same-actor participation at an active nearby objective and does not start after observed combat. A completed/abandoned receipt prevents repeat attempts. Arrival dialogue rechecks native state and location while running; it grants no story-completion reward.

The optional date bridge calls only the supported provider's public `sendMessageAndReact` booking method. The standalone actor must first complete its offscreen native suspension. Provider-selected Beach, Shootingrange or Autofix activities retain their own scenes, timers, messages and actors. Confirmed booking completes only the booking objective. Provider inactivity cannot prove a successful date, so no date-success reward is awarded. Missing or malformed provider state is unknown, not idle. A seen activity retains its reservation through stale status, opt-out and cancellation until a fresh idle observation; the CET window provides explicit recovery only after native free-gameplay and actor checks. No provider table or file is patched. This is an integration, not an independent date replacement.

Native visits can also suspend an eligible waiting actor. Its exact wait receipt and mode survive. Same-ID re-enable rearms a fresh native correction before snapshots or Hold, clearing old action/weak-actor/tick/time confirmation state. A suspended save does not issue movement until native ownership has ended; both hidden endpoints and the original safety checks still apply. Combat guards prevent new borrowing, yielding or role reassignment while either actor is fighting.

The delivered Tower recordings are queued only on a newly observed reunion-completion edge, never on an already completed save. They wait for the original visible companion's return and use the ordinary partner presentation. Their cursor persists; failed attempts are bounded and never modify the proven reunion graph. The raid recordings use the accepted raid-preparation plan. Existing catalog indices and clip data are preserved.

Automatic dialogue pools exclude unmatched answers, unfinished sentences, unobserved drinking/expiry claims, explosion-specific praise, unstaged gatherings and weather/vehicle claims unsupported by the observed context. Gift receipts commit only after the item grant succeeds. Field lines can be blocked persistently with `GetMod("PanamHappyEnding").BlockLine("STRING_ID")` and restored with `UnblockLine`. This affects spontaneous selection without breaking authored conversation sequences.

### Supplies and concern texts

`PHEHomeLife` adds two independent features without borrowing actors. A fresh CET presence heartbeat defers supplies to `panam_gift_mod` and wanted responses to `dedra_wanted_mod`. An exception, missing helper or expired heartbeat cannot authorize a takeover. The corresponding settings and the partner-text switch still apply.

The `Stash.OnOpenStash` wrapper records free gameplay before calling the native handler, then verifies that native `StorageUserData.storageObject` matches the exact opened stash. Only successful `GiveItem` commits the saved delivery count, next due time and pending message. The first delivery waits two game days after partner initialization; subsequent deliveries wait three days. Delivery adds one existing nomad food/drink item to that native stash. It creates no mail props, map pins or reward scenes and changes no existing stash items. A cold relationship defers the delivery. Its phone message waits until the stash UI and other protected activity have closed. This supports the native home/camp stash class rather than vehicle trunks.

Concern observes a new wanted-state edge after loading has settled. It waits until that pursuit has lasted eight simulated seconds and reached at least two stars, then records a bounded pending message while Panam is apart. A still-enabled Follow intent counts as travelling together even if the actor is temporarily far away. Nearby residents and reunion are rechecked before sending. Existing heat in a loaded save, feature opt-in midway through a pursuit and another installed provider do not become new incidents. Pending concern expires after three game hours and the incident cooldown lasts a game day. There is no relationship reward or penalty from sending a text. Both features use eight project-owned authored messages, with independent localization ranges; no native phone or quest facts are changed.


### Independent dates

Owned kinds `out_beach` and `out_bar` have separate travel, arrival, activity and closing phases. They never reserve a foreign scene actor. Their saved venue, exact companion ID, dialogue cursor and activity evidence survive loading. Participation requires both actors at the venue, proximity, free gameplay and no combat or vehicle; walking does not block coast participation. The coast plan additionally requires an observed completed kiss, hug or hold and exact same-actor native return at the venue; a timer alone cannot complete it. Stationary readiness still gates dialogue. Plans expire after two game days and cancellation changes only project state. Completion follows the matching closing-dialogue token, rather than provider inactivity or elapsed time alone.

The bar observes completed native `ConsumeAction` for Drink/Alcohol-tagged items executed by the player. It does not insert a drink, charge money or invent Panam's drinking animation.

The bar venue uses the walkable El Coyote interior near its stairs. Target practice, its menu action, generator, target resource and global hit observer have been removed. A retained journal descriptor allows old `out_range` saves to hide their objective. Once the dynamic entity system is ready, the controller clears only managed entities with the project's retired target tag and cancels the matching saved conversation token. It awards no date credit and changes no native quest facts.

Gameplay checks completed the bar through native drink consumption, its closing exchange, journal objective and single relationship credit, then released the same companion. The bar check observed V's drinking animation; it does not establish a paired drinking performance for Panam.

### Private time and fitting

Owned kind `private` plays its invitation before offering a separate choice to stay. Consent is transient and exact-actor scoped. Kind6 enters through the established CET preflight and companion lease. It reuses the clothed paired kiss, a three-second implied private interval and explicit reveal/camera/unmount/Tier1 handback, below the existing watchdog. Its owned aborts reveal before native handback. The phase separately detects an external interruption while `phe_affection_private_black` is set, reveals and clears project flags without changing the incoming scene's tier. Saved active-intimacy flags clear only after restored native actor ownership releases. Completion waits for successful same-actor return and the closing conversation. It never fabricates real-bed sleep or advances the clock.

An H10 plan awaiting real sleep can be suspended for private time. Its original home day and actor are saved independently; completion or cancellation restores the sleep phase under a new sequence. The existing evening reward and bed objective are retained. Successful dates can queue one of four authored private invitations for a later quiet moment apart; ordinary cooldown and text settings apply.

Male hand fitting uses constrained finger CCD with fixed bone lengths and knuckle anchors. Pre-contact wrist clearance eases out completely before the native contact window. The player control rig is authored afterwards, and compiled/decoded checks still constrain native palm vectors, actor motion and camera. Geometric estimates against installed static clothing are diagnostic, not a simulation of secondary cloth or a guarantee for arbitrary body/outfit replacements. Paired-scene preflight additionally overlaps a body-sized box against native Static and Vehicle groups, both before requesting and before allowing playback. Native binding probes retain their original no-placement path.
