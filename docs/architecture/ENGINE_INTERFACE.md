# Engine interface

How code outside `scripts/engine/` uses the simulation, and the rules engine code
follows when it changes the state. Read this before calling the engine from a screen,
a tool or a test. For how the engine is built inside, read `ENGINE_INTERNALS.md`.

State of the code: `main` after #498 (2026-12-06).

## 1. Who may call what

| Layer | Folder | May use | May not |
|---|---|---|---|
| Engine | `scripts/engine/` | itself, `DataRepository`, `GameState` | anything in `ui/`, `llm/`, `common/`; the `Game` autoload (`test_engine_isolation.gd`) |
| Kernel | `scripts/ui/game.gd` (autoload `Game`) | the engine | player wording (it returns codes and ids) |
| Model seam | `scripts/llm/` | the engine's validators | the state directly; it is reached only through `CourtVoice` |
| Views | `scripts/ui/`, `scripts/map3d/`, `scripts/war_room/`, `scripts/ledger3d/` | engine **reads** (static queries, state fields); `Game` for every write | writing a `GameState` field |
| Art keys | `scripts/common/` | engine keys | the state |

`scripts/map3d/` and `scripts/war_room/` do not read `Game`; their owner passes them the
state and the repository.

Two rules hold everywhere:

- **Everything outside the engine changes the state only through `Game`.** A screen
  never assigns a `GameState` field, even one that looks harmless.
- **The engine decides; the model only words.** Model output enters the engine only
  as validated action codes, clamped tone deltas (±3) and world deltas on paths listed
  in `data/realm/world_schema.csv` (CLAUDE.md invariants 1, 2).

## 2. The kernel: `Game`

`Game` holds `data: DataRepository`, `state: GameState` and `engine: TickEngine`. Its
public functions are the whole write interface. Each public write emits **one** change
signal when it is done (section 2.6).

### 2.1 Campaign

| Call | Returns | Notes |
|---|---|---|
| `start_campaign(seed := 42)` | `Game.Result` | `OK`, or `CAMPAIGN_INVALID` with `last_error_detail` |
| `load_campaign(path)` | `Game.Result` | `OK`, `NO_SAVE`, `MAP_MISSING`, `PERSONNEL`, `ORGANIZATION`, `OUTDATED`, `CAMPAIGN_INVALID` |
| `save_campaign(path)` | `bool` | writes `GameState.to_dict()` as one JSON file |
| `restart()` | — | drops the reign; emits `battle_decision_changed` only |

`Result.OK` is `0`: compare with `== Game.Result.OK`, never as a bool.
`last_error_detail` is the engine's reason, as data; `CampaignMessages` words it.

### 2.2 Clock

Time flows; there is no End Turn. The simulation never sees a second: only
`GameRoot._process` reads the clock and calls `advance_day`.

| Member | Meaning |
|---|---|
| `clock_speed`, `set_clock_speed(speed) -> bool` | 0 paused, 1, `time_speed_fast`, `time_speed_faster`; refused while held |
| `resume_speed`, `set_resume_speed(speed)` | the speed Space resumes at; saved |
| `day_progress`, `set_day_progress(share)` | share of the current day gone, 0..1; presentation only |
| `hold_clock(who)`, `release_clock_holds(who, force := false)`, `is_holding_clock(who)`, `clock_held` | named holds ("ledger", "war_room", "recruitment", "battle_decision", "simulation_error"); a held clock does not start |
| `hold_day_before_month_end(day_ceiling) -> bool` | stop before a month closes |

### 2.3 Day

| Call | Returns |
|---|---|
| `advance_day()` | `{status, ticked, finished, arrived, couriers, supply, raids, ended, missives_from, day_start, idled, hazards}` |
| `next_tick()` | `TickReport` or `null` (blocked) |
| `pending_decision()` | the decision the day waits on (`{token, kind, battle_id, choices, ...}`), `{}` when none |
| `resolve_battle_decision(token, choice)` | `{status: "accepted" \| "duplicate" \| "stale" \| "invalid" \| "error", ...}` |
| `apply_event_choice(choice_id)` | the event's effects, `{}` when no such choice waits |
| `battle_view()` | `BattlePresentation.snapshot`: copied facts and delivered estimates, never battle truth |

`advance_day` status:

- `complete`: the day ended. When `ticked` is true the month closed too, and
  `SignalHub.report_ready` carried the `TickReport`.
- `blocked`: a battle decision is pending. The day is saved half-done in
  `state.day_resolution` and resumes where it stopped after `resolve_battle_decision`.
- `error`: an engine refusal. The clock is held ("simulation_error") and
  `SignalHub.day_stopped(error)` fires.

### 2.4 Orders

