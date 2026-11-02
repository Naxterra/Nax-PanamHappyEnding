# Master plan: the whole game together with Panam

Last updated: 2 November 2026.

## Vision

From the night in the Basilisk on, Panam is V's partner, and after the shared epilogue she is V's wife. She is not a companion who follows V around. She is a person who lives the whole game with V: she quests, fights, raids and drives with V, makes small talk and jokes, swears with V, gets angry and jealous, makes up, sleeps next to V, and loves V. The story ends with both of them alive and living together for good.

Everything the mod does serves that vision. Each part is planned, built in a batch, tested in game and only then counted as done.

## Ground rules

- **Her voice:** she speaks her real recorded lines from the game wherever a fitting line exists. Lines the game never recorded (the vow, "I love you", jealousy about specific things, married life) come from the owner's sound packs, listed in `new-voice-lines.md`. Until a pack arrives, such a moment uses her closest recorded line or a written text, never silence where she should speak.
- **V's voice:** V's replies use V's own recordings from the same scenes where possible, and the owner's packs otherwise.
- **The companion framework:** Night City Allies spawns her, lets her follow and fight, and brings her along in vehicles. The mod adds everything that makes her a partner. Replacing Night City Allies is a separate decision (see open decisions).
- **The endings:** the Tower route of Phantom Liberty is the mod's happy ending: the surgery cures V, Panam waits through the coma, they meet again, and the epilogue leads to the wedding and married life. The Star ending stays vanilla (it already shows them together), and the Sun ending stays vanilla.
- **Safety:** every feature has its own switch, writes to the one log, compiles and validates before it reaches the owner, and follows CHECKLIST.md.
- **Proven techniques first:** voice lines through Audioware, texts and journal entries, Night City Allies hooks, quest facts, and scene copies whose world marker is always loaded. Anything new is researched before it is promised.

## The relationship model

One model drives everything she says and does, so her behaviour is consistent instead of a set of separate scenes.

| Part | What it is | Stored in |
| --- | --- | --- |
| Stage | Friend, lover (from the Basilisk night), partner (after the Aldecaldos move camp), engaged (from the fire vow), married (after the epilogue). | Facts, read from the base game where it already decides (sq027_panam_lover), otherwise the mod's own facts. |
| Closeness | 0 to 100. Rises with time together, evenings, jobs, gifts, kind choices. Falls when V ignores her for days, breaks promises (missed invitations) or hurts her. | Fact `phe_closeness`. |
| Mood | Calm, happy, worried, annoyed, angry, hurt. Changes with events and fades back over game hours. | Fact `phe_mood` plus the game time it started. |
| Grudges | Specific things she remembers and brings up: a joytoy, a missed evening, days without a word. Each one ends with a make-up moment. | Facts per grudge. |

Her lines are chosen by stage, mood and situation together. For example, after a joytoy she is cold: no affection lines, short answers, a sharp remark in the next quiet moment, and an angry text. A make-up evening at the camp ends it.

## The systems

