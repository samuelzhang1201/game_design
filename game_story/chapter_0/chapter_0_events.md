# Chapter 0 — The Bond of the Louthton

Status: Built — the 22 beats of Act I and their eight variants (C0-06P, C0-12P, C0-13K, C0-14P, C0-14L, C0-14LH, C0-15P, C0-16P), the first eight beats of Act II (C0-20 to C0-27 in 28 entries), the two small matters behind C0-22 (C0-22W and C0-22E), the two beats that turn it into Act III (C0-30 and C0-31 in 11 entries) C0-32 (in 3), C0-36 and C0-37 (in 4), C0-38 (in 8), and the chapter's close, C0-40 (in 21), are live (`data/story/chapter_events.csv`, `data/story/chapter_event_choices.csv`, `data/story/chapter_branches.csv`, `EventSystem`). Design docs: `docs/design/CHAPTER_0.md` (Act I) and `docs/design/PROLOGUE_ACTS.md` (the three acts).

**This file is loaded at runtime.** `StorySource` reads each `### C0-NN` heading — the title after the `·` and the prose after the `**Scene:**` label on the Trigger line — and the game shows both verbatim. Keep the headings and the labels intact. The `**Choices:**` line is design description only; the implemented choices are the CSV's.

Chapter 0 is the tutorial. It is **entirely free of the model**: every scene is fixed authored prose (`Voicer.voice_event` has no path to the API), every choice is a button, every number is engine arithmetic. A player with no API key plays the whole chapter exactly as a player with one.

**The prologue never names a kingdom** (architecture invariant 5): `{player_realm}`, `{neighbor_realm}`, `{raider_realm}`, `{empire_realm}` are filled from `data/maps/<id>/realm_bindings.csv` at load. It *does* name provinces, manors and rivers, because those are the pack's own labels and a re-export keeps them.

---

## How the chapter runs

The chapter is a **chain**, not a pool. `GameState.new_campaign` schedules `c0_01` for tick 1; every choice either schedules the next entry a month or two out (`schedule:<id>:<ticks>`; 0 opens it behind the answer, in the same council) or hands the decision to a branch table (`branch:<branch_id>`, `data/story/chapter_branches.csv`, first matching rule wins; a rule of 0 ticks opens its beat in the same council too, and one that names no event opens nothing). Chained events fire before the monthly random roll, so a chapter beat always takes its month — and the months the chain leaves empty belong to the ordinary pool.

A tick is a month of 30 days (`Calendar`). The reign opens in **Spring, Year 1** and Act I is settled at the **autumn harvest**, tick 9, with the last reckoning in the first month of winter. Act II opens with the new year.

| Tick | Date | Beat |
|---|---|---|
| 1 | Spring 1 | C0-01 The First Council |
| 2 | Spring 31 | C0-02 The Brotherhood of the Sheaf |
| 3 | Spring 61 | C0-03S/L/A or C0-04S/A — the path taken |
| 4 | Summer 1 | C0-05 The Ledger |
| 5 | Summer 31 | C0-06 The Duke's Offer (or C0-06P) — the bond is set — and behind it, in the same council, C0-06M The Steward's Accounts |
| 6 | Summer 61 | C0-07 The Hungry Gap |
| 7 | Autumn 1 | C0-08 The Weavers' Charter *or* C0-08S The Prisoner |
| 8 | Autumn 31 | C0-09 The Northern Betrothal |
| 9 | Autumn 61 | C0-11H/C0-11T Harvest Day — **or** C0-10 The Withheld Grain, if the Warden kept the keys |
| 10 | Winter 1 | C0-11HK/C0-11TK Harvest Day counted late, if the carts were held |
| 11 | Winter 31 | C0-12 or C0-12P The Last Reckoning, on every road |
| 12 | Winter 61 | the ending, on the long road |
| 13 | Spring 1, Year 2 | C0-20 The New Year's Council, in the text the ending earned — and behind it, where the hunt was paid for, C0-20K or C0-20KC Who Paid for the Knife |
| 14 | Spring 31 | C0-21 The Muster in the West (or C0-21S) |
| 15 | Spring 61 | C0-22 The Princess Comes Home |
| 16 | Summer 1 | C0-23 The Formal Petition, in the text the law as it stands earns: the first council from this month on at which Tomas's faction stands at petition. Another matter due that month goes first |
| 17 | Summer 31 | C0-22W Forty Pounds of Wax — and behind it, in the same council, C0-22E The Empty Place |
| 18 | Summer 61 | C0-24 Open Obstruction, or C0-24W while a host of the second wave is in the realm: the first council from this month on at which the faction stands at obstruction. Another matter due that month goes first |
| 18 | Summer 61 | C0-25 The Hungry Gap Again, in the text that what became of the Brotherhood earned |
| 19 | Autumn 1 | C0-26 or C0-26H Sermons in the Market Towns, where the realm is past its line |
| 20 | Autumn 31 | C0-27, C0-27W or C0-27K The Queen's Counting-House, where the crown is short or the third rider was the Weighhouse's |
| 24 | Winter 61 | C0-30 The Old Man's Last Night: Act III begins |
| 25 | Spring 1, Year 3 | C0-31 The Funeral, in the text the king's answer earned — and behind it, in the same council, the lament: C0-31F, C0-31G or C0-31C |
| 25 | Spring 1, Year 3 | C0-32 The Conspiracy, C0-32C or C0-32Q, by who found it out (C0-32G and C0-32CG where Lady Corina is gone): the first council from this month on at which the faction stands at conspiracy and somebody has. Nobody may. Another matter due that month goes first |
| 26 | Spring 31 | C0-31Q At the Churchyard Gate, where a Spymaster sits in his seat |
| 26 | Spring 31 | C0-38 The Valley's Answer, in the text that the end of the hungry crowd's story earned: the first council from this month on once the story has ended (`chapter_arcs.csv`), the last of them in month 36. Another matter due that month goes first |
| 27 | Spring 61 | C0-36 Between Brothers or C0-36K, by whether the knife is still between them: the first council from this month on at which Tomas thinks well of the king and has had no promise broken |
| 27 | Spring 61 | C0-37 The Duke Alone or C0-37S, by how his friends went (C0-37G, C0-37SE and C0-37SC where Lady Corina or Lord Edgar is gone): the first council from this month on at which his party stands in name only. Where both may come, C0-36 does |
| 33 | Autumn 61 | C0-39 A Letter from the North, in the text the river road and the war chest earned |
| 34 | Winter 1 | C0-40 The Chapter's Close, five pages in one council: Act I, the king's brother, the valley, the west and the north, each in the text the reign earned. The first council from this month on once all three stories have ended (`chapter_arcs.csv`), the last of them in month 36. Another matter due that month goes first |

Obstruction costs a month: hold the king's tax carts and every beat after it lands a month later, and the year is read out in the first week of winter instead of on the threshing floor. The two shortcuts through C0-03 that never open the ledger (burning it, leaving it in Quill's box) wait two months instead of one, so the chapter keeps its calendar whichever way it is played.

## The bond

C0-06 puts four numbers on the table. They are checked once, in the last reckoning's branch, against the state the player actually has. From the answer to C0-06 on they stand on a page of the MISSIVE board, each with its line and where the realm is today, and the ending says which of them decided it (`CHAPTER_0.md` §7). No scene gives them:

| | condition | why it is the lesson |
|---|---|---|
| The purse | `treasury>13500` | the dues of the realm's houses, less the court |
| The stores | `grain>39600` | the civil pool: food, timber, cloth; the lean year keeps it low until the harvest, and the mills on the king's own land add to it there |
| The peace | `unrest<25` | repression is the fastest way to lose this |
| The people | `peasant_contentment>45` | relief costs goods and buys quiet |

The reign opens on a lean year (`docs/design/PROLOGUE_ACTS.md` §3.4) and a granary a quarter of a month deep. Answering every beat with no order on the map, the reckoning finds 11,523–22,723 gold and 34,161–43,761 in stores (`tools/balance/chapter0_balance.gd`), so the bond is not a grind — it is a budget. Every choice below is priced against that trajectory, and the dearest answers break the purse.

## Who is who

Everyone in the chapter is a character the game already has (`data/council/roles.csv`, `data/council/founding_council.csv`); no one was invented for it.

| In the story | Character | Why them |
|---|---|---|
| The king | `you` — King Aldric Valorin, 40 | the player |
| The Warden of the Louthton | `char_duke_tomas` — Duke Tomas Valorin, 44 | the half-brother who openly covets the throne; `amb_ruthless`, `silver_tongued` |
| The king's cousin | `char_lady_ysolde` — Lady Ysolde Valorin, 27 | `beloved_of_crowds`, `trusting`: the one who would fund a bread guild and not say so |
| The Brotherhood's voice | `char_prophet_cassian` — Cassian the Barefoot, 33 | already the man rallying the hungry (`game_start.md`); `firebrand_preacher`, `compassionate`, `lowborn` |
| The Spymaster | `char_spymaster` — Quill | the seat; the investigation's branch is `chapter_branches.csv` `c0_br_spy`: a council that was heard first (C0-01) gets C0-03L, else a `schemer` Quill (the founding one is) makes C0-03A |
| The Chancellor | `char_chancellor` — Aldwin Reeve | `venal`, `schemer`: the internal-affairs minister with something hanging over him |
| The Steward | `char_steward` — Mirella of the Weighhouse | `blunt`, `shrewd_trader`: the one who knows what Reeve did, and detests him for it |
| The captain at the door | `char_captain_hale` — Captain Hale Fenwick | his `veteran` trait is what offers "let Hale strip the hall first" at C0-02; taking it is what makes C0-04S rather than C0-04A |
| The old counsellor | `char_lord_malvern` — Lord Malvern, 71 | `sickly`, opinion 70: the tutor who will not see Act III (he dies in C0-30) |
| The northern envoy | `char_envoy_petra` — Envoy Petra Kolev | already `{neighbor_realm}`'s envoy; `schemer`, `silver_tongued` |

Places are the pack's own: **Binton Province**, the small grain-and-river province that borders the capital's Walborough; the **Louthton**, the river through it; **Wickleby** and **Mandford**, its two grain manors; **Binton**, its walled river port. The grain went north to `{neighbor_realm}`, whose arms are a silver sickle on red — the same mark that seals the smuggler's tallies.

---

## The chain

### C0-01 · The First Council — `chapter · template`
**Trigger:** scheduled at campaign start, tick 1. **Scene:** The table is older than the kingdom and every seat at it was filled by your father. Lord Malvern rises last and slowest, one hand flat on the oak to carry his weight, and says what none of the others will: that the treasury holds what it holds, that your own province pays into your house's purse and the rest of the realm pays a share into the crown's, that the two are not the same coin and a king who confuses them is poor by midsummer. He adds, looking at nobody, that a man who is not asked what he knows decides for himself what his king ought to hear. Then he sits, out of breath, and the hall waits to learn what kind of king asks the first question.

**Choices:** ① Let every office speak before I do — the whole council warms to a king who listens. ② Show me the books before the speeches — the Steward is delighted, the Chancellor considerably less so. ③ Swear them to the crown, then let them talk — the Marshal and the Chaplain approve; the Spymaster notes who hesitated.

### C0-02 · The Brotherhood of the Sheaf — `chapter · template`
**Trigger:** chained from C0-01. **Scene:** Quill does not wait to be asked. In Binton, he says, in the mill manors along the Louthton, there is a society — the Brotherhood of the Sheaf. Millers and weavers, a bound sheaf scratched on doorposts, and an intercepted letter that reads: when the wheat is cut, the granary belongs to those who sowed it. He puts the letter on the table. At the far end, the Warden of the Louthton — your half-brother, who has held the valley's granary keys since your father's war — turns his ring once and says, with great warmth, that he will deal with it himself and the crown need never hear the word again. He is far too calm.

**Choices:** ① Send the Marshal's riders to Wickleby — obedience bought with mills. ② Quill, find out who feeds them — fifteen hundred gold to the informers. ③ Bring their voice to me under safe conduct — the hall does not like it. ④ *(a veteran captain at the door)* Bring him, and let Captain Hale strip the hall first — the only thing standing between C0-04S and C0-04A, and the player is the one who decides it.

### C0-03S · Ashes on the Louthton — `chapter · template`
**Trigger:** chained from C0-02, suppression. **Scene:** It took two nights. The riders came back with the sheaf-marked doorposts hacked out and carried behind the saddles like trophies, and behind them, over the valley, a smear of smoke where the Wickleby mills had been. Nobody was killed, which the Marshal reports as though it were a victory. In the ash of the counting-house a sergeant found something that would not burn through: a ledger, hand-copied, bound in cracked leather, three years of the valley's harvest set down in a clerk's careful hand. He has laid it on your table and is waiting to be dismissed.

**Choices:** ① Burn it with the rest — the Chancellor sleeps well tonight. ② Read it.

### C0-03L · What the Spy Brought Back — `chapter · template`
**Trigger:** chained from C0-02, investigation, loyal Spymaster. **Scene:** Quill comes back thinner and will not sit. The Brotherhood is nine millers, two weavers and a widow who keeps the list, he says; they have been pooling grain for two hungry winters so that the oldest households eat, and there is no plot in it beyond that. Then he sets down a thick hand-copied ledger, bows his head lower than he ever has, and says the part that costs him: this has been going on for three years under his own watch, and he did not see it because he was not looking at the granary. He asks for no credit and offers no excuse.

**Choices:** ① Thank him for bringing it. ② Three years, and you saw nothing.

### C0-03A · Quill's Offer — `chapter · template`
**Trigger:** chained from C0-02, investigation, ambitious Spymaster. **Scene:** Quill finds you in a corridor rather than the council chamber, which is itself an answer. There is a ledger, he says. It is safe. It is very much safer where it is than in a king's hand, because a king must do something with what he holds, and a spymaster need only keep it. You did not ask him what he knew, that first day, he says, and so he has had to decide for himself what you ought to hear. He lets the offer sit in the candlelight without naming a price, half-smiling, one hand open toward the brazier as though the whole question could be settled by a small fire and a good night's sleep.

**Choices:** ① Keep it in your strongbox — I may want it. ② I will send my own clerk — two thousand gold and a cold silence.

### C0-04S · The Preacher at the Door — `chapter · template`
**Trigger:** chained from C0-02, summons, a vigilant captain. **Scene:** Captain Hale takes the safe conduct to mean the walls as well as the road. He has the side chamber emptied, the hangings pulled back off the stone, and the barefoot preacher searched twice at the door before he is let through — which is how the second man, in the same road-dirt and the same borrowed coat, is stopped in the corridor with a short knife under his sleeve and no answers at all. So Cassian comes in alone. He does not kneel. He sets a hand-copied ledger on the table between you and says he has been waiting three years for someone to ask.

**Choices:** ① Hear him out. ② Safe conduct ends at my door — hold him (where justice is decreed at 4 or harsher: *the law will hold him*, quieter at court and dearer with the people).

### C0-04A · The Knife in the Side Chamber — `chapter · template`
**Trigger:** chained from C0-02, summons, no veteran at the door. **Scene:** The barefoot preacher is halfway through his first sentence when the second man comes off the wall. It is very fast and very quiet: a chair goes over, the candle goes over, and the preacher is somehow between you and the blade with both hands closed around a wrist, shouting at you to get back, which is not how either of you imagined this audience. The guards take the man in the doorway. In the mess on the floor, fallen out of the preacher's coat, there is a thick hand-copied ledger, and Cassian is looking at it rather than at his own hands.

**Choices:** ① No reprisals — find who paid him. ② Close Wickleby until the payer is found.

### C0-05 · The Ledger — `chapter · template`
**Trigger:** chained from the path taken. **Scene:** It is not a conspiracy. It is arithmetic. Three years of the Louthton valley's harvest, entered twice: once as it came off the fields, once as it was reported to the crown, and the second column is short of the first by nearly two fifths every autumn. The difference went north by river in the Chancellor's hand, sold to a queen your father died fighting, and the tallies are sealed with a silver sickle on red. The Brotherhood stole nothing. They pooled what was left. And in the margin, in a small elegant hand you have known since childhood, there are notes in blue-black ink — your cousin Ysolde has been quietly paying for the millers' grain out of her own dowry, and never once told you.

**Choices:** ① Put it before the whole council. ② The strongbox — not a word. ③ Send for my cousin first.

### C0-06 · The Duke's Offer — `chapter · template`
**Trigger:** chained from C0-05 or C0-03S/C0-03A. **Scene:** Your half-brother asks for the floor and gets it, because he always does. He has held the valley's granary keys since the northern war and he proposes, reasonably, warmly, with one open palm, to go on holding them — a crown does not count sacks, he says, a warden counts sacks. Then he gives you the way out, and the way out is a number. Let him keep the keys, or take them back and prove by this autumn's harvest that the crown counts better than he does: a full treasury, full stores, a quiet valley and a fed one. The council writes the four figures down. The Steward remarks, without looking up from the page, that the first of them does not wait on the valley: the rate of the tax is a law, the laws are yours to give, and the people will know whose it was. Malvern, who can barely hold the pen, writes them down twice.

**Choices:** ① Keep the wardenship — and show me a better ledger this autumn. ② The granaries answer to the crown from today — four and a half thousand gold to install the crown's own officers. ③ Half the keys — the Steward holds the other half.

