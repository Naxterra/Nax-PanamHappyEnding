# Campaign and relationship roadmap

This roadmap schedules the work in the [master plan](master-plan.md) against the [current state](current-state.md). New quest names and dialogue below are working content until played and reviewed. Each milestone has an exit condition.

## Delivery order

| Milestone | Work | Exit condition |
| --- | --- | --- |
| 0. Stabilize the current build and voice baseline | Reconcile the approved takes with the files that ship. Bundle the untested local dialogue with vehicle, Wait, camp handoff and home tests. Establish the compatibility matrix before moving providers. Run a fresh first-meeting-to-Basilisk baseline and an unromanced control before enabling stage-dependent encounters. | The installed revision and save identities are recorded. The earned romance baseline and pre-romance gate pass. End-to-end dialogue, reload and same-actor handback are observed. Each generated take has an assessed source, audio result and an approval or replacement disposition. |
| 1. Shared life on the road | Build One More Minute as the first new encounter. Then add a calm post-job follow-up, a low-health check-in and a native interruption test in the same bundle. | Panam initiates from a real shared journey, each choice has its own completion, and unsafe space or ownership conflict releases gameplay cleanly. Both already implemented post-job branches pass during normal jobs. Milestone 0's romance and voice baselines are required before new scenes ship. |
| 2. Home, camp and agency | Extend real bed/morning routes and the existing date plans. Add a Panam-led camp suggestion, a morning where she offers two legitimate plans, and one distinct disagreement and repair. | Real schedules, stable positions, voice and gesture continuity, no extra rewards or notifications, no repeated choice after reload, and valid decline/reconciliation branches. |
| 3. Campaign and endings | Extend the confirmed early campaign through the uninterrupted midgame and late-game handoffs, the native Star and Sun paths, and the earned Tower continuation through the vow. Fix discovered blockers. | Run a continuous romance and Tower route from a fresh start through the epilogue. Use separate saves for native ending controls and non-romance. Compare native facts before and after. |
| 4. Married life and release | Add small married routines that follow what actually happened. Test a full in-game week on the continuous save, then do coexistence, provider-removal and uninstall checks. | A week with varied everyday activity, recorded milestones and no forced interaction. Full save, scene, compatibility, uninstall and final review pass. |

A milestone with gameplay changes ships after focused checks and independent review. Code review and build validation do not establish native behavior. On branch `you-go-left`, Milestones 1, 2 and 4 scene implementations are integrated with forced-aligned audio and regression checks, while Milestone 0 and live multi-scene acceptance remain open where noted in [current state](current-state.md). A later milestone must not hide an earlier owned-state, save or scene-exit failure.

## Campaign placement

| Stage | Content and limits |
| --- | --- |
| First meeting and Aldecaldo introductions | Use canonical quest choices and movements. Check loading and actor ownership through Ghost Town and early camp/town handoffs. No project companion or intimacy prompts before earned romance. |
| Earned romance and the following job | The native Basilisk choice unlocks partner content. First post-romance reactions acknowledge one genuine ride or job. The relationship becomes familiar gradually through work, evenings and choices. |
| Late game and the point of no return | Pending shared plans defer with a clean resume. Verify companion handoff at the native ending reservation, with separate Star, Sun and unromanced Tower controls. |
| Tower continuation and commitment | Keep the approved support call and messages, and the scene sequence from valid continuation through reunion, travel, recovery, campfire and vow. A quiet interruption cannot change native facts or replay earned steps. |
| Married life | More familiar ordinary exchanges, room for independence, remembered plans and chances for Panam to initiate build the week after the vow. Use fewer automatic lines if V stays silent or keeps declining. |

## Quest and encounter briefs

### One More Minute

**Earliest placement.** After the earned Basilisk romance, during free-roam partnership. A later married variation is optional after the base version passes.

**Trigger.** The exact owned Panam and V have travelled in the same moving vehicle. Both have finished getting out, are safely on foot together, and have reached quiet, dry, open Badlands ground at dusk or night. A parked vehicle alone earns nothing. The opportunity expires after a brief stop, a different vehicle or actor, serious interruption, or leaving the eligible area.

**Scene beats.** Panam settles from locomotion, turns toward V, and offers to stay for a minute. V sees the replies while looking at her. She waits for an answer without freezing the player or using the follow AI to stage a camera cut. On a requested hand-hold, reuse the verified standing pair and its normal clearance, camera, actor-return and abort paths. A blocked hand-hold can end as a conversation if the player remains present and the scene is free.

**Distinct branches.**

| Choice | Beat and result |
| --- | --- |
| Tell me about the old routes | Ask what she likes about being out here. Panam shares a small memory. Standing conversation is the staging baseline, with a native seated pose considered only where there are validated workspots for both actors. |
| Stay and hold hands | A spoken agreement leads to the opted-in same-actor hand-hold on clear ground. The ending line follows the verified return. |
| Another time | Panam accepts easily. No disapproval or follow-up pressure. A heard invitation consumes its ordinary offer cooldown even when declined. |

