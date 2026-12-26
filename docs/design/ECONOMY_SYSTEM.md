# Economy System: the feudal contract

**Status: stages 1 to 3 of §11 are built** (§4 to §7, steps 1 to 5 of §8, and §9's house and realm pages, letters and orders). What the game does today is `MANOR_SYSTEM.md` (manors, the purses) and `GAME_RULES.md`. When a stage lands, its PR updates those documents. Numbers marked *(tune)* are starting values for `data/`, not rules.

## 1. Intent

Money is power. A king short of money must bargain with the houses that have it, and a king who bargains badly loses soldiers, land and friends. The economy has to read as medieval: rule by personal obligation, not by a ministry of finance.

**Goals**

1. The realm's money and each house's money are separate accounts.
2. One coin is felt in four places: the army, the treaty table, the council and the map.
3. Running out of money hurts in visible steps, each warned of in advance.
4. The player handles exceptions, not bookkeeping.

**Non-goals**: houses that build, trade land or fight each other by themselves; death duties (characters do not die of age yet); the inner accounts of foreign realms; prices that move day by day; the faction system itself (PRD Steps 5 and 7).

**It has failed if** the player must approve routine payments every month; if a house refuses and the player cannot see why; if ignoring the houses is the best way to play; or if bankruptcy ends the campaign by itself.

## 2. What is there today

Measured on the beria pack, seed 44, at the opening:

| Fact | Figure |
|---|---|
| Tax of the realm a month | 8,347 gold |
| ...reaching the crown as the houses' dues | 1,587 |
| ...reaching the player's own purse | 364 |
| ...staying with the sixteen other houses | 6,396 |
| Trade tolls / ministers' salaries | +240 / −32 |
| Army wages | −337 for 28,130 men |
| Houses holding land in the realm, the player's included | 17 |
| Men raised from the other houses' land | 23,027 (82%), from nine houses |
| Regiments raised from a single province | 54 of 55 |

Three more facts shape the design. No rule makes an empty treasury hurt the army. A foreign realm's stance is a fixed row of the map pack. Four of the nine other houses with soldiers have no voice at court at all, so opinion alone cannot carry a house's memory.

## 3. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| 1 | **Money only**: houses pay, save and lend; the army stays the king's | Quickest. War and money touch only through wages |
| 2 | **The feudal contract**: each house owes money *and* men | Changes wages and command, needs rebalancing. **Chosen**: the most medieval, and one coin moves army, diplomacy and council together |
| 3 | **Self-willed houses**: 2, plus houses that buy, build, arm and feud | The most alive, the most work, the hardest to read. Can be added on top of 2 later |

Decided with it: every house **of the player's realm** has a purse; a house's men obey the king **only after he summons them**.

## 4. A house

### 4.1 The purse

- A manor's tax goes to the house that **holds the manor**. The player's own house is one of the houses; its purse is the existing `lord_gold`. At the opening every province is held whole by one house.
- **The king's own house** holds manors like any other, but owes no dues and pays no household and no soldiers: the court's table and the king's men are the crown's to pay, as today. The lines below are the other houses'.
- A house's purse opens with what its towns hold, by the same rule that seeds `lord_gold`.
- The hoard rate is 120‰ *(tune)*. Over 36 months with no order given (beria, seed 44) the fullest purse then holds 11.7 months of its tax. At 80‰ the same house passes twelve in month 14, because what the crown buys of it for the army comes on top of its tax.
- Land is paid for out of a purse. The gold the king pays a house of the realm for a manor enters its purse; a house buying a manor back pays from its purse and cannot buy what it cannot pay.
- A raid on a house's manor costs the crown its fifth and the house the rest, as far as its purse goes.
- Goods: the crown's fifth in kind stays as it is. A house's own goods feed its household and its town stock (`TownStores`, unchanged). They are not turned into gold, except what the crown buys of them for its army: that gold goes to the house that controls the town's province.

Each month, in this order:

```
+ tax of the manors it holds
− dues paid to the crown            (§4.3)
− its soldiers' pay                 (§5.5; settled after the household)
− its household: 500‰ of what is left of the month, and 120‰ of the
  purse above six months' income    (tune; the second part stops hoards
                                     growing without end)
= change of the purse; never below zero
```

A house pays its men after its household. Pay is counted by the day and known only at the month's end, while the month's split of the purse (`RealmEconomy.purses`) is what the house page and `TownStores` read. So the dues and the household settle as above, and the pay is then taken from the purse, never below 0. A house whose purse cannot pay its men owes nothing: the purse stops at 0.

A house that has lost its last province of the realm keeps its purse. No tax fills it and it owes no dues, but what is paid to the house goes in and what it pays comes out, its men's pay included, until the purse is empty.

Rounding: each payment is a whole number, rounded once, and the remainder stays with the payer, so no gold appears or vanishes. Manor income is still rounded only at the manor (invariant 11).

### 4.2 Regard

`regard = clamp(opinion + memory, −100, 100)`

- **Opinion** is the house's voice at court, as the manor price reads it today (`MapManors.house_opinion`), 0 without one.
- **Memory** is new and belongs to the house: what the crown did to it under the contract. Every change has a reason and a date, and the total, one number, fades 1 point a month toward 0 *(tune)*. The log keeps the changes for the page; its entries do not fade one by one.

| What the king does | Memory *(tune)* |
|---|---|
| Presses for unpaid dues | −10 |
| Forgives unpaid dues | +8 for each month of its dues, in proportion, at most +16 *(tune)* |
| Keeps its men past the free days | −3 a month |
| Leaves its men unpaid | −8 a month |
| Sends its men home before the free days end | +5, once a summons, for men that had come |
| Repays its loan on time / defaults on it | +10 / −25 |
| Asks an aid outside custom (§6.2) | −15, every house; twice the last when that was within three years |
| Leaves an enemy in its province for a month with no king's regiment there | −5 |

Only a regiment of the king's with living men, and not captured, defends a province; a town's own militia does not. A province of the realm whose manors the enemy has taken still counts, for the house it belongs to by name.

### 4.3 Dues

A house owes the crown 200‰ of its tax, today's `crown_share_permille`. At regard 0 or better it pays in full. Below 0 it withholds 6‰ of the dues for each point, at most 600‰ *(tune)*. A house that stands openly in a faction at obstruction withholds at least 500‰, whatever its regard (`COUNCIL_SYSTEM.md`, "Factions"). What it withholds is recorded as **unpaid dues**, with its reason, and the king may:

- **press**: the house pays what it can of them at once; memory falls;
- **forgive**: they are struck out; memory rises with what was owed, so a small debt buys little goodwill;
- **do nothing**: they stand. This is the default and asks nothing of the player.

## 5. Men

### 5.1 Whose regiment it is

A regiment belongs to the house that **controls the province it was raised from** (`MapManors.controller_of`). So soldiers follow land: a king who comes to control a province has its regiments. The house is stored on the regiment and moves at the month's end, both ways: from the crown to a house, from a house to the crown, and from one house of the realm to another; never to a foreign holder. Its free days left this year go with it through every hand: a province that passes to the crown and back within a year gives its regiment no new ones. Its service goes with it to another house and ends when it becomes the crown's: the king's own men serve nobody, he pays them from the first day, and their days spend no free day. A crown's regiment passing to a house while in the field (marching, engaged, or standing outside its new house's provinces) serves that house from that day with the free days it has left, as an old save's regiments in the field do on load: the king does not lose a column at the front.

- Militia, fleets, the royal household and the royal train are always the king's, wherever they were raised. So is every regiment the crown recruited.
- A regiment the crown recruits and pays for (`ARMY_RECRUIT`) is the king's. The crown may recruit in its own provinces, and in another house's only at regard 0 or better.
- Because soldiers follow land, a house does not sell the manor that would cost it control of its province, unless its regard is 50 or more or its unpaid dues pass a year's dues. Without this, a three-manor province with 1,655 men could be bought for two manors.
- An enemy who takes a town takes its manors, and their tax leaves the realm with them; the regiments keep the house they had.

### 5.2 At home

A house's regiments that are not summoned stand in its own provinces and hold its towns' seats. The king sees them and can give them **no order**, a cancel or a clear included; the refusal says whose they are and offers the summons. He may ride with any regiment of his realm, summoned or not: the king follows it, it takes no order.

They eat their house's own stock first, at no cost to the crown, but only in a town of the house's provinces. When that town has none, or the regiment stands in another house's town or the crown's, they draw as every regiment does. Summoned, they are fed like the king's own.

They defend their land without being asked: a garrison holds its home town, a regiment fights whoever attacks it, and when enemies the realm can see are in its house's provinces and the odds are good enough, its free regiments standing inside those provinces march together on the nearest of them. What the enemy is doing there makes no difference: they march on a host besieging a town as on one raiding. The odds weigh those regiments against every seen enemy in the house's provinces. "Good enough" reads the same strength comparison the enemy's thinking uses (`BattleRounds.side_power` and `odds_permille`, as `EnemyAnswer.engages` does) against `house_engage_odds_permille`, 600‰. A house lets an enemy turning for home go: levies defend their land, they do not pursue.

Summoned men go on defending it in the same way until the king's first order reaches them. An order on their place (a march, an attack, a halt, a town's seat), on how they fight, or an area task ends it for that regiment, and for no other; from then on it stands where he leaves it and waits for his couriers. An order on its food does not. Summoned again another year, they start so again.

A house's regiment standing outside its house's provinces, its march home cut short, is the house's where it stands. It does not count toward the house's odds and does not march on an enemy from there: it marches home by itself and defends the house's land only from inside it.

An enemy it meets on that march fights it, a garrison abroad too, and after the battle it goes on home. When an enemy stops it without a fight (under a truce, or just parted from a battle with it), it is cut off. The king gets a letter the same day: which regiment, whose, where it stands and who is in its road. From then on it goes round the enemies in its road instead of halting before them, though they can still attack it. Only an enemy standing at its home town keeps it out: it goes to the nearest town the realm holds and waits there, or where it stands when there is none, and sets out again when he is gone. One letter is written for each regiment and march home. The king may summon it again meanwhile; it goes on home until an order of his reaches it. One that falls back from a battle into another town does not stay as its garrison either: it goes on home.

### 5.3 The summons

The king names the regiments he wants; by default all of the house's except those on a town's seat. A summons asks only for regiments not already serving, on their way or going home; one that would ask for no one is refused before it rides, and its button is grey. It rides by an ordinary courier, one summons per house at a time. The house answers the day it arrives, by a formula with no dice, and its letter is filed that day: the reply needs no ride back.

```
score = regard
      + 20 if an enemy is on the realm's land, + 20 more if on the house's
      − 20 if the crown owes its men pay
      − 40 if it stands openly in a faction at obstruction (`COUNCIL_SYSTEM.md`)
```

| Score *(tune)* | Answer |
|---|---|
| 20 and over | all of them, now |
| 0 to 19 | all of them, 15 days late |
| −25 to −1 | half of them (whole regiments, in `ArmySystem.ordered` order, rounded up), and money for the rest |
| −60 to −26 | money for all of them |
| under −60 | refusal |

A house also sends only as many regiments as its purse can keep for the free days, and at least one if its answer is men: the half takes whole regiments in `ArmySystem.ordered` order, the first half rounded up, then trims from the end while the purse cannot keep them for the free days. The letter of reply states the answer, every part of the score, and what would have moved it to the next line.

The king may answer a short reply once: accept it, or offer something, and the house answers again by the same score. Gold or a manor raises memory by 1 for each hundredth of the house's yearly tax it is worth, at most 20 for gold and 30 for a manor; striking out unpaid dues gives the 8 of §4.2 *(tune)*. A counter-offer is answered at once, with no ride back. The new answer is shown before he pays. After that the answer stands: the same house is not summoned again for 90 days unless an enemy enters the realm.

The 90 days count from the day of the answer. A regiment summoned again keeps the free days it has left this year.

The counter-offer covers only the men not yet sent. An "all, 15 days late" answer may be countered too; men sent but not yet come arrive no later than the new answer's day. A manor counts at its base value. The offers' amounts are fixed when the letter is filed; its buttons are checked against the realm as it stands when the letter is read.

**Shield money**: only on a half or a money answer, for each man not sent the house pays 1.5 times his field pay for that regiment's own free days left *(tune)*, as far as its purse goes once it has kept the men it sends for their free days. When a counter-offer changes the answer, the shield money settles both ways: the house pays the more it now owes, or the treasury refunds what it no longer owes, as far as the treasury holds.

### 5.4 Service

- From the day a regiment comes it takes the king's orders like his own, from where it stands. Until the first of them reaches it, it defends its house's land by itself (§5.2).
- **Forty days a year are free**: its house pays it. The count is each regiment's own and runs from the day it comes to the day it is sent home; a late arrival and the march home do not count. After that the crown pays. Each spring gives forty new days only to a regiment that is at home; one still serving gets them when it has been home.
- The king may send regiments home at any time. They march home by themselves and then are the house's again. The +5 of §4.2 comes once a summons, the first time he sends home a regiment that had come with free days left; men sent home before they come give nothing. A regiment whose march home is cut short is the house's where it stands (§5.2).
- A regiment in a battle or a besieged town never leaves until that is over.

### 5.5 Pay

One rate for every man, whoever pays him:

| | A month per 1,000 common soldiers *(tune)* |
|---|---|
| At home, in his own house's provinces, not summoned | 25 gold |
| In the field, or summoned | 125 gold |

Nobles keep today's ratio, five times a common soldier. The king's own men cost the home rate in the crown's own provinces and the field rate elsewhere. Days are counted, so half a month is half the pay. Each regiment counts its days at home and in the field, and who paid them. The month's pay is its men at the month's end times the rate times those days over 30, floored once per payer. The target: keeping the **whole host** in the field past the free days costs about 3,500 gold a month against 1,850 of income, and empties a chest of 6,000 in three to four months. How long a war lasts then matters as much as whether it is won.

### 5.6 Soldiers for hire

A crown with gold and no time can buy men (`MERCENARY_HIRE`, in the recruitment window). The companies are the rows of `data/army/companies.csv`, one of foot and one of horse.

| | |
|---|---|
| Price | paid down at once *(tune)*: about what raising as many men of that arm costs. What the king buys is time, trained men, and nobody taken from his land |
| Coming | to the capital, within ten days; while the capital is besieged or lost they wait outside the realm and cost nothing |
| Men | from the provinces of another realm, with their own arms and food. No people, arms or house of the realm are asked, and their dead are counted where they came from |
| Pay | three times a common soldier's field pay *(tune)*, wherever they stand: they have no home, so no home rate |
| Whose | the crown's own men, paid with them and before the houses' (§8). No house and no rebel can call on them |
| How many | one company at a time |

Their service ends in one of three ways:

- **Sent away** (`MERCENARY_DISMISS`, on the regiment's card) on any day they are not in a battle or a besieged town. What they are owed, and their pay for the days of the month so far, is paid first. They may be hired again.
- **Unpaid.** At the first month's end that leaves pay owing their captain writes, and names the month. If any is still owed when it ends (`company_unpaid_leave_months`), they go, and do not come again in this reign.
- **Lost**: wiped out, or taken whole.

A company takes no recruits. Its own captain leads it: he has no name and no place at court, so it marches and fights without a noble of the realm, and its side has a commander of the battle only when another unit there brings one.

## 6. Credit and custom

### 6.1 Loans

- **Lenders**: a house, from what it holds above two months' income (`house_lend_months`, apart from the six its household keeps before it spends faster); the guilds, from a stock of their own in data; a foreign realm, from its treasury. With no order given (beria, seed 44) seven houses can lend in month 1, fifteen by month 6, the richest about 2,000 gold by then and 4,800 by month 12.
- **Terms**: twelve months, repaid at once at the end or earlier. The lender's "gift" is 100‰ at regard 100 rising to 300‰ at regard −25 *(tune)*; below −25 he does not lend. The guilds' regard is the guildmaster's opinion, a realm's is its standing (§7).
- **Security**: worth at least the sum: a house takes one crown-held manor outside a town or the revenue of one town in a crown-controlled province; the guilds and a foreign realm take a town's revenue only. A town's revenue is its whole month of tax, the tariff included, and it is worth 36 months of that *(tune)*; in orders and saves its security kind is still the code `tariff`. One security backs one loan at a time, and a manor pledged to a loan is neither sold nor offered to a house in a counter-offer.
- **Default**: at the term the treasury pays what it holds; on the rest the manor becomes the lender's and the rest is struck out, or the town's month of revenue is paid to him each month until the debt is cleared. A security the crown no longer holds passes or pays nothing. A house that lent stays the lender when it no longer holds a province of the realm: it is repaid, takes the manor and remembers, though it lends nothing new. Only a house takes a manor, so a loan never moves a border. Legitimacy falls.
- **Called in** (EV-18, `game_story/RANDOM_EVENTS.md`): a lender may ask for his money before the term. It is the loan the crown owes most on, of those not in default. The king pays it that day, as at its term; or takes new terms, twelve months from that day with the lender's gift at his regard then added once more to all that is owed, on the same security, and only from one who would still lend; or refuses, which is a default with nothing paid.
- **The church**: while the crown owes more than three months' income (the houses' dues less the ministers' salaries: loans are settled before the month's tolls come in), the chaplain's opinion falls each month; in a month whose income is nil or less, any debt at all draws it.

### 6.2 Aids

By custom the king may ask every house for a special payment, a tenth of a year's tax each, on three occasions: to ransom the king, to knight his heir, to marry his eldest daughter. Each is once a reign and costs no memory. The knighting is available from the start of Act II; the other two open only when the game has a captured king and a royal marriage. An aid asked for any other reason brings the same money and costs memory with every house: 15 points (`aid_memory_outside`), and twice as much each time when the last was within three years (`aid_repeat_months`): 15, 30, 60, at most 100. The crown may ask for one a year (`aid_rest_months`), and the button says what it costs now.

## 7. Abroad

Each foreign realm has a **standing** toward the crown, −100 to 100, seeded from its stance in the pack. The stance the screens show is the band the standing lies in, with a margin so it does not flicker: Enemy under −60, Rival to −40, Suspicion to −10, Neutral to 30, Friendly above *(tune)*; a stance seeds the middle of its band. Ally, Vassal and Suzerain are treaties, not bands, and do not move.

| What moves it *(tune)* | |
|---|---|
| An open trade route | +1 a month, up to 25 |
| A closed one | −10 |
| A gift of gold | + by size against its monthly income, less for each repeat in a year |
| Tribute, paid monthly for a set term | +3 a month; legitimacy −1 a month; militarist ministers disapprove |
| A loan repaid / defaulted on | +10 / −30 |
| Its host crosses the crown's border, or the crown besieges one of its towns | to −100 at once, whatever it was; nothing raises it until the host is gone or the siege is over and six months have passed |

| What it does | |
|---|---|
| Trade tolls | scaled by stance; none from an Enemy |
| Loans | whether it lends, and for what gift |
| War | tribute weakens the prologue's second wave and never stops it: paid to the raider realm for at least the three months before the crossing *(tune)*, it keeps the **reserve** host at home; the main host always comes (`PROLOGUE_ACTS.md` §4.1). Where the closed river road already keeps the reserve away, tribute buys nothing more against this wave, and the order says so before he pays; it says so too when fewer months are left before the crossing than the row still needs, and promises nothing once the reserve's day has passed. The foray comes regardless |
| Plots | a Rival or Enemy realm with money to spare pays the house with the lowest regard each month: the purse grows, memory falls. A spymaster of enough skill finds it, and names payer and paid; otherwise only the growing purse shows. No realm opens so low, so plots follow from bad diplomacy or war |

Standing starts and ends no war. A war is a host on the march, as today; the stance follows it. What an Enemy stance already does on the map (hostile units, cut supply) it goes on doing.

A foreign treasury is one number. Each month it moves a tenth of the way toward six months of that realm's crown income, so loans and plots are paid from something that refills.

## 8. When the money runs out

At the month's end the crown pays in this order: loans due, ministers, its own men (a hired company among them, §5.6), the houses' men past their free days, tribute. A payment never takes the treasury below zero; what cannot be paid is **owed**, and written down.

| Step | What happens | The warning |
|---|---|---|
| 1 | The treasury will be empty within three months at this rate | the Steward says so in council, with the month |
| 2 | Pay is one month behind: morale falls in the unpaid regiments | letter from the marshal |
| 3 | Two months: they start to desert, by the existing desertion rule with unpaid wages as a fourth cause | the same letter names the day the houses go home |
| 4 | Three months: the houses' regiments leave | the house's letter |
| 5 | A loan falls due unpaid: the security is taken | the lender's letters, two months and one month before |
| 6 | The houses' purses and regiments are there for a faction to use | the faction system's own warnings |

- Step 1 weighs a month of the crown's pay at today's state (each regiment it pays today, for thirty days where it stands, arrears left out) against the month's income: the houses' dues that reach the treasury, less the ministers' salaries, and the month's trade tolls. When the difference empties the treasury within three months, the Steward warns.
- **The king's own gold.** He may give the treasury any sum out of his own purse, at any time (`TREASURY_GIFT`). It is a gift and no loan: no order takes it back, and what it costs him is the land it could have bought. The realm's page offers a step (`own_gold_gift_step`) and all he has. With her warning the Steward proposes the sum that keeps the pay for those three months, as far as his purse goes.
- Steps 2 to 4 count a regiment's months in a row unpaid. From the first, its morale drifts toward a mark 15 lower, and the marshal writes each month while any pay is owed. His letter also says what is spent for nothing (`IdleRegiments`): the regiments that stand in the realm at the field rate with no enemy within `pay_letter_foe_km` (60), what a month of them costs where they stand and at home, and the `pay_letter_regiments` (4) dearest by name. It offers the orders that send all of them home: one for the crown's own (`CROWN_SEND_HOME`), one for the men of each house. The orders are worked out as the letter is read.
- `CROWN_SEND_HOME` costs no gold and needs no courier, like a house's leave to go, so a king whose treasury is empty can still give it: a march would cost him gold he does not have. Its price is what the council thinks of it (militarism −10).
- A house's regiment in a battle or a besieged town goes home the first day it is free. A house leaves through the same send-home as the king's, with no +5. Its memory takes only the month's −8 of §4.2, once a month, not a second line for leaving. The arrears outlive the leaving: a house summoned again while its men are still three months owed takes them home again.

None of these ends the campaign. Being deposed stays the faction's business (PRD Step 7), which will read a house's purse, men and regard from here.

## 9. What the player sees and does

Dues, pay, household and free days settle by themselves. The council or a letter raises only: dues first withheld, an answer to a summons, free days about to end (the marshal writes once for the men who came together, on a summons or as a crown's column that passed into the house's service, when the fewest free days left of those he has not written of reach 7 *(tune)*), pay missed, a loan near its term, a plot found.

Clicking a house anywhere opens its page in the LEFT column, with each order as a button:

```
HOUSE HARROW                  Lord Edgar
Regard  −12   marshal's opinion +10
              men kept 2 months late  −6
              dues pressed, month 5  −16
Purse   2,140 gold      +570 a month
Owes you       90 gold  [Press] [Forgive]
You owe it    600 gold  due in month 14
Men     2,554 in 6 regiments, 2 serving
        free days left this year  12
        [Summon] [Send home] [Borrow]
```

A realm has a page of its own in the same column, opened from the stance on any card of its land. A foreign realm's page shows its standing and the band it shows, this month's toll on the crown's trade with it, its treasury as a word, what the crown owes it, the tribute set and what a tribute would buy, with [Send a gift] (one month of its income), [Pay tribute] (a fifth of that a month for three months *(tune)*, or [End the tribute] while one is set) and [Borrow]. The player's own realm's page is the crown's credit: what it owes in all, each open loan (lender, sum, term, security) with its [Repay], what the guilds can still lend with [Borrow], and [Ask an aid] for the knighting and for a cause outside custom; above these orders it names whom the king holds in his cells (`COUNCIL_SYSTEM.md`, "Arrest and exile"). A page's [Borrow] offers all the lender can lend, against the least valuable security worth it that the lender takes (a house the crown's least valuable manor outside a town before a town's revenue; the guilds and a realm a town's revenue only), else as much as the most valuable such security covers.

