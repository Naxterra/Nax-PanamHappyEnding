# New voice lines

These are the spoken lines the mod needs that do not exist in the game's recordings. Everything else Panam and V say in the mod is taken from the game's own recordings and is not listed here.

## Status

The base pack was delivered on 2 November 2026 and expanded on branch `you-go-left` on 21 November 2026. The pack now holds 71 approved and established recordings in `source\voice\pack` as 48 kHz mono OGG files with `pack.json`, and the switch "Her new lines" turns them all off.

Pack entries carry `release_status`: `approved`, `draft`, `rejected` or `established`. Draft, rejected and unspecified takes are excluded from the generated audio manifest, recordings and runtime category table. `established` identifies previously shipped content preserved for compatibility; it is not a new quality approval. Newly approved takes for the raid campfire, missed-promise reconciliation, married morning variation, and married open-road drive use the owner-accepted speaker baseline, pass word-accuracy transcription and speaker-similarity checks against native Panam and male V corpora, and drive forced-aligned `panam.anims` facial animations. Automated generation checks do not establish final listening or in-game visual lip acceptance.

The roadside invitation uses Panam's original "V, do you have a moment?" recording with its matching facial performance. When V postpones the conversation with "Another time," her answer uses the original "Sure" recording and its existing facial performance. Both rejected replacement recordings remain unselected. Three new Panam replies use the accepted voice baseline; their facial timing is rebuilt from the delivered recordings. Eleven established Panam takes also receive contextual delivery and facial-timing repairs: p02, p03, both p17 versions, p20, p30, both p31 versions, p33, p51 and p52. Other established recordings are preserved.

V's questioning "For good" vow is replaced with the original male or female V performance "I promise" (`1795123087040704512`). It confirms Panam's request to stay for good, before her "Then it's settled" reply. The promise shares the request's "Her new lines" switch, including when the switch changes before playback. The earlier `phe_new_v01` take remains rejected and unselected. The six other established V takes are retained after comparison with his original voice.

The four added Mitch call performances also receive delivery and pronunciation repairs using a separate Mitch voice baseline. The correctly spoken name from take 03 is reused in take 06, with no pitch or speed changes. Their facial timing follows the final delivered recordings. The bank retains all six original Mitch performances, and the unromanced or disabled call keeps its original branch. Updated in-game call playback remains to be verified.

| Lines | Where they play |
| --- | --- |
| p01 to p04, original V promise, v02 | At the end of the fire conversation, after her recorded lines. |
| p10 | Married, every other first morning line. |
| p11, p12, p14 | Married, among her married quiet lines. |
| p13 | Married, every other night line. |
| p15, p18 | Married, at the end of every evening at the camp. |
| p16 | Married, after a fight observed with V badly hurt. |
| p17 | Married, every other reunion after time apart. |
| v10, p19 | Married, a sixth affection exchange. |
| p30 to p35 | Married fight start/end reactions; the date-night remark is restricted to night. |
| p36, p37 | Married, every other job done together. |
| p39 | Married, every other road line. |
| p40 | Retained for a verified passenger-window context; unrestricted car/bike chatter no longer selects it. |
| p50, v50, p51 | Every other evening at the camp, at the end. |
| v51, p53 and p52, p54 | At the start of the morning conversation, in turn. |
| p38, v30 | An accepted nighttime raid-preparation conversation before the marked native scanner activity. |
| p20 to p22, v20 | A newly completed Tower reunion queues a catch-up with the original visible companion after native release. No pre-scene invisible speaker is used. |

Earlier speech recognition flagged p03 ("Nomad"), p19 (the opening "Mmm"), p32 ("gonk") and V saying "Panam" in v02, v10 and v30. Recognition alone does not decide pronunciation or acting; the repaired p03 was heard with "Nomad" pronounced as one word.

## How to deliver the audio

- One file per line, named exactly by its id, for example `phe_new_p01.wav`.
- WAV or OGG, mono, 48 kHz, no music or room noise, peaks below -1 dBFS, about 0.2 seconds of silence before and after.
- Where a line names V's gender, deliver both versions with the suffixes `_m` (male V) and `_f` (female V), for example `phe_new_p10_m.wav` and `phe_new_p10_f.wav`. All other lines need one file.
- Put all files in one folder. The mod's voice build picks them up by id, adds subtitles from this list and plays them like the recorded lines.