| System | What it does | Status |
| --- | --- | --- |
| Voice | Plays her and V's lines through Audioware, confirmed playback only, subtitles, gender variants, owner sound packs by id. | Built. Sound pack import is planned. |
| Field talk | Situation lines: greeting, reunion, combat, injuries, kills, stealth, driving, morning, night, quiet moments, worry, after fights, affection. | Built. Needs mood and more situations. |
| Partner life | Texts when apart, evenings together, mornings after, jobs together, recorded conversations with V's replies. | Built, not yet tested in game. |
| Relationship model | Stage, closeness, mood, grudges, as described above. | Planned. |
| Events | Detects what V does: finished quests and jobs (built), joytoys, flirting with another romance, killing civilians, cyberpsychosis-level violence, long absences, sleeping, location (city, Badlands, camp, V's apartment), weather, time. | Partly built. |
| Story | Tower route reunion, the coma texts, the epilogue with the fire vow and the wedding. | Built. The fire conversation and wedding not yet tested in game. |
| Home | Where they live and sleep: the camp, and V's apartments. Sleeping together, mornings, "come to bed" evenings. Uses the Hotscenes mod for love scenes rather than duplicating them. | Planned. |
| Compatibility | Works next to Night City Allies, Hotscenes, Encore and the installed Panam hangout and date mods, without breaking or doubling them. | Partly checked. |

## Batches

Each batch is agreed with the owner, built completely, validated, installed with one restart, and tested with a checklist. A batch is done only when its checklist passes in game.

### Batch 4: partner life (built, in test)

- Jobs together, affection on Night City Allies kiss and hold hand, three evening and two morning conversations with V's replies, the vow text, the Tower reunion without Johnny.
- Done when: each item is heard in game and logged as confirmed.

### Batch 5: the relationship model and moods

- Stage, closeness, mood and grudges as facts, with console commands to read and set them for tests.
- Every existing line category gets a mood filter, so an angry Panam does not say tender lines.
- Long absence: after three game days without seeing her she is hurt, says so in a text and when they meet again, and an evening repairs it.
- Missed invitation: she is disappointed the next day.
- Done when: the log shows mood changes for each trigger, and the lines heard match the mood.

### Batch 6: jealousy and anger

- Research first: how the game marks a joytoy visit (open world joytoys and the q105 jig-jig street phases), flirting with Judy, River or Kerry, and other romance scenes.
- Her reaction: an angry text, a cold shoulder (no affection, short answers, sharp remarks), an angry line when they meet, and a make-up evening.
- Anger from violence: killing civilians or police while she is with V makes her angry for a while.
- Her real angry lines exist in the game (q103, sq004, the suicide-ending voicemail). Specific jealousy lines come from the sound packs.
- Done when: each trigger is detected, logged, changes her mood, and the make-up path ends the grudge.

### Batch 7: everyday life and chit-chat

- Context: districts and the Badlands, the camp, V's apartment, rain and sandstorms, time of day, after shopping or new clothes, V's car.
- Spontaneous moments: she comments on what she sees, teases V, swears with V, laughs, and now and then gives V something (a drink, food, ammo) through the game's inventory.
- More recorded conversations with V's replies for the road and quiet moments.
- Done when: an hour of play together gives regular, varied, fitting lines without repeats or silence longer than the design says.

### Batch 8: questing and raids together

- Commentary for the main and side quests she can join: arriving, during, and after, keyed to the quests' own facts.
- Gigs and NCPD jobs: she reacts to the type of job.
- Raids: the night before, during, the celebration after, as an evening at the camp.
- Limits are written down where Night City Allies cannot bring her into a quest.
- Done when: a gig, an NCPD job and one story quest with her each produce the planned moments.

### Batch 9: home and nights

- Research first: how to detect V sleeping (the bed interaction and the time skip) at the camp and in V's apartments.
- Sleeping together: she joins V when V sleeps at home with her nearby, and the morning after plays.
- Evenings at home in V's apartment as well as at the camp.
- Love scenes: invitations that lead to the Hotscenes mod where it is installed.
- Done when: sleeping at the camp and at one apartment with her produces the evening and morning moments.

### Batch 10: her new voice lines

- Import the owner's sound packs by id into the voice bank with subtitles and gender variants.
- Put each pack line into its planned moment: the vow and "I love you" by the fire, married life, raids, jealousy, love scenes, the Tower reunion.
- Done when: every delivered line plays in its moment and is confirmed in the log.

### Batch 11: the complete playthrough

- One full test run from the Basilisk night through the Tower ending, the epilogue and a week of married life.
- Compatibility pass with the installed Panam mods, uninstall test, and the full independent review before calling it finished.
- Done when: the run has no broken moment, every CHECKLIST.md item is verified, and the review has no open finding.

## Decisions by the owner (2 November 2026)

1. **Night City Allies:** stays the companion framework while the mod is built. Once the mod is complete, a final batch makes it standalone, so it brings Panam along on its own.
2. **Other Panam mods:** this mod takes over their moments, so there is one mod to maintain. Their code is studied first to see what can be adapted.
3. **Jealousy:** a cold shoulder and a make-up evening. She is clearly angry and tells V plainly not to do it. Moments the story requires do not count, for example going into the room with Skye in Automatic Love.
4. **Female V:** not supported. The mod targets male V only.
5. **Sound packs:** the owner is working on them. Batches use her recorded lines and texts until a pack arrives.
6. **AI behind her:** under research, see the research notes.

## Not possible, and why

- Her saying words she never recorded, without a sound pack: the game simply has no such recording.
- Changing what happens after the Star or Sun ending: the game returns to the save before the point of no return, so no gameplay follows.
- Rewriting voiced cutscenes: their audio and lip sync belong to the recordings.