### C0-06P · The Duke's Offer — `chapter · template`
**Trigger:** chained from C0-05, the book read to the council. **Scene:** The book is still on the table when your half-brother asks for the floor, and he gets it, because he always does. This room has heard both columns read aloud, and nobody looks at him while he speaks. He makes the offer all the same, in the same warm voice, with the same open palm: he has held the valley's granary keys since the northern war and he proposes to go on holding them. Let him, or take them back and prove by this autumn's harvest that the crown counts better than he does: a full treasury, full stores, a quiet valley and a fed one. The Chancellor does not speak. The Steward speaks for him, and says that he keeps his chair until the harvest is counted, because nobody else can read his entries, and not a day longer. Then she says, for herself, that the first of the four figures does not wait on the valley: the rate of the tax is a law, the laws are yours to give, and the people will know whose it was. The council writes the four figures down. Malvern, who can barely hold the pen, writes them down twice.

**Choices:** the three of C0-06. Leaving him the keys now costs legitimacy: the council has heard what he did with them.

### C0-06M · The Steward's Accounts — `chapter · template`
**Trigger:** the same council, behind C0-06 or C0-06P. **Scene:** The Steward waits until the four figures are sanded and dry, and then she sets a second book down on top of them. It is a thin one, and nobody has asked for it in years. Your brother has been talking about the valley, she says, and the valley is not yours to plough. These are. Twelve manors in Walborough came to you with the crown. Seven of them are grain land, and on the day you were crowned there was not a mill or a granary standing on any of the seven. A mill is timber, stone and a month's work, and your own stores can bear it. Every one that stands by the harvest will be in the tally. Before a crown tells anybody that it can count sacks, she says, it might go and look at its own.

**Choices:** ① Show me the land — the talk closes and the map opens on the MANORS layer, with the card of one of the king's grain manors. ② Build me a mill, you choose where — 125 goods from the lord's stores. ③ Another day.

### C0-07 · The Hungry Gap — `chapter · template`
**Trigger:** chained from C0-06M, the last weeks before the harvest. **Scene:** The wheat is standing and green and six weeks off, and this is the stretch of the year the valley calls the gap: last autumn's grain eaten, this autumn's not yet cut, and two hungry winters behind them with nothing put by. A letter comes up from the Louthton in a schoolroom hand. It does not ask for alms. It asks for six thousand out of the crown's stores to be carried down and handed out in the mill yards, and promises it back out of the harvest with a tenth on top. The Steward says the part that matters in one sentence: a valley that cannot stand up cannot cut its own wheat, and a field left standing in October is worth nothing to anybody. Then she says how it is done, whichever it is to be. The stores are opened, or sold from, or kept on the ration, by a law, and a law goes no faster than the man who carries it. What you say in this room is the law in Binton from the hour his horse is in the yard there, and not before.

**Choices:** ① Open the stores — a valley that cannot stand cannot reap (decrees the grain policy `release`). ② They may buy it at the market price (decrees `market`). ③ The stores are the crown's, and the realm is on the ration (decrees `ration`). Each decree rides by courier, and pays the LAWS screen's price.

### C0-08 · The Weavers' Charter — `chapter · template`
**Trigger:** chained from C0-07, Cassian at liberty. **Scene:** They come up the road in their own clothes and wait to be announced, which is new. The petition is a yard of parchment carrying two hundred and eleven marks — signatures, thumbprints, and a great many careful crosses — and it asks for something duller and more dangerous than bread: a charter. Let the millers and weavers of the Louthton hold their pooled grain as a chartered guild, under the crown's seal, with a warehouse and a book anyone may read. Granting it fixes the valley's trade in a season. It also says, in front of the whole court and in writing, that your brother could not keep the valley fed.

**Choices:** ① Grant the charter — fifteen hundred gold for the guild's warehouse. ② A charter, and a tenth of it to the crown. ③ Refuse — they are a society, not a guild.

### C0-08S · The Prisoner — `chapter · template`
**Trigger:** chained from C0-07, Cassian held. **Scene:** They bring the petition anyway, and it is a yard of parchment with two hundred and eleven marks on it, and the man who would have carried it is in your cells writing names on cheap paper with the sheets stacked at his knee. Not a confession — a list of every household in the valley the Brotherhood fed, with what each was owed, so that if he does not come out somebody else can settle the accounts. The Chaplain has been to see him twice and will not say what was said. The charter is still the question. It is simply being asked through a grate.

**Choices:** ① Release him and grant the charter — fifteen hundred gold for the guild's warehouse. ② Grant nothing; he stays where he is. ③ Try him for sedition (where justice is decreed at 4 or harsher: *the law is already written*, no legitimacy lost and dearer with the people).

### C0-09 · The Northern Betrothal — `chapter · template`
**Trigger:** chained from the charter. **Scene:** Envoy Petra Kolev arrives with a treaty, a compliment and a coffer. Her queen offers a grain accord, two thousand five hundred gold as a marriage portion, and a match for your cousin Ysolde — a small northern lordship, a mild husband, a long road. It is a good offer and it is meant to be. The seal on the accord is a silver sickle on red, and if you have read the valley's ledger you have seen that seal before, at the foot of every tally of grain that left your kingdom in the dark.

**Choices:** ① Accept the match and the coffer (dearer to her, and remembered, if she was asked about the ledger first); she leaves the court for the north. ② Refuse — she is not a coin. ③ Take the treaty, and name the sickle at the foot of the tallies.

### C0-10 · The Withheld Grain — `chapter · template`
**Trigger:** chained from C0-09, only while the Duke holds the keys. **Scene:** The autumn carts do not come. They are loaded, they are standing in the road outside the valley castle with the oxen unharnessed and the drivers sitting in the shade, and the spearmen at the gate are in the Warden's livery, not yours. The message that comes up instead of the grain is courteous. The valley is anxious about the winter, it says; the Warden judges it prudent to hold the tax grain where it is until the crown has settled certain questions about how the valley is to be governed. Nobody in your council will say the word out loud. The word is rebellion.

**Choices:** ① The Marshal rides — three thousand gold, and the carts move. ② Treat with him — two and a half thousand gold to make the road open again. ③ Send a fair copy of the ledger to every lord in the valley.

### C0-11H · Harvest Day — `chapter · template`
**Trigger:** chained, the harvest, the valley fed through the gap. **Scene:** The carts are coming in heavy, and the bond will be read against the year in the second month of winter. The long table is cleared for the tallies of the four figures your brother made the council write down in the summer: the crown's purse, the crown's stores, the temper of the valley and the state of the people in it. Out in the Louthton they are cutting from first light with every hand that can hold a sickle, which is the difference the stores made and everybody at this table knows it. The Steward has been at the figures since before dawn and reads without looking up, the way she reads everything.

**Choices:** ① Read it out — every column. ② Walk the fields first; the figures will keep. ③ Let the Steward read it to the council without me.

### C0-11T · Harvest Day — `chapter · template`
**Trigger:** chained, the harvest, the valley left to its own gap. **Scene:** There are not many carts, and the bond will be read against the year in the second month of winter. The long table is cleared for the tallies of the four figures your brother made the council write down in the summer: the crown's purse, the crown's stores, the temper of the valley and the state of the people in it. Out in the Louthton the wheat stood a week longer than it should have because there were not enough hands upright to cut it, and a field left standing in October is worth nothing to anybody. The Steward has been at the figures since before dawn and reads without looking up, the way she reads everything.

**Choices:** ① Read it out — every column. ② Walk the fields first; the figures will keep. ③ Let the Steward read it to the council without me.

### C0-11HK · Harvest Day, Counted Late — `chapter · template`
**Trigger:** chained from C0-10, the carts held, the valley fed through the gap. **Scene:** The carts that stood in the valley road are in at last, and snow has come down behind them. The long table is cleared for the tallies of the four figures your brother made the council write down in the summer: the crown's purse, the crown's stores, the temper of the valley and the state of the people in it. It is a heavy count: in the Louthton they cut from first light with every hand that could hold a sickle, which is the difference the stores made and everybody at this table knows it. The bond is not read off today's tallies; it is read in the second month of winter, against the figures as that month opens. The Steward has been at the columns since before dawn and reads without looking up, the way she reads everything.

**Choices:** ① Read it out — every column. ② Ride the valley road first; the figures will keep. ③ Let the Steward read it to the council without me.

### C0-11TK · Harvest Day, Counted Late — `chapter · template`
**Trigger:** chained from C0-10, the carts held, the valley left to its own gap. **Scene:** The carts that stood in the valley road are in at last, and snow has come down behind them. The long table is cleared for the tallies of the four figures your brother made the council write down in the summer: the crown's purse, the crown's stores, the temper of the valley and the state of the people in it. It is a thin count: in the Louthton the wheat stood a week longer than it should have because there were not enough hands upright to cut it, and what was left standing is under the snow now. The bond is not read off today's tallies; it is read in the second month of winter, against the figures as that month opens. The Steward has been at the columns since before dawn and reads without looking up, the way she reads everything.

**Choices:** ① Read it out — every column. ② Ride the valley road first; the figures will keep. ③ Let the Steward read it to the council without me.

### C0-12 · The Last Reckoning — `chapter · template`
**Trigger:** chained from C0-11, the second month of winter on every road. **Scene:** Your brother comes to you privately, which he has not done since you were boys. There is one candle on the table between you, and his hand with the ring on it lies beside it, not quite still. He does not deny the arithmetic, whether or not you have ever read it. He says — and this is the part you will remember — that he took the valley's grain because somebody had to feed the valley through your father's war, that he sold it because coin keeps and grain does not, and that if that book is ever put on the council table you will be right — and his son, who is seventeen and standing in the corridor outside, will inherit the grudge along with nothing else.

**Choices:** ① Put it on the table in the morning (the Chancellor is gone before it gets there). ② Settle it between us — fifteen hundred gold and his resignation. ③ There is nothing left to settle.

### C0-12P · The Last Reckoning — `chapter · template`
**Trigger:** chained from C0-11, the book already known: read to the council (C0-05) or sent round the valley (C0-10). **Scene:** The harvest is counted, and so are the Chancellor's days. His boxes stand packed at the foot of the back stair, and when this evening's business is done he goes with them. Your brother comes to you privately, which he has not done since you were boys. There is one candle on the table between you and the book beside it, shut, because neither of you needs to open it. He says that he took the valley's grain because somebody had to feed the valley through your father's war, and that he sold it because coin keeps and grain does not. He does not ask for your silence; there is nobody left to keep it from. He asks what you mean to do with him. His son, who is seventeen, is standing in the corridor outside, where he can hear the answer.

**Choices:** ① You will answer for it before the council. ② Resign, and keep your lands. ③ Say nothing. No silver is offered, for there is nothing left to hush. Whatever the king answers, the Chancellor has lost his seat.

### C0-13 · A Just Beginning — `chapter · template`
**Trigger:** ending, the bond kept and the ledger shown. **Scene:** The book goes down the long table hand to hand and nobody speaks. The Warden sits very straight while it passes him, and when it reaches the end of the table he takes off the chain of his office and sets it on the oak himself, which spares everyone the guards. Aldwin Reeve's chair is empty already. In the valley they toll the mill bells for an hour and nobody can say who started it. By the door, half in the shadow of a pillar, your brother's son watches you with a still, cold, careful face, and says nothing at all, and remembers everything.

**Choices:** ① The reign goes on.

### C0-13K · A Just Beginning — `chapter · template`
**Trigger:** ending, the bond kept and the ledger shown, the crown already holding the keys. **Scene:** The book goes down the long table hand to hand and nobody speaks. Your brother sits very straight while it passes him. He has no chain of office to take off; the granaries have answered to the crown since the summer. What he has left is a chair at this table, and when the book reaches the end of it he stands up, lifts the chair, and sets it against the wall himself, which spares everyone the guards. Aldwin Reeve's chair is empty already. In the valley they toll the mill bells for an hour and nobody can say who started it. By the door, half in the shadow of a pillar, your brother's son watches you with a still, cold, careful face, and says nothing at all, and remembers everything.

**Choices:** ① The reign goes on.

### C0-14 · The Compromising King — `chapter · template`
**Trigger:** ending, the bond kept, the truth buried. **Scene:** It is done quietly and it is done well. Your brother retires to his estates in good health and better standing, the valley is fed, the accounts balance, and the winter passes without a single hard word. In the last week of it a woman from the Louthton comes up with the guild's book to be sealed, and Cassian walks in behind her, and he looks at you for a long moment across an almost empty hall before he asks the only question he has ever asked you: whether the men who did it are still in the room. You seal the book. He thanks you for the book.

**Choices:** ① The reign goes on.

### C0-14P · The Compromising King — `chapter · template`
**Trigger:** ending, the bond kept, the book known and Tomas let go. **Scene:** Everyone in the hall knows, and by midwinter everyone in the hall has agreed to have forgotten. Your brother goes home to his estates with his lands and his health, and the men who heard the figures ride out with him as far as the bridge and ask after his horses. Nobody says the word grain to him, or to you. In the last week of the winter a woman from the Louthton comes up with the guild's book to be sealed, and Cassian walks in behind her. He looks down the long table from face to face, taking his time, and he does not ask his question, because he can see that they have all been asked already. You seal the book. He thanks you for the book.

**Choices:** ① The reign goes on.

### C0-14L · The Compromising King — `chapter · template`
**Trigger:** ending, the bond kept, no charter granted. Wins over C0-14P. **Scene:** Your brother goes home to his estates before the roads close, in good health, and the accounts balance, and the winter passes without a single hard word. In the last week of it a woman from the Louthton comes up alone. She is the widow who keeps the Brotherhood's list: every household they fed, and what each is owed. It came up to the crown with the petition in the autumn, and the petition was answered, and the list was never sent back. She does not ask about the charter. She asks for the list. You have it found and brought to her, and she counts the pages standing up, in an almost empty hall, before she thanks you for it.

**Choices:** ① The reign goes on.

### C0-14LH · The Compromising King — `chapter · template`
**Trigger:** ending, the bond kept, no charter granted, Cassian held. **Scene:** Your brother goes home to his estates before the roads close, in good health, and the accounts balance, and the winter passes without a single hard word. In the last week of it a woman from the Louthton comes up alone. She is the widow who keeps the Brotherhood's accounts, and she has come for the list that Cassian wrote in your cells: every household they fed, and what each is owed. You have it found and brought to her, and she counts the pages standing up, in an almost empty hall. Then she asks for Cassian. She does not raise her voice, and she does not say in what condition she expects to find him. You tell her that the crown has not finished with him. She thanks you for the list.

**Choices:** ① The reign goes on.

### C0-15 · The Iron Crown — `chapter · template`
**Trigger:** ending, the bond kept from behind a line of spears. **Scene:** The purse is full and the stores are full, and nobody at the table reads out the other two figures. The mills are rebuilt in stone at the crown's expense, the tax grain comes in on the day it is due, and the valley is as quiet as a church. Your column rides through Wickleby in the spring and not one door opens; a child watches it from behind a half-shut shutter and is pulled back by the shoulder. On the wall of the rebuilt counting-house somebody has scratched out the bound sheaf, and beside it, low down where a man would have to kneel to cut it, somebody else has scratched a new one.

**Choices:** ① The reign goes on.

### C0-15P · The Iron Crown — `chapter · template`
**Trigger:** ending, the bond kept from behind a line of spears, the book on the council table. **Scene:** The purse is full and the stores are full, and so the book is heard. It goes down the long table hand to hand, and your brother sits through it with his hands folded, and when it is done he asks, quite courteously, which of the two of you burned the mills. Nobody finds an answer, and nobody asks for the book again. The mills are rebuilt in stone at the crown's expense, the tax grain comes in on the day it is due, and the valley is as quiet as a church. Your column rides through Wickleby in the spring and not one door opens; a child watches it from behind a half-shut shutter and is pulled back by the shoulder. On the wall of the rebuilt counting-house somebody has scratched out the bound sheaf, and beside it, low down where a man would have to kneel to cut it, somebody else has scratched a new one.

**Choices:** ① The reign goes on.

### C0-16 · The Empty Winter — `chapter · template`
**Trigger:** ending, the bond broken. **Scene:** The bond was four figures and you are short. It is not a catastrophe and nobody says a word about it, which is worse: the council simply stops bringing you things. In the last week of the year three riders go out from your brother's town house in the snow under lantern light, each with a different lord's colours on the saddle cloth, and an upper window stays lit long after the horses are gone. Malvern, who can no longer come down to the hall, sends word that you should sleep in the keep this winter and not the lodge.

**Choices:** ① The reign goes on.

### C0-16P · The Empty Winter — `chapter · template`
**Trigger:** ending, the bond broken, the book on the council table. **Scene:** The book goes down the long table, and then the four figures go down after it, and the council looks longer at the figures. A king who could keep his own count, somebody says at the far end, might be let to judge another man's. Your brother is not made to answer. The judgment is put off until the thaw, which is how a council says no, and after that they simply stop bringing you things. In the last week of the year three riders go out from his town house in the snow under lantern light, each with a different lord's colours on the saddle cloth, and an upper window stays lit long after the horses are gone. Malvern, who can no longer come down to the hall, sends word that you should sleep in the keep this winter and not the lodge.

**Choices:** ① The reign goes on.

## Act II · The Rising Wind

The endings close the act and not the chain. The next council sits in month 13, the first of the new year.

### C0-20J · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on A Just Beginning. **Scene:** The new year opens with a council, and the table is emptier than it was. Aldwin Reeve's chair is empty. Your brother holds no office now; he has sent his good wishes in a clerk's hand, and has not come. The lords who have come sit straighter than they did last spring, because they have all seen what this king will do to his own blood. Malvern gets halfway through the greeting on one breath and has to wait for another. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. Her house has read about the winter, she says, and it finds the crown a better risk than it was. Then she looks along the table, politely, as one looks for a chair.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Write to my brother's son (the Duke +6, legitimacy −1).

