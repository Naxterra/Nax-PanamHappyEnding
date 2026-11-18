# Master plan: the whole game together with Panam

Last updated: 17 November 2026.

## Vision

From the night in the Basilisk on, Panam is V's partner, and after the shared epilogue she is V's wife. She is not a companion who follows V around. She is a person who lives the whole game with V: she quests, fights, raids and drives with V, makes small talk and jokes, swears with V, gets angry and jealous, makes up, sleeps next to V, and loves V. The story ends with both of them alive and living together for good.

Everything the mod does serves that vision. Each part is planned, built in a batch, tested in game and only then counted as done.

## Ground rules

- **Her voice:** she speaks her real recorded lines from the game wherever a fitting line exists. Lines the game never recorded (the vow, "I love you", jealousy about specific things, married life) come from the owner's sound packs, listed in `new-voice-lines.md`. Until a pack arrives, such a moment uses her closest recorded line or a written text, never silence where she should speak.
- **V's voice:** V's replies use V's own recordings from the same scenes where possible, and the owner's packs otherwise.
- **The companion framework:** the updated collection removed Night City Allies. The standalone provider now owns spawning, native following, waiting, combat roles, passenger boarding and scene handoff. It has its own validation requirements; the complete-playthrough acceptance criteria still apply.
- **The endings:** the Tower route of Phantom Liberty is the mod's happy ending: the surgery cures V, Panam waits through the coma, they meet again, and the epilogue leads to the wedding and married life. The Star ending stays vanilla (it already shows them together), and the Sun ending stays vanilla.
- **Safety:** every feature has its own switch, writes to the one log, compiles and validates before it reaches the owner, and follows CHECKLIST.md.
- **Proven techniques first:** voice lines through Audioware, texts and journal entries, native companion and scene APIs, quest facts, and scene copies whose world marker is always loaded. Anything new is researched before it is promised.

## The relationship model

One model drives everything she says and does, so her behaviour is consistent instead of a set of separate scenes.

| Part | What it is | Stored in |
| --- | --- | --- |
| Stage | Friend, lover (from the Basilisk night), partner (after the Aldecaldos move camp), engaged (from the fire vow), married (after the epilogue). | Facts, read from the base game where it already decides (sq027_panam_lover), otherwise the mod's own facts. |
| Closeness | 0 to 100. Rises with time together, evenings, jobs, gifts, kind choices. Falls when V ignores her for days, breaks promises (missed invitations) or hurts her. | Fact `phe_closeness`. |
| Mood | Calm, happy, worried, annoyed, angry, hurt. Changes with events and fades back over game hours. | Fact `phe_mood` plus the game time it started. |
| Grudges | Specific things she remembers and brings up: a joytoy, a missed evening, days without a word. Each one ends with a make-up moment. | Facts per grudge. |

Her lines are chosen by stage, mood and situation together. For example, after a joytoy she is cold: no affection lines, short answers, a sharp remark in the next quiet moment, and an angry text. A make-up evening at the camp ends it.

## Current implementation milestone

The current repair batch binds dialogue submission, facial onset and active playback to the original live speaker. Losing that speaker interrupts the unfinished line; a stale callback cannot complete a replacement request. Conversation replies also retain their original Panam, including while V speaks. Vehicle-command recovery retains the original actor and command, has a bounded deadline, and preserves native moving occupancy and other scene owners. Positively identified idle H10 gameplay now preserves saved waiting intent and exposes gaze controls through the same home eligibility rules as the public commands.

Home supplies require a supported home or camp and a fresh native stash opening; a previous opening or a failed item grant cannot consume the delivery receipt. Campfire progression requires Panam to be present in a free shared context. Restoring an unstarted private moment clears its previous choice while retaining completed returns and saved home continuation. Tower reassurance requires a real, stable close approach and a clear line of sight; only the optional kiss requires the larger paired-animation clearance. The current Tower admission is a compatibility workaround: while a native scene controls Panam, V must approach within two metres on the same floor. The requested walk from seven metres failed under Panam Romanced Enhanced and remains unrepaired. Native checks used validated V-only placement at seven metres, then at 1.5 metres: distant admission stayed closed beyond the old timeout, and three fresh close checks admitted reassurance, the spoken thanks and continuous same-actor departure. An unowned resident retains an eight-metre native approach, which remains unverified in game. Close admission from other camp workspots, the optional Tower kiss and a complete fresh romance campaign remain open.