## One More Minute performances

The encounter defaults on for new settings while preserving saved preferences. Its performance selection combines original Panam and V recordings with three screened Panam replies. After asking for a moment, Panam mentions the old routes before V's nostalgia reply. Both V genders use original performances. The original invitation, postponement and final response are preserved. The rejected invitation, postponement and V drafts remain unselected. Updated sound, facial timing and reply availability still require a bundled in-game presentation check; file validation is not evidence of visible lip synchronization or unclipped hand contact.

| Category | Recording | Speaker | Line |
| --- | --- | --- | --- |
| `roadside_invite` | Original game take `1683550880178003968` | Panam | V, do you have a moment? |
| `roadside_invite` | Original game take `1989305535668441088` | Panam | I know this area, back from the old routes. |
| `roadside_routes` | Original game take `1954910804992925696` | V | Sounds like you miss the good ol' days. |
| `roadside_routes` | `phe_new_road_p02` | Panam | Sometimes. Used to take the long way back to camp. Told them I was checking the road. Some nights I just wanted a little quiet. |
| `roadside_hold` | Original game take `1793778635877699588` | V | C'mere. |
| `roadside_hold` | `phe_new_road_p03` | Panam | Yeah. I was hoping you'd ask. |
| `roadside_later` | Original game take `1682444595069349888` | V | Another time. |
| `roadside_later` | Original game take `1729907828588146688` | Panam | Sure. |
| `roadside_blocked` | `phe_new_road_p05` | Panam | It's all right. We can just stand here a minute. |
| `roadside_after` | Original game take `4120463431552000000` | Panam | This is nice. |

## Before We Go performances

The morning conversation has six Panam recordings and three male V replies. The opener gives V a genuine choice. In the quiet exchange Panam takes a moment before answering what she would be doing without him. When she leads, her joke about the traffic has separate beats for the question, the punch line and the invitation to move. Her fallback reply gives V the lead. All six Panam recordings have facial animations generated from their delivered audio. The moving fallback uses positional dialogue so companion follow can keep running.

## 1. The vow by the fire (end of the epilogue)

This plays after her recorded fire conversation. Panam is sitting close to V at the camp fire at night, quiet, nervous and sincere.

| Id | Speaker | Line | Direction |
| --- | --- | --- | --- |
| phe_new_p01 | Panam | V... I'm not good with words. You know that. So I'll keep it simple. | Quiet, a little nervous, almost laughing at herself. |
| phe_new_p02 | Panam | Stay. With me, with all of us. Not for a while. For good. | Serious, steady, looking at V. |
| Original game take `1795123087040704512` | V | I promise. | Calm and certain. |
| phe_new_p03 | Panam | Then it's settled. Nomad style. No priests, no paperwork. Just the family, the fire and us. | Relieved, a smile in her voice. |
| phe_new_p04 | Panam | I love you, V. | Soft, the first time she says it. |
| phe_new_v02 | V | I love you too, Panam. | Warm. |

## 2. Married life (field talk once married)

Short lines for the moments the mod already uses (morning, reunion, after a fight, quiet moments, evenings, affection).

| Id | Speaker | Line | Moment | Direction |
| --- | --- | --- | --- | --- |
| phe_new_p10_m / phe_new_p10_f | Panam | Morning, husband. / Morning, wife. | First time together in the morning | Sleepy, teasing, warm. |
| phe_new_p11 | Panam | I love you. Don't let it go to your head. | Quiet moment | Light teasing. |
| phe_new_p12 | Panam | Still can't believe you're mine. | Quiet moment | Half to herself. |
| phe_new_p13 | Panam | Come home safe tonight. That's all I ask. | Retained for a departure context; excluded from generic nights together | Gentle, a little worried. |
| phe_new_p14 | Panam | You know what? I'd marry you all over again. | Quiet moment or evening | Fond. |
| phe_new_p15 | Panam | We're gonna grow old out here. Together. You and me. | Evening by the fire | Content, looking ahead. |
| phe_new_p16 | Panam | Next time you take a bullet for me, I'll shoot you myself. I love you, idiot. | After a fight | Angry relief that turns tender. |
| phe_new_p17_m / phe_new_p17_f | Panam | There you are. Missed you, husband. / There you are. Missed you, wife. | Reunion after time apart | Happy, relieved. |
| phe_new_p18 | Panam | This. Just this. Every night. | Evening together | Quiet, satisfied. |
| phe_new_p19 | Panam | Mmm. I love you too. | Answer to a kiss or hug | Soft, smiling. |
| phe_new_v10 | V | Love you, Panam. | Before her answer phe_new_p19 | Casual and warm. |