**Current performance selection.**

> **Panam** “V, do you have a moment?”
>
> **V** “Sounds like you miss the good ol' days.”
>
> **Panam** “Sometimes. Used to take the long way back to camp. Told them I was checking the road. Some nights I just wanted a little quiet.”
>
> **V** “C'mere.”
>
> **Panam** “Yeah. I was hoping you'd ask.”
>
> **V** “Another time.”
>
> **Panam** “Sure.”

Use an existing recording only if it fits the beat and neighboring takes. New recordings are authored and produced locally after the voice reference review. Closed or aborted opportunities do not grant a quest or relationship reward.

**Cases to accept.** A different or stationary vehicle, one actor still mounted, recall/replacement, late combat/native phone takeover, rain, cramped ground beside the car, decline, expiration, save/reload before and during the encounter, and full hand-hold handback. Record the real journey and scene ownership in the same session.

### Coffee Before We Go

After an observed night at a supported home or camp, Panam offers to spend a little more time together or head out. The completed waking conversation comes first. The offer is available for that morning. Staying gives V and Panam a quiet exchange. At H10 she can lead V to the apartment door on a checked route, then ask V to pick their first stop. Where she cannot safely lead, she asks V to go first and returns to ordinary companion follow. An interrupted or unavailable morning cannot produce another sleep or relationship reward. Any future line about having coffee requires a corresponding action with a cup or drink.

Her wife version can ask V about yesterday's verified outing or gig. After conflict she can ask for space instead. Panam opens the scene with “I can make a start on the day, or we can steal ten minutes. What do you think?” Accept in the supported room and at camp, across noon once started, after an overnight reload, and when a native home visit owns Panam.

### You Go Left

Build on the existing post-job choices. Keep a different exchange for a clean job, a verified dangerous fight and a recovery after combat. Let Panam initiate if she witnessed the trouble. A protective remark requires the actual injury/participation evidence. A clean stealth job gets a fitting quiet reaction without inventing a firefight. Leave the choice open long enough to regain the original actor, and leave the scene closed if the speaker is no longer available.

On a clean job she might say, “Not bad. Next time you take the stairs.” After a rough one she might say, “Look at me a second. You good? All right. We can argue about whose plan that was later.” The pre-wedding and wife versions can differ in familiarity and how they plan the next job. Verify combat field voice, calm gestures, one job receipt, and conversation selection after reload.

### Something We Owe Each Other

A specific missed promise or existing cold-state cause can lead to a conversation where Panam explains what bothered her. V can acknowledge the problem or ask for another time. Panam sets the terms of the next attempt. Keep the original grudge and reward semantics during reconciling dialogue until it actually finishes. An unrelated decline or normal solitary day creates no new grievance. Verify each production trigger separately before adding relationship consequences.

### The Open Road and the Week After

Preserve the earned Tower path, its authored reunion and commitment. After marriage, use two kinds of ordinary continuity. The first remembers a shared event, like the last job, route or agreed morning. The second gives Panam a plan of her own, like checking in with the clan, finding a change of scenery, or setting aside a quiet evening. Fit the lines to the current place and time. Any line mentioning another actor at camp requires that event or character context to be actually available. Scenes that need a bed, cup, seat, campfire or vehicle use established markers, assets and interactions. Optional plans expire or can be declined without blocking gameplay.

## Random events and reactions

Author the event pools and controls as data with stable IDs. Start with a small hand-reviewed set per context. Candidate families are quiet stops, post-job acknowledgments, weather, a different camp routine, remembered promises, and short texts while genuinely apart. Each asks for a real trigger and an eligible relationship stage, setting, mood and actor. A candidate that no longer fits falls away. Use an overall offer cooldown, topic history across saves and a per-day limit. Long quiet stretches are legitimate.

For causal dialogue, store only the evidence needed for the next exchange. Store completion separately from focus, submission and partial playback. Prioritize native quests, combat, phone and any running scene over shared plans. Explicit choices operate on the same saved intent and exact actor. Offer several kinds of brief reactions, including humor, worry, pride and genuine refusal. Use longer exchanges for changes that matter to her rather than making ordinary field replies compete with each other.

## Backgrounds and movement

- **Narrative background.** Build on Panam's own concerns about the Aldecaldos, independence, loyalty and life on the road. Respect what V and Panam have already learned. Full campaign integration starts with canonical first encounters and develops through earned trust, partnership and marriage.
- **Scene setting.** Test the actual group of characters and NPC workspots, height, weather, traffic, props, foreground audio, day/night exposure and camera. Keep freely chosen locations for standalone dialogue. Reserve paired contact and seating for validated geometry. Use existing environment and camera assets through ownership-safe integration.
- **Body language.** Use an initial look, relaxed stance and two or three gestures that match an authored beat. Walking and car talk use facial-only playback where appropriate. At a handoff, preserve the exact entity, appearance, outfit/body and scene state. Verify both contact and the normal gameplay camera/weapon return.
- **Failure behavior.** A scene that cannot start has a conversational exit. An active interloper, closed route, unavailable actor, interrupted audio or failed placement must leave choices recoverable or cleanly expire. Combat, reload and placement tests cover both normal and aborted outcomes.