| Call | Returns |
|---|---|
| `try_execute(req: ActionRequest)` | `{ok, error, outcome}`; `validate` first, then `execute`; `error` is `validate`'s message (`Msg.ok()` when it ran) |
| `submit_free_text(text, cb, speaker_hint := "", ...)` | a typed order: one model call, see section 3.4 |
| `form_army_group(codes)`, `disband_army_group(id)` | selection groups; bookkeeping, not orders |
| `plant_draft`, `plant_front`, `strike_draft`, `discard_drafts`, `restore_drafts`, `review_drafts`, `deploy_drafts` | the war room's pencilled orders; `review_drafts` is a what-if and spends nothing |
| `place_plan_piece`, `move_plan_piece`, `edit_plan_piece`, `remove_plan`, `clear_plans`, `draw_plan`, `reshape_plan`, `shift_plan`, `restyle_plan`, `restore_plans` | the war room's annotations; emit `plans_changed` |
| `move_to(location_code)` | the player's location |
| `mark_missive_read(id)`, `mark_missives_seen(id := -1)` | letters; emit `missive_read` / `missives_seen` |
| `publish_news(text)` | a headline for the news bar |

### 2.5 Test seams

`campaign_maker` (the suite swaps in its cached copier), `save_path`,
`use_client_for_tests(fake)` (a fake model client: the real parsing and validation run,
no network).

### 2.6 Signals (`SignalHub`)

| Signal | When |
|---|---|
| `state_changed` | after any state write through `Game` (a typed order: once for the words heard, once when the answer is applied) |
| `report_ready(report)` | a month closed |
| `battle_decision_changed(decision)`, `battle_decision_requested(decision)` | the pending decision changed / a new one needs the player |
| `day_stopped(error)` | an engine error stopped the day |
| `plans_changed`, `missive_read(id)`, `missives_seen` | war-room plans, letters |
| `clock_changed(speed)`, `clock_held_changed(held)` | the clock |
| `news_published(text)` | a headline |

`state_changed` carries no data. A view that redraws decides what changed itself,
usually with a cheap change key (section 5.3).

## 3. Orders

### 3.1 `ActionRequest`

```gdscript
var req := ActionRequest.make("ARMY_MARCH", {"regiment": code, "dest_px": at, ...}, target)
var result := Game.try_execute(req)
```