## 3. Adventures and raids together

Lines for jobs, raids and the road as a married couple. The mod plays them on the same moments it already detects: a fight starting and ending, a finished quest, gig or NCPD job, a drive, and a hard fight in which V was badly hurt.

| Id | Speaker | Line | Moment | Direction |
| --- | --- | --- | --- | --- |
| phe_new_p30 | Panam | Same as always. You go left, I go loud. | Fight starts | Grinning, ready. |
| phe_new_p31 | Panam | Nobody touches my husband. Nobody. / Nobody touches my wife. Nobody. | Fight starts (two versions, _m and _f) | Fierce. |
| phe_new_p32 | Panam | Stay close. I'm not losing you to some gonk with a gun. | Fight starts | Protective. |
| phe_new_p33 | Panam | Still breathing? Good. Me too. | Fight ends | Out of breath, relieved. |
| phe_new_p34 | Panam | Hell of a way to spend a date night. | Fight ends | Dry humor. |
| phe_new_p35 | Panam | Don't you ever scare me like that again. | Hard fight ends, V was badly hurt | Shaken, close to tears. |
| phe_new_p36 | Panam | Job's done. Let's go home. | Finished quest, gig or NCPD job | Tired and happy. |
| phe_new_p37 | Panam | Best partner in the Badlands. And I married you. | Finished job | Proud, teasing. |
| phe_new_p38 | Panam | Raid's tonight. Whatever happens out there, we come back together. | Before a raid (evening invitation to a raid) | Serious, determined. |
| phe_new_p39 | Panam | Where to next? Doesn't matter. As long as it's with you. | Driving together | Relaxed, happy. |
| phe_new_p40 | Panam | Roll the window down. I wanna smell the desert. | Driving together, Badlands | Carefree. |
| phe_new_v30 | V | Ready when you are, Panam. | Before a raid | Confident. |

## 4. Love scenes

Quiet, intimate lines for the evenings and mornings at the camp. They play as part of the evening and morning conversations, next to her recorded lines.

| Id | Speaker | Line | Direction |
| --- | --- | --- | --- |
| phe_new_p50 | Panam | Come here. I've been thinking about this all day. | Low, inviting. |
| phe_new_p51 | Panam | Stay. The camp can wait till morning. | Soft, pulling V close. |
| phe_new_p52 | Panam | You're warm. Don't move. | Half asleep, content. |
| phe_new_p53 | Panam | I could get used to waking up like this. Every day. | Morning, smiling. |
| phe_new_p54 | Panam | You talk in your sleep, you know. Said my name. Twice. | Morning, teasing. |
| phe_new_v50 | V | Wouldn't want to be anywhere else. | Quiet, sincere. |
| phe_new_v51 | V | Good morning, beautiful. | Morning, warm. |

## 5. Tower route, waking up after the coma (optional)

These are queued after a newly completed native reunion, when the original visible companion returns and is available for the existing partner presentation. An already completed save does not replay the introduction.

| Id | Speaker | Line | Direction |
| --- | --- | --- | --- |
| phe_new_p20 | Panam | V? ...You came back. I told them you would. | Disbelief turning into joy. |
| phe_new_p21 | Panam | Two years. I wrote to you every week. Did you even read them? | Laughing and crying at once. |
| phe_new_v20 | V | Every one of them. They kept me going. | Quiet, moved. |
| phe_new_p22 | Panam | Come here. You're not going anywhere ever again. | Fierce and tender. |

## 6. Texts that stay written

Her phone texts (the eight epilogue texts, her vow text, the 24 texts when V is away and the replaced Tower ending texts) are text messages in the game as well, so they stay written. They are listed in `source\epilogue\epilogue.json`. If you would rather hear some of them as voicemails, name the ids and record them the same way.

## 7. Scene additions on branch `you-go-left`