The men are its living land regiments; the free days are the fewest any of them has left. A regiment's own card says whose it is, leads to its house's page and offers the summons of that regiment alone. The page ends with the newest six entries of the house's log *(tune)*; pay and withheld dues come every month, so each takes one row, its newest. A letter can carry orders as buttons, each checked against the realm as it stands when the letter is read and greyed with the refusal when it would be refused; one refused when it is pressed says why under the buttons: the reply to a summons that falls short offers the counter-offer, one button an offer (the fewest whole gold worth the points to the next better answer, the crown's least valuable manor outside a town that is worth them, striking out the dues), each naming the answer it would bring; the border rumour offers the summons of the house that controls the march nearest the gathering host, the province of the realm's nearest town.

The numbers of a house obey the fog rules: exact for the player's own house, the dues and the men; its purse is a word (poor, sound, rich) unless the Steward or a spy has reported it. The Steward's letter on a house that starts to withhold states its purse exactly; a spy in its land brings an estimate. The page shows the newest report with its date and how far it is to be believed, and a word when there is none. What a press finds, an empty coffer or the gold it took, is known to the king even while the purse is only a word. The LEDGER draws house-to-crown money in its economy lens.

New orders: summon, send home, send the crown's men home, press, forgive, counter-offer, borrow, repay, ask an aid, send a gift, set tribute. Each is an action code with a cost in `order_costs.csv` and a signature in `action_signatures.csv`, usable by click or by typing. Advisers may suggest them, by the usual rule: legal and affordable only. No adviser suggests press, forgive or the orders of credit and abroad yet.

