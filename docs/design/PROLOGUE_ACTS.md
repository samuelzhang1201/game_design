# The prologue in three acts

The story structure of the MVP's one chapter: what each act tells, the 36-month calendar, the beats, how Act I hands over to the rest, and what the story asks of the systems. Act I as built is `CHAPTER_0.md`; the systems are PRD §6 and `GAME_RULES.md`. **Built: the beats of Act I and their variants (§3.6), Act II's own beats (C0-20 to C0-27; §4), Tomas's faction as far as conspiracy (§7.3), the two beats that turn it into Act III (C0-30, C0-31), the conspiracy found out (C0-32), the north's letter that points past the chapter (C0-39), the hungry crowd's last scene (C0-38), the chapter's close (C0-40), the two waves of the invasion (§3.5), the war beats W-01 to W-05 (the second wave's two, C0-28 and C0-29, are W-03 and W-04, and twist 1 is W-05), the law thread of those beats (§6c), and how the three arcs end (§1a, §5.2). Everything else here is design**, issue #650.

Every number marked *(tune)* is a starting value for `data/`, not a rule.

## 1. The rules of the story

- **One chapter, three years, three acts.** Act I is the Louthton story and the tutorial. Its four endings close the act, not the chapter, and decide where Act II starts.
- **Climaxes are staggered.** The invasion is the trial of Act II, the hungry crowd a pressure through Years 2 and 3, Tomas the climax of Year 3. No two land in the same month.
- **The invasion comes in two waves** (§3.5): a cavalry foray against the manors in the first summer, the main hosts against the towns in month 20.
- **The war is the simulation's; the story reads it.** No beat decides a battle, a siege or a raid. A war beat is written for what actually happened.
- **A beat never contradicts an earlier choice.** Where a choice changes what a scene can say, the scene has a variant and a branch rule (§3.6).
- Every word is authored, never model-written. Forks sit on choices, never on hidden dice. An arc is telegraphed before it turns dangerous. No single event cripples a campaign. Prose never names a kingdom (invariant 5).

## 1a. The three arcs

The prologue carries the three arcs of PRD §7. Each opens, escalates through beats and state, and resolves in one of its outcomes; any mix of outcomes closes the chapter (§2).

| Arc | Opens | Escalates through | Resolves |
|---|---|---|---|
| **1 · The Half-Brother**: Duke Tomas covets the throne | the coronation narration; his faction founded at C0-20 from the Act I close (§3.3) | the faction's stages, grumbling → petition → obstruction → conspiracy → revolt (PRD Steps 5 and 7); C0-23, C0-24, C0-27, C0-32 | **reconciled** (C0-36), **marginalized** (C0-37), **crushed** (the conspiracy exposed and punished in C0-32, or the revolt won in C0-34), **conceded** (the king gave him half of the crown in C0-32), **unsettled** (month 36 finds them still against each other, §5.2), or the king **deposed**: game over (C0-35) |
| **2 · The Hungry Crowd**: the food crisis and Cassian's crowds | the hungry year of Act I (§3.4) | grain and contentment, Cassian's chain (C0-25, C0-26), the grain, church and justice laws (§6c) | C0-38: **fed**, **suppressed** (its scars carried into the close) or **co-opted** |
| **3 · Spears in the West**: {raider_realm}'s invasion | the foray (§3.5); Quill's muster report (C0-21, `fact_raider_muster`) | the warnings and the player's readiness on the map; the second wave (§4.1), C0-28 | C0-29, read from the war as it was fought (§4.1): **the border lost**, **the border burned**, **the spears turned**, **they never came on** |

**How an arc ends** *(built: `ChapterArcs`)*. Every ending is a row of `data/story/chapter_arcs.csv`: the arc, its outcome, the condition in the words of a branch's rule (§7.1), the month it may come from, the months in a row it has to hold, and the reason in words. Once a month an open arc takes the first of its rows that holds, and keeps that outcome for good, with the month and the reason. What a scene did stays a flag, and the rows read it: C0-36 sets `arc1_reconciled`, C0-37 `arc1_marginalized`, C0-32 `arc1_crushed` or `tomas_regent`, C0-29 the war's four. Those scenes end their arc, as the answer is given. The hungry crowd's ends by the realm's figures, and the scene follows: a row of `data/story/arc_beats.csv` names the branch an ended arc brings before the council, once, and the first month it may come. Its row `all` brings the chapter's close (C0-40) when every arc has ended.

**How far an arc has come** *(built: `ChapterArcs`)*. Its stages are the rows of `data/story/arc_stages.csv`: it stands at the last of them that holds, and stays where it is while none does. The hungry crowd's and the spears' stages come with a scene (`heard=`), from the king's answer to it on. The half-brother's are his faction's own (`faction_escalation.csv`), and the one that stands is the one the king was last told of (`faction_told=`), so it goes back as well as on, and **a conspiracy nobody has found out is not in the record**. An arc without a stage has not opened. What moved it is kept beside the stage, month by month: the king's answers that `data/story/arc_moves.csv` names, those from before the arc opened with them, and each change of stage that no answer brought, with its reason. A stage moves at the turn of the month and as an answer is given, never for what has not been told.

- **No arc ends before month 13**, and the hungry crowd's not before month 25, when Act III opens.
- **Fed** is grain above 39,600 and contentment above 45 for six months in a row: the lines the bond of the first year asks (§3.4), so the player meets one measure through the whole chapter. **Co-opted** is a second hungry summer in which the crown let Cassian's people feed themselves (`gap_shared`), with a place for them in its order: the guild's charter, the Church's bread, or the king's answer to him in public; and no sermon stopped, no grievance left and no Cassian in the cells since. **Suppressed** is stores shut (`gap_shut`) or sermons stopped, and quiet for six months. Fed is asked first.
- **Two of arc 1's outcomes are no victory of anybody's.** A king who gave away half of the crown has neither made peace nor beaten his brother, and one whose brother still stands against him in month 36 has not settled it. Neither can be told as one of the others, so each is its own.

What the prologue leaves for the next chapter: {neighbor_realm} and {empire_realm} (Isabeau's designs), the Emperor's fate and succession are seeded, referenced and left loaded (C0-39 is the hook); so is the Chancellor's graft file on the paths where he keeps his seat. Malvern's death (C0-30) and the Chancellor's fall over the Louthton grain (§3.2) belong to the prologue.

## 2. Structure and calendar

A tick is a month. The chapter is 36 months.

| Act | Months | Fixed anchors | State-triggered |
|---|---|---|---|
| **I · The Bond of the Louthton** | 1–12 (Year 1) | The Louthton chain; **m4 the foray** (first wave); months 9–12 the harvest, the last reckoning and one of four endings as the **act close** | the foray's beat, a lost town |
| **II · The Rising Wind** | 13–24 (Year 2) | m13 the act opener; **m20 the main hosts cross** (second wave); **m24 Malvern's death**, into Act III | Tomas's faction grumbling → petition → obstruction; the hungry crowd rising; warnings and readiness before the second wave; the war beats |
| **III · The Reckoning** | 25–36 (Year 3) | m25 the act opener (the funeral); m33 the northern letter; **m36 the chapter's deadline** | Tomas's faction conspiracy → revolt, or defused; the hungry crowd resolved |

Rules:
- **Chapter close** fires when all three arcs are resolved, or at month 36 (the deadline rule, §5.2).
- **Game over** (deposition) is possible only in Act III: the faction reaches conspiracy no earlier than month 25.
- **Guardrails** (PRD CH-5): an arc idle for 12 months is pushed one beat; no arc resolves before Year 2.
- **One story beat a month, and one war beat beside it.** A due war beat (`war_*`) opens in the same month's council, after the story beat is answered; it never waits for a month the chain leaves empty. News of a fallen town that comes after the ending is worse than two scenes in one month.
- **Empty months**: a month with any chapter beat rolls no ambient event. Act I fills every month from 1 to 11, so it has no ambient events. Acts II–III carry about 9–11 beats each, so roughly half their months belong to the random pool and to the player's own work on the map.

## 3. Act I — what changes

The 21 beats keep their order and their place in the calendar, and one is added in a council that already sits: C0-06M, behind C0-06. What changes: how the act closes (§3.1–§3.3), the hungry year's numbers and the king's own land (§3.4), the foray (§3.5), and the scenes that contradict an earlier choice (§3.6).

### 3.1 The endings close the act
C0-13…C0-16 keep their flags. Each ending hands over to C0-20 in month 13 through the branch table `c0_br_newyear` *(built)*. After "The reign goes on" the game shows an **Act I close card** (§7.2): "Act I · The Bond of the Louthton", with a line of its own for each ending.

### 3.2 Who leaves the court leaves it in the kernel
The event-effect op `leave_court` moves a character off the court, with a reason, and vacates the seat they hold (§7.1). Used by:
- **C0-12 ① and C0-12P** *(built)*: wherever the book is known, the Chancellor leaves the court and his seat is vacant: before the morning it goes on the table, or when the harvest is counted. Every later scene finds him gone. Act II asks the player to fill it — PRD Step 4's recruitment, which unlocks after Year 1.
- **C0-09 accept (the betrothal)** *(built)*: Ysolde leaves for the north with the envoy, the week the match is sealed (month 8). No later scene of Act I has her in the room; C0-20 finds her place empty, and C0-31 brings her home (`return_court`, §7.1). `c0_ysolde_betrayed` says that she had told the king about her dowry first; Acts II and III may read it.
- **C0-14 The Compromising King**: Tomas gives up the wardenship and retires to his estates — off the office, not off the board. He stays a character and a faction leader.

### 3.3 Tomas's faction is founded at month 13, from the act close
In Act I Tomas moves only through authored beats (the withheld grain included); the faction system does not run for him. C0-20 founds his faction (§7.3) according to the ending: each of its variants belongs to one act close, and every answer to it founds the faction that row names *(built)*. The prose of C0-20 shows what his friends do and names no faction.

| Act close | Faction starts at | Starting members | Also |
|---|---|---|---|
| **C0-16 The Empty Winter** (`coup_pending`) | **petition** (stage 2) | the three riders: Ashvale (Corina), Harrow (Edgar), Weighhouse — the Queen as a provisional member, hidden from the player until C0-27, or until his Spymaster finds her | highest power; Edgar and Corina's feud makes the faction's cohesion low, the player's lever for `FACTION_SPLIT`; the Chancellor's seat is vacant wherever the book was known |
| **C0-13 A Just Beginning** (`aymer_resentful`) | grumbling (stage 1), deepest grievance | Tomas alone; recruits later | the Chancellor's seat vacant; Aymer's grudge waits for Act III |
| **C0-14 The Compromising King** (`tomas_retired`) | grumbling, low power, slow | Tomas alone | where the truth was buried, the Chancellor is still Tomas's partner and a likely insider; after C0-14P his seat is vacant |
| **C0-15 The Iron Crown** (`brotherhood_underground`) | grumbling | Tomas alone | its weight falls on the hungry crowd: the Brotherhood is underground; the Chancellor's seat is vacant wherever the book was known |

How deep the grievance is, is the commitment the faction begins with: 75 after C0-16, 70 after C0-13, 60 after C0-15, 45 after C0-14. Who holds the Louthton's keys (`c0_warden_tomas` / `c0_warden_crown` / `c0_warden_split`) adds to or takes from the faction's power, and so does his living retired on his estates (`data/council/faction_leverage.csv`): grain is leverage.

### 3.4 The hungry year

*Built.* The rules as built and the measured runs are below the statements.

The opening says the realm is short of food. The numbers say otherwise: with every beat answered and no order on the map, the stores grow by about 4,300 a month, unrest stays at 0, and the purse and the stores both clear their lines by the reckoning whatever the player chose. Only contentment and unrest can fail the bond. The food crisis has to exist in the state before the arc that is built on it can work.

Lowering the opening stores alone does not do it: two months of income refill them. The shortage is in the **yield**: the realm's grain lands give less until the first harvest (a cause the player can read on the card, with its end date), and recover with C0-11.

The balance is right when all of these hold, measured with no map orders over every policy the path test walks:

- At C0-07 the valley's six thousand is at least a third of the civil stores *(tune)*.
- A king who refuses every relief sees unrest before the harvest from the hunger itself, not only from the choices' own lines.
- Each of the four figures is the one that fails on some path.
- The most expensive answer to every beat misses the purse unless the player also earned something on the map; the most aggressive answer to every beat misses the peace or the people.
- All four endings are reached, *The Empty Winter* by at least a quarter of the policies *(tune)*.

The bond's thresholds are set last, from those runs.

**As built.**
- **The lean year**: the reign begins under the hazard `Dearth` (`opens_reign` in `data/army/hazard_kinds.csv`, laid by `Hazards.open_reign`), whether or not the council is heard, over the manors of the player's realm whose chief good is grain, cattle or sheep. It lasts 8 months, so it ends in month 9 with the harvest. There the chief good yields 250‰, and each month the realm pays +1.5 unrest and −1.5 contentment, all from `data/army/hazard_kinds.csv`. The province card shows it with its months left.
- **The granary opens short**: the crown's civil stores start at a quarter of its month (`start_crown_civil_months`, `data/realm/balance.csv`); the lord's own stores keep `start_civil_months`.
- **The prices** of the costly answers were raised so the dearest road spends past the 6,000 the purse line leaves (`ECONOMY_SYSTEM.md` §11): the informers 1,500, the crown's clerk 2,000, the hunt 1,000, revoking the wardenship 4,500, half the keys 1,500, the charter's warehouse 1,500, the Marshal's ride 3,000, the treaty 2,500.
- **The king's own land** (C0-06M, The Steward's Accounts): behind C0-06 or C0-06P, in the same council, the Steward shows the king that he holds seven grain manors with no mill or granary on any. *Show me* opens the MANORS layer on the card of one of them, *see to it* has her begin a mill there from the lord's stores, *another day* does nothing. At C0-11 each mill or granary standing on a grain manor of the crown's adds 500 to the harvest (`harvest_work_grain`), up to 3,500 (`harvest_works_cap`, both in `data/story/balance.csv`), as a ledger line of its own beside the valley's 12,000 or 2,000.
- **What the works may not do**: the cap stays under what the valley's relief is worth (12,000 back for 6,000, against 2,000), so running the land well makes up for a part of a shut granary and never all of it.
- **The bond**: `treasury>13500`, `grain>39600`, `unrest<25`, `peasant_contentment>45`, read as month 11 opens, whether or not the council has been answered so far; the chain itself reckons then on every road where no matter is left waiting for a month: C0-10 costs a month, and a road without it waits one more month after the harvest (`c0_br_reckoning`).
- **The iron bond**, for a king who burned the mills (`c0_path_suppress`): the same purse and stores, `unrest<35`, and contentment is not read. *The Iron Crown* then pays 2,000 gold for the mills.

**Measured** with `tools/balance/chapter0_balance.gd` (beria, seed 44, no map orders; the six named policies of `tools/balance/chapter0_policies.gd` and 22 random ones):
- C0-07 opens on 14,700–17,400 of civil stores, so the valley's 6,000 is a third or more on every policy. Before this the stores were 36,000–39,000.
- At the reckoning the purse is 11,523–22,723, the stores 34,161–43,761, unrest 0.7–42.5, contentment 9.5–65.9. The stores are a sum: 33,361 on every road, and then what the choices, the works and the grain law moved (C0-07, §6c: opening the stores takes 100; the ration halves what the court eats, 450 by the reckoning).
- The stores line stands between 39,261 and 39,761. The king who fed the valley and did nothing else has 39,261: one mill on his own land takes him over. The king who shut the stores has 35,811 with nothing built and 39,311 with every work the harvest counts; the one who sold has 35,361 and 38,861. What takes either over the line is a choice that opened another road for the grain, such as naming the sickle (4,000), and no work alone. Played with a mill ordered on each of the seven manors in month 5, all seven stand by the harvest and add the 3,500.
- The costliest answers fail the purse (11,523), and the stores by less than one mill. The aggressive ones fail the stores and the peace (34,611 and 42.5). The stores fail alone on four policies, the people on two and the purse on one. Unrest fails alone only on the road of the burned mills (suppress, refuse the relief, deny the charter, name the sickle: 44), and there only with two works standing, for its stores are 38,611 without them; elsewhere contentment fails with it.
- All four endings are reached, and *The Empty Winter* on 23 of 28 policies.
- The lean year's toll is +12 unrest by the harvest, apart from any choice.
- `tests/simulation/test_hungry_year.gd` holds the statements to five of these policies.

### 3.5 The first wave: the foray

In the first summer some sixteen hundred riders cross the border for plunder. The player learns sight, couriers, marching and one small battle, with a manor at stake and not a town.

- **When**: the hosts' rows in the pack's `raid_hosts.csv`. The raiders cross on day 105 *(tune)*, in month 4, between The Ledger and The Duke's Offer. The border rumour comes a week before.
- **Who**: the raider host's cavalry units only, not their whole regiments. The two full regiments are about 4,300 men.
- **What they may attack**: manors, never a town. This is a rule of the host's doctrine, not a hope about its strength: left free, the cavalry alone chooses a town with no garrison, beats its militia and holds it by day 122. The doctrine's `target_kinds` column names the kinds of target a host may take.
- **Who meets them**: the houses (`ECONOMY_SYSTEM.md` §5.2–5.3). The king's own men stand at the capital and cannot reach the western march in time. Left alone, the house of the threatened march defends its own land unsummoned and turns the foray back in about two reigns of three; in the rest the riders slip past it out of sight and go home, seldom with much. Summoned and led at them, its men turn it back nearly always, and lose more men in doing so. The border rumour's letter carries the summons of that house, the controller of the province of the realm's town nearest the gathering host, and its men, once come, are the king's to send at the riders. `tests/simulation/test_raid.gd` plays both.
- **When they leave**: when beaten, when short of food, when nothing in reach is worth taking, or 30 days after crossing *(tune; the doctrine's `leave_after_days`)*. The foray is over before C0-07.
- **What it leaves**: the plundered manors' Raided hazard, and, if any rider is taken prisoner or the field is held after a battle, **new foreign silver with no mint's mark** in a saddlebag (`foray_silver_seen`) — the first plant for twist 1.

| Id | Title | When | What happens |
|---|---|---|---|
| W-02 | Riders in the West | the first council after the foray ends (no column of it left on the crown's land) | Three variants, read from the state by the branch `war_br_foray`: turned back (once a round was fought it left the crown a battle's field, beaten or drawing off alone, with a third of its men in it (`GAME_RULES.md`, `host_beaten_permille`); or it gave itself up), gone home loaded (at least 50 gold of plunder, *tune*), gone home with little. The Marshal and the Steward disagree about what the border is owed. Choices: pay the plundered manors' losses, spend it on patrols, or let the lords of the march bear it |

W-01 (*A Town Lost*) stays as the beat for any fallen town, in either wave.

### 3.6 Scenes that contradict an earlier choice

*Built.* Each gets a variant with its own id, chosen by a `branch:` rule. A variant shares its original's illustration.

| Scene | What it says now | When that is false | The variant |
|---|---|---|---|
| **C0-06** The Duke's Offer | The Duke is at ease and asks to keep the keys | the book was read to the council (`c0_ledger_public`) | **C0-06P**: he makes the same offer to a room that has heard the figures. The Chancellor keeps his chair only until the harvest is counted. The choices are the same; leaving Tomas the keys now costs legitimacy |
| **C0-12** The Last Reckoning | "If that book is ever put on the council table"; the book can be sold for silence | `c0_ledger_public`, or copies were sent out (`c0_ledger_shown` by C0-10) | **C0-12P**: the book is known and only the judgment is left. ① Break him before the council (sets `c0_ledger_shown`, so the ending is *A Just Beginning*). ② Let him resign with his lands (*The Compromising King*, known and forgiven). ③ Say nothing. No hush money: there is nothing to hush. Whatever the king decides about Tomas, the Chancellor loses his seat here: the harvest is counted |
| **C0-13** A Just Beginning | He takes off the chain of his office | the crown took the keys (`c0_warden_crown`) | **C0-13K**: he has no office to give back; he gives up his chair at the table |
| **C0-14** The Compromising King | The guild's book is sealed; Cassian walks in and asks whether the men are still in the room | no charter was granted (neither `c0_charter` nor `c0_charter_tithe`) | **C0-14L**: there is no guild and no book. The widow who keeps the list comes alone and asks for the list back. Where Cassian is held the scene is **C0-14LH**: she asks for him too |
| **C0-14** The Compromising King | "Done quietly"; the truth was buried | the book was known and Tomas was let go (C0-12P ② or ③) | **C0-14P**: everyone in the hall knows, and everyone has agreed to have forgotten |
| **C0-15** The Iron Crown | Nothing of the book | the king put the book, or his brother, before the council (C0-12 ① or C0-12P ①) | **C0-15P**: the book is heard, and Tomas asks which of the two of them burned the mills. No judgment follows |
| **C0-16** The Empty Winter | Nothing of the book | as above | **C0-16P**: the council looks longer at the four figures than at the book, and puts the judgment off until the thaw. Tomas stays at liberty, so the three riders still go out |

The branches: `c0_br_offer` (C0-06 or C0-06P), `c0_br_reckoning` (C0-12 or C0-12P), `c0_br_ending`, and `c0_br_spared` for C0-12P ② and ③. The last has no road to *A Just Beginning*: copies sent round the valley in the autumn set `c0_ledger_shown`, and they do not break a man the king then lets go. In C0-12 ① and C0-12P the Chancellor leaves the court (`leave_court`, §7.1); his seat stays vacant until it can be filled (§3.2), and the Steward brings what he brought. C0-13 and C0-13K find his chair empty.

Where one wording is true on every road, the scene has that wording and no variant: Tomas is "your brother" wherever the keys may have left his hand (C0-08, C0-14, C0-16). Who brings a beat follows its scene (`data/story/event_presenters.csv`): the Chancellor does not bring the book that convicts him (C0-05), nor the private talk about it (C0-12).

The random pool keeps to what the chapter left. An event whose prose needs a Chancellor, whoever it is, asks for `seat_filled=chancellor` (EV-05, EV-20), and Cassian's sermons in the market towns are the chapter's own (C0-26; EV-10 is out of the pool).

C0-14L wins over C0-14P where both hold. `held=char_prophet_cassian` is true while he is in the cells: C0-08S ① lets him go (`free`, §7.1).

### 3.7 Who paid for the knife

*Built in Act I and C0-20*: the flags below are set, and the chapter walk checks them. C0-32 settles the knife and the strongbox where they are still open, and C0-36 the knife where C0-32 did not.

**The Chancellor paid**, through a clerk of his counting-house: the ledger was coming to the king in a preacher's coat, and it was his hand in it. **Tomas learned of it afterwards and kept silent.** He did not order it, which is what leaves a reconciliation possible.

- `c0_attempt` is set on both summons paths, C0-04S as well as C0-04A: the man in the corridor carried the same knife.
- **The hunt was paid for** (C0-04A ①, which sets `c0_knife_hunt`, and nothing else does): Quill's answer is in C0-20, which reads that flag. It is a matter of its own, C0-20K, opened behind the New Year's Council in the same month. If the Chancellor still sits, the king holds the proof (`knife_traced`) and may remove him then, or keep it. If he has gone (C0-20KC), Quill's people have taken him on the river road and he confirms it from his cell; it is the one road that puts him there, and `held=char_chancellor` says so wherever the king has him.
- **No hunt**: the trail is cold until C0-32, where the Spymaster's coverage turns it up with the rest.
- **Tomas's silence** is a line he must answer in C0-32 or C0-36, whenever `c0_attempt` is set.
- A king who never summoned Cassian never sees the knife, and no beat mentions it: a scene, choice or outcome line that speaks of the knife after C0-04 plays only where `c0_attempt` is set, and a random event that does carries `flag=c0_attempt` in its trigger.
- **Somebody else may be Chancellor from month 14** *(built)* (`COUNCIL_SYSTEM.md`, "Filling a seat"). C0-32 speaks of Aldwin Reeve by name and in the past, which stays true; C0-37S puts Lady Corina on a bench, so with her as Chancellor C0-37 plays instead.
- What C0-20, C0-32 and C0-36 read: `c0_attempt` (the knife was seen), `c0_knife_hunt` (the hunt was paid for), `holds=chancellor:char_chancellor` (whether he still sits, he and not whoever was given the seat after him). `knife_traced` is set in C0-20 itself, by Quill's proof, whichever way the king answers it.

`c0_ledger_quill` is answered too: the book in Quill's strongbox comes back as his offer in C0-32, and what he asks for it depends on his opinion of the king.

## 4. Act II · The Rising Wind (months 13–24)

New beats continue the prologue's ids: Act II is C0-2x, Act III C0-3x (`c0_20j` … in `data/story/chapter_events.csv`). C0-20 to C0-27, C0-30 to C0-33 and C0-36 to C0-40 are built. C0-23, C0-24, C0-32, C0-33, C0-36 and C0-37 are off the chain: the faction brings them (§7.3); so are C0-38, which its own arc brings, and C0-40, which the last of the three does (§1a). They yield the council's first place to any other beat, as a war beat does. C0-22's answers schedule C0-25 (`c0_br_gap2`), and C0-22W beside it, which leads nowhere. Every answer to C0-25 schedules C0-30 six months on, and opens C0-26 before it or nothing (`c0_br_sermons`), and C0-27 or nothing (`c0_br_counting`). C0-30 leads to C0-31 (`c0_br_funeral`), and the lament behind it schedules the Spymaster's word in month 26 and C0-39 in month 33, where the chain ends. C0-28 and C0-29 are war beats (`war_03*`, `war_04*`): they follow the hosts on the map and not the chain, and open behind the month's story beat. The scenes of C0-30 and C0-31 say nothing of how the war went.

| Id | Title | When | What happens | Who |
|---|---|---|---|---|
| C0-20 *(built)* | The New Year's Council | m13 · anchor | Opens Act II in four variants keyed by the act close (`c0_br_newyear`): C0-20J after the just beginning, C0-20C after the compromise, C0-20I after the iron crown, C0-20W after the empty winter, each with a second text (…N) where a betrothed Ysolde is already in the north and her place is empty (§3.2). The Queen comes to the council unasked with her family's reckoning; the king gives her a chair, leaves the table as it was, or answers what the winter left. Behind it Quill reports on the knife where the hunt was paid for (C0-20K, C0-20KC; §3.7). Every answer founds the faction (§3.3). From the next month an empty Chancellor's seat can be filled (`COUNCIL_SYSTEM.md`, "Filling a seat") | the council; **the Queen's first appearance**; Malvern, failing |
| C0-21 *(built)* | The Muster in the West | m14 · anchor | Quill's muster report (`fact_raider_muster` reaches the king): **arc 3 opens in earnest**. The foray was a purse being weighed; this is an army. Quill adds that the raiders are paid in foreign silver (the plant for twist 1), and the king who saw the saddlebags already knows its look (C0-21S, on `foray_silver_seen`). Choices set the opening posture — scouts (500 gold; the king knows the muster better, 90 against 60), an inquiry through Envoy Petra, drills at once (1,200 gold, army quality +5), or **decreeing the host's military laws** (§6c) *(tune)* | Spymaster, Marshal, Petra; Osric only in the report |
| C0-22 *(built)* | The Princess Comes Home | m15 · anchor | Nora returns from the army for the war council, in O-kala colours (§6a): father and daughter, stepdaughter and Queen, heir and uncle at one table. She asks her father why Malvern never meets her eyes (the plant for twist 2). She is already a commander of the crown's; the question is which command. Choices: give her the western regiments, keep her at court as heir, or send her back to the ranks (`nora_west`, `nora_heir`, `nora_ranks`). The first is a promise for the day they come: a commander leads one unit, so she keeps the one she has until a command over several is designed | **Nora's first appearance**, Marshal, Queen, Tomas, Malvern |
| C0-22W, C0-22E *(built)* | Forty Pounds of Wax; The Empty Place | m17 · anchor | Two small matters that the past has left in the chests, in one council (`REALM_HISTORY.md` §6). The Steward has found a yearly payment of wax to a monastery that nobody can explain: pay it, strike it out, or pay it and send somebody with the cart (`wax_paid`, `wax_stopped`, `wax_asked`). With the old books has come up the deed by which the last king resigned, and Nora sees that her mother's house never sealed it: write and ask them, have her seal it, or put it away (`seal_asked`, `seal_offered`, `seal_left`). They cost next to nothing, lead nowhere in the prologue, and explain nothing | Steward, Nora |
| C0-23 *(built)* | The Formal Petition | faction ≥ petition, from m16 (`c0_br_petition`) | Tomas and Corina put an **explicit demand** before the council, with Edgar's seal beside hers. It is a law, by what stands already: a tax of three where it is four or more (C0-23), the Church's endowment where the tax is low (C0-23C), and where they have both, the king's hand to it that neither will be taken back (C0-23P). Choices: grant it (`petition_granted`; the faction's commitment falls and takes about a year to come back), give Edgar the meadow he and Corina quarrel over (`petition_split`), or refuse (`petition_refused`) *(tune)*. Whatever the answer, Corina and Edgar are its open members from then on. The clearest warning the arc gives | Tomas, Corina, Edgar |
| C0-24 *(built)* | Open Obstruction | faction ≥ obstruction, from m18 (`c0_br_obstruction`) | Nobody refuses the king anything. The houses of the faction's open members hold back half their dues, lay his decrees aside in their provinces, and are slow to answer a summons, so that before the second wave their levies come in short. A second text (C0-24W) plays while a host of that wave is in the realm. Choices: find places for them (2,000 gold; `obstruction_bought`: the faction loses power), send the crown's officers into their halls (800 gold; `crown_officers`: dues and decrees are obeyed again, and the faction hardens), or say it to Tomas before the council (`obstruction_named`: the others cool, he does not) *(tune)* | Tomas, Corina, Marshal |
| C0-25 *(built)* | The Hungry Gap Again | m18 · anchor | The valley's second hungry summer: **arc 2 heats up**. Five variants by what Act I left of the Brotherhood, the first that holds (`c0_br_gap2`): C0-25U the cellars underground (`brotherhood_underground`), C0-25G the chartered guild's book (`c0_charter*`), C0-25M the shoes at the gate for the man who was tried (`c0_martyr`), C0-25L his list from the cells (`held=char_prophet_cassian`), C0-25 the society whose charter was refused, which no longer asks. Each offers three answers, and each answer leaves the flag of where it leans: the crown feeds them (`gap_fed`: 12,000 grain and the grain law `release`), they are let to feed themselves with the crown's help (`gap_shared`: 6,000 grain; it lets a held Cassian out), or it is stopped (`gap_shut`: the grain law `ration`, or for the shoes a harsher `justice_severity`) *(tune)* | Cassian, Steward, Tessa, Chaplain |
| C0-26 *(built)* | Sermons in the Market Towns | m19, where unrest is above 30 or contentment below 35 *(tune)* once C0-25 is answered | Cassian draws crowds again, in EV-10's place. Where he is in the cells others read his sermon (C0-26H). Choices: stop it (`sermons_stopped`), let the Church answer with bread (1,000 gold and the church policy `endow`; `church_bread`), answer him in public (`prophet_debated`; it lets a held Cassian out), or let it be (`prophet_grievance`). The Chancellor has no part in it: his chair may be empty | Cassian, Chaplain, Marshal |
| C0-27 *(built)* | The Queen's Counting-House | m20, decided when C0-25 is answered (`c0_br_counting`): `coup_pending`, or the treasury below 4,000 *(tune)* | The eve of the second wave, and an army to feed. The Queen takes the king across the square to the house she was married out of. **The crown is short** (C0-27): the Weighhouse will pay for six years of the salt duty; he takes it (`weighhouse_salt`), borrows of Tessa's weavers instead (`guild_money`), or asks the Queen what she would do (`queen_asked`). **The third rider was theirs** (C0-27W): she shows him the line in the day-book and chooses as he asks her to: her husband (`queen_husband`; she leaves the faction, and her family calls in its small debts), her house (`queen_house`; its money, and she stands with the faction openly), or both in secret (`queen_secret`; she leaves it and goes on dining there, which C0-32 reads) *(tune)*. **He has seen her in the faction already** (C0-27K, chosen as the scene opens): the same matter and the same answers, and only the rider is news to him. Where she has been bought away since, he has settled it, and she says no more of it: C0-27 opens in its place if the treasury is below 4,000 that month *(tune)*, and otherwise nothing | Queen, Steward, Tessa |
| C0-28 *(built)* | The Spears Come | m21, the first council after the main hosts cross (W-03) | The war opens. The beat sets the king's posture and decides no outcome. Six entries: by what Nora was given in C0-22 (`nora_west`, `nora_heir`, or neither), each with a second text where the reserve stayed at home, one column short of the muster Quill counted. Choices: ride to the army (`spears_rode`: the king's journey begins on the map), hold the council together at home (`spears_home`), offer a parley through Petra (`spears_parley`: it stops nobody), or stay and proclaim one of the articles of war (§6c) *(tune)* | Marshal, Nora, Hale, Edgar |
| C0-29 *(built)* | After the Spears | the council after the last host has gone home or been broken, and later than the one that heard of the crossing; at the latest m23 (W-04) | The aftermath, in the variant the war earned (§4.1). **Twist 1** (§6b) opens behind its answer. **Arc 3 resolves here** | by outcome |
| C0-30 *(built)* | The Old Man's Last Night | m24 · anchor | Malvern dies (`die`, §7.1), whatever is answered; **Act III begins**. **Twist 2** (§6b): instead of a bequest, a confession — he let the late queen die. The king's choice, one of three: tell Nora himself (`nora_told`: she thinks better of him and is further from him, and nearer to the Queen), let the secret go to the grave (`malvern_secret_buried`: the king's own health pays), or have it read out in the hall and take back Malvern's honours (`malvern_shamed`: legitimacy −6, and the old man's house) *(tune)* | Malvern, the king |

Eleven beats, four state-triggered: about 9–11 in a given playthrough.

### 4.1 The second wave

The main host and the reserve leave their quarters and stand at their camps from day 361 *(tune; `camp_day` in `raid_hosts.csv`)*, the first of month 13, a month before the council hears of the muster (C0-21); until then nobody meets them. They cross on days 595 and 598 *(tune)*, at the end of month 20, with a border rumour of their own a week before. The date is set by the council: in trial runs with no orders a town falls nine days after the crossing, so the hosts cross just before a council sits and C0-28 opens on the news, not after the loss. They fight by the ordinary rules of `GAME_RULES.md`: they besiege towns, raid manors, hold what they take, go on from it after `hold_days` and go home when beaten or starved. Nothing in the story moves them. The main host's `hold_days` is 60 *(tune)*. Left alone it goes on from its first town on day 665, once C0-29's time is up (day 660), has taken two more by month 25, and is beaten before the fourth and on its way home in month 28, before the revolt can come (m33); at 90 days it is still taking towns in month 34. A king who summons the houses wins the first town back before the host moves.

C0-29 reads what happened since they crossed (`war_br_after`). The first row that holds wins, and every answer leaves the row's flag:

| Outcome | Flag | Read from the state | What the aftermath says |
|---|---|---|---|
| **The border lost** | `border_lost` | the enemy still holds a town of the crown's (W-04L), or one of the hosts is still on the crown's land when the time is up (W-04S) | The war is not over; the council has to sit anyway. Tomas makes use of it: his faction gains power |
| **The border burned** | `border_burned` | a town fell and is the crown's again (W-04B), or the two hosts together carried off 150 gold or more *(tune)* (W-04P) | Won, and it does not look like it. Unrest in the west; the levies' lords present their bill |
| **The spears turned** | `spears_turned` | no town fell, and they fought, besieged or raided | Glory, and whose it is. Where they left the crown a field it is the king's if he stood there (W-04TK), or else Nora's if a unit of hers held it or he gave her the west (W-04TN), or else, where a host was beaten on it, the Marshal's (W-04TM). Where they left none it is nobody's (W-04T). Tomas is held in check |
| **They never came on** | `spears_never_came` | the hosts went home with no battle, no siege and no raid (W-04Q) | The hardest outcome and the quietest. The Steward has the cost of it |

- **The time is up** `war_aftermath_days` after the last host crossed (62, *tune*: the last day of month 22), so that C0-29 opens in month 23 whatever the war is doing. In trial runs with no orders the main host takes a town on day 604 and holds it, so a king who does nothing hears *the border lost*.
- **Every outcome is survivable.** A town still held when C0-29 plays stays held, and can be retaken in Act III; the arc is resolved as *lost*, and the chapter's close says so (§5.3).
- **Readiness is what the player does on the map**: recruiting, garrisons, works, supply, laws. No order exists only to raise readiness (PRD RD-2).
- **The reserve is the north's silver.** Where the king closed the river road (`c0_smuggling_cut`) the reserve host does not come. This is how twist 1 makes the second wave weaker, and C0-28 says it: one column short of the muster Quill counted. Tribute paid to {raider_realm} in full for the three months before the reserve's day keeps it home too (`ECONOMY_SYSTEM.md` §7); where the road is already closed, the tribute order says it buys nothing more.
- The second wave is over, or C0-29 has played, before Malvern dies. If the faction has reached obstruction, Tomas's lords are slow to answer, but their revolt cannot come before Act III.

## 5. Act III · The Reckoning (months 25–36)

### 5.1 Beats

| Id | Title | When | What happens | Who |
|---|---|---|---|---|
| C0-31 *(built)* | The Funeral | m25 · anchor | Malvern is buried, in the text C0-30 earned (`c0_br_funeral`): C0-31 with his honours and his secret, C0-31T with his honours and Nora told, C0-31S without them; each again (…N) where Ysolde comes home from the north. The council realigns: the king speaks, or lets Tomas speak, or shares the old man's work out; without honours, he stays by the grave or gives the body back to its house. Behind it, in the same council, Corvin sings the lament, which shows where the crowds stand (`c0_br_lament`): C0-31F with the crown that fed them, C0-31G to themselves, C0-31C in silence at a crown that shut its stores or stopped the sermons. Tomas stands at the graveside and afterwards speaks with Nora alone: a month later a Spymaster in his seat reports it (C0-31Q, the plant for twist 3), and an empty seat says nothing | the council, Nora, Tomas, **Corvin's first appearance**, Ysolde (home for the funeral if she went north) |
| C0-32 *(built)* | The Conspiracy | m25 to m35, the faction at conspiracy, and somebody has found it out (`c0_br_conspiracy`, asked each month) | In three texts, by who found it out: Quill with the war chest, where it was kept as evidence and a Spymaster sits (C0-32C); the Queen, where she went on dining at Tomas's table (C0-32Q); or Quill's people, where he was sent out in the last six months *(tune)* (C0-32). Otherwise nothing is said, and the next beat comes without warning. The king is to be taken ill at the hunt at Ashvale, and to resign the crown to his brother. He **arrests** Tomas (`hold`, `arc1_crushed`: arc 1 crushed, the faction over; the ledger in Quill's strongbox is read out where it is there, for a price by his opinion of the king), **confronts** him, with the knife where it was seen (`conspiracy_named`, `knife_answered`), **strikes first** at Ashvale and Harrow (`struck_first`; both leave the faction) or **concedes** half of the crown (`tomas_regent`; the faction is over) *(tune)*. The knife and the strongbox are settled here if they are still open (§3.7) | Spymaster, Queen, Tomas, Corina |
| C0-33 *(built)* | Cousins | m27 to m35, asked each month (`c0_br_cousins`): `aymer_resentful`, or the faction at conspiracy or beyond, whether or not the king has found it out | **Twist 3** (§6b): Tomas has sent Aymer to Nora with an offer. In four texts, by how she learned of her mother's death: her father told her (C0-33), it was read out in the hall (C0-33S), or Aymer is the first to tell her, and she brings it to her father all the same (C0-33D) or is gone in the morning (C0-33N). Then the king decides about Aymer: he **goes home** (`aymer_home`), he is **held** at court (`hold`), or he is **asked what he wants** and stays with the king (`aymer_kings`), who pays for it with his father's chair where Aymer saw it taken away *(tune)* | Aymer, Nora, Tomas |
| C0-34 *(written)* | Open Revolt | faction ≥ revolt | Civil war, fought on the map (PRD FS-3): the rebels' provinces defect and their units, Nora's among them if she went over, take the field as a hostile host. It opens in one of four texts: nobody found the plot out, and the king wakes at Ashvale, where he **signs** (C0-35S), **walks out** (`revolt_fled`; the rebels have three days' start) or **asks** what Tomas means to do with the crown (`tomas_let_go`, where his opinion is 10 or more *(tune)*), or he was with his army and a rider finds him (C0-34A); he had named the plot, and Tomas sends him the pen (C0-34K); or any other way (C0-34O). Behind it come the Marshal, whose brother is out with Tomas (C0-34M) or who has gone over himself (C0-34B); the Queen's list, where she has gone over (C0-34Q); and Nora: her sword, where she went over (C0-34D), or her asking for the vanguard (C0-34N). A month later Tomas may come for terms (C0-34T, §6c): everybody goes home (`revolt_terms`, arc 1 *marginalized*), he is given half (`tomas_regent`, *conceded*), or the war goes on. Read from the war as it was fought: won = arc 1 **crushed** (C0-34V: the block, a cell or the border), with Nora's return behind it (C0-34VN); lost → C0-35; not over by month 36 → *unsettled*, with a page of its own in the close (C0-40TO) | Tomas, Marshal, Queen, Nora, Hale, Edgar |
| C0-35 *(written)* | Deposition | the revolt lost, or the crown signed away in C0-34 | **Game over**, with its own authored scene and card. Three texts: the war was lost (C0-35), and Nora stood with Tomas (C0-35N), or the king signed (C0-35S) | Tomas, the king, Nora |
| C0-36 *(built)* | Between Brothers | m27 to m35, asked each month while the faction stands and keeps no secret (`c0_br_brothers`): Tomas's opinion of the king 20 or more *(tune)*, and no promise to him broken. In 36 trial reigns of answers alone, only the king who chose for his brother at every turn came past it (28), and the next best had 10, a kept promise short of it | One candle again, answering C0-12: he has done the sum, and it no longer comes out in his favour. Where the knife was seen and he has not answered for it, he says instead what he knew (C0-36K; `knife_answered`). The king **makes peace** with him, there or before the whole council (`arc1_reconciled`; the faction is over: arc 1 **reconciled**), or **sends him home** (`brother_refused`: he thinks far worse of the king, his party hardens, and he does not come again) *(tune)* | Tomas, the king |
| C0-37 *(built)* | The Duke Alone | m27 to m35, asked each month (`c0_br_alone`): the petition was answered, and the faction stands in name only: nobody is in it but Tomas, or it has fallen back to grumbling | He asks the king what becomes of him, since there is nobody else left to ask. Two texts: the lords were won, bought or let go (C0-37), or the king struck first (C0-37S). Sent home (`tomas_sent_home`; he leaves the court), kept at court without a party (`tomas_kept_near`), or set to mend the valley's bridges (`tomas_put_to_work`) *(tune)*. Every answer ends the faction: arc 1 **marginalized** (`arc1_marginalized`) | Tomas, Corina, Edgar |
| C0-38 *(built)* | The Valley's Answer | m26 to m36: the first council after arc 2 has ended (`c0_br_valley`). Most reigns settle it in m25, the council of the funeral and the lament, so it waits a month *(tune)* | Eight texts, by how the arc ended, where Cassian is and what the king did, since any of these may meet: **fed**, with Cassian at liberty (C0-38F: nobody has written, and he cannot think what to ask for) or in the cells (C0-38FH: he asks what he is still in there for); **co-opted**, by his place in the crown's order: the guild's scales (C0-38G, `c0_charter*`), the Church's trestle (C0-38B, `church_bread`) or the market cross on the first Monday (C0-38D, `prophet_debated`); **suppressed**, by the shut stores (C0-38S, forty hearths fewer), with Cassian in the cells (C0-38SH, where he has stopped quarrelling), or by the last month alone, where the crown did neither (C0-38W, m36). The answers set no flag, for the arc keeps its outcome; two of them let Cassian out *(tune)* | Cassian, Chaplain, Steward, Tessa, Ysolde, Marshal |
| C0-39 *(built)* | A Letter from the North | m33 · anchor: every answer to the lament schedules it (`c0_br_letter`) | {neighbor_realm}'s queen has made herself Protector of {empire_realm} and expects her neighbours to come in the spring and kneel to the Emperor. The Emperor's plight is in the letter, in one small line under his name. Three texts: C0-39S where the war chest was found (twist 1), C0-39C where the king named the sickle, C0-39 where neither. Choices: greet the Protector (`north_acknowledged`), write to the Emperor alone (`emperor_answered`), or send no answer (`letter_unanswered`) *(tune)*. Petra goes home whatever is answered (`leave_court`). The hook for the chapter after the MVP | Petra; Isabeau and the Emperor in the letter |
| C0-40 *(built)* | The Chapter's Close | m34 to m36: the first council after all three arcs have ended (`c0_br_close`), once no beat of the chain is still to come. Not before m34 *(tune)*, because its last page tells what came of the answer to C0-39. Where only m36 ends the hungry crowd's arc, it opens behind C0-38 in the same council | The Steward reads out the crown's roll of the three years, five pages in one council, each in the text the reign earned: **Act I** by its ending (C0-40J, C, I, W); **Tomas** reconciled, crushed, conceded, marginalized by the king's answer or by the deadline, or unsettled (C0-40TR, TC, TG, TH, TD, TU); **the valley** fed, co-opted or suppressed (C0-40VF, VG, VS); **the west** lost and still held by the enemy, lost and since got back, burned, turned, or never come on (C0-40WL, WR, WB, WT, WN; §5.3); and **the hook**, what came from the north after the king's answer to its letter (C0-40NP, NE, NS). Each page has one answer, and no answer changes a figure. The last sets `chapter_closed`, on which the chapter-close card waits (§7.2), and the reign plays on | Steward |

### 5.2 The deadline rule
- **From month 33, forced escalation**: a faction standing at obstruction or conspiracy makes its move — C0-34 is forced, so the chapter ends on its climax rather than trailing off.
- **At month 36, anything unresolved resolves** *(built, the last rows of each arc in `chapter_arcs.csv`)*: a faction at petition or below → arc 1 *marginalized*, one at obstruction or beyond → *unsettled*, which the forced revolt will leave to few; arc 2 by its metrics at that moment → *fed* if over its lines, else *suppressed* (written as a crowd quiet because it has to be); arc 3, where no host ever crossed and C0-29 never played → *they never came on*.
- **Fairness**: deposition can only come in Act III, and only after the player has seen the petition and the obstruction. The conspiracy can be missed only by a king whose Spymaster's seat is empty or whose Spymaster misses it, without the war chest kept as evidence — the price of that seat (PRD FS-2, COUNCIL_SYSTEM.md §Factions). Nora's defection (twist 3) adds to the faction's power but never by itself deposes the king.

### 5.3 A lost town beside the revolt

A town still held in Act III changes nothing about C0-34: it is forced from month 33 all the same, no terms are offered for the town, and the revolt does not count it. The town is a wound and not a second front, because a garrison never sets out from its town, and in trial runs the hosts have made their last attack by month 28.

- **Who gets there.** A king who calls his houses when the host crosses wins the first town back within three weeks and loses no other. Only a king who leaves the war alone reaches Act III with towns lost.
- **What he has.** In two trial runs a king gave no order until month 28 and then fought for his three lost towns. At month 33 he had won back none in one run and two in the other. The towns still lost held 5,900 and 1,900 of the enemy's men; he had about 6,000 men of his own, 12,000 to 14,000 of the houses' and 23,000 gold. So C0-40 can close on towns that stay lost: its page of the west has a text for a town the enemy still holds (C0-40WL).
- **To judge when C0-34 is built**: play this king again. How many of the houses' men go over decides it, and that number does not exist yet. If it is too much, the first thing to try is that the lost town counts against Tomas as well as the king.

## 6. The cast across the chapter

Every one of the 21 characters, and Aymer, has a part:

| Who | Act I | Act II | Act III |
|---|---|---|---|
| the king | every beat | every beat | every beat |
| Tomas | the Warden; the bond; the last reckoning | faction founded; petition; obstruction | conspiracy, revolt / reconciliation / isolation |
| Queen Victoria | — | **first appears** C0-20; C0-22; her choice in C0-27 | the close |
| Princess Nora | — | **first appears** C0-22 (§6a); the second wave | the funeral; **twist 3** (C0-33); the revolt, on either side |
| Lady Ysolde | the ledger's margin; the betrothal | leaves (if betrothed) | the funeral; the valley's answer |
| Aymer | the corridor; the act close | — | **C0-33**, Tomas's messenger to Nora |
| Chancellor | the smuggler; the knife's paymaster | gone (C0-12 ①, C0-12P) or Tomas's insider | — |
| Marshal | the riders; the foray; the withheld grain | muster; the second wave | the revolt |
| Steward | the ledger; the gap; the harvest | the second gap; the counting-house | — |
| Spymaster | the investigation; the hunt | the answer on the knife; the muster report | the conspiracy |
| Chaplain | the prisoner | the sermons | the valley's answer |
| Corina, Edgar | — | the riders; petition; obstruction; Edgar in the second wave | conspiracy; isolation; revolt |
| Malvern | the tutor | **dies** C0-30, confessing (twist 2) | the funeral, with or without his honours |
| Hale | the side chamber | the second wave | the revolt |
| Cassian | the Brotherhood's voice | the second gap; the sermons | the valley's answer |
| Tessa | the charter | the second gap; the counting-house | the valley's answer |
| Corvin | — | — | **first appears** C0-31 |
| Osric | the foray (report) | the muster (report); the second wave | — |
| Petra | the betrothal | the inquiry (C0-21) | the letter |
| Elene O-kala (dead) | — | named in C0-22 | the confession (C0-30); Tomas's offer (C0-33) |
| Isabeau, the Emperor | behind the ledger's seal | — | the letter (C0-39) |

## 6a. Nora's background

- **Her mother** was the king's first wife, **Elene O-kala**, of the house that holds Dunsbury (`house_bindings.csv`: "the late queen's house"); the court calls her the late queen. She died at Dunsbury six winters before the reign, of what the court was told was a winter fever. Nora was thirteen.
- **Within the year her father married Victoria of the Weighhouse.** The match brought the Weighhouse's loans, which paid for the northern war. To Nora, her father remarried for money with her mother barely buried.
- She went to the army at fifteen, half to be away from the court. She wears the O-kala colours, never the Valorin; she has never called Victoria queen. She is the heir to Dunsbury.
- The data already carries this (`relationships.csv`: Nora to the king −10, "a father who was king before he was family"; to the Queen −25, "the woman who sits in her mother's place"); the prose names it from C0-22.
- **The Queen did not know** what twist 2 reveals: Nora's grudge against her is real and misplaced, which keeps the stepmother sympathetic and the stepdaughter's anger tragic.

## 6b. Three twists

Each twist reverses something the player believes, is planted in advance so it reads as fair on a second look, and turns on the player's own earlier choices — never a hidden die (PRD EV-3). None of them alone ends a campaign.

| | Twist 1 · The war's paymaster | Twist 2 · The late queen's death | Twist 3 · The princess goes over |
|---|---|---|---|
| **Where** | C0-29 After the Spears (Act II, by m23) | C0-30 The Old Man's Last Night (Act II close, m24) | C0-33 Cousins (Act III) |
| **The reveal** | *(built: W-05)* The raiders' war chest is sealed with {neighbor_realm}'s silver sickle and came west on the Louthton's river barges — the Chancellor's and Tomas's smuggling road. The north bought the war. | Malvern confesses: he had the court physician stop Elene's medicine, so the prince could marry the Weighhouse money that paid for the war. He did it for the crown; the king never knew. | Tomas knows the secret too (the physician later served in his household). Through Aymer he offers Nora justice for her mother and the crown after him. |
| **What decides it** | **C0-09**: a king who named the sickle (`c0_smuggling_cut`) closed that road a year earlier; the silver never came, the reserve never marched (§4.1), and there is no chest. Otherwise the chest is found by a king who **beat** one of the hosts (`war_br_chest`): it left the crown a field with a third of its men in it, which a town retaken by force does too, or a column of it gave itself up. If he did none of these the chest goes home, and he has only Quill's word for the silver. | Nothing before it; the choice is here: **tell Nora** (`nora_told`), **take it to the grave** (`malvern_secret_buried`), or **strip his honours at the funeral** (`malvern_shamed`: Nora and the court learn it; legitimacy pays). | **C0-30** and Nora's opinion of her father. Not told (`malvern_secret_buried`) **and** her opinion of the king below a line (0, in the rule of `c0_br_cousins`) → she goes over (`nora_defected`): she leaves the court and her command, and stands in the faction *(built)*; her units going with her is the revolt's (C0-34). Told, or her opinion at the line or above → she brings the offer to her father, and the faction is exposed (`offer_exposed`: its power falls) *(built)*. |
| **What it gives** | Evidence of Tomas's treason (`war_silver_found`; `war_chest_kept` where the king locks it up whole, rather than spend it or show it to Petra): kept, it makes C0-32 certain to be seen with a Spymaster seated, and is a crushing or blackmail option in Act III. | The heaviest choice of the chapter, with no right answer. | The player's strongest piece may turn against them — or become the one who arrests Tomas. |
| **The plant** | The foray: new silver with no mint's mark (§3.5). C0-21: Quill says the raiders are paid in foreign silver *(built)*. | C0-06: Malvern writes the four figures twice, his hand shaking. C0-22: Nora asks why Malvern never meets her eyes *(built)*. | Nora's opinion of the king is always on screen. C0-31Q: a seated Spymaster reports that Tomas spoke with Nora alone after the funeral *(built)*. |

Data the twists need: `fact_elene_death` *(built)* (secret; initial knowers `char_lord_malvern`, `char_duke_tomas`; C0-30 tells the king, and Nora or the court by his answer); the flags above; Nora's tie to her mother's house in the prose. Elene is dead and gets no `roles.csv` row.

## 6c. The law thread

The chapter is the tutorial, so it teaches the laws. They are woven into existing beats — no beat is added. Act I's rows are built, W-02's left out, and Act II's.

| Act | Beat | Law | How |
|---|---|---|---|
| I | **C0-07 The Hungry Gap** *(built)* — the laws tutorial | grain policy (`grain_ration`: market / ration / release) | The three choices are this law's three values: send the relief = release, sell = market, shut the stores = ration. Each **decrees** it (by courier, §7.1); the answer's outcome says how many couriers ride and for how long, and the law takes effect in Binton when its courier gets there. The law brings its own contentment and goods with it, so the choice's own contentment is smaller by as much. The beat teaches that a law rides by courier. |
| I | C0-04S / C0-08S (Cassian held, Cassian tried) *(built)* | severity of justice (`justice_severity`) | The beats read the decreed law: at severity 4 or 5 (*tune*) the answer that holds or tries him gives way to one *by the law*, which surprises nobody at court (less unrest, no legitimacy lost) and costs more contentment. Both lead to the same place. Teaches that a law is standing state that events read. |
| I | C0-06 / C0-06P and the months after *(built)* | tax rate | As the bond is written down, the Steward says that the first figure need not wait on the valley: the rate of the tax is a law, and the laws are the king's to give. It points at the LAWS screen — the player's first free use of it. |
| II | **C0-23 The Formal Petition** *(built)* | tax rate or church policy | Tomas's demand is a named law change; conceding is decreeing it yourself. |
| II | C0-25, C0-26 (the second gap, the sermons) *(built)* | grain policy, church policy, severity of justice | Opening the stores decrees `release`, shutting them `ration`; clearing the shoes from the gate (C0-25M) decrees justice at 4, or uses the law where it is that harsh already; the Church's bread (C0-26) is its endowment. Together they lean arc 2 towards fed, suppressed or co-opted (`chapter_arcs.csv` reads the flags they leave, and C0-38 the outcome). |
| I | **the foray** (W-02) | quarter, register prisoners | The first prisoners of the reign. With `register_prisoners` in force the silver is found on the roll; without it the Marshal has to be asked. Not built: no clause says whether a rider was taken, and a scene that reads a roll is false where none was. |
| II | **C0-21 → C0-29** (muster → aftermath) | military: obey command, no unauthorised Havoc, plunder, wear badges, quarter, ransom | Readiness includes the host's articles of war: C0-21 decrees obey command, no unauthorised Havoc and wear badges together *(built)*. C0-28's last choice reads the first of them *(built)*: where obey command is not decreed it proclaims it, and where it is, the choice is to refuse quarter instead. C0-29, where the spears turned, asks what the licence to plunder comes to now *(built)*: it decrees plunder allowed where it was forbidden, and forbids it where it was allowed. Ransom has no beat. They act through the simulation. |
| III | **C0-34 Open Revolt** | obey command, no private feuds, desertion penalty; truce days, inviolable envoys | In a civil war the articles decide how many defect and desert. With truce days and inviolable envoys decreed, C0-34 offers a parley with Tomas. |

## 7. What the story needs from the systems

### 7.1 Event system — small, first
- **A war beat beside the story beat** *(built)*: `EventSystem.roll` yields a due `war_*` beat to the chain's, and answering that beat opens it in the same council (§2).
- **A beat behind a beat** *(built)*: `schedule:<id>:0`, or a `branch:` whose rule has no delay, opens the scheduled beat in the same council, as soon as the answer is given and before any war beat. C0-06 opens C0-06M with it (§3.4), and C0-20 opens Quill's answer (§3.7).
- **A branch that may open nothing** *(built)*: a rule of `chapter_branches.csv` with an empty `event_id` ends the branch there. `c0_br_sermons` opens C0-26 only where the crowd is past its line. The lines are read when C0-25 is answered; a beat that waits in the schedule until its condition holds is not built. A branch named as a beat is read when that beat opens, and names the beat itself, another in its place or nothing: `c0_27w`, for what the king may have learned of the Queen in the two months between. C0-23 does without: its faction asks each month whether it may come (§7.3).
- **The king's land ops** *(built)*: `manor_work:<building>` begins a building at the crown's best site for it (its grain manor with the most people that can take it), its goods paid by the lord's stores; `show_manor:<building>` names that manor for the screen and changes nothing; `harvest_works:<reason>` adds the harvest's share of the crown's mills and granaries (§3.4).
- **A leave-court op** *(built)*: `leave_court:<who>:<reason>` in `EventEffects` marks a character gone from the court, vacates the seat they hold, and no place of the court finds them; a regiment they led is without a commander, and they are given none while they are away. Used by C0-12, C0-12P, C0-32 and C0-20K (the Chancellor), C0-09 (Ysolde) and C0-39 (Petra).
- **A go-over op** *(built)*: `go_over:<who>:<faction>:<commitment>:<reason>` takes a person from the court as `leave_court` does, and stands them openly in a faction, which counts them although they are gone; `return_court` brings them back. Used by C0-33N (Nora).
- **A return op** *(built)*: `return_court:<who>:<reason>` is the way back for a character `leave_court` sent away: the court finds them again. No seat comes back with them, and the dead do not return. Used by C0-31 (Ysolde).
- **A death op** *(built)*: `die:<who>:<reason>` is a death of age or illness. The person leaves the court as with `leave_court`, their health is gone, and nobody can appoint them again. A commander's place in his regiment is a death on its roster and in his province, and the command falls vacant, and whoever held him prisoner holds nobody (`MilitaryRoster.person_died`): Malvern has a militia of his own on the map. No house holds the death against the crown, but the dead no longer speak for theirs (`MapManors.house_voices`), so the crown's standing with the Malverns, and the dues they pay, rest from then on with Ser Dorian. Used by C0-30.
- **A bond op** *(built)*: `bond:<branch|branch>` writes the king's bond down: a page on the MISSIVE board with the lines of those branches and where the realm stands against them today. When the month `bond_month` (`data/story/balance.csv`) opens, the kernel notes the four figures (`EventState.Reckoning`), and from then on the page shows them. The page is settled when one of the branches is taken, which reads the noted figures however late the king answers; it then keeps them, and the scene the branch leads to says which line decided it (`Bond`). Used by C0-06 and C0-06P.
- **The hold and free ops** *(built)*: `hold:<who>:<reason>` marks a person as held by the crown, and `free:<who>:<reason>` ends it. The mark is on the person and nothing else says who is held; every condition reads it as `held=<character id>`. One who is in a cell has left the court as well (`leave_court` beside `hold`); one who is held without it stays at court under the king's eye, as Aymer does.
- **A clear-flag op** *(built)*: `clear_flag:<name>` ends a standing fact a flag holds, so one flag answers "is it so now".
- **A hazard op** *(built)*: `hazard:<kind>` lays a hazard kind over the player realm's manors whose chief good is one of the kind's `goods`, from now for its months (`Hazards.lay_over_goods`). The lean year of §3.4 needs no answer: the reign begins under it.
- **A decree op** *(built)*: `decree:<law>:<value>` in `EventEffects` issues a law through the same path as the LAWS screen's order (`EventEffects.send_decree`), at the order's price, so it takes effect place by place as couriers arrive. It is the answer to a matter before the council, so nothing refuses it: not the law's cooldown, which starts again, and not a short treasury. A value that already stands is proclaimed again: the couriers are paid, the law's own cost is not, and the places it was already in force in see no new effect. The `law:` op stays for laws an event changes at once. Used by C0-07, C0-21, C0-23 (conceding), C0-25 and C0-26.
- **A ride op** *(built)*: `king_rides` sends the king to his army as his own order would: with the regiment he already follows, or to the crown's regiment nearest the invasion (`KingSystem.ride_to_army`). Used by C0-28.
- **A learn op** *(built)*: `learn:<who>:<fact>:<credibility>` tells a person a fact of `data/intel/facts.csv`, as surely as the credibility says; what they already know better stands. C0-21 tells the king of the muster with it, and C0-30 how the late queen died.
- **New `TriggerDsl` clauses**: the war's outcome since a host crossed (built for the foray: `host_beaten=<role>` and `host_plunder=<role>:<gold>`; for the second wave: `host_out=<role>`, `host_came_on=<role>`, `town_lost=<role>`, `town_held=<role>` and `field_held_by=<person>:<role>`, §4.1; a role may be several, `main|reserve`), a faction's stage (built: `faction>=<faction>:<stage>`, false where it does not stand), how an arc ended (built: `arc=<arc>:<outcome>`), whether a character is at court, a character's opinion of the king against a value (built: `opinion>=<seat or character>:<n>`, false for an empty seat, for C0-32 and C0-36; twist 3), whether a promise to a person was broken (built: `promises_kept=<seat or character>`), whether a faction stands in name only (built: `faction_spent=<faction>`), whether the king has seen a person in a faction and whether that person was bought out of it or left it by his answer (built: `faction_seen=<faction>:<character>`, `faction_left=<faction>:<character>`, for C0-27), whether the king has answered one of some scenes and the stage of a faction he was last told of (built: `heard=<event>|<event>`, `faction_told=<faction>:<stage>`, for the stages of §1a), and a law's decreed value (built: `law=<code>:<value>`, `law>=<code>:<value>`, for the law-reading choices of §6c; both read what the crown decreed, whether or not its couriers have arrived).
- **Anchors need nothing new**: `chapter_events.csv` already schedules a beat by `start_tick`.
- **EV-10** *(built)* is out of the random pool: its trigger is `never`, and C0-26 tells it. Its rows stay so that a save standing on it can be answered.

### 7.2 Chapter framework (PRD Step 6)
- The three arcs in `data/story/chapter_arcs.csv`; every resolution condition is data (CH-1) *(built, §1a)*.
- The month-36 deadline rule is data, not code *(built)*; so will be the guardrails and the month-33 forced escalation.
- The CHRONICLE (CH-3) *(built: `Chronicle`)*: a tab of the bottom bar with a column for each arc that has opened: its name, the stage it has come to and since when, how things stand, one line of help, and what moved it, the newest first. The record is §1a's; the rest is read from the state.
  - The two texts of a stage are rows of `data/story/arc_texts.csv` (`part` is `stands` or `help`); the first whose `requires` holds is said. **The help says what the arc wants of the king and what he can do about it, never what comes next**, and a figure in it is its ending's own (`figures_of`).
  - **Only what the king knows is on the page.** A text's `requires` asks only what he has heard, said or decreed, whom he holds, and the year. Who came to his brother's party and who left it are read from the lines of its log he knows of (`FactionCourse.known_log`).
  - An arc that has ended says why instead, and asks for nothing.
  - The stage `open_revolt` has its row and its texts. It shows once the king is told of the revolt; what the revolt's own scenes and its end move joins `arc_moves.csv` with them (#1232).
- Cards: the opening title card (CH-4), the Act I close card, the chapter-close card, the game-over card. Acts II and III open with their opener beats, not cards.
  - Every card is one or more rows of `data/story/chapter_cards.csv`: when it is due, in the words of a branch's rule (§7.1), the last month it may still come, a title, a line and a picture. One screen shows them all (`ChapterCard`), over the court, once the talk that brought the card is over. No day runs behind it, and it does not come again once the player has gone on: that leaves the flag `card_<card_id>`.
  - **A card without a picture is not shown.** All four cards have their rows, and their pictures are to come.
  - The title comes after the opening narration, as the court is laid for the first time; the chapter's close after C0-40's last page (`chapter_closed`); the game-over card when Tomas's faction reaches deposition, where C0-35 is to come first.

### 7.3 Factions (PRD Steps 5 and 7)
- An event effect **founds a faction** *(built)*: `faction_found:<faction>:<stage>:<commitment>:<members>`, with a `?` before a member hidden from the player (the Queen under `coup_pending`). `faction_join` brings a person into it openly, `faction_leave` takes one out of it, `faction_commit` moves how far its members will go, and `faction_end` ends it. How a faction lives from month to month is `COUNCIL_SYSTEM.md`, "Factions".
- **What is built stops at conspiracy**: the faction's `stage_cap` (`data/council/factions.csv`) is 4 until C0-34 is written, and rises with each stage that is.
- **Dwell times** (`min_ticks_at_stage`, `data/council/faction_escalation.csv`, in months: 2, 5, 7, 3 for stages 1–4) keep the story's windows whatever the faction's power: petition no earlier than m15, obstruction no earlier than m18, **conspiracy no earlier than m25**, revolt no earlier than m28 (`tests/kernel/test_faction_escalation.gd`). The earliest month of each stage, for a faction founded in m13:

  | Founded at | Petition | Obstruction | Conspiracy | Revolt |
  |---|---|---|---|---|
  | petition (C0-16) | m13 | m18 | m25 | m28 |
  | grumbling (the other closes) | m15 | m20 | m27 | m30 |

  After C0-16 the faction stands at petition from its founding, but its demand, C0-23, is not put before the council earlier than m16 (`from_tick`, `data/council/faction_beats.csv`), the first month the chain leaves free.
- **The revolt on the map** (C0-34) needs three things the invasion does not have: a hostile host made from the crown's own regiments (the rebel lords' levies, and Nora's western command under `nora_defected`), and that host fighting under `EnemyAi`, both *built* (`COUNCIL_SYSTEM.md`, "Open revolt"); and an end condition that reads the revolt as won or lost from the state, such as towns held, a field won and the king's person, which is #1232's.

### 7.4 The invasion
- **The story's people come through the war** *(built)*: Hale, Nora, Tomas, Corina, Edgar and Malvern lead regiments, and the council scenes speak of them as present. `data/council/story_people.csv` says of everybody the scenes name when the story is done with them, a row for each way that can come: month 37, the end of the 36 months, for those whose beats run through Acts II and III (§6) and for Lord Edgar, who speaks in the councils of the second wave (§4.1), and never for Malvern, whom C0-30 takes. Lady Corina and Aymer are only in the scenes of the Duke's party, so the story is done with them as soon as it is over. Until then war can wound them, but neither kill nor take them (`StoryPeople`, `GAME_RULES.md`). A beat that means one of them to fall in battle before that changes the row, and a new scene that names somebody gives them one (`test_story_people.gd`).
- *(Built)* **Dates and units** of the two waves in the pack's `raid_hosts.csv`.
- *(Built)* **Target kinds** a host may take, as a doctrine column read by `EnemyTargets` (§3.5), and a leave-by limit for the foray.
- *(Built)* **A condition on a host's row**: the reserve does not cross when `c0_smuggling_cut` is set (§4.1): the row's `stays_if_flag`, read by `ForeignCourts.keeps_home`, which also keeps the reserve home after three months of tribute (`ECONOMY_SYSTEM.md` §7).
- *(Built)* **A rumour for each wave**: `Sight.rumoured_host` names the host that opens each wave.
- A revolt (PRD FS-3) can take a character's units with her: Nora's, under `nora_defected` (twist 3).
- *(Built)* **The pack's diplomacy**: {neighbor_realm} is an independent kingdom, no one's vassal. {raider_realm} opens Neutral and pays its tolls; it is an Enemy from the day the foray crosses the border (`ECONOMY_SYSTEM.md` §7).
- *(Built)* The tests that fight the opening invasion set their own host rows (`tests/invasion_play.gd`, `open_on_invasion`) rather than lean on the pack's.

### 7.5 Content and art
- 21 new beats for Acts II–III (C0-20 to C0-33 and C0-36 to C0-40 written, and the war chest W-05 behind C0-29), the foray's beat W-02, and eight Act I variants (§3.6): prose in `game_story/chapter_0/chapter_0_events.md` and `war_events.md`; choices, branches and outcome lines in `chapter_events.csv`, `chapter_event_choices.csv`, `chapter_branches.csv`, `templates.csv`.
- Art: event illustrations by the existing `V-` pipeline, shared between a beat's variants; `V-58`–`V-81`, for C0-20 to C0-25, C0-27, C0-26, C0-28 to C0-31 with its lament, C0-32, C0-33, C0-36, C0-37, C0-38, W-05, C0-39 and C0-40, are written and not rendered; 4 cards, and the portrait of **Aymer** (his `roles.csv` row is built; a `K-` library entry, chip and full figure are not).

## 8. Order of work

PRD §6's order stands; this is the content its steps deliver.

1. **Act I holds together**: the two waves with the foray's beat (§3.5) and the war beat's timing (§2), the variants (§3.6), Act I's part of the knife's flags (§3.7), and the hungry year with the bond's thresholds (§3.4). Built.
2. **The beats that need no new system**: the decree op, `leave_court` for Ysolde, C0-07 as the laws tutorial and Act I's law-reading choices (§6c), and C0-20, C0-21, C0-22, C0-25, C0-26, C0-30, C0-31 and C0-39. Built.
3. **The second wave**: C0-28 and C0-29 with the clauses they read, and twist 1 behind them. Built.
4. **With factions**: C0-20's founding, C0-23, C0-24, C0-27, C0-32, C0-33, C0-36 and C0-37, built; C0-34 and C0-35, written (`game_story/chapter_0/revolt_scenes.md`).
5. **With the chapter framework**: the deadline rule, C0-38, C0-40 and the cards' screen and rows, built; the cards' pictures.

## 9. Testing

`tests/kernel/test_chapter_zero.gd`'s exhaustive walk grows to the three acts and checks:
- every beat and every variant is reachable, and no path plays a scene whose stated facts are false for it (each row of §3.6 both ways);
- every outcome of every arc is reachable, and every path closes the chapter by month 36;
- no game over before month 25, and every deposition is preceded by the petition and the obstruction;
- a war beat opens no later than the first council after its cause;
- the foray never besieges or holds a town, for several seeds with no order given, and is gone before C0-07;
- each row of §4.1's table, from a state built for it;
- the knife is answered on every path that saw it, and never mentioned on one that did not;
- C0-07's decree reaches Binton by courier before the harvest on every path;
- each twist both ways: the chest found and not found; Nora told, buried, shamed; Nora defecting and staying;
- no path loses the chapter on Nora's defection alone;
- the balance statements of §3.4;
- same save and same inputs, same chapter.
