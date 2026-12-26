# Beyond the King's Words — PRD (the prologue MVP)

| | |
|---|---|
| **Status** | Draft v2.0. The MVP is **one complete chapter, the prologue** (Chapter 0), **with every feature, all of its art and all of its gameplay**: nothing placeholder, nothing "for later" inside it. Act I is built (`docs/design/CHAPTER_0.md`); the prologue is expanded to three acts so the three arcs of §7 play inside it. There is no other chapter in the MVP |
| **Author** | Yumeng Zhang |
| **Scope** | The prologue, fully functional and fully illustrated: base loop + Council System through faction stage 6 (Tomas only) + chapter framework + raid defense + all of the prologue's art |
| **Source design** | `docs/design/COUNCIL_SYSTEM.md`, `docs/design/MANOR_SYSTEM.md`, `game_story/RANDOM_EVENTS.md`, `game_story/chapter_0/game_start.md` + the data CSVs in `data/` (all paths from the repository root) |

## 1. Vision

A text-first, LLM-narrated grand strategy game. You rule a kingdom over a ~60-year campaign, issuing orders in natural language or by clicking your ministers' suggestions. The heart of the game is the **council**: ministers with real personalities, skills, and ideologies who advise you, argue with each other, hold grudges, form factions, and — over decades — betray you or die for you. Around the council, a pool of **random events** keeps every tick capable of surprise.

The campaign is told in **chapters**: authored story arcs that open, escalate, and resolve on top of the simulation. The MVP is **the prologue complete** — not a systems demo. A player should be able to sit down, play the opening of a reign from coronation to the resolution of its three founding crises (~2–3 game years, ≈2–3 real hours), see every play method the game offers, see finished art everywhere art belongs, and reach an authored chapter close that makes them want the next chapter.

The core architectural bet is unchanged: **the deterministic kernel decides everything; the LLM only writes the dialogue.** Suggestions, opinion changes, faction escalation, raid outcomes, and chapter-arc resolution are all kernel math. Chapters are authored content and trigger rules on top of that math — never model improvisation.

## 2. Goals / Non-goals

**Goals (the prologue MVP):**

- A complete, self-contained prologue: three authored arcs (§7) that open in the coronation narration, escalate through events and factions, and each reach an explicit resolution, capped by a chapter-close scene.
- **All play methods present and finished:** guided briefings and clickable suggestions, free-text orders, one-on-one conversations at locations, movement between locations, random events with choices, council debates, recruitment, the LEDGER (the realm's ontology, with the web of the court as its Court lens) and info tabs, the interactive world map, factions through **stage 6** (scoped to Duke Tomas's faction), and raid defense.
- **Full art:** every character of the prologue has final full-body art; every event scene of the prologue has an illustration; the chapter has title and closing cards. No placeholders visible in a playthrough of the prologue.
- A campaign that runs, saves, and loads deterministically across the whole chapter.
- Losing is real: Tomas can depose you (game over with an authored scene).

**Non-goals (the prologue MVP):**