### C0-20JN · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on A Just Beginning, and Ysolde was sent north. **Scene:** The new year opens with a council, and the table is emptier than it was. Aldwin Reeve's chair is empty. Your brother holds no office now; he has sent his good wishes in a clerk's hand, and has not come. Lady Ysolde's place is empty, down at the end where she used to listen and say nothing. She writes from the north, short letters, and they come to you already opened. The lords who have come sit straighter than they did last spring, because they have all seen what this king will do to his own blood. Malvern gets halfway through the greeting on one breath and has to wait for another. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. Her house has read about the winter, she says, and it finds the crown a better risk than it was. Then she looks along the table, politely, as one looks for a chair.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Write to my brother's son (the Duke +6, legitimacy −1).

### C0-20C · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Compromising King. **Scene:** The new year opens with a council, and it is a civil one. The accounts balance. Your brother is on his estates in good health, and three of the lords at this table have been to wish him a good year before they came to wish you one; the mud on their boots is the wrong colour. Nobody mentions it. This council learned over the winter how a thing is not mentioned, and it does it very well. Malvern has fallen asleep with the pen in his hand, and nobody mentions that either. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. A house that lends money, she says, likes to know which table it is lending to, and this winter the realm has seemed to have two.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Send my brother a New Year's gift, and a man to count his guests (300 gold).

### C0-20CN · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Compromising King, and Ysolde was sent north. **Scene:** The new year opens with a council, and it is a civil one. The accounts balance. Your brother is on his estates in good health, and three of the lords at this table have been to wish him a good year before they came to wish you one; the mud on their boots is the wrong colour. Nobody mentions it. This council learned over the winter how a thing is not mentioned, and it does it very well. Malvern has fallen asleep with the pen in his hand, and nobody mentions that either. Lady Ysolde's place is empty, down at the end where she used to listen and say nothing. She writes from the north, short letters, and they come to you already opened. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. A house that lends money, she says, likes to know which table it is lending to, and this winter the realm has seemed to have two.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Send my brother a New Year's gift, and a man to count his guests (300 gold).

### C0-20I · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Iron Crown. **Scene:** The new year opens with a council, and everybody is punctual. The Marshal has the valley's report, and it is one word long. Quiet, he reads, and then, being an honest man, he turns the page over to see whether there is any more. On the stair up to this room somebody has scratched a sheaf into the wall, low down. The servants scoured it off last night, and this morning it was there again. It was Malvern who found it, because he can no longer climb that stair without stopping, and that is where he stops. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. Her house has lent to quiet kingdoms before, she says, and it has always asked them for a little more.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Bring the column home from the valley (contentment up, unrest up a little, the Marshal −5).

### C0-20IN · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Iron Crown, and Ysolde was sent north. **Scene:** The new year opens with a council, and everybody is punctual. The Marshal has the valley's report, and it is one word long. Quiet, he reads, and then, being an honest man, he turns the page over to see whether there is any more. On the stair up to this room somebody has scratched a sheaf into the wall, low down. The servants scoured it off last night, and this morning it was there again. It was Malvern who found it, because he can no longer climb that stair without stopping, and that is where he stops. Lady Ysolde's place is empty, down at the end where she used to listen and say nothing. She writes from the north, short letters, and they come to you already opened. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. Her house has lent to quiet kingdoms before, she says, and it has always asked them for a little more.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Bring the column home from the valley (contentment up, unrest up a little, the Marshal −5).

### C0-20W · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Empty Winter. **Scene:** The new year opens with a council, and nobody has brought you anything to decide. The four figures your brother made them write down are not mentioned. Lady Corina wishes you a good year, and so does Lord Edgar, who has not agreed with her about anything since their fathers quarrelled over a meadow, and they do it in very nearly the same words. Malvern has been carried down in a chair by two footmen, against his physician's orders, and he watches the pair of them over his furs and does not blink. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. She asks what the crown means to do with the year. It is the first plain question anybody has put to you since the snow.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Find out whose colours the three riders wore (400 gold).

### C0-20WN · The New Year's Council — `chapter · template`
**Trigger:** chained from the ending, month 13: the act closed on The Empty Winter, and Ysolde was sent north. **Scene:** The new year opens with a council, and nobody has brought you anything to decide. The four figures your brother made them write down are not mentioned. Lady Corina wishes you a good year, and so does Lord Edgar, who has not agreed with her about anything since their fathers quarrelled over a meadow, and they do it in very nearly the same words. Malvern has been carried down in a chair by two footmen, against his physician's orders, and he watches the pair of them over his furs and does not blink. Lady Ysolde's place is empty, down at the end where she used to listen and say nothing. She writes from the north, short letters, and they come to you already opened. Then the side door opens and Queen Victoria walks in, with the Weighhouse's reckoning of the year under her arm. She has never come to a council before, and she does not ask to sit. She asks what the crown means to do with the year. It is the first plain question anybody has put to you since the snow.

**Choices:** ① Set a chair for the Queen (the Queen +12, the Steward +5, Lady Corina −5; Nora holds it against her). ② The table stays as my father left it (the Queen −8, legitimacy +1). ③ Find out whose colours the three riders wore (400 gold).

### C0-20K · Who Paid for the Knife — `chapter · template`
**Trigger:** the same council, behind C0-20, where the hunt was paid for (C0-04A ①) and the Chancellor still sits. **Scene:** Quill stays when the others go. You paid him once to look for a man instead of hanging a few, and it has taken him ten months. The knife was bought in the capital, he says, by a clerk, and the clerk was paid out of a counting-house. He lays one sheet on the oak and turns it round so that you can read it. The counting-house is the Chancellor's. The ledger was coming to you in a preacher's coat, and it was his hand in the ledger, and he would have given a good deal for it not to arrive. Quill has the clerk, and he has the receipt, because a man who has kept accounts all his life cannot help keeping that one. An hour ago Aldwin Reeve wished you a good year across this table. His cup is still on it.

**Choices:** ① Take him from his chair tonight (he leaves the court for a cell and his seat is vacant; legitimacy +2, the Duke −8). ② Lock it away; he keeps his chair (the king holds the proof; the Spymaster −4).

### C0-20KC · Who Paid for the Knife — `chapter · template`
**Trigger:** the same council, behind C0-20, where the hunt was paid for (C0-04A ①) and the Chancellor has left the court. **Scene:** Quill stays when the others go, and asks you to come down some stairs with him. You paid him once to look for a man instead of hanging a few, and it has taken him ten months. The knife was bought in the capital, he says, by a clerk, and the clerk was paid out of Aldwin Reeve's counting-house, and a week ago Quill's people took Aldwin Reeve off a ferry on the river road. He is in the last cell. He has asked for a better candle. He does not trouble to deny it: the ledger was coming to you in a preacher's coat, it was his hand in the ledger, and any man would have done as much for his own handwriting. Quill asks him who else knew. It is the first question he takes any care over. Nobody knew beforehand, he says, and then he asks for some water.

**Choices:** ① The council will hear it from his own mouth (legitimacy +2, the Duke −6). ② I have heard it; shut the door (the Spymaster +4).

### C0-21 · The Muster in the West — `chapter · template`
**Trigger:** chained from C0-20 or Quill's answer, month 14; the king never saw the riders' silver. **Scene:** Quill lays five ribbons side by side on the oak. Each is a colour his people have counted over tents beyond the western march: five regiments, foot and bows and horse, and bakers with them. You do not take bakers on a raid, the Marshal says. What came over the border last summer was a hand put into a purse to feel the weight of it, and this is the man coming back. Warchief Osric has sent for all of them and he is feeding them, and Quill does not expect them before the harvest is in, because an army that size waits for somebody else's harvest. He has one thing more, and he likes it less. The riders who came last summer had been paid, and not in cattle, which is how a warchief pays. They were paid in foreign silver, all of it new, with no mint's mark. He would like to know whose it was.

**Choices:** ① Scouts to the west (500 gold; the king is surer of the muster than Quill is; the Spymaster +4). ② Ask Envoy Kolev what her queen knows (Petra −8, the Spymaster −4, legitimacy +1). ③ Drill the regiments (1,200 gold, army quality +5, the Marshal +5, contentment −2). ④ Write the articles of war: decrees `obey_command`, `no_havoc` and `wear_badges` (the Marshal +3). Every answer teaches the king `fact_raider_muster`.

### C0-21S · The Muster in the West — `chapter · template`
**Trigger:** as C0-21, where the king saw the saddlebag turned out (`foray_silver_seen`, W-02T). **Scene:** Quill lays five ribbons side by side on the oak. Each is a colour his people have counted over tents beyond the western march: five regiments, foot and bows and horse, and bakers with them. You do not take bakers on a raid, the Marshal says. What came over the border last summer was a hand put into a purse to feel the weight of it, and this is the man coming back. Warchief Osric has sent for all of them and he is feeding them, and Quill does not expect them before the harvest is in, because an army that size waits for somebody else's harvest. He has one thing more, but the Marshal is there before him, and puts a coin down at the end of the row of ribbons. You do not need to pick it up. You have seen forty like it on this table: foreign silver, all of it new, with no mint's mark. That is what the riders were paid in, Quill says, and not in cattle, which is how a warchief pays. Somebody has spent a great deal on this and would sooner not put a name to it.

**Choices:** the four of C0-21; the envoy is shown the coin.

### C0-22 · The Princess Comes Home — `chapter · template`
**Trigger:** chained from C0-21, month 15. **Scene:** She comes in by the stable door with the road still on her, in the colours of her mother's house and not in yours, and half the war council is on its feet before it has decided to be. Princess Nora is nineteen and has been four years with the army, and she looks at the map before she looks at anybody. Your brother, called up with the other lords who owe the crown men, admires her boots. The Queen says that she is welcome home, and Nora thanks her and calls her my lady. Malvern, who has had himself carried down for this, studies the table. When the rest have gone she stays, and what she asks about is not the war. She asks why Malvern never meets her eyes. He has not done it since she was thirteen, she says, the winter that Elene O-kala died of a fever at Dunsbury; she remembers who looked at her that winter and who did not. It is the first time in years that she has said her mother's name to you. You have no answer. She nods, as if that were one, and pulls her gloves on again, and asks which command you mean to give her.

**Choices:** ① The west: when they come, its regiments are yours (`nora_west`; Nora +15, the Marshal +4, the Duke −8, Lord Edgar −4). ② The place beside mine; you are my heir (`nora_heir`; legitimacy +3, Nora −8, the Duke −10, the Queen −4). ③ The one you have earned: go back to it (`nora_ranks`; Nora −4, the Marshal +5, the Duke +4).

### C0-22W · Forty Pounds of Wax — `chapter · template`
**Trigger:** chained from every answer to C0-22, month 17. The first of two small matters that the past has left in the chests (`docs/design/REALM_HISTORY.md` §6). **Scene:** The Steward is reading you the half-year's payments, which is dull work, and she does it quickly. Then she stops, with her finger on a line. To the monastery, wax, forty pounds, as always, it says. It falls due at midsummer and it comes to twenty gold, she tells you, and she has paid it every year since she had the books, and she would like to know what it is. There are seventeen monasteries in your realm. The line does not say which. The carter knows the road, and his father drove it before him, and all that either of them was ever told is to go round to the kitchen door. So this year she has had the old books brought up from under the stairs, to find where it begins. It does not begin. The oldest that she has is thirty years old, and it says as always, too. It is not the money, she says. She asks whether it is still to be paid.

**Choices:** ① Pay it, as always (20 gold; `wax_paid`; the Chaplain +2). ② Strike it out (`wax_stopped`; the Steward +3, the Chaplain −3). ③ Pay it, and send somebody with the cart (20 gold; `wax_asked`; the Steward +4). Nobody finds out what it is for.

### C0-22E · The Empty Place — `chapter · template`
**Trigger:** the same council, behind C0-22W. **Scene:** With the old books the clerks have carried up something that is not a book. It is a roll as long as a man's arm, in a linen bag, and the Steward has the string off before she sees what it is, and then she does not quite like to put it on again. It is the deed by which the last king before your father put off his crown. Everybody knows what it says. You have never seen it unrolled. Having no child, and under no constraint, says a line near the top, in a good plain hand, and along the foot hang the seals of the great houses, a whole row of them, red and green and brown. Nora has come up from the mustering field to talk about boots. She does not read the words. She goes along the seals as a soldier goes along banners, and near the end she puts a finger down. There is a slit there for a cord, and a name written small above it, and no cord, and no seal. The name is O-kala. So it is true, she says. Her grandmother told her once that O-kala had not sealed. She asked why, and her grandmother asked her whether she was eating enough.

**Choices:** ① Write to O-kala, and ask them (`seal_asked`; Nora +4). ② Nora, you are O-kala's daughter: seal it for them (`seal_offered`; Nora +2). ③ Put it back in its bag (`seal_left`; Nora −3). The place stays empty, whatever the answer.

### C0-23 · The Formal Petition — `chapter · template`
**Trigger:** the first council in or after month 16 at which Tomas's faction stands at petition (`c0_br_petition`), the tax decreed at four or more. **Scene:** The paper has been read aloud at a number of dinner tables before it reaches yours. Your brother has not brought it himself; he mentions that it exists, and a clerk comes in with it on a cushion. Lady Corina wrote it. You can tell, because there is not an ill-tempered word in it from one end to the other. The lords of {player_realm}, it says, ask their king to bring the tax down to three. They ask it as loyal men, for the sake of their people, whom they have not consulted. There are two seals at the foot of it, Ashvale's and Harrow's, and they have been set as far apart as the sheet allows. Lord Edgar says that he does not care for writing, but he has signed it. It is only a petition, your brother says, and he says it very pleasantly. It is what one sends first.
**Choices:** ① Decree a tax of three (`petition_granted`; the faction's commitment −30, Lady Corina +8, Lord Edgar +6, legitimacy −3). ② Give Lord Edgar the meadow Harrow and Ashvale quarrel over (`petition_split`; Edgar's commitment −35, Edgar +12, Lady Corina −8, and she holds it against him). ③ Refuse (`petition_refused`; the faction's commitment +15, Lady Corina −6, Lord Edgar −6, legitimacy +3). Whatever the answer, both are open members of the faction from now on.

### C0-23C · The Formal Petition — `chapter · template`
**Trigger:** the first council in or after month 16 at which Tomas's faction stands at petition (`c0_br_petition`), the tax at three or less and the Church not endowed. **Scene:** The paper has been read aloud at a number of dinner tables before it reaches yours. Your brother has not brought it himself; he mentions that it exists, and a clerk comes in with it on a cushion. Lady Corina wrote it. You can tell, because there is not an ill-tempered word in it from one end to the other. The tax is already as low as they could decently ask for, so they have thought of something else. The lords of {player_realm} ask their king to endow the Church, out of the crown's own purse. A good many of them have second sons. There are two seals at the foot of it, Ashvale's and Harrow's, and they have been set as far apart as the sheet allows. Lord Edgar says that he does not care for writing, but he has signed it. It is only a petition, your brother says, and he says it very pleasantly. It is what one sends first.
**Choices:** ① Decree the Church's endowment (`petition_granted`; the faction's commitment −30, Lady Corina +8, Lord Edgar +6, legitimacy −3). ② Give Lord Edgar the meadow Harrow and Ashvale quarrel over (`petition_split`; Edgar's commitment −35, Edgar +12, Lady Corina −8, and she holds it against him). ③ Refuse (`petition_refused`; the faction's commitment +15, Lady Corina −6, Lord Edgar −6, legitimacy +3). Whatever the answer, both are open members of the faction from now on.

