# Before the battle: envoys, champions and the king's rite

What happens between two armies once their lines stand and before they fight. **All three batches, the champions (§5.2, with the window, the camera and "To battle"), the envoys (§5.1) and the king's rite (§5.3), are built and are described as they play in `GAME_RULES.md`, "Battles"; art still missing is in §7. Where this document and the game differ in what is built, the game's rule is in `GAME_RULES.md`.**

Every number marked *(tune)* is a starting value for `data/`, not a rule.

## 1. Why

Today two lines form, stand silent for one day and fight. The notice at contact offers no choice but to go on. The battlefield agreements are settled by law without the player, and heralds are almost never seen.

The stand-off should be the tense, ceremonious moment before a medieval battle, and a moment the player plays: an enemy with a name speaks, a noble rides out, the king does one thing in front of his men. It ties the battlefield to the council, because the choice of who rides out is a choice about a house, a rival or a friend.

**Goals**
- Every large battle opens with something to decide, and the decision can change the battle.
- The player sees it happen on the 3D field, between the two lines.
- The enemy commander is a person: his traits decide what he asks and what he accepts.
- It makes riding with the army worth it.

**Not goals**
- No ceremony replaces a battle. A duel never decides the war or sends an army home by its own rule.
- The duel is watched, not played: no timing, no buttons during it.
- The king never fights: succession is outside the MVP.
- No parley at a siege, a raid or a storm; no court diplomacy (that is C0-28's and the council's).
- No model-written lines. Every word is authored.

**It has failed if** the player skips it every time, if it becomes a fixed bonus with one right answer, if gold can buy off the invasion, or if the stand-off feels long again.

## 2. Decided

- The rites **may change the battle** (morale, terms, a man lost, sometimes no battle at all) but never stand in for it.
- **Story characters who lose a duel are only wounded**: never killed, never captured.
- **The map acts, the window talks**: riders, duel and banners on the 3D field; words and choices in a window that leaves the field in view.

## 3. Approaches considered

| | What | For | Against |
|---|---|---|---|
| **A (chosen)** | Acted on the 3D map, spoken in a window | Both lines watch, the player sees why he won or lost; portraits, map and cavalry clips exist | 3D motion is the dearest work |
| B | All in the window, a painting per moment | Fastest | The duel is never seen; pictures repeat; event art has no settled style |
| C | All on the map, small marks and buttons | Most immersive | No room for character, bargaining or what a house will feel |

## 4. When it opens

- **Once per field battle**, on the day the lines stand drawn up (`GAME_RULES.md`, "Battles") and before any round. It adds no day: `battle_standoff_days` stays 1. The clock is stopped while a choice waits, as for every battle decision.
- Only when each side has at least 500 fit men *(tune)*. Smaller fights go as today.
- Never when a side is withdrawing or routed, or is a town's militia; never at a siege or a storm.
- The same enemy host offers talks or calls a duel again only after 10 days *(tune)*. Within them the king may still call its men out, and the host may decline without paying for it. The king's rite is not bound by this.
- Battles that merge keep what is done: a merged battle that has had its parley does not open another.
- The notice at first contact stays as it is (forces, "Review deployment", "Continue"). The parley is the second stop, when the lines stand.

**Who decides.** As for battlefield events: the king if he is present, else the side's battle commander, by his traits, with no stop. A commander without the king may make or answer a challenge. He may not spend crown gold or give up the field, so the talk ends in nothing, and there is no rite. His choice and its result reach the king in the battle's report. The enemy's side is always decided by its battle commander.

**Present** means within `king_battle_reach_m` of the battle's place or of any of the crown's units in it (`KingSystem.present`), here as for battlefield events, orders and safe departure: the lines stand 3 km off the place at the stand-off and 1.5 km off it once they have closed, so a king riding with his army counts.

**Whom terms bind.** The terms bind every enemy host with a unit in the battle, and the crown's units in it. Where hosts of different roles share the field, the strictest sets what may be offered: main, then reserve, then raider.

## 5. The three steps

In this order. Each can be passed over with one click; "To battle" passes over all that is left.

### 5.1 The envoys

One rider from each side meets in the middle. The enemy commander makes ONE offer, chosen from his traits, his doctrine and the odds he sees. The player accepts, refuses, or makes one counter-offer; the enemy accepts or refuses that, and the talk is over.

| Terms | Who may offer | What happens if agreed |
|---|---|---|
| **Pay** | the enemy asks it; the king may name half as a counter *(tune)* | Crown gold goes into the host's plunder. The foray goes home; a main or reserve host grants a truce only |
| **Truce** | either | The battle ends with no winner. The bound hosts halt where they stand and camp for 5 days *(tune)*, eating their own supplies; they neither march, besiege, assault nor raid. No unit of the crown may start a battle with them, and they with none of the crown's. After it the host goes on to its target |
| **Leave with honour** | either, asked of the weaker side | That side leaves with no pursuit and no morale or supply loss. For the crown: its units march to their nearest held town, and the king pays the price in §5.4. For the foray: it goes home. A main or reserve host is never asked this |
| **Defiance** | either | No terms; on to the champions |