- The chapters after the prologue (the close screen sets hooks; nothing past the close is playable).
- Succession, heirs, aging, minister death by age (Lord Malvern's death in `docs/design/PROLOGUE_ACTS.md` is an authored beat, not this system); assassination (stage-4+ mechanic, still post-MVP — Tomas's conspiracy resolves through revolt/deposition, not the knife).
- Faction stages 4–6 for any faction other than Tomas's.
- Seat unlocks beyond the founding five; AI opponent kingdoms. (The military is simulated, from the regiments' monthly state to day-resolved battles and sieges: Step 8, `GAME_RULES.md`.)
- Steam release, key-proxy backend, monetization, multiplayer.

## 3. Player and platform

- **Player:** strategy players who enjoy CK3-style character drama and King of Dragon Pass-style advisory councils, comfortable reading; solo dev playtest circle first.
- **Platform:** desktop (macOS/Windows/Linux) via **Godot 4.x**, Steam-native path later.
- **Session shape:** single-player campaign, save anytime. A tick is a **month of 30 days** (12 ticks a year, `Calendar.DAYS_PER_TICK`). Time runs **day by day** on the top bar's clock (`||` pause, `>` play, `2x`, `4x`); there is **no End Turn** — play is the only switch, the thirtieth day's end is the tick, an event of the main story opens by itself and holds the clock, and an ambient one waits with the councillor who brings it while the clock runs on. The prologue runs at most 36 months (`docs/design/PROLOGUE_ACTS.md` §2).

## 4. Core loop

```
the clock runs (play / 2x / 4x); each day
  → [KERNEL] building works advance; the month's economy is computed a bucket a day
the thirtieth day ends the month = the tick
  → [KERNEL] settlement: manor lines summed into provinces and the realm, paid into the crown's and the lord's purses
  → [KERNEL] regiments' month, metric drift, relationship drift, claims and promises falling due
  → [KERNEL] concern scan: which metrics crossed a threshold in whose domain
  → [KERNEL] chapter-arc tracker: how each arc ends   (the chapter's close: not yet built)
  → [KERNEL] event roll: seeded RNG may fire one event (chapter-chain events take priority);
             one of the main story opens by itself and the clock stands until it is answered;
             an ambient one waits with the councillor who brings it, and the clock runs on
  → [KERNEL] advisor heuristics generate concrete suggested actions (real action_codes, always legal & affordable)
  → [LLM, batched] ministers voice concerns and pitch suggestions (templates when low-stakes or offline)
  → PLAYER responds — click a suggestion or a manor order on a map card (zero LLM cost), or type freely
  → [LLM] ONE call: free text → {narrative, impacts: {actions, world, court_reaction}}
  → [KERNEL] execute + court reaction pass (opinion math, promises logged);
             the narrative and the ledger lines that actually applied print together
```

## 5. Requirements — base game skeleton (P0)

- **BG-1 Tick engine.** Advances game state one tick at a time; a tick is a month (12 ticks/year, 30 days each); the clock steps `GameState.day` through the kernel's `advance_day` command and the month's end runs the tick; season/year/day display. *Built (`TickEngine`, `Calendar`).*
- **BG-2 Kingdom state.** The metrics the council data references: treasury/gold, admin capacity, tax income, legitimacy, unrest, grain stores, army quality, church opinion, peasant contentment. Simple drift/production formulas — just enough signal for advisor concern scans to fire. *Built, and grown past the "just enough" bar: gold and goods now come from the **manor economy** (`ManorEconomy` / `RealmEconomy`, `docs/design/MANOR_SYSTEM.md`, `docs/design/ECONOMY_SYSTEM.md`) — whole gold rounded once at the manor, settled monthly into **two purses**: the crown's (`treasury`, `strategic`, `grain` = civil goods) and the lord's (`lord_gold`, `lord_strategic`, `lord_civil`) for the provinces the player's house controls.*
- **BG-3 Action system.** Data-driven action taxonomy: `action_code`, params, admin cost, gold cost formula, cooldown, effect handler (pattern per `policy_actions_court_additions.csv`). Ships the 13 court actions plus the domain actions the founding five advise on (at minimum: the tax, grain, tariff, church and justice settings, `LEVY_RAISE`, `BUILD_ECONOMIC`, `SPY_MISSION`). The MVP's set is the actions built and those its build steps name; it needs no others. An action is designed where its system is: its row in `data/`, its rule in that system's document. *Status: the three domain actions (`data/realm/policy_actions_domain.csv`) execute, and the tax, tariff, grain, church and justice settings are laws decreed by `LAW_SET` (`data/realm/laws.csv`); of the court actions `COUNCIL_CONSULT` and `CHARACTER_REWARD` / `_PUNISH` / `_CONFIDE` execute, as do `FACTION_NEGOTIATE` / `_SPLIT`, while the codes of `ActionSystem.UNBUILT` are data rows that are refused. Added since: the manor orders `MANOR_BUY` / `_SELL` / `_BUILD` / `_DEMOLISH` / `_FOCUS` / `_RUSH` / `_SEIZE` and `GOODS_BUY` / `_SELL`, run from the map cards without the model. Every order carries a cost from `data/realm/order_costs.csv`. The Renaissance and Chivalry development axes (`GAME_RULES.md`) drift with the laws decreed and bound two mercy options at Chivalry tier 2.*
- **BG-4 Parse → execute → narrate.** Free-text input parsed by LLM in one call into `{narrative, impacts: {actions, world, court_reaction}}` against a strict schema; the kernel validates every action, clamps every world delta to `data/realm/world_schema.csv`, and rejects anything else — the model can never invent an action the kernel can't do or move a field the schema does not list. The narrative and the ledger of what applied print together. *Built (`Voicer.order`, `ResponseValidator`, `OrderPipeline`).*
- **BG-5 Save/load.** Entire game state — including chapter-arc state — serializes to one JSON save. All in-memory objects; no database. *Built (`SaveLoad`).*
- **BG-6 Determinism.** Single seeded RNG owned by the kernel; identical save + identical inputs ⇒ identical state. LLM output never mutates state except through validated action codes and clamped enums. *Built (`Rng`); real time lives only in `GameRoot._process`, never below `Game`.*

## 6. Requirements — Council System, events, and build order

Build strictly in this order; each step is independently playtestable.

**Status:** each step's own status below names the code or the issue it rests on; where the two disagree, the code is right and the line is to be mended. In short:

- **Built**: Step 2, Step 3, the houses' money and men (HE-1 to HE-3), the random events, the war of Step 8 as the enemy wages it.
- **Built in part**: Step 1 (the council does not yet help less with the years), Step 4 (the relationship graph, with the rivals and friends that form by themselves, and the order that fills an empty seat), Step 5 and Step 7 (for Tomas's faction, as far as conspiracy), Step 6 (how the arcs end), Step 9 (the beats as far as the revolt), Step 10.
- **Not built**: the revolt and deposition (Step 7), the chapter's close with its cards (Step 6), the player's own sieges (Step 8).

The arcs of §7 can be played into Year 3 and each comes to an ending; the scenes that tell the revolt and the chapter's close are missing.

**MVP completion: about 72%.** The percentages and weights are a judgement from the evidence named in each row, not a measurement; read the total as ±10 points.

| Workstream | PRD | Weight | Done | Evidence |
|---|---|---:|---:|---|
| Base loop, council core, ambient events | BG, Steps 1–2, EV | 12 | 95% | Handlers and tests in place; of CS-1.5's phases Guided and Assisted, which is all the prologue has |
| Council politics | Steps 3–5, HE | 13 | 50% | The houses' purses, service, loans and gifts are built; Tomas's faction is built with the king's two orders against it. The debates are built, with their scene, and an empty seat is filled by an order; no blood feuds, no other faction (#1247) |
| Chapter story | Steps 6, 7, 9 | 22 | 65% | Act I, Act II and Act III as far as the conspiracy, the hungry crowd's last scene (C0-38), the chapter's close (C0-40), the faction's stages 1–4 and the arcs' outcomes are built; C0-34, C0-35, stages 5–6, the cards' pictures are not (Steps 6, 7 and 9 name their issues) |
| Military | Step 8 | 20 | 75% | The invasion, field battles with orders, tactics and envoys, the enemy's sieges, garrisons and raids are built. The player cannot besiege a town, and of the area tasks only the search is built |
| Intelligence and LEDGER | L0, M1–M6 | 8 | 90% | Reports, belief, spies, missives; supply, workshop, governors, audit, industry and trade all execute, and the Spymaster can be set on one person (`COUNCIL_SYSTEM.md`, "The Spymaster's inquiry") |
| 3D map look | AR-4, look route | 8 | 85% | The map, its towns, weather, day and night are built; five more town buildings (#1297), the castles (#1272) and new soldiers (#1306) are open |
| Screens and HUD | Goals | 5 | 80% | Every screen exists, the chapter cards' and the CHRONICLE too |
| Art integration | Step 10 | 8 | 55% | Cast, Act I illustrations and every unit's model done; the pictures of Acts II and III and of the ambient events, the chapter cards and Aymer's portrait missing |
| Balance, performance, export | §9, §11 | 4 | 50% | Balance not tuned: a quiet crown grows rich with nothing to spend on (#1170). Performance: #807, #986, #1313. The game is exported: `export_presets.cfg` holds macOS, Windows and Linux, and CI builds and plays the pack once a day and starts the Windows game in its window (`docs/architecture/CI.md`); no person has yet played it on a Windows machine |

**Formations.** The kernel stops at the regiment (`CLAUDE.md`, "Code architecture"): a battle's units stand in cells (`BattleCells`), and each figure's place, the eight tactics' shapes included, is the 3D map's (`Map3DFormation`, `data/battle/tactics.csv`; rules in `GAME_RULES.md`, "Battles").

### Step 1 — Founding council, briefings, clickable suggestions

- **CS-1.1** Five founding seats from `council_seats.csv` (unlock_year 0): Chancellor, Marshal, Steward, Spymaster, Chaplain, each with domain, skills, vacancy/obstruction effects.
- **CS-1.2** Fixed starting characters with attributes (0–100), skills (0–20), ideology (−100…+100 on 5 axes), and traits from `character_traits.csv`.
- **CS-1.3** Kernel concern scan per tick: threshold breaches mapped to the seat whose domain owns the metric.
- **CS-1.4** Suggestions are kernel-generated `action_code`s with real params — always legal, always affordable. LLM voices them; clicking one executes with zero parse cost.
- **CS-1.5** Scaffolding phases with settings override: **Guided** (year 1) → **Assisted** (years 2–5) → **Independent** (year 5+).

*Status: CS-1.1–1.4 built (`data/council/council_seats.csv`, `data/council/founding_council.csv`, `ConcernScanner`, `SuggestionGenerator`); CS-1.5 not built, and it has no issue yet: the council offers its suggestions in the same way in every year.*

### Step 2 — Opinion drift from ideology distance

- **CS-2.1** Every action carries an ideology signature; `opinion_delta = alignment × policy_sensitivity × (1 − pragmatism/100)`. Deterministic — no LLM judgment.
- **CS-2.2** **Readable causality is a P0 requirement:** every opinion change stores a hover-inspectable reason string.
- **CS-2.3** Parser `court_reaction` block: `tone` enum with clamped deltas (±3 max); `promises` logged with deadlines. Kept promises: large boost. **Broken promises: the single largest opinion penalty in the game.**

*Status: built (`OpinionDrift`, `Character.change_opinion` with reasons, `ResponseValidator` tones, promises in `GameState.promises` — `promise_kept_opinion` 15 / `promise_broken_opinion` −25 in `data/council/balance.csv`).*

### Step 3 — Council debates

- **CS-3.1** The kernel detects clashes; both ministers voice positions in one batched LLM call; player rules via `COUNCIL_DEBATE_RULE`.

*Status: built (`CouncilDebates`, `TalkDebate`; `COUNCIL_SYSTEM.md`, "Council debates"). The kernel finds the clash; the king hears both on the talk sheet, or answers the letter; a debate left alone settles itself.*

### Step 4 — Recruitment

- **CS-4.1** Candidate pool + `RECRUIT_COURTIER` unlocks after year 1.
- **CS-4.2** Relationship graph per `character_relation` with deterministic formation rules.

*Status: CS-4.1 built for the Chancellor's seat, the only one the prologue empties: `RECRUIT_COURTIER` (`CouncilSeats`), from month 14, with the candidates of `data/council/candidates.csv` (`COUNCIL_SYSTEM.md`, "Filling a seat"); whatever empties another seat brings its candidates (#1244). CS-4.2 in part: `RelationshipGraph` seeds edges from `data/council/relationships.csv`, heals them monthly and shows them on the LEDGER's Court lens, an event may open an acquaintance, and rivals and friends form by themselves (`CourtTies`); blood feuds are not built.*

### House purses and dues, then service and pay (before Step 5)

Full design in `ECONOMY_SYSTEM.md`. A faction lives on its houses' money and men, so stages 1 and 2 of its §11 come before Step 5.

- **HE-1** Stage 1, purses and dues: each house of the realm has a purse, owes the crown dues, withholds them when its regard is low, and is read and answered on its page.
- **HE-2** Stage 2, service and pay: a house's men come when the king summons them, and have to be paid.

*Status: built. HE-1 (#692): `HouseContract`, the house page. HE-2 (#728): `HouseSummons`, `HouseLevies`, `ArmyPay`; the orders `HOUSE_SUMMON`, `HOUSE_COUNTER`, `HOUSE_SEND_HOME`.*

### Step 5 — Factions through stage 3

- **CS-5.1** Faction formation; power and cohesion formulas per design doc.
- **CS-5.2** Escalation stages 1–3 from `faction_escalation.csv` (grumbling → petition → obstruction) with dwell times. **Telegraphing is a hard rule.**
- **CS-5.3** Counters: `FACTION_NEGOTIATE`, `FACTION_SPLIT`, `CHARACTER_REWARD/PUNISH/CONFIDE`, concessions.
- **CS-5.4** Stage-3 obstruction gets loud, explicit in-fiction signalling.

*Status: built for Tomas's faction, founded by C0-20, and for those that form by themselves out of the king's decisions (`FactionFounding`, #1247), as far as obstruction: CS-5.1 and CS-5.2 (`FactionSystem`, #1120), CS-5.4 (#1132), CS-5.3 (`FactionOrders`, #1238; `CHARACTER_REWARD` / `_PUNISH` / `_CONFIDE`), and the faction's page (`FactionCards`, #1246). `CHARACTER_PUNISH` is a reprimand, a cell or exile, and `CHARACTER_FREE` opens the cell (`Punishments`).*

### Credit and diplomacy (after Step 5)

- **HE-3** Stage 3 of `ECONOMY_SYSTEM.md` §11: loans, aids, and each foreign realm's standing toward the crown.

*Status: built (#767): `CrownLoans` (`LOAN_BORROW`, `LOAN_REPAY`, `AID_ASK`) and `ForeignCourts` (`REALM_GIFT`, `TRIBUTE_SET`).*

### Random events pool (P0 — ambient layer under the chapter chains)

Full design in `game_story/RANDOM_EVENTS.md`.

- **EV-1** Data-driven pool (30 ambient events in `data/story/events.csv` + `data/story/event_choices.csv`). Per-tick roll on the seeded RNG: 35% base chance, max one event per tick, a pity timer that forces one after 3 quiet months (`event_base_chance` / `event_pity_ticks` in `data/story/balance.csv`), weight-sampled from the eligible set (triggers, cooldowns, `once` flags). Chapter-chain events (EC-1) take roll priority.
- **EV-2** Choices are buttons bundling concrete kernel effects; every choice carries an ideology signature so minister reactions flow through the opinion-drift math with reason strings.
- **EV-3** Fairness rule: no single event may cripple a campaign; severe outcomes only arrive at the end of a visible, chosen-into chain. Trait-gated options are shown/hidden deterministically — never hidden dice.
- **EV-4** Event scene prose is **authored, never model-written** (`StorySource` reads `game_story/RANDOM_EVENTS.md` verbatim); events therefore cost no API calls to present.

*Status: EV-1–EV-4 built (`EventSystem`, `TriggerDsl`, `EventEffects`), with 30 ambient events in `data/story/events.csv` and six battle events (EV-31–EV-36) in `data/battle/battle_events.csv`, their scenes in `game_story/RANDOM_EVENTS.md`. EV-36 waits for the mining of a siege, which is not built (Step 8). An ambient event waits with the councillor who brings it, the clock running on, and is shown on the talk sheet once the player clicks them; an event of the chapter opens there by itself (`GAME_RULES.md`, "Time").*

### Step 6 — Chapter framework

- **CH-1** Arc tracker: chapter arcs (`docs/design/PROLOGUE_ACTS.md` §1a) live in data (`data/story/chapter_arcs.csv`), each with kernel-checkable stage-advance and resolution conditions over metrics, faction state, event-chain outcomes, and character states. No arc logic hardcoded in scripts.
- **CH-2** Chapter close: when the chapter's close condition holds, the kernel fires the authored chapter-close scene — a full-screen card + narration summarizing how each arc ended (outcome-keyed authored prose, model never writes it). Deposition fires the game-over close instead. The prologue's close condition, scene and game over are `docs/design/PROLOGUE_ACTS.md` §2 and §5 (C0-35, C0-40).
- **CH-3** Arc visibility: the info tabs gain a CHRONICLE view listing each arc, its current stage, and what has moved it — same readable-causality rule as opinions.
- **CH-4** The chapter's title card on campaign start, after the opening narration.
- **CH-5** Pacing guardrails in data: dwell minimums, forced escalation for an idle arc, and a deadline. The prologue's are `docs/design/PROLOGUE_ACTS.md` §2 and §5.2.

*Status: in part. CH-1 (#1234): how each arc ends, and that none is open past month 36, is built (`ChapterArcs`, `data/story/chapter_arcs.csv`); how far each has come and what moved it is kept too (`arc_stages.csv`, `arc_moves.csv`). CH-5: the dwell times (`faction_escalation.csv`) and the deadline are built; the forced escalation from month 33 is not (#1233). CH-2: the chapter's close is built (C0-40), and its card and the lost game's wait for their pictures; the deposition's scene is not built (C0-35, #1233). CH-4: the title card is built and waits for its picture. CH-3 is built (`Chronicle`, PROLOGUE_ACTS.md §7.2); what the revolt moves joins it with the revolt (#1232). The opening narration from `game_story/chapter_0/game_start.md` is built; as moving pictures it is #1300.*

### Step 7 — Faction stages 4–6, Tomas only

- **FS-1** Stages 4–6 from `faction_escalation.csv` (conspiracy → revolt → deposition) enabled only for a faction led by `char_duke_tomas` (data flag on the faction row, not a code special case: `stage_cap` column per faction seed).
- **FS-2** Conspiracy (stage 4) is hidden **unless a Spymaster sits and his `SPY_MISSION` coverage catches it** — the mechanical price of an empty or hostile Spymaster seat, spelled out in-fiction the first time it matters.
- **FS-3** Revolt (stage 5) is fought on the map, as the invasion is (RD-1), not settled by a formula: the rebels' provinces defect, their units take the field against the crown, and the simulation decides it. A lost revolt leads to deposition (stage 6). What this needs is in `docs/design/PROLOGUE_ACTS.md` §7.3. Every threshold telegraphed at stage 4+ through the Chronicle and minister warnings.
- **FS-4** Deposition = game over with an authored scene (C0-35). All existing counters (CS-5.3) plus `CHARACTER_PUNISH` (arrest/exile) remain the player's tools; crushing, marginalizing, or genuinely reconciling Tomas are all valid arc resolutions (`docs/design/PROLOGUE_ACTS.md` §1a).

*Status: in part. FS-1: `stage_cap` stands in `data/council/factions.csv`, and Tomas's faction may go as far as stage 4. FS-2 is built (`FactionSystem`, C0-32, #1145): nobody tells the king of the conspiracy until somebody has found it out. Not built: FS-3, the revolt on the map (#1232, #1233), and of FS-4, deposition (#1233); arrest and exile are built (`Punishments`).*

### Step 8 — Raid defense

- **RD-1** The {raider_realm}'s invasion is fought by the simulation, not resolved by a formula: enemy hosts, raids and sieges (`EnemyAi`, `RaidSystem`, `SiegeSystem`), day-resolved battles, commanders, the king in the field, camps, terms, prisoners and reports (`GAME_RULES.md`). The story reads the outcome from the state (`docs/design/PROLOGUE_ACTS.md` §4.1).
- **RD-2** Readiness is what the player does on the map before the raid: recruiting (`LEVY_RAISE`), garrisons, works, supply and laws. No order exists only to raise readiness. The outcome narration names what was prepared ("the levies raised in the winter held the ford").
- **RD-3** Every outcome is survivable; "disaster" scars metrics and the Chronicle but never ends the campaign (the fairness rule EV-3 extended to raids).

*Status: RD-1 is built for the enemy's war: `EnemyAi`, `EnemyGarrison`, `RaidSystem`, `SiegeSystem`, `BattleSystem`, tactics (#1074), envoys (#846); the king's rite before a battle is #1175. RD-2: the orders on the map are built, and C0-28 and C0-29 open the invasion and tell its aftermath from the state (`docs/design/PROLOGUE_ACTS.md` §4.1), but no text of C0-29 names what was prepared. RD-3 holds: a lost town costs the crown and never ends the campaign (`DefeatSystem`).*

*The player's own sieges are half built. In the kernel: the siege's record, its two sides, the town's militia, the blockade, the men's plan and the bombardment (`Siege`, `SiegeTactics`, `SiegeBlockade`, `TownMilitia`; PRs #348 to #399), which the enemy uses. Missing: the order that begins one, its screens, mining, ladders, a town's terms, and what of it the map shows. The order for an area task of that kind is refused until then (`ActionSystem.UNBUILT_TASKS`).*

### Step 9 — The prologue's event chains

- **EC-1** Each arc gets an authored event chain, the beats of `docs/design/PROLOGUE_ACTS.md` §4–§5, with its prose in `game_story/chapter_0/` in the same format contract as the pool (a heading per beat, `**Scene:**` prose displayed verbatim, spec'd triggers/choices/signatures), beside the ambient pool. Chain events take roll priority over ambient events (§4).
- **EC-2** Chain events reference arc stage in their triggers (via the trigger DSL) so story beats land in order and react to how the player has treated the arc so far.
- **EC-3** All chain prose is authored, never model-written — unchanged hard rule.

*Status: built as far as the revolt (`data/story/chapter_events.csv`, `chapter_branches.csv`, `data/council/faction_beats.csv`): Act I's 22 beats with their eight variants; of Acts II and III, C0-20 to C0-33 and C0-36 to C0-40; the war's beats W-01 to W-05, among them C0-28 and C0-29. EC-2: a faction's beats come by its stage, the hungry crowd's last by how its story ended, the chapter's close when all three have, the others by the story's flags and the realm's figures. Not built: C0-34 and C0-35 (#1233).*

### Step 10 — Art integration pass

- **AR-1 Cast art.** Final full-body portrait for every character of the prologue: the five ministers, the royal family (queen, princess, Duke Tomas, Lady Ysolde), court and city figures (Hale, Corina, Edgar, Malvern, Tessa, Cassian, Corvin), and the foreign cast (Osric, Isabeau, Petra, Emperor Constans). *Status: done for the whole cast of 21 (`data/council/founding_council.csv` + `data/council/roles.csv`). The pipeline is `assets/imagegen/`: one library `K-` entry per character in `docs/references/art_prompt_library.md`, `assets/imagegen/cast_art.csv`, `install_map_art.py cast` → `assets/2D/portraits/cast/<id>.png` (chip) and `assets/2D/portraits/cast/full/<id>.png` (figure), colour kept. Aymer, who enters with C0-33 (#1230), has neither a row nor a portrait yet (`docs/design/PROLOGUE_ACTS.md` §7.5).*
- **AR-2 Event art.** One illustration per chain event of the prologue and per ambient event it uses, shown in the event popup where the placeholder frame sits today. Same pipeline; a shared default per event category is acceptable as fallback during development but **no placeholder may be visible at MVP sign-off**. *Status: in part. Act I's 22 beats with their variants and the war beats W-01 and W-02 (`assets/2D/events/illustrations/`) and the six battle events (`assets/2D/events/battle/`) have illustrations. The beats of Acts II and III and the second wave's have none: their prompts are written (`V-58` to `V-78`, `docs/references/art_prompt_library.md`) and not rendered. The 30 ambient events have neither.*
- **AR-3 Chapter cards.** The prologue's four cards (`docs/design/PROLOGUE_ACTS.md` §7.2): title, Act I close, chapter close (variant art or tinting per outcome mix is a stretch goal) and game over. *Status: the screen and the rows of all four are built; no card is shown until it has its picture.*
- **AR-4** The world map is done and interactive in all gameplay screens, and is the standing bar for art finish: nothing shipped in the prologue should look less finished than the map view. *Status: the campaign map is the 3D Terrain3D map, the only map (`scripts/map3d/`), with clickable towns and provinces, live borders, weather and regiment pieces. Every arm has a model of its own (`assets/3D/units/army_models.tres`), the gun with its crew and the spy (#662) included; whether the foot, horse and archers are made anew is #1306.*

**LEDGER:** L0 (`Ledger`), M1 supply and morale (`SupplyLines`), M2 the war workshop (`WorkshopSystem`), M3 governors, skimming and the audit (`Governance`, `AuditWriter`), M4 battle (`BattleSystem`), M5 raw materials and artisans (`IndustrySystem`) and M6 markets (`MarketSystem`) are all in the MVP, and built.

## 7. The prologue

The MVP's one chapter is the prologue, *The Bond of the Louthton* (Chapter 0): the authored opening situation of `game_story/chapter_0/game_start.md`, played to resolution. It opens at coronation and closes when its three arcs resolve, at its deadline, or when the crown falls. Three arcs play inside it:

1. **The Half-Brother**: Duke Tomas's faction, through faction stage 6 (Steps 5 and 7).
2. **The Hungry Crowd**: the food crisis and Cassian's crowds.
3. **Spears in the West**: {raider_realm}'s invasion (Step 8).

Act I as built, the tutorial, is `docs/design/CHAPTER_0.md`. The arcs' openings and resolutions, the three acts and their calendar, the beats, the endings, the chapter close and what the prologue leaves for the next chapter are `docs/design/PROLOGUE_ACTS.md`; this document does not restate them.

## 8. LLM integration

**Provider:** OpenAI API, raw HTTP from Godot (`HTTPRequest`); no official GDScript SDK exists.

**Model tiers** (GPT-5.6 family after the July 2026 price cuts; re-verify before implementation). The tier defaults live in `OpenAIClient.load_config` (`model_order` `gpt-5.6-luna`, `model_voice` `gpt-5.6-terra`, `model_flagship` `gpt-5.6-sol`) and are overridden by `.env` (`LLM_MODEL` for all tiers or `LLM_MODEL_ORDER` / `_VOICE` / `_FLAGSHIP`; `.env.example` documents the keys) and then by `user://config.json`:

| Call | Model | Frequency | Notes |
|---|---|---|---|
| Free-text order → narrative + impacts JSON | `gpt-5.6-luna` ($0.20/$1.20 per MTok), `LLM_MODEL_ORDER` | every free-text turn | One call; strict two-part schema; replaces the old parse + converse pair |
| Routine narration | `gpt-5.6-luna` | most ticks | Template-voiced with **no LLM at all** when low-stakes |
| Council briefing | `gpt-5.6-terra` ($2/$12) | ~40% of ticks | One batched call, all speaking ministers. *Not built: the briefing is template-voiced (`TemplateVoicer`)* |
| Debate scene | `gpt-5.6-terra` | ~5% of ticks | One call, both sides; the template lines without a model |
| Event scenes | — | — | **Authored prose, never model-written** (hard rule; scenes live in `game_story/RANDOM_EVENTS.md`) |
| Faction petition / conspiracy warning | `gpt-5.6-terra` | rare | *Not built: C0-23 and C0-32 are authored scenes, and no call is made for them* |
| Confrontation / revolt / deposition / chapter close framing | authored + `gpt-5.6-sol` ($5/$30) for surrounding court reaction only | rare, high stakes | Close/game-over prose itself is authored (CH-2). *The flagship tier is configured but nothing calls it yet.* |

**Cost posture:** clicked suggestions and event-choice buttons cost nothing to parse; low-stakes lines are trait-tinted templates. Chapter chains add authored scenes, not API calls.

**Key handling:** developer API key in local git-ignored config (`.env` / `user://config.json`), fail-closed offline mode (a missing key, or `CC_FORCE_OFFLINE=1` as `run_tests.sh` sets, forces offline; offline, lines fall back to templates). A key-proxy backend remains a **hard pre-release requirement**.

## 9. Success metrics and kill criteria

Validated with ~5 fresh playtesters on the prologue MVP:

- **Success:** a new playtester (a) finishes the prologue in one or two sittings without coaching, (b) can retell all three arcs and how theirs ended, (c) issues free-text orders — not only clicks — before the chapter ends, and (d) asks what happens in the next chapter.
- **Play-method coverage signal:** across 5 testers, every play method (suggestions, free text, conversations, movement, events, debates, recruitment, faction counters, raid readiness, map) gets used unprompted by at least one tester; any method nobody touches is cut or reworked, not polished.
- **Kill criteria (unchanged bets):** advice routinely skipped or samey → council redesign before more content. Events clicked through unread or repeating → tune pool before growing it.
- **Chapter kill criterion:** testers stall mid-chapter not knowing what an arc wants from them → the Chronicle/telegraphing (CH-3, CS-5.2) is failing; fix readability before adding content.
- **Guardrail:** advisors stay *ideologically biased*, never optimal.

## 10. Post-MVP roadmap (explicitly out of the prologue)

1. **The chapters after the prologue**: {neighbor_realm}/{empire_realm} arc, the Emperor, escalating faction play for the full cast.
2. **Assassination** under the five hard rules from the design doc.
3. **Aging, death, inheritance**; succession as the answer to deposition beyond the prologue.
4. **Faction stages 4–6 for all factions** (the prologue caps them to Tomas's).
5. **Seat unlocks** beyond the founding five.
6. **AI opponent kingdoms**; a broader map and economy; Steam packaging + key-proxy backend.

## 11. Risks

| Risk | Mitigation |
|---|---|
| Dialogue repetition | Template variety, recent-line memory, event-specific references (§8) |
| Advisor tyranny (players just click) | Ideologically biased advice, never optimal advice (§9) |
| Unreadable causality | Reason strings everywhere; Chronicle for arcs (CS-2.2, CH-3) |
| Obstruction/conspiracy reads as a bug | Loud in-fiction signalling; conspiracy visibility rule spelled out in-fiction (CS-5.4, FS-2) |
| Faction 4–6 complexity creep | Hard-scoped to Tomas's faction via data `stage_cap`; the revolt runs on the invasion's simulation, with no war rules of its own (FS-1/FS-3) |
| Chapter pacing (arcs resolve too fast/slow) | Dwell minimums + idle-escalation beats in data, tuned in playtest (CH-5) |
| Art pipeline bottleneck | Category-fallback event art during development; the cast list frozen; AR-2 sign-off rule keeps placeholders out of the release, not out of dev builds |
| A random event or raid ruins a campaign | Fairness rule EV-3 extended to raids (RD-3); only Tomas's stage 6 ends the game, always telegraphed |
| LLM breaks determinism | The kernel validates all model output (BG-4/BG-6); event/chapter prose is authored, never generated |
| Scope creep past the chapter | §2 non-goals; anything not needed by the three arcs waits for the next chapter |
| Model lineup/pricing churn | Model IDs live in one config table, re-checked at implementation time (§8) |