### C0-23P · The Formal Petition — `chapter · template`
**Trigger:** the first council in or after month 16 at which Tomas's faction stands at petition (`c0_br_petition`), the tax at three or less and the Church endowed. **Scene:** The paper has been read aloud at a number of dinner tables before it reaches yours. Your brother has not brought it himself; he mentions that it exists, and a clerk comes in with it on a cushion. Lady Corina wrote it. You can tell, because there is not an ill-tempered word in it from one end to the other. It asks for nothing that they do not have. The tax is low, and the Church has its endowment, and the lords of {player_realm} are grateful for both. They would only like to have it in writing, in their king's own hand, that neither will ever be taken back. There are two seals at the foot of it, Ashvale's and Harrow's, and they have been set as far apart as the sheet allows. Lord Edgar says that he does not care for writing, but he has signed it. It is only a petition, your brother says, and he says it very pleasantly. It is what one sends first.
**Choices:** ① Sign it; nothing is decreed (`petition_granted`; the faction's commitment −30, Lady Corina +8, Lord Edgar +6, legitimacy −3). ② Give Lord Edgar the meadow Harrow and Ashvale quarrel over (`petition_split`; Edgar's commitment −35, Edgar +12, Lady Corina −8, and she holds it against him). ③ Refuse (`petition_refused`; the faction's commitment +15, Lady Corina −6, Lord Edgar −6, legitimacy +3). Whatever the answer, both are open members of the faction from now on.

### C0-24 · Open Obstruction — `chapter · template`
**Trigger:** the first council in or after month 18 at which Tomas's faction stands at obstruction (`c0_br_obstruction`), no host of the second wave being in the realm. **Scene:** Nobody has refused you anything. The Marshal wants that understood before going any further. Sixty men were sent for from the lords' lands, to mend the road that the army would use, and sixty men set out in very good order. They have been standing for nine days at the wrong bridge, because the letter said the bridge, and did not say which. The dues are promised, half of them this month and the rest when the roads are better. Any decree that you care to send will be given every consideration. The Marshal has it all in writing, and lays the letters on the oak one beside another, and they are beautiful letters. Your brother says that he is shocked. He says it to each of you in turn, so that nobody is left out. The next time anybody comes over the border, says the Marshal, he will not stop to ask which bridge.
**Choices:** ① Find places for them (`obstruction_bought`; 2,000 gold, the faction's commitment −15, Lady Corina +8, Lord Edgar +8, the Steward −5, legitimacy −3). ② Send the crown's officers into their halls (`crown_officers`; 800 gold; from then on the houses hold back no dues and lay no decree aside, whatever the faction's stage; its commitment +12, the Marshal +5, Lady Corina −8, Lord Edgar −8, legitimacy +2). ③ Say it to Tomas before the council (`obstruction_named`; the others' commitment −8, his +12, Tomas −10, legitimacy +4).

### C0-24W · Open Obstruction — `chapter · template`
**Trigger:** the first council in or after month 18 at which Tomas's faction stands at obstruction (`c0_br_obstruction`), a host of the second wave being in the realm. **Scene:** Nobody has refused you anything. The Marshal wants that understood before going any further. Sixty men were sent for from the lords' lands, to mend the road that the army would use, and sixty men set out in very good order. They have been standing for nine days at the wrong bridge, because the letter said the bridge, and did not say which. The dues are promised, half of them this month and the rest when the roads are better. Any decree that you care to send will be given every consideration. The Marshal has it all in writing, and lays the letters on the oak one beside another, and they are beautiful letters. Your brother says that he is shocked. He says it to each of you in turn, so that nobody is left out. There are spears in the country tonight, says the Marshal, and not one of them has stopped to ask which bridge.
**Choices:** ① Find places for them (`obstruction_bought`; 2,000 gold, the faction's commitment −15, Lady Corina +8, Lord Edgar +8, the Steward −5, legitimacy −3). ② Send the crown's officers into their halls (`crown_officers`; 800 gold; from then on the houses hold back no dues and lay no decree aside, whatever the faction's stage; its commitment +12, the Marshal +5, Lady Corina −8, Lord Edgar −8, legitimacy +2). ③ Say it to Tomas before the council (`obstruction_named`; the others' commitment −8, his +12, Tomas −10, legitimacy +4).

### C0-25 · The Hungry Gap Again — `chapter · template`
**Trigger:** chained from C0-22, month 18: the charter was refused, and Cassian is at liberty. **Scene:** The letter is in the same schoolroom hand. Last summer it asked for six thousand out of your stores, and in the autumn it asked for a charter, and was told that these people were a society and not a guild. This summer it asks for nothing. The wheat is standing and green, it says, and the gap has come round again, and the Brotherhood of the Sheaf will carry the valley through it: whoever has grain will put in, whoever has none will draw, and a widow will keep the list, as she did before. It tells you so that the crown's officers need not wonder about the carts. It is signed, which the others never were: Cassian, for the society. The Steward reads it twice. It is courteous, she says, and she can find no law against it, and if she wore a crown she would sooner be begged.

**Choices:** ① Open the stores (12,000 grain, decrees the grain policy `release`; `gap_fed`). ② Send six thousand to the widow (6,000 grain, Cassian +12; `gap_shared`). ③ Nobody gathers grain but the crown (the carts are taken, 1,500 grain; decrees `ration`; `gap_shut`).

### C0-25G · The Hungry Gap Again — `chapter · template`
**Trigger:** chained from C0-22, month 18: the Louthton guild holds its charter. **Scene:** The wheat is standing and green, the gap has come round again, and this year it comes with a book. A woman from the Louthton sets it in front of the Steward, and Guildmaster Tessa Marden has walked over from the Guildhall with her to see that it is read properly. It is all there, who put in and who drew out, and it carries every household in the valley to within three weeks of the harvest, and then the columns stop. They did the sum right, the Steward says. It was the doors they counted wrong. Word went round last winter that there was a place on the Louthton where nobody was turned away, and people walked to it. The guild does not want alms. It wants to buy six thousand out of the crown's stores, at the autumn's price and not this month's, and it has brought the money: fifteen hundred gold, in a flour bag.

**Choices:** ① Open the stores to the valley and to whoever walked there (12,000 grain, decrees `release`; `gap_fed`). ② Sell it to them (6,000 grain for 1,500 gold; `gap_shared`). ③ The warehouse is the crown's until the harvest (3,000 grain taken; decrees `ration`; `gap_shut`).

### C0-25L · The Hungry Gap Again — `chapter · template`
**Trigger:** chained from C0-22, month 18: Cassian is in the cells and was never tried. **Scene:** The Chaplain brings it up from the cells himself. The wheat is standing and green, the gap has come round again, and Cassian has written this summer's list. He had no letters to work from, and no book. He wrote it out of his head, lane by lane: every household in the valley that will run out of bread before the harvest, how many sit down at the table, and beside each name the day on which it will be bare. The Steward has had forty of the names looked into. He is right about thirty-nine, she says, and in the other house the old man had died. The first date on the list is Thursday. He has not asked to be let out, says the Chaplain, and he has not asked for anything else either. He only wants to know who is going to carry it.

**Choices:** ① The crown will carry it (12,000 grain, decrees `release`; `gap_fed`). ② Let him out to carry it himself (he is let go; 6,000 grain, legitimacy −2; `gap_shared`). ③ The list stays here, and so does he (decrees `ration`; `gap_shut`).

### C0-25M · The Hungry Gap Again — `chapter · template`
**Trigger:** chained from C0-22, month 18: Cassian was tried for sedition. **Scene:** It began with one pair of shoes. Somebody left them at the gate of the keep on a Monday, side by side, toes to the wall, and the guard took them for a drunkard's. By Friday there were two hundred pairs, and nobody had seen them come. The wheat is standing and green and the gap has come round again, and nobody from the Louthton has written to you about it, because the crown has shown them what it does with a man who asks. They are walking barefoot to the fields and to church, the Chaplain says, the old women too, in the hungriest weeks of the year, until you let go of the man you tried. They do not shout. Cassian cannot see the gate from his cell. He has asked twice why it is so quiet, and nobody has liked to tell him.

**Choices:** ① Open the stores, and leave the shoes (12,000 grain, decrees `release`; `gap_fed`). ② Pardon him, and let him carry the bread (he is let go; 6,000 grain, legitimacy −2; `gap_shared`). ③ Clear the gate, and write a harder law (decrees `justice_severity` 4; `gap_shut`); where justice is decreed at 4 or harsher already: *the law is hard enough*, quieter and dearer with the people.

### C0-25U · The Hungry Gap Again — `chapter · template`
**Trigger:** chained from C0-22, month 18: the act closed on The Iron Crown. Wins over C0-25G. **Scene:** No letter has come. The wheat is standing and green and the gap has come round again, and by the Steward's reckoning the valley ran out of bread three weeks ago, and nobody has asked, and nobody has stolen, and nobody has died. She does not like a sum that comes out better than it should. Quill waits until she has finished. There is a chapel at Mandford, he says, with a cellar under it that nobody will admit to, and sacks in the cellar. One household comes for one every night, and no two households ever meet. On the underside of the trapdoor, where a man would have to be on the ladder to see it, somebody has cut a sheaf. He has found eleven such cellars. He has not touched them. He thought that you would want to be asked.

**Choices:** ① Open the stores, and ask nothing about the cellars (12,000 grain, decrees `release`; `gap_fed`). ② Leave forty carts by the chapel (6,000 grain, Cassian +15, legitimacy −1; `gap_shared`). ③ Open the cellars, all eleven, in one night (2,500 grain taken; decrees `ration`; `gap_shut`).

### C0-26 · Sermons in the Market Towns — `chapter · template`
**Trigger:** chained from C0-25, month 19, where unrest is above 30 or contentment below 35 once the gap is answered, and Cassian is at liberty. **Scene:** It is not the mill yards now, it is the market towns. Cassian the Barefoot takes one a day, and by the time the bailiffs have written to say that he is coming he has been. He stands on the steps of the market cross, where the people who sell grain and the people who cannot buy it have to look at one another, and he says one thing. God made the harvest, so who exactly does the crown think it is taxing? The stores may be open or they may be shut, he says; he is not asking about the door, he is asking whose hand is on it. The Chaplain wants him arrested. A third of his own pews were empty on Sunday. Then, because he is an honest man, he adds that he had been to hear the fellow himself, at the back, with his hood up, and that it was a good sermon.

**Choices:** ① Arrest him (he is held; `sermons_stopped`; unrest up, contentment down). ② Let the Church answer him with bread (1,000 gold, decrees `church_policy` `endow`; `church_bread`). ③ Go and answer him yourself (legitimacy +3; `prophet_debated`). ④ Let him preach (`prophet_grievance`).

### C0-26H · Sermons in the Market Towns — `chapter · template`
**Trigger:** as C0-26, where Cassian is in the cells. **Scene:** Cassian has not left his cell, and he has preached in five market towns since Sunday. He writes it down, and somebody takes it out under the straw, and on market day whoever can read climbs the steps of the market cross, takes off their shoes, and reads it. It was a weaver in one town and an alewife in the next. It is always the same sermon. God made the harvest, so who exactly does the crown think it is taxing? The stores may be open or they may be shut, it says; the question is not about the door, it is about whose hand is on it. The Chaplain wants it stopped. A third of his own pews were empty on Sunday. The Marshal wants to know where a man in the cells gets so much paper. There is a silence, and then the Chaplain says that a prisoner has to have something to pray from.

**Choices:** ① Take up everyone who climbs the steps (`sermons_stopped`; unrest up, contentment down). ② Let the Church answer with bread (as C0-26). ③ Bring him up, and answer him at the market cross (he is let go; `prophet_debated`). ④ Let them read (`prophet_grievance`).

### C0-27 · The Queen's Counting-House — `chapter · template`
**Trigger:** chained from C0-25 (`c0_br_counting`), month 20, where the treasury was below 4,000 when C0-25 was answered; or in the place of C0-27W, where the king found the Queen in Tomas's faction and has bought her away, and the treasury is below 4,000 as it opens. **Scene:** Queen Victoria takes you across the square herself, after dark, with one lantern, to the house she was married out of. The head of her family has had a fire lit and gone to bed, which is his way of saying that he was never in the room. On the table there is a page of figures in her own neat hand. It is your chest, and it is right to the penny. The Steward looks at the page, and then at the fire. There will be an army to feed before the leaves are down, the Queen says, and you cannot feed it on that. Her family can. They would like the salt duty for six years, and they would like Guildmaster Marden to stop asking people what salt costs. She says it as she might read out somebody else's letter. She does not say what she would do in your place. She waits a moment, in case you should ask.
**Choices:** ① Take the money for the salt duty (`weighhouse_salt`; 5,000 gold, the Queen +4, Guildmaster Tessa −12, contentment −4, legitimacy −2). ② Borrow of the weavers (`guild_money`; 2,500 gold, Tessa +10, the Queen −6, legitimacy +1). ③ Ask the Queen what she would do (`queen_asked`; 800 gold, the Queen +14, the Steward +4, legitimacy +2).

### C0-27W · The Queen's Counting-House — `chapter · template`
**Trigger:** chained from C0-25 (`c0_br_counting`), month 20, where the act closed on The Empty Winter (`coup_pending`): the third rider was the Weighhouse's. **Scene:** Queen Victoria takes you across the square herself, after dark, with one lantern, to the house she was married out of. Nobody has lit a fire. She opens a day-book on the table, turns back to the last week of the year, and puts her finger under a line. Oats for one horse, ridden by night, it says; one saddle cloth, to be returned clean. There were three riders in the snow that week and three colours, and you have had most of a year to wonder about them. The third was ours, she says. She did not send him. She was told of it at breakfast, and since then she has dined at your brother's table on the strength of it, and the dinners have been very good. There will be an army to feed before the leaves are down, and her family is in some doubt about lending money to a king it may have to bury. She says this quite steadily. Then she closes the book, and keeps her hand on it.
**Choices:** ① Keep her on the king's side (`queen_husband`; she leaves Tomas's faction, 1,500 gold, the Queen +15, Tomas −4, legitimacy +2). ② Let her house lend (`queen_house`; 4,000 gold, and she stands with the faction openly; the Queen −8, legitimacy −2). ③ Both in secret (`queen_secret`; she leaves the faction and keeps her chair at Tomas's table; the Queen −3, the Spymaster −3).

### C0-27K · The Queen's Counting-House — `chapter · template`
**Trigger:** as C0-27W, where the king has seen the Queen in Tomas's faction before it opens: his Spymaster found her there. **Scene:** Queen Victoria takes you across the square herself, after dark, with one lantern, to the house she was married out of. Nobody has lit a fire. You know already whose table she dines at. You have said nothing about it, and you had supposed that she had not noticed. She opens a day-book on the table, turns back to the last week of the year, and puts her finger under a line. Oats for one horse, ridden by night, it says; one saddle cloth, to be returned clean. You have had the dinners, she says, so you had better have the horse. There were three riders in the snow that week and three colours, and the third was ours. She did not send him. She was told of it at breakfast, and the dinners came after. There will be an army to feed before the leaves are down, and her family is in some doubt about lending money to a king it may have to bury. She says this quite steadily. Then she closes the book, and keeps her hand on it.
**Choices:** as C0-27W.

### C0-30 · The Old Man's Last Night — `chapter · template`
**Trigger:** chained from every answer to C0-25, month 24. **Act III begins.** **Scene:** The Chaplain comes out of Malvern's study and leaves the door open behind him, which is how you know. You pull the chair up to the bed. You think that he means to leave you something, and so does he. Elene would have lived, he says. It was a fever, and she was mending. He sent the court physician down to Dunsbury with an order, and the physician stopped her medicine, and it took nine days. You were a prince with a war in the north and nothing to pay for it, and the Weighhouse had the money and a daughter, and you had a wife. He did it for the crown. He says it as he used to say the four figures, to see whether you have them by heart. You never knew; he took care that you never knew. Victoria does not know to this day. He could not look at the girl, afterwards. He does not ask you for anything, except whether somebody would open the window. Toward morning you notice that you have been listening for some time to a room with one person breathing in it.

**Choices:** Malvern dies, whatever is answered (`die`), and the king knows `fact_elene_death`. ① Tell Nora yourself (`nora_told`; Nora +8, but her tie to her father −15; her tie to the Queen +10). ② Let him take it with him (`malvern_secret_buried`; the king's health −5, the Chaplain −3). ③ Have it read out in the hall, and take back his honours (`malvern_shamed`; legitimacy −6, Nora +12, the Queen −10, Ser Dorian Malvern, who speaks for the house after him, −25; the court learns the fact).

### C0-31 · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: the secret went with him (`malvern_secret_buried`). **Scene:** They bury Malvern with everything that he was owed. There are black horses, and the banner of his house, and behind the bier a page carries the chain that he wore on the day he set the crown on your head. The council has come. It stands a little apart from itself, you notice, every one of them alone. There was always an old man whom they all had to go past to get to you, and now there is not. Nora has come, in her mother's colours, and she throws in her handful of earth like the rest. Then she says to you, quite quietly, that she supposes she will never know now why he could not look at her. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. The Chaplain shuts his book, and looks round to see who is going to speak.

**Choices:** ① Speak over him yourself (legitimacy +2, his house +6, the Duke −4). ② Ask your brother to say the words (the Duke +8, the Marshal −4, his house −4, legitimacy −1). ③ Take the council in to supper, and share out his work (400 gold; the Marshal, the Steward, the Chaplain and the Spymaster +3 each, the Duke −4).

### C0-31N · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: the secret went with him (`malvern_secret_buried`), and Ysolde comes home from the north. **Scene:** They bury Malvern with everything that he was owed. There are black horses, and the banner of his house, and behind the bier a page carries the chain that he wore on the day he set the crown on your head. The council has come. It stands a little apart from itself, you notice, every one of them alone. There was always an old man whom they all had to go past to get to you, and now there is not. Nora has come, in her mother's colours, and she throws in her handful of earth like the rest. Then she says to you, quite quietly, that she supposes she will never know now why he could not look at her. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. Lady Ysolde has come home for it, eleven days on the road, with a northern cloak over her black. Her husband writes that she may stay as long as she is needed; he is a mild man, she says, and it was a mild letter. The Chaplain shuts his book, and looks round to see who is going to speak.

**Choices:** as C0-31, and each answer brings Lady Ysolde back to the court (`return_court`).

### C0-31T · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: Nora was told (`nora_told`). **Scene:** They bury Malvern with everything that he was owed. There are black horses, and the banner of his house, and behind the bier a page carries the chain that he wore on the day he set the crown on your head. The council has come. It stands a little apart from itself, you notice, every one of them alone. There was always an old man whom they all had to go past to get to you, and now there is not. Nora has come, in her mother's colours, and she does not throw in any earth. She looks at the box as if it might still answer. The court thinks that she is cold. You are the only one in the churchyard who knows what she is, or you think that you are. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. The Chaplain shuts his book, and looks round to see who is going to speak.

**Choices:** ① Speak over him yourself (legitimacy +2, his house +6, the Duke −4; Nora −8). ② Ask your brother to say the words (the Duke +8, the Marshal −4, his house −4, legitimacy −1). ③ Take the council in to supper, and share out his work (400 gold; the Marshal, the Steward, the Chaplain and the Spymaster +3 each, the Duke −4).

### C0-31TN · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: Nora was told (`nora_told`), and Ysolde comes home from the north. **Scene:** They bury Malvern with everything that he was owed. There are black horses, and the banner of his house, and behind the bier a page carries the chain that he wore on the day he set the crown on your head. The council has come. It stands a little apart from itself, you notice, every one of them alone. There was always an old man whom they all had to go past to get to you, and now there is not. Nora has come, in her mother's colours, and she does not throw in any earth. She looks at the box as if it might still answer. The court thinks that she is cold. You are the only one in the churchyard who knows what she is, or you think that you are. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. Lady Ysolde has come home for it, eleven days on the road, with a northern cloak over her black. Her husband writes that she may stay as long as she is needed; he is a mild man, she says, and it was a mild letter. The Chaplain shuts his book, and looks round to see who is going to speak.

**Choices:** as C0-31T, and each answer brings Lady Ysolde back to the court (`return_court`).

### C0-31S · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: his honours were taken back (`malvern_shamed`). **Scene:** There are no horses, and no bell. A plain box has been set down beside a hole on the north side of the churchyard, and the Chaplain is there, and six men who have been paid. Nobody told the council to come. It has come, and it stands where it can be seen to have come, and not near. Nora is at the front, in her mother's colours. She has brought nothing, and she says nothing. Somebody has laid a sprig of rosemary on the lid, and nobody will say who. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. A few of the old lord's own people are waiting at the gate with a cart, bareheaded, in case they are let have him.

**Choices:** ① Stay until the grave is filled (his house +8, the Chaplain +4, Nora −4). ② Let his own people take him home (his house +12, Nora −6, legitimacy −1). ③ The supper, as in C0-31.

### C0-31SN · The Funeral — `chapter · template`
**Trigger:** chained from C0-30, month 25: his honours were taken back (`malvern_shamed`), and Ysolde comes home from the north. **Scene:** There are no horses, and no bell. A plain box has been set down beside a hole on the north side of the churchyard, and the Chaplain is there, and six men who have been paid. Nobody told the council to come. It has come, and it stands where it can be seen to have come, and not near. Nora is at the front, in her mother's colours. She has brought nothing, and she says nothing. Somebody has laid a sprig of rosemary on the lid, and nobody will say who. Your brother stands at the edge of the grave longer than anybody, for a man who could not stand him. Lady Ysolde has come home for it, eleven days on the road, with a northern cloak over her black. Her husband writes that she may stay as long as she is needed; he is a mild man, she says, and it was a mild letter. A few of the old lord's own people are waiting at the gate with a cart, bareheaded, in case they are let have him.

**Choices:** as C0-31S, and each answer brings Lady Ysolde back to the court (`return_court`).

### C0-31F · The Lament — `chapter · template`
**Trigger:** behind the funeral, in the same council, where the crown opened its stores in the second gap (`gap_fed`) and did not stop the sermons. **Scene:** On the way back the High Street is too full to ride through. Nobody at court asked Master Corvin Lute for a lament, so he is singing one here, standing on a cooper's block, for nothing. He is Lady Ysolde's bard, and half the realm's, and he is thirty-one and very well dressed, and he knows all of it. Half of the song is about Malvern. There is an old verse in that half, older than the singer. With his own two hands he laid it down, it goes, and forty swords to hold the light. The street has been humming along, and for as long as that verse lasts it does not. The other half is about the second summer, when the doors of the stores stood open, and nobody in the line was asked whose man he was. The street has that half by heart already, which means that he has been singing it for some time. When he sees you he bows without losing the note, and several hundred people turn round to see who it is for, and go on singing.

**Choices:** ① Throw him a purse, and ride on (50 gold; Corvin +6, contentment +2). ② Ask him to sing it at your table (Corvin +10, Ysolde +5, legitimacy +1, the Duke −4).

### C0-31G · The Lament — `chapter · template`
**Trigger:** as C0-31F, where the people carried the gap themselves with the crown's help (`gap_shared`). **Scene:** On the way back the High Street is too full to ride through. Nobody at court asked Master Corvin Lute for a lament, so he is singing one here, standing on a cooper's block, for nothing. He is Lady Ysolde's bard, and half the realm's, and he is thirty-one and very well dressed, and he knows all of it. Half of the song is about Malvern. There is an old verse in that half, older than the singer. With his own two hands he laid it down, it goes, and forty swords to hold the light. The street has been humming along, and for as long as that verse lasts it does not. The other half is about the second summer, and people who counted their own sacks and carried their own bread. There is one line in it about the crown's grain. It is a fair line. The street sings all the rest to itself. When it comes to that one it turns round and sings it to you, quite politely, and then it turns back.

**Choices:** ① and ② as in C0-31F, with their own words.

### C0-31C · The Lament — `chapter · template`
**Trigger:** as C0-31F, where the crown shut its stores or stopped the sermons (`gap_shut`, `sermons_stopped`). **Scene:** On the way back the High Street is too full to ride through. Nobody at court asked Master Corvin Lute for a lament, so he is singing one here, standing on a cooper's block, for nothing. He is Lady Ysolde's bard, and half the realm's, and he is thirty-one and very well dressed, and he knows all of it. Half of the song is about Malvern. There is an old verse in that half, older than the singer. With his own two hands he laid it down, it goes, and forty swords to hold the light. People look at their shoes for it. When he has finished that half he looks at the guard on the corner, and then at you, and he plays the rest without the words. The street knows the words. Nobody sings them. They stand there with their mouths shut, some hundreds of them, until the tune is done. It is the loudest thing that you have heard from this city since they crowned you.

**Choices:** ① Get down, and ask him for the words (Corvin +12, contentment +4, legitimacy −2, the Marshal −4). ② Ride on, and let them stand (Corvin −4, unrest +3). ③ Clear the street (Corvin −15, the Marshal +3, contentment −8, unrest +6).

### C0-31Q · At the Churchyard Gate — `chapter · template`
**Trigger:** chained from the lament, month 26, where a Spymaster sits in his seat; with none, the king never hears of it. **Scene:** Your Spymaster has taken a month to decide whether to trouble you with this, he says, so you may judge what he thinks of it. After the funeral, when everybody had gone in, the Duke walked as far as the churchyard gate with Princess Nora, and they stood under it and talked. It took about as long as a prayer, said slowly. Nobody was near enough to hear. The man who saw them says that the Duke did the talking, with his hat in his hand, and that she looked at the road. At the end he offered her his arm, and she did not take it. She did not walk away either. That is all there is. It may be nothing, he says. A man may speak to his niece at a funeral. He has only noticed that it was the first time.

**Choices:** ① Ask her what he wanted (Nora −5, the Spymaster −4). ② Have the two of them watched (300 gold; the Spymaster +4). ③ Leave it (the Spymaster −3).

### C0-32 · The Conspiracy — `chapter · template`
**Trigger:** the first council from month 25 to month 35 at which Tomas's faction stands at conspiracy and somebody has found it out (`c0_br_conspiracy`): a Spymaster sits and has been sent out in the last six months. **Scene:** Quill shuts the door himself, and then opens it again to see who was behind it. His people have been listening at your brother's kitchens for weeks. It is to be done at Ashvale, at the hunt, on the first clear morning. You are to be taken ill. A coach is ordered, with blinds. A physician has already written down what is the matter with you, and there is a paper in which you resign the crown to your brother, with real affection. Only your own name is wanting. The date has been filled in, to save you the trouble. Lady Corina has sent the usual invitation. She hopes that you will bring a warm cloak.
**Choices:** ① Take Tomas tonight (`arc1_crushed`; the faction is over and he leaves the court for a cell; Lady Corina −15, Lord Edgar −10, legitimacy −4). Where the ledger lies in Quill's strongbox it is read out (`ledger_answered`; legitimacy +3 instead), for 500 gold where he thinks well of the king (20 or more), else 2,000. ② Go to Ashvale and ask him for the pen, or, where the knife was seen, about the knife (`conspiracy_named`, and `knife_answered`; the faction's commitment −15, Tomas +6 or +12, legitimacy +1). ③ Strike first at Ashvale and Harrow (`struck_first`; 1,500 gold, both lords leave the faction for good, Lady Corina −20, Lord Edgar −15, legitimacy −5). Where only one of the two is at court, at that house alone (`struck_ashvale_only` or `struck_harrow_only` as well; 750 gold, legitimacy −3). ④ Give him half of the crown (`tomas_regent`; the faction is over, Tomas +35, Princess Nora −15, Lady Corina +8, legitimacy −10; Nora comes back to court if she had gone over).

### C0-32G · The Conspiracy — `chapter · template`
**Trigger:** as C0-32, and Lady Corina has left the court or is dead. **Scene:** Quill shuts the door himself, and then opens it again to see who was behind it. His people have been listening at your brother's kitchens for weeks. It is to be done at Ashvale, at the hunt, on the first clear morning. You are to be taken ill. A coach is ordered, with blinds. A physician has already written down what is the matter with you, and there is a paper in which you resign the crown to your brother, with real affection. Only your own name is wanting. The date has been filled in, to save you the trouble. Lady Corina is not there to send the usual invitation, so her steward has sent it. He hopes that you will bring a warm cloak.
**Choices:** as C0-32, but ③ only at Harrow (`struck_first`, `struck_harrow_only`; 750 gold, Lord Edgar leaves the faction for good, Lord Edgar −15, legitimacy −3), and not where Lord Edgar is gone too.

### C0-32C · The Conspiracy — `chapter · template`
**Trigger:** the first council from month 25 to month 35 at which Tomas's faction stands at conspiracy and somebody has found it out (`c0_br_conspiracy`): a Spymaster sits and the war chest was kept as it was found (`war_chest_kept`). **Scene:** Quill has the war chest carried up, and sets a candle beside the seal. Silver of the same casting has paid for eleven horses, a closed coach and a physician, all within a mile of your brother's house. It is to be done at Ashvale, at the hunt, on the first clear morning. You are to be taken ill. The physician has already written down what is the matter with you, and there is a paper in which you resign the crown to your brother, with real affection. Only your own name is wanting. Lady Corina has sent the usual invitation. She hopes that you will bring a warm cloak.
**Choices:** ① Take Tomas tonight (`arc1_crushed`; the faction is over and he leaves the court for a cell; Lady Corina −15, Lord Edgar −10, legitimacy +2). Where the ledger lies in Quill's strongbox it is read out (`ledger_answered`; legitimacy +5 instead), for 500 gold where he thinks well of the king (20 or more), else 2,000. ② Go to Ashvale and ask him for the pen, or, where the knife was seen, about the knife (`conspiracy_named`, and `knife_answered`; the faction's commitment −15, Tomas +6 or +12, legitimacy +1). ③ Strike first at Ashvale and Harrow (`struck_first`; 1,500 gold, both lords leave the faction for good, Lady Corina −20, Lord Edgar −15, legitimacy −5). Where only one of the two is at court, at that house alone (`struck_ashvale_only` or `struck_harrow_only` as well; 750 gold, legitimacy −3). ④ Give him half of the crown (`tomas_regent`; the faction is over, Tomas +35, Princess Nora −15, Lady Corina +8, legitimacy −10; Nora comes back to court if she had gone over).

### C0-32CG · The Conspiracy — `chapter · template`
**Trigger:** as C0-32C, and Lady Corina has left the court or is dead. **Scene:** Quill has the war chest carried up, and sets a candle beside the seal. Silver of the same casting has paid for eleven horses, a closed coach and a physician, all within a mile of your brother's house. It is to be done at Ashvale, at the hunt, on the first clear morning. You are to be taken ill. The physician has already written down what is the matter with you, and there is a paper in which you resign the crown to your brother, with real affection. Only your own name is wanting. Lady Corina is not there to send the usual invitation, so her steward has sent it. He hopes that you will bring a warm cloak.
**Choices:** as C0-32C, but ③ only at Harrow (`struck_first`, `struck_harrow_only`; 750 gold, Lord Edgar leaves the faction for good, Lord Edgar −15, legitimacy −3), and not where Lord Edgar is gone too.

### C0-32Q · The Conspiracy — `chapter · template`
**Trigger:** the first council from month 25 to month 35 at which Tomas's faction stands at conspiracy and somebody has found it out (`c0_br_conspiracy`): the Queen went on dining at Tomas's table (`queen_secret`). **Scene:** Queen Victoria comes back early from your brother's table, and does not take off her gloves. She has kept her chair there, as you asked, and tonight, over the pears, they forgot that she was in it. It is to be done at Ashvale, at the hunt, on the first clear morning. You are to be taken ill. A coach is ordered, with blinds. A physician has already written down what is the matter with you, and there is a paper in which you resign the crown to your brother, with real affection. Only your own name is wanting. The witnesses have signed. Then she takes off her gloves. They had put her down as a witness, she says.
**Choices:** ① Take Tomas tonight (`arc1_crushed`; the faction is over and he leaves the court for a cell; Lady Corina −15, Lord Edgar −10, legitimacy −4). ② Go to Ashvale and ask him for the pen, or, where the knife was seen, about the knife (`conspiracy_named`, and `knife_answered`; the faction's commitment −15, Tomas +6 or +12, legitimacy +1). ③ Strike first at Ashvale and Harrow (`struck_first`; 1,500 gold, both lords leave the faction for good, Lady Corina −20, Lord Edgar −15, legitimacy −5). Where only one of the two is at court, at that house alone (`struck_ashvale_only` or `struck_harrow_only` as well; 750 gold, legitimacy −3), and at neither where both are gone. ④ Give him half of the crown (`tomas_regent`; the faction is over, Tomas +35, Princess Nora −15, Lady Corina +8, legitimacy −10; Nora comes back to court if she had gone over).

### C0-33 · Cousins — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands, and either his son saw him broken in open council (`aymer_resentful`) or the faction is at conspiracy (`c0_br_cousins`); the king told Nora how her mother died (`nora_told`). **Scene:** Princess Nora comes in unannounced, with her cousin Aymer by the sleeve. He is your brother's son, not yet twenty, and he waited for her this morning with a message from his father. She has him say it again, to the wall above your head. Elene O-kala did not die of a fever. Duke Tomas can prove it, and will see justice done, and after him the crown is to be Nora's. He had expected her to weep, Nora says. She has known it since the old man died, and did not have to hear it from an uncle. She gave her cousin her word that he would walk out of here. What are you going to do about that?
**Choices:** ① Send Aymer home (`aymer_home`; Nora +8, Tomas +4, Aymer +8, the faction's commitment −8). ② Keep him, and write to his father (he is held at court; Nora −14, Tomas −20, Aymer −20, Tomas's commitment −20, legitimacy −3). ③ Ask him what he wants (`aymer_kings`; 600 gold, Nora +3, the faction's commitment −10): where he was not wronged he stays with the king (Aymer +25, Tomas −14); where he saw his father broken he asks for his father's chair back (Aymer +15, Tomas +10, legitimacy −4). Whatever the answer, the king knows of the offer (`offer_exposed`), and the faction is weaker for it.

### C0-33S · Cousins — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands, and either his son saw him broken in open council (`aymer_resentful`) or the faction is at conspiracy (`c0_br_cousins`); it was read out in the hall (`malvern_shamed`). **Scene:** Princess Nora comes in unannounced, with her cousin Aymer by the sleeve. He is your brother's son, not yet twenty, and he waited for her this morning with a message from his father. She has him say it again, to the wall above your head. Nobody has paid for Elene O-kala but a dead man, who lost his banner. Duke Tomas will see that somebody does, and after him the crown is to be Nora's. She thought about it as far as your door, Nora says. But you had it read out when you could have kept it, and her uncle never would have. She gave her cousin her word that he would walk out of here. What are you going to do about that?
**Choices:** as C0-33.

### C0-33D · Cousins — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands, and either his son saw him broken in open council (`aymer_resentful`) or the faction is at conspiracy (`c0_br_cousins`); the secret was buried (`malvern_secret_buried`), and Nora's opinion of the king is 0 or more. **Scene:** Princess Nora comes in unannounced, with her cousin Aymer by the sleeve. He is your brother's son, not yet twenty, and he waited for her this morning with a message from his father. She has him say it again, to the wall above your head. Elene O-kala did not die of a fever. Old Malvern gave the order. Duke Tomas will see justice done, and after him the crown is to be Nora's. She does not look at her cousin. She looks at you, and has her answer before you have found one. She brought it to you all the same, she says, and you might remember that. She gave her cousin her word that he would walk out of here. What are you going to do about that?
**Choices:** as C0-33.

### C0-33N · Cousins — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands, and either his son saw him broken in open council (`aymer_resentful`) or the faction is at conspiracy (`c0_br_cousins`); the secret was buried (`malvern_secret_buried`), and Nora's opinion of the king is below 0. **Scene:** Princess Nora's sword is on the council table, wrapped in a cloth. She left it with the armourer last night, and nobody has seen her since the gates were opened. Her cousin Aymer has come in her place. He is your brother's son, not yet twenty, and he stands quite still while you read her letter. Her uncle has told her how her mother died, and who gave the order. You have known it since the old man died. She waited, she writes, to see whether you would tell her. She has gone to your brother's house, and has not taken anything that was yours.
**Choices:** as C0-33 with Aymer, except that nothing is owed to Nora, the faction's other members do not cool, and sending him home costs legitimacy −2. Whatever the answer, she has gone over (`nora_defected`, `go_over`): she leaves the court and her command, and stands in the faction at commitment 70; Nora −30, and her tie to Tomas +60.

### C0-36 · Between Brothers — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas thinks well enough of the king (his opinion 20 or more), no promise made to him has been broken, and the faction keeps no secret that the king has yet to hear (`c0_br_brothers`); the knife was never seen, or he has answered for it. **Scene:** It is late, and you have sent the servants to bed, when your brother knocks. He has brought the candle himself. He sets it on the table between you and sits down where he sat the last time, and this time he keeps both his hands where you can see them. He has been doing some arithmetic, he says. He put down what he was owed on one side and what he was given on the other, and it will no longer come out in his favour, which is a great nuisance, because he had got used to it. Whoever still dines with him will go home if he tells them to. He would have made a good king, he says. He looks at the candle for a while. You are not a bad one.
**Choices:** ① Let it be finished (`arc1_reconciled`; the faction is over, Tomas +15, Lady Corina −6, Princess Nora −4, legitimacy +2). ② Have him say it to the council (`arc1_reconciled`; the faction is over, Tomas +5, Lady Corina −8, legitimacy +5). ③ Send him home (`brother_refused`; the faction's commitment +15, Tomas −25, Princess Nora +4); he does not come again.

### C0-36K · Between Brothers — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas thinks well enough of the king (his opinion 20 or more), no promise made to him has been broken, and the faction keeps no secret that the king has yet to hear (`c0_br_brothers`); the knife was seen (`c0_attempt`) and he has not answered for it. **Scene:** It is late, and you have sent the servants to bed, when your brother knocks. He has brought the candle himself. He sets it on the table between you and sits down where he sat the last time, and this time he keeps both his hands where you can see them. The knife that came in with the preacher was Aldwin Reeve's, he says. You may know that much already. He did not send it. He heard of it a week too late to stop it, and he said nothing to you, that week or any week since, because then he would have had to say how he knew. He has carried it about with him for two years. He would like to put it down here, he says, if there is room on the table.
**Choices:** as C0-36; whatever the answer, he has told it (`knife_answered`).

### C0-37 · The Duke Alone — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands in name only: nobody is in it but himself, or it has fallen back to grumbling (`c0_br_alone`), the petition having been put and answered. **Scene:** The Steward has noticed it by the wine. Your brother used to order for twenty, and this quarter he has sent most of it back. Lady Corina now has Thursdays of her own, and Lord Edgar finds that he is wanted at home on that day, by his cattle. Each of them has been to see you, on different mornings, to mention how seldom they ever went. This evening your brother asks you for an hour. He has brought no paper, and nobody with him. He would like to know what you mean to do with him, he says, because he finds that there is no longer anybody else he can ask.
**Choices:** ① Send him home (`tomas_sent_home`; he leaves the court, Tomas −8, legitimacy +3). ② Keep him at court (`tomas_kept_near`; his influence −15, Tomas +4, legitimacy +1). ③ Set him to mend the valley's bridges (`tomas_put_to_work`; 800 gold, Tomas +14, contentment +2, legitimacy −1). Whatever the answer, the faction is over and the first arc is settled (`arc1_marginalized`).

### C0-37G · The Duke Alone — `chapter · template`
**Trigger:** as C0-37 or C0-37S, and Lady Corina or Lord Edgar has left the court or is dead, where neither C0-37SE nor C0-37SC says it. **Scene:** The Steward has noticed it by the wine. Your brother used to order for twenty, and this quarter he has sent most of it back. Some of those who drank it are no longer at court, and at his table nobody asks where they are. The others now have Thursdays of their own. Each of them has been to see you, on different mornings, to mention how seldom they ever went. This evening your brother asks you for an hour. He has brought no paper, and nobody with him. He would like to know what you mean to do with him, he says, because he finds that there is no longer anybody else he can ask.
**Choices:** as C0-37.

### C0-37S · The Duke Alone — `chapter · template`
**Trigger:** the first council from month 27 to month 35 at which Tomas's faction stands in name only: nobody is in it but himself, or it has fallen back to grumbling (`c0_br_alone`), the king having struck first (`struck_first`), and Lady Corina not Chancellor. **Scene:** Since your men sat down to breakfast in their halls, Lady Corina and Lord Edgar have come to court every week, so that they may be seen here. They sit at the two ends of one bench. When your brother comes in, each of them finds something to look at. He wishes them good morning, by name, as he always has, and nobody takes the chair next to his. This evening your brother asks you for an hour. He has brought no paper, and nobody with him. He would like to know what you mean to do with him, he says, because he finds that there is no longer anybody else he can ask.
**Choices:** as C0-37.

### C0-37SE · The Duke Alone — `chapter · template`
**Trigger:** as C0-37S, and Lady Corina has left the court or is dead; the crown's men sat in Lord Edgar's hall, and he is at court. **Scene:** Since your men sat down to breakfast in his hall, Lord Edgar has come to court every week, so that he may be seen here. He sits at one end of a bench and leaves the rest of it empty, as if somebody were still coming. When your brother comes in, he finds something to look at. Your brother wishes him good morning, by name, as he always has, and nobody takes the chair next to your brother's. This evening your brother asks you for an hour. He has brought no paper, and nobody with him. He would like to know what you mean to do with him, he says, because he finds that there is no longer anybody else he can ask.
**Choices:** as C0-37.

### C0-37SC · The Duke Alone — `chapter · template`
**Trigger:** as C0-37S, and Lord Edgar has left the court or is dead; the crown's men sat in Lady Corina's hall, and she is at court. **Scene:** Since your men sat down to breakfast in her hall, Lady Corina has come to court every week, so that she may be seen here. She sits at one end of a bench and puts her gloves on the other, so that nobody will join her. When your brother comes in, she finds something to look at. Your brother wishes her good morning, by name, as he always has, and nobody takes the chair next to your brother's. This evening your brother asks you for an hour. He has brought no paper, and nobody with him. He would like to know what you mean to do with him, he says, because he finds that there is no longer anybody else he can ask.
**Choices:** as C0-37.

### C0-38F · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): fed, and Cassian at liberty (`arc=hungry_crowd:fed`). **Scene:** Nobody has written to you from the Louthton about bread, and it is the Steward who mentions it, as one mentions a noise that has stopped. There is bread in the valley. It is there on a Saturday as well as on a Monday, and she has had it counted twice, because she did not care to be the first to say so. Lady Ysolde says that the mill children have begun to leave their crusts, and that she was never so glad to see good food wasted. The Chaplain's pews are full, and he would like to think that it was the preaching. And Cassian the Barefoot is standing in your yard with his hat in his hands. He used to know exactly what to ask you for. He has been there since the morning bell, trying to think of something.
**Choices:** ① Go down, and ask him what else there is (Cassian +12, contentment +3, legitimacy −1). ② Give him the keys, and let him count the stores (legitimacy +3, Cassian +6, the Steward −4). ③ Give the valley a day's holiday (2,000 grain, contentment +6, unrest −3, the Steward −3).

### C0-38FH · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): fed, and Cassian in the cells (`held=char_prophet_cassian`). **Scene:** Nobody has written to you from the Louthton about bread, and it is the Steward who mentions it, as one mentions a noise that has stopped. There is bread in the valley. It is there on a Saturday as well as on a Monday, and she has had it counted twice, because she did not care to be the first to say so. Lady Ysolde says that the mill children have begun to leave their crusts. The Chaplain went down to the cells to tell Cassian, because somebody had to. Cassian made him go through it town by town. He asked about the widows, and about the houses at the ends of the lanes. Then he sat for a while, the Chaplain says, with his hands on his knees, and wanted to know whether there was anything left that he was in here for. The Chaplain told him that he would ask.
**Choices:** ① There is nothing. Let him out (he is let go, Cassian +20, the Chaplain +6, unrest −4, contentment +3, legitimacy −1). ② There is. He broke the peace, and bread does not mend it (legitimacy +2, Cassian −12, the Chaplain −8, unrest +2).

### C0-38G · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): co-opted, through the guild's charter alone. **Scene:** Tessa Marden has brought the Louthton guild's warden up to the council, and nobody can remember where a warden sits, so a chair has been fetched. It is about the scales. The guild fed its own people through the second summer, on some of the crown's grain and a good deal of its own, and ever since then the whole valley has wanted its grain weighed at the guild's warehouse and nowhere else, which makes them the crown's scales in everything but name. They would like the name. There is a new clerk to go with them, at fourpence a day. He had to be asked twice, the warden says, and he cannot be got to wear the shoes. Cassian spent years asking whose hand it was on the door of the stores. On Tuesdays, now, it is his.
**Choices:** ① They may have the name, and the crown's seal on the weights (300 gold, Tessa +8, Cassian +8, contentment +4, legitimacy +1). ② The crown's name, and the crown's man beside them (200 gold, legitimacy +3, Tessa −4, Cassian −4).

### C0-38B · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): co-opted, through the Church's bread (`church_bread`). **Scene:** The Church has gone on giving bread at its doors in the market towns, and the Chaplain has found out that bread is the easy part. He did not know who needed it. He has therefore done what he swore that he would not do, and asked. Cassian the Barefoot had the list. The two of them now stand at the two ends of one trestle on market days, and hand out loaves, and they have not yet agreed about a single verse. The man is wrong on grace, the Chaplain tells you, and worse than wrong on tithes, and nobody goes home without. He has come to ask you for a licence, so that it may be preached indoors, under a roof, by somebody who can be found afterwards. Cassian will take it, he says. He will do everything that it asks of him except the shoes.
**Choices:** ① Then let him preach barefoot (Cassian +12, the Chaplain +2, contentment +4, unrest −3). ② A licence is a licence. With shoes on (the Chaplain +6, Cassian −4, legitimacy +2).

### C0-38D · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): co-opted, through the king's answer at the market cross (`prophet_debated`). **Scene:** It began on the day when you stood at the market cross and answered him yourself. He came back the next month, to see whether you would. You did not, but the Steward was passing, and she could not let it stand, about the barley. Now it is the first Monday of every month. Cassian the Barefoot says what is wrong, and somebody of the crown's has to get up beside him and say why, and the town decides which of them to cheer. The Marshal lasted for four minutes. Guildmaster Tessa has put out benches. Lady Ysolde has not missed one yet. He would like it written down, Cassian says: that he may ask, and that somebody must come. He has begun to look forward to it, and he does not think that it can be good for him.
**Choices:** ① Write it down: he may ask, and somebody must come (Cassian +12, contentment +5, unrest −4, the Marshal −3, legitimacy −1). ② He may ask. The crown will not be sent for (legitimacy +2, Cassian −6, unrest +1).

### C0-38S · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): suppressed, the stores having been shut (`gap_shut`), and Cassian at liberty. **Scene:** It is quiet in the valley. The Marshal reports it as good news: no carts turned over, and nobody at the mill yards after dark. The Steward has a report as well. Since the stores were shut in the second summer the Louthton has lost forty hearths, and she would like to know whether to go on sending them the tax roll. Lady Ysolde drove down there, and they took off their hats to her, the whole street, and not one of them said good morning. Cassian the Barefoot has come back to the yard where he first preached. He stood there for an hour on Sunday, and nobody had forbidden it. They went past him with their eyes on the ground, as one goes past a man who may ask one for something. He did not have the heart to begin.
**Choices:** ① Open the stores. Late is still something (8,000 grain, contentment +8, unrest −3, Cassian +4). ② Have the forty read out in the great church (legitimacy −3, contentment +5, the Chaplain +10, the Marshal −4). ③ Quiet is what the crown asked for (legitimacy +2, contentment −5, the Marshal +4, the Chaplain −8).

### C0-38SH · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): suppressed, and Cassian in the cells (`held=char_prophet_cassian`). **Scene:** It is quiet in the valley, and in the market towns, and nobody has climbed the steps of a market cross for so long that there is grass between the stones. The Marshal reports it as good news. Lady Ysolde drove down to the Louthton, and they took off their hats to her, the whole street, and not one of them said good morning. The Chaplain has something to report as well, and he does not know under what heading. He goes down to the cells on Mondays. He and Cassian have quarrelled there every Monday since the man was brought in, about grace, and tithes, and whose hand is on the door, and he has come to depend on it. Last Monday Cassian agreed with everything that he said. He came back up the stairs, he tells you, and tried to think what it was that he had won.
**Choices:** ① Let him out, before he agrees with me as well (he is let go, Cassian +10, the Chaplain +8, contentment +5, unrest +4, legitimacy −2). ② Leave him. It is what a cell is for (legitimacy +2, contentment −4, the Chaplain −8, the Marshal +3).

### C0-38W · The Valley's Answer — `chapter · template`
**Trigger:** the first council from month 26 on once the hungry crowd's story has ended (`c0_br_valley`): suppressed by the last month alone: the crown neither shut its stores nor stopped the sermons. **Scene:** It is the end of the third winter, and the valley is quiet. Nobody says that the crown gave nothing. It put grain on the road in the second summer, and the grain was eaten, and then there was another winter. The Steward has done the sum in three ways, and what she cannot get out of it is whose fault it is. Cassian the Barefoot has been round the market towns, and has come back by the same road. They heard him out, he says. They stood very close together, and when he had finished nobody cheered, and nobody threw anything, and he saw that they had come because it was warmer. Lady Ysolde asked a baker's wife how things were, and was told that they could not complain. She has been thinking about the word ever since. It is not peace, the Chaplain says. Shouting takes bread.
**Choices:** ① Send down what can be spared (6,000 grain, contentment +6, unrest −3, the Steward −3). ② Go down there, and stand in the line (legitimacy +3, contentment +3, Cassian +6, the Marshal −2). ③ The spring will do it (contentment −3, unrest +2, the Chaplain −4).

### C0-39 · A Letter from the North — `chapter · template`
**Trigger:** chained from the lament, month 33: the river road was never closed, and no silver was found on it. **Scene:** Envoy Petra Kolev has asked for the small room and not the hall. The Steward has already been paid for the candles in the Envoys' Wing, to the last stub, and through the window you can see the trunks being roped on to a cart. She thanks you for two years of dinners, item by item, as if somebody were going to check it. The letter is from her queen, and it is beautifully written. The Emperor's health is delicate, it says, and he has gone to live in her winter palace, where the air is good. He has been pleased to name her Protector of {empire_realm}, and to let her sign for him in everything that might tire him. She is sure that all his neighbours will wish to come in the spring and kneel to him, and she looks forward to receiving them. The Emperor has put his own name to it, to show that he is content. Under the name, in the same ink and very small, he has added that every window in the palace looks on to the courtyard. Envoy Kolev has watched you read as far as that, and now she is looking at the fire. She has been called home, she says. Her queen does not need an envoy here any longer. She would like to have an answer to carry, and to be on the north road before the snow is.
**Choices:** ① Greet the Protector (`north_acknowledged`; Queen Isabeau +10, Petra +4, the Chaplain −4, legitimacy −3). ② Write to the Emperor, and to nobody else (`emperor_answered`; the Emperor +12, Queen Isabeau −12, the Chaplain +4, legitimacy +3). ③ Send no answer (`letter_unanswered`; Queen Isabeau −4, the Spymaster +4, Petra −3). Every answer sends Petra home (`leave_court`).

### C0-39C · A Letter from the North — `chapter · template`
**Trigger:** chained from the lament, month 33: the king named the sickle at C0-09 (`c0_smuggling_cut`). **Scene:** Envoy Petra Kolev has asked for the small room and not the hall. The Steward has already been paid for the candles in the Envoys' Wing, to the last stub, and through the window you can see the trunks being roped on to a cart. Two years ago, she says, you signed her treaty, and then you asked her about the sickle at the foot of the tallies. She has often thought about it since. You were the first king she had met who read to the bottom of the page. The letter is from her queen, and it is beautifully written. The Emperor's health is delicate, it says, and he has gone to live in her winter palace, where the air is good. He has been pleased to name her Protector of {empire_realm}, and to let her sign for him in everything that might tire him. She is sure that all his neighbours will wish to come in the spring and kneel to him, and she looks forward to receiving them. The Emperor has put his own name to it, to show that he is content. Under the name, in the same ink and very small, he has added that every window in the palace looks on to the courtyard. Envoy Kolev has watched you read as far as that, and now she is looking at the fire. She has been called home, she says. Her queen does not need an envoy here any longer. She would like to have an answer to carry, and to be on the north road before the snow is.
**Choices:** as C0-39.

### C0-39S · A Letter from the North — `chapter · template`
**Trigger:** chained from the lament, month 33: the raiders' war chest was found (`war_silver_found`, W-05). **Scene:** Envoy Petra Kolev has asked for the small room and not the hall. The Steward has already been paid for the candles in the Envoys' Wing, to the last stub, and through the window you can see the trunks being roped on to a cart. The wax on the letter is red, with a silver sickle pressed into it, and you have both seen it before. Nobody mentions a chest. The letter is from her queen, and it is beautifully written. The Emperor's health is delicate, it says, and he has gone to live in her winter palace, where the air is good. He has been pleased to name her Protector of {empire_realm}, and to let her sign for him in everything that might tire him. She is sure that all his neighbours will wish to come in the spring and kneel to him, and she looks forward to receiving them. The Emperor has put his own name to it, to show that he is content. Under the name, in the same ink and very small, he has added that every window in the palace looks on to the courtyard. Envoy Kolev has watched you read as far as that, and now she is looking at the fire. She has been called home, she says. Her queen does not need an envoy here any longer. She would like to have an answer to carry, and to be on the north road before the snow is.
**Choices:** as C0-39.

### C0-40J · The Chapter's Close — `chapter · template`
**Trigger:** the close of the chapter (`c0_br_close`), Act I having ended on A Just Beginning (`c0_end_just`). **Scene:** The Steward has brought up the crown's roll. One is written every three years, for whoever sits here next, and she would like you to hear it before it is sewn. The first sheet is the year of the bond. It was kept, she reads, and the book went down the long table for everybody to see, and in the valley they tolled the mill bells for an hour. She never found out who started it, and she has put that down as well. Your brother's son was standing by the door. That is not on the sheet, she says, but she remembers his face.
**Choices:** ① And my brother? (the page of the king's brother opens in the same council (`c0_br_close_tomas`)).

### C0-40C · The Chapter's Close — `chapter · template`
**Trigger:** the same, Act I having ended on The Compromising King (`c0_end_compromise`). **Scene:** The Steward has brought up the crown's roll. One is written every three years, for whoever sits here next, and she would like you to hear it before it is sewn. The first sheet is the year of the bond. It was kept, she reads, and the accounts balanced, and nobody was blamed for anything. The writing stops halfway down. She has left the rest of the sheet white, and she does not say why. You know what would go there. So does everybody who sat at this table that winter, and they have all been very civil about it ever since.
**Choices:** as C0-40J.

### C0-40I · The Chapter's Close — `chapter · template`
**Trigger:** the same, Act I having ended on The Iron Crown (`c0_end_iron`). **Scene:** The Steward has brought up the crown's roll. One is written every three years, for whoever sits here next, and she would like you to hear it before it is sewn. The first sheet is the year of the bond. It was kept, she reads, and the mills were built again in stone, and the grain came in on the day it was due. There were four figures in the bond, and two of them were always read out at this table with more pleasure than the others. She has written down all four, and she reads them in one and the same voice, and does not look up.
**Choices:** as C0-40J.

### C0-40W · The Chapter's Close — `chapter · template`
**Trigger:** the same, Act I having ended on The Empty Winter (`c0_end_winter`). **Scene:** The Steward has brought up the crown's roll. One is written every three years, for whoever sits here next, and she would like you to hear it before it is sewn. The first sheet is the year of the bond. Four figures were promised, she reads, and the crown was short. She gets through it in one breath, as one pulls out a splinter. Nobody said a word about it at the time. She remembers that very well, because she had an answer ready, and she had to take it home with her again.
**Choices:** as C0-40J.

### C0-40TR · The Chapter's Close — `chapter · template`
**Trigger:** behind the page of Act I (`c0_br_close_tomas`): the first story ended reconciled. **Scene:** The second sheet is your brother's. She had ruled it for a longer story. There was a party, and there was going to be trouble, and then one night he came up your stairs with a candle, and after that there is nothing to put down. He has been told that he has a sheet. He asked whether he came out of it well, and she told him that he came out of it short. She thinks that he was pleased.
**Choices:** ① And the valley? (the valley's page (`c0_br_close_valley`)).

### C0-40TC · The Chapter's Close — `chapter · template`
**Trigger:** the same: crushed, the Duke taken for his plot. **Scene:** The second sheet is your brother's, and the last thing on it is the number of a cell. She has the date of the hunt, and who was to have been there, and what was written on the paper. All of it is in order. Every Friday somebody sends a basket down to him, with a cloth over it, and the guards let it through. That is not entered anywhere, she says, and she looks out of the window while she says it. She asks whether she ought to leave room under the number.
**Choices:** as C0-40TR.

### C0-40TH · The Chapter's Close — `chapter · template`
**Trigger:** the same: marginalized, by the king's answer to C0-37 (`arc1_marginalized`). **Scene:** The second sheet is your brother's, and it ends with an hour. He asked you for one, and you gave it to him, and he was told what was to become of him. For the rest of it she has gone by the wine. She has how many sat down with him in each quarter, and it only ever goes one way. It is the clearest account that she has ever drawn up, she says. She would have liked it to be about something else.
**Choices:** as C0-40TR.

### C0-40TD · The Chapter's Close — `chapter · template`
**Trigger:** the same: marginalized, by the last month alone. **Scene:** The second sheet is your brother's. For a time it was thought that something would come of him and his friends. She has a good deal about what they said, and at whose table, and in how low a voice, and when she looks for what they did, she cannot find it. Nothing has been settled, either. She has ruled a line under the last entry, and she has done it in lead, which rubs out. She has never done that before.
**Choices:** as C0-40TR.

### C0-40TG · The Chapter's Close — `chapter · template`
**Trigger:** the same: conceded, half of the crown given (`tomas_regent`). **Scene:** The second sheet was to have been your brother's, and he has not got one. Every order since he was given the other chair has two names under it, so she has had to put his doings in among yours. He has read them through already. He was very pleasant about it. He asked for one word to be altered, and it was the word half. The people who come up with petitions used to look from one of you to the other before they began. She has noticed that they do not do it now, and she would sooner not write down which of you they look at.
**Choices:** as C0-40TR.

### C0-40TU · The Chapter's Close — `chapter · template`
**Trigger:** the same: unsettled, the Duke's party at obstruction or beyond when the last month came. **Scene:** The second sheet is your brother's, and it has no end. He has his friends still, and in their halls the crown's orders are received very politely, and put away in a drawer. She has read it over several times, she says, and she cannot tell you whether it is a quarrel or a second government. She would not care to guess in ink. She has left the rest of the sheet white, and laid two clean ones behind it.
**Choices:** as C0-40TR.

### C0-40VF · The Chapter's Close — `chapter · template`
**Trigger:** behind the brother's page (`c0_br_close_valley`): the hungry crowd's story ended fed. **Scene:** The third sheet is the valley's, and it is mostly bread. She has the loaves and the price of them, month by month, and the names of the mills. She had meant to give you only the total, and she reads you all of it. Before there was any bond it was the Brotherhood that fed those people, because the crown did not. She has put that at the top. The one figure is not worth very much, she says, without the other.
**Choices:** ① And the west? (the west's page (`c0_br_close_west`)).

### C0-40VG · The Chapter's Close — `chapter · template`
**Trigger:** the same: co-opted. **Scene:** The third sheet is the valley's, and other people have written on it. She sent it down there to be checked, and it came back with corrections in four different hands, and somebody had added up her column again at the side. It was right the first time, she says. She thinks that they knew that. The people who used to stand outside and shout have been let in to help with the counting, and it turns out that they are very particular. She has not made a fair copy. She is going to have it sewn in as it is.
**Choices:** as C0-40VF.

### C0-40VS · The Chapter's Close — `chapter · template`
**Trigger:** the same: suppressed. **Scene:** The third sheet is the valley's, and it did not take her long. No carts were turned over, and no doors were broken, and nobody came up with a petition. She has the hearths for each of the three years, one under another. She reads you the first number, and then the third. She had a clerk count them again, because she hoped that he had made a mistake. He is a careful boy, she says. She has kept him on.
**Choices:** as C0-40VF.

### C0-40WL · The Chapter's Close — `chapter · template`
**Trigger:** behind the valley's page (`c0_br_close_west`): the enemy came and was not driven out (`border_lost`), and still holds a town. **Scene:** The fourth sheet is the west's. The Marshal wrote it, and she has corrected the spelling. It has a town in it that pays its dues to {raider_realm}. She has kept the column open all the same, and she reads you what used to be in it. The captain who sits there now has written to her twice, to ask for the town's old books, so that he can do the thing properly. She has not answered him. It can be got back, the Marshal has put at the bottom. She did not have to correct that. He has had practice in writing it.
**Choices:** ① And the north? (the north's page (`c0_br_close_north`)).

### C0-40WR · The Chapter's Close — `chapter · template`
**Trigger:** the same: `border_lost`, and no town is in the enemy's hands any longer. **Scene:** The fourth sheet is the west's. The Marshal wrote it, and she has corrected the spelling. The war there went on after it ought to have been over, and there was a council that sat down without a peace. He has not left that out. But tonight every town in the west has your colours on its wall, and he has put that at the very top, by itself, although it came last. She told him that a roll goes by the order of the days. He said that he knew it did.
**Choices:** as C0-40WL.

### C0-40WB · The Chapter's Close — `chapter · template`
**Trigger:** the same: `border_burned`. **Scene:** The fourth sheet is the west's. The Marshal wrote it, and she has corrected the spelling. They came, and they took what they could carry, and they were got rid of. The fighting is his, and it fills one side. The other side is hers. It has the barns and the roofs, a line to each, and she had to write small. People have gone back there to live. She knows it, she says, because they have begun to ask her for things again. It is mostly nails.
**Choices:** as C0-40WL.

### C0-40WT · The Chapter's Close — `chapter · template`
**Trigger:** the same: `spears_turned`. **Scene:** The fourth sheet is the west's. The Marshal wrote it, and it is four lines long. They came over the border, it says, and they were sent home, and no gate was opened to them. She asked him whether he would not like to say a little more. He took it away and thought about it for a day, and he brought it back with the date on it. There is another sheet sewn in behind, with names. She would like you to know that it is there, she says. She does not read it out.
**Choices:** as C0-40WL.

### C0-40WN · The Chapter's Close — `chapter · template`
**Trigger:** the same: `spears_never_came`. **Scene:** The fourth sheet is the west's, and there is hardly anything on it. There was going to be a war, and everybody was ready for it, and there was no battle. The Marshal was asked to write it up, and he sent her a list of what had been eaten. She has tried to say it better. A roll has no place in it for a thing that did not happen, she says, so she has put it under expenses. It is the largest sum on the page, and she finds that she does not mind it.
**Choices:** as C0-40WL.

### C0-40NP · The Chapter's Close — `chapter · template`
**Trigger:** behind the west's page (`c0_br_close_north`), the chapter's last: the Protector was greeted (`north_acknowledged`). **Scene:** The last sheet is the north's, and there is one line on it. You wished the Protector a mild winter. She has written back to thank you, and it is a kind letter. {neighbor_realm} will expect you in the second week of spring, with not too many horses. Another paper had been folded up inside, very small. The Emperor sends his regards. He can see the road to {player_realm} from his windows, he says, and there is a great deal on it lately, and all of it is going one way. She squares the five sheets, and asks whether she may have them sewn.
**Choices:** ① The reign goes on (`chapter_closed`: the chapter is over, and the reign plays on).

### C0-40NE · The Chapter's Close — `chapter · template`
**Trigger:** the same: the Emperor was written to (`emperor_answered`). **Scene:** The last sheet is the north's. You wrote to the Emperor, and to nobody else, and from {neighbor_realm} nobody else has written back. But a carter came to the kitchen door on Tuesday with a lady's glove, and said that you would know it. There was a paper in the thumb. The Emperor is well, it says, in very small writing. He has little to do but count what goes by under his windows, and since you were kind enough to ask, it was sixty wagons last week, covered, on the road to {player_realm}. She squares the five sheets, and asks whether she may have them sewn.
**Choices:** as C0-40NP.

### C0-40NS · The Chapter's Close — `chapter · template`
**Trigger:** the same, and where nothing else holds: no answer was sent (`letter_unanswered`). **Scene:** The last sheet is the north's. You sent no answer, and she has written that down, because it was one. There has been no letter from {neighbor_realm} since. There have been merchants. They are very civil, and they hardly ask the price of anything, and three of them have wanted to know how deep the river is below the bridge. They pay in new silver. The Emperor used to look straight out of his coins, as if he were about to speak to you. On these he has been turned to face the wall. She squares the five sheets, and asks whether she may have them sewn.
**Choices:** as C0-40NP.

---

## Branch tables

`data/story/chapter_branches.csv`, evaluated top to bottom; the first rule whose `requires` holds wins. Every table ends in an `always` rule, so no branch can dead-end by accident.

| branch | rule | goes to |
|---|---|---|
| `c0_br_spy` | `flag=c0_council_heard` | C0-03L |
| | `trait_of=spymaster:schemer` | C0-03A |
| | `always` | C0-03L |
| `c0_br_guard` | `flag=c0_hall_searched` | C0-04S |
| | `always` | C0-04A |
| `c0_br_charter` | `held=char_prophet_cassian` | C0-08S |
| | `always` | C0-08 |
| `c0_br_tax` | `flag=c0_warden_tomas` | C0-10 |
| | `flag=c0_seed_lent` | C0-11H |
| | `always` | C0-11T |
| `c0_br_harvest` | `flag=c0_seed_lent` | C0-11HK |
| | `always` | C0-11TK |
| `c0_br_offer` | `flag=c0_ledger_public` | C0-06P |
| | `always` | C0-06 |
| `c0_br_reckoning` | `flag=c0_ledger_public` **and** `flag=c0_warden_tomas` | C0-12P, the next month |
| | `flag=c0_ledger_shown` | C0-12P, the next month |
| | `flag=c0_ledger_public` | C0-12P, in two months |
| | `flag=c0_warden_tomas` | C0-12, the next month |
| | `always` | C0-12, in two months |
| `c0_br_ending` (C0-12, C0-12P ①) | iron bond kept **and** `flag=c0_path_suppress` **and** `flag=c0_ledger_shown` | C0-15P The Iron Crown |
| | iron bond kept **and** `flag=c0_path_suppress` | C0-15 The Iron Crown |
| | bond kept **and** `flag=c0_ledger_shown` **and** `flag=c0_warden_crown` | C0-13K A Just Beginning |
| | bond kept **and** `flag=c0_ledger_shown` | C0-13 A Just Beginning |
| | bond kept, no charter **and** `held=char_prophet_cassian` | C0-14LH The Compromising King |
| | bond kept, no charter | C0-14L The Compromising King |
| | bond kept | C0-14 The Compromising King |
| | `flag=c0_ledger_shown` | C0-16P The Empty Winter |
| | `always` | C0-16 The Empty Winter |
| `c0_br_spared` (C0-12P ② ③) | iron bond kept **and** `flag=c0_path_suppress` | C0-15 |
| | bond kept, no charter **and** `held=char_prophet_cassian` | C0-14LH |
| | bond kept, no charter | C0-14L |
| | bond kept | C0-14P The Compromising King |
| | `always` | C0-16 |
| `c0_br_newyear` (the endings) | `flag=c0_end_just` **and** `flag=c0_betrothal` | C0-20JN, the next month |
| | `flag=c0_end_just` | C0-20J |
| | `flag=c0_end_compromise` **and** `flag=c0_betrothal` | C0-20CN |
| | `flag=c0_end_compromise` | C0-20C |
| | `flag=c0_end_iron` **and** `flag=c0_betrothal` | C0-20IN |
| | `flag=c0_end_iron` | C0-20I |
| | `flag=c0_betrothal` | C0-20WN |
| | `always` | C0-20W |
| `c0_br_knife` (C0-20) | `flag=c0_knife_hunt` **and** `holds=chancellor:char_chancellor` | C0-20K, in the same council |
| | `flag=c0_knife_hunt` | C0-20KC, in the same council |
| | `flag=foray_silver_seen` | C0-21S, the next month |
| | `always` | C0-21, the next month |
| `c0_br_muster` (C0-20K, C0-20KC) | `flag=foray_silver_seen` | C0-21S, the next month |
| | `always` | C0-21, the next month |
| `c0_br_petition` (Tomas's faction, `FactionSystem`) | `law>=tax_rate:4` | C0-23, in the same council |
| | `!law=church_policy:endow` | C0-23C |
| | `always` | C0-23P |
| `c0_br_obstruction` (Tomas's faction, `FactionSystem`) | `host_out=main\|reserve` | C0-24W, in the same council |
| | `always` | C0-24 |
| `c0_br_conspiracy` (Tomas's faction, `FactionSystem`; asked again each month until a scene opens) | `seat_filled=spymaster` **and** `flag=war_chest_kept` **and not** `at_court=char_lady_corina` | C0-32CG, in the same council |
| | `seat_filled=spymaster` **and** `flag=war_chest_kept` | C0-32C, in the same council |
| | `flag=queen_secret` | C0-32Q, in the same council |
| | `seat_filled=spymaster` **and** `action_since=SPY_MISSION:6` **and not** `at_court=char_lady_corina` | C0-32G, in the same council |
| | `seat_filled=spymaster` **and** `action_since=SPY_MISSION:6` | C0-32, in the same council |
| | `always` | nothing |
| `c0_br_cousins` (Tomas's faction, asked again each month until a scene opens) | **neither** `flag=aymer_resentful` **nor** `faction>=half_brother:conspiracy` | nothing |
| | `flag=nora_told` | C0-33, in the same council |
| | `flag=malvern_shamed` | C0-33S, in the same council |
| | `flag=malvern_secret_buried` **and** `opinion>=char_princess:0` | C0-33D, in the same council |
| | `flag=malvern_secret_buried` | C0-33N, in the same council |
| | `always` | nothing |
| `c0_br_brothers` (Tomas's faction, asked again each month until a scene opens) | `opinion>=char_duke_tomas:20` **and** `promises_kept=char_duke_tomas` **and** `flag=c0_attempt` **and not** `flag=knife_answered`, `flag=nora_defected` | C0-36K, in the same council |
| | `opinion>=char_duke_tomas:20` **and** `promises_kept=char_duke_tomas` **and not** `flag=nora_defected` | C0-36, in the same council |
| | `always` | nothing |
| `c0_br_alone` (Tomas's faction, asked again each month until a scene opens) | `faction_spent=half_brother` **and** `flag=struck_first` **and** `at_court=char_lord_edgar` **and not** `flag=struck_ashvale_only`, `at_court=char_lady_corina`, `flag=nora_defected` | C0-37SE, in the same council |
| | `faction_spent=half_brother` **and** `flag=struck_first` **and** `at_court=char_lady_corina` **and not** `flag=struck_harrow_only`, `at_court=char_lord_edgar`, `holds=chancellor:char_lady_corina`, `flag=nora_defected` | C0-37SC, in the same council |
| | `faction_spent=half_brother` **and** `flag=struck_first\|petition_granted\|petition_split\|petition_refused` **and not** `at_court=char_lady_corina`, `flag=nora_defected` | C0-37G, in the same council |
| | `faction_spent=half_brother` **and** `flag=struck_first\|petition_granted\|petition_split\|petition_refused` **and not** `at_court=char_lord_edgar`, `flag=nora_defected` | C0-37G, in the same council |
| | `faction_spent=half_brother` **and** `flag=struck_first` **and not** `flag=struck_ashvale_only\|struck_harrow_only`, `holds=chancellor:char_lady_corina`, `flag=nora_defected` | C0-37S, in the same council |
| | `faction_spent=half_brother` **and** `flag=struck_first\|petition_granted\|petition_split\|petition_refused` **and not** `flag=nora_defected` | C0-37, in the same council |
| | `always` | nothing |
| `c0_br_valley` (the hungry crowd's story, once, when it has ended) | `arc=hungry_crowd:fed` **and** `held=char_prophet_cassian` | C0-38FH, in the same council |
| | `arc=hungry_crowd:fed` | C0-38F |
| | `arc=hungry_crowd:co_opted` **and** `flag=church_bread` | C0-38B |
| | `arc=hungry_crowd:co_opted` **and** `flag=prophet_debated` | C0-38D |
| | `arc=hungry_crowd:co_opted` | C0-38G |
| | `arc=hungry_crowd:suppressed` **and** `held=char_prophet_cassian` | C0-38SH |
| | `arc=hungry_crowd:suppressed` **and** `flag=gap_shut` | C0-38S |
| | `always` | C0-38W |
| `c0_br_gap2` (C0-22) | `flag=brotherhood_underground` | C0-25U, in three months |
| | `flag=c0_charter` | C0-25G |
| | `flag=c0_charter_tithe` | C0-25G |
| | `flag=c0_martyr` | C0-25M |
| | `held=char_prophet_cassian` | C0-25L |
| | `always` | C0-25 |
| `c0_br_sermons` (C0-25 and its variants) | `unrest>30` **or** `peasant_contentment<35`, **and** `held=char_prophet_cassian` (two rules) | C0-26H, the next month |
| | `unrest>30` **or** `peasant_contentment<35` (two rules) | C0-26, the next month |
| | `always` | nothing |
| `c0_br_counting` (C0-25 and its variants) | `flag=coup_pending` | C0-27W, in two months |
| | `treasury<4000` | C0-27, in two months |
| | `always` | nothing |
| `c0_27w`, read as C0-27W opens | `faction_left=half_brother:char_queen` **and** `treasury<4000`: she was found, and bought away, and the crown is short | C0-27, in its place |
| | `faction_left=half_brother:char_queen` | nothing |
| | `faction_seen=half_brother:char_queen`: she was found | C0-27K, in its place |
| | `always` | C0-27W |
| `c0_br_funeral` (C0-30) | `flag=malvern_shamed` **and** `flag=c0_betrothal` | C0-31SN, the next month |
| | `flag=malvern_shamed` | C0-31S |
| | `flag=nora_told` **and** `flag=c0_betrothal` | C0-31TN |
| | `flag=nora_told` | C0-31T |
| | `flag=c0_betrothal` | C0-31N |
| | `always` | C0-31 |
| `c0_br_lament` (C0-31 and its variants) | `flag=gap_shut` **or** `flag=sermons_stopped` (two rules) | C0-31C, in the same council |
| | `flag=gap_fed` | C0-31F, in the same council |
| | `always` | C0-31G, in the same council |
| `c0_br_close` (the chapter's close, once, when all three stories have ended) | `flag=c0_end_just` | C0-40J, in the same council |
| | `flag=c0_end_compromise` | C0-40C |
| | `flag=c0_end_iron` | C0-40I |
| | `always` | C0-40W |
| `c0_br_close_tomas` (C0-40's first page) | `arc=half_brother:reconciled` | C0-40TR, in the same council |
| | `arc=half_brother:crushed` | C0-40TC |
| | `arc=half_brother:conceded` | C0-40TG |
| | `arc=half_brother:marginalized` **and** `flag=arc1_marginalized` | C0-40TH |
| | `arc=half_brother:marginalized` | C0-40TD |
| | `always` | C0-40TU |
| `c0_br_close_valley` (its second) | `arc=hungry_crowd:fed` | C0-40VF, in the same council |
| | `arc=hungry_crowd:co_opted` | C0-40VG |
| | `always` | C0-40VS |
| `c0_br_close_west` (its third) | `arc=spears:border_lost` **and** `town_held` of any host | C0-40WL, in the same council |
| | `arc=spears:border_lost` | C0-40WR |
| | `arc=spears:border_burned` | C0-40WB |
| | `arc=spears:spears_turned` | C0-40WT |
| | `always` | C0-40WN |
| `c0_br_close_north` (its fourth) | `flag=north_acknowledged` | C0-40NP, in the same council |
| | `flag=emperor_answered` | C0-40NE |
| | `always` | C0-40NS |
| `c0_br_graveside` (the lament) | `seat_filled=spymaster` | C0-31Q, the next month |
| | `always` | nothing |
| `c0_br_letter` (the lament) | `flag=war_silver_found` | C0-39S, eight months on |
| | `flag=c0_smuggling_cut` | C0-39C |
| | `always` | C0-39 |

C0-30 needs no branch: every answer to C0-25 and its variants schedules it six months on, whether or not a sermon comes in between.

The *iron bond* is the bond of a king who burned the mills: the purse and the stores at the same lines, unrest below 35, and contentment not read at all. The other two figures are read only as whether the valley is quiet.

C0-10 costs a month, so the reckoning waits one month after a late harvest and two after a harvest on time: every road reads the bond in month 11.

Repression is checked before the ledger on purpose: burning the mills cannot be redeemed by producing the truth afterwards.

**No fork is a hidden die.** The design rule the random pool follows — gate the *option*, never roll where the player cannot see (`game_story/RANDOM_EVENTS.md`) — holds here. The knife in the side chamber is not bad luck: a veteran captain offers, in the open, to empty the room first, and C0-04A is what happens to a king who did not take him up on it (or has no veteran at his door). And the Spymaster's fork is the first hour of the reign coming back: Quill is `paranoid` and `lowborn`, and a king who let every office speak before he did has earned a straight report, where a king who called for the books and the oaths has taught him to keep his own counsel.

## Paths

Walked exhaustively by `tests/kernel/test_chapter_zero.gd`, four times over — with the year's four figures kept and lost, and with the foray's silver seen and not — and both ways where the crowd's line is read: **3,824,804,759,040 distinct paths**, every one of the 22 beats of Act I, its eight variants and the 33 entries after them reached, every ending reached, no path on which a scene states what that path denies (`docs/design/PROLOGUE_ACTS.md` §3.6), no beat that leads nowhere and no beat that can have every choice gated off.

## What the chapter leaves behind

Every flag the chapter sets, and who may read it (the war beats' own are below the table). The ones the chain reads itself are marked; the rest are the record of what the player did, for Acts II and III, for the random pool (`trigger: flag=...`) and for the endings' own prose.

| flag | set by | meaning |
|---|---|---|
| `c0_council_heard` | C0-01 ① | **read by `c0_br_spy`** — the king let every office speak before he did |
| `c0_path_suppress` | C0-02 ① | **read by `c0_br_ending`** — the mills were burned |
| `c0_path_investigate` / `c0_path_summon` | C0-02 ②③④ | which road was taken |
| `c0_hall_searched` | C0-02 ④ | **read by `c0_br_guard`** — the captain emptied the room first |
| `c0_ledger_held` | C0-03S ②, C0-03L, C0-03A ②, C0-04S, C0-04A | **read by three choices' `requires`** — the king has the book |
| `c0_ledger_burned` / `c0_ledger_quill` | C0-03S ①, C0-03A ① | the two roads that never open it |
| `c0_ledger_public` / `c0_ledger_secret` / `c0_ysolde_told` | C0-05 | **the first is read by `c0_br_offer` and `c0_br_reckoning`, the last by C0-09 ①** — what was done with the truth in summer |
| `held=char_prophet_cassian` (`hold`, `free`) | C0-04S ②, C0-26 ①; let go by C0-08S ①, C0-25L ②, C0-25M ②, C0-26H ③, C0-38FH ①, C0-38SH ① | **read by `c0_br_charter`, `c0_br_ending`, `c0_br_spared`, `c0_br_gap2`, `c0_br_sermons`, `c0_br_valley` and `chapter_arcs.csv`** — the preacher is in the cells |
| `c0_attempt` | C0-04S, C0-04A | someone paid for a knife: set on both summons paths, and on no other (`docs/design/PROLOGUE_ACTS.md` §3.7) |
| `c0_knife_hunt` | C0-04A ① | **read by `c0_br_knife`** — the king paid Quill to find who paid for it, and has his answer in C0-20K or C0-20KC |
| `c0_warden_tomas` | C0-06 ①, C0-06P ① | **read by `c0_br_tax` and `c0_br_reckoning`** — the granary keys stayed in his hand |
| `c0_warden_crown` / `c0_warden_split` | C0-06 ②③, C0-06P ②③ | **the first is read by `c0_br_ending`** — who holds them instead |
| `c0_seed_lent` | C0-07 ① | **read by `c0_br_harvest` and `c0_br_tax`** — the valley was fed through the gap |
| `c0_charter` / `c0_charter_tithe` | C0-08, C0-08S | **read by `c0_br_ending`, `c0_br_spared` and `c0_br_gap2`** — the Louthton weavers hold a crown charter |
| `c0_martyr` | C0-08S ③ | **read by `c0_br_gap2`** — a preacher was tried for preaching, whether or not he is still held |
| `c0_betrothal` / `c0_betrothal_refused` | C0-09 ①② | **the first is read by `c0_br_newyear` and `c0_br_funeral`** — what was done with the king's cousin |
| `c0_ysolde_betrayed` | C0-09 ①, where `c0_ysolde_told` is set | she told the king about her dowry, and he sent her north for a coffer |
| `c0_smuggling_cut` | C0-09 ③ | the northern grain road is closed |
| `c0_harvest_counted` | C0-11H, C0-11T, C0-11HK, C0-11TK, every choice | **read by `data/council/concerns.csv`** — the Steward no longer says the harvest is still to come |
| `c0_ledger_shown` | C0-10 ③, C0-12 ①, C0-12P ① | **read by `c0_br_reckoning` and `c0_br_ending`** — the book was read out |
| `c0_ledger_sold` | C0-12 ② | it was sold back for silence |
| `c0_end_just` / `c0_end_compromise` / `c0_end_iron` / `c0_end_winter` | the endings | **the first three are read by `c0_br_newyear`** — which one was reached |
| `aymer_resentful` | C0-13, C0-13K | the Warden's son saw his father broken in open council: **read by `c0_br_cousins`**, and by what Aymer asks for in C0-33 |
| `tomas_retired` | C0-14, C0-14P, C0-14L, C0-14LH | he went quietly, with his lands and his health |
| `brotherhood_underground` | C0-15 | **read by `c0_br_gap2`** — the Sheaf went under the floorboards |
| `coup_pending` | C0-16 | three riders, three colours, one lit window |
| `knife_traced` | C0-20K, C0-20KC | the king holds the proof that the Chancellor paid for the knife |
| `held=char_chancellor` (`hold`) | C0-20K ①, C0-20KC | Aldwin Reeve is in the crown's cells |
| `nora_west` / `nora_heir` / `nora_ranks` | C0-22 ①②③ | what the king gave his daughter: the west when they come, the place beside his, or the command she had |
| `wax_paid` / `wax_stopped` / `wax_asked` | C0-22W ①②③ | what the king did about a payment of wax that nobody could explain. For a later chapter: no scene of the prologue reads it |
| `seal_asked` / `seal_offered` / `seal_left` | C0-22E ①②③ | what he did about the seal that is missing from the deed of resignation. For a later chapter: no scene of the prologue reads it |
| `petition_granted` / `petition_split` / `petition_refused` | C0-23 ①②③ | how the king answered the lords' demand. `petition_granted` takes from the faction's power (`faction_leverage.csv`) |
| `obstruction_bought` / `crown_officers` / `obstruction_named` | C0-24 ①②③ | what the king did about it. The first takes from the faction's power; while the second holds, its houses hold back no dues and lay no decree aside (`factions.csv`, `enforced_by`) |
| `weighhouse_salt` / `guild_money` / `queen_asked` | C0-27 ①②③ | who paid for the army of the second wave |
| `queen_husband` / `queen_house` / `queen_secret` | C0-27W and C0-27K ①②③ | what the Queen chose, or was asked to: her husband, her house, or both in secret. **The last is read by `c0_br_conspiracy`** |
| `held=char_duke_tomas` (`hold`) / `arc1_crushed` | C0-32 ① | Tomas is in the crown's cells, and his faction is over: the first arc is settled |
| `conspiracy_named` | C0-32 ② | the king asked him for the pen |
| `struck_first` | C0-32 ③ | **read by `c0_br_alone`** — the crown's men sat down in Ashvale's and Harrow's halls |
| `struck_ashvale_only` / `struck_harrow_only` | C0-32 ③, where one of the two is gone | **read by `c0_br_alone`** — the men sat in that one hall |
| `tomas_regent` | C0-32 ④ | Tomas has half of the crown |
| `ledger_answered` | C0-32 ①, C0-32C ① | the ledger from Quill's strongbox was read out |
| `knife_answered` | C0-32 ②, C0-36K | **read by `c0_br_brothers`** — Tomas has said what he knew of the knife |
| `arc1_reconciled` | C0-36 ①②, C0-36K ①② | the king and his brother made their peace: the first arc is settled |
| `offer_exposed` | C0-33, C0-33S, C0-33D | the king knows what Tomas offered his daughter: the faction is weaker (`faction_leverage.csv`) |
| `nora_defected` | C0-33N | **read by `c0_br_brothers` and `c0_br_alone`**, which do not open once she has gone over: Tomas has no need of peace, and he is not alone |
| `aymer_home` / `held=char_aymer` (`hold`) / `aymer_kings` | C0-33 ①②③ and its variants | what became of Aymer: with his father, the king's hostage (the faction is weaker, `faction_leverage.csv`), or at the king's side |
| `brother_refused` | C0-36 ③, C0-36K ③ | the king sent him back down the stairs |
| `arc1_marginalized` | C0-37 and its variants | Tomas has no party left: the first arc is settled |
| `tomas_sent_home` / `tomas_kept_near` / `tomas_put_to_work` | C0-37 and its variants ①②③ | what became of him |
| `gap_fed` / `gap_shared` / `gap_shut` | C0-25 and its variants ①②③ | what the king made of the second gap: the crown fed them, let them feed themselves with its help, or stopped it (C0-25M's two last answers are one, by the law). **The first and the last are read by `c0_br_lament`, the last by `c0_br_valley`**, and the last two by `chapter_arcs.csv` |
| `sermons_stopped` | C0-26 ①, C0-26H ① | **read by `c0_br_lament` and `chapter_arcs.csv`** — the sermons were ended by arrests |
| `church_bread` | C0-26 ②, C0-26H ② | **read by `c0_br_valley` and `chapter_arcs.csv`** — the Church was endowed, and gives bread in the market towns |
| `prophet_debated` / `prophet_grievance` | C0-26 ③④, C0-26H ③④ (and EV-10, in an older save) | **read by `chapter_arcs.csv`, the first by `c0_br_valley`** — the king answered the sermon himself, or nobody answered it |
| `nora_told` / `malvern_secret_buried` / `malvern_shamed` | C0-30 ①②③ | **the first and the last are read by `c0_br_funeral`** — who learned how Elene O-kala died: Nora from her father, nobody, or the whole court. C0-33 reads the second |
| `north_acknowledged` / `emperor_answered` / `letter_unanswered` | C0-39 ①②③ | how the king answered the north: its queen as Protector, the Emperor himself, or nobody. **Read by `c0_br_close_north`** |
| `chapter_closed` | C0-40NP, C0-40NE, C0-40NS | **read by `chapter_cards.csv`** — the roll has been read to its end: the chapter is over, and the reign plays on |

The war beats (`war_events.md`) set these:

| flag | set by | meaning |
|---|---|---|
| `foray_silver_seen` | W-02T | **read by the branches to C0-21**: the king saw the new silver in the raiders' saddlebag |
| `spears_rode` / `spears_home` / `spears_parley` | W-03 (C0-28) | what the king did when the invasion came: rode to the army, stayed with the council, or asked {raider_realm} its price |
| `border_lost` / `border_burned` / `spears_turned` / `spears_never_came` | W-04 (C0-29) | how the invasion ended, one of the four (`docs/design/PROLOGUE_ACTS.md` §4.1) |
| `war_silver_found` | W-05 | **read by `c0_br_letter`**: the raiders' war chest was taken, sealed with the north's sickle |
| `war_chest_kept` | W-05 ① | it is locked up whole, seal and all: **read by `c0_br_conspiracy`** as the evidence |
