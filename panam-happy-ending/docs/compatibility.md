# Installed-mod compatibility

Last installed-stack audit: 15 November 2026. The updated collection removed Night City Allies. It remains removed; the project now includes a standalone companion provider. Full package validation, updated-stack compilation and scoped native game tests passed.

Standalone tests covered the original actor through four affection handoffs, a stationary wait followed by a bounded 8 m catch-up, explicit dismissal/rejoin, physical menu navigation/confirmation, gaze-away withdrawal and cold-save actor persistence. A blocked forward arrival used an alternate walkable point after repair. Sampled scene frames showed contact and no duplicate; these are not continuous clipping or lip-motion measurements. Audioware playheads and native dialogue timing were confirmed for partner replies.

Loading checks confirmed that the restored actor remains unborrowed through tier zero. The binding probe begins in free tier one, and a subsequent hug and voiced reply release normally. Stopped-car checks confirmed boarding the owned Shion's front passenger seat, retaining that seat after repeated Follow, automatically leaving after V unmounts and resuming native following without another command. Player entry/exit used native test setup APIs; one setup left V on the car roof, so normal player exit and camera transitions are not verified by this result.

A standalone camp evening completed with its journal objective succeeded and the next morning objective active. A deliberately simulated sleep receipt survived saving/loading, then its morning conversation completed once and closed the quest. All 22 commitment lines and the epilogue controller completed with shortened waiting periods, earning the married and completed facts normally. These tests do not establish real bed sleep or a complete Tower ending playthrough. Road driving/combat, a gig, native foreground-prompt coexistence and complete apartment coordination also remain open.

Waiting-position preservation defaults on. One cold-load test restored the original actor to its separately recorded point and facing on the first observed resumed AI update. The native action released after pose confirmation, and the point remained stable before an ordinary Follow command was accepted. A subsequent fresh wait-point save/reload within the same running game also passed with the original actor, recorded facing and completed pose confirmation with no pending restore. This fresh reload already matched its saved pose and does not demonstrate execution of a corrective movement action. Native-activity suspension, the shifted journal markers and a complete Tower handoff remain unverified.

The vehicle controller now preserves active boarding and exit transitions, handles V changing cars, and rejects boarding by unavailable actors. Camp arrival and movement share a twelve-metre local foreign-actor radius so a resident at the original camp marker cannot indefinitely block the quiet meeting point. Source review, camp geometry regression checks and installed-stack compilation cover these repairs; the changed vehicle transitions and camp-arrival path have not been retested in game.

The same-actor handoff and four affection hotkeys passed repeated game sessions on 10 November with the earlier NCA provider. Native cancellation, animated partner speech and bed sleep received additional scoped tests on 11 November. Those results verify the retained scene resources and earlier integration; they do not establish the new provider's runtime behavior.

No unconditional launch blocker was found in the audited installation. Compatibility is conditional when another mod is actively directing Panam or V. This was an installed-file and source audit, not a simultaneous gameplay test of every mod combination.

## Verified coverage

- Compared the raw resource hashes of all 89 Panam Happy Ending archive entries against all 745 installed legacy mod archives. No direct resource collision was found, including resources whose names could not be resolved.
- The paired affection animations and timelines retain their established behavior. Unused inherited phone props and the unused holo actor are now explicitly inactive. The Tower reunion disables unused resident actors/props and its camp cleanup branches while preserving native kiss/leave timing and Tier1 release. Partner performance adds facial clips and matching gender resources for everyday and cold responses. These are project-owned resources; no base-game or third-party resource is replaced. The new repairs are covered by file checks and compilation, without a new gameplay test.
- The project uses its own `panam_happy_ending` depot root. It does not replace mq055, default dialogue, Encore, or the base ending scene resources.
- The installed script set passed compilation for this build. Shared Redscript hooks found in the audit use wrappers rather than competing replacements; compilation does not prove every runtime interaction.
- ArchiveXL registers the project's own localization, journal, lip maps and quest phases. The dialogue build adds its own voice and subtitle maps. The installed-set compile passed and a native partner line reached confirmed audio playback and normal actor release; this does not establish every optional content path.
- The four affection hotkeys have distinct, nonzero CET bindings. None shares an identical saved binding with another CET action. This does not rule out a base-game or other input system using the same physical keys.

## Relevant installed mods

