# Kernel interface

How code outside `scripts/kernel/` uses the simulation, and the rules kernel code
follows when it changes the state. Read this before calling the kernel from a screen,
a tool or a test. For how the kernel is built inside, read `KERNEL_INTERNALS.md`.

The **kernel** is the module that simulates every event and every calculation: the
folder `scripts/kernel/`, entered through the class `Kernel`.

## 1. Who may call what

| Layer | Folder | May use | May not |
|---|---|---|---|
| Kernel | `scripts/kernel/` | itself, `DataRepository`, `GameState` | anything in a higher layer (`ui/`, `llm/`, `common/`, the session among them; `tests/test_layers.gd`); threads (`tests/test_threads.gd`) |
| The UI's end of the queues | `Session` (`scripts/ui/session.gd`) | `Kernel`: `post`, `step`, `drain_outbox`, `query` | writing the state; deciding presentation |
| Model seam | `scripts/llm/` | the kernel's validators | the state directly; it is reached only through `CourtVoice` |
| Views | `scripts/ui/`, `scripts/map3d/`, `scripts/war_room/`, `scripts/ledger3d/` | kernel **reads** (static queries, state fields, `Kernel.query`); `session.send` / `session.ask` for every write | writing anything the kernel holds |
| Foundation | `scripts/common/` (art keys, theme, words, drawing helpers, settings) | kernel keys and reads | the state; anything above it (`CLAUDE.md`, "Layers") |

Which view folders may not reach the session, and the tests that check it: `CLAUDE.md`, "Layers".

Three rules hold everywhere:

- **Only the kernel writes the kernel's state.** Code outside `scripts/kernel/` never
  changes the `GameState` a `Kernel` holds or anything inside it, by any route: not an
  assignment, not `append` / `erase` / `clear` on a table, not a write through a local
  variable that holds part of the state. A write is a command on the inbound
  queue. A test or a tool arranges a fixture the same way, with the `fixture` command
  (`session.fixture(func(s: GameState) -> void: ...)`), which runs inside a step.
  Two checks enforce this: a source scan (`test_kernel_access.gd`) and the write
  seal (section 2.5).
  A test that calls a rule directly may write a `GameState` that no `Kernel` holds
  (`SuiteData.campaign`, `GameState.new()`): it has no queue and no seal. Once a kernel
  takes it (`adopt_state`), the rule above holds for it.
- **Writes are queued; reads are not.** A read changes nothing, so it is synchronous.
- **The kernel decides; the model only words.** Model output enters the kernel only
  as validated action codes, clamped tone deltas (±3) and world deltas on paths listed
  in `data/realm/world_schema.csv` (CLAUDE.md invariants 1, 2).

## 2. The kernel: `Kernel`