## Voice and presentation

Keep a source inventory per actor and channel. For Panam and V use clean original game conversations across several appropriate moods, including quieter and louder references. Use the owner's established local voice setup to produce original lines when no exact recording fits. Mitch's credits phone channel has its own baseline and processing. Include speaker, text, recipient, story context, local reference, raw recording, chosen take, timing and level information in the private approval record.

Compare each shipped generated file with like-for-like original performances. Check transcript and pronunciation, speaking rate, pauses, pitch tendency, gain, dynamics, tone, channel processing and continuity against the line before and after. For possible defects, use a level-matched A/B comparison and more than one original game recording. Automatic pitch and transcription are screening signals. A fluent listening pass compares pronunciation, voice continuity and delivery at matched playback levels before accepting a take. Keep established speaker presets, raw lossless masters and approved settings stable. Only replace a take after resolving the measured or heard issue. Unapproved new takes stay out of the game package.

Verify any replacement in the final dialogue bank and rebuild lip and facial timing from the chosen audio where required. Confirm in game that words and mouth shapes play on the same original actor, paired with appropriate gaze or gesture, without stepping on lines or native dialogue. Distinguish heard words, character likeness, timed lip sync and motion in the evidence. Mark a proposed correction as a candidate until the source and contextual playback evidence support it. Preserve the raw lossless recording and check the final duration and alignment before publishing any adjustment.

## Repair backlog

| Priority | Issue | What closes it |
| --- | --- | --- |
| Early baseline | Full first encounter and romance gating are open. | Continuous first encounter through earned romance and an unromanced control. |
| Save and ownership | Wait correction, driving reboard, and private-time reload have only partial coverage. | Exact actor and command evidence through displacement, a vehicle switch and reloading an interrupted private scene. Verify the player can resume normal control. |
| Dialogue and voices | Latest dialogue build has no native pass. The final Tower catch-up take has an active-level screening flag. | Show both live dialogue choices and the speaker handoff. Compare the original catch-up take against at least two original game recordings and its neighbors before approving any adjustment. |
| Tower camera and approach | The kiss rendered correctly on a close scoped replay, but the attachment check timed out. Panam's farther approach while her native camp routine owns her remains open. | Discriminate a diagnostic mismatch from a true attachment failure on the same test gear. Check alternate camp routines and normal handback without forcing the move. |
| Appearance and clipping | Outfit and body intersections remain in some paired scenes. | Sample contact, hands, face, sleeves and camera return on the installed outfit/body combinations during both ordinary and interrupted returns. |
| Reported invisible traffic | No causal link to Panam is established. | Reproduce on an ordinary drive, record conditions and compare with the same collection configuration and companion feature held off. |
| Provider and uninstall checks | Source/isolated file passes only for full takeover and removal. | Native coexistence, approved provider-removal checks and a load of a prepared save after the package is removed. |

## Compatibility and closure

| Concern | Planned evidence |
| --- | --- |
| Standalone AI and vehicle control | Original actor and native command through boarding, a longer drive, a switch to another car, combat, normal exit and a saved Wait correction. Record collision or invisible-traffic symptoms separately with controlled comparisons. |
| Panam Romanced Enhanced and native camp | Exact resident provenance, gaze versus native choices, first approach and safe space. Preserve native workspots and the spoken fallback. No extra Panam while a protected story owns her. |
| Dates, home visits and privacy | Normal provider start/abort/release, the independent coast/bar paths, home sleep, and private-time interruption and reload. Existing provider removal happens only after its replacement passes and the owner approves removal. |
| Panam Gift and Romance Voicemail | Existing provider present, provider unavailable, and approved removal. Verify native stash/phone ownership, exactly one delivery or message and no overlap. |
| Camera, appearance and input mods | Verify first-person leases and normal restoration alongside alternate appearance, outfit/body proportions and cyberware. Check original weapon presentation and keys after the scene. Save screenshots of visual checks. |
| Package and saves | Installed-stack compile, package and approved resource exceptions, collision review, save/reload without modifying original story facts, and an actual load after prepared uninstall. |

A milestone with gameplay changes ships after focused checks and independent review. Code review and build validation do not establish native behavior. Mark each in-game claim with the branch, exact installed package, actor, save and observed result. Mark any unmeasured outcome as open. Install a coherent package with backups while the game is closed. Combine in-game checks into bounded sessions using known save identities and clean up after each. A full release requires the continuous route, ending controls, a week after the vow, and a verified prepared-save uninstall.