| Mod | Finding | Compatibility limit |
| --- | --- | --- |
| Night City Allies | Absent from the updated collection. Standalone control uses a PHE-owned persistent actor and native follower AI. The conditional legacy bridge remains available if NCA is installed separately. | Historical NCA test results apply to that provider only. Both providers require the native binding check before affection. No NCA files are restored or patched. |
| Panam Romanced Enhanced | No direct resource collision with this project. Its changes to default dialogue remain separate from the affection scene. | Separate Panam interactions can still compete for attention if triggered together. |
| Encore and Deceptious Quest Core | No direct resource collision with this project. The reunion uses its own journal and a different scene marker. | Their shared core quest-phase resource is an existing integration overlap, not evidence of a new conflict. |
| Romance Hangouts Enhanced, Hangout Romances, Really Want To Stay At Your House Panam | This project does not replace their mq055 resources. | These mods already share scenes, phases, or journal resources with each other. Their features are not necessarily additive. |
| Go on a Date (Panam) | Reads the installed version's exported beach, shooting and car-repair activity flags. | New project interactions wait during these activities; an active affection scene requests its normal native abort and handback. Other date versions or unexported activities require separate verification. |
| Romance Voicemail | Reads its exported call UI and recognizes its registered three-argument Audioware playback requests. | Project speech waits for the registered recording duration; affection requests its native abort. A recognized request is not proof that the other mod's audio played. Simultaneous playback still requires a live interruption test. |
| Panam Gift | Separate gift prefabs and romance checks. | No direct conflict found in the inspected files; full gameplay combinations were not tested. |
| Panam Conversations Addon and Panam Initiative Addon | Separate quest, journal, and localization resource paths. | Resource isolation is verified; complete quest-state behavior and global localization-key interactions were not exhaustively audited. |
| Panam Privacy | Alters curtains and related world presentation. | No direct actor, animation, or project resource collision found. |
| Panam Enhanced Hyst Body | Replaces Panam's appearance and body/clothing meshes. No project resource collision or replacement rig was found. | Changed mesh proportions can clip in otherwise aligned paired animations. This is a visual-fit risk, not a proven cause of every reported clipping artifact. |
| Panam selfie / Panam photo edit | Share in-game encyclopedia images with each other, not with this project. | Cosmetic overlap; no affection-scene conflict found. |
| Non-Canon Romances Enhanced | Changes original romance/ending resources and provides gender-swapped support. | The project remains male V only and ships no q203 scene. |
| Immersive First Person | The CET bridge takes and releases a named body-suspension lease during affection. | Current source preserves its user toggle and other suspension leases. Visual clipping still requires game observation. |
| Immersive Third Person | The installed version defaults to first person and yields during higher-tier native scenes. | A remembered third-person preference may restore that view after combat. Its API is disabled by default; this project does not enable it or change that mod's settings. Tier-one conversations need separate camera verification. |
| Cazanu Limb Survival | Its inspected story-protection checks explicitly recognize Panam's voice tag. The standalone actor retains the original Character.Panam record. | Source compatibility only; a full combined combat test remains open. |
| Time Skip Wheel Fix and Immersive Timeskip | The inspected wheel fix implements its own normal `Apply` path without forwarding other wrappers. Project sleep detection observes native popup confirmation, shared animation and successful completion instead. | A real H10 bed sleep counted once; bed cancellation and ordinary menu Wait counted zero. This does not repair another mod's own skipped `Apply` hooks or cover every custom popup. |

The experimental NCA romance-animation setting remains off by default. It is an older workspot path, separate from the normal paired-scene bridge. Enabling it changes shared female NCA routines in memory and can affect other female companions.

## Existing third-party resource overlaps

These are overlaps in the installed stack. Panam Happy Ending is not a participant:

- Romance Hangouts Enhanced and Hangout Romances both ship all five mq055 apartment scenes.
- Really Want To Stay At Your House Panam and Romance Hangouts Enhanced both ship `mq055_message_panam.questphase` and `stayatyourhouse_panam.journal`.
- Romance Hangouts Enhanced, Immersive Shower, and TV Volume Control share several apartment interaction scenes. Hangout Romances also shares the original apartment scene.
- Encore and Deceptious Quest Core share `deceptious_quest_07.questphase`. This may be an intentional core/content slot.
- Deceptious Bug Fixes and Panam Romanced Enhanced both ship `saul_default.scene`.
- The two Panam photo mods share in-game encyclopedia textures.