- **The talk**: the enemy opens with one of the four. The king answers with acceptance, refusal, or one term of his own from the list (a lower price, a truce, or asking the foray to leave); the enemy scores that term and accepts or refuses it. An enemy who opens with Defiance still hears one proposal.
- **Neither side leaves beaten**: a truce or an agreed departure is not a lost field. It marks no column `disengaging` and records no field lost for the story (`EnemyAi.beaten`). The foray's story beat reads a bought-off foray as **gone home loaded** (the payment is plunder) and a foray asked to leave as **gone home with little**.
- **The price** is a share of what that host could expect to take from its target, never a flat sum. Payment is refused if the treasury cannot cover it. A main or reserve host sells time, never its departure, so gold cannot buy off the invasion.
- **What the enemy accepts** is a score, no dice: the odds (the strength comparison the enemy already uses to decide whether to engage), the host's morale and days of supply, its doctrine's greed, and its commander's boldness, greed-like traits and temper. A host that would win easily does not leave; a hungry one may.
- **Prisoner, ransom, quarter and wounded terms** stay decided by law as today. The window shows them as the customs both sides keep, in one line each.

### 5.2 The champions

Either side may call for single combat: the enemy by his traits (bold or wrathful men call often, cautious ones seldom), the player whenever he likes. One duel a battle.

- **Who may ride**: a fit noble commanding a unit of that side in this battle. The king may not. The window shows each man's portrait, house, martial skill, boldness, the odds in words ("he is the better man", "an even match", "he will likely fall") and what his house will feel if he falls.
- **Refusing** costs the refuser's side morale −5 and, for the crown, the price in §5.4. An enemy who refuses pays the morale too.
- **The odds**, per mille for one side: 500, +25 per point of martial skill above the other, +2 per point of boldness and +2 per point of health, held between 100 and 900 *(tune)*. One draw from the kernel's seeded stream decides the winner, a second the loser's fate.
- **The loser's fate** *(tune)*:

| Fate | Weight | Effect |
|---|---:|---|
| Unhorsed | 400 | shamed, not hurt |
| Wounded | 350 | cannot command until he recovers; his unit needs a new commander |
| Captured | 150 | a prisoner, by the ordinary rules of ransom; killed instead if the victor's law refuses quarter |
| Killed | 100 | dead; his house takes it as any noble death, and a little worse, because the king chose him |

- **Story characters** (the six named courtiers who may command: Hale, Nora, Tomas, Corina, Edgar, Malvern) are marked in data. Captured or killed becomes wounded for them. The window says the rule plainly by naming the worst that can happen to the man chosen.
- **After it**: the winner's side gains morale +10, the loser's loses 10; the winner gains prestige 8, the loser loses 8 *(tune)*. A host whose morale this takes below its doctrine's `retreat_morale` goes home by the rule it already has. That is how a duel may prevent a battle.
- **Sent to lose**: if the king sends a man whose odds are under 300 *(tune)* while a better one could ride, the man knows. Win or lose, he holds it against the king: opinion −10 *(tune)*, with the reason written. This is what it costs to use the enemy's lance on Tomas.
- **Sent and proud**: a vain (`honour_hungry`) or bold man chosen over others gains opinion; a wrathful (`duel_prone`) man passed over when the enemy called loses a little.

### 5.3 The king's rite

Only with the king present, after the duel, and only ONE:

| Rite | Gain | Price |
|---|---|---|
| **Raise a banneret** | the king cuts the tails from a knight's pennon, making it a square banner: the chosen noble and his house gain opinion, he gains prestige, his unit's morale rises. Once in a man's life | every other noble commander in the host of equal or higher prestige loses a little opinion |
| **Kneel and pray** | morale to every unit, more in a pious realm; church opinion | the enemy gets the first blow: his side fights the first round stronger |
| **Unfurl the royal banner** | the largest morale gain; units break later for this battle | if this battle is lost, the price in §5.4 |
| **Strike now** | the crown's units are ordered to attack; the enemy, caught unready, fights the first round at 800 per mille of its strength *(tune)* and cannot draw off before it | Chivalry and the price in §5.4; barred to an honour-bound realm; that host never parleys with the crown again |
| **Nothing** | — | — |

No rite is best everywhere: the banner suits a battle you will win, prayer a weary army, knighting a house to be won over, the strike a weaker army with nothing to lose. The enemy has no rite.

### 5.4 What the king pays

The king's prices are paid in legitimacy and in the council's opinion, which already move the game: low legitimacy raises the Spymaster's concern, and every opinion change carries its reason. The king's own prestige is not used, because nothing reads it yet.

"Bold councillors" are council members with boldness 60 or more; "pious" and "honest" likewise read piety and integrity *(tune)*.