`Kernel` (`scripts/kernel/kernel.gd`, `RefCounted`) holds `data: DataRepository`,
`state: GameState`, `engine: TickEngine` (the day and month machinery) and
`current_report: TickReport` (the last month closed, `state.month_report`, saved with the
reign; null before a reign's first month closes). One kernel runs one campaign; a test may make its own
with `Kernel.new(repo)`.

### 2.1 The queues

| Member | What it does |
|---|---|
| `post(kind, args := []) -> int` | puts a command on the inbound queue; returns its id |
| `step()` | takes the **whole** inbound queue and runs it in the order posted; a command posted during the step waits for the next one |
| `drain_outbox() -> Array[Dictionary]` | the outbound queue, emptied |
| `query(kind, args := []) -> Variant` | a computed read, synchronous; returns values or copies, never a reference into the state |
| `revision: int` | counts the commands that changed the state the views mirror (not the war room's plans) |
| `has_pending() -> bool` | whether commands wait |

An id is the kernel's own sequence number, 1, 2, 3 …: unique within one kernel and
deterministic. A command's reply goes out as `{id, kind, reply}`. An event the kernel
raises by itself goes out as `{id: 0, kind, payload}`, before the reply of the command
that raised it.

`preview_campaign(seed) -> GameState` is the one read that hands out a whole state: the
campaign `start_campaign(seed)` would begin, made once, for the title to show. Nobody
writes it; the start then takes this very state, so a campaign the title has shown is not
made twice. It is dropped when any reign begins.

The kernel is single-threaded. Every caller runs on the main thread; a worker thread
hands its result to the main thread before anything is posted, and never reads the state:
it is given the values it needs when it is made (`FrameLabour`, `UI.md`; `tests/test_threads.gd`).

### 2.2 Commands

The `kind` is the name; `args` the parameters in order. Replies:

| Area | Command (args) | Reply |
|---|---|---|
| Campaign | `start_campaign(seed := 42)` | `Kernel.Result`: `OK`, or `CAMPAIGN_INVALID` with `last_error_detail` |
| | `load_campaign(path)` | `Kernel.Result`: `OK`, `NO_SAVE`, `MAP_MISSING`, `PERSONNEL`, `ORGANIZATION`, `OUTDATED`, `CAMPAIGN_INVALID` |
| | `save_campaign(path, resume_speed := 1)` | `bool`; writes `GameState.to_dict()` as one JSON file |
| | `restart()` | — ; drops the reign |
| Day | `advance_day(parts := 0)` | a `DayReply`: the day's news, `ticked` on a month's last, its `status` (`Progress`); with `parts` > 0, `RUNNING` until the day's last part (section 5) |
| | `next_tick()` | `TickReport`, or `null` when a decision blocks the month |
| | `resolve_battle_decision(token, choice)` | a `DecisionReply`: `ACCEPTED`, `DUPLICATE`, `STALE`, `INVALID` (its `error` says why) or `FAILED`, and the decision's `kind`; for a parley a `BattleParley.Reply`, whose `talk` says how the envoys' step ended (`BattleEnvoysView.result` puts it in messages), because the battle it ends is no longer in `battle_view`, and whose `rite` is what the king did (`BattleKingsRite.perform`), `{}` for nothing |
| | `apply_event_choice(choice_id)` | an `OrderOutcome.OfEvent`: the event's `effects` (a `show_manor` deed names the manor the screen should open), the `drift` of opinions and the choice's authored `pose` (a `talk_poses.csv` code or `""`); `null` when no such choice waits |
| Orders | `try_execute(req: ActionRequest)` | an `OrderOutcome`: what the order did, or refused with its reason; `validate` first, then `execute` |
| | `form_army_group(codes)`, `disband_army_group(id)` | selection groups; bookkeeping, not orders |
| | `move_to(location_code)` | `bool` |
| | `hear(speaker, text, heard_by)`, `apply_order(answer: CourtAnswer)` | a typed order's two halves (section 4.4) |
| War room | `plant_draft`, `plant_front`, `strike_draft`, `discard_drafts`, `restore_drafts`, `deploy_drafts` | the pencilled orders |
| | `place_plan_piece`, `move_plan_piece`, `edit_plan_piece`, `remove_plan`, `clear_plans`, `draw_plan`, `reshape_plan`, `shift_plan`, `restyle_plan`, `restore_plans` | the annotations: a new id, `true`, or a count when the write landed (`Kernel.landed`) |
| Letters | `mark_missive_read(id)`, `mark_missives_seen(id := -1)` | — / whether any was unseen |
| | a letter's offered orders (`Missive.orders`): read with `MissiveBoard.orders_of`, each an `OrderOffer` checked against the state now, as a card's are; a button sends its `request` by `try_execute` | — |
| Council | `mark_matters_heard(ids, all := false)` | — ; the ministers `ids`, or with `all` the whole council, have been heard on the month's matters (`state.heard_ids`, `heard_all`; a month's close clears them) |
| | `keep_council_phase(phase)` | whether anything changed; the phase of the council's help the king keeps whatever the month is, `""` to let it follow the months (`CouncilPhase`, `state.council_phase_kept`); bookkeeping, not an order |
| Chapter | `mark_card_seen(card_id)` | whether the player went on from the card (`ChapterCards`) for the first time |
| Tests, tools | `fixture(edit: Callable)` | — ; `edit(state)` runs inside the step. `scripts/` never posts it |
| | `hold_day_before_month_end(day_ceiling)` | whether the day rolled back (`tools/map3d/bench.gd`) |

What says whether something was done is an `Answer`: `is_ok()`, and `error`, the message why
not. One that brings something back is a small class that extends it, in its giver's file.
`Progress` is the answer of what may stop short of its end (a day, a battle's step), with its
`status` and the `decision` it waits for.

`Result.OK` is `0`: compare with `== Kernel.Result.OK`, never as a bool.
`last_error_detail` is the kernel's reason, as data: a message, or a String from a source not moved yet (`docs/design/I18N.md` §9, step 22); `CampaignMessages` words it.

### 2.3 Queries

| Query (args) | Returns |
|---|---|
| `pending_decision()` | the decision the day waits on (`{token, kind, battle_id, choices, ...}`), `{}` when none. `kind`: `encounter` (a face-off's notice, `continue`), `battle_event` (`BattleEvents`), `parley` (`BattleParley`), a `step` at a time: `envoys` (`BattleEnvoys`: `called` is the enemy's opening, `pay:<gold>`, `truce`, `leave` or `defiance`; choices `accept`, `offer:<term>`, `refuse`), then `duel` (`called` is the enemy's champion; choices `champion:<id>`, `pass` or `refuse`), then `rite` (`BattleKingsRite`: choices `raise:<id>`, `pray`, `strike`, `pass`), `tactics` (`BattleTacticChoice`: the choice `commanders` takes every commander's pick, and `<unit>=<tactic>,…` names some or all) |
| `battle_view()` | a `BattleView` (`BattlePresentation.snapshot`): what the crown knows of its battles, made new for each call from copied facts and delivered estimates, never battle truth. `decision` is the waiting decision as its window shows it, a `DecisionView` by kind (`BattlePresentation.decision` makes the same of `pending_decision()`); the war room reads a unit's tasks as a `TaskView` and prices one with `BattlePresentation.task_quote` |
| `event_costs()` | what each choice of the pending event would take: choice id -> `EventSystem.Cost`; `{}` when none waits. A what-if: each choice is answered on a copy |
| `order_cost(req: ActionRequest)` | what the order would take now, as an `EventSystem.Cost`; null when it would be refused. A what-if: it is run on a copy |
| `review_drafts()` | the war room's resolutions as they would be sealed now: a what-if |

Static reads (`Units.row`, `Units.position_of`, …) stay what they are: section 6.

### 2.4 Events

| Event | Payload | When |
|---|---|---|
| `reign_began` | `"new"`, `"loaded"` or `"ended"` | a campaign started, loaded, or was dropped |
| `month_closed` | `TickReport` | a month closed |
| `order_explained` | `OrderLessons.Said`: the `speaker`, the `changes` as messages and the `lesson`, whose line the talk words | an order carried out by `try_execute` or `apply_order` is the first of its kind while the council explains (`COUNCIL_SYSTEM.md`, "Scaffolding decay"); it comes before the order's reply |
| `decision` | the pending decision, `{}` when none | the pending decision changed |
| `day_stopped` | the kernel's error, a message or a String | a kernel error stopped the day; `CampaignMessages.day_stopped` words it |
| `plans_changed` | — | a war-room plans write landed |
| `missives_seen` | — | letters went from unseen to seen |

A view that mirrors the state redraws on a new `revision`, not on an event, and decides
what changed itself with a cheap change key (section 6.3).

### 2.5 The write seal

In debug builds and in the test suite (`Kernel.check_writes`), the kernel hashes
every saved field of its state (`GameState.fingerprints()`) at the end of every step and
checks the hashes at the start of the next. A day run in parts is checked before its
first part and sealed after its last. A write between two steps, by any route, fails an
assertion that names the two steps and the fields written.
Release builds skip the check, and so does the map's bench (`tools/map3d/bench.gd`), which
times what a player's build runs.

## 3. The UI's end: `Session`

A `Session` (`scripts/ui/session.gd`) holds one running `Kernel` (`session.kernel`), the
play clock (`session.clock`, section 3.2) and the model seam. It changes no state.

There is no global session. A view finds its own in the scene tree:

- `Session.provide(node, s)` makes `node` the provider of `s` for everything under it.
- `Session.of(node)` walks up from `node` to the nearest provider and returns its
  session, or null when there is none.
- A view looks it up once, as it enters the tree: `var session: Session`, set by
  `session = Session.of(self)` in `_enter_tree`. A lookup walks the tree, so nothing
  calls `Session.of` per read (no getter). A node used before it enters the tree is
  handed its session by whoever makes it (`view.session = session`).
- `GameRoot` uses a session provided above it if there is one; otherwise it makes its
  own in `_enter_tree`, before its children enter. Either way it provides it.
- A tool's root node makes one with `Session.make_on(self)`: a child, provided on it.
- A test file extends `SessionTest` (`tests/session_test.gd`): the test node provides
  the file's own session, made with the suite's settings when the test enters the tree.
  A node a test never adds to the tree has no provider above it: the test provides on
  it directly.
- A static helper has no node to ask: it takes the session, or the `data` and `state`
  it reads, as arguments.

In `scripts/`, only `GameRoot` and `Session` make or provide a session; two sessions
can run side by side, each on its own kernel (`tests/ui/test_session_lookup.gd`, which
also checks that nothing names the old `Game` autoload).

### 3.1 Sending and receiving

| Member | Use |
|---|---|
| `send(kind, args := [], on_reply := Callable()) -> int` | post a command; `on_reply(reply)` runs after the step that runs it |
| `await ask(kind, args := [])` | post a command and wait for its reply (the next frame at the latest). The caller is a coroutine from there on |
| `run(kind, args := [])` | post, step at once and return the reply. Only for `PlayClock` (a day's result decides whether the next runs), tools and tests (`test_kernel_access.gd`) |
| `pump()` | step the kernel if anything waits and deliver what came out; `Session._process` calls it once a frame |
| `on(kind, handler)`, `off(kind, handler)` | a handler for an event kind (section 2.4), or for `&"revision"` (no argument). A handler whose object is freed is dropped |
| `fixture(edit := Callable())` | tests and tools: the `fixture` command, run at once |
| `take_lessons(speaks)` | the explanations of orders no talk has said yet, handed over once, of whoever the callable lets speak. The session keeps them from `order_explained` until then |
| `kernel` | the running `Kernel`: a view reads the state through it (`session.kernel.state`, `session.kernel.data`, section 6); the session keeps no forwards |

Delivery happens only in `pump`, after a step has finished: no handler runs while the
kernel is half-way through a change. In a pump, the replies and events go out in the
order the kernel produced them, then `revision` handlers once if it moved.

Two places step the kernel: `Session.pump` and `Session.run`. In `scripts/`, only
`play_clock.gd` calls `run`; every other write is `send` or `ask`.

### 3.2 The clock

Time flows; there is no End Turn. The kernel never sees a second (invariant 2): the
clock is the player's pacing and lives outside it, in `PlayClock` (`session.clock`).
`GameRoot._process` (`scripts/app/game_root.gd`) steps it; it runs each due day with `session.run(&"advance_day", …)`.

A day's end is spread over frames: it is a work of `FrameShare` (`UI.md`, "What can wait"), one
part of the day a step; without a share it runs whole, as in the test suite. It begins before the day is out,
by a little more than the last one took, so the day is settled about as it ends. Until it
completes `settling` is true and `revision` does not move. The day goes on on the map
meanwhile: a part walks what it already knows of the day (its march, its ride) and takes nothing new from the state (`Map3DGameView.settling`). A day caught
part-way by a pause or a menu still runs to its end.

| Member | Meaning |
|---|---|
| `speed`, `set_speed(speed) -> bool` | 0 paused, 1, `time_speed_fast`, `time_speed_faster`; refused while held. A change of speed or a stop keeps the share of the day already gone; a stop forgets whole days banked (a long frame's), so none runs in a burst after it |
| `resume_speed`, `set_resume_speed(speed)` | the speed Space resumes at; saved with the campaign |
| `day_progress`, `set_day_progress(share)` | share of the current day gone, 0..1; presentation only. A stopped clock holds it, so all the map draws from it stands still |
| `banked()`, `forget_banked()` | the days banked toward the next one: `day_progress` is this number held to 0..1. It passes 1 when a day settles late and falls under 0 when one settles early, so what must never stop or step back reads it (the marches). Forgetting it puts the day back to its dawn: a report, a battle decision, a day that stops short and a new reign do |
| `hold(who)`, `release(who, force := false)`, `is_holding(who)`, `held` | named holds ("ledger", "war_room", "recruitment", "battle_decision", "simulation_error"); a held clock does not start |
| `speed_changed(speed)`, `held_changed(held)` | its own signals |

The session keeps the clock in step with the kernel: a `decision` event holds it
("battle_decision") or lets go; `day_stopped` holds it ("simulation_error");
`reign_began` stops and unholds it; an accepted `resolve_battle_decision` stops it,
and a face-off's notice runs it on at the resume speed.

### 3.3 Notifications between views

`news_published(said)` (through `session.publish_news`, which takes a message, never a
worded line, and lets `Msg.ok()` pass unsaid), `menu_requested`,
`realm_card_requested` and `battle_view_requested(regiment)` are signals on the session.
They are UI to UI and carry no kernel state.

## 4. Orders

### 4.1 `ActionRequest`

```gdscript
var req := ActionRequest.make("ARMY_MARCH", {"regiment": code, "dest_px": at, ...}, target)
session.send(&"try_execute", [req], func(outcome: OrderOutcome) -> void: ...)
```

`ActionSystem.validate(req, state) -> Dictionary` returns a message (`Msg`,
`{key, params}`): `Msg.ok()` (key `""`) when the order is legal, else the refusal's key
and its params. Test it with `Msg.is_ok(m)`; the screens word it with `Words.text`.
`validate_place` is the same for a war-room pencil. Every field that carries the refusal
on (`try_execute`'s `error`, `OrderPipeline`'s `rejected[].error`, `WarDrafts.review`'s
`refusal`, a draft's `refused`, `WarFront.plant`'s `refused`, `MapObjects`' action
`error`, the `reason` of a battle view's order) carries the message. How messages, keys and
translation tables work: `docs/design/I18N.md`.
`ActionSystem.execute(req, state) -> OrderOutcome` returns what the order did: `ok`, or the
`error` it was refused with; its `effects` in order, each an `Effect` with its `reason`; and
the `drift` of opinions. `outcome.under("treasury")` answers what moved under one metric,
`effect.line(data)` the ledger's line. A clicked suggestion is a real `ActionRequest` with real
parameters: always legal, always affordable, no model call.

### 4.2 Action codes

The codes `ActionSystem` handles, by area. Each has a row in
`data/realm/order_costs.csv` (its cost, CLAUDE.md invariant 8); most also have an
ideological signature in `data/realm/action_signatures.csv` (how each ideology in the
council feels about it, which drives opinion drift).

| Area | Codes |
|---|---|
| Army | `ARMY_MARCH`, `ARMY_GARRISON`, `ARMY_STANCE`, `ARMY_SEAT`, `ARMY_RECRUIT`, `ARMY_TASK`, `ARMY_TASK_CANCEL`, `SIEGE_PLAN`, `SIEGE_ASSAULT`, `LEVY_RAISE` |
| Supply | `SUPPLY_POINT_SET`, `SUPPLY_POINT_CLEAR`, `SUPPLY_CARRY_SET`, `WORKSHOP_RATE` |
| Battle | `BATTLE_ORDER`, `BATTLE_FORMATION`, `BATTLE_TASK`, `BATTLE_TASK_CANCEL` |
| Prisoners | `PRISONER_PROPOSE`, `PRISONER_RESPOND`, `PRISONER_SETTLE` |
| King | `KING_MOVE`, `KING_FOLLOW`, `KING_SAFE_DEPARTURE` |
| Houses' men | `HOUSE_SUMMON` (`house`, optional `regiments`: rides by courier, answered on arrival by `HouseSummons`), `HOUSE_COUNTER` (`house`, `offer` = `gold`\|`manor`\|`forgive`, `gold` or `manor`: answered at once, once per short answer), `HOUSE_SEND_HOME` (`house`, optional `regiments`: they march home, `HouseLevies.send_home`), `CROWN_SEND_HOME` (no parameters: the crown's own that stand idle march home, `IdleRegiments.send_crown_home`) |
| Manors and economy | `MANOR_BUY`, `MANOR_SELL`, `MANOR_BUILD`, `MANOR_SEIZE`, `MANOR_FOCUS`, `MANOR_DEMOLISH`, `MANOR_RUSH`, `BUILD_ECONOMIC`, `GOODS_BUY`, `GOODS_SELL`, `GOODS_GIVE`, `TREASURY_GIFT` (`gold`: from the king's own purse to the treasury), `ROYAL_RELIEF` (no parameters: `relief_gold` from the treasury for `relief_contentment`, once in its `cooldown_ticks`), `TOWN_WALL` (`town`: begins a wall round an open town of the realm, `TownWalls`), `TRADE_ROUTE_SET`, `DUES_PRESS`, `DUES_FORGIVE` |
| Foreign realms | `REALM_GIFT` (`kingdom`, `gold`: the gold goes to the realm, its standing rises by `ForeignCourts.gift_worth`), `TRIBUTE_SET` (`kingdom`, `gold`, `months`; `gold` 0 ends it: paid at the month's end by `ForeignCourts.settle_month`) |
| Credit | `LOAN_BORROW` (`lender` = a house's family, `guilds` or a foreign kingdom, `gold`, `security` = `{manor: cell}` or `{tariff: burg}`: answered at once by `CrownLoans.borrow`), `LOAN_REPAY` (`loan`: all the crown owes on it, a loan in default included, `CrownLoans.repay`), `AID_ASK` (`occasion` = `knight`, `ransom`, `marriage` or `other`: `HouseContract.ask_aid`) |
| Governance and law | `GOVERNOR_SET`, `LEDGER_AUDIT`, `LAW_SET` |
| Court | `COUNCIL_CONSULT`, `COUNCIL_DEBATE_RULE` (`side` = one of the two ministers who argue, or `neither`: ends the debate in `state.debate`, `CouncilDebates`), `CHARACTER_REWARD`, `CHARACTER_PUNISH` (`mode` = `reprimand`, `imprison` or `exile`) and `CHARACTER_FREE` (their target is the person, `Punishments`), `CHARACTER_CONFIDE`, `CHARACTER_INVESTIGATE` (its target is the person: the Spymaster writes some days later, `Inquiries`), `RECRUIT_COURTIER` (`seat`, `candidate`: fills an empty seat, `CouncilSeats`) |
| Factions | `FACTION_NEGOTIATE` (`faction`, `terms` = `all`\|`part`: decrees the faction's demand, or half of the way to it), `FACTION_SPLIT` (`faction`, `character`: buys a member away); both `FactionOrders`, answered at once |
| Spies | `SPY_SEND`, `SPY_MISSION` |
| Events | `EVENT_CHOICE` (through `OrderPipeline`) |

The action tables also hold rows that no system executes: `ActionSystem.UNBUILT`
(not built yet) and `ActionSystem.RETIRED`. `validate` refuses them before any cost
(`order.refused.not_built`, or the retired order's own reason), and the model's
catalog, its promises and the dossier's tools leave them out by asking
`ActionSystem.executes`. The kinds of `ARMY_TASK` that nothing carries out are refused
in the same way (`ActionSystem.UNBUILT_TASKS`; `task_kinds` gives the others). A code or
a kind leaves its list with the change that builds it (`test_unbuilt_orders.gd`).

### 4.3 Paid retries are replays

Orders that spend or reserve (recruitment, battle orders, battle and army tasks,
prisoner actions) carry a request id. A repeated request returns the saved outcome
and spends nothing; the same id with a different request is refused. The receipts
live in the state (`military_events`, `battle_orders`, `unit_tasks`, `army_tasks`,
`recruitment_projects`, `prisoner_events`).

### 4.4 A typed order (the model)

`Session.submit_free_text` → `CourtVoice` → `Voicer` makes **one** model call that returns a
narrative and its impacts. The words the player typed reach the kernel first, as the
`hear` command; the model's answer, a `CourtAnswer`, reaches it as `apply_order`. It carries the event that waited as the king spoke (`event_id`): a choice in it answers that event and no other. `ResponseValidator`
makes it of the model's text and keeps only legal action codes, clamped deltas and schema-listed world paths on the
player's realm. Inside the kernel, `OrderPipeline.apply_order` executes the actions, applies the world deltas through `WorldLedger`, applies the
court reaction, charges the generic cost if nothing else cost anything, and returns the
ledger lines that actually applied. The screen prints the narrative and then those
lines, so an overreaching narrative shows as such. Low-stakes minister lines use
`TemplateVoicer` (no call). Without an API key the game runs offline.

A council debate has a call of its own, `Session.voice_debate` → `Voicer.debate`: it returns the words of the two
ministers (`DebateLines`), which the screen posts as `hear`, and nothing that changes the state.

## 5. The day and the month

`TickEngine.resolve_day(state)` runs one day as a saved, resumable transaction
(`state.day_resolution`, `DayResolution.PHASES`). The phases, the tactical substeps
and the month settlement are listed in `KERNEL_INTERNALS.md` §6. For a caller:

- one call ends the current day, unless it blocks on a decision;
- with `parts` > 0 a call runs that many parts (a phase, a piece of a long one,
  or of a tactical substep the march with its contacts, then each battle) and replies
  `running` while more are left; the day ends exactly as one run whole. Between
  parts no command meets half a day: the kernel runs the rest of the day before any other
  command, and the next `advance_day` gives that day's reply;
- a blocked day is saved half-done; saving and loading in between is allowed, and the
  day resumes at the same phase, substep and battle;
- the thirtieth day's end closes the month (`TickReport`);
- `resolve_decision(state, token, choice)` accepts a decision once; a stale or
  repeated token changes nothing.

## 6. Reading the state

### 6.1 Rules

- Read through a kernel query when one exists; it applies visibility, defaults and
  canonical ids. Read a `GameState` field directly only for a change key or when no
  query exists.
- Never keep a reference to a state dictionary across a new `revision`; the kernel may
  replace it.
- The player sees only what reached the king. `Intel`, `Sight` and
  `BattlePresentation` decide that; a view never reads `foes` or `battles` to show the
  enemy's truth.

### 6.2 The common queries

| Need | Call |
|---|---|
| A unit's roster row / its record | `Units.row(repo, code, state)`, `Units.record(state, code)`, `Units.record_or_start(repo, state, code)`, `Units.at_m(repo, state, code)`, `Units.can_fight(repo, state, code)` |
| The player's or a realm's units | `Units.regiments_of(repo, realm, state)`, `Units.piece_of`, `Units.arm_of` |
| One thing on the map: a pick, a selection, a card's or an order's target, a letter's subject | `MapTarget`: a constructor for each kind, `same_as`; what the map knows of it now, `MapTargets`: `on_map`, `label`, `realm_in`, and `MapManors.province_at`; a letter's is `Missive.subject`. Two kinds lie nowhere on the map and only a letter is about them: a flow of the LEDGER and a faction |
| Positions | `Units.position_of`, `MapCoords.metres_to_pack`, `MapCoords.pack_to_metres`, `MapCoords.metres_per_pack_px`, `ArmyRoute.order_of`, `ArmyRoute.curve_px` |
| Counts | `ArmySystem.fit_count`, `ArmySystem.wounded_count`, `MilitaryRoster.fit(state, code)`, `MilitaryRoster.living(state, code)`, `MilitaryQuality.profile` |
| Commander, cohorts | `UnitRoster.commander_of(state, code)`, `UnitRoster.cohort_ids_of(state, code)` |
| Battles | `Battle.of(state, code)`, `Battle.by_id`, `BattlePresentation.snapshot`; a unit's strength as the crown knows it: `KnownStrength.of(repo, state, battle, code)`, and of a foe in a battle that is over: `KnownStrength.of_record(repo, record, side)` |
| Land and towns | `MapManors.province_of`, `MapManors.owner_of`, `MapManors.label_of`, `MapManors.crown`, `MapOwnership.owner_of`, `MapTerrain.is_water`, `MapTerrain.cell_center` |
| Supply | `SupplyLines.line`, `SupplyLines.road_between_px`, `SupplyRoad.of`, `SupplyRoad.months`, `SupplyRoad.route_px`, `RoadLoss.of` |
| Letters | `MissiveLog.find`, `Calendar.date_of_day` |
| World ledger | `WorldFigures.value_of(repo, state, path)` |
| Laws | `LawSystem.def`, `CampLaws.received` |
| War room | `WarDraft.of`, `WarDrafts.any`, `WarPlans.*`, `WarGround.side_at`, `WarGround.on_land`, `WarSheets.series`, `WarRoom.on_sheet`, `WarFront.*` |
| Costs | `OrderCost.gold_of`, `OrderCosts.opinion_seats_of` |

### 6.3 Change keys

A new `revision` says only that something changed. A view rebuilds when its key changes:
`[state, state.absolute_day(), StateRecord.revision_of(state.regiments), ...]`, and works the key out only
when the revision moved: hashing the tables is the dearer part. The 3D map is fed the
revision with the state (`MapScreen.feed_from`) and keeps its keys through
`Map3DContext.per_revision`; a state with no kernel behind it (a test's, the title's
preview) is fed none, and its keys are worked out on every read. For the typed tables:

- `military_cohorts.hash()` sees every change: a stored cohort is replaced, never
  edited in place.
- `military_rosters` objects are edited in place: add `UnitRoster.revision`, which every
  roster write bumps.

## 7. Changing the state from kernel code

### 7.1 Every change has an owner and a reason

- A table has owners; other systems call the owner's function. The owners of the
  typed tables are enforced by source scans (section 7.3).
- Every opinion change, land or manor move, world-ledger write and population change
  carries a reason when it is made (invariant 4): `MapOwnership.set_owner(..., reason)`,
  `WorldLedger.apply(repo, state, path, delta, reason, source)`,
  `Character.change_opinion(delta, reason, tick)`.

### 7.2 All-or-nothing: `StateTx`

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
  is next assigned. `begin` raises a kernel error if another transaction is still open
  on the same state.
- A transaction may begin on another's `work`. Its commit hands the journal to the outer
  transaction, which can still undo it.
- A what-if that never commits takes `StateTx.trial(state)`, an independent copy.
- Never copy a state through `from_dict(to_dict())` (`test_state_tx.gd` refuses it).

### 7.3 The typed tables

| Table | Element | Write rules |
|---|---|---|
| `military_cohorts` | `MilitaryCohort` | owners: `MilitaryRoster`, `MilitaryReorganization`, `MilitaryBootstrap`, `PrisonerDisposition`, `TownMilitia`, `GameState`. A stored cohort is replaced by an edited `clone()`, never edited in place. |
| `military_rosters` | `UnitRoster` | only through its methods: `add_cohort`, `remove_cohort`, `set_cohorts`, `appoint`, `set_commander_cohort`, `set_living_cap`, `vacate`, `clear_vacancy` |

Table entries are written only with `StateTx.put(table, key, value)`,
`StateTx.drop(table, key)` and `StateTx.clear(table)`. Guards:
`test_military_cohort.gd`, `test_unit_roster.gd`, `test_state_tx.gd`.

Fields are read directly: `cohort.fit`, `cohort.count_of(status)`, `cohort.has_person()`,
`roster.commander_id`. A typed record has no `get(key, default)`.

### 7.4 Tests

- Build typed records from dicts: `MilitaryCohort.from_dict({...})`,
  `UnitRoster.from_dict({...})`.
- Snapshot them by value: `GameState.cohorts_to_dict(state.military_cohorts)`,
  `GameState.rosters_to_dict(state.military_rosters)`. A deep `duplicate()` of a table
  of objects shares the objects.
- A test that runs the kernel or puts a view in the tree extends `SessionTest` and uses
  its `session` (section 3).
- A campaign for a test: `SuiteData.campaign(repo, seed)` returns a copy of a cached
  campaign; `SuiteData.repo()` a copy of the loaded data with the battle stand-off off,
  `SuiteData.loaded()` one exactly as loaded.

## 8. Saves

| Call | Contract |
|---|---|
| `SaveLoad.save_game(state, path)` | `JSON.stringify(state.to_dict(), "\t", true, true)`: sorted keys, one file |
| `SaveLoad.load_game(path)` | a `GameState` or `null`; `SaveLoad.last_error` is `"missing"`, `"corrupt"` or `"outdated"` |
| `SaveLoad.state_hash(state)` | SHA-256 of the canonical JSON: the determinism check |
| `GameState.to_dict()` / `GameState.from_dict(d, invalidate := true)` | the save format; `from_dict` returns `null` for a save newer than `SAVE_VERSION` |

`SAVE_VERSION` and `MIN_SAVE_VERSION` stand in `game_state.gd`. Floats are written as `"f"` + 16 hex
digits (the float64 bits), so a value reads back bit-exact. In memory the state may use
any structure, as long as `to_dict` / `from_dict` round-trip bit-exact (invariant 7).

## 9. Determinism

Identical save + identical inputs give an identical state (`SaveLoad.state_hash`).
For a caller this means:

- every random draw comes from `state.rng` (`Rng`), never from `randi()` or the clock;
- iteration over a table that decides an outcome is sorted, or follows insertion order;
- the simulation reads no wall-clock time and no presentation value (`day_progress`,
  the camera, a frame count).
