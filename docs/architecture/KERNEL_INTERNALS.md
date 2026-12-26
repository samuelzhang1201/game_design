# Kernel internals

How the simulation in `scripts/kernel/` is built: its data, its state, its day, its
subsystems and the rules that keep it deterministic. For calling the kernel from
outside, read `KERNEL_INTERFACE.md`. For the data schema and lineage at design level,
read `docs/design/DATA_ARCHITECTURE.md`.

The kernel is `scripts/kernel/`: about 140 files. Its one entry is `Kernel`
(`kernel.gd`), which holds the running campaign and is the only code that writes it
(`KERNEL_INTERFACE.md` §2).

## 1. Shape of the code

- **Systems are static.** Almost every kernel class is a `RefCounted` with
  `static func`s that take `(repo: DataRepository, state: GameState, ...)`. They hold
  no state of their own. Exceptions that are instances: `TickEngine` (holds the
  `ActionSystem`, `SuggestionGenerator`, `EventSystem` and the last month's report),
  `ActionSystem`, `EventSystem`, `SuggestionGenerator`, `StateTx`, `RealmBorders` (the borders of one
  moment, which another thread may hold), and the records
  `GameState`, `Character`, `Faction`, `MilitaryCohort`, `UnitRoster`, `Rng`, `ActionRequest`,
  `TickReport`.
- **One class per file**, `class_name` = the file name in PascalCase.
- **Private is a double underscore.** `__name` is used only by its own class
  (`test_no_private_reach.gd`). A single underscore is older code and means "internal
  by convention".
- **Headless.** Nothing in the kernel touches a Node, a scene, the session or a view class
  (`tests/test_layers.gd`). Art, colours and terrain paint for kernel keys live in
  `scripts/common/art/`.
- **Three layers, and names go downward only**, so whoever changes a rule needs to know only
  what lies under it (`tests/kernel/test_kernel_layers.gd`, which says how a file's layer is
  told):
  1. *Tables*: the rows' classes, their reader, `DataRepository`, and the plain values that
     name neither a table nor the state (`Msg`, `Calendar`, `Answer`).
  2. *State*: `GameState` and its records, which may name each other, and what holds, copies
     and saves them.
  3. *Rules*: what works on the state, up to `TickEngine` and the orders.

  A static function that needs a rule is a rule and stands in a rule's file, not in the
  record's. A record that needs one number of a rule is handed it by its caller. A function
  that only passes a call on, a getter, an interface with one implementation or a signal does
  not take a reference away, it hides it. There is no exception (issue #1536).
- **The rules stand in subjects, and the subjects in an order**: a rule names its own subject and
  those before it (`tests/kernel/test_rule_subjects.gd`, whose list `SUBJECTS` says which file
  stands where; there are no folders for them). Lowest first:

  | Subject | What it is |
  |---|---|
  | plain | values that name no rule, and the letters' store. Each subject writes its own letters into it |
  | land, people, realm | the map and its manors; who there is; money, laws, houses, factions, the realms abroad |
  | force, march | units, their men, stores and pay; the ground, the way, the camps, supply |
  | post | the couriers' ride. What an arriving order does stands with the orders |
  | sight | what the crown sees and knows |
  | battle, siege, regiments | the field; towns; what a regiment does in its day |
  | enemy | what the enemy wants. A battle or a siege is told it, and does not ask |
  | council, orders | the story and the council's affairs; orders and their checks |
  | letters, pages | what gathers the letters for the king; what a page shows |
  | month | the day, the month, the campaign |

  Rules of one subject may name each other. A new rule's file is put in its subject in the test. What
  still names a later subject is the test's list `LEFT`, which only shrinks (issue #1536): what only
  looks into the state moves to the record it reads, a call moves up to its caller, or the caller
  hands the value in.
- **The kernel stops at the regiment.** It keeps regiment-level state (position in
  whole metres, order, counts). Where each figure stands is the 3D map's, derived and
  never saved.

## 2. The data: `DataRepository`

`DataRepository.load_all("res://data")` reads every definition table once at start:

- `data/tables.csv` indexes the CSV tables by scene folder (`army`, `battle`,
  `council`, `economy`, `intel`, `ledger`, `realm`, `screens`, `story`, `world`).
  Each folder has a `balance.csv` of named numbers; read them with `repo.bal(key)`.
  The people of the story and what they may be are objects: `repo.authored_person(id)` is an
  `AuthoredPerson`, `repo.commissions[id]` a `Commission` (who may command, and which arms),
  `repo.seats[code]` a `CouncilSeat`, `repo.traits[code]` a `CharacterTrait`.
  A law is a `LawRule` (`repo.laws[code]`, in the file's order) and what it does a list of
  `LawEffect` (`repo.law_effects`).
  A building is a `BuildingRule` (`repo.manor_buildings[code]`) that carries what it eats and what
  it yields, a manor's chief good a `FocusRule`, an estate a `ManorEstate`, a step of a
  development axis a `DevelopmentTier` and what a tier does a list of `TierEffect`.
  What a good is worth is a `GoodWorth` (`repo.goods_economy_of(code)`), a rate of a war workshop
  a `WorkshopRate`. A faction is a `FactionRule` (`repo.factions[id]`) and a stage it can stand
  at a `FactionStage`; what gives it power, what it asks and what it brings before the council
  are lists of `FactionLeverage`, `FactionDemand` and `FactionBeat`.
  Of the LEDGER, a type of star is a `LedgerType` and a type of thread a `LedgerLinkType`
  (`Ledger.type_row`, `Ledger.link_row`, null for one the tables do not name), an order they offer
  a `LedgerOrder`; the rest are `LedgerLens`, `LedgerCluster`, `LedgerLoop`, `LedgerStaticNode` and
  `LedgerStaticLink`. A flow that a seat of the council runs is a `GovernedFlow`. A tie the story starts with
  is an `AuthoredTie` (`repo.relationships`), a line a minister may say a `TemplateLine`
  (`repo.templates`) and a line past which one worries a `ConcernRule` (`repo.concerns`).
  A fact the story starts with is an `AuthoredFact` (`repo.facts`), a place of the court a
  `Location` in a `Region`, a pose of the talk sheet a `PoseRule` (with `PoseBand` and
  `PoseTrait`), a stance abroad a `StandingBand` and a house's answer to a summons a
  `SummonsAnswer`.
  A matter that comes before the council is a `StoryEvent`, of the month's pool or of the chapter
  (`repo.events_by_id[id]` holds both), and an answer to one an `EventChoice`. Of the chapter, a
  rule of a branch is a `BranchRule`, a way a story can end an `ArcEnding`, what an ended story
  brings an `ArcBeat`, and a full-screen card a `TitleCard`.
  On the road and in the field, a kind of weather is a `WeatherKind`, of hazard a `HazardKind`, of
  rider a `CourierKind`; `Weather`, `Hazards` and `CourierSystem` each give one by `kind_of`, a
  blank one for a kind the table lacks. What a mark on the map takes from supply is a `MarkHazard`,
  what can be learned an `IntelFact`, a regiment's task a `TaskKind`. A town's works in a siege are
  a `TownWorks` and its militia `MilitiaRule`s, an enemy host's way of war an `AiDoctrine`, a term
  prisoners go home on a `PrisonerTerm`, a clause of a parley a `ParleyClause`, a duel's end a
  `DuelFate`.
  Of an army, a band of height is a `HeightTier` (`Elevation.tier_of`), how the ranks eat a
  `MoraleBand`, the word for its training a `TrainingGrade`, a load of its train a `CarryLoad`,
  and what a terrain or a town's works make of an arm's fighting a `FightFactor`. An entry of a
  regiment's menu is a `MenuOrder`, the figures of its piece a `PieceFormation`. Of the WAR ROOM,
  a mark is a `MarkKind`, a stroke of a plan a `StrokeKind`, a good that makes a war works a
  `WorksGood`, and in its folio a section is a `FolioSection`, a drill a `DrillKind`, a piece of
  an arm's kit a `KitPiece`.
  Of a battle, how a round can end is a `RoundTier` (`BattleRounds.tier_of`), a standing order a
  `StanceRule` (`BattleSystem.stance_rule`), an order to a side a `BattleOrderRule`
  (`BattleOrders.rule_of`), a unit's task a `BattleTaskKind`, its tactic a `TacticRule`, which
  holds what it is worth against each other one. What an arm makes of one it meets is a
  `FightFactor` too (`FightFactor.of_arm`). Something that happens in a battle is a
  `BattleEventRule`, an answer to it a `BattleChoice`; a `FormationRule` is only what an older
  save may name. Where a figure of a tactic's block stands is a `BlockPlace` (`repo.places_of`),
  a host the raider raises a `RaidHost` (`HostMind.row_of`, which makes the rebels' from `GameState.revolt`).
  How a figure of the map is drawn, an arm's and a courier's, is a `FigureArt`
  (`repo.figure_art`, `repo.courier_figure`), where it may stop, start and turn an `ArmGait`; the
  3D map alone reads the two. So it is with the map's own tables: a settlement's marker is a
  `SettlementDot`, a type of building a `HouseKind` (`repo.house_kind`), the skirt round its foot
  a `HouseApron`, how far a fire keeps from it a `FireRoom`; a ground up close is a `GroundKind`,
  its blades at one distance a `SwardLevel`, a species of the woods a `TreeSpecies`, the clip a
  figure plays in a situation a `FigureClip` (`Map3DAnimator.pick`). `repo.map3d_bake` is numbers
  by key.
  A manor's cell holds a `ManorPlace` (`repo.manor`), a world a campaign can open on is a
  `MapPack` (`repo.pack()`, the loaded one), what its towns and markets sell a `TradeDeal`. A
  field the world ledger can move is a `WorldField` (`WorldField.schema_for`), a claim nobody
  believes a `WorldRule`, what a commoner and a noble are worth under arms a `SoldierQuality`.
  Of the screens, a heading of a card is a `ManorCardSection` or a `FactCardSection`, the name
  and glyph of a resource a `ResourceName`, how a role's letters are set a `FontRole`, a step of
  the title's entrance an `EntranceStep`, and how much a machine draws a `GraphicsTier`
  (`Map3DQuality.row`).
- `data/maps/<id>/` is the map pack: provinces, burgs, kingdoms, manor cells, roads,
  elevation, the starting border. Towns, provinces, kingdoms and arms are objects
  (`repo.burgs[code]` is a `Burg`, `repo.provinces[code]` a `Province`,
  `repo.kingdoms[code]` a `Kingdom`, `repo.arms[code]` an `Arm`), and so are a good (`GoodKind`), what a market holds
  (`MarketGood`) and a town makes (`TownOutput`), a kind of ground (`Biome`), a thing of note
  (`MapMarker`), a zone the world opens with something amiss on (`HazardZone`), a people
  (`Culture`) and a faith (`Religion`); `repo.market_towns` and `repo.pack_stances` are lookups.
  A regiment the pack opens with is an `OpeningRegiment` (`repo.opening_regiments`), read by `ArmySplit`
  alone. The geometry (`repo.routes`, `repo.rivers`, coasts, borders, cells) is dictionaries.
- `repo.resolve_realm(slot)` binds `player_realm`, `raider_realm`, `neighbor_realm`,
  `empire_realm`, `rebel_realm` to the pack's kingdoms. Authored text never names a kingdom.
- The rebels' realm is a kingdom of the pack that holds no land until a revolt gives it some. So a
  list of realms that a player or the model meets is made from `MapOwnership.realms_in_play` (it
  holds a province or has a host) or `RealmBorders.realms` (it has a border), never from
  `repo.kingdoms`; `tests/map3d/test_realms_in_play.gd` holds every such list, and the few scripts
  that may go over all kingdoms. It is no foreign court, with land or without: `ForeignCourts.ensure`.
- Design values live in `data/`, never in code (invariant 13).

`DataRepository` holds the tables and the lookups; `DataCsv` reads the files and the
index, and `DataLoad`'s five steps fill the repository in `_load`'s order (court and
story; cards and ground; laws and the LEDGER; intelligence and battle; army and world).
`MapPackLoader.load_map(repo, id)` loads a map pack into it, after the definition tables
and again whenever the pack changes (a save of another pack).

**A row that is a class.** The class holds what the tables say of one thing, whichever file
each column is in, and answers what its readers would work out from it (`Burg.works`). Its
`static func of(line: CsvLine)` builds it while the file is read (`DataCsv.read_lines`):

- Each getter of `CsvLine` converts and checks one cell. A missing column or a wrong cell
  ends the loading: the line keeps the file, the row and the column in its own `error`, and
  `DataCsv.read_lines` hands it on to `DataRepository.last_error`.
- The object is made once and never written again. It is not a `StateRecord`: it has no
  `edit_of` and no saved form, and a thread may read it. What changes in play is the state's
  (`MapOwnership`, `WorldLedger`).
- Fields only some of the things have are a member class, null for the rest
  (`ArmRule.hire`: an arm nobody can recruit has none).
- What the pack says and what the game says of the same thing are two classes, because a
  campaign on another pack changes only the first: `repo.arms[arm]` is what the pack's
  soldiers are, `repo.arm_rules[arm]` (`ArmRule`) how the game treats them.
- A reference to another row stays its code. An unknown code gives null from the table's
  `get`, and the code itself from `repo.burg_label`, `province_label` and `realm_label`.
- A column no code asks for is a note to whoever writes the table; it is not kept.
- A row whose text the translation table mirrors extends `WordedRow`. It gets its line's key
  from `DataRepository.key_words`, by properties named as the key columns of the table's
  `MirroredTable` (a row of the manifest), and hands a cell on as a message (`ActionRule.named`).

A test that changes a row changes its own: `SuiteData.repo()` copies the objects too.

The repository is read-only during play, but for `derived_cache`: what the rules work out
from the tables, filled on first use (§4.1). Tests skip it when they hash or copy a repository.

## 3. The state: `GameState`

One object, about 95 fields. A new reign comes from `CampaignFactory.new_campaign(repo,
seed)`; a save from `GameState.from_dict`. The principle is **overlay**: the state holds
only what differs from the map pack, plus a log for each kind of change.

### 3.1 Field groups

| Group | Fields |
|---|---|
| Clock and randomness | `tick` (month), `day` (1..30), `rng`, `resume_speed`, `day_resolution` (the day in progress) |
| Realm numbers | `metrics` (treasury, strategic, grain, lord pools, tax, legitimacy, unrest, ...; keys from `GameState.default_metrics`), `purse_month` (what moved each purse since the month began) |
| People | `characters` (id → `Character`), `council`, `relationships`, `knowledge`, `source_trust`, `claims`, `agent_memory`, `player_setup`, `king_state`, `current_location` |
| Events and promises | `event_state`, `pending_event`, `cooldowns`, `promises`, `recent_outcomes` |
| The council's advice and quarrels | `advice` (order → the tick it was last proposed), `council_phase_kept` (the phase of the council's help the king keeps, `""` when it follows the months), `debate` (the `CouncilDebate` that waits for the king's ruling, or null), `inquiry` (the `Inquiry` the Spymaster is at, or null), `month_report` (the last month closed, a `TickReport`, or null), `heard_ids` and `heard_all` (who has been heard on its matters) |
| Factions | `factions` (id → `Faction`), `revolt` (the `Revolt` of the faction in arms, or how its war ended; null while there has been none) |
| The chapter's stories | `arcs` (arc id → `ChapterArc`) |
| Territory | `province_owner` + `territory_log`, `occupations`, `town_losses`, `town_takes` |
| World ledger | `world` + `world_log` (paths from `world_schema.csv`) |
| Manors and economy | `manor_owner`, `manor_province`, `manor_buildings`, `province_road` (province → the tick its road was built), `manor_works`, `manor_focus`, `manor_log`, `houses` (family → `HouseBook`), `aids_asked` (the custom occasions the houses have given an aid for this reign), `aids_outside` (the months of the aids asked outside custom), `workshop_rate`, `idle_buildings`, `closed_routes`, `factor_stock` (pool → the gold's worth the factor holds of what the crown sold him), `wealth_tiers`, `town_stock` |
| Credit and abroad | `loans` + `loan_next_id` (the crown's open loans), `realms` (kingdom → `ForeignRealm`) |
| Governance | `governors`, `skims`, `caught`, `records` |
| Laws and development | `law_decree`, `law_in_force`, `law_cooldown`, `development`, `development_log` |
| Armies (records) | `army_roster` (every realm's units: what they are), `regiments` (the crown's records: where, order, stance, supplies), `foes` (the records of those at war with the crown: raiders, their garrisons the crown has met (`Sight.meet`), and rebels while there is a revolt), `ai_hosts`, `town_seat`, `army_groups` (+ id, log) |
| Personnel | `military_cohorts`, `military_rosters`, `military_events`, `military_migration`, `recruitment_projects`, `prisoner_batches`, `prisoner_events`, `prisoner_proposals`, `unit_prize_gold` |
| Battles and sieges | `battles`, `battle_aliases`, `battle_orders`, `battle_events`, `battle_records`, `unit_tasks`, `army_tasks` (+ id), `sieges` (+ id), `foe_next_id` |
| Supply and conduct | `supply_lines`, `forage_stripped`, `grievance`, `conduct_marks`, `hazards`, `hazards_seeded` |
| Knowledge of the enemy | `sightings`, `scout_log` |
| Couriers and letters | `couriers` (+ id), `missives` (+ id), `missives_seen_id` |
| War room | `war_drafts`, `war_plans` |
| Not saved | `hazards_rev`, `contact_refused`, `military_index`, `loaded_save_version` |

### 3.2 Save format

`to_dict()` is the save (invariant 7): one JSON file, sorted keys, floats as `"f"` + 16
hex digits. `SAVE_VERSION` stands in `game_state.gd` with what each version changed. `from_dict` migrates older saves: missing fields get
defaults, a main-v7 military ledger waits, marked `import_main_v7` in `military_migration`,
until `MilitaryBootstrap` has checked its counts, and removed body-layer keys are dropped. What only the data tables can fill, `load_campaign` adds
once the state has loaded: each system's `ensure(data, state)` seeds what the save lacks
(a new row of `data/intel/facts.csv`: `KnowledgeBase.ensure`) and leaves what it holds.
`PrisonerSystem.close_dead` closes the batch of a captive who died and is still held.

In memory the structure is free, as long as `to_dict` / `from_dict` round-trip
bit-exact. Some tables are typed (section 4); the rest are dictionaries and arrays.

### 3.3 Copies

`GameState.copy()` duplicates every container of plain data, clones every `Character`, every
`Faction` and `rng`, and gives the copy its own tables of the same records
(`GameState.RECORDS`). A record two states hold is never written again: whoever writes takes
a clone (`StateRecord`, section 4). Unsaved caches start empty, the `StateCache` included.

## 4. Typed records and indexes

| Record | File | Held in | Notes |
|---|---|---|---|
| `Character` | `character.gd` | `characters` | attributes, skills, ideology, traits, opinion + `opinion_log` |
| `Faction` | `faction.gd` | `factions` | who leads it (read it through `FactionSystem.leader_of`), stage, members (`Faction.Member`: commitment, hidden, joined month), who left by the story's word, what the king has heard, `history`. Written by `FactionSystem`. Power and cohesion are not in it: `FactionCourse.power_of` and `cohesion_of` work them out. |
| `Tie` | `tie.gd` | `relationships` | what one person feels for another: type, sentiment, the baseline it heals toward, and its `log` (`Change.Entry`: month, change, reason). One each way at most. A `StateRecord`, found and changed through `RelationshipGraph`; `CourtTies` makes the ones that form by themselves. |
| `ChapterArc`, `ArcMove` | `chapter_arc.gd`, `arc_move.gd` | `arcs` | how one of the chapter's stories stands: the `stage` it has come to as far as the king knows, its `moves` (`ArcMove`: the month, the scene he answered and his answer, the stage it brought, or the reason where no answer did), how it ended, in which month and why, and the months an ending that has to last has held. The month a stage began is its move's (`stage_tick`). `StateRecord`s, written by `ChapterArcs`. Whether the chapter is over is not in it: `ChapterArcs.over` asks. |
| `Unit`, `Unit.Part` | `unit.gd` | `army_roster` | one unit of a kingdom's army, keyed by its code: what it IS (realm, home province, name, where the pack places it, its men by arm, whether it is a fleet or the royal household, the regiment it was split from, the town it camps by), the pack rows its men came from (`Unit.Part`, sometimes saved: a save from before they were kept has none, and `ArmySplit.saved_sources` rebuilds them), and for a unit split or raised later its `organization_*` fields and a militia's `figure`. Where it stands and what it does now is its `Regiment`. A `StateRecord`, made by `ArmySplit` at the campaign's start and by the reorganizations, the recruits and the militia; read through `Units.row` (null for none), written after `Unit.edit_of`. Each field is saved as what it is; an old save's text (`"650"`, `"1"`, `"1314.160"`) is read as the field's type. |
| `MilitaryCohort` | `military_cohort.gd` | `military_cohorts` | people enlisted together: one origin (province + rural/urban field), one identity, one unit. Counts `fit + wounded + captured_current + dead + released == initial`. Optional saved keys tracked: `person_id` (`has_person()`), `civilian_promises`. A `StateRecord`. Replaced, never edited in place. |
| `UnitRoster` | `unit_roster.gd` | `military_rosters` | a unit's cohort ids, commander, commander's cohort, living cap, appointment history, vacancy reason. A `StateRecord`, edited in place through its methods. |
| `PersonnelReceipt` | `personnel_receipt.gd` | `military_events` | that a change of the men was made: the digest of its request, its reason, the men it moved (`MenMove.OfCohort`) and, for a battle's round, what each unit lost. `PersonnelReceipt.file` writes one, `repeated` answers a request met again (null for a new one). A `StateRecord`, made once and never written. A repeat is told that it is done; only a round's gets its losses again, for the battle's letter. |
| `PrisonerBatch` | `prisoner_batch.gd` | `prisoner_batches`; frozen in a proposal; as rows in a battle's record (`BattleRecord.Custody`) | captives of one cohort in one holder's hands since one capture: who holds them, who took them and in which battle, how many are left, who of them is named, how many are wounded, how many went home. The men themselves stay in their cohort. `PrisonerBatch.Selection` is some of them, whom an agreement sends home. A `StateRecord`, written by `PrisonerSystem` after `PrisonerBatch.edit_of`. |
| `CustodyEvent` | `custody_event.gd` | `prisoner_events` | that captives were taken, passed on or sent home: the digest of the request, the batches it touched and, for a holder that could guard no more, the `Handover` (from whom, to whom, how many went free, how many changed hands). A `StateRecord`, made once and never written; a repeat is told that it is done. A holder with no captives files none. |
| `PrisonerProposal` | `prisoner_proposal.gd` | `prisoner_proposals` | an agreement about captives that one realm has put to others: what is asked for (`Terms`), the custody it was agreed on (`Custody`, `Holder`), who agreed, the captives' worth (`Valuation`, a ransom's alone), what was done (`Settlement`, `Payment`, `Freed`), its letters and what they have told the king (`Letters`, `Offer`, `Fulfillment`), and the crown's paid orders about it (`Paid`). A `StateRecord`; `PrisonerDisposition` writes the agreement, `PrisonerCommunications` its letters, after `PrisonerProposal.edit_of`. A letter in a courier's bag says only which proposal and which leg it is. |
| `RecruitmentProject` | `recruitment_project.gd` | `recruitment_projects` | a levy the crown has paid for: the order (`Request`), the price it was given at (`Quote`), its cohorts, the days worked, why it waits or was ended, who stood in its regiments as it joined (`People`), the payment and the order's receipt. A `StateRecord`, edited in place through its methods. What the save says twice (`unit_code`, `equipment`, `build_days`, `commander_id`, `result`) is written from the request and the quote. |
| `Siege` | `siege.gd` | `sieges` | one besieged town: its sides (town, attacker, defender, hosts, the crown's units), its figures (days, integrity, the assault flags), the defence it raised, the men's plan and its `history` (`Siege.Line`), the bombardment, the blockade's `entries` (`Siege.Entry`) and `stores`. A `StateRecord`, edited in place through its methods; the flags are `bool`. |
| `Occupation` | `occupation.gd` | `occupations` | one occupied town, either side's: occupier, who held it before, the house the manors went to, the host that holds it, the taker in words, the day, and each manor's house before. A `StateRecord`; only its holding host changes (`hand_to`). |
| `TownWall` | `town_wall.gd` | `town_walls` | the wall the crown has paid for round one town: the day it was ordered, the days it takes, the days `done` and the day it was `built` (0 while in building). A `StateRecord`, begun and worked on by `TownWalls`, which also answers what a town is defended by. |
| `TownTake`, `TownTake.Loss` | `town_take.gd` | `town_losses`, `town_takes` | the keys that make a town lost cost the crown once (town, host, day) and a town taken pay it once (town, the occupation's day). `StateRecord`s in a list, made once and never written. |
| `HostMind` | `host_mind.gd` | `ai_hosts` | the mind of a host at war with the crown, a raider's or the rebels': its mode and target, `think_day`, `plunder`, the `parent` of a garrison, its `deployment` before a town (`HostMind.Deployment`) and `siege_id`, what it has `raided` (`HostMind.Raid`), its truce and war-beat days, and how often it came home to set out again (`returns`). A `StateRecord`, edited in place through its methods. Every question about a host starts here: its codes, columns, row, role and doctrine, its home, and its change of mode (`set_mode`). The keys an old save kept on a mind stay in `extra` until `SiegeOpening.migrate` takes them. |
| `Regiment` | `regiment.gd` | `regiments`, `foes` | one regiment in the field, the crown's or a foe's, one class for both tables: its men, stores, training, point, order and stance, and its parts: `camp_state` (`Regiment.Camp`), `gait` (`Regiment.Gait`), and the flat groups `march`, `tie` (`Regiment.BattleTie`), `provisions` (with its flat `month`), `desertion` (`Regiment.Deserters`) and `house_service`, which write their keys into the regiment's own row; the groups are always there. The parts with fixed keys are classes, null when there is none: `hold_after`, the march's `departure` and `arrival_told`, the tie's `charge`, the service's `service` and `pay_days`, the camp's `site`. A field saved only sometimes is saved when it is not at rest; where its value at rest would be a real one, the value at rest never occurs (`order_id` and the other order ids, `facing_deg`, `free_days` and `cut_off` are -1 for none, `supply_fed` is `Provisions.UNFED`), and a reader compares with it instead of asking `holds`. Read with `Regiment.of` (null for none), `r.march.halted_by`; assign after `Regiment.edit_of`. |
| `SupplyLine` | `supply_line.gd` | `supply_lines` | one regiment's supply line, keyed by its code: its town, rate and state, the courier's order id and the day its wagons arrive, where and by whom its road was cut, the thousandths it carries, the month's figures, and a `pending` point (`SupplyLine.Point`, null when none) ordered while it runs. Every field but `pending` is saved always, so a line's save holds every key. Read with `SupplyLines.line` (null for none), `town_of`, `state_of`; assign after `SupplyLine.edit_of`. |
| `ArmyGroup` | `army_group.gd` | `army_groups` | an army of the crown's, a selection group: its name, its regiments and when it was formed. A `StateRecord`, written by `ArmyGroups`. |
| `Hazard` | `hazard.gd` | `hazards` | trouble laid over some cells for a while: its kind, its label, the `cells`, the month it begins and the month it is over by (-1 for one with no end), and what laid it. A `StateRecord`, laid by `Hazards.add`, kept after it has ended. |
| `TownStock` | `town_stock.gd` | `town_stock`; a month's goods by town (`TownStores.month_inflow`) | strategic goods by whose they are: `crown`, `lord`, `house`; `held(pool)` where the pool is data. A `StateRecord`, written by `TownStores` after `TownStock.edit_of`. |
| `ManorWork` | `manor_work.gd` | `manor_works` | one building going up on a manor: the manor, the building, the day it was begun, the days it takes and what is `done` (`NOT_STEPPED` until its first day was settled). A `StateRecord` in one list, found and written through `ManorBuildings`. The save keeps the works by manor, so their order says something on one manor and nothing across two. |
| `Sighting` | `sighting.gd` | `sightings` | one ghost of the crown's fog: the unit or host, where it was, the day, the source and the estimate of its men. A `StateRecord`; a newer one replaces it, never edited in place. |
| `KnownFact` | `known_fact.gd` | `knowledge` | one fact by its code: its kind, the `Statement` it holds, who planted it, and who knows it with how firmly each holds it (`credibility`). `KnowledgeBase` finds, adds and teaches them. |
| `Claim` | `claim.gd` | `claims` | a `Statement` one person made to another: how far it was believed, the fact it became for the listener and how it was reckoned. `ClaimLedger` records and settles them; `Claim.Reckoning` is what the month's report is told. |
| `Statement` | `statement.gd` | a `KnownFact`'s and a `Claim`'s `said`, its keys in their rows | something that can be said of the realm: what it is about, whom, the words, its size, and whether it is true. |
| `SourceTrust` | `source_trust.gd` | `source_trust` | how much one person's word is worth to another, 0..100, with the log of what moved it. |
| `AgentMemory` | `agent_memory.gd` | `agent_memory` | what one person remembers being told: the last `Exchange`s in their hearing. Its row in the save is the list of them (`save_all`, `load_all`). |
| `ScoutedOn` | `scouted_on.gd` | `scout_log` | the day a foe was last touched and the day it was last in the scouts' sight, −1 for never. Taken with `ScoutedOn.edit_of`. |
| `HouseBook` | `house_book.gd` | `houses` | what stands between the crown and one house: its purse, the dues it owes, its memory, the days a foe has stood in its undefended land, its log and, once it was called, the last `Summons` with its answer. Read with `HouseBook.of`, written on `HouseBook.edit_of`. |
| `ForeignRealm` | `foreign_realm.gd` | `realms` | how one foreign realm stands toward the crown: its standing and band, the day its host last crossed, the months of the crown's gifts, the `Tribute` agreed to (null for none), the `PaidRow` of months paid in full, and its log. Read with `ForeignRealm.of`, written on `ForeignRealm.edit_of`. |
| `MenMove` | `men_move.gd` | the `moves` of a `PersonnelReceipt`; as rows in a surrender's hand-over | so many men going from one condition to another: `OfUnit` (a unit's, `MilitaryRoster.transfer_units`) or `OfCohort` (one cohort's, `MilitaryRoster.transition`). |
| `WarPlans` | `war_plans.gd` | `war_plans` (one record) | the player's paper on the plotting table: `pieces` (`WarPlans.Piece`: arm, heads, side, place, facing), `strokes` (`WarPlans.Stroke`: kind, colour, points), the last number given, and `rev`, the key of the room's caches. A `StateRecord`, edited in place through its methods; no kernel rule reads it. |
| `WarDraft` | `war_draft.gd` | `war_drafts` | an order pencilled for one regiment: a march or a halt, its waypoints, load and supply town, the `WarDraft.Hold` it takes and the front it was pencilled for, and why the last seal refused it. `WarDrafts.orders_of` says which real orders it stands for. A `StateRecord`. |
| `OrderOutcome` | `order_outcome.gd` | `recent_outcomes`; as rows in the receipts of paid orders | what an order did, or why it did nothing: `effects`, the order's name, `drift` (what the council thinks of it). The month's laws and development file theirs the same way. `OfEvent` answers a council's choice. |
| `PendingEvent` | `pending_event.gd` | `pending_event` (one record, `null` when nothing waits, saved as `{}`) | the event that waits before the crown: its id, its title's key, its voice, the `choices` it was opened with (`PendingEvent.Choice`: id, label) and the `note` said before its scene. A `StateRecord`, opened by `EventSystem` and not written after. |
| `King` | `king.gd` | `king_state` | where the king is and where he is bound, whom he rides with, the battle reports he has and what his battles have not told him yet. Always there; a save from before he had a place reads as one who is not placed (`is_placed`), and `KingSystem.ensure` puts him in his capital. |
| `Courier` | `courier.gd` | `couriers` | one rider on the road: his kind, whom he rides to, where he is and where he is bound, the road ahead, the days ridden and the `orders` he carries. His id is the number of his orders: of two the higher is the newer. Taken with `Courier.edit_of`; `CourierSystem` sends him and rides him, `CourierArrivals` delivers for him. |
| `CourierOrder` | `courier_order.gd` | a `Courier`'s `orders` | one thing he carries. An order that needs no more than its name is this class; the others are `March`, `Stance`, `Supply`, `Carry`, `Decree`, `Summons`, `SiegePlan`, `Assault`, `Report`, `Letter`, and the three warrants (`BattleWarrant`, `UnitWarrant`, `AreaWarrant`), which name what is kept elsewhere in the state. `of_row` makes a saved row its own kind again. |
| `Missive` | `missive.gd` | `missives` | one letter: its kind, its column, its day, what it is about (`subject`, a `MapTarget`), its title, its `facts` and the `orders` it offers. A fact is an `Exact` number, an `Audited` one with the governor's claim, a `Span` between two, or `Said` in words, and its `told()` is what the screens print. A fact with no label is a sentence, printed alone. Three parts are null but in the letters they are of: `bond` (`Terms`), `supply` (`SupplyNews`), `battle` (`Fought`). Taken with `Missive.edit_of`; `MissiveLog` files it. |
| `BattleOrder` | `battle_order.gd` | `battle_orders` | a warrant for one side of a battle: what was asked (`Request`), the reward kept for it, how it stands and what came of it (`Result`; for a surrender its `Handoff`: who took whom). `Remap` is there when two battles became one while it rode. Kept after its battle, so a repeated request spends nothing. `BattleOrders` issues and delivers it. |
| `UnitTasks` | `unit_tasks.gd` | `unit_tasks` | what one regiment or foe was told to do in its battles: every `UnitTask` by its request's id, which of them it acts on, and the numbers by which one that comes late is set aside. Taken with `UnitTasks.edit_of`; `BattleTaskSystem` gives, delivers and follows them. |
| `UnitTask` | `unit_task.gd` | a `UnitTasks`' `orders` | one task: its `Request`, how it stands, its history (`Step`). Null until the task has them: how far a `Pursuit` has gone, the way to a foe's `Flank`, the `Track` of a foe out of battle, the foes in the way (`Obstruction`). |
| `ArmyTask` | `army_task.gd` | `army_tasks` | an area task: its `Revision`s in the order they were given (the last is what it is now; a recall is one too), each unit's `Member` (which revision reached it, how far its travel has got) and the requests that made it. An older save's task is read into the same shape. `ArmyTasks` previews, issues, delivers and steps it. |
| `Change.Entry` | `change.gd` | `world_log`, `territory_log`, `manor_log`, `development_log`, `army_group_log`; a `Character`'s `opinion_log` and `attribute_log`; a `Tie`'s `log` | a line of a log: the month, `delta` and `reason`, and where the log follows more than one thing what it is `about`, the `kind` of change, what it was and became (`from`, `to`) and its `source`. Every log is an `Array[Change.Entry]`; `ChangeLog` (`change_log.gd`) adds a line, cuts a log to its newest, finds the last line about a thing and reads an older save's. A line is never written again. |
| `CouncilDebate` | `council_debate.gd` | `debate` (one record, `null` when none stands, saved as `{}`) | two ministers fallen out over what the king did: who favours it and who opposes it, the order and its name, the axis that divides them, the day it broke out. A `StateRecord`, opened and taken off by `CouncilDebates` and not written between. |
| `Inquiry` | `inquiry.gd` | `inquiry` (one record, `null` when there is none, saved as `{}`) | the person the Spymaster is looking into and the day his letter is due. A `StateRecord`, opened and taken off by `Inquiries` and not written between; the dice are thrown as the letter is written, so nothing of the answer is in a save. |
| `Revolt` | `revolt.gd` | `revolt` (one record, `null` when there has been none, and then not in the save) | the faction in arms, the realm and the host its land and regiments go under, the day, the houses, the town they muster at, and once it is over the day, the verdict and why. A `StateRecord`, written by `Revolts` alone. Its land and its columns are not in it: `province_owner` and `foes` say so. |
| `Effect` | `effect.gd` | the `effects` of an outcome; the lines of `TickReport` | one thing done, and its `reason`. `Change` (`change.gd`) moved a number, `delta`: `OfMetric`, `OfOpinion`, `OfAttribute`, `OfRelationship`, `OfCommitment`, `OfWorld`, and `DevelopmentSystem.Step`. The rest moved none: `Note`, `OfMen`, `EventEffects.LawSet`, `Effect.Deed`. `line(data)` is what the ledger prints of it. |
| `Obligation` | `obligation.gd` | the base of `CrownLoan` and `RoyalPromise` | what the crown owes somebody by a month: to whom, since when, until when, and whether it is open, kept or broken. |
| `CrownLoan`, `CrownLoan.Security` | `crown_loan.gd` | `loans` | an `Obligation` in gold: the sum and its repayment, what the crown pledged for it (a manor or a town's revenue), the month its lender last wrote of, and, once it is broken, what is left of it. A `StateRecord`; `CrownLoan.of` (null for none), `owed()`; written by `CrownLoans` after `CrownLoan.edit_of`. A security is compared with `same_as`. |
| `RoyalPromise` | `royal_promise.gd` | `promises`; `TickReport.promise_events` | an `Obligation` to give an order: the order's code. A `StateRecord`, changed only by `RoyalPromise.settle`. |
| `CaughtSkim` | `caught_skim.gd` | `caught` | once that an audit caught a man skimming: who, the flow, the day, the gold. A `StateRecord`, made once and never written; the save keeps them by man. |
| `LawVersion` | `law_version.gd` | a regiment's `received_laws`; the base of `LawDecree` and the content of `LawsHeld` | a law as somebody follows it: its value and the number of the decree that brought it. A `StateRecord`; a newer one replaces it. |
| `LawDecree` | `law_decree.gd` | `law_decree` | a `LawVersion` as the crown decreed it: the day, and the places its couriers set out for. Written by `LawSystem.seed`, by `LawDecrees` and by `LawDecree.send`. |
| `LawsHeld` | `laws_held.gd` | `law_in_force` | the laws one place or unit follows, each a `LawVersion` by the law's code; `at` (null for none) and `follow`. A `StateRecord` whose row in the save is the laws themselves. |
| `EventState` | `event_state.gd` | `event_state` (one record) | what the story remembers: the beats that wait for their month (`EventState.Beat`), its flags, the cooldowns, the events that come once, the months since the last, when each order was last given, and the bond's `reckoning` (`EventState.Reckoning`, null until its month has opened). A `StateRecord`, written through its methods after `EventState.edit_of`. |
| `DayResolution` | `day_resolution.gd` | `day_resolution` (one record, `null` between days, saved as `{}`) | the day under way (section 5): its cursor, what it waits on, the regiments on the march (`DayColumn`), what the king may still travel and its `journal`. A `StateRecord`, written by `TickEngine` and `KingSystem` after `DayResolution.edit_of`. A saved day this build cannot read keeps its row untouched, and `refusal` says why. |
| `MilitaryMigration` | `military_migration.gd` | `military_migration` (one record, `null` while the army has no people yet, saved as `{}`) | how the army came to be people: enlisted as the reign began or taken over from an older save (where its men were found to come from, what did not add up), which regiments were divided to keep the living cap, and which siege figures were moved. `import_main_v7` is the ledger of a version-7 save until it is taken over, `import_evidence` after. A `StateRecord`, written after `MilitaryMigration.edit_of` by `MilitaryBootstrap`, `MilitaryReorganization` and `SiegeOpening.migrate`. |
| `DayColumn` | `day_column.gd` | `DayResolution.march_entries` | a `Regiment` as the day's movement phase found it, with what it may walk today and has walked: it keeps to the order it set out with. Written by `ArmyMarch.march_day_saved` as it walks. |
| `DayJournal`, `DayStart` | `day_journal.gd`, `day_start.gd` | `DayResolution.journal`; the reply to a day that ended | what each phase of the day did, by phase, and where the day began (the date, the next letter, how far each work was). The rows in the journal's lists belong to whoever makes them. |
| `TickReport` | `tick_report.gd` | `month_report` (one record, `null` before a month closes, saved as `{}`); `Kernel.current_report` is the same object | what the last month settled and put before the crown: the purses' lines, the changes, the council's `concerns` and `suggestions` as the month closed (worked out again when they are said, from the month's `income`), the promises broken or kept, the event it opened. A `StateRecord`, filled by the month turn and not written after. |
| `PurseMonth` | `purse_month.gd` | `purse_month`; `TickReport.purses` | what one of the six purses gained and paid since the month began: `lines` (a `Change.OfMetric` a reason, summed) and, apart, `ordered`, what the king's own orders and answers moved. A `StateRecord`, written by `Purses`. |
| `Rng` | `rng.gd` | `rng` | the one seeded stream |

**A purse moves through `Purses` alone** (`purses.gd`): the crown's `treasury`, `strategic` and
`grain`, the king's house's `lord_gold`, `lord_strategic` and `lord_civil`. `Purses.move` and
`Purses.put` change the figure and count the move under its reason, so over a month a purse at
the start plus its lines is the purse at the end; `tools/random_reign.gd` holds every reign to
it, and `tests/kernel/test_purses.gd` an army's months. A reason that comes back every day is a
message without the day's figures, or the month has a line a day. The last piece of the month's
settlement hands the lines to `TickReport.purses` and the count begins again. The founding of a
campaign is no move.

**`StateRecord`** (`state_record.gd`) is the base of a record in the state. A class names its
saved fields in two lists, `_always` (in every save) and `_sometimes` (saved only when not
at the value an untouched record has, or when `_hold` says so); `to_dict`, `read`, `clone`,
`fingerprint` and the keys it does not know (`extra`) come from the base. To put
one into the state:

1. The class extends `StateRecord`: typed fields, the two lists, and the methods that read
   or change it. `static func from_dict` and a typed `clone` are two lines each
   (`unit_roster.gd`). A field is saved as what it is: a flag as true or false, a number
   as a number. `read` also takes an old save's spelling of it (a flag as 0 or 1, or "0" or
   "1"; a number as text), as the type of the field. A saved form that is a different
   shape (`WarPlans.Stroke`'s points as pairs) is turned in `to_dict` and `read`, around
   `super`.
2. The field in `GameState` is typed (`Dictionary[String, Siege]`, `Array[Battle]`, or one
   record) and named in `GameState.RECORDS`. That makes `copy`, `fingerprints` and `StateTx`
   handle it. `GameState.to_dict` writes it with `StateRecord.save_table` / `save_list`
   (inside `encode_values` where the table was encoded before), `from_dict` reads it with
   `load_table` / `load_list` into the empty typed container; a field that is one record
   uses its own `to_dict` and `read`.
3. A field may be assigned by whoever took the record with `edit` (or the class's `edit_of`,
   which touches it), and by nobody else; a method of the record's own that writes calls
   `touch()` first. The caller takes the record with `StateRecord.edit(table, key)` (`edit_at` for a list, `to_write()` for
   a field that is one record), which the class wraps once with its type (`UnitRoster.edit_of`). It clones a shared record the first
   time, puts the clone in the table and hands out that one afterwards. A variable read
   before the edit still holds the old record.
4. A field may hold a record, a typed array or a typed dictionary of records (a part). It is
   saved and cloned with its owner, and written by the owner's methods, after the owner's
   `touch()`. A part that is null at rest needs `_new_part`.
   A *flat part* is a part whose keys lie in its owner's row instead of under a key of its
   own, for a group of fields the save keeps flat (`_flat()` names its fields; the part's own
   `_always` / `_sometimes` are its row keys). The class makes it with the record (Regiment's
   groups), or leaves it null until the row holds any of its keys. A key claimed twice, by the owner and a flat part or by two flat
   parts, is an error when the class's plan is made (`clashes()`; `test_state_record.gd`
   checks every kernel record). How the save lies decides only `to_dict` and `read`, never
   which class a field belongs to.
5. Look for what read the table as plain data: `table.hash()` now sees only which records are
   in it, so a cache key adds `StateRecord.revision_of(table)` (`revision_of_list` for a
   list), `==` compares identity, and `duplicate(true)` copies the table and not the records
   in it.

`touch()` on a shared record is an error, and in the test suite (`StateRecord.on_shared_write`)
it fails the test. There a transaction that ends also compares every record it shared with how
it began, which finds a field set from outside or without a `touch()`.

A `Battle` (`battle.gd`) is a record in the list `battles`. Whoever writes one takes it with
`Battle.edit_of` (or `edit_all`, for every battle), a reader takes `battle_of` or
`battle_by_id`; each is null when there is no such battle. A variable taken before a
transaction committed battles still holds the old one. What a side has is a `Battle.Side`,
`att` and `def` (`side(which)` and `opposite(which)` where the side is a value): its units,
its `Battle.Order` (null before one), commander and nominee, `Battle.Formation` (null before
it was drawn up), inspiration and the
units it brought (null while none is counted: a side that brought nobody is real). What is
kept by a unit's code stays a table. The other groups (`ground`, `conduct`, `talk`, `flight`,
`happenings`, `book`) are flat parts and always there; `spot`, the place of a battle, is null
when the save names none. `conduct.tactics` is null until the choice was offered; `chosen()`
reads it. An older save keeps a side's things by side under keys of their own;
`Battle.by_side` turns them round as a row is read.

What was said before blows is `talk`, both null until there is something to say: `parley`, the
`ParleyTerms` frozen at contact (each side's `LawVersion` and `ParleyTerms.Term` per clause,
what they agreed, a `Split` for what they did not, and the units bound), and `rites`, a
`BattleRite` (the king's waiting `Choice`, the day's `Duel` once it is settled, and the
`KingsRite` he did, saved only when he did one). `conduct.hint` is a
`Battle.Hint`. `pending_decision` and the report's lines keep a choice and a duel as plain rows.

A round drawn and priced but not yet written is the battle's `pending_round`, a `PendingRound`
(null between rounds): its fights are `LinePair`s and each unit's action a `UnitAction`, so
that a retry applies the same round. The day's `round` event keeps them as plain rows.

A battle's check for an event on a day is a `BattleEvent` in the table `battle_events`, under
its token: whom it is about, who answers it, what was chosen and its `Receipt`; a day that
brought none has `event_id` "". What the events did to the battle is in `happenings`: a
`Battle.Check` per day, the `Battle.Modifier`s (the king's rite leaves its own there) and the `Battle.Arrival`s. A day's `battle_event`
row keeps the receipt as a plain row.

`book` is what the report is written from: a `BattleRecord.PersonnelEntry` per cohort and a
`BattleRecord.UnitEntry` per unit as they entered, the `Outcome` once it ended, and the day rows
as plain lists, with a `BattleRecord.Grief` per opinion a family lost. When the battle is over,
`BattleReport.snapshot` writes it down as a `BattleRecord` in the table `battle_records`, under
the battle's id; it is not changed after. It keeps the parleys that still bind (`agreements`),
which `PrisonerDisposition.prisoner_refusal` reads once the battle is gone.

What a realm is told of it is a filtered copy, a `KingReport.Told` (`BattleReport.for_realm`).
It travels in a `KingReport`: the day's facts, what the crown saw of its own units and captives,
and what was settled. A rider carries that to the king (`CourierOrder.Report`), and he keeps it
in `king_state.battle_reports`. `BattlePresentation` reads the screens' views from the reports
he has, never from the kernel's record.

Derived indexes are never saved and are rebuilt when stale:

- `MilitaryIndex` (`state.military_index`): person → cohort ids. Kept current by
  `added` / `removed` after each write; rebuilt when the table object or its size
  changes; a commit takes the work's along with its table. `cohorts_of` re-checks each id, so it
  never returns a cohort that no longer holds the person.
- `Hazards` cell index, keyed by the state object and `state.hazards_rev`.
- `BattleContacts.contact_scan`: per-scan bounds and distances for contact detection.

### 4.1 Caches and static state

What a rule works out and keeps between reads lives on what it was worked out from, in named
buckets (`DerivedCache`): never saved, never read as truth, gone with its owner. No rule holds a
static cache, so nobody has to be named to be told to forget.

**From the tables: `repo.derived_cache`.** `repo.derived_cache.bucket(&"weather")`. It is emptied in
one place, `DataRepository.forget_derived`, when a map is loaded (`MapPackLoader.load_map`); a
key names only what may change without that (a balance value a test tunes). The owners:
`MapEconomy`, `MapManors` (with `ManorFocus`), `ManorEconomy`, `MarketSystem`, `Elevation`,
`Weather`, `RoadGraph`, `MarchPath`, `ArmyTerrain`, `ArmySplit`, `EnemyTargets`, `Forage`, `LawEffects`,
`WorldField` (a path's schema row), `MilitaryCommanders` (a realm's officers in pick order),
`WarSheets`, `WarEconomy`.
Asking for a bucket may write it, so a cache is asked only on the thread that made it, and
`bucket` asserts it. A `FrameLabour` may read the repository's tables; what it needs of the
cache it asks for as it is made, on the main thread, and takes along.

**From a state.** What a subsystem derives from a state lives on that state:
`state.cache`, a `StateCache` of named buckets (`StateCache.of(state, &"owner")`, a
throwaway bucket when there is no state). Never saved, never read as truth. A copy's
starts empty; `StateTx.begin` shares the live state's with `work`, so a command reads
warm caches and keeps what it built, committed or not. That rests on one rule: a
bucket's key is everything the answer reads (content hashes), or includes the state
object. What `work` built is then either right for the live state or never matched
by it, and no write, commit or rollback has to drop anything.
The owners: `RealmBorders` (itself: every outline, seam and pin while nothing moves), `MapManors` (annexed provinces, a
house's manors, a province's people, who controls a province, the crown's provinces), `TownStores`
(catchments, nearest towns), `MarketSystem` (route sums), `RealmEconomy` (its whole
`Cache`, read with `RealmEconomy.layout(repo, state)`), `Hazards` (cell index),
`MarchGround` (the units that can hold ground).

A `static var` is process-wide, so it never holds what depends on a campaign's
state. In the kernel it holds nothing worked out from the tables either. It may hold, outside
the kernel, data derived only from the repository or the map pack and keyed
by it or by `DataRepository.derived_generation`, loaded assets and memos of pure functions, process switches and test seams,
instrumentation, a static loader's last error, or the scope of one call
(`LedgerResolvers._memo`). `tests/kernel/test_static_state.gd`
lists every one under `scripts/` with its reason; a new one fails until listed. A
screen's state for one game is never one of them: it is the session's (`Session`).

## 5. Transactions and receipts

Four mechanisms keep changes atomic or once-only. Use the one that fits; do not add a
fifth.

1. **`StateTx`** (`state_tx.gd`): all-or-nothing for one operation. `work` is a copy of the
   state (§3.3) that shares its records. A commit puts the named fields of `work`, and every
   table of records in which one was written, into the live state; a transaction that ends
   without one, or is dropped, has changed nothing. A commit over another one made since the
   transaction began is an error. Used by orders (`ActionSystem`, `BattleOrders`,
   `RecruitmentSystem`, `PrisonerDisposition`), wound recovery in battle, reorganization and
   bootstrap.
2. **The day transaction** (`day_resolution.gd`): the day is a saved cursor
   (`phase_cursor`, `substep_index`, `battle_ids`, `battle_index`, `battle_step`,
   `pending_decision`, `consumed_tokens`) and its `journal`. A day that blocks
   on a decision is saved half-done and resumes exactly there, across a save. Phase
   names and order are part of the save protocol (`protocol_version` 4; 3 is still
   read); `DayResolution.refusal` says why this build cannot go on with a saved day.
3. **Receipts** (replay logs): an operation that spends or reserves saves its request
   (or the request's digest) and result under an id. A repeat returns the result; a
   different request under the same id is refused. `military_events`
   (`PersonnelReceipt`, which keeps a round's losses and no other result), `battle_orders`, `unit_tasks`,
   `army_tasks`, `battle_events`, `prisoner_events`, `recruitment_projects`. A
   receipt that nothing can replay any more is dropped at the month's end
   (`MilitaryRoster.forget_spent`: a past day's desertions, a past month's wages, a
   battle that is over), or a long war fills the save with them; a total that must
   last is kept as a figure (a regiment's `deserters`).
4. **Reason logs**: `world_log`, `territory_log`, `manor_log`, `opinion_log`,
   `attribute_log`, `development_log`, `army_group_log`, each a list of `Change.Entry`
   (`ChangeLog`). They record why, not how to undo.

## 6. One day

`TickEngine.resolve_day(state)`:

1. Resume the saved day, or begin one (`DayResolution.begin`), after two custody checks
   (`PrisonerSystem.migrate_legacy`, `settle_unguarded`).
2. Run the phases in `DayResolution.PHASES` order, saving the cursor after each:

| Phase | What runs |
|---|---|
| `WORKS` | `ManorBuildings.advance_works` (manor construction) |
| `MARCH_ORDERS_AND_ROUTE_SETUP` | `ArmySystem.ensure`, `ArmyAttack.follow_day` (a regiment after a foe is aimed at him anew, or its attack ends), `BattleTaskSystem.track_day`, `ArmyTasks.step_day`; withdrawals resume; each marching unit's budget and road are fixed for the day (`DayColumn`) |
| `COURIERS` | `CourierArrivals.ride_day`: couriers move; a delivered order takes effect |
| `AI_AND_SCOUT` | `EnemyAi.step_day`, `EnemyAi.think_day`, `HouseLevies.defend_day` (a house's free regiments march on a foe seen in its land, or home; one cut off from home goes where `HouseWayHome.goal_m` says), warnings as letters |
| `SIGHTING_AND_INTEL_REFRESH` | `Sight.scout_day` |
| `FIXED_TACTICAL_SUBSTEPS` | `battle_substeps` substeps (default 10), each: `ArmyMarch.march_day_saved` (a slice of the day's march), `ArmyGround.reconcile`, `CampLaws.reconcile`, `KingSystem.step_substep`, `EnemyAi.arrival_substep`, `Sight.meet` (the enemy's standing regiments the crown now sees come into `foes`), contact detection (`BattleDay.prepare_day` on substep 0, then `discover_contacts`); a new encounter may block for the player; then every live battle steps once (`BattleDay.step`, after a possible parley once its lines stand, `BattleParley.offer`, and a possible battle event offer). Then `BattleSystem.finish_day`. |
| `SIEGES` | `HostSieges.settle_day` |
| `RAIDS` | `RaidSystem.settle_day`, `WarBeats.settle_day` |
| `CAMPS_AND_SIGHTING` | `CampSystem.finish_day`, `Sight.update`, `TownMilitia.send_back` (a garrison met and forgotten is at its place again) |
| `SUPPLY_AND_CONDUCT` | `SupplyLines.day_step`, `ArmyStores.eat_day`, `EnemyHostMarch.eat_day`, `ArmyStores.hunger_day`, `ArmyConduct.day_step`, `RecruitmentSystem.step_day`, `SupplyLines.warn_day` |
| `DAILY_ECONOMY` | `RealmEconomy.step_day`, `HouseMen.step_day` (the days a house's province holds a foe and no regiment of the crown's), `ForeignCourts.step_day` (a foreign host in the realm drops its realm's standing and holds its lock), `ArmyPay.step_day` (each living regiment's and fleet's day of pay, by payer and by home or field), then `HouseLevies.step_day` (free days, the end of a march home, the letter on men cut off from home: `HouseWayHome.step_day`), then `ArmyPay.unpaid_leave` (a house takes home its men three months unpaid once they are free) |
| `REPORTS` | the day's letters: host news, battle/siege/raid reports (`BattleLetters`: which days a battle writes; what waits for its next letter is `king_state.battle_untold`, battle id -> events), supply and conduct dispatches (`MissiveWriter`, `MissiveLog.add`); then the Spymaster's, on the day it is due (`Inquiries.step_day`) |
| `MONTH_END_IF_NEEDED` | on the 30th: `_settle_month` (below) |
| `CALENDAR` | `day += 1`; on the 30th the month's close has already set `tick += 1`, `day = 1` |

The game runs a day in parts, one a step of a frame's share (`KERNEL_INTERFACE.md` §5). A phase that
takes milliseconds is therefore cut into pieces, one a part (`TickEngine.__run_pieces`,
`__month_pieces`). What a piece leaves for the next stays on the engine, never in the state: nothing
is asked of the kernel, and nothing saved, between two parts.

The month (`TickEngine._settle_month`) settles, in order: manor economy
(`RealmEconomy.purses` split by holder, the houses' purses and unpaid dues by
`HouseContract.settle_month`, then the loans due before the ministers' salaries
(`CrownLoans.settle_month`: the lender's letters, payment or default and its security,
a tariff in default paid down, the church's frown at debt),
`IndustrySystem`, `WorkshopSystem`, `MarketSystem`), wealth tiers,
town stores, the monthly letter, the Steward's letter on the houses that began to
withhold their dues, army pay by the days counted, the crown's arrears and the houses' purses (`ArmyPay.settle_month`, from `ArmySystem.settle_month`), the marshal's letter on pay owed and the houses leaving unpaid (`ArmyPay.settle_arrears`), recovery,
the houses' memory of men kept late or unpaid (`HouseLevies.settle_month`), regiments passing with their raising provinces (`HouseLevies.settle_owners`, after the pay, so a
house is charged for the days it kept a regiment), the month abroad (`ForeignCourts.settle_month`: trade moves each foreign realm's standing, the tribute is paid after the men, a hostile realm with gold to spare pays a house, its treasury refills), conduct, law and development effects, supply lines, the marshal's report, hazards,
relationship drift, due claims, opinion drift, the debate the king left alone for a month (`CouncilDebates.settle_month`), the tie that forms at court (`CourtTies.settle_month`: after the opinions, before the factions, whose cohesion counts rivals), the factions that formed by themselves and have lost their cause (`FactionFounding.end_spent`), the factions (`FactionCourse.settle_month`: members, power, stage, the demand), the faction that forms by itself (`FactionFounding.settle_month`), the chapter's stories (`ChapterArcs.settle_month`: after the faction, whose stage they read, and before the council's matter is chosen), and the concern scan
(`ConcernScanner.scan`) that feeds the council's suggestions. Each metric change carries
a reason in the `TickReport`. `TickEngine.began_withholding` carries those houses from the
settlement to their letter within the one call, so it is never saved.

## 7. Subsystems

Grouped by domain; one line each.

| Domain | Files | Responsibility |
|---|---|---|
| Kernel of the day | `tick_engine`, `day_resolution` (with `day_column`, `day_journal`, `day_start`), `answer`, `progress` and `decision_reply` (what a call answers), `day_reply` (a day, as the screens hear it), `tick_report`, `calendar` | the day and the month |
| State and saves | `game_state`, `save_load`, `campaign_factory`, `character_factory`, `rng`, `state_tx` | the state, its copies and transactions |
| Orders | `action_system` (validate and execute: the dispatch), `action_rule`, `order_cost` and `action_signature` (an order's rows in the tables: what it is, what it always costs, what the council thinks of it), `action_validators` (the per-kind checks, warrants and replays), `action_request`, `court_answer` (what the model answered to a typed order, as `ResponseValidator` lets it in), `order_pipeline`, `order_outcome` (what an order did), `effect` and `change` (one line of it), `order_costs`, `world_ledger` (what moves a field), `world_figures` (what a field stands at), `world_rules`, `suggestion_generator`, `concern_scanner`, `court_speech` | validating and executing orders; the world ledger |
| Council and people | `character`, `opinion_drift`, `relationship_graph`, `tie`, `court_ties`, `council_debate`, `council_debates` (who clashes over a decision, the king's ruling), `council_seats` and `seat_candidate` (an empty seat at the council, who may take it and the order that fills it), `punishments` and `crown_proof` (whom the king sends away, what it costs and the feud it leaves), `knowledge` and `known_fact`, `source_trust`, `claims` and `claim`, `statement` (what a fact holds and a claim asserts), `agent_memory`, `belief`, `character_tools`, `family_losses`, `faction`, `faction_system` (who stands in a faction and how far he goes for it), `faction_course` (the factions' month: strength, stages, the beats), `faction_orders`, `grievances` (what the king's decisions set a minister against, read from his opinion log), `faction_founding` (the factions that form by themselves, and what ends them), `faction_cards` (a faction's page: what the king knows of it) | opinions, relationships, who knows what, the factions |
| Events and story | `event_system`, `event_effects`, `trigger_dsl`, `story_source`, `story_people` and `story_need`, `location_system`, `chapter_arc`, `arc_move`, `chapter_arcs`, `bond` | how far the chapter's stories have come and how they end, random events (`game_story/RANDOM_EVENTS.md`), whom the story keeps through the war, locations, the bond the king gives his council |
| Territory and map | `map_ownership`, `realm_borders` (what the borders look like), `map_geometry`, `map_terrain`, `map_index`, `map_coords`, `elevation`, `road_graph`, `name_forge`, `azgaar_json`, `map_objects` (labels, descriptions), `map_cards` (the info cards), `line_card` (a card of plain lines), `map_regiments` (the regiments as the map shows them) | who holds what; map math |
| Manors and economy | `purses` and `purse_month` (the six purses' only writer, and the month's lines), `map_manors` (identity, ownership, land and people), `manor_price` (whether the crown may buy one, and for how much), `manor_buildings` (buildings, slots, works), `manor_focus` (the chief good, rent, defence, output), `manor_names`, `manor_economy`, `manor_bars` (with `manor_bar` and `manor_figure`), `realm_economy`, `map_economy`, `industry_system`, `workshop_system`, `market_system`, `town_stores` | production, taxes, trade, stores |
| Houses | `house_book` (what stands between the crown and one house), `house_contract` (purse, dues, regard and memory, press and forgive, what is known of a purse), `house_men` (whose a regiment is, and the days a foe stands in a house's land), `house_levies` (their service and free days, the house's men at home), `house_summons` (the summons, its answer, the counter-offer) | the houses of the player's realm and their men (`ECONOMY_SYSTEM.md` §4, §5) |
| Credit and abroad | `crown_loans` (lenders, securities, borrowing, repaying, the month's loans due and defaults, the church), `foreign_realm` (how one realm stands toward the crown), `foreign_courts` (each foreign realm's standing, the band it shows, the lock after its host crosses, gifts, tribute and the reserve it keeps home, plots), `realm_cards` (a realm's page: a foreign realm's standing and orders, the crown's own credit) | the crown's loans and the realms abroad (`ECONOMY_SYSTEM.md` §6, §7) |
| Governance and LEDGER | `governance`, `audit_writer`, `ledger`, `ledger_resolvers` (the readers' dispatch, memo, gauges, instances and names), `ledger_links` (the readers of ties and holdings), `ledger_flows` (those of supply, industry and trade), `ledger_link` (a line as the crown believes it, which the screen draws; in it `Reading`, the line as its reader found it, the truth, which stays in the kernel, and `Account`, one teller's figure or words), `ledger_picture` (what one reading shows: its stars with their gauges, its links and its loops), `ledger_cards` | who runs a flow, skims, audits; the ledger's ontology |
| Laws and development | `law_system` (what a law is, what is decreed, what a province follows), `camp_laws` (what a unit follows), `law_decrees` (the order, its couriers, their arrival and how far it has got), `law_effects`, `development_system` | decrees, their effects, development axes |
| Armies | `army_system` (the roster, the month), `army_pay` (pay by the day and by payer, arrears), `idle_regiments` (who is paid in the field for nothing, and the order that sends the crown's own home), `army_stores` (supplies, morale), `army_terrain` (the ground a unit stands on), `army_power`, `army_route` (place, order, route, pace), `army_march` (the march day), `army_attack` (a march after a foe), `units`, `army_split`, `army_seats` (who holds a town's seat, who camps by it), `camp_slots` (where a camp may stand), `army_ground` (who defends a town, how a unit settles and leaves), `army_abreast` (the places of several units sent to one point), `army_groups`, `army_conduct`, `forage`, `desertion`, `hazards`, `camp_system`, `march_route`, `march_path`, `march_load` (the loads a march may set out with), `march_forecast` (when a column will be somewhere, the courier's ride with it), `march_ground` (who holds ground on a road), `march_abroad` (whether a march leaves the realm, for the council), `march_clearance`, `march_walk` (how far a column came), `realm_feuds` (which kingdoms are at war), `unit_gait`, `king_system` | units, marching, camps, conduct, the king |
| Personnel | `military_cohort`, `men_move` (men wounded, healed, taken, dead, sent home), `unit_roster`, `military_roster`, `military_commanders`, `military_population`, `military_quality`, `military_index`, `military_bootstrap`, `military_reorganization`, `military_migration`, `recruitment_project` (a paid levy), `recruitment_system` (its price, payment and days), `town_militia` | the personnel ledger: cohorts, rosters, commanders, enlistment, the living cap |
| Battles | `battle_day` (the day of the battles, step by step), `battle_system` (a battle's life), `battle_cells` (the ground in equal cells), `battle_lines` (who holds which cell), `battle_deployment` (how the sides draw up, close and pursue), `battle_engagement` (who fights whom today), `battle_pairs` (a fight's arithmetic), `battle_tactics` (what a tactic is worth, a commander's pick, the hint: pure), `battle_tactic_use` (the tactic a unit has and what it does by it today), `battle_tactic_choice` (the choice in the stand-off), `battle_rounds` (strength, odds, tiers), `battle_break` (who breaks, who is beaten, the draw), `battle_retreat` (how a unit leaves), `battle_way_round` (the road of a unit that leaves, round the foes who stand), `battle_contacts` (how battles begin), `battle_cells_migration` (older saves' battles laid out in cells), `battle_formation`, `battle_strength`, `battle_matchup`, `battle_charge`, `battle_ranged`, `battle_rules`, `battle_merge`, `battle_command`, `battle_orders`, `battle_events`, `battle_parley` (the steps before a field battle, and the champions'), `battle_envoys` (the envoys' step: the enemy's score, the terms and what they do), `battle_envoys_view` (what the screens and letters are told of it), `battle_kings_rite` (the king's rite), `battle_report`, `battle_presentation`, `battle_task_system`, `army_tasks`, `task_coverage` | contact, rounds, losses, orders and tasks, reports |
| Prisoners | `prisoner_system`, `prisoner_disposition`, `prisoner_communications`, `prisoner_burden` | custody, proposals, ransom and release |
| Sieges and raids | `siege_ground` (who sits before a town), `siege_system`, `siege_storm` (who storms a town and how they reach its defenders), `siege_record`, `siege_blockade`, `siege_tactics`, `raid_system`, `defeat_system`, `war_beats` | sieges, raids, lost towns, the beat a foray leaves |
| Enemy | `enemy_ai`, `enemy_targets`, `enemy_host_march`, `enemy_garrison`, `enemy_muster`, `enemy_answer`, `host_sieges` | the raider hosts' minds: modes and orders (a host under a parley's truce is in `TRUCE` until its columns' `let_go_until`); what a host could take and its pick; a host on the ground (meals, stations, deployments); a host that goes on from its town and the garrison it leaves, a host of its own in `ai_hosts` whose `parent` is the host that left it; its key is only a name; the host that gathers at its camp and comes again; what a host does when a column of it is in a field battle (whom it calls, when it draws off, when it is beaten), worked out each day from where everybody stands and kept nowhere; the sieges' day, host by host, then the crown's |
| Supply | `supply_lines`, `supply_road`, `road_loss` | the lines and their day, a line as it stands and its month to come, what is taken on the way |
| Intelligence | `intel`, `dev_mode` (everything is shown), `sighting`, `border_watch` (the Marshal's word that a wave is in the realm), `scouted_on`, `scouted_on`, `spy_system` | what the crown knows; ghosts; spies |
| Couriers and letters | `courier_system` (who rides, by which road, how far a day and how long), `courier_arrivals` (the couriers' day and what one who arrives brings about), `delivery`, `courier_news`, `courier`, `courier_order`, `courier_card`, `missive`, `missive_log` (the letters' store and the shared way to file one), each subject's own letters (`realm_letters`, `regiment_letters`, `order_letters`, `sight_letters`, `inquiry_letter`, `council_letters`), `missive_writer` (supply, conduct, the battles and the hosts' news), `month_letters` (the letters of the month's close), `army_letters`, `missive_board` (what a letter says and offers on the day the king reads it), `weather` | couriers on roads, letters, weather |
| War room | `war_room`, `war_draft` (one draft), `war_drafts` (the review and the seal of them all), `war_plans`, `war_front`, `war_sheets`, `war_folio`, `war_ground`, `war_economy`, `war_marks`, `war_piece_slip` | the war room's drafts, plans and readings |

## 8. Determinism

- **One RNG.** `state.rng` is the only random source in the simulation. A draw is
  part of the state; `Rng.clone()` copies the stream position.
- **Order.** A loop whose order decides an outcome sorts its keys (`codes.sort()`) or
  relies on dictionary insertion order, which the save keeps.
- **Whole numbers.** Positions are whole metres; gold is whole and rounded once, at the
  manor (invariant 11); personnel are whole people. `GameState.whole()` normalises
  loaded numbers.
- **No outside input.** No wall-clock, no frame time, no camera, no `day_progress`.
- **The check.** `SaveLoad.state_hash(state)`: two runs from the same save and inputs
  must hash the same. `tests/kernel/test_determinism.gd` and `tests/simulation/` run it
  (the opt-in simulation category). The hash sorts every table's keys, so it does not see a
  lost order; `tools/random_reign.gd` does. It plays reigns by random orders, saves them on
  the way, and compares the loaded game with the one never saved.
- **What must hold in every state.** `tools/state_rules.gd` says it, a function a table:
  people are neither made nor lost, a thing is in one place, a reference names something
  there is, no stock is below nothing. `tools/random_reign.gd` asks after every order and
  every day. A new table that holds people, units or stocks gets its rule there.

## 9. Tests and gates

- **Categories** (`tests/categories.json`): kernel-core, kernel-economy,
  kernel-military, gameplay, map3d, ui, ledger3d, war_room run by default on a PR,
  selected by the diff (`tools/select_gut_tests.py`, git-tracked files only);
  simulation is opt-in. Run with `./run_tests.sh` (`--test file`, `--category name`,
  `--fast`).
- **Fixtures.** `tests/suite_data.gd`: `SuiteData.repo()` (a copy of the loaded
  data, the battle stand-off off), `SuiteData.loaded()` (a copy exactly as loaded),
  `SuiteData.campaign(repo, seed)` (a copy of a cached new campaign, LRU of 12). A test
  that runs the kernel or puts a view in the tree extends `SessionTest`
  (`tests/session_test.gd`, `KERNEL_INTERFACE.md` §3). A scene a test puts in the
  tree stays loaded, with its art, until the run ends (`tests/pre_run.gd`), so a test
  that changes a material or a style of a scene changes a copy of it.
- **State corpus.** `tests/state_corpus.gd` builds four states (`opening`, `day20`,
  `battle`, `paused_day`). Any change to how the state is held must keep their saves
  byte-identical: `test_state_corpus.gd`, and `tools/state_golden.gd -- --days N`
  prints each state's hash before and after N days, to compare against `main`.
- **Structure guards** (source scans and invariants). `tools/parse_all.gd` does not
  reject a read of a member a typed object lacks (seen 2026-12-08 on a `Session`), so
  a removed or renamed member needs a scan of its old form, not only a parse:

| Test | Fails when |
|---|---|
| `tests/test_layers.gd` | a script under `scripts/` names a class or script of a higher layer (`CLAUDE.md`, "Layers") — by `class_name` in its code, by `preload`/`load` of a script, or through the scripts a preloaded scene or resource attaches — and the pair is not in its sorted `KNOWN` list; or a `KNOWN` entry no longer occurs |
| `test_kernel_access.gd` | code outside the kernel writes its state or steps it; a war class is not `RefCounted` |
| `tests/test_threads.gd` | a script under `scripts/` but `FrameJob` starts a thread, or what a thread works on (`FrameLabour`) holds or leads to the session, the kernel, its state or a node |
| `test_kernel_layers.gd` | a file of the kernel names one of a higher layer (§1) |
| `test_rule_subjects.gd` | a rule names one of a later subject (§1) and the pair is not in its sorted list `LEFT`, an entry of `LEFT` no longer occurs, or a rule's file stands in no subject or in two |
| `test_no_private_reach.gd` | a class uses another class's `__member` |
| `test_static_state.gd` | a `static var` under `scripts/` that is not listed with its reason (§4.1), or a listed one that is gone |
| `tests/test_suite_memory.gd` | a finished test file is still held (`tests/pre_run.gd` frees each one as it ends, with the repository and campaign in its fields) |
| `test_session_lookup.gd` | code names the old `Game` autoload; a script under `scripts/` other than `GameRoot` and `Session` makes or provides a session; code reads a kernel member through the session (`session.state`); a getter calls `Session.of`, or a view's `session` is not set in `_enter_tree` |
| `test_state_record.gd` | a record class has a field that is in neither of its lists, or a field of `GameState` holds records and is not in `RECORDS` |
| `test_state_tx.gd` | a script copies state through `from_dict(to_dict())` |
| `test_military_cohort.gd` | a cohort is written outside its owners, or a stored cohort is edited in place |
| `test_unit_roster.gd` | a roster field is written outside `UnitRoster`'s methods |
| `test_military_index.gd` | the person index disagrees with a full scan |
| `test_roster_guard.gd` | a script reads the pack's opening regiments as the live army (use `ArmySystem.roster` / `Units`) |
| `test_law_guard.gd` | a script reads a law other than through `LawSystem.value` or `CampLaws.value` |
| `test_determinism.gd` (opt-in, simulation) | two identical runs hash differently |

## 10. Known debts

- `GameState.copy()` clones the typed tables one record at a time; test fixtures pay
  for it (about 28 ms on the opening state).
- The day's cost is mostly algorithmic (contact detection, marching, reorganization),
  not dictionary access. Profile before changing data structures for speed.