## 10. Fit with the architecture

- All of it is kernel code, deterministic, with no dice and no model calls. House purses, regard, loans and standing are engine-only: the model may not move them.
- It settles where the month settles today, and the summons uses today's couriers. No new phase of the day.
- State is sparse: per house `purse`, `unpaid`, `memory` with its log, and free days used; per summoned regiment its service; the list of loans; per realm its standing; what the crown owes. Everything in §4.1's tax split and §5.1 is derived. Old saves load: purses are seeded as at a new campaign, regiments already in the field count as summoned that day.
- A regiment's house is asked in one place, and every order to a regiment passes through it.
- `RealmEconomy.purses` stays the one split of the month, now by holding house. `TownStores` deposits must keep equal to it.
- All numbers and bands are rows in `data/`.
- Letters and reasons are message codes in both word tables.

Left to the builder: class and file names, table layout, the sorting of regiments in a half answer (it must be fixed and documented), the exact page layout.

## 11. Stages

Each is playable and mergeable by itself. Place in the build order: stages 1 and 2 before PRD Step 5 (factions), because a faction lives on its houses' money and men; stage 3 after it. PRD §6 holds that order.

1. **Purses and dues** (built): §4 and the house page. Outcome: the player sees who is rich, who withholds and why.
2. **Service and pay** (built): §5 and steps 1 to 4 of §8. Outcome: war has to be asked for and paid for.
3. **Credit and diplomacy** (built): §6, §7, step 5 of §8. Outcome: money can be found, at a price.