Twenty-eight approved recordings cover The Raid Campfire (`raid_campfire`), Something We Owe Each Other (`owe_open`, `owe_accept`, `owe_defer`, `owe_resolve`), Before We Go married mornings (`before_we_go_married_open`, `before_we_go_married_quiet`), and The Open Road drive (`open_road_open`, `open_road_open_callback`, `open_road_yes`, `open_road_no`, `open_road_finish`). All 16 new Panam lines carry forced-aligned facial animations in `panam.anims` and matching presentation entries in `lines.json`, while the 12 new male V lines are authored in the Audioware voice bank.

| Id | Speaker | Scene | Line |
| --- | --- | --- | --- |
| phe_new_raid_p01 | Panam | The Raid Campfire | Hey, V. Feels strange not being in a rush for once. Good to see you. |
| phe_new_raid_v01 | V | The Raid Campfire | Good to see you too, Panam. Slowing down suits you, always glad to catch you like this. |
| phe_new_raid_p02 | Panam | The Raid Campfire | Yeah. And I didn't ask you out here to rehash the job, V. |
| phe_new_raid_v02 | V | The Raid Campfire | Good. Didn't come here for a debrief. |
| phe_new_raid_p03 | Panam | The Raid Campfire | We spend half our lives moving from one mess to the next. I just wanted ten minutes where we aren't on anybody's clock. |
| phe_new_raid_v03 | V | The Raid Campfire | Then we're not. Nowhere else I need to be. |
| phe_new_owe_p01 | Panam | Something We Owe Each Other | You said you'd be here, V. If you couldn't make it, fine, I just hate waiting on a yes that didn't mean anything. |
| phe_new_owe_v01 | V | Something We Owe Each Other | You're right. I gave you my word and I didn't show. No excuse. |
| phe_new_owe_p02 | Panam | Something We Owe Each Other | All right. Then next time you're back at camp before dark, come find me first. Don't make me chase you down. |
| phe_new_owe_v02 | V | Something We Owe Each Other | Deal. First stop. |
| phe_new_owe_v03 | V | Something We Owe Each Other | I hear you, Panam. Give me a minute to clear my head so we do this right. |
| phe_new_owe_p03 | Panam | Something We Owe Each Other | Take your time. Just don't pretend we didn't leave this hanging. |
| phe_new_owe_v04 | V | Something We Owe Each Other | Back before dark. Said I'd find you first. |
| phe_new_owe_p04 | Panam | Something We Owe Each Other | Yeah. You did. All right, we're square, V. |
| phe_new_owe_v05 | V | Something We Owe Each Other | Good. Didn't like leaving that between us. |
| phe_new_openroad_p01 | Panam | The Open Road | Still strange, isn't it? After everything we swore we'd build, the biggest decision today is whether we take the road while the light's still good. |
| phe_new_openroad_p01_cb | Panam | The Open Road | Makes me think of that night we pulled over just to breathe. Funny how normal it feels now. |
| phe_new_openroad_p02 | Panam | The Open Road | I want to get out for a real drive while the light's still good, and I'd love your company. If you're not up for it, no pressure, I can just take it easy here instead. |
| phe_new_openroad_v01 | V | The Open Road | Yeah. Let's take the road for a while. |
| phe_new_openroad_p03 | Panam | The Open Road | Good. Grab the wheel whenever you're ready, I'm right with you. |
| phe_new_openroad_v02 | V | The Open Road | Got a few things I need to handle first. Catch up with you later? |
| phe_new_openroad_p04 | Panam | The Open Road | No problem. You do what you need to, I'll be around here when you're free. |
| phe_new_openroad_p05 | Panam | The Open Road | That was just what I needed, V. Nothing urgent, just the road and you. |
| phe_new_bwg_married_p01 | Panam | Before We Go (Married) | Still getting used to waking up with nowhere we have to rush off to. Want to stay in a little longer, or get moving? |
| phe_new_bwg_married_v01 | V | Before We Go (Married) | Stay a bit. Nobody out there gets the first hour. |
| phe_new_bwg_married_p02 | Panam | Before We Go (Married) | Look at you, setting ground rules. I could get used to that. |
| phe_new_bwg_married_v02 | V | Before We Go (Married) | Yeah? Don't tell anyone, might ruin my reputation. |
| phe_new_bwg_married_p03 | Panam | Before We Go (Married) | Your secret's safe with me. Come here, five more quiet minutes. |