| What the king does | Legitimacy | Opinion |
|---|---:|---|
| Pays an enemy host | −2 | bold councillors −2 |
| Refuses a duel | −1, and −1 more for each Chivalry tier | bold councillors −3 |
| Leaves the field with honour | −3 | bold councillors −5; cautious councillors +2 |
| Strikes now | −2 | pious and honest councillors −4 |
| Raises the royal banner and loses the battle | −6 | every councillor −3 |

All values *(tune)*. A champion's own gain or loss of prestige (§5.2) stays: it is his, not the king's.

## 6. What the player sees

```
┌────────────────── the 3D field ───────────────────┐
│  our line          two riders meet        their line │
│                                                      │
│ ┌─────────┬────────────────────────────┬─────────┐ │
│ │ our man │ Ser Alaric Blackreed:       │ their   │ │
│ │ portrait│ "Three hundred in gold, and │ man     │ │
│ │         │  my host goes round you."   │ portrait│ │
│ │         │ [Pay 300] [Offer 150]       │         │ │
│ │         │ [Refuse] [Call him out]     │         │ │
│ └─────────┴────────────────────────────┴─────────┘ │
└──────────────────────────────────────────────────────┘
```

- The window stands in the lower third, never over the middle of the field, and does not dim the map. It is the battle decision's window in the house style (`ART_DIRECTION.md`). Every answer is in sight without scrolling and shows its price before it is given: the envoys' under its button, a champion's over the champions as he is pointed at, the refusal's beside it in the window's head. Each result prints its lines of effect with reasons, the regiments whose morale moved alike on one line.
- **Opening it moves the camera** to see both lines and the ground between; the player may move it freely after.
- **The envoys** ride out from each commander's corner with a banner, meet, and ride back.
- **The duel**: both champions ride out, salute, make one to three passes, and the fate is shown: a fall, a man led away, a man helped off, a body. The lines raise their weapons for the winner. At most about 15 seconds *(tune)*; one click ends it.
- **The rite**: the king rides out before his line, does his part and rides back; one click ends it. As it plays now: for a prayer he faces his men and nobody moves; the banneret rides out to him and salutes, the king answers and the lines cheer; a rider under the realm's flag comes up beside him and the lines cheer; or the horn sounds and he gives the order toward the enemy. Still to be made: the front rank that kneels and rises, a kneeling knight whose pennon the king cuts into a banner, and a royal banner of its own.
- **Sound**: the horn sounds as the champions ride out (not when the window opens), and the crown's line cheers or groans at the end of the duel by its champion's fate. The horn also sounds as the king orders the strike, and the lines cheer a banneret and the royal banner. There is no drum yet.
- The kernel has already decided everything when the show begins. Skipping, reloading or looking away changes nothing.
- The field keeps its rule, "a battle reads as a diagram you could sketch": only the envoys, the champions and the king ever leave their places.

## 7. New art and sound

| Batch | Art |
|---|---|
| 1 Duel | A champion on horseback: crest, surcoat and horse cloth in his house's or realm's arms, on the existing cavalry body and its attack, block, hit and fall clips; new clips for the salute and for being led away; a cheer for each foot arm; a horn, a cheer and a groan sound |
| 2 Envoys | A herald with a tabard and a parley banner, replacing the courier figure that stands in for him, and the mounted commander under his realm's banner who stands in for each envoy: not made yet |
| 3 Rites | Kneel and rise for each foot arm; the king cutting the pennon and a kneeling knight; a pennon and a banneret's banner; the royal banner with its bearer; drums: none made yet. The king's own clips, the champion's salute and the mounted commander under the realm's flag stand in for them |

House rules hold: game-budget models, dress that is real for about 1450, portraits from the existing cast. No painted event picture is needed.

## 8. Constraints

- **The kernel decides and the map shows** (invariants 1, 3). Offers, scores, draws and effects are the kernel's, replied as codes and messages; the window's words live with the player's text. The map derives the show from the kernel's record and saves nothing.
- **Deterministic** (invariant 2). The enemy's choices use no dice; the duel uses the kernel's one stream. A save made while a choice waits loads to the same choice.
- **Every effect carries a reason** (invariant 4), **every cost is shown before it is paid** (invariant 8), **all values live in `data/`** (invariant 13).
- It extends what exists: the battle decision that stops the clock, the commander's choice by traits, the prisoner, family-loss, wound and commander-vacancy rules. No second path beside them.
- Authored lines never name a kingdom (invariant 5) and follow `I18N.md`.

## 9. Batches

Each is playable alone and is its own pull request or more.

1. **The duel**, with the window, the camera and "To battle". It is the liveliest part and shows soonest whether this is fun.
2. **The envoys** and their terms, and the truce.
3. **The king's rite.**

After batch 1 the question is whether the player wants to see a second duel. If not, rework it before batch 2.

**How we know each works**: rules tested headless (who may ride, odds, fates, story characters, refusal, absent king, save and load mid-choice, merge); the opening invasion still lands its towns and beats on time with no orders given; a captured film of each show on the real map.

## 10. Left to the builder

How the steps are stored, the exact scores of §5.1, how the figures are staged and timed, camera framing, table layout, the wording of lines, and every number marked *(tune)* that a play test moves.