**The prologue moves with them.** The bond's lines (`treasury>13500` and the rest, `CHAPTER_0.md` §6) are set from measured runs at the end of each stage, under the conditions `PROLOGUE_ACTS.md` §3.4 already lists. The gold line is the no-order treasury at the check, less the 6,000 the chapter is meant to spend, rounded to 500; it moves only for a difference of more than 500. With no order given (beria, seed 44; `tools/balance/chapter0_numbers.gd`) the treasury at the check, tick 11 on every road, is 19,664 gold (stage 3: 210 less than stage 2, as the foray ends the raider's tolls of 35 gold a month); less 6,000 it rounds to 13,500, so the line stands at 13,500 and leaves about 6,100 to spend. Who meets the foray of day 105 is `PROLOGUE_ACTS.md` §3.5. The other three lines are set with that section's hungry year, which also prices the dearest answers past the 6,000, so that they break the purse.

## 12. How we know it works

Measured with scripted runs of the 36 months, beside the unit tests:

- Every month, tax collected equals the change of all purses plus what was paid out, to the coin.
- A king who does nothing sees no refusal or bankruptcy in Year 1: no house withholds more than a tenth of a month's dues. (One house opens at regard −5 and withholds 3 gold of its 113 from the first month.)
- A king who summons every house in month 4 and never sends them home reaches step 2 of §8 within nine months, and step 4 soon after.
- A king with every house at regard 20 or more can put at least 80% of the realm's men in the field; with every house at −30, only his own.
- No house's purse passes twelve months of its income except by a manor sold, a plot or a loan repaid, and no house is broke at home in peace.
- Two runs of one save give the same state.

Stage 1's share of this list is `tests/simulation/test_house_contract_run.gd`; stage 2's is `tests/simulation/test_house_service_run.gd`. On beria, seed 44, the crown summoning every house in month 4 falls one month behind in month 13 and the first house takes its men home in month 15; at regard 20 the king holds 23,028 of the realm's 27,430 men, at −30 only his own 5,039. Stage 3's is `tests/simulation/test_credit_run.gd`: with no order given the crown borrows nothing in 36 months and no realm plots before the first host crosses; the foray's men stand in the realm on day 112, which drops {raider_realm} to Enemy and its toll to nothing, while the other realms keep their band or rise one on trade (four from Suspicion to Neutral at standing 11); a tribute of 662 gold a month from month 16 keeps the reserve home while the main host crosses. The richest town the crown holds (walbover, 84 gold of revenue a month) backs 3,024 gold; the guilds lend 2,000 against it in month 2, repaid in month 13, and a house's loan against a manor defaults in month 14 and the manor passes. The run arranges the house's loan and its default by fixture: it fills the lending house's purse, and it empties the treasury on the term's last day.