`ActionSystem.validate(req, state) -> Dictionary` returns a message (`Msg`,
`{key, params}`): `Msg.ok()` (key `""`) when the order is legal, else the refusal's key
and its params. Test it with `Msg.is_ok(m)`; the screens word it with `OrderWords.text`.
`validate_place` is the same for a war-room pencil. Every field that carries the refusal
on (`try_execute`'s `error`, `OrderPipeline`'s `rejected[].error`, `WarDrafts.review`'s
`refusal`, a draft's `refused`, `WarFront.plant`'s `refused`, `MapObjects`' action
`error`, `BattlePresentation`'s `reason`) carries the message. How messages, keys and
translation tables work: `docs/design/I18N.md`.
`ActionSystem.execute(req, state) -> Dictionary` returns the outcome
(`{action_code, ok, ...}`). A clicked suggestion is a real `ActionRequest` with real
parameters: always legal, always affordable, no model call.

### 3.2 Action codes

The codes `ActionSystem` handles, by area. Each has a row in
`data/realm/order_costs.csv` (its cost, CLAUDE.md invariant 8); most also have an
ideological signature in `data/realm/action_signatures.csv` (how each ideology in the
council feels about it, which drives opinion drift).

| Area | Codes |
|---|---|
| Army | `ARMY_MARCH`, `ARMY_GARRISON`, `ARMY_STANCE`, `ARMY_SEAT`, `ARMY_RECRUIT`, `ARMY_TASK`, `ARMY_TASK_CANCEL`, `LEVY_RAISE` |
| Supply | `SUPPLY_POINT_SET`, `SUPPLY_POINT_CLEAR`, `SUPPLY_CARRY_SET`, `WORKSHOP_RATE` |
| Battle | `BATTLE_ORDER`, `BATTLE_FORMATION`, `BATTLE_TASK`, `BATTLE_TASK_CANCEL` |
| Prisoners | `PRISONER_PROPOSE`, `PRISONER_RESPOND`, `PRISONER_SETTLE` |
| King | `KING_MOVE`, `KING_FOLLOW`, `KING_SAFE_DEPARTURE` |
| Manors and economy | `MANOR_BUY`, `MANOR_SELL`, `MANOR_BUILD`, `MANOR_SEIZE`, `MANOR_FOCUS`, `MANOR_DEMOLISH`, `MANOR_RUSH`, `BUILD_ECONOMIC`, `GOODS_BUY`, `GOODS_SELL`, `TRADE_ROUTE_SET` |
| Governance and law | `GOVERNOR_SET`, `LEDGER_AUDIT`, `LAW_SET` |
| Court | `COUNCIL_CONSULT`, `CHARACTER_REWARD`, `CHARACTER_PUNISH`, `CHARACTER_CONFIDE` |
| Spies | `SPY_SEND`, `SPY_MISSION` |
| Events | `EVENT_CHOICE` (through `OrderPipeline`) |

`order_costs.csv` also lists codes no system executes yet (`FACTION_*`,
`COURT_MARRIAGE`, ...); `validate` refuses them.

### 3.3 Paid retries are replays

Orders that spend or reserve (recruitment, battle orders, battle and army tasks,
prisoner actions) carry a request id. A repeated request returns the saved outcome
and spends nothing; the same id with a different request is refused. The receipts
live in the state (`military_events`, `battle_orders`, `unit_tasks`, `army_tasks`,
`recruitment_projects`, `prisoner_events`).

### 3.4 A typed order (the model)

`Game.submit_free_text` → `CourtVoice` → `Voicer` makes **one** model call that returns a
narrative and its impacts. `ResponseValidator` keeps only legal action codes, clamped
deltas and schema-listed world paths on the player's realm. `OrderPipeline.apply_order`
then executes the actions, applies the world deltas through `WorldLedger`, applies the
court reaction, charges the generic cost if nothing else cost anything, and returns the
ledger lines that actually applied. The screen prints the narrative and then those
lines, so an overreaching narrative shows as such. Low-stakes minister lines use
`TemplateVoicer` (no call). Without an API key the game runs offline.

## 4. The day and the month

`TickEngine.resolve_day(state)` runs one day as a saved, resumable transaction
(`state.day_resolution`, `DayResolution.PHASES`). The phases, the tactical substeps
and the month settlement are listed in `ENGINE_INTERNALS.md` §6. For a caller:

- one call ends the current day, unless it blocks on a decision;
- a blocked day is saved half-done; saving and loading in between is allowed, and the
  day resumes at the same phase, substep and battle;
- the thirtieth day's end closes the month (`TickReport`);
- `resolve_decision(state, token, choice)` accepts a decision once; a stale or
  repeated token changes nothing.

## 5. Reading the state

### 5.1 Rules

- Read through an engine query when one exists; it applies visibility, defaults and
  canonical ids. Read a `GameState` field directly only for a change key or when no
  query exists.
- Never keep a reference to a state dictionary across a `state_changed`; the engine may
  replace it.
- The player sees only what reached the king. `Intel`, `Sighting` and
  `BattlePresentation` decide that; a view never reads `foes` or `battles` to show the
  enemy's truth.

### 5.2 The common queries

| Need | Call |
|---|---|
| A unit's roster row / its record | `Units.row(repo, code, state)`, `Units.record(state, code)`, `Units.record_or_start(repo, state, code)`, `Units.at_m(repo, state, code)`, `Units.can_fight(repo, state, code)` |
| The player's or a realm's units | `MapObjects.regiments_of(repo, realm, state)`, `MapObjects.army_piece`, `MapObjects.regiment_arm`, `MapObjects.label_of` |
| Positions | `ArmySystem.position_of`, `ArmySystem.metres_to_pack`, `ArmySystem.pack_to_metres`, `ArmySystem.metres_per_pack_px`, `ArmySystem.order_of`, `ArmySystem.curve_px` |
| Counts | `ArmySystem.fit_count`, `ArmySystem.wounded_count`, `MilitaryRoster.fit(state, code)`, `MilitaryRoster.living(state, code)`, `MilitaryQuality.profile` |
| Commander, cohorts | `UnitRoster.commander_of(state, code)`, `UnitRoster.cohort_ids_of(state, code)` |
| Battles | `BattleSystem.battle_of(state, code)`, `BattleSystem.battle_by_id`, `BattlePresentation.snapshot` |
| Land and towns | `MapManors.province_of`, `MapManors.owner_of`, `MapManors.label_of`, `MapManors.crown`, `MapOwnership.owner_of`, `MapTerrain.is_water`, `MapTerrain.cell_center` |
| Supply | `SupplyLines.line`, `SupplyLines.road_between_px`, `SupplySystem` |
| Letters | `MissiveLog.find`, `CourierCard.date_of` |
| World ledger | `WorldLedger.value_of(repo, state, path)` |
| Laws | `LawSystem.def`, `LawSystem.received` |
| War room | `WarDrafts.of`, `WarDrafts.any`, `WarPlans.*`, `WarSheets.series`, `WarRoom.on_sheet`, `WarFront.*` |
| Costs | `OrderCosts.gold_of` |

### 5.3 Change keys

`state_changed` says only that something changed. A view rebuilds when its key changes:
`[state, state.absolute_day(), state.regiments.hash(), ...]`. For the typed tables:

- `military_cohorts.hash()` sees every change: a stored cohort is replaced, never
  edited in place.
- `military_rosters` objects are edited in place: add `UnitRoster.revision`, which every
  roster write bumps.

## 6. Changing the state from engine code

### 6.1 Every change has an owner and a reason

- A table has owners; other systems call the owner's function. The owners of the
  typed tables are enforced by source scans (section 6.3).
- Every opinion change, land or manor move, world-ledger write and population change
  carries a reason when it is made (invariant 4): `MapOwnership.set_owner(..., reason)`,
  `WorldLedger.apply(repo, state, path, delta, reason, source)`,
  `Character.change_opinion(delta, reason, tick)`.

### 6.2 All-or-nothing: `StateTx`

```gdscript
var tx := StateTx.begin(state)
var work := tx.work                 # change this, never `state`
if refused:
	return refusal                  # not committed: rolled back when `tx` is freed
tx.commit(["military_cohorts", "military_rosters", "metrics"])
```

- `work` copies every field except the journaled tables (`StateTx.JOURNALED`:
  `military_cohorts`, `military_rosters`), which it shares with the live state.
- `commit(fields)` writes back the copied fields named. A journaled table is already
  live.
- `rollback()`, or freeing an uncommitted transaction, undoes every journaled write.
  In a loop, call `tx.rollback()` before `continue`: a loop local is freed only when it
  is next assigned. `begin` raises an engine error if another transaction is still open
  on the same state.
- A transaction may begin on another's `work`. Its commit hands the journal to the outer
  transaction, which can still undo it.
- A what-if that never commits takes `StateTx.trial(state)`, an independent copy.
- Never copy a state through `from_dict(to_dict())` (`test_state_tx.gd` refuses it).

### 6.3 The typed tables

| Table | Element | Write rules |
|---|---|---|
| `military_cohorts` | `MilitaryCohort` | owners: `MilitaryRoster`, `MilitaryReorganization`, `MilitaryBootstrap`, `PrisonerDisposition`, `TownMilitia`, `GameState`. A stored cohort is replaced by an edited `clone()`, never edited in place. |
| `military_rosters` | `UnitRoster` | only through its methods: `add_cohort`, `remove_cohort`, `set_cohorts`, `appoint`, `set_commander_cohort`, `set_living_cap`, `vacate`, `clear_vacancy` |

Table entries are written only with `StateTx.put(table, key, value)`,
`StateTx.drop(table, key)` and `StateTx.clear(table)`. Guards:
`test_military_cohort.gd`, `test_unit_roster.gd`, `test_state_tx.gd`.

Fields are read directly: `cohort.fit`, `cohort.count_of(status)`, `cohort.has_person()`,
`roster.commander_id`. A typed record has no `get(key, default)`.

### 6.4 Tests

- Build typed records from dicts: `MilitaryCohort.from_dict({...})`,
  `UnitRoster.from_dict({...})`.
- Snapshot them by value: `GameState.cohorts_to_dict(state.military_cohorts)`,
  `GameState.rosters_to_dict(state.military_rosters)`. A deep `duplicate()` of a table
  of objects shares the objects.
- A campaign for a test: `SuiteData.campaign(repo, seed)` returns a copy of a cached
  campaign; `SuiteData.repo()` a copy of the loaded data.

## 7. Saves

| Call | Contract |
|---|---|
| `SaveLoad.save_game(state, path)` | `JSON.stringify(state.to_dict(), "\t", true, true)`: sorted keys, one file |
| `SaveLoad.load_game(path)` | a `GameState` or `null`; `SaveLoad.last_error` is `"missing"`, `"corrupt"` or `"outdated"` |
| `SaveLoad.state_hash(state)` | SHA-256 of the canonical JSON: the determinism check |
| `GameState.to_dict()` / `GameState.from_dict(d, invalidate := true)` | the save format; `from_dict` returns `null` for a save newer than `SAVE_VERSION` |

`SAVE_VERSION` is 8; `MIN_SAVE_VERSION` is 6. Floats are written as `"f"` + 16 hex
digits (the float64 bits), so a value reads back bit-exact. In memory the state may use
any structure, as long as `to_dict` / `from_dict` round-trip bit-exact (invariant 7).

## 8. Determinism

Identical save + identical inputs give an identical state (`SaveLoad.state_hash`).
For a caller this means:

- every random draw comes from `state.rng` (`Rng`), never from `randi()` or the clock;
- iteration over a table that decides an outcome is sorted, or follows insertion order;
- the simulation reads no wall-clock time and no presentation value (`day_progress`,
  the camera, a frame count).