Native H10 checks on an intermediate build confirmed saved Wait through a transient unready apartment state, retaining the original actor, position, facing and Wait mode without a corrective move. A matching Wait-script hash was not recorded for that run, so it is not exact-release acceptance. Looking at Panam displayed the home and affection controls; looking away removed them. An evening proceeded through explicit private-time consent, the paired scene, same-actor return and closing dialogue back into the saved home plan. Real bed sleep then earned its night reward. Subsequent earned mornings completed normally and across noon during speech, once each; the boundary test used a one-time clock adjustment to 11:59:50 during genuine speech, without injecting completion. Weapon draw and firing worked after private time. Interrupted private-scene save/reload and simultaneous native home residents still need separate acceptance.

The standalone road check confirmed native driver entry, automatic passenger boarding by the original Panam, a short physical drive, automatic ride-start speech, and ordinary exit by both actors without a stale vehicle camera. A genuine Rite of Passage data theft and escape earned one shared-job receipt; praise waited until combat ended, played once on the original actor, and did not replay after save/reload. Player-only travel and temporary invulnerability assisted setup; quest success was earned through the native interaction and escape objective. Sustained traffic driving and vehicle combat remain open. The queued speech repair now retains exact actor identity and waits for confirmed playback rather than treating an accepted request as success.

The file build adds persistent H10 evening/bed/wake plans, accepted nighttime raids on real unfinished combat POIs with camp celebration, bounded currently tracked main/side-objective arrival exchanges, and the six previously unused Tower/raid recordings. It also adds a supported date-booking bridge and native-visit handling for an eligible waiting companion. Bundled standalone runs confirmed a fresh wait point and facing through save/reload, the four saved affection bindings with same-actor return, visible standing hand contact, and the complete three-line raid preparation changing Wait to Follow. The full raid outcome and native-visit saved-Wait extension remain unverified.

A native Tower credits check retained Mitch's first two lines and confirmed the four replacements' captions and timing, visible mouth changes and normal transition to Reed's call. Recorded playback contained all intended words; one transcription differed only in the spelling of Panam's name. This does not establish speaker likeness or frame-accurate lip sync. A later checkpoint run covered the credits call, matching native continuation, positive phone reply and spoken camp reunion with normal release. The cramped reunion kiss branch and an uninterrupted full Tower playthrough remain unverified. Sampled views of the revised hand camera showed the approach below her head and hands meeting at contact; two holds returned the same actor, and weapon draw/fire worked afterward. Moving and ride-start speech confirmed native facial onset and audio without a companion borrow or residual facial tags, but the captured views did not establish continuous mouth timing.

The progression repair batch has source review and guard regression checks. Native runs completed accepted raid preparation across 04:00 and already playing camp and H10 mornings across 12:00. The H10 evening resumed after an actual save/reload, then proceeded through real native bed sleep and matching morning speech once. Exact installed-room geometry now provides home membership when the cached district is stale. Stationary nonambient indexed reactions use facial-only presentation, while quiet ambient lines wait for one second of standing readiness. A native stationary after-fight check confirmed facial onset, audio playback, visible mouth movement and release on the same actor without borrowing its AI or leaving facial tags. It does not establish frame-accurate lip sync. A controlled saved-Wait check confirmed offscreen suspension before a movement action was issued, retaining the saved actor identity. Explicit Tower continuation retires pending camp invitations, morning appointments and wake conversations; direct native cleanup preserved grudges and completed reward receipts. Placement polling tolerates native handles becoming unavailable during menu teardown and retries without interrupting other helper updates; failure isolation and recovery have Lua regression coverage.

Independent stash-supply and wanted-message implementations are built, with native takeover testing still open and installed providers retaining ownership. Independent coast and bar dates and an opt-in private-time scene are also implemented. The owned date actor stays under the existing companion provider rather than yielding to an external date mod. Native checks covered coast and bar completion, a saved bar plan, normal private-time completion, owned abort during its fade and continuation into an H10 evening. Private time uses recorded dialogue, a separate choice to stay, a clothed affectionate beat, a brief implied interval and explicit gameplay handback. Its interrupted save/reload and removing the old providers remain open. The full batch 14 acceptance run also remains open. Optional runtime phone generation is not part of the required core build. The mod must not be labeled complete from compilation or an inflated check count.

