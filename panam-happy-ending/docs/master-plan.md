# Master plan for Panam across the campaign

Updated 18 November 2026. The [current state](current-state.md) records the evidence baseline. The [roadmap](roadmap.md) defines the implementation order and exit checks.

## Vision

Keep Panam's canonical first meeting and earned romance intact. From the Basilisk night onward, show the relationship through the game V actually plays. They work, travel, spend time at camp and at home, disagree, recover, and make plans. The Tower continuation makes the marriage possible. Everyday life after the vow shows what they chose.

Panam has her own priorities, including the Aldecaldos and time to herself. Familiarity changes what she says and who initiates. Ordinary affection is chosen. She can decline, change a plan, and have an opinion even when V did everything right.

The complete experience depends on a single continuous route with the standalone companion and on controls that demonstrate native routes, saves and other mods still work. Small checkpoint tests are used to diagnose individual problems along the way.

## Ground rules

- Prefer an original performance when its words, mood and context fit. Use the owner's local voice pipeline and approved references for additional lines. Compare the actual delivered audio with the originals for each speaker before wiring it into a scene.
- Keep Panam, V and Mitch separate in voice and channel checks. Rebuild subtitles, lip shapes and gestures as required after audio changes.
- Standalone companion control is the primary target on the current collection. Night City Allies is an optional legacy provider.
- Preserve the native first meeting, romance choices and ending states under [the project checklist](../../CHECKLIST.md). The supported added ending is the Tower continuation. The Star and Sun keep their native routes.
- Give related features appropriate switches. Runtime calls, dialogue recording and gameplay ownership reuse the established systems. Treat a new provider or an unproved native capability as an explicit dependency.

## The relationship model

One model drives everything she says and does, so her behaviour is consistent instead of a set of separate scenes.

| Part | What it is | Stored in |
| --- | --- | --- |
| Stage | Native first meeting and earned trust, lover after the Basilisk, established partner after the supported reconciliation, commitment at the fire, married after the epilogue. | The running relationship system has lover, partner and married states. Trust and the commitment are authored story beats. Native romance is read from `sq027_panam_lover`. |
| Closeness | 0 to 100. Rises with time together, evenings, jobs, gifts, kind choices. Falls when V ignores her for days, breaks promises (missed invitations) or hurts her. | Fact `phe_closeness`. |
| Mood | Calm, happy, worried, annoyed, angry, hurt. Changes with events and fades back over game hours. | Fact `phe_mood` plus the game time it started. |
| Grudges | Specific things she remembers and brings up: a joytoy, a missed evening, days without a word. Each one ends with a make-up moment. | Facts per grudge. |

Her lines are chosen by stage, mood and situation together. For example, after a joytoy she is cold: no affection lines, short answers, a sharp remark in the next quiet moment, and an angry text. A make-up evening at the camp ends it.

## Development and acceptance

1. Confirm the [current state](current-state.md) against the installed files and latest native evidence.
2. Select the next [roadmap milestone](roadmap.md). Document scene ownership, quest and save boundaries, choice consequences, movement, source audio and comparable voice references.
3. Review the proposed scenario and placement before implementation. Review the finished source separately and resolve findings. Keep production validation and actual in-game verification distinct.
4. Validate and install a coherent reviewed build. Bundle native checks with known saves, and record what remains open. Publish gameplay changes after the relevant native acceptance.

## Systems and boundaries

| System | Responsibility |
| --- | --- |
| Relationship | Read earned romance, maintain the mod's relationship milestones and moods, and let Panam decide when to talk, decline or make plans. A normal refusal creates no grievance. |
| Dialogue and events | Match approved authored material to stage, place, mood, what happened and the exact speaker. Maintain a bounded memory of completed topics across saves. |
| Companion and movement | Keep a single owned actor on the installed collection. Yield to native workspots, continuing quests, combat, phone and outside activities. Verify same-actor placement, release and restoration. |
| Shared activities | Use real work, travel, drink, bed and camp interactions. A recorded scene progresses only after its required native action and the confirmed dialogue. |
| Endings | Preserve native progression. For the earned Tower path, integrate the approved messages and call, continue from a matching save and tell the separate reunion, recovery, vow and married-life story. |
| Voice and staging | Keep each delivered take consistent with its speaker and scene channel. Preserve audibility, captions, mouth movement, contact and camera across interruption and return. |

## Established scope

- The release targets Panam and male V. The original game owns the early romance route.
- The standalone companion remains the primary provider. Optional integrations must yield when another activity owns Panam. Replacing a provider starts with an independently working feature and an approved uninstall test.
- Mood and reconciliation must reflect an actual event. Story requirements such as the meeting in Automatic Love do not create jealousy. A missed promise can be remembered. A declined optional encounter can end warmly.
- Original performances come first where they fit. Additional recorded lines are authored for the mod. Optional runtime-generated phone replies are deferred outside the core release.
- The Star and Sun retain their original endings. The Tower's additional quest does not claim playable content inside the original endings themselves.

Historical batch notes remain in the repository history. The [current state](current-state.md) and [roadmap](roadmap.md) are the active status and delivery plan.