An overlap alone does not prove breakage. The audit identified the resource providers but did not verify the effective native load-order winner or compare every overlapping binary's content.

## Scene and companion ownership

Partner and epilogue conversations retain their provider's selected speaker. An indexed native performance cannot silently fall back to raw audio from an unavailable camp resident. Native phone calls always suppress new project speech. The `activityCompatibility` setting additionally enables supported dates, voicemail checks and nearby native Panam scene/workspot detection. A partial provider report cannot release an observed activity; the Lua bridge retains that state until a complete idle report or confirmed provider removal. If the helper itself stops, native scene and phone guards remain. A pending morning retains its recorded wake context through loading, waits through native activity and expires after that morning without repeating the sleep reward.

A native camp Panam appeared later in a standalone test and was visible behind the conversation actor at the original meeting area. The west meeting point was checked on walkable ground, with the tanker blocking the resident from both the measured resident-facing view and the local conversation view. This covers that observed resident position, not every possible camp activity or camera angle. The shifted markers and the new offscreen native-activity handoff still need their separate runtime checks.

Apartment tests observed a native hangout Panam in bed while NCA's separate companion used an apartment workspot. This build does not merge those actors or dismiss either one. Project speech yielded during the native activity. Complete apartment actor coordination remains open; the same-actor affection results apply to the project's own scenes. Tier 2 alone is not evidence of frozen movement: native bed interaction and walking worked while the apartment scene remained active.

The automatic affection binding probe waits for existing project speech to finish. An interrupted probe retries only after the exact borrowed actor has been released successfully. The latest compatibility build passed all four normal affection returns on clear ground. Successive hand-holding frames showed her gloves contacting V's palms and fingers, with possible minor jacket-cuff overlap. A recognized voicemail request during hand-holding triggered the normal native abort and same-actor return without recording a completed affection. This verifies the project's response to that request, not the other mod's complete phone interaction.

The same-actor update borrows the original NCA-managed Panam through a unique registered tag, with scene spawning disabled. It preserves her original native handle through NCA's scene-tier cleanup and returns behavior control only after native scene ownership ends. Normal completion creates no replacement and performs no return teleport. The automatic check and two complete four-scene runs passed in game. A sampled second run retained the original handle and entity throughout, restored squad behavior after every scene, and recorded no root-position step at native scene release. Joined hands were also visible. Sampling and still frames do not exclude every brief pose or clothing intersection.

The bridge uses CET RTTI access to NCA's handle array and hooks the exact Boolean cleanup overload. A preflight proves native membership changes and restoration before borrowing. A version that removes this property/API or prevents native tag acquisition causes a refusal; the system does not silently fall back to the old actor swap. Other companions keep the original NCA cleanup. Native reference and restoration-epoch checks prevent deferred actions from touching rebuilt handles.

The request guard rejects higher scene tiers, tier-two dialogue ownership, menus, braindances, and another active affection request or return. It does not recognize every Lua-managed date or hangout as a scene. Other mods are not automatically paused, and their own Panam prefabs can coexist with NCA's companion. Avoid starting affection while one of those mods is staging another activity.

The Tower reunion uses `quests/main_quest/prologue/phe_tower_reunion` and `#sq027_09_sm_new_camp_wakeup`, rather than Encore's journal or scene markers. It does not change `panam_default_on`.

## Phone and ending isolation

The project uses its own journal and `contacts/panam/phe_*` message paths. The approved exception to localization isolation is the set of Panam's Tower coma-message text replacements, registered by their existing game keys. Another mod replacing those same keys could compete even if its localization resource has a different path. A complete global localization-key comparison was outside this audit.

The Sun and Star endings remain vanilla. The project must not change `q203_done` or `sq027_panam_lover`; ending-state gameplay compatibility was not retested in this audit.

## Current launch guidance

After installing the same-actor update, its automatic check must confirm that the native scene acquired and released the original NCA entity before affection is enabled. Visual scene testing follows that confirmation. Use ordinary free roam with no other Panam date, hangout, call, or voicemail in progress. Keep the Hyst body replacement's possible contribution to clothing/body clipping separate from actor placement and return timing.

Immersive Third Person was previously disabled at the owner's request and remains outside the active mod loaders. This audit did not disable or alter any other installed mod.