## The systems

| System | What it does | Status |
| --- | --- | --- |
| Voice | Plays her and V's lines through Audioware, confirmed playback only, subtitles, gender variants, owner sound packs by id. | Built, including the owner sound pack. |
| Field talk | Situation lines: greeting, reunion, combat, injuries, kills, stealth, driving, morning, night, quiet moments, worry, after fights, affection. | Built. Needs mood and more situations. |
| Partner life | Texts when apart, evenings together, mornings after, jobs together, recorded conversations with V's replies. | Standalone camp conversations, H10 evening/real-bed/morning and a genuine gig completion passed with receipt reload protection. Earlier checks covered one scanner activity. Whitelisted story completion and the full relationship range remain open. |
| Relationship model | Stage, closeness, mood, grudges, as described above. | Built; the complete range of relationship events is not yet verified in game. |
| Events | Detects what V does: finished quests and jobs (built), paid joytoys, milestones with another romance, killing civilians, cyberpsychosis-level violence, long absences, sleeping, location (city, Badlands, camp, V's apartment), weather, time. | Partly built. |
| Story | Tower route reunion, the coma texts, the epilogue with the fire vow and the wedding. | The actual epilogue controller and full 22-line commitment completed in game with shortened waits. A complete Tower ending playthrough remains open. |
| Home | Where they live and sleep: the camp, and V's apartments. Sleeping together, mornings, "come to bed" evenings. Independent private moments use the project's clothed affectionate scene and short implied interval. Existing native home visits retain their resident actor and wake sequence. | Standalone H10 evening, real native bed and matching morning passed across noon and evening save/reload. Normal private-time continuation into the home plan also passed. Simultaneous native residents and interrupted private-scene save/reload remain open. |
| Compatibility | Works next to Night City Allies, Encore and the installed Panam hangout and date mods, and takes over their Panam moments one by one, without breaking or doubling them. | Partly checked. |

## What the research of 2 November 2026 found

Four research passes ran before the batches below were planned. Their notes stay outside the repository; the findings that shape the plan are these.

- **Our Sun scene is shadowed.** The game loads mod archives alphabetically and the first archive that contains a file wins. Non-Canon Romances Enhanced (`#NonCanonRomancesEnhanced.archive`) ships the same `q203_02d_panam.scene` as our `zz_` archive, so our copy is very probably never used. The Sun ending stays vanilla anyway, so the Sun hand-off assets are removed.
- **Hotscenes is not installed.** Love scenes in this install come from Encore and the hangout mods, and the plan uses those instead.
- **Night City Allies plays generic romance animations.** Its kiss is a "woman leans against a wall" clip with a hand-tuned offset, so without a wall it lands on her cheek. Its "hold hand" is So Mi's Phantom Liberty clip, in which V supports Songbird by the neck. The later standing hand-holding implementation uses a separate paired scene retargeted from a Phantom Liberty interaction. Night City Allies' own workspot already contains Panam's real kiss from the camp wake-up (sq027_09, also used by Panam Romanced Enhanced), her goodbye hug and the side-by-side embrace from the camping night (sq027_04a). Night City Allies offers public calls to register routines for one character under our own name and to play them, so the fix needs no change to its files.
- **Body language is possible through public calls.** A look-at event turns her head and chest towards V while she speaks and can be removed again. Night City Allies' `MoveTo`, `HoldPosition` and `FollowPlayer` place her next to V, and any context change (combat, car, elevator, location) takes her back, which our code has to accept quietly. Night City Allies has no handling for a second Panam, so the mod has to pick the visible Panam as the speaker and keep the camp's own Panam out of the way.
- **Events can be detected.** A paid joytoy is detected at the payment, by its four economic assignments (cheap or expensive, female or male), and confirmed by the joytoy's counter fact. Skye and Angel in Automatic Love pay through a different assignment, so they are excluded by design. Other romances are milestone facts (for male V: Kerry and Meredith Stout). Sleeping is the time-skip menu opened from a bed, plus `dlc6_slept_with_panam` at the camp. Killing civilians or police is the kill reward event with the victim's class and the heat level. The district comes from the prevention system, and the camp and apartments from measured coordinates.
- **AI behind her.** The first step is a director: her 2,174 recorded lines are tagged once at build time by situation, mood, relationship stage and whether they stand on their own outside their quest, and in game a selector picks fitting lines with no runtime AI. Phone texts written by a language model are a later, optional step.
- **Other Panam mods.** Panam Romanced Enhanced (hug, kiss, sleeping and showering in the camp trailer), Encore (a love scene with a text invitation), Really Want To Stay At Your House (she stays at V's apartments), Go on a Date (beach, shooting and bar dates), the Panam Gift mod, Romance Voicemail, Gone Away (hides her camp spawn), Panam Conversations Addon (written text conversations) and the hangout mods. None of them carries a licence, so the mod re-implements their ideas with game assets only and never copies their files, texts, photos or audio. Romance Hangouts Enhanced stays permanently, and the mod only reads its facts.

## Batches

Each batch is agreed with the owner, built completely, validated, installed with one restart, and tested with a checklist. A batch is done only when its checklist passes in game. Every new feature has its own switch, and every switch is listed in the settings.

### Batch 4: partner life (built, in test)

- Jobs together, affection on Night City Allies kiss and hold hand, three evening and two morning conversations with V's replies, the vow text, the Tower reunion without Johnny.
- Recorded exchanges after affection now find the original NCA companion reliably. Their automatic replies use complete warm responses, a 90-second interval and no immediate repeat of the last completed choice. The revised morning/night, shared-ride and quiet pools avoid sleep and quest assumptions. Shared-ride talk requires both actors in the same vehicle.
- Done when: each item is heard in game and logged as confirmed.

### Batch 5: her body language and romance animations (normal scene return verified)

- **Kiss:** Panam's own camp kiss plays through this mod's scene and CET command. Both actors are placed by the scene in one shared frame. The kiss uses its native Eyes preset, retains the native arm-IK resets, and layers the game's additive kiss facial gesture during contact; the first-person camera uses the trajectory settings of the installed romance scenes. Confirmed playing in game; normal return now retains the same companion entity and handle.
- **Hug:** her native goodbye hug plays through the same scene system. The original paired transforms and delayed player-clip start are preserved. Confirmed playing in game. The earlier workspot experiment remains off by default; Panam's supported NCA affection choices route to the scene commands.
- **Hold hands:** a genuine standing pair from Phantom Liberty's `sts_ep1_03_mourner` scene is authored into two mod-owned clips. One is retargeted to male V with rest-pose correction, matching arm and leg controls, and torso spline inputs. The standing player graph's torso, camera and arm-control constraints are evaluated during authoring and verification, so the wrist poses and the controls consumed by the game agree. Live tests exposed missing control-rig inputs and, after that repair, remaining hand-contact failure. The current clips restore native actor-motion extraction and keep skeleton Root neutral, with decoded-motion and contact checks. Hand contact is confirmed in game after this change. The companion swap was subsequently replaced with a verified same-actor return; clothing intersections remain a visual limitation. The 16-second interaction includes approach, sustained contact, release and settling; the walk-away tail is removed. Its first-person camera eases toward the joined hands and returns to her face, followed by the native gameplay handback. Panam's NCA kiss and hold menu selections now route to these scenes through this mod's CET helper. Other companions and routines retain their original handler; existing hotkey IDs are preserved. Use `GetMod("PanamHappyEnding").HoldHands()` or the CET binding "Hold Panam's hands". A separate Standing hand-holding switch controls it. Imported-rig, native actor-motion and scene lifecycle checks pass; rendered hand contact is confirmed, with remaining clipping reported. Normal companion return now resumes the original actor in place, without spawning or teleporting. The Immersive First Person integration resolves its nested public API and uses a named suspension for the scene and return, preserving user settings and other mods; pause and release are confirmed in the live logs for all four scenes. This is standing hand-holding. Continuous walking hand-in-hand remains unimplemented.
- **Facing V:** she turns her head and chest towards V while she speaks out of combat. The look-at is removed at the end of the line, when a line fails, after a load and when she leaves.
- **The right speaker:** standalone conversations use the exact owned companion. Unavailable indexed performances wait rather than switching to unanimated audio from a camp resident. Bed detection may observe one unambiguous nearby resident without borrowing her.
- **Sun clean-up:** the shadowed Sun hand-off scene and its coordinator phase are no longer shipped, so the Sun ending is fully vanilla.
- **Scene transitions:** the same-actor update borrows the original NCA-managed Panam by a unique tag, with scene spawning disabled. Its bridge preserves the exact native handle while NCA cleans up other companions, then returns behavior control after native actor release. Normal return creates no actor and performs no teleport. A session acquisition/release check enables affection only after the same live entity completes that round trip. The four working animation/camera sections and existing quest cleanup are preserved. Resource round-trip and ownership model checks pass. Two live four-scene runs also passed the automatic check and returned the original handle/entity to NCA. In the sampled second run, no position step occurred at native ownership release, all four saved hotkeys worked, and the standing hand contact was visible. Still frames and sampled telemetry do not exclude every transient clothing or pose intersection.
- Done when: the kiss and hug align visibly in game, the log shows each scene starting and ending, cancellation restores gameplay and the companion, every look-at is added and removed, and no line is spoken by a Panam other than the nearest one. Standing hand contact and normal same-actor companion handoff are confirmed in game. Full interruption coverage and remaining clothing clipping are still open.

### Batch 6: the relationship model and moods (built, in test)

- Stage, closeness, mood and grudges as facts, with console commands to read and set them for tests.
- Stage comes from the game and the mod's facts: lover from the Basilisk night, partner after the Tower reunion, engaged after the fire vow, married after the epilogue.
- Closeness rises with time together, evenings, jobs and mornings, and falls with missed invitations and long absences.
- Every existing line category gets a mood filter, so an angry or hurt Panam does not say tender lines and says short, cold ones instead, chosen from her recorded lines.
- Long absence: after three game days without seeing her she is hurt, says so in a text and when they meet again, and an evening at the camp repairs it.
- Missed invitation: she is disappointed the next day, in a text and in her mood.
- While she has a grudge, she refuses a kiss or a hug from the menu with a short line.
- Done when: the log shows the mood change for each trigger, the lines heard match the mood, and an evening together clears each grudge.

### Batch 7: jealousy and anger (built, in test)

- **Joytoys:** detected at the payment by the four joytoy assignments and confirmed by the joytoy's counter fact. The Skye and Angel dolls in Automatic Love are excluded by their different assignment. Joytoys added by other mods are not detected.
- **Other romances (male V):** Kerry's and Meredith Stout's milestone facts.
- **Violence:** killing civilians or police while she is with V, counted only when the heat rises in the city.
- **Her reaction:** an angry text that day, a cold shoulder (no affection lines, refusals, short answers and a sharp remark when they meet), and a make-up evening at the camp that ends the grudge. She tells V plainly not to do it again. Specific jealousy lines come from the sound packs, and until then she uses her recorded angry lines and texts.
- Done when: each trigger is detected and logged, changes her mood, Automatic Love does not count, and the make-up evening ends the grudge.

### Batch 8: the director and everyday life (built, in test)

- **Built so far:** the director takes turns between her quiet lines, the place (camp, Badlands, city), the moment (rain, late night, teasing) and her married lines. Automatic city, Badlands, camp and teasing pools exclude replies to unheard dialogue, unfinished story openings, seating instructions and unobserved departure, route, storm or car claims. She also taunts in longer fights, speaks when a ride starts, nudges V when he stands around, and gives a nomad gift once a game day. The full tagging below is the next step once the owner has heard these pools in game.
- Everyday speech remembers recently heard topics in the save and waits when a pool only has repeats. From 19:00 to 04:00, the companion menu can offer a voiced exchange about the stars outdoors in the Badlands or at camp, or about trains in those places and at V's supported home. Completed topics are shared with scheduled camp evenings, which keep priority.
- **Tagging:** every one of her recorded lines is tagged once at build time (usable outside its quest or not, situation, mood, minimum stage, whether it names people or places, spoilers), and V's replies from the same scenes are paired with her lines. Lines the tagging is unsure about stay out, and the owner reviews a sample.
- **Selector:** in game she picks a line by situation, stage, mood and place, and avoids lines heard recently. A console command blocks a line that feels wrong. If nothing fits, the hand-picked categories play as before.
- **Context:** district and the Badlands, the camp, V's apartments, V's own car, rain and sandstorms, and time of day.
- **Spontaneous moments:** she comments, teases and swears with V, and now and then hands V something (a drink, food or ammunition).
- Done when: an hour of play together gives regular, varied, fitting lines without repeats and without silence longer than the design says.

### Batch 9: questing and raids together

- Current milestone: typed gig and NCPD completion reactions with observed same-companion participation, persistent reward receipts and a narrow positive-story whitelist. Five reply animations passed playback rehearsal. A genuine Assault in Progress evidence pickup and a Rite of Passage theft/escape each produced one shared-job reward and confirmed typed reply on the original actor; save/reload produced no duplicate reward or cue. Other scanner variants and the whitelisted story quest still need native completion tests. Broad quest commentary and complete raid outcomes are still open.
- After a shared gig or NCPD job, looking at the participating companion in quiet gameplay can offer a sincere or teasing voiced follow-up. One completed exchange uses that job's conversation and creates no additional job or relationship reward.
- Commentary for the main and side quests she can join: arriving, during, and after, keyed to the quests' own facts.
- Gigs and NCPD jobs: she reacts to the type of job.
- Raids: the night before, during, and the celebration after as an evening at the camp.
- Limits are written down where Night City Allies cannot bring her into a quest.
- Done when: a gig, an NCPD job and one story quest with her each produce the planned moments.

### Batch 10: home and nights (sleeping together built, in test)

- **Built so far:** confirmed bed sleep with one unambiguous nearby living Panam within 12 metres queues a morning conversation. The wake receipt persists through loading and does not repeat the sleep reward. Native residents may be observed for sleep detection, but project dialogue still requires the selected provider's available speaker. It waits through native activity and rechecks the wake morning and relationship. The standalone H10 evening, real bed and matching morning have native coverage, including restoring an accepted evening before sleeping. Private-time invitations have separate scoped coverage below.
- **Sleeping:** detected through the native bed popup's confirmation and successful completion, with actual clock advance and the same recorded nearby Panam. It remains effective when another time-skip mod bypasses `Apply`. Earlier NCA tests covered H10 sleep, bed cancellation and ordinary menu Wait. The updated standalone stack completed real H10 bed sleep and matching morning speech across noon, with one reward and succeeded journals. Cold-load home recognition and a fresh saved evening also passed using the exact installed room shape; complete native hangout actor coordination remains open.
- **Sleeping together:** when V sleeps at the camp or at home with her nearby, she says good night, and the morning after plays.
- **Evenings at home:** V's apartment as well as the camp, starting with one apartment.
- **Private time:** an independent invitation, a separate choice to stay, an affectionate beat, a brief implied interval and native gameplay handback. Native normal completion and owned abort during the fade have passed with the same companion returning. An H10 evening also continued through private time back to its real-bed plan and a single sleep reward. Existing external visits retain priority. Interrupted save/reload still needs native acceptance.
- Done when: sleeping at the camp and at one apartment with her produces the evening and the morning moments.

### Batch 11: taking over the other Panam mods

- Each takeover is built, tested, and only then the owner removes the old mod. The order goes from small to large.
- Current small-feature milestone: native home/camp stash deliveries and wanted-incident concern texts are independently implemented. They require fresh provider-presence checks and defer while their old provider is installed. Supply receipts follow a successful grant to the native opened stash; they add no world props. Concern texts ignore heat already present in a loaded save and a following companion who merely falls behind. These are source-verified implementations; native takeover testing and removing either old provider remain open.
- Current date/intimacy implementation: owned coast and bar plans retain the same companion, venue and saved dialogue cursor. A completed native drink action provides bar activity evidence; shared coast participation uses distance and context checks and includes a completed affectionate beat with the same-actor return. Completion follows the closing conversation. Previous native checks covered the coast's arrival, recorded dialogue, hand-holding receipt, qualified shared time, closing dialogue and one completion with the same actor returning to following. Bar checks covered two native drink actions followed by closing dialogue and date completion; a separate save/reload retained a bar plan and the companion's wait position. These checks do not establish every interruption or venue scenario. Private time has a separate choice to stay, bounded reveal/handback paths, restored-scene cleanup and optional written invitations. Its normal completion and owned abort during the fade passed native checks; H10 evening resumption also passed; interrupted private-scene save/reload and removing the old providers remain open. These implementations no longer require Go on a Date or Encore.
- **Small:** hiding her camp spawn while she is with V (Gone Away), gifts at V's apartments (Panam Gift mod), and a worried voicemail or text when V is wanted (Romance Voicemail).
- **Medium:** hug and kiss on request at the camp (Panam Romanced Enhanced, through batch 5), and sleeping together in the camp trailer.
- **Large:** coast and bar dates with her recorded lines, staying at V's apartment, and private time with a text invitation. Target practice was retired.
- **Stays:** Romance Hangouts Enhanced, whose facts the mod reads as events, and possibly Panam Conversations Addon.
- Done when: each replaced moment works in game, and the old mod is removed without losing anything the owner used.

### Batch 12: her new voice lines (built, in test)

- Import the owner's sound packs by id into the voice bank with subtitles.
- Put each pack line into its planned moment: the vow and "I love you" by the fire, married life, raids, jealousy, love scenes, the Tower reunion.
- Done when: every delivered line plays in its moment and is confirmed in the log.

### Batch 13: phone conversations written by a language model (optional)

- Only if the owner wants it after the director works. V picks one of three suggested replies, the language model writes her answer, and a prepared text plays whenever the call fails. The API key stays in an untracked local file.
- Research first: whether a phone message's text can be set at runtime.
- Done when: a conversation of ten messages works in game, and a failed call falls back cleanly.

### Batch 14: the complete playthrough

- One full test run from the Basilisk night through the Tower ending, the epilogue and a week of married life.
- Compatibility pass with the installed Panam mods, uninstall test, and the full independent review before calling it finished.
- Done when: the run has no broken moment, every CHECKLIST.md item is verified, and the review has no open finding.

### Batch 15: standalone without Night City Allies

- Implemented after the collection removed NCA. Package validation and updated-stack compilation pass; native behavior has separate test requirements. NCA remains optional legacy integration and is not restored.
- Waiting-position preservation uses a native movement action on the original actor and defaults on. One cold-load case confirmed the saved point and facing, stable resumed AI and action release. A separate fresh wait-point save/reload within the same running game confirmed the original actor, recorded facing and completed pose confirmation with no pending restore. The fresh reload already matched its saved pose; it does not demonstrate execution of a corrective movement action.
- The mod brings Panam along on its own: spawning, following, fighting, vehicles and the romance animations.
- Done when: a playthrough of batch 14's route works with Night City Allies removed.

## Decisions by the owner (2 November 2026)

1. **Night City Allies:** the earlier plan kept it during development. The updated decision keeps it removed with the collection and brings forward the standalone provider.
2. **Other Panam mods:** this mod takes over their moments, so there is one mod to maintain. Their code is studied first to see what can be adapted.
3. **Jealousy:** a cold shoulder and a make-up evening. She is clearly angry and tells V plainly not to do it. Moments the story requires do not count, for example going into the room with Skye in Automatic Love.
4. **Female V:** not supported. The mod targets male V only.
5. **Sound packs:** the owner is working on them. Batches use her recorded lines and texts until a pack arrives.
6. **AI behind her:** the owner prefers an in-game solution because it is faster and more reliable. The first step is a director that picks her recorded lines from lines tagged once at build time, with no runtime AI. Phone conversations written by a language model are an option on top, to be decided after the director works. Their tone follows the game's own romance scenes as the baseline: affectionate, flirty and suggestive, never more explicit than the game. The owner uses Night City Allies only for Panam, so it can be tuned for her alone.
7. **Only Panam matters:** the owner does not need content for any other romance or companion. Hotscenes stays uninstalled. Mods that serve other romances (for example Romance Hangouts Enhanced and Hangout Romances) are only relevant for their Panam parts, which this mod takes over, so they can be removed once that is done.

## Not possible, and why

- Her saying words she never recorded, without a sound pack: the game simply has no such recording.
- Changing what happens after the Star or Sun ending: the game returns to the save before the point of no return, so no gameplay follows.
- Rewriting voiced cutscenes: their audio and lip sync belong to the recordings.