Historical loader observations from July are not evidence of current NCA localization failures. The current audit found no basis to carry that old claim forward as an active compatibility defect.


## Shared-plan additions, 16 November 2026

The new home, raid, tracked-objective commentary and date-booking paths have resource checks, installed-stack compilation and independent source review. A bundled standalone run confirmed the complete raid preparation, including the same actor changing from Wait to Follow. Full raid completion and apartment evening/bed/wake behavior remain unverified. Native home visits retain their resident actor. A waiting owned actor now uses the same offscreen suspension protocol, with a fresh exact-ID wait correction before Hold on return; this extension is also unverified in game. Separately, ordinary fresh-point Wait/save/reload passed on the current build.

The default coast and bar dates are owned by this project and require no external date provider. They use distinct plan kinds so the travelling companion is not suspended by the legacy booking reservation. Target practice is retired; loading an old practice plan cancels it and removes its project-owned target without awarding date credit. External activities still retain priority. The older optional booking path remains available when independent dates are off. Only its supported public booking method is called, after the owned companion has yielded. Unknown or missing provider state retains an existing reservation; a stale heartbeat does not fabricate an idle receipt. Cancelling the project plan never cancels or resets the provider. Its active-to-idle transition is not interpreted as a successful date. Removing the old provider remains a separate acceptance step.

The independent supply and concern-text features poll the exact installed `panam_gift_mod` and `dedra_wanted_mod` identities. Their presence suppresses the corresponding project feature even if that provider has been switched off, preserving the owner's choice. Unknown or stale presence suppresses both takeovers. No provider files, settings, messages, timers or actors are changed. Removing the providers still needs a native takeover test; this build does not remove them. The native Stash wrapper composes with the installed EnhancedCraft wrapper and verifies the exact storage object before adding a supply item. Vehicle-trunk and invisible scene stashes do not use this hook.

The sampled Audioware run warned about its optional emitter-based subtitle propagation. Project playback remained confirmed by advancing playback positions. Raw lines already have project subtitles and presented dialogue has native scene subtitle resources; rendering those captions was not verified in this run. No second caption stream or new emitter-registration lifecycle is introduced to silence the warning.


## Independent dates and private time

Private time has its own scene branch and does not call Encore or alter any apartment quest resource. It requires an explicit invitation and a separate choice to stay. Normal completion, owned aborts and an external interruption during its own short fade have reveal paths; an incoming scene retains its own tier. Completion requires the original actor's successful native return and the closing dialogue. Restored consent cannot start another scene. A suspended H10 evening resumes afterwards without a second evening reward or a fabricated sleep receipt. These paths have generated/serialized graph checks and source review, without a new game run.

The revised hand-holding clips fit male finger reach and give the pre-contact wrists extra clearance from bulky sleeves. The compiled-animation checks retain the native contact vectors and coherent player controls. Static skinned estimates use the installed clothing and native deformation-parent hierarchy, without simulating cloth physics or redistributing clothing assets. Every affection branch also checks its paired body volume against Static and Vehicle collision groups before placement. Universal clipping removal is not established by these checks.

## Companion recovery and camera revision

Native Panam ending quests now suspend the owned companion through one eligibility check. It reads actual active journal identities and native ending facts; it never changes native story completion. Resident coordination uses a wider range than the speech guard, attempts a short walk out of view and suspends only the exact owned actor. A failed saved waiting pose can return to Follow after a bounded wait, once gameplay is safe, without treating the failed placement as successful. These movement and transition changes require native verification.

The kiss uses a mod-owned male animation bank with its camera aimed at Panam's native reference lip midpoint during contact. Body performance, actor motion and native float tracks are retained. Hand-holding ends the native performance before its neck-height gesture, releases into a quiet standing pose and uses one brief glance with a 29-degree pitch limit. Imported geometry and player-control graph checks cover these invariants; actual facial deformation, camera blending, hand contact and clothing intersections still need rendered verification for this revision.

Saved affection cleanup requires native idle evidence. Unknown nonzero scene facts remain protected rather than being cleared on a timer. Unknown date ownership is also retained after the booking deadline; only fresh provider idle status can release it automatically. A player can request explicit guarded recovery through the CET overlay. These paths preserve outside activities and do not infer their completion from a stale heartbeat.
