# Architecture changes

The running log of the architecture cleanup that started on 2026-12-03. Every step
records what structure was **removed**, what was **moved** and **where to**, which
files changed, and what to run. Read it before changing structure: when an older guide,
spec or comment still names a class listed here as removed, this log wins.

Decisions: Tommy, the architecture lead. Each step is one PR.

## The boundary this cleanup enforces

**The engine stops at the regiment.** The simulation (`scripts/engine/`) holds
regiment-level state — position in whole metres, strength, formation, facing, the battle
groups the rules fight with — and emits interaction metadata (who is in contact with whom,
charges, volleys, losses, retreats). Everything finer is the 3D map's (`scripts/map3d/`):
where each figure stands, how it walks and turns, how it meets the ground. The 3D side
derives that detail from the regiment state and the metadata; it is never saved and never
fed back into the engine.

The **body layer** (cluster formations, steps CF01–CF06 and ACT-*) broke this rule: it
modelled every regiment as rows of "bodies" with slots, anchors, micro-degree facings and
locomotion timelines inside the engine, and a 3D proof chain (the royal "upright carrier")
pinned the SHA-256 of five engine files to certify the king's horse placement. Production
never ran it (no campaign carries `military_migration.body_version`), but the battle and
army code borrowed its helpers. The whole layer is removed.

## How to read it

Each section below is one structural step, in the order it landed, with its issue and
its breaking changes. The rules those steps set are stated in `CLAUDE.md` and the
architecture documents (`KERNEL_INTERFACE.md`, `KERNEL_INTERNALS.md`); this log keeps
why they changed and what a branch in progress must do. The first sections, up to step
14, were written on the first architecture branch and keep its folder names
(`scripts/engine/` is `scripts/kernel/`, `Game` is the kernel).

## Step 1 — the 3D map no longer reads the body layer

**Date:** 2026-12-03.
**Behaviour change:** none in an ordinary campaign. The 3D map's opt-in candidate mode
(`Map3DLayerUnits.set_candidate_bodies`, called only by tests and a tool) is gone.

### Moved

| From | To | Notes |
| --- | --- | --- |
| `Map3DCandidateGait.policy`, `_policy`, `admitted_phase`, `KEYS` (`scripts/map3d/map3d_candidate_gait.gd`) | `Map3DLocomotionPolicy` (`scripts/map3d/map3d_locomotion_policy.gd`, new) | Same logic. The contact-bound check no longer calls `BodyMotion._loco_integer`; it checks a positive whole number itself. |
| `Map3DCandidateGait._skeleton` | `Map3DLocomotionPolicy.skeleton` | Renamed (public). |
| `Map3DCandidateBodies._geometry` (its non-candidate branch) | `Map3DLayerUnits.group_geometry` (inlined) | The developer capture of battle-group pieces. |
| Policy tests in `tests/map3d/test_body_paths.gd` (`admitted_phase` hand cases, every arm has a policy, refusals) | `tests/map3d/test_locomotion_policy.gd` (new) | Now covers all eight arms in `unit_locomotion.csv`. |

### Removed

- `scripts/map3d/map3d_candidate_bodies.gd` (`Map3DCandidateBodies`): sampled and posed
  body rows on the 3D map.
- `scripts/map3d/map3d_candidate_gait.gd` (`Map3DCandidateGait`): the candidate figure's
  gait; its production part moved to `Map3DLocomotionPolicy` (above).
- `scripts/map3d/map3d_body_bridge.gd` (`Map3DBodyBridge`): the inactive ACT-PROJECTION
  bridge.
- From `Map3DLayerUnits`: `set_candidate_bodies()`, `_sync_candidate_action()`, the
  `_candidate_bodies / _candidate_committed / _candidate_samples / _candidate_history /
  _frame_dt` fields, and the candidate branches in `_roster_key`, `_place`, `step`,
  `_piece_of`, `_sync_action`. A unit with no battle-group sample now falls back to its
  formation piece directly (it used to ask `Map3DCandidateBodies.sample_candidate`, which
  always answered "fallback" outside a body world).
- From `Map3DBattleGroups`: the `candidate_bodies` piece flag and the `yaw_udeg`
  fractional-facing branch in `_target` / `saved_xz` (only candidate samples carried it).
- `tests/map3d/test_body_paths.gd`, `tools/map3d/body_paths_fixture.gd`.
- **The royal "upright carrier" proof chain** — ten files that certified, with interval
  arithmetic, that the royal regiment's mounted king model stays upright with its hooves
  on the terrain while following a `BodyMotion` route. No production code called them.
  Their `Map3DRoyalCarrierSource._SOURCES` table pinned the SHA-256 of nineteen source
  files (five in the engine: `army_system.gd`, `body_motion.gd`, `unit_bodies.gd`,
  `march_path.gd`, `war_front.gd`), so any edit to those files made the proof report
  `UNAVAILABLE`. With the chain gone, **no source file is hash-pinned any more.**
  - `scripts/map3d/map3d_royal_upright_carrier.gd` (`Map3DRoyalUprightCarrier`)
  - `scripts/map3d/map3d_royal_boundary_input.gd` (`Map3DRoyalBoundaryInput`)
  - `scripts/map3d/map3d_royal_carrier_pullback.gd` (`Map3DRoyalCarrierPullback`)
  - `scripts/map3d/map3d_royal_carrier_source.gd` (`Map3DRoyalCarrierSource`)
  - `scripts/map3d/map3d_royal_carrier_bounds.gd` (`Map3DRoyalCarrierBounds`)
  - `scripts/map3d/map3d_royal_reference_phase.gd` (`Map3DRoyalReferencePhase`)
  - `scripts/map3d/map3d_royal_native_jets.gd` (`Map3DRoyalNativeJets`)
  - `scripts/map3d/map3d_royal_jet_input.gd` (`Map3DRoyalJetInput`)
  - `scripts/map3d/map3d_royal_jet_math.gd` (`Map3DRoyalJetMath`)
  - `scripts/map3d/map3d_royal_locomotion_source.gd` (`Map3DRoyalLocomotionSource`)
  - `tools/units3d/royal_native_arithmetic/` (the native-arithmetic prover the chain relied on)
  - their tests: `tests/map3d/test_royal_upright_carrier.gd`, `test_royal_boundary_input.gd`,
    `test_royal_carrier_pullback.gd`, `test_royal_reference_phase.gd`,
    `test_royal_native_jets.gd`, `test_royal_locomotion_source.gd`,
    `test_royal_native_arithmetic.gd`

  **Kept:** `Map3DRoyalPivot` (`map3d_royal_pivot.gd`), the royal figure's turn pose that
  `Map3DCavalryLocomotion` uses, its `Map3DCavalryPivot` solver, and the asset
  `assets/3D/units/royal/royal_locomotion_source.tres` (read by `Map3DRoyalPivot`).

### Changed

- `scripts/map3d/map3d_unit_turn.gd` — reads `Map3DLocomotionPolicy` instead of
  `Map3DCandidateGait`.
- `scripts/map3d/map3d_pivot_provider.gd`, `map3d_cavalry_locomotion.gd`,
  `map3d_royal_pivot.gd` — comments only (they said the yaw was "BodyMotion's").
- `scripts/engine/data_repository.gd` — comment only (who reads `locomotion_certificate`).
- `tests/map3d/test_unit_turn.gd` — `Map3DLocomotionPolicy.skeleton`.
- `tests/engine/test_heavy_infantry_arm.gd`, `tests/engine/test_militia_arm.gd` — read the
  installed certificate from `repo.unit_footprints[arm].locomotion_certificate` instead of
  `BodyMotion._loco_policy`.
- `CLAUDE.md` — points here; invariant 12 (the boundary above).
- `tests/categories.json` — the route for `tools/units3d/royal_native_arithmetic/*` is gone.
- `tools/test_select_gut_tests.py` — drops the assertion on that route.

`data/army/unit_locomotion.csv` and `unit_footprints.csv` stay: the 3D map's turning
(`Map3DUnitTurn`) and the battle groups' geometry read them.


The PR touches the map3d, engine (one comment), tests and harness paths: `check_pr_gate.py`
allows two subsystems per PR, so its body needs a `scope_reason:` line ("one step of the
body-layer removal, docs/architecture/ARCHITECTURE_CHANGES.md").

The battle-group pieces and the standing turn are visual: they still need a
`visual-review` pass in a local window (root `CLAUDE.md`, "Every visual change").

---

## Step 2 — the engine body layer is gone

**Date:** 2026-12-03.
**Behaviour change:** none in an ordinary campaign. Every removed entry point was an
opt-in "candidate" path called only by tests and tools; no campaign day ran it.
About 4,600 lines of engine code and 33 test scripts are removed.

### Removed — whole files

| File | Class | What it was |
| --- | --- | --- |
| `scripts/engine/unit_bodies.gd` | `UnitBodies` | per-regiment body rows, slots, anchors; the state-copy transaction helper |
| `scripts/engine/body_motion.gd` | `BodyMotion` | body locomotion timelines (micro-degree yaw, fixed-point phases, route sampling) |
| `scripts/engine/body_battle.gd` | `BodyBattle` | the body-battle day boundary |
| `scripts/engine/body_battle_motion.gd` | `BodyBattleMotion` | body movement inside a battle |
| `scripts/engine/body_battle_contact.gd` | `BodyBattleContact` | body-to-body contact and exposure queries |
| `scripts/engine/body_battle_rounds.gd` | `BodyBattleRounds` | body-battle round factors |
| `scripts/engine/body_round_reconcile.gd` | `BodyRoundReconcile` | reconciling a body round with personnel |
| `scripts/engine/body_lifecycle.gd` | `BodyLifecycle` | creating and retiring bodies |
| `scripts/engine/body_load.gd` | `BodyLoad` | loading body worlds |
| `scripts/engine/body_day_driver.gd` | `BodyDayDriver` | the body-world day loop |
| `scripts/engine/cluster_layout.gd` | `ClusterLayout` | cluster-formation planning queries (its only caller was its test) |

### Removed — functions inside files that stay

| File | Removed functions |
| --- | --- |
| `army_ground.gd` | `body_placement_candidate`, `plan_/commit_body_placement_candidate`, every `_placement_*`, `_commit_placement_v2`, `_finish_placement_v2` |
| `army_split.gd` | `initialize_bodies_candidate` |
| `army_system.gd` | every `_body_*`, `_plan_/_commit_body_march`, `plan_/commit_body_march_candidate`, `plan_/commit_locomotion_march_candidate`, `march_intent_candidate` |
| `battle_charge.gd` | every `_candidate_*`, `_settle_candidate`, `intent_candidate` |
| `battle_groups.gd` | `_body_close_front`, `_body_deployment`, `deployment_intent_candidate`, `melee_counts` |
| `battle_ranged.gd` | `counts_candidate`, `_fire_barred`, `_fire_failure` |
| `battle_strength.gd` | `exposure`, `loss_rate` |
| `battle_system.gd` | `_candidate_hostile`, `_candidate_numerator`, `_retreat_candidate_error`, `_retreat_route_candidate`, `candidate_context`, `candidate_power`, `candidate_sources`, `candidate_union`, `retreat_intent_candidate` |
| `battle_task_system.gd` | every `_flank_candidate_*`, `_settle_flank_candidate`, `flank_intent_candidate` |
| `day_resolution.gd` | `_body_decimal`, `body_battle_incompatibility_reason`, `body_march_incompatibility_reason` |
| `enemy_ai.gd` | `spawn_body_candidate` |
| `tick_engine.gd` | `begin_/step_body_battle_candidate`, `begin_/step_body_march_candidate`, `begin_/step_locomotion_march_candidate`, `_begin_body_march_candidate` |

**Kept on purpose:** `BattleSystem.contact_skeleton_candidate` — despite its name it is
the ordinary battle constructor (`BattleSystem._start` calls it).

### Changed

| File | Change |
| --- | --- |
| `battle_task_system.gd` | `flank_route(repo, here, known)` loses its `body_offsets` parameter (only the removed flank candidate passed it) |
| `game_state.gd` | `_raw_battle_value` checks for a whole float inline (was `BodyMotion._loco_integer`); `from_dict` no longer canonicalises a v2 `military_migration.body_motion` timeline. The rest of the body save handling goes in step 3 |
| `tools/battle_stage.gd` | copies the state with `GameState.from_dict(state.to_dict(), false)` (was `UnitBodies._copy`) |
| `tests/engine/test_battle_matchup.gd` | the body-battle-rounds half of the test is gone; renamed `test_resolved_battles_carry_the_matchup_factor` |
| `tests/engine/test_day_resolution.gd` | drops `test_candidate_march_v2_has_distinct_closed_receipt_protocol` |
| `tests/categories.json` | the explicit body tests leave `engine-military`; the `engine-body-day` category is gone |
| `run_tests.sh` | `--fast` no longer names `engine-body-day` |
| `tools/test_select_gut_tests.py` | drops the `engine-body-day` and body-batch assertions |
| `tests/map3d/test_cavalry_locomotion.gd`, `test_royal_pivot.gd` | comments only |

### Removed — tests

`tests/engine/test_body_*.gd` (all 29), `test_unit_bodies.gd`, `test_military_body_load.gd`,
`test_cluster_layout.gd`, `test_physical_damage.gd`.

### Still present, removed in step 3

These still name the body layer but compile and never fire in a campaign:
`GameState.to_dict`/`from_dict` body keys (`body_version`, `body_battle`, `body_round*`,
`body_groups`), `DayResolution.incompatibility_reason`'s `body_battle`/`body_march`
refusals, `TickEngine.BODY_WORLD` and its guards, `SiegeBlockade._camp`'s `body_groups`
check, `repo.cluster_formations` / `cluster_slots` / `cluster_arms`, and the `cluster_*` /
`body_*` balance keys.

---

## Step 3 — no body field in the save, the day or the data

**Date:** 2026-12-03.
**Behaviour change:** none in an ordinary campaign. A save that still carries body keys
(only the deleted candidate fixtures wrote them) now loads with those keys dropped and
plays as an ordinary campaign, instead of being refused by the day loop.

### Removed

| Where | What |
| --- | --- |
| `GameState.to_dict` | the raw (codec-free) copy of `day_resolution.body_battle` and of a battle's `body_round` / `pending_round` / `body_round_plan` when a body round was present |
| `GameState._raw_battle_value` | the whole function (only the body save paths used it) |
| `GameState.from_dict` | the raw imports of `military_migration.body_battle`, `day_resolution.body_battle`, the `body_version` marker, the body-round battle fields, the "body schema" raw `fit` re-read of `military_cohorts`, and the raw `unit_tasks` import under `body_version`. `unit_tasks` is always read with `_whole` |
| `DayResolution.incompatibility_reason` | the `body_battle` / `body_march` refusals |
| `TickEngine` | `BODY_WORLD` and its guards in `resolve_decision`, `resolve_day`, `advance` |
| `SiegeBlockade._camp` | the `body_groups` check |
| `DataRepository` | `cluster_formations`, `cluster_slots`, `cluster_arms` and their loaders |
| `data/battle/` | `cluster_formations.csv`, `cluster_slots.csv`, `cluster_arms.csv` (and their rows in `data/tables.csv`) |
| `data/battle/balance.csv` | `cluster_motion_detour_attempts`, `cluster_motion_clearance_m` |
| `data/army/balance.csv` | the sixteen `body_locomotion_<arm>_turn_q` / `_contact_um` rows (BodyMotion's policy check; the 3D map's policy reads `unit_footprints.locomotion_certificate`, which stays) |

### Added

`GameState.from_dict` drops, if present: `military_migration.body_version` / `body_motion` /
`body_battle`; `day_resolution.body_battle` / `body_march`; a regiment's or foe's
`body_groups` / `body_reconciliation`; a battle's `body_version` / `body_round` /
`body_round_plan`. `SAVE_VERSION` is unchanged (7): no field an ordinary save carries moved.

### Changed

- `tests/engine/test_militia_arm.gd`, `test_heavy_infantry_arm.gd` — drop the `repo.cluster_arms` assertion.

### Kept on purpose

- `unit_body_gap_m` (army balance): despite the name it is the gap between battle-group
  footprints that sets `unit_footprints.pitch_m` (`tools/units3d/measure_unit_bodies.gd`,
  `test_battle_groups.gd`). Regiment-level geometry, not the body layer.
- `pending_round` on a battle: the ordinary round's saved RNG draw, used by `BattleSystem`.
- `data/army/unit_locomotion.csv` and the `locomotion_certificate` on `unit_footprints`:
  read by `Map3DLocomotionPolicy` (step 1).

### Known consequence

`tools/units3d/certify_locomotion.py` hashes `data/army/balance.csv` into every
certificate (`HASHED_DATA`). Dropping the `body_locomotion_*` rows changes that file, so the
recorded input hashes in the existing certificates no longer match it. Nothing in the
game checks those hashes at runtime; re-run the certifier when a certificate next needs
re-issuing.

---

## Step 4 — guides follow the code

**Date:** 2026-12-03.
**Behaviour change:** none.

### Removed

| What | Note |
| --- | --- |
| `scripts/engine/guide/cluster_formations.md`, `body_marches.md`, `body_placement.md` | the body layer's topic guides; their index line in `scripts/engine/CLAUDE.md` and the `APIs:` pointer in `guide/regiments.md` go too |
| every `## Candidate …` section of `guide/battle_groups.md` (7), `battle_charge.md`, `battle_deployment.md`, `battle_ranged.md`, `battle_merge.md` | they described the deleted candidate entry points |
| `scripts/map3d/CLAUDE.md` — the "Candidate body paths" bullet | the 3D candidate renderer (step 1) |
| `data/CLAUDE.md` — the `cluster_formations.csv` / `cluster_slots.csv` bullet and the `body_locomotion_*` rule | the tables and rows deleted in step 3 |
| `scripts/map3d/map3d_unit_standard.gd` (`Map3DUnitStandard`), `scripts/map3d/map3d_standard_bearer.gd` (`Map3DStandardBearer`) | dead since the 2026-11-23 ruling; kept only because the royal carrier's source gate pinned them. With the gate gone (step 1) nothing references them |

### Changed

- `scripts/engine/CLAUDE.md` — the opening line adds "nothing finer than the regiment (invariant 12)".
- `guide/battle_and_ai.md`, `guide/siege.md`, `scripts/map3d/CLAUDE.md`, `scripts/map3d/guide/pivots.md`, `scripts/map3d/guide/national_flags.md` — single mentions of removed classes reworded (`Map3DCandidateGait.policy` → `Map3DLocomotionPolicy.policy`).
- `tools/units3d/certify_locomotion.py` — comments no longer point at `BodyMotion` as the live reference; the arithmetic is unchanged.

### Not touched

Specs and plans under `docs/superpowers/` and reviews under `docs/reviews/` keep their
history; where they name a removed class, this log is the current word.

---

## Step 5 — `Game` becomes the kernel

**Date:** 2026-12-03. Started in `scripts/ui/game.gd`; finished here.
**Behaviour change:** none intended, with one exception noted below. GUT not run.

`Game` (the autoload, `scripts/ui/game.gd`) is the kernel: the one holder of
`data` / `state` / `engine` and the one door into them from outside `scripts/engine/`.
Its public functions are the interface (index at the top of the file). It returns codes
and raw engine dictionaries; player wording and panel policy live in `scripts/ui/`.
Members private to it are named with a double underscore (`__clock_speed`); the root
`CLAUDE.md` makes that the project's convention.

### Moved

| From | To |
| --- | --- |
| `GameState.new_campaign`, `GameState.default_metrics`, `GameState.campaign_error` | `CampaignFactory.new_campaign`, `.default_metrics`, `.last_error` (`scripts/engine/campaign_factory.gd`). A scratch copy `scripts/engine tools/tools.gd` is superseded and can be deleted |
| `Game.load_error` (player wording) | `CampaignMessages.text(result)` (`scripts/ui/campaign_messages.gd`); the kernel keeps only `Game.last_error_detail`, the engine's reason |
| `Game.toggle_clock` (Space) | `ClockControls.toggle()` (`scripts/ui/clock_controls.gd`) |
| `Game.pending_battle_decision()` (presented) | `Game.pending_decision()` returns the raw engine dict; callers present it with `BattlePresentation.decision`. `battle_decision_changed` / `_requested` and `advance_day()["decision"]` carry the raw dict; `GameRoot._show_battle_decision` presents it |

### Changed interface

| Before | After |
| --- | --- |
| `start_campaign(seed) -> bool` | `-> Game.Result` (`OK` = 0: compare with `== Game.Result.OK`, never as a bool) |
| `load_campaign(path = save_path) -> bool` | `load_campaign(path) -> Game.Result` (`NO_SAVE`, `OUTDATED`, `MAP_MISSING`, `PERSONNEL`, `ORGANIZATION`); the path is required |
| `save_campaign(path = save_path)` | `save_campaign(path)`; callers pass `Game.save_path` |
| `hold_clock(on, who)` | `hold_clock(who)` and `release_clock_holds(who) -> bool` (false while a decision keeps "battle_decision") |
| `release_clock_holds()` | `release_clock_holds("", true)` |
| `holds_clock(who)` | `is_holding_clock(who)` |
| `clock_speed`, `clock_held`, `day_progress` (public vars) | read-only properties; writes go through `set_clock_speed(speed) -> bool` (false when refused), `set_day_progress(share)`, `set_resume_speed(speed)` |
| `_resume_speed`, `_clock_holders` (read by tests) | `Game.resume_speed` (read-only) / `set_resume_speed`; tests no longer touch the holders |

### Kept in the kernel

- The save migrations after a load (`Intel.ensure_wealth_tiers`, `ArmySystem.ensure`,
  `EnemyAi.ensure_deployments`, `TownStores.ensure`, `Hazards.ensure`, `LawSystem.ensure`,
  `DevelopmentSystem.ensure`) — Tommy's choice.
- The held-clock refusal (`set_clock_speed` will not start a held clock) and the pending
  decision's hold: they guard the simulation's time, not a panel.

### The one behaviour difference

A load opens with the clock stopped and remembers the saved day's speed as the one
Space resumes at, as before. The earlier draft started the clock at the saved speed on
load; that is not kept (it also failed on saves without `ui_resume_speed`).

### Also

- `tests/engine/test_determinism.gd`, `test_group_size_migration.gd` called
  `SaveLoad.__save_game` / `__load_game`, which do not exist (`SaveLoad` still has
  `save_game` / `load_game`); put back to the existing names.
- Callers updated: `GameRoot`, `MainMenu`, `TitleRealm`, the ledger, war room and
  recruitment screens, `tools/battle_stage.gd`, `tools/map3d/bench.gd`,
  `tools/map3d/king_camp_review.gd`, `tools/sim_invasion.gd`, and the tests that used the
  old names.

---

## Step 6 — `GameRoot`'s launch and reign entry, in one place

**Date:** 2026-12-03. **Behaviour change:** none intended (one ordering note below). GUT not run.

`scripts/ui/game_root.gd` now opens with two sections, read in order:

- **Boot** — `_ready` is three calls: `__prepare()` (worker-thread loads, window,
  theme, SignalHub wiring, saved settings), `__show_title()` (the title replaces the
  launch black), `__make_overlays()` (the overlays, one per frame when stepwise, then
  `overlays_ready`). Nothing about a reign happens here.
- **Entering a reign** — the four ways a reign starts or ends, each a public function,
  sharing two helpers:

| Before (private, scattered) | After (public, together) |
| --- | --- |
| `_on_start_requested` (title Start) | `begin_new_reign()` |
| `_on_menu_load_from_title` + `_resume_loaded` (title Continue) | `continue_saved_reign()` |
| `_on_menu_load` (pause menu Load) | `load_saved_reign()` |
| `_on_menu_restart` (pause menu Restart, R) | `restart_reign()` |
| `_beginning` (the flag, set and cleared by hand in two places) | `__entering` behind `__claim_entry()` (await; false when another entry holds it); read with `is_entering_reign()` |
| the reset / badge / lay-the-court tails copied in each handler | `__reign_replaced(report)` and `__lay_reign(story)` |

`_announce_waiting_matter` and `_land_on_table` moved into the section, unchanged.

**Ordering note.** The pause menu's Load now ends in `__lay_reign`, which also calls
`_land_on_table()`; outside the title's sweep `MainMenu.landing_frame` is null and
`TableLanding.play` returns at once, so nothing is drawn.

Tests updated: `test_war_table.gd`, `test_game_root.gd`, `test_load_wheel.gd`,
`test_missive_flight.gd` (comment); `scripts/ui/CLAUDE.md` names the guard.

---

## Step 7 — the play clock leaves `GameRoot._process`

**Date:** 2026-12-03. **Behaviour change:** none intended. GUT not run.

`GameRoot._process` was ~100 lines: the guards, the courier set-out news, the
seconds-to-days loop and every line of the day's news. It is now three lines:

```gdscript
func _process(delta: float) -> void:
	_refresh_king_map()
	if __time_may_run():
		__clock.step(delta, __no_report_waiting, __on_day_ended)
```

| Was in `GameRoot` | Now |
| --- | --- |
| `_clock_acc` and the day loop (≤ 8 days a frame, a stopped day forgets the bank) | `PlayClock` (`scripts/ui/play_clock.gd`): `step(delta, may_run, on_day)`, `banked()`, `set_banked()`, `forget_banked()`; reached as `GameRoot.play_clock()` |
| `_said_set_out`, `_said_state` and the "courier sets out" news | `PlayClock.__say_couriers_setting_out` |
| the day's headlines (works done, arrivals, couriers, supply, idle buildings, hazards, raids) | `DayNews.lines(data, state, out)` (`scripts/ui/day_news.gd`), same order |
| the guards at the top of `_process` | `__time_may_run()`; the per-day re-check is `__no_report_waiting()` |
| the per-day tail (milestones, letters, the month's report, the seal's nudge) | `__on_day_ended(out)` |

Every `_clock_acc = 0.0` became `__clock.forget_banked()`. Tests that read or set
`_clock_acc` use `play_clock().banked()` / `set_banked()` (`test_game_root.gd`,
`test_missive_flight.gd`, `test_game_battle_clock.gd`). Root `CLAUDE.md` names
`PlayClock.step` in the Time rule.

---

## Step 8 — each overlay carries its own rule for a screen switch

**Date:** 2026-12-03. **Behaviour change:** none intended. GUT not run.

`GameRoot._settle_overlay` was a 15-branch `if o == _bottom_bar … elif o == _report_popup`
chain, far from where each overlay is made. Now every overlay is made in the new
**Overlays** section and registers its switch rule as it is made:

| Was | Now |
| --- | --- |
| `load(path).instantiate()` + name + `visible = false` + `add_child` + `_settle_overlay` in each `_make_*` | `__new_overlay(path, name, hidden)` then `__place_overlay(o, rule)` |
| the `if … elif` chain in `_settle_overlay` | `__on_switch[overlay] = rule`; `_settle_overlay` calls the rule, then raises |
| the war room, report popup, battle panel and encounter branches | `__war_room_on_switch`, `__report_popup_on_switch`, `__battle_panel_on_switch`, `__battle_encounter_on_switch` (comments kept) |
| the bar and ticker "shown off the title" branches | `__shown_off_title(o)` |
| `_overlays_in_order`, `_raise_overlays`, `_settle_overlay` beside `_switch_to` | moved into the Overlays section |

The overlays made on first use (recruitment, prisoners, battle reports, the character
dossier) register their rule when they are first made. The encounter's rule reads
`Game.pending_decision()` instead of `state.day_resolution["pending_decision"]` directly
(the same test: not empty, not yet selected).

---

## Step 9 — settings out of `GameRoot`; one door for the tools over the map

**Date:** 2026-12-03. **Behaviour change:** none intended. GUT not run.

### Settings → `GameSettings` (`scripts/ui/game_settings.gd`)

The values, `settings.cfg`, the menu rows and their words left `GameRoot`. `GameRoot`
keeps only what a turned setting does to the running game (`__on_setting_changed`:
the music's pause, the FPS counter, DEV MODE on the map and the LEDGER, the graphics
tier on the 3D map and the war room).

| Was (`GameRoot`) | Now |
| --- | --- |
| `static var settings_path` | `GameSettings.path` (`tests/pre_run.gd`, `map3d_view.gd`, `war_room_view.gd`, `war_room_screen.gd` updated) |
| `_music_on`, `_dev_mode`, `_show_fps`, `_load_settings` | `GameSettings.load_saved(balance)`, `music_on()`, `dev_mode()`, `show_fps()` |
| `set_music_on`, `set_dev_mode`, `set_show_fps`, `music_on`, `dev_mode`, `show_fps`, `frame_cap_setting`, `quality_setting`, `_cycle_quality`, `_cycle_frame_cap` | the same on `GameRoot.settings()` (`frame_cap()`, `quality()`, `cycle_quality()`, `cycle_frame_cap()`) |
| `settings_buttons`, `_setting_buttons`, `_setting_label`, `_setting_action`, `_refresh_settings` | `GameSettings.buttons()`, `label(kind)`, `press(kind)`; rows relabel themselves on `changed` |
| `_menu_button` | `GameSettings.menu_button` (also used by `quit_button`, which stays on `GameRoot`) |

`tests/ui/test_game_root.gd` reaches the settings through `settings()`.

### The tools over the map

LEDGER, WAR ROOM, MISSIVE and LAWS each opened by repeating the same six lines (not on
the title; out of the war room first if it must ask; close the other three and the info
screen). Now `__tool_door(retry)` and `__step_aside_for(keep)` do that once;
`toggle_ledger`, `toggle_missives`, `toggle_laws` and `toggle_war_room` keep only what is
their own. The order in which the other tools close is now fixed (missive, laws, info,
ledger, war room) instead of differing per toggle.

## Step 10 — no class reaches into another class's privates

**Date:** 2026-12-04. **Behaviour change:** none intended. GUT not run.

Before this step about 130 members named `_x` were called or read from OUTSIDE their
own class (`BattleSystem._stored(...)` from twenty files, `SaveLoad.__save_game` from tests,
`_Math._solve` through a preload alias, …). The underscore said "private" while the code
said "shared". Now every such member is either public or gone, and a test keeps it so.

### One place to look a unit up: `Units` (`scripts/engine/units.gd`, new)

Three classes each had their own way to find a unit by code. They are folded into one:

| Was | Now |
| --- | --- |
| `ArmySystem.regiment(repo, code, state)` | `Units.row(repo, code, state)` — the roster row |
| `BattleSystem._stored(state, code)` | `Units.record(state, code)` — the saved dict, foe or regiment, `{}` if none |
| `ArmySystem.state_of(repo, state, code)` | `Units.record_or_start(repo, state, code)` — the regiment's record, started from its row if missing |
| `BattleSystem._at_m(repo, state, code)` | `Units.at_m(repo, state, code)` |
| `BattleSystem._can_fight(repo, state, code)` | `Units.can_fight(repo, state, code)` |
| `BattleSystem._within(a, b, metres)` | `Units.within(a, b, metres)` |

The old functions are deleted; every caller (scripts, tests, tools, guides) uses `Units`.

### Every other cross-class private became public

Mostly the leading `_` is simply dropped. Where the plain name was taken, too generic
(`clear`, `find`, `open`, `merge`), or already meant something else in the class, it got a
new name. Callers are updated everywhere, and so are the guides that named them.

| Class | Renamed |
| --- | --- |
| `ArmyGround` | `_put`→`put` |
| `ArmySplit` | `_make`→`make`, `_put`→`put` |
| `ArmySystem` | `_ahead_blockers`→`ahead_blockers`, `_arm_base`→`arm_base`, `_clear_route`→`clear_route`, `_clearance`→`clearance`, `_hostile`→`hostile`, `_march_one`→`march_one`, `_path_of`→`path_of`, `_recover_month`→`recover_month`, `_resume_departure`→`resume_departure`, `_retire_saved_march`→`retire_saved_march`, `_spread_foe`→`spread_foe` |
| `BattleCharge` | `_approach`→`first_contact_along`, `_clear`→`corridor_clear` |
| `BattleMerge` | `_merge`→`fold_battles` |
| `BattleOrders` | `_surrender`→`surrender` |
| `BattleRules` | `_binds`→`binds` |
| `BattleSystem` | `_attack_supply`→`attack_supply`, `_exit_why`→`exit_why`, `_exits`→`exits`, `_fall_back`→`fall_back`, `_fight`→`fight`, `_halt`→`halt`, `_separated`→`separated`, `_settle_defeated_holders`→`settle_defeated_holders`, `_settle_family_losses`→`settle_family_losses`, `_side_for`→`side_for`, `_start`→`start_battle`, `_start_retreat`→`start_retreat` |
| `BattleTaskSystem` | `_aim`→`aim`, `_find`→`task_by_id`, `_snapshot_flank`→`snapshot_flank` |
| `ConversationScene` | `_speaker_color`→`speaker_color` |
| `CourierSystem` | `_advance`→`advance`, `_deliver`→`deliver`, `_deliver_one`→`deliver_one`, `_event`→`event_of`, `_reaim`→`reaim`, `_ride`→`ride_one` |
| `EnemyAi` | `_gather`→`gather`, `_stands_halted`→`stands_halted` |
| `Forage` | `_cache`→`cache` |
| `GameState` | `_decode_values`→`decode_values`, `_encode_values`→`encode_values`, `_float_to_hex`→`float_to_hex`, `_hex_to_float`→`hex_to_float`, `_is_encoded_float`→`is_encoded_float`, `_whole`→`whole` |
| `LawSystem` | `_has_camp`→`has_camp` |
| `Ledger` | `_fact`→`fact`, `_governor`→`governor`, `_merge_into`→`merge_into` |
| `LedgerCards` | `_factors_text`→`factors_text` |
| `LedgerHud` | `_cover`→`covered_area`, `_cover_in`→`cover_in`, `_disc_grid`→`disc_grid_of`, `_grid_add`→`grid_add`, `_on_other_disc`→`on_other_disc`, `_on_other_disc_in`→`on_other_disc_in` |
| `LedgerResolvers` | `_couriers`→`couriers`, `_garrisons`→`garrisons`, `_industry_plan`→`industry_plan`, `_instances_of_flow`→`instances_of_flow`, `_manor_subj`→`manor_subj`, `_manors_of_house`→`manors_of_house`, `_member`→`member`, `_province_now`→`province_now`, `_regiment_provinces`→`regiment_provinces`, `_relations`→`relations`, `_routes`→`routes`, `_workshop_plan`→`workshop_plan` |
| `Map3DCavalryPivotMath` | `_affine`→`is_affine`, `_bone`→`bone_named`, `_close`→`is_close`, `_contact_at`→`contact_at`, `_finite`→`all_finite`, `_fk`→`fk`, `_solve`→`solve_chain`, `_zero`→`is_zero` |
| `Map3DDeclutter` | `_first_clear`→`first_clear`, `_least_covered`→`least_covered` |
| `Map3DInfantryLocomotion` | `_load`→`load_table` |
| `Map3DInfantryPivot` | `_near`→`near` |
| `Map3DPicker` | `_army_pick`→`army_pick`, `_nearest_piece`→`nearest_piece` |
| `Map3DSupplyLines` | `_road_of`→`road_of`, `_to_piece`→`to_piece`, `_world`→`world` |
| `Map3DUnitCamps` | `_box`→`authored_box` |
| `Map3DUnitRig` | `_local_to`→`local_to` |
| `Map3DUnitTurn` | `_clip_s`→`clip_s` |
| `MapEconomy` | `_land_grid`→`land_grid` |
| `MapObjects` | `_kingdom_lines`→`kingdom_lines`, `_landmark_where_line`→`landmark_where_line` |
| `MapOwnership` | `_cache_owner_version`→`cache_owner_version` |
| `MilitaryBootstrap` | `_integrity_error`→`integrity_error` |
| `MilitaryPanel` | `_short`→`short` |
| `MilitaryReorganization` | `_paths`→`collect_paths` |
| `MilitaryRoster` | `_normalize_rows`→`normalize_rows` |
| `PrisonerCommunications` | `_route`→`route` |
| `PrisonerDisposition` | `_inspect`→`inspect`, `_normalize`→`normalize`, `_treasury`→`treasury`, `_valuation`→`valuation_of` |
| `PrisonerSystem` | `_live_holder`→`live_holder` |
| `RealmDashboard` | `_compact`→`compact` |
| `RealmEconomy` | `_bucket_of`→`bucket_of`, `_codes`→`province_codes`, `_figure`→`figure`, `_range`→`province_range` |
| `SiegeRecord` | `_open`→`open_siege` |
| `SiegeSystem` | `_gains`→`occupation_gains`, `_kingdom_of`→`kingdom_of` |
| `Sighting` | `_unit_entry`→`unit_entry` |
| `SupplyLines` | `_burg_px`→`burg_px`, `_hostiles`→`hostiles`, `_new_record`→`new_record` |
| `TownStores` | `_outside`→`nearest_unbesieged` |
| `UiPalette` | `_art_cache`→`art_cache`, `_bal_or`→`bal_or` |
| `WarSheetInk` | `_to_tex`→`to_tex`, `_touches`→`touches` |
| `WarTable` | `_ink_node`→`ink_node`, `_num`→`num` |

Also:
- `SaveLoad.__save_game` / `__load_game` → `SaveLoad.save_game` / `load_game` in
  `tools/snapshot_screen.gd` and eight tests (`test_military_reorganization_hooks`,
  `test_game_campaign_validation`, `test_enemy_invasion`, `test_float_precision`,
  `test_invasion_end_to_end`, `test_law_once_effects`, `test_siege`,
  `test_map3d_battle_groups`). `SaveLoad` only has the public names, so these callers
  did not parse.
- `GameRoot.settings_path` in `tests/map3d/test_map3d_quality.gd` → `GameSettings.path`
  (missed in step 9).
- `tests/engine/test_suite_data.gd` read the cache `SuiteData._campaigns`; it now asks
  `SuiteData.cached_campaign_count()`.

String values that happen to equal an old name are NOT renamed: a merge event is still
`{"kind": "merge"}`.

### The guard

`tests/engine/test_no_private_reach.gd` scans `scripts/`, `tests/` and `tools/`: code (not
comments) may not write `SomeClass._x` / `SomeClass.__x` outside SomeClass's own file, or
`_Alias._x` where `_Alias` is a `preload` of another script. Root `CLAUDE.md` states the rule.

### Not covered yet

Calls on an INSTANCE are not checked: tests still call `root._switch_to(...)`,
`rider._clip_s(...)` and similar on Node objects. Those go when each class is moved to `__`.

## Step 11 — the engine makes no art and no colour

**Date:** 2026-12-04. **Behaviour change:** none intended. GUT not run.

The engine held the game's look: the art tables, the political and manor colours,
the coats of arms and the painted terrain mesh, and three engine files put `res://`
art paths into the cards they returned. All of it is presentation. It now lives in a
new folder, `scripts/common/`, between the engine and the views. The engine never
names a class there, and `test_engine_isolation.gd` now enforces that.

### Moved from `scripts/engine/` to `scripts/common/`

| Class | File | Notes |
| --- | --- | --- |
| `GameArt` | `game_art.gd` | unchanged |
| `ArtTable` | `art_table.gd` | unchanged; the `.tres` tables find it by uid |
| `MapPalette` | `map_palette.gd` | its cache now follows `DataRepository.derived_generation` |
| `ManorPalette` | `manor_palette.gd` | same; also gains `shade` (was `MapManors.shade`) |
| `HouseArms` | `house_arms.gd` | same; turns `arms_bindings` values into paths itself |

The `.gd.uid` file of each moves with it, so scenes and `.tres` files that
reference these scripts keep their uid.

### `MapTerrain` split in two

| Stays in `MapTerrain` (engine, geometry) | Moved to `TerrainPaint` (`scripts/common/terrain_paint.gd`, new) |
| --- | --- |
| `SEA_LEVEL`, `is_water`, `is_sea`, `cell_center`, `cell_radius` | `FALLBACK`, `light_dir`, `gradient_of`, `shade_of`, `palette_color`, `cell_color`, `vertex_cells`, `build`, `to_mesh`, `shared_mesh`, `invalidate` |

Callers updated: `terrain_preview.gd`, `scale_bar.gd`, `map_lettering.gd`,
`map3d_hud_needle.gd`, `map3d_layer_themes.gd`, `test_map_terrain.gd`.

### Cards carry keys, not art paths

| Card | Was | Now |
| --- | --- | --- |
| army card (`MapObjects.army_card`), ghost card (`Sighting`) | `painting` = army painting path | no `painting`; `piece` (already there) |
| manor card (`MapObjects.manor_card`) | `painting` = `estate_painting(...)` | `estate` = `estate_key(...)` (`"<focus>_<tier>"`) |
| courier card (`CourierCard.card`) | `painting` = `painting_for(repo, kind, weather)` | `courier_kind`, `foul_weather` (`CourierCard.foul_weather(repo, weather)`: the rule only) |
| production rows (`MapObjects.production_rates`) | `texture`, `icon` paths | neither; `good` (already there) |

New `scripts/ui/card_art.gd` (`CardArt`): `painting(card)`, `courier_painting(kind, foul)`,
`good_icon(good)`, `good_mark(good)`. `map_detail_panel.gd` asks it. Removed:
`CourierCard.painting_for`, `MapObjects.estate_painting`.

### Caches: the engine no longer calls into the views

`DataRepository.forget_derived` used to call `MapTerrain.invalidate`,
`MapPalette.forget_colors`, `ManorPalette.forget` and `HouseArms.forget`. Now it only
bumps `static var DataRepository.derived_generation`. Each class in `scripts/common/`
compares the counter when its cache is read (`__sync`) and clears the cache if it moved.
The public `forget` functions stay (tests call them).

`DataRepository.arms_bindings` now keeps the CSV value as written (`res://…` or
`<pack>/<key>`); `HouseArms.resolved_path` turns it into a path.

### Tests

- `test_engine_isolation.gd`: `scripts/common/` joins the forbidden folders.
- `test_map_objects.gd`: the army card has `piece` and no `painting`.
- `test_courier_card.gd`: tests `foul_weather` at the same five weathers.
- `test_map_detail_panel.gd`: the manor painting comes from `CardArt.painting(card)`.
- `test_map_manors.gd`: `ManorPalette.shade`.
- New `tests/ui/test_card_art.gd`.
- The tests of the moved classes stay in `tests/engine/` for now.

Docs: new `scripts/common/CLAUDE.md`, listed in the root table and layout.

### Not done here

`BattlePresentation` stays in the engine. It is the fog-filtered read model (what the
crown knows of a battle), and the engine uses it itself (`awaits_report`,
`custody_observations`). It holds no art. Like the cards, it does write English for the
player (`effect_text`, `"Cancel task"`). Moving the player-facing wording out of the
engine is a larger, separate step.

## Merge — `origin/main` (#459–#465) into the architecture branch

**Date:** 2026-12-04. GUT not run.

Main gained 25 commits since this branch started (`c30047b3`). They add the battle
stand-off, the commander on the left, per-unit melee lanes and the mounted death clips.
Their new code used the names this branch had removed, so it was adapted as it came in:

| Main wrote | Merged as |
| --- | --- |
| `BattleSystem._can_fight` / `_stored` / `_at_m`, `ArmySystem.regiment` | `Units.can_fight` / `record` / `at_m` / `row` (step 10) |
| `BattleSystem._attack_supply`, `_exit_why`, other promoted privates | their public names (step 10 table) |
| `BattleMerge._fold_standoff` (new, called from a test) | `BattleMerge.fold_standoff` |
| `Game.holds_clock`, `Game.pending_battle_decision()` (`snapshot_screen.gd`) | `Game.is_holding_clock`, `Game.pending_decision()` (step 5) |
| edits to `body_battle_rounds.gd` and to the candidate functions of `battle_groups.gd` (`_body_deployment`, `deployment_intent_candidate`, `_body_close_front`, `melee_counts`) | dropped: those files and functions were deleted in step 2 |

Behaviour taken from main as it is:
- The face-off notice stops the clock again; its Continue runs the clock on at the
  remembered speed (`Game.resolve_battle_decision`).
- `battle_encounter_pauses` and `Game.__continue_encounter` are gone, and so are the
  three tests that pinned the auto-continue.
- The `ClockControls.toggle()` calls that tests made after a Continue are gone too,
  because the clock already runs.

Also fixed here: `tests/map3d/test_map3d_national_flags.gd` still tested the bearer
classes deleted in step 4. Its two bearer tests (`test_one_bearer_for_whole_formation_and_physical_groups`,
`test_all_installed_arm_models_support_the_standard_grip`) are removed.

Also fixed after the first local run: `tests/map3d/test_locomotion_policy.gd` (step 1) set
`march_stop_phases` to its sample `PHASE` (25/28) when checking the provider refusal, but
the infantry certificate admits 8/420. The policy therefore refused on the phase before it
reached the provider. The test now keeps the certificate's own stop phases.

---

## Step 12 — the kernel keeps only kernel work

**Date:** 2026-12-05. GUT not run. Delivered as 13 commits (`git am`), one per
change below, so each can be read or reverted alone.
**Behaviour changes:** two small ones, marked below.

`Game` (`scripts/ui/game.gd`) is the kernel: it holds `data`, `state` and `engine`,
runs every write and emits the change signal. Before this step it also held war-room
rules, the court's "who hears, who answers" logic, the OpenAI client, English text for
the player and screen notes inside the save. Those are moved out. `Game` now only
calls, emits and returns codes and ids.

### 12.1 One reset for every reign (`bfbb6ebd`)

`start_campaign`, `load_campaign` and `restart` each reset a different set of fields.
All three now call `Game.__begin_reign(reign)`: LLM seam reset, engine rebuilt, report,
error detail, prompt count and day share cleared, clock stopped, all holds released.
`start_campaign` now emits `state_changed`. Test: `tests/ui/test_game_lifecycle.gd`.

### 12.2 One signal per write (`a1c051f1`)

Rule (in `game.gd`'s header): every public write emits ONE change signal when it is
done. Plans → `plans_changed`; letters → `missive_read` / `missives_seen`; everything
else → `state_changed`. `restart` emits only `battle_decision_changed`.
`hold_day_before_month_end` now emits; `deploy_drafts` emits once for the whole seal
(it emitted once per draft). Test: `test_a_seal_of_many_drafts_tells_the_screens_once`.

### 12.3 Drafts and fronts are engine logic (`28eb84a9`)

| Was in `Game` | Now |
| --- | --- |
| the body of `review_drafts` | `WarDrafts.review(repo, state, actions)` — raw lines `{code, order, dest_px, days, gold, refusal, supply_town, hold_facing}` and `total` |
| the body of `deploy_drafts` | `WarDrafts.deploy(repo, state, actions)` → `{sent, refused}` |
| the body of `plant_front` | `WarFront.plant(repo, state, actions, stroke_id, codes)` → `{planted, refused}` |
| the line wording | `WarDeployScroll.line_words(line)` (ui) |

`Game.review_drafts` / `deploy_drafts` / `plant_front` keep their names and only call
and emit. Test: `tests/engine/test_war_drafts.gd` runs review and deploy headless.

### 12.4 Who hears and who answers is engine logic (`2152436c`)

New engine class `CourtSpeech` (`scripts/engine/court_speech.gd`): `listeners`,
`speaker_for` (was `Game.__order_speaker`), `addressed_absent`, `hear` (was
`__remember_reply`), `mentions`. Invariant 1 (the engine picks the speaker) now holds
in code. Test: `tests/engine/test_court_speech.gd`.

### 12.5 The LLM seam leaves `Game` (`f5e17d1e`)

New `CourtVoice` (`scripts/llm/court_voice.gd`, a Node child of `Game`) owns the
OpenAI client and the voicer: `voicer()`, `reset()`, `use_client(fake)`. `Game.client`,
`Game.voicer`, `__ensure_llm` and `Game._exit_tree` are gone. Use
`Game.use_client_for_tests(fake)` in tests, as before.

### 12.6 The day's start is the engine's; the chosen speed is a save field (`fbd5f0dd`, `1497ed1d`)

`Game.advance_day` used to write two screen notes into `state.day_resolution`:
`ui_day_start` and `ui_resume_speed`.
- `TickEngine.resolve_day` records `journal["start"] = {tick, day, missive_id, works}`
  once, when a fresh day begins. `advance_day` returns it as `day_start` (was
  `ui_day_start`). `GameRoot.__on_day_ended` reads `out["day_start"]`.
- The chosen speed is `GameState.resume_speed` (int, 0 = none). `Game.save_campaign`
  writes it; `load_campaign` reads it. **Behaviour change:** it is saved with every
  campaign, not only mid-day, so any load resumes at the saved speed.
- `GameState.from_dict` migrates older saves (`ui_resume_speed` → `resume_speed`,
  `ui_day_start` → `journal["start"]`) and drops the old keys.
- An engine error no longer makes `Game` write English: `Game` emits the new
  `SignalHub.day_stopped(error)`; `GameRoot` puts the line on the news bar.

### 12.7 Codes and ids from `Game`; words in the screens (`0953f640`)

`Game.submit_free_text` returns:
- `refusal: "prompt_cap"` (with `error: ""`) when the month's typed orders are spent;
- `reply: {speaker_id, text, absent}` — no display name, no "Herald".

New ui class `CourtWords`: `error_of(res)` and `reply(data, state, raw)` give the
words. `court_screen` and `conversation_scene` use it. `Game.__speaker_name` is gone.
Test: `tests/ui/test_court_words.gd`.

### 12.8 The news date leaves `Game` (`6d80c5ca`)

`Game.__news_day`, `news_dated_to` and `news_day` → new ui class `NewsDate`
(`dated_to(day)`, `day()`). `GameRoot` dates a day's-end headline with it; `NewsTicker`
and `snapshot_screen` read it. `Game.publish_news` stays.

### Fixes in the same series

- `e8d37fb5`: three tests still called `SaveLoad.__save_game` / `__load_game`
  (step 10 renamed them); `snapshot_screen` treated `Game.load_campaign` as a bool and
  read `Game.load_error` (step 5).
- `8f21e3bc`: `snapshot_screen` set `_root._dev_mode` / `_show_fps` (step 9); it now
  calls `GameSettings.override_unsaved`.
- `006e49d0`: `test_game_campaign_validation` returned early on every successful load
  (`if not loaded` with `Result.OK == 0`).

### Not done here

- `Game.try_execute` and `rejected[].error` still pass the validator's English reason
  through. Turning `ActionSystem.validate` into a code is step 13.
- `Game` still has no `class_name`, so `test_no_private_reach.gd` cannot check calls to
  `Game.__*`. The static scan for this step found none.

---

## Merge — `origin/main` @ `bf6c4978` (#466–#484) into the architecture branch

**Date:** 2026-12-05. GUT not run. A real merge (two parents); this branch wins
where the two disagree on structure. 11 conflicted files; main's new code was
written against the old names, so it was adapted as it came in:

| Main wrote | Merged as |
| --- | --- |
| `BattleSystem._at_m` / `_stored` / `_within` / `_can_fight`, `ArmySystem.regiment` | `Units.at_m` / `record` / `within` / `can_fight` / `row` (step 10) |
| `BattleSystem._start` (now returns whether the battle began) | `BattleSystem.start_battle`, same return |
| `BattleSystem._side_for`, `_fall_back`, `_separated`; `BattleMerge._merge`, `_fold_standoff` | their step 10 public names |
| `Map3DCandidateGait.policy` / `._skeleton` (battle turns, tests) | `Map3DLocomotionPolicy.policy` / `.skeleton` (step 1) |
| the `candidate_bodies` branch in `Map3DBattleGroups.place` | dropped: the figure always walks and steps its turn |
| edits to `map3d_royal_carrier_source.gd` (the carrier pin) | dropped: the file stays deleted (step 1) |
| guide sections on candidate body contact, deployment, withdrawal, field union, direct fire | dropped (steps 2–4) |

Main's new calls into other classes' privates were made public so the step 10 guard
holds:

| Class | Renamed |
| --- | --- |
| `UnitGait` | `_holds`→`holds`, `_commander_runs`→`commander_runs`, `_joins`→`joins`, `_key_point`→`key_point` |
| `ArmySystem` | `_entry_of`→`entry_of` |
| `BattleSystem` | `_detect`→`detect` |
| `BattleGroups` | `_whole`→`whole` |
| `MilitaryPopulation` | `_promise_active`→`promise_active` |
| `Map3DUnitTurn` | `_solved`→`solved`, `_spent`→`spent` (static caches the tests clear) |
| `Map3DDuel` | `_pair_spacing`→`pair_spacing_uncached` (`pair_spacing` is the cached one) |
| `Map3DBattleGroups` | `_walk`→`walk_figure` |

Everything else from main (the stand-off meeting in the middle, reinforcement joins,
refused-contact memory, the gait's run reasons, the artillery and battle-figure
pivots, the cavalry melee rework, the new art and audio) is taken as main wrote it.

---

## Merge — `origin/main` @ `aeb811f1` (#485, #486) into the architecture branch

**Date:** 2026-12-05. GUT not run. A real merge (two parents). Code: this branch wins.
Documentation and certificates: **main wins** (Tommy's decision).

Main made two repo-wide cleanups, both kept:
- **Context cleanup (#485).** Every nested `CLAUDE.md`, every `guide/*.md`, the
  project skills and agents and `docs/superpowers/` specs and plans are deleted; the
  root `CLAUDE.md` holds the game, its design documents and invariants, and
  `docs/design/GAME_RULES.md` / `ART_DIRECTION.md` carry the rules. The rules this
  log's steps wrote into nested guides are gone with them; **this log is now where
  the structure is written down**. Our `scripts/common/CLAUDE.md` is deleted too.
  The root `CLAUDE.md` is main's, plus a short **Code architecture** section: the
  layers, "the engine stops at the regiment", `Game` as the kernel (one signal per
  write, codes not words) and the `__` private rule.
- **Certificates removed (#486: 证书相关全部删掉).** No locomotion
  certificates, royal proofs, SHA pins or `certify_locomotion.py`. Each arm's
  locomotion policy is its `unit_locomotion.csv` row, loaded as
  `unit_footprints[arm].locomotion` (was `locomotion_certificate`; the `digest`
  column is gone). `Map3DLocomotionPolicy.policy` reads it; `Map3DPivotProvider.apply`
  (the certifier's entry) is gone.

Main's edits to the body layer (`body_motion.gd`, `unit_bodies.gd`,
`body_round_reconcile.gd`, `map3d_candidate_gait.gd`, `map3d_candidate_bodies.gd`,
`map3d_royal_locomotion_source.gd`, the `test_body_*` tests,
`tools/map3d/body_paths_fixture.gd`) and the candidate placement / march code it
re-added to `ArmyGround` and `ArmySystem` stay deleted (steps 1–4).
`test_battle_groups.gd`'s two new `BattleSystem._at_m` calls read `Units.at_m`.

`map3d_royal_locomotion_source.gd` comes back as main's 6-line `Map3DRoyalLocomotionSource`
(only `@export var landmarks`): step 1 deleted the old proof-carrying script, but
`Map3DRoyalPivot.bind` still loads `royal_locomotion_source.tres`, whose script it is.

---

## CI fixes after the #485/#486 merge, and a whole-project parse gate

**Date:** 2026-12-05/06. PR #466 merged as `4c596d2c` after these fixes went green.

### What failed, and why one at a time

GUT stops compiling every script that depends on one that fails to parse. The
first error (in `battle_groups.gd`, which `Game` depends on) failed every job, and
each fix uncovered the next. Six errors in three kinds:

| Kind | Error | Fix (commit) |
| --- | --- | --- |
| A merge left a caller on an old name | `battle_groups.gd:601`, from main's #479, called `_whole`; the first main merge had made it `whole` | `945a9216` |
| A refactor missed a caller | `test_map3d_quality` called `GameRoot.quality_setting()` (step 9: `settings().quality()`) | `945a9216` |
| | `tools/chapter0_numbers.gd`, `tools/bench_economy.gd` called `GameState.new_campaign` (step 5: `CampaignFactory`) | `945a9216` |
| | `test_king_map_bridge` wrote `Game.clock_speed = 1`. `clock_speed` has only a getter (step 5), so the write landed in a dead backing field, the clock stayed stopped, and the test's order reached `try_execute` with no engine | `b003eaf0` |
| A new test did not parse | `test_no_private_reach.gd`: `var foreign := … own.get(path, "") != cls` cannot be typed | `1a5d2fbd` |
| | `test_card_art.gd` used `SuiteData` without the preload | `bec8dd95` |

### Why the local runs passed

`run_tests.sh` already fails on an ignored (unparsable) test script and on any
SCRIPT ERROR. But it runs only the selected scripts (`--test`, `--category`, or
the diff's categories), and GUT parses only what it runs. A parse error in a file
outside the selection never showed locally; CI's full matrix met it. `tools/` is
not under GUT at all.

### Gates added

- **`tools/parse_all.gd`** loads every `.gd` under `scripts/`, `tests/` and
  `tools/` (folders with a `.gdignore` and scripts that extend an `Editor*` class
  are skipped) and exits 1 listing each one that does not compile.
  `run_tests.sh` runs it after the import and before GUT, on every run, local and
  CI. Run it alone with `Godot --headless --path . -s tools/parse_all.gd`.
- **`test_game_lifecycle.test_no_script_assigns_a_read_only_game_property`**: no
  script assigns `Game.clock_speed`, `resume_speed`, `day_progress`,
  `last_error_detail` or `clock_held`; use `set_clock_speed` /
  `set_resume_speed` / `set_day_progress`.
- `test_no_private_reach.gd` now actually runs (it had always been ignored).

### For the next merge of `main`

After resolving, run `tools/parse_all.gd` (or any `./run_tests.sh`) before pushing.
Static greps miss instance calls (`root.quality_setting()`), property writes and
type-inference errors; Godot's own parse does not.


## Test fixtures: campaign cache keys, and a fast `assert_eq` for containers

After #466 a PR costs about 100 runner minutes (sum of job times; it was ~280
with the body layer). Measured on `main` @ `587df42` with timers in the suite
(Godot 4.7 headless, 2 cores), half of engine-military (1764 s) and engine-core
(856 s) was fixtures, not the engine's day:

| Cost | engine-military | engine-core |
| --- | --- | --- |
| `SuiteData.campaign()` | 768 s (44%) | 399 s (47%) |
| of which a new `CampaignFactory.new_campaign` (~2.2 s each) | ~575 s, ~260 builds | 313 s, 124 builds |
| GUT `assert_eq` / `assert_ne` on a Dictionary or Array | 164 s (9%) | 58 s (7%) |
| `TickEngine.resolve_day` | 178 s (10%) | 58 s (7%) |
| `SuiteData.repo()` | 127 s (7%) | 74 s (9%) |

### Findings

- **Most campaign builds are real.** Logged on a 1-in-7 sample of
  engine-military's scripts: 15 builds were 15 different (data, seed) pairs.
  Tests tune their data (`open_country`, `no_clearance`, `with_standoff`, their
  own balance values, footprints, weather) and seeds, and each variant is built
  once. A longer-lived cache cannot remove these; only a cheaper build can. Most
  of a build is `MilitaryBootstrap.initialize` (~1.6 s), which a real game runs
  once.
- **The cache key hashed a memo.** `content_hash` included
  `DataRepository.schema_cache`, which `WorldLedger` fills as a test reads, so
  the same data hashed differently once a test had read anything.
- **GUT's `assert_eq` stringified and diffed every container, even equal ones.**
  For a Dictionary it calls `_str()` on both sides (~113 ms each for a
  `GameState.to_dict()`) and `comparator.simple`, which formats both again and
  runs a GDScript `DiffTool` DEEP walk (~2.1 s) to build a summary. The verdict
  itself is `v1 == v2` (~11 ms). 172 test lines compare `to_dict()` this way, many
  in loops ("refusal is atomic" tests).

### What changed

- **`addons/gut/test.gd`** (local patch to GUT 9.4.0, marked `bkw local patch`):
  `assert_eq` passes at once when both sides are the same container type and
  `got == expected`; `assert_ne` passes at once when they are the same container
  type and differ. Every other case, and every failure, takes GUT's own path, so
  the verdicts are GUT's (`==`; `{"a": 1}` vs `{"a": 1.0}` still fails) and a
  failure still prints its diff. Re-apply the patch if GUT is upgraded.
- **`tests/suite_data.gd`**: `content_hash` leaves out `*_cache` properties. The
  cache keeps the last `CAMPAIGN_CACHE_SIZE` (12) campaigns for the whole run,
  least recently used evicted first (one entry is ~12 MB of save dictionary), so
  a variant several scripts share is built once per process.
- **`tests/pre_run.gd`**: no longer clears the cache after each script.
- **`tests/engine/test_suite_data.gd`**: the test that the cache is released per
  script becomes a test that it stays bounded and keeps the recently used one.

Result on the same machine: engine-military 1747 s → 1601 s, engine-core
856 s → 757 s (the second run shared the machine with other runs part of the
time).

### Not done here

- **`MilitaryBootstrap.initialize`** is the largest remaining test cost (~1.6 s
  of each of ~260 + 124 builds). It copies the whole state into a transaction
  candidate (`to_dict` / `from_dict`), reconciles 1468 cohorts and writes a ledger
  event per mobilization. An engine change, for its own step; it also shortens
  a new game's start.
- `BattleSystem.detect` scans every regiment against every foe in each of the
  day's 10 substeps, even when nothing moved (~11.5 ms per substep on the opening
  campaign); `ArmySystem.march_day_saved` costs ~4.4 ms per substep with no march.
  Together ~6% of engine-military.
- `SuiteData.repo()` deep-copies 154 tables (~110 ms; `deals`, `world_tables`,
  `cells`, `manors` are most of it).
- ui spends ~80% of its time building `game_root.tscn` and waiting frames, which
  neither change touches; it is the longest job and sets the PR's wall time.
- `test_war_ground.test_a_reading_stays_inside_its_budget` (4 ms wall-clock
  budget) failed once on a loaded 2-core machine and passes alone.

## State corpus: the gate for changing how GameState is held in memory

Step 0 of the state-structure migration (#490). Invariant 7 fixes the save
format, not the in-memory form (#489); every later step (`GameState.copy()`,
`StateTx`, indexes, typed tables) must leave the save unchanged and reloads
transparent. This adds the check they run against.

- **`tests/state_corpus.gd`**: four states built deterministically from
  scratch: `opening` (seed 42), `day20` (20 resolved days), `battle` (a field
  battle under way, from `tests/fixtures/battle_scenario.gd`) and `paused_day`
  (a day transaction stopped on an encounter decision, the setup of
  `test_king_system`'s pause test). `through_save_text` reads a state back
  through the save file's JSON text.
- **`tests/engine/test_state_corpus.gd`** (engine-core, ~37 s): every corpus
  state reads back bit-exact through `from_dict(to_dict())` and through the save
  text; `opening` and `battle` run 3 days after a reload exactly as without one;
  `paused_day` finishes its day after a reload exactly as without one.
- **`tools/state_golden.gd`**: prints each corpus state's hash at day 0 and after
  N days (`-- --days N`, default 10). For a refactor PR that must not change
  behaviour: run it on the base and on the branch and compare. Not a CI check,
  since any rule change moves the hashes. Two runs give identical output.
- `tools/parse_all.gd.uid` is committed (left out of #487).

## StateTx and GameState.copy(): transactions without the save round trip

Step 1 of the state-structure migration (#490: M1, and step 1 of M7).

### Before

Fifteen engine sites made a transaction or a what-if run by copying the whole
state through the save format, `GameState.from_dict(state.to_dict(), false)`,
~120 ms on the opening state; then each wrote some fields of the copy back in
its own way (a `state.set` loop, plain assignments, a `_commit` helper).
Invariant 7 fixes the save format, not how state is copied (#489).

### What changed

- **`GameState.copy()`**: an independent copy, field by field: containers
  `duplicate(true)`, each `Character` through `Character.clone()`, the stream
  through `Rng.clone()`. The caches that are not saved (`contact_refused`,
  `hazards_rev`) start empty, as after a load.
- **`StateTx`** (`scripts/engine/state_tx.gd`): `StateTx.begin(state)` gives
  `tx.work`, a copy to change; `tx.commit(fields)` writes back the fields named
  and no others; a transaction never committed changes nothing (a what-if run
  just does not commit); a transaction may begin on another's `work`.
- **The fifteen sites** (`action_system`, `army_system`, `battle_orders`,
  `military_bootstrap` ×3, `military_reorganization`, `prisoner_communications`
  ×2, `prisoner_disposition`, `recruitment_system` ×3, `war_drafts` ×2) use
  `StateTx`. Each commits exactly the fields it wrote back before; writes that
  were not a field (opinions copied per character, a battle merged,
  `LawSystem.commit_scopes`) stay as they were, after the commit.
- **Tests** (`tests/engine/test_state_tx.gd`): a copy saves exactly as its
  original and holds, field by field, what the old round trip held (on the
  state corpus); copies are independent; a copied stream draws the same
  numbers; commit and nesting; no script under `scripts/` copies state through
  the save format.

### Check

The round trip also normalised what it read back (`GameState.whole`,
`decode_values`), so a copy could differ from it where live state holds a value
the save would normalise. For one full run of engine-military, engine-core and
ui, every `StateTx.begin` also built the old round-trip copy and compared them
field by field: 1,542
transactions (625, 243, 674). 1,422 matched exactly. The other 120, all in
engine-military, differed in two ways, neither a behaviour change:

- `metrics` with missing keys, in tests that build a `GameState` by hand: the
  round trip filled every template metric with 0.0 (as `from_dict` does for an
  old save), and one test relied on it. `copy()` now keeps the same guarantee
  (every template metric present); with it, rerunning those files gave 326 of
  326 matching transactions.
- Arrays typed `Array[String]` (in `military_migration`, `prisoner_events`),
  which the round trip rebuilt untyped. Values and the saved JSON are identical.

`tools/state_golden.gd -- --days 10` gives the same hashes on the base and on
this branch for all four corpus states.

`SuiteData.campaign` now keeps the pristine `GameState` and hands out `copy()`.

| On the opening state | Before | After |
| --- | --- | --- |
| One transaction's copy | 128 ms (`from_dict(to_dict())`) | 25 ms (`copy()`) |
| `SuiteData.campaign` cache hit | 113 ms | 60 ms |
| `CampaignFactory.new_campaign` | 1680 ms | 1644 ms (its cost is elsewhere: M2) |

When typed tables arrive (M3/M4), they record undo entries in `StateTx` instead
of being copied; callers do not change.

## Military indexes: a new campaign's officers without whole-ledger scans

Step 2 of the state-structure migration (#490: M2).

### Before

`MilitaryBootstrap.initialize` took 1.66 s of a new campaign's ~1.7 s. Timed by
function (opening campaign, seed 42):

- `MilitaryPopulation.service_refusal`, asked by `MilitaryCommanders.candidate_error`
  for every candidate officer, scanned all 1,468 cohorts for the person's own:
  ~0.5 ms a call, 1,098 calls. `UnitGait` asks it of every marching unit's
  commander twice a tactical substep, so the same scan ran in play.
- `MilitaryCommanders.pick` collected and sorted the realm's officers (a
  comparator that splits strings) on each of its 338 calls.

### What changed

- **`MilitaryIndex`** (`scripts/engine/military_index.gd`): person → cohort
  ids, derived from `state.military_cohorts`, held in the unsaved
  `GameState.military_index` (a copy starts without it). `cohorts_of(state,
  person)` checks every id against the table before returning it. The index is
  rebuilt when the table is another object or another size than it was built
  from. The writers of cohort ids report each write: `added(state, id)` (a new
  id, or an id given a new record) and `removed(state)` keep it current;
  `invalidate(state)` drops it (`MilitaryRoster`, `MilitaryReorganization`,
  `MilitaryBootstrap`, `TownMilitia`).
- **`service_refusal`** reads the person's cohorts from the index. The answer
  is the same: the first cohort by id with a live promise.
- **`pick`** reads the realm's officers in order from
  `DataRepository.commander_order_cache` ("realm|arm" → ids), rebuilt when
  `commanders` is another object or size or the realm bindings change. The
  order is total (ties end on the id), so leaving out the taken afterwards
  keeps it. `SuiteData`'s repository copies start every `*_cache` empty.
- **Tests** (`tests/engine/test_military_index.gd`): the index answers what a
  scan answers on the state corpus; reported writes keep it current; a replaced
  or resized table is read afresh; a copy starts without it; `pick` follows a
  replaced officer table and the memo agrees with a fresh sort.

### Check

For one full run of engine-military and engine-core, every `cohorts_of`
answer was also computed by a scan of the whole table and compared (a check
not committed): 288,115 answers, all identical. Both suites pass, apart from
the 4 ms wall-clock budget in `test_war_ground` once on a loaded 2-core machine
(it passes on CI). `tools/state_golden.gd -- --days 10` gives the same hashes
as `main` for all four corpus states.

| Opening campaign | Before | After |
| --- | --- | --- |
| `MilitaryBootstrap.initialize` | 1,662 ms | 500 ms |
| `CampaignFactory.new_campaign` | 1,676 ms | 702 ms |
| index rebuilds in one `initialize` | (151 with invalidation only) | 3 |

Left for later: `MilitaryReorganization._split` (~290 ms of its own) and
`MilitaryCommanders.serving` (a scan per `_appoint`, ~40 ms).

## Contact scan: a quiet day without the town-by-town distance work

Step 3 of the state-structure migration (#490: M5).

### Before

On the opening campaign a day with no march and no battle took ~300 ms, three
quarters of it in the ten tactical substeps. Timed by function:

- `BattleSystem.detect` (each substep, ~15 ms) asked `town_contact` for every
  garrisoned town and every foe, 374 times a scan at ~22 µs: each call read the
  foe's position again, the town's reach, the map scale and the largest
  clearance radius, and for nearly every pair went on to the clearance branch
  (the town's seat, two radii) before answering "no contact".
- `ArmySystem.march_day_saved` (each substep, ~4.4 ms) built the clearance
  blockers of every unit even when no column had a march to step.

### What changed

- **`BattleSystem.town_contact_at(repo, state, town, f, at, scan)`**: the body of
  `town_contact` with the foe's position read once per scan (`detect` keeps it
  per foe, dropped with its other reads when a contact is acted on) and the
  reads that hold for a scan in `contact_scan(repo)`: the map scale, the
  clearance switch, each town's reach, and `2 × ArmyGround.max_radius + the
  touch`. Past that bound no seat and no arm can bring a foe within a town's
  clearance limit (`r_seat + r_foe + touch`, both radii at most `max_radius`), so
  it answers "" before reading the seat. `town_contact` keeps its signature and
  calls it.
- **`ArmySystem.march_day_saved`** returns at once when no column has a saved
  march entry (the blockers it skips are read only inside the loop).
- **Test** (`tests/engine/test_contact_scan.gd`): for every town and foe of two
  corpus states (23,946 pairs), `town_contact_at` answers what the formula
  without the bound answers; a foe placed 1 m to 1 km past a town's reach too.

### Check

`tools/state_golden.gd -- --days 30` gives the same hashes as `main` for all four
corpus states (30 days takes the `battle` state through its battle and the
opening one through raids). engine-military (1,575 tests) and engine-core (827)
pass in full.

| Opening campaign | Before | After |
| --- | --- | --- |
| `BattleSystem.detect`, one scan | ~15 ms | ~6 ms |
| `TickEngine.resolve_day`, a quiet day (20-day average) | 304 ms | 205 ms |

## Military receipts: a mobilization keeps its request's digest (save version 8)

Step 6 of the state-structure migration (#490: M6). The one step that changes
the save format.

### Before

`military_events` held 537 KB of the opening save's 2.4 MB, nearly all in one
receipt: the opening mobilization (`military:initial`), whose request (428 KB)
repeats every recruit row `military_cohorts` already holds. A mobilization's
request is read by nothing but `MilitaryRoster._replay`, which checks that a
repeated event id carries the same request. Other receipts are read for their
content (`Desertion.total` reads transfer requests; militia and migration tests
read reasons), so they stay as they are.

### What changed

- **`MilitaryRoster.receipt(request, result)`**: a mobilization's receipt is
  `{"request_digest", "result"}`, the digest a sha256 of the request's canonical
  JSON (`request_digest`, sorted keys); every other kind keeps
  `{"request", "result"}`. `_record` writes through it.
- **`MilitaryRoster._replay`** accepts both forms: a digest is compared with the
  new request's digest, a full request as before.
- **`GameState.SAVE_VERSION` 8**: `from_dict` converts a full mobilization
  receipt to the digest form, except while a main-v7 import is pending
  (`MilitaryBootstrap` reads those raw receipts). Older saves keep loading; a
  version-8 save is refused by an older build, as every newer save is.
- **Tests** (`tests/engine/test_military_receipts.gd`): the opening receipt is a
  digest with its result; a repeated mobilization returns its result and enlists
  nobody, a different one under the same id is refused; a version-7 receipt is
  converted on load and still replays; other receipts keep their request.
- **`MilitaryBootstrap._receipt_error`** (the main-v7 import's check) accepts a
  receipt in the digest form, for an import fixture taken from a current save.

### Check

After 30 days from each corpus state, every field but `military_events` hashes
the same as on `main`, and so does every receipt's result; `military_events`
shrinks by ~440 KB in each (opening: 551 KB → 111 KB of JSON). engine-military
and engine-core pass. The golden hashes (`tools/state_golden.gd`) move once,
since the saved receipts are what changed.

## Typed cohorts: `MilitaryCohort` in place of a dictionary per cohort

Issue #490, step M3 (first half; `UnitRoster` follows in its own PR).
`state.military_cohorts` was id → Dictionary; it is now
`Dictionary[String, MilitaryCohort]` (`scripts/engine/military_cohort.gd`).
The save does not change: `to_dict()` writes each cohort as `to_dict()`, and
the corpus' golden hashes (`tools/state_golden.gd`, 4 states, 20 days) are the
same as on `main`.

- **Fields.** Seven text fields, six whole counts, `person_id`,
  `civilian_promises`, and `extra` for any other saved key (a migration's
  `historical_identity`, a split's `organization_reason`). `person_id` and
  `civilian_promises` are saved only when the record had them, as before:
  `has_person()` answers what `has("person_id")` answered.
- **Reading and writing.** Fields are read directly (`cohort.fit`, or
  `count_of(status)` for a status named at run time). Only the owners write a
  cohort or the table: `MilitaryRoster`, `MilitaryReorganization`,
  `MilitaryBootstrap`, `PrisonerDisposition` (a release's promise),
  `TownMilitia` (a stood-down militia's cohorts), and `GameState` (load, copy).
  `tests/engine/test_military_cohort.gd` scans `scripts/` and fails on a write
  anywhere else.
- **Copies.** `GameState.copy()` clones every cohort, so a `StateTx` work copy
  shares no cohort with the live state. `MilitaryRoster._apply_transition`
  still edits clones and swaps them in after its preflight.
- **A main-v7 import.** Its raw records wait in `military_import_cohorts`
  (saved back under `military_cohorts` while `military_migration` has
  `import_main_v7`) until `MilitaryBootstrap._import_main_v7` validates them
  with `MilitaryRoster.record_error` and types them.
- **Replaced, never edited in place.** The map views key their caches on
  `military_cohorts.hash()`, which for a table of objects sees which objects
  are stored, not what they hold. So an owner edits a `clone()` and stores it
  (`activate`, `_appoint`'s donor, a release's promise; `_apply_transition`
  already did). The guard test also fails on `military_cohorts[...].field =`
  anywhere. Property setters that bump a revision were tried instead and
  dropped: they made every clone 60% slower.
- **Tests.** Fixtures build cohorts with `MilitaryCohort.from_dict({...})`.
  A snapshot is `GameState.cohorts_to_dict(state.military_cohorts)`, since a
  deep `duplicate` of a table of objects shares the objects.

## Typed rosters: `UnitRoster` in place of a dictionary per unit

Issue #490, step M3 (second half, after "Typed cohorts").
`state.military_rosters` is now `Dictionary[String, UnitRoster]`
(`scripts/engine/unit_roster.gd`). The save does not change: each roster is
written as `to_dict()`, and the corpus' golden hashes (4 states, 20 days) are
the same as on `main`.

- **Fields.** `commander_id`, `cohort_ids`, and the optional
  `commander_cohort_id`, `living_cap_men`, `appointments`, `vacancy_reason`,
  saved only when the record had them; `extra` for any other key.
- **Reading.** Fields directly, or `UnitRoster.commander_of(state, code)` and
  `UnitRoster.cohort_ids_of(state, code)` for a unit that may have no roster
  (the 27 `military_rosters.get(code, {}).get(...)` reads).
- **Writing.** Only through UnitRoster's methods: `add_cohort`,
  `remove_cohort`, `set_cohorts`, `appoint` (MilitaryCommanders' change of
  command, with its appointment entry), `set_commander_cohort`,
  `set_living_cap`, `vacate`, `clear_vacancy`. Adding or dropping a roster in
  the table: MilitaryRoster, MilitaryReorganization, MilitaryBootstrap,
  TownMilitia, GameState. `tests/engine/test_unit_roster.gd` scans `scripts/`.
- **Edited in place, unlike cohorts.** A roster gains a cohort per enlistment,
  so replacing it on every write would copy its id list each time. Instead
  every write method bumps `UnitRoster.revision`, and the map views add it to
  their cache keys. Since writes go through methods, not property setters,
  `clone()` pays nothing for it.
- **A main-v7 import** keeps its raw roster records in
  `military_import_rosters`, typed with its cohorts in
  `MilitaryBootstrap._import_main_v7`.

## StateTx journal: typed tables are undone, not copied

Issue #490, step M7.2. `StateTx.begin` no longer copies the typed tables
(`StateTx.JOURNALED`: `military_cohorts`, `military_rosters`). The work state
shares them with the live state (`GameState.copy(share)`), and every write to
them is journaled; the other fields are still copied as before.

- **Table writes** go through `StateTx.put(table, key, value)`,
  `StateTx.drop(table, key)`, `StateTx.clear(table)`. Each records the old
  value in the innermost open transaction. `test_state_tx.gd` fails on a
  direct `military_cohorts[...] =` / `.erase` / `.clear` anywhere but
  `game_state.gd` and `state_tx.gd`.
- **Roster writes** already go through UnitRoster's methods; each now calls
  `StateTx.touch(self)` first, which keeps a clone of the roster once per
  transaction. Cohorts need nothing more: a stored cohort is replaced, never
  edited in place, so the table entry's old value is the whole undo.
- **Ending a transaction.** `commit(fields)` writes back the copied fields
  named (a shared table is already live) and hands the journal to the outer
  transaction, if any, so an outer rollback still undoes an inner commit.
  `rollback()` replays the journal backwards. A transaction dropped without
  either (a refusal's early `return`) rolls back when it is freed. In a loop,
  where a local is freed only when next reassigned, call `rollback()` before
  `continue` (`ArmySystem` wound recovery, `RecruitmentSystem.step_day`).
  `begin` reports an engine error if another transaction is still open on the
  same state, the sign of a missing rollback.
- **What-ifs** that never commit (war-room review, prisoner fulfilment trial)
  take `StateTx.trial(state)`, an independent full copy.
- **During a transaction** the live state's typed tables show the work's
  writes. Code inside a transaction must read the work state, as before; the
  journal makes the live state right again only when the transaction ends.
- The person index (`MilitaryIndex`) is dropped on a rollback and on a commit
  with journaled writes.

## Engine documents: one interface, one internals

Two current-state documents replace the scattered engine notes:
`ENGINE_INTERFACE.md` (the `Game` kernel API, orders and action codes, the day's
contract, the read queries, `StateTx`, the typed tables' write rules, saves,
determinism) and `ENGINE_INTERNALS.md` (code shape, `DataRepository`, the `GameState`
field groups, typed records and indexes, the four atomicity mechanisms, the day's phases
and the month's settlement, a subsystem map, tests and guards, known debts).

Removed as superseded: `docs/architecture/READ_SURFACE.md` (a 2026-12-03 regex
inventory of what the views read, stale since steps 10–12) and
`docs/design/data_architecture_requirements.md` (the 2026-09-11 requirements and their
mapping to the code of that date). `DATA_ARCHITECTURE.md` keeps the data schema and
lineage; its code index and its military-ledger note now point to the internals
document. This log stays as the history of why the structure is as it is.

## Writing things down: rules, links, and a dead status audit

`CLAUDE.md` gains two sections. "Writing things down" says where each kind of rule
lives, that documents state the current rule (history goes here and to git), that a
new convention comes with its guard, and what never goes into the repo (notes about
one session, machine or tool; personal preferences). "Before you push"
lists the checks: `parse_all.gd`, the touched suites, the golden-hash comparison for
state changes, and the PR body lines from `cicd_procedure.md`, which is now linked.

`tools/check_doc_links.py` (run by `harness-checks`) fails on a Markdown link, or a
document named in backticks, that points at no file, in the rule and design documents
(not in this log, which names removed files on purpose). Seven citations of the specs
removed in b2e83ec (in `RANDOM_EVENTS.md` outside any `**Scene:**`, `PRD.md`,
`MANOR_SYSTEM.md`, `war_events.md`) now name the spec and point to git history.
`docs/design/FEATURE_STATUS.md`, a 2026-11-10 audit of those removed specs, is
deleted; `PRD.md` §6 says where it went.

## Documentation cleanup: review history removed, dead pointers fixed

`docs/reviews/` (361 files, 244 MB: battle-system and cluster-formation reviews,
contracts and their evidence) is deleted; git history keeps it. The one file a tool
read, the cavalry MARCH phase atlas, moved to
`tools/units3d/data/cavalry_march_phase.json` (`march_gait_review.gd`,
`map3d_march_phase.gd`'s comment). This replaces the Step 4 note that reviews keep
their history in the tree.

The rest of the tracked Markdown no longer points at removed files: citations of the
removed specs name the spec "(in git history)"; pointers to the removed guides,
`.claude/` skills, review evidence and deleted tools are dropped. `MANOR_SYSTEM.md`
loses its 2D-era lines (settlement growth, `MarkMesh`, the world-map test) and its
build-order history; `tools/units3d/README.md` is rewritten as an index of which folder
builds each arm's piece, the shared helpers, the Blender traps, and the older
pipelines that current ones still import; `tools/units3d/infantry_knight/`, which
nothing used, is deleted. The work-folder rule (`*/model_wip/` is local, never
committed) is in `CLAUDE.md`'s Layout, where `.gitignore` now points.

`tools/check_doc_links.py` now covers every tracked Markdown file but this log and
`addons/`; any document named by its path in backticks counts, unless it sits in a
`model_wip/` work folder; links inside code spans and fences are ignored.

## Step 13 — `ActionSystem.validate` returns a message, not English

**Date:** 2026-12-07. The first step of `docs/design/I18N.md` (its section 9 lists the
rest). **Behaviour change:** none intended in English, with one wording fix: MANOR_RUSH's
"There is no work left on a {building} at {manor}" printed the building's raw id and now
prints its label, as every other manor refusal does.

Before: `validate` returned a sentence (`""` = legal), and `Game.try_execute`,
`OrderPipeline`, `WarDrafts`, `WarFront`, `MapObjects` and `BattlePresentation` handed
that sentence on to the screens. Now it returns a message and every one of them hands the
message on; only `scripts/ui/` turns it into words.

### Added

| What | Where |
|---|---|
| `Msg`: `make`, `ok`, `legacy`, `is_ok`, `key_of`, `legacy_text`, `LEGACY` | `scripts/engine/msg.gd` |
| `OrderWords.text(data, state, m)`, `refuses(m)`, `args(...)` | `scripts/ui/order_words.gd` |
| the English table: 110 `order.refused.*` keys, `legacy.text`, `goods.pool.*` | `locale/en.po`; `project.godot` → `internationalization/locale/translations`, fallback `en` |
| the rule | `docs/design/I18N.md`; the inventory of the English left is its section 10 |
| a progress meter for the inventory | `tools/i18n_inventory.py` |
| guards | `tests/engine/test_message_guard.gd` (no `tr()` / `TranslationServer` in the engine; no string literal returned by a validator), `tests/ui/test_order_words.gd` (the table holds exactly the keys the code names; a second language) |

### Changed interface

| Before | After |
|---|---|
| `ActionSystem.validate(req, state) -> String`, `""` = legal | `-> Dictionary` (a `Msg`); `Msg.ok()` = legal |
| `ActionSystem.validate_place(...) -> String` | `-> Dictionary` |
| the private validators `_validate_*`, `_place_refusal(reg, at, off_map_text, into_sea_format)` | `-> Dictionary`; `_place_refusal` takes the two refusal keys |
| replays' `{"error": "<sentence>"}` (`_task_replay`, `_army_task_replay`, `_battle_replay`, `_prisoner_action`) | `{"error": Msg}` |
| `execute`'s early `{"ok": false, "error": "<sentence>"}` | `"error"` is a `Msg` |
| `Game.try_execute` → `{ok, error: String, outcome}` | `error` is the `Msg` (`Msg.ok()` when it ran) |
| `OrderPipeline.apply_order` → `rejected[].error: String` | a `Msg` (the event-choice refusal is `order.refused.no_choice_awaits`) |
| `WarDrafts.review` lines' `refusal`, `deploy`'s `refused[code]`, a draft's `refused` | a `Msg`; a new draft starts with `Msg.ok()`; a String from an older save still reads (`Msg.is_ok`, `OrderWords.text`) |
| `WarFront.plant` → `refused[code]: String` | a `Msg` |
| `MapObjects` action specs' `error` (manor actions, demolish, spy) | a `Msg` |
| `BattlePresentation` order options' and `task_quote`'s `reason` | a `Msg` (its own "not on a battlefield" is `Msg.legacy`) |

Sentences from other sources that `validate` passes on — `LawSystem.refusal`,
`BattleTaskSystem.refusal_of`, `BattleFormation.refusal`, `BattleOrders.preview`,
`RecruitmentSystem.quote` / `replay`, `MapManors.building_blocked` / `purchase_kind`,
`SupplyLines.mark_ahead`, `ArmyTasks.preview`, `PrisonerCommunications`, and
`data.task_words` — are wrapped as `Msg.legacy(text)` (key `legacy.text`). Step 14 moves
them to keys.

### How to migrate a caller

| Code that did | Does now |
|---|---|
| `validate(...) == ""` / `!= ""` | `Msg.is_ok(validate(...))` / `not Msg.is_ok(...)` |
| show the refusal | `OrderWords.text(Game.data, Game.state, m)` (in `scripts/ui/` or a view; never in the engine) |
| grey a button | `OrderWords.refuses(m)` |
| branch on a refusal (`err.contains("into the sea")`) | `Msg.key_of(m) == "order.refused.march_into_sea"` |
| a test: `assert_eq(validate(...), "")` | `assert_eq(validate(...), Msg.ok())` |
| a test: `assert_string_contains(validate(...), "afford")` | `assert_eq(Msg.key_of(validate(...)), "order.refused.no_gold")`, or the whole message with its params |
| a test on a source not moved yet | `assert_eq(m, Msg.legacy("<the sentence>"))` or `assert_string_contains(Msg.legacy_text(m), ...)` |

Callers changed: `Game.try_execute`; the engine's `OrderPipeline`, `SuggestionGenerator`,
`WarDrafts`, `WarFront`, `MapObjects`, `BattlePresentation`; the screens
`army_order_menu`, `king_order_menu`, `spy_order_menu`, `map_detail_panel`,
`laws_screen`, `army_recruitment_panel`, `conversation_scene`, `court_screen`,
`war_folio_panel`, `ledger_screen`, `prisoner_panel`, `battle_panel`,
`war_deploy_scroll`, `war_plan_desk`; the war room's `war_pennants`; 49 test files.
`tools/` had no caller that read the refusal as a String.

### Not done here

- Every other String-returning validator, the saved reasons and logs, missives and the
  presentation builders' own labels: `I18N.md` sections 9 and 10.
- No language but English, and no language choice in the settings.
- No save version bump: the only saved field that changed type is a draft's
  `refused`, and its readers take the old String too. `tools/state_golden.gd -- --days 20`
  prints the same hashes on `main` (`c2d1a82`) and on this branch.

## Step 14 — the word tables move into `locale/en.po`; what was built from them becomes events

**Date:** 2026-12-07. Rulings for this step: the five keyed word tables go into
the translation file, not a second per-language data mechanism; and the save keeps
standardized events, never sentences. `docs/design/I18N.md` (sections 1, 3, 5, 7, 9) is
the rule; this is what moved.

**Behaviour change:** none intended in English. The law-effect summaries, the folio's
order and morale rows, the cooldown refusal and the conduct letters read as before
(`tests/ui/test_words.gd`, `test_laws_screen.gd` render them). A forage hazard's label is
built in code, as a raid hazard's already was (I18N.md §10, "A known exception").

### Removed from `data/`

| Table | Its words are now | Read by |
|---|---|---|
| `data/realm/law_words.csv` (79 rows) | `law.<key>` (the laws screen), `law.refusal_*`, `law.value_*`, `law.channel_*`, `law.phrase_*`, `law.group_*`, `law.page_*`; its fragments `once`, `per_month`, `per_point`, `per_mille`, `per_1000_men` became whole lines, `law.effect.*` | `Words` (`laws_screen`, `law_row`) |
| `data/army/task_words.csv` (17) | `order.refused.task_*`, `order.refused.militia_stays`, `order.limit.law_plunder` | `ArmyTasks`, `ActionSystem` (keys) |
| `data/army/conduct_words.csv` (16) | `conduct.*` (named params in place of `%s`) | `MissiveWriter`, `WarFolio`, `MapObjects`, `WarGround`, `WarIntelInk` |
| `data/army/war_order_words.csv` (12) | `army.order.*`, `army.arm.*` | `WarFolio.order_word`, `Words.word("army.arm", …)` |
| `data/army/army_morale_words.csv` | its thresholds stay as `data/army/army_morale_bands.csv` (`min_score, band`); its words are `army.morale.<band>` | `ArmySystem.morale_band` |

`data/tables.csv` and `DataRepository` lose the four tables and rename the fifth;
`DATA_ARCHITECTURE.md` points to I18N.md for keyed text.

### Changed interface

| Before | After |
|---|---|
| `OrderWords` (`scripts/ui/order_words.gd`) | `Words` (`scripts/ui/words.gd`): every message, not only refusals; `Words.each`, `Words.word(prefix, code)`, `Words.value_word`, `Words.law_phrase`; new param kinds (section 5 of I18N.md); a `n` param reads the plural form |
| `Msg.make` params: int, bool, String | also a message (nested) and an Array of these; `Msg.is_message` |
| `ArmySystem.morale_word(repo, score) -> String` | `morale_band(repo, score) -> String` (a band code) |
| `WarFolio.order_word(repo, order) -> String` | `order_word(order) -> Dictionary` (a Msg) |
| `WarGround.arm_word(repo, arm)` | removed: `Words.word("army.arm", arm)` in the views; an `arm` param in a message |
| `LawEffects.phrase(repo, law, value) -> String`, `channel_word(...)` | `phrase(law, value) -> Dictionary`; `channel_word` removed (a `channel` param) |
| `LawEffects.summary(...) -> String` (joined) | `-> Array` of messages; the screen joins them with " · " |
| `LawSystem.refusal(...) -> String`, `refusal_of(...)["text"]` | `refusal(...) -> Dictionary` (a Msg); `refusal_of(...)["message"]`; `preview(...)["refusal"]` is a Msg |
| `LawSystem.value_label(repo, v)` | removed: `Words.value_word(v)`; a `value_word` param |
| `ArmyTasks.preview` / `issue` / `cancel` / `receive` → `reason: String`, `law_limits: [String]` | `reason` a Msg; `law_limits` an Array of Msg |
| `CourierCard.carrying_words(...) -> String`, `decree_words(repo, order) -> String` | `-> Dictionary` (a Msg with an `orders` list); `decree_words(order) -> Dictionary` |
| `MapObjects.kingdom_lines(...) -> Array[String]`, `_stat(.., tooltip: String)` | `-> Array` (Strings and messages); a stat's tooltip may be a Msg |
| `WarFolio` rows `{label: String, text: String}` | each a String or a Msg |
| `WarGround` slip lines `{text: String}` | `text` a String or a Msg |
| `MissiveLog.words(key, label, text: String)`, `Intel.text_of(f) -> String` | `text: Variant`; `text_of -> Variant` (a words fact may hold a Msg) |
| `DevelopmentSystem.move(.., reason: String)` | `reason: Variant` |
| `OrderPipeline.describe_effects(...) -> String`; `apply_order(...)["ledger"]: Array[String]` | `-> Variant` (a String, or a Msg once a reason is one); `ledger: Array` |
| the tick's `_apply(.., reason: String)` | `reason: Variant` |

Saved fields that now hold events are listed in I18N.md §7; each reader takes a String
as well, so old saves load as they are and `SAVE_VERSION` is unchanged.

### How to migrate a caller

| Code that did | Does now |
|---|---|
| `repo.law_words[key]` (and the other four tables) | `Words.word("law", key)` in a view; a message in the engine |
| `String(x)` on a field listed above | `Words.text(data, state, x)` in a view; `Msg.is_ok(x)` to test it |
| `"%s …" % word` in the engine | `Msg.make(key, params)`, the sentence moved to `en.po` |
| a test on a moved word | the message (`assert_eq(x, Msg.make(...))`), or `Words.text` where the readable line is the point |

### Not done here

- The other sources still passed on as `legacy.text` (step 15) and the saved reasons
  that never used a word table (steps 16–20).
- No language but English; no language choice in the settings.
- `tools/state_golden.gd -- --days 20`: see this PR's description (an outcome's `notes`
  and a law's reasons are now messages, so a run that writes them hashes differently).

## The kernel: one folder, one class, two queues

**Date:** 2026-12-07. Tommy's rulings for this change:

- The module that simulates every event and every calculation is the **kernel**. That
  is its official name in code and in the documents.
- It lives in one folder and is one class.
- The UI talks to it through queues. Every write is a message with an id, put on the
  inbound queue. When the kernel is stepped it takes the whole inbound queue at once,
  runs it, and answers on the outbound queue with the same id.
- Reads are synchronous. A field is read directly; a computed read goes through
  `Kernel.query`. A read is not queued: it changes nothing, so a queue gives it none of
  its guarantees and costs it a frame.
- Nothing outside the kernel writes the kernel's state, by any route. This is strictly
  forbidden, not discouraged.
- `SignalHub` goes.

### Design

1. **Folder.** `scripts/engine/` becomes `scripts/kernel/`, and `tests/engine/`
   becomes `tests/kernel/`. A new class `Kernel` (`scripts/kernel/kernel.gd`,
   `RefCounted`) takes the simulation half of the old `Game` autoload: `data`, `state`,
   the `TickEngine`, the month's report, campaign start / load / save / restart, the day,
   orders, the war room's drafts and plans, letters.
2. **Interface.** `post(kind, args) -> id` puts a command on the inbound queue.
   `step()` runs the whole inbound queue in order. `drain_outbox()` hands over the
   outbound queue and empties it. `query(kind, args)` is a synchronous read.
   `revision` counts the steps that changed the state.
3. **Ids.** An id is the kernel's own sequence number, 1, 2, 3 … It is unique within a
   kernel and deterministic (invariant 2); a random UUID would bring a random source
   for nothing. A reply is `{id, kind, reply}`; an event the kernel raises by itself
   (a month closed, a decision now pending, a day stopped on an error, the war room's
   plans changed, letters seen) is `{id: 0, kind, payload}`.
4. **Time.** The kernel sees no seconds (invariant 2). The clock — speed, holds, the
   banked seconds, the day's progress — stays on the UI side in `PlayClock`, which
   advances time by posting `advance_day`. The clock is pacing for the player, not
   simulation.
5. **Who steps the kernel.** Two places, and no other: `Game` once a frame, and
   `PlayClock` once per day it runs, because the next day may not run until the last
   one's result is known (a spy's report that arrives stops the frame). A source scan
   checks this.
6. **`Game`.** The UI's end of the queues. It holds the kernel and the clock and routes
   the outbound queue: a reply to the callback given with its command, an event to the
   handlers registered for its kind, a new `revision` to the views that watch it. It
   delivers only after a step has finished, so no handler runs while the kernel is
   half-way through a change (the old synchronous signals could). Its `state` and
   `data` are read-only forwards; the follow-up change that hands each view the kernel
   removes them.
7. **The model.** `scripts/llm/` is outside the kernel. `CourtVoice` makes the model
   call and posts what came back as commands.
8. **The write ban, checked twice.** A source scan rejects writes to kernel state
   outside `scripts/kernel/`. At runtime, in debug builds and in the test suite, the
   kernel hashes its state at the end of each step and checks the hash at the start of
   the next one: any write in between, by any route, fails an assertion.
9. **One thread.** Every caller of the kernel runs on the main thread. A worker thread
   hands its result to the main thread before anything is posted. A source scan keeps
   `Thread`, `Mutex` and `WorkerThreadPool` out of `scripts/kernel/`.

### What moved

| Before | After |
|---|---|
| `scripts/engine/`, `tests/engine/` | `scripts/kernel/`, `tests/kernel/` |
| `ENGINE_INTERFACE.md`, `ENGINE_INTERNALS.md` | `KERNEL_INTERFACE.md`, `KERNEL_INTERNALS.md` |
| `Game` (the kernel, `scripts/ui/game.gd`): `data`, `state`, `engine`, every write function | `Kernel` (`scripts/kernel/kernel.gd`); `Game` keeps read-only forwards and is the UI's end of the queues |
| `Game.<write>(args)`, returning at once | `Game.send(&"<write>", [args], on_reply)` or `await Game.ask(&"<write>", [args])` in the game; `Game.run(&"<write>", [args])` in `PlayClock`, tools and tests |
| `Game.pending_decision()`, `battle_view()`, `review_drafts()` | `Game.kernel.query(&"pending_decision")` … |
| `Game.Result`, `Game.landed` | `Kernel.Result`, `Kernel.landed` |
| `Game.clock_speed`, `set_clock_speed`, `resume_speed`, `day_progress`, `hold_clock`, `release_clock_holds`, `is_holding_clock`, `clock_held` | `Game.clock.speed`, `set_speed`, `resume_speed`, `day_progress`, `hold`, `release`, `is_holding`, `held` (`PlayClock`, which `GameRoot` no longer makes for itself) |
| `SignalHub.state_changed` | `Game.on(&"revision", handler)` |
| `SignalHub.report_ready`, `battle_decision_changed`, `day_stopped`, `plans_changed`, `missives_seen` | kernel events: `Game.on(&"month_closed" \| &"decision" \| &"day_stopped" \| &"plans_changed" \| &"missives_seen", handler)` |
| `SignalHub.battle_decision_requested`, `missive_read` | removed: nothing listened |
| `SignalHub.clock_changed`, `clock_held_changed` | `Game.clock.speed_changed`, `held_changed` |
| `SignalHub.news_published`, `menu_requested`, `realm_card_requested`, `battle_view_requested` | the same signals on `Game` (UI to UI) |
| the `SignalHub` autoload, `tests/ui/test_signal_hub.gd` | removed; `tests/kernel/test_kernel_queue.gd`, `tests/ui/test_game_queue.gd` |
| a test writing `Game.state.x = …`, `Game.state = …`, `Game.data = …` | `Game.fixture(func(s: GameState) -> void: s.x = …)`, `Game.run(&"adopt_state", [state])`, `Game.use_data(repo)` |
| `test_engine_isolation.gd` | `test_kernel_isolation.gd`, with the write scan, the thread scan and the stepping scan |

### Breaking changes for anyone with work in progress

- Every call of a `Game` write function. The mechanical part (`Game.x(a, b)` →
  `Game.run(&"x", [a, b])` in tests and tools; the clock renames; `Game.Result`) was
  done by a script over the whole tree, and the same script works on a branch.
- A screen that used a write's return value now waits for it: `await Game.ask` or a
  reply callback. Code after a `send` runs **before** the write.
- A connection to `SignalHub` fails to parse: the autoload is gone.
- A test that writes the state directly now fails at its next step (the seal).
- In the test suite `Game.pump_on_send` is on (`tests/pre_run.gd`): each `send` runs at
  once, so a screen's test reads the state right after a click. The game always waits
  for the frame's pump; `test_game_queue.gd` covers that timing.

### Known limits

- The static write scan catches the direct forms only. A write through a local
  variable that holds part of the state is caught at runtime by the seal, and only on
  a path some test or debug session runs.
- The seal hashes the whole save form twice per step in debug builds. It is off in
  release builds.
- `Game` still carries the four UI-to-UI signals, the clock and the model call. They
  move to their owners when `Game` itself goes (each view handed the kernel).
- The CI category names (`engine-core`, `engine-economy`, `engine-military`,
  `engine-body-day`) are unchanged; renaming them changes what people type.

## No `Game` autoload: each view finds its session in the tree

**Date:** 2026-12-08. Part B of #508 (PR #510). Tommy chose how a view finds its
session: tree lookup (option 1 in #508), not explicit injection.

### Design

1. **`Session`.** The `Game` autoload's script becomes the class `Session`
   (`scripts/ui/session.gd`): the UI's end of one kernel's queues, the play clock and
   the model seam. It is an ordinary class: nothing about a session is global, and two
   can run side by side.
2. **Tree lookup.** `Session.provide(node, s)` marks a provider; `Session.of(node)`
   walks up to the nearest one, or returns null. The views are mostly instanced from
   scenes, so explicit injection would mean a `setup()` call at every creation site;
   the tree already says which root a view belongs to. The cost is one rule: a view
   stands under a provider. A view looks its session up once, in `_enter_tree`, into
   a plain field: B1 had used a getter that walked the tree on every read (B5).
3. **Who provides.** `GameRoot` uses a session provided above it, else makes its own in
   `_enter_tree`, before its children enter. A tool's root node makes one with
   `Session.make_on(self)`. A test file extends `SessionTest` (`tests/session_test.gd`):
   the test node provides the file's own session, made with the suite's settings when
   the test enters the tree (not on first read: a view looks for its provider as it
   enters the tree, so a test that adds a `GameRoot` before it reads `session` must
   already provide one). The session node stands under the root, because GUT warns
   about children a test leaves behind, and is freed when the test leaves the tree.
4. **Static helpers** have no node to ask: they take the session, or the `data` and
   `state` they read, as arguments. `UiPalette` reads its own look tables
   (`UiPalette.data()`): the look is the same for every session.
5. **Guards.** `tests/ui/test_session_lookup.gd`: the lookup, two sessions side by side,
   no code naming the `Game` autoload, and in `scripts/` only `GameRoot` and `Session`
   make or provide a session. The layer scans of `scripts/war_room/`,
   `scripts/ledger3d/` and the map3d layers look for the session instead of the
   string `Game.`, and transitively: through every class a script names
   (`SessionTest.session_route`). A per-file scan had missed three ui drawing classes
   the layers call (B6).

### What moved

| Before | After |
|---|---|
| the `Game` autoload (`project.godot`) | removed; `Session` (`scripts/ui/session.gd`) |
| `Game.x` in a view | `session.x`: `var session: Session`, set in `_enter_tree` (`Session.of(self)`); `Map3DView` looks it up once when its world loads |
| `Game.data` / `Game.state` in a static helper (`MapDetailPanel.house_of_card`, `LawRow.refusal_words`, `CampaignMessages.text`, `NewsDate.day`, `ClockControls.toggle`, …) | the helper takes `data` / `state` |
| `UiPalette` reading `Game.data` | `UiPalette.data()`, its own look tables (`DataRepository.load_look`) |
| the user folder migration in `Game._ready` | `GameRoot._ready` |
| `tests/pre_run.gd` setting `Game.data.balance["map3d_default"]`, `campaign_maker`, `pump_on_send`, `save_path` | `SessionTest.make_session()`; `pre_run.gd` keeps the settings that are not a session's |
| a test `extends GutTest` using `Game.` | `extends SessionTest`, using `session.` |
| `EventTally.new()` | `EventTally.new(session)` |
| `BattleStage.raise / stage / reinforce / stage_militia(…)` (`tools/battle_stage.gd`) | the same, with the session first |
| a tool reading `Game.` | `session = Session.make_on(self)` in `_ready` |
| `SuiteData.repo()` | `SuiteData.loaded()` (the data as loaded) plus the stand-off off; `repo()` unchanged |
| `test_war_room_isolation.gd`, `test_ledger_math.gd`, `test_map3d_preview.gd` scanning for `Game.` | scanning for the session, through every class a script names |
| `CompassLayer` reading `Game.clock.speed` and `Game.data` | handed `data` and a `speed_fn` by `Map3DHud.bind` (`ctx.repo`, `ctx.clock_speed`): a preview's compass no longer turns with the game's clock |
| `MapRuler.draw(ci, a, b, …)`, `ScaleBar.draw(ci, bar, area, …)` reading `Game.data` | `MapRuler.draw(ci, data, a, b, …)`, `ScaleBar.draw(ci, data, bar, area, …)` |
| `session.state`, `data`, `engine`, `current_report`, `last_error_detail`, `campaign_maker`: read-only forwards to the kernel | removed (2026-12-08); `session.kernel.state`, `session.kernel.data`, … (scripted, ~3,500 references) |

### Breaking changes for anyone with work in progress

- `Game` no longer exists: a script naming it does not parse. In a view, `Game.` →
  `session.` (`var session: Session`, set in `_enter_tree` with `Session.of(self)`);
  a node used before it enters the tree is handed it; in a static helper, take the
  data, the state or the session as an argument.
- A session has no `state`, `data`, `engine`, `current_report`, `last_error_detail`
  or `campaign_maker` of its own: read them on its kernel (`session.kernel.state`).
  A typed `Session` does not make the parser reject the old form, so search for it.
- A test that runs the kernel or puts a view in the tree extends `SessionTest`, not
  `GutTest`. A view it never adds to the tree has no provider: `Session.provide(view,
  session)` (see `tests/ui/test_king_map_bridge.gd`).
- The tests of one file share one session, as all files shared the autoload; a file no
  longer sees what another file left in the kernel.
- A tool makes its own session (`Session.make_on(self)`) before any view enters.
- `MapRuler.draw` and `ScaleBar.draw` take the data as their second argument; a
  `CompassLayer` is handed `data` and `speed_fn` by its owner.

### Known limits

- The four UI-to-UI signals, the clock and the model call stay on `Session`.
- A view outside every provider's subtree gets null from `Session.of`; nothing checks
  that statically, only the tests that put each view in the tree.

## One name: the kernel

**Date:** 2026-12-08. Part C of #508. #506 named the simulation module the kernel
(`scripts/kernel/`, the class `Kernel`); the CI categories and much of the prose still
called it the engine. Tommy asked for one name everywhere (2026-12-08).

### What changed

| Before | After |
|---|---|
| CI categories `engine-core`, `engine-economy`, `engine-military` | `kernel-core`, `kernel-economy`, `kernel-military` (`tests/categories.json`, `run_tests.sh --fast`, the selector and its tests, `cicd_procedure.md`, `KERNEL_INTERNALS.md` §9); the CI jobs are named after them |
| "the engine" in the documents and in code comments, for the simulation | "the kernel"; `[ENGINE]` steps in the PRD and council flows are `[KERNEL]`; "引擎" is "内核" |
| "faction engine" (PRD) | "faction system": a subsystem, not the simulation |
| `scripts/engine tools/tools.gd` | deleted: a scratch copy, superseded by `CampaignFactory` |
| `cicd_procedure.md` citing an `engine-body-day` category | the rule without the example: the category no longer exists |

Kept as they are, because "engine" means something else there: the `engine` field and
its class `TickEngine` (the day and month machinery), "BG-1 Tick engine" (that class),
Godot's engine (`Engine.max_fps`, an engine bug, the frame counter), siege engines,
the art pipeline's READMEs under `tools/units3d/` (the runtime and Blender tools),
`docs/references/`, and the player-facing text in `RANDOM_EVENTS.md` and
`game_story/`. This log keeps its history as written.

### Breaking changes for anyone with work in progress

- `./run_tests.sh --category engine-*` is `--category kernel-*`; a branch that adds a
  route to `tests/categories.json` names the new categories.
- The rewrite was scripted: `sed -E 's/engine-(core|economy|military)/kernel-\1/g'` on
  the files that name a category; the prose by phrase rules applied to comments only
  (`the engine` → `the kernel`, …), skipping lines about siege engines, then each
  remaining case by hand.

## State caches live on the state; static vars are listed

**Date:** 2026-12-08. Issue #515. After #508 removed the `Game` autoload, the kernel's
process-wide state was the caches it kept in class-level statics: shared by every
`GameState` in the process (the live one, a transaction's `work`, a `trial`, a test's
fixture, a second session's), cleared by hand (`RealmEconomy.forget()` in about 45
test files, `DataRepository.forget_derived()`), and right only as long as each key
caught every input. `MapOwnership`'s did not: it was keyed by the number of moved
provinces, not who held them, and relied on `invalidate()` at every transfer.

### What changed

| Before | After |
|---|---|
| state-derived caches in `static var`s (`MapOwnership`, `MapManors`, `TownStores`, `MarketSystem`, `RealmEconomy`, `Hazards`, `ArmySystem`) | buckets of `state.cache` (`StateCache`, new): empty in a copy, shared with a transaction's `work` and kept after it; each bucket keyed by everything it reads, or by the state object |
| `MapOwnership` keyed by `province_owner.size()`, dropped by `invalidate()` at each transfer | keyed by the repository, `province_owner` and `manor_province`; `invalidate()` removed |
| `MapManors.controlled_provinces` cached in the repository's cache | on the state |
| `ArmySystem._unit_cache` holding a reference to a state's `army_roster` | on that state |
| `RealmEconomy`'s static layout and lines (`province_codes`, `province_range`, `bucket_of`, …), `forget()` | `RealmEconomy.Cache` per state, `RealmEconomy.layout(repo, state)`; `forget()` removed (`compute_count` stays, a test seam) |
| `UnitRoster.revision`, one counter for every roster | a counter per roster; `UnitRoster.revision_of(rosters)` for a table |
| `GameState.from_dict(d, invalidate)` | `from_dict(d)`: a loaded state has its own empty cache |
| `TownStores.forget()`, and `MarketSystem.forget()` clearing route sums | removed; `MarketSystem.forget()` clears the per-pack goods table only |
| no rule on `static var` | every one under `scripts/` listed with its reason (`tests/kernel/test_static_state.gd`, `KERNEL_INTERNALS.md` §4.1); the screen state still kept process-wide is the `SESSION_DEBT` list, for #513 |

### Breaking changes for anyone with work in progress

- `RealmEconomy.forget()`, `TownStores.forget()`, `MapOwnership.invalidate()` and
  `MapOwnership.cache_owner_version` are gone. A test that called them to start clean
  needs nothing: a new state starts with an empty cache. A test that changes the
  repository's data under a state drops that state's bucket:
  `state.cache.drop(&"realm_economy")`.
- `RealmEconomy.province_codes` / `province_range` / `bucket_of` are read from
  `RealmEconomy.layout(repo, state)`.
- `GameState.from_dict(d, false)` is `GameState.from_dict(d)`.
- A new `static var` fails `test_static_state.gd` until it is listed with its reason.
- Scripted: the `from_dict(…, false)` calls (61, by matching parentheses); the
  `RealmEconomy.forget()` lines inside test hooks (53), and the 22 `after_each`
  functions left empty by that. The mid-test calls were rewritten by intent.

## The layer guard

**Date:** 2026-12-09. Issue #513, step 1. The UI side had no direction rule: `scripts/ui/`,
`scripts/map3d/` and `scripts/war_room/` named each other's classes, and the only checks
were three scans for one symptom (a view reaching the session) and the kernel's own
isolation scan. #510 showed what the symptom scans miss: a helper in `ui/` that a view
used began reading the session, and nothing failed until the global was gone. #513 sets
five layers (kernel, foundation, views, game UI, flow) and one rule, "never upward";
this step adds the guard for that rule and moves no code.

### What changed

| Before | After |
|---|---|
| `test_kernel_isolation.gd`: the kernel names no ui/llm/common class | `tests/test_layers.gd`: no script under `scripts/` names a class or script of a higher layer, by `class_name`, by `preload`/`load` of a script, or through the scripts a preloaded scene or resource attaches; the kernel is its layer-0 case |
| the same file's scans of who writes and steps the kernel, its thread scan, the war classes being `RefCounted` | `tests/kernel/test_kernel_access.gd`, unchanged |
| `CLAUDE.md` "Layers": one paragraph per folder | the layer table, pointing to #513 for the reasons |
| no layer for a new folder under `scripts/` | the guard fails until `LAYERS` gives it one |

Today's upward references sit in the guard's sorted `KNOWN` list (31 entries, all to
`scripts/ui/`: map3d 22, war_room 6, ledger3d 2, llm 1), generated by the guard's own
scan, not written by hand. The guard fails on a reference not in the list and on a list
entry that no longer occurs, so each later step of #513 deletes its entries in the same
PR, and the list is empty when #513 is done. `test_war_room_isolation.gd`,
`test_ledger_math.gd`'s scan, `test_map3d_preview.gd`'s scan and `session_route` stay
until the steps that empty their folders' entries. The guard runs in the `ui` category,
which every change under `scripts/` or `scenes/` selects.

### Breaking changes for anyone with work in progress

- A branch that adds a reference from a lower layer to a higher one fails
  `test_layers.gd`: pass the data down instead (#513, "Migration"). Do not add it to
  `KNOWN`.
- A branch that adds a folder under `scripts/` adds it to `LAYERS` in `test_layers.gd`.
- `tests/kernel/test_kernel_isolation.gd` is gone: a test added to it goes to
  `test_kernel_access.gd`, or is covered by the layer guard if it checked what the kernel
  names.

## Step 15a — the battlefield's refusals become messages

**Date:** 2026-12-09. Issue #518. Step 13 made `ActionSystem.validate` return messages,
but it still wrapped the battlefield's own refusals as `Msg.legacy(text)`: unit tasks
(`BattleTaskSystem`), formations (`BattleFormation`) and warrants (`BattleOrders`). Those
sources also reached the player without `ActionSystem`, through courier deliveries, the
war folio, the battle panel and battle event choices. Step 15 was planned as one PR; it
split by area (#518) because recruitment's quote nests three more validators: 15b takes
the manors and supply, 15c recruitment and prisoners.

### What changed

| Before | After |
|---|---|
| `BattleTaskSystem.refusal_of` / `_refusal` / `_format_error` return a sentence | a message, `order.refused.unit_task_*` |
| `BattleFormation.refusal` returns a sentence; `RETIRED` is the sentence | a message; `RETIRED` is the key `order.refused.formation_retired` |
| `BattleOrders.refusal` and `preview`'s `reason` are sentences | messages, `order.refused.warrant_*` |
| `ActionSystem` wraps them: `Msg.legacy(...)` (`_validate_task`, `_validate_battle_order`, `_validate_formation`) | passes them on |
| a refused task's or warrant's `reason` in `unit_tasks` / `battle_orders`, and a courier's `said` for it, a String | a message; the other transitions stay English until step 19 |
| `battle_panel`, `battle_report_panel` and `war_folio_panel` print the stored `reason` as it is | through `Words.text` |
| `tools/i18n_inventory.py` scans `scripts/engine/`, which is gone, and prints 0 | scans `scripts/kernel/` and fails when it finds no script |

33 keys join `locale/en.po` with their English unchanged; the duplicate-request refusals
reuse `request_id_reused_unit_task` and `request_id_reused_warrant`.
`test_message_guard.gd` adds `MOVED`: the moved functions, by file, return no sentence.

The inventory with the tool fixed counts 1266 on `main` before this step, not the 1262
`I18N.md` recorded after step 14: four literals were added in between, unseen while the tool
scanned nothing. After 15a: 1223.

### Breaking changes for anyone with work in progress

- `BattleTaskSystem.refusal_of`, `BattleFormation.refusal` and `BattleOrders.refusal`
  return a message: test with `Msg.is_ok(m)`, word with `Words.text`.
- `BattleFormation.RETIRED` is a key: compare with `Msg.make(BattleFormation.RETIRED)`.
- A stored task or warrant `reason`, and a courier's `said`, may be a message: show it
  through `Words.text`, never `String(...)`.

## Step 15b — the manors' and the supply towns' refusals become messages

**Date:** 2026-12-09. Issue #518. After 15a, `ActionSystem` still wrapped the manor
refusals (`MapManors.building_blocked`, `purchase_kind`'s `error`) and a supply town's
reason (`SupplyLines.mark_ahead`) as `Msg.legacy(text)`. Recruitment and prisoners were
planned here too, but each nests further validators (`MilitaryRoster.capacity_error`,
`MilitaryCommanders.candidate_error`, `LawSystem.prisoner_refusal`, the ledger's transfer
errors), so they became step 15c (#518).

### What changed

| Before | After |
|---|---|
| `MapManors.building_blocked` returns a sentence, with English articles and the land in words (`describe_land`) | a message (`building_needs_land` with the land tokens, `building_needs_first` with the prerequisite); `describe_land` leaves the kernel as `Words.land` |
| `MapManors.purchase_kind`'s `error`, a sentence | a message (`manor_not_bordering`, `manor_abroad_not_touching`), `Msg.ok()` when buyable |
| `SupplyLines.eligibility` / `march_eligibility` / `mark_ahead`: town → `""` or an English hint formatted from `army_supply_orders.csv` (`pick_far`, `pick_far_end`, `pick_ahead`) | town → `Msg.ok()` or a message (`supply_too_far`, `supply_too_far_end`, `supply_ahead`); the three rows leave the CSV for `locale/en.po` |
| readers test `String(why) == ""` and print the sentence | `Msg.is_ok(why)`; the order menu words a greyed town with `Words.text`; the 3D map's and the war room's rings light on `Msg.is_ok` |

`Words` gains two param names: `prereq` (a building) and `land` (a building's land tokens).
The English moves with them: "A market needs a manor house standing first" becomes
"The market needs the manor house standing first", since a key's wording cannot choose
"a" or "an" in English.

### Breaking changes for anyone with work in progress

- A supply eligibility map's values are messages: test with `Msg.is_ok`, word with
  `Words.text`, never `String(v) == ""`. The rewrite applied to the tests here:
  `String\((e|ok|…)\[..\]\) (==|!=) ""` → `(not )Msg.is_ok(…)`.
- `MapManors.describe_land` is gone: `Words.land(data, tokens)`.
- `army_supply_orders.csv` has no `pick_far`, `pick_far_end` or `pick_ahead` row.

## Step 15c — recruitment's and the prisoner commands' refusals become messages

**Date:** 2026-12-09. Issue #518. The last order refusals `ActionSystem` wrapped as
`Msg.legacy(text)` were recruitment's and the prisoner commands'. Both answered through
validators they nest, which other callers share:
- recruitment: `MilitaryRoster.capacity_error` and `composition`, and
  `MilitaryCommanders.candidate_error`, which ends in `MilitaryPopulation.service_refusal`;
- the prisoner commands: `LawSystem.prisoner_refusal`.

Those validators move with them, so a check has one answer, a message, whoever asks it.

### What changed

| Before | After |
|---|---|
| `RecruitmentSystem.normalize` / `quote` / `replay`: `{"error": sentence}`; the quote's two shortfalls joined by a space | messages (`recruit_*`); two shortfalls are `recruit_short_both` with both nested |
| `capacity_error`, `composition`, `candidate_error`, `service_refusal`: `""` or a sentence | `Msg.ok()` or a message (`army_*`, `commander_*`); a promise's saved reason is nested as `Msg.legacy` |
| `PrisonerDisposition`, `PrisonerCommunications._capital` / `_send`, `LawSystem.prisoner_refusal`: sentences | messages (`prisoner_*`) |
| the prisoner letters store `String(error)` as an offer's, a response's and a fulfilment's reason | the message itself; "not delivered" is `prisoner_offer_undelivered` with the reason nested |
| an assembly's `pause_reason`, a String | may be a message (a commander or capacity refusal); the panel words it with `Words.text` |
| `Msg.legacy` around sources' sentences in `ActionSystem` | only around a value tested to be a String: an older save's, or a later step's source (WorldLedger, a promise's saved reason). A guard checks it |

80 keys join `locale/en.po`. The English is unchanged, except that the capacity and
composition sentences gain an article. Load-time integrity strings that quote a nested
refusal show its key (developer-facing; step 22). The inventory: 1133 (validator 85).

### Breaking changes for anyone with work in progress

- `capacity_error`, `candidate_error`, `service_refusal` and `prisoner_refusal` return a
  message: test with `Msg.is_ok`, never `== ""`.
- `composition`'s, the quote's and the prisoner functions' `error` is a message.
- A prisoner letter's stored reasons and an assembly's `pause_reason` may be messages:
  show them through `Words.text`.

## The foundation layer: what every view shares moves to `scripts/common/`

**Date:** 2026-12-09. Issue #513, step 2. The three views (the 3D map, the war room, the
3D ledger) named 27 classes of `scripts/ui/`: the theme, the words, the drawing helpers
and the settings sat beside the screens that read the session, so every view depended
upward. They move into layer 1, `scripts/common/`, in five folders; class names do not
change. Tommy, 2026-12-09: "你直接继续做吧……先把整体架构整理好，整理好其他人就可以开始继续往下开发了，然后我们慢慢修细节."

### What moved

| Folder | Classes |
|---|---|
| `common/art/` | what `common/` held: `ArtTable`, `GameArt`, `HouseArms`, `ManorPalette`, `MapPalette`, `TerrainPaint` |
| `common/theme/` | `UiPalette`, `VellumPanelStyle` (from `ui/`) |
| `common/words/` | `Words`, `CampaignMessages`, `CourtWords`, `DayNews`, `NewsDate` (from `ui/`) |
| `common/draw/` | `MapRuler`, `ScaleBar`, `CompassLayer`, `MapLettering`, `ManorBadges`, `ArmyCounters`, `ResourceIcon`, `ResourceIconSet` (from `ui/`); `Map3DDeclutter` (from `map3d/`) |
| `common/settings/` | `GameSettings`, `FrameCap` (from `ui/`); `Map3DQuality` (from `map3d/`) |

Three moves are beyond #513's list, found by running the guard's scan on the planned move
before making it. Each would have left a new upward reference:
- `UiPalette` names `VellumPanelStyle`, one of "the style boxes" the plan puts in the theme.
- `ArmyCounters` spreads its pieces with `Map3DDeclutter`, pure geometry.
- `GameSettings` reads the graphics tier from `Map3DQuality`, a setting.

### What changed

- `NewsDate` keeps no state: the day GameRoot pins while it tells what a day's end brought
  is `Session.news_day`, and `NewsDate.day(state, pinned)` is pure. Its `static var` leaves
  `test_static_state.gd`'s `SESSION_DEBT`.
- `tests/test_layers.gd`'s `KNOWN`: 31 entries → 4, all `map3d/map3d_view.gd`'s (step 3).
- `test_war_room_isolation.gd` and `test_ledger_math.gd`'s session scan are gone. Their
  folders no longer name a higher layer, so the layer guard covers them.

### Breaking changes for anyone with work in progress

- Paths only. A branch that edits a moved file rebases and runs #513's step 2 migration
  script, which moves the files with their `.uid` and rewrites every `res://` path, scene
  `ext_resource` and `test_static_state.gd` entry. Code that names a class needs nothing.
- `NewsDate.dated_to` is gone: set `session.news_day`; read `NewsDate.day(state, session.news_day)`.

## The map screen: the 3D map view reads no session

**Date:** 2026-12-09. Issue #513, step 3; the proposal is written in the issue. After step 2,
the guard's last four exceptions were all `map3d_view.gd`'s: `Map3DView.attach` named
the three panels it wired (`MapDetailPanel`, `CountryPanel`, `ArmyOrderMenu`) and the
session it created the view from, and `_load_world` asked `Session.of(self)` for the
reign, the clock and the day's progress. The panels already opened themselves on the
view's signals; the view only had to stop wiring them and stop looking the session up.

### What changed

| Before | After |
|---|---|
| `Map3DView.attach(panel, detail, country, on_hover, orders, given)` | `MapScreen.attach(...)`, same arguments: `scripts/ui/map/map_screen.gd`, layer 3 |
| `_load_world` reads `Session.of(self)`; the title passes its preview reign as a `state_fn` meta | the screen calls `Map3DView.feed(state_fn, clock_fn, day_fn)` before the world loads (`MapScreen.feed_from(view, session)`); a view fed nothing draws no reign |
| the map's panels and order menus in `scripts/ui/` | `scripts/ui/map/`: `MapDetailPanel`, `ArmyOrderMenu`, `CountryPanel`, `MarchConfirmPanel`, `KingOrderMenu`, `SpyOrderMenu`, `LedgerOrderMenu` (by script) |
| `tests/test_layers.gd` `KNOWN`: 4 | empty: no exception to the layer rule |
| `test_map3d_preview.gd`'s session scan; `SessionTest.session_route` | gone: the layer guard covers them |
| tests build a view with `Map3DView.create(session.kernel.data, …)` | `map_view(…)` (`SessionTest`), which feeds it from the session: 31 calls, by regex |

`Map3DContext` gained no field and the view's signals did not change (#513, "Step 3
proposal").

### Breaking changes for anyone with work in progress

- `Map3DView.attach` is `MapScreen.attach`.
- A view no longer finds its reign. Code that creates a `Map3DView` feeds it:
  `MapScreen.feed_from(view, session)` in a screen, `view.feed(func() -> GameState: …)`
  elsewhere, `map_view(scene_path)` in a `SessionTest`. The `state_fn` meta is gone.
- Paths of the seven moved panels: rebase and run #513's step 3 migration script.
- A view that names a higher layer now fails the guard with no list to join.

## The war room screen in `ui/war_room/`; the table's look in `ui/table/`

**Date:** 2026-12-09. Issue #513, step 4. Two folder names said the wrong thing:
- the war room's screen and panels (`WarRoomScreen`, the folio, the plan desk, …) were
  ten loose `ui/war_*.gd` files;
- `ui/war_table/` held the look of the table every screen stands on, the title realm and
  the council's seal, not the war room.

Two of its classes also kept one session's screen state process-wide.

### What changed

| Before | After |
|---|---|
| `scripts/ui/war_*.gd` (10) | `scripts/ui/war_room/` |
| `scripts/ui/war_table/` (14) | `scripts/ui/table/` |
| `WaxSeal.heard_tick` / `heard_ids` / `heard_all`, static | `Session.heard_*`; `WaxSeal.hear(session, tick, ids, all)` |
| `TitleRealm.handed`, static; `TitleRealm.take_handed()` | `Session.handed_map`; `TitleRealm.take_handed(session)`. The hand-over feeds the view with `MapScreen.feed_from` |
| `MainMenu.landing_frame`, static (planned for step 5, done here as the same kind of change) | `Session.landing_frame` |

`test_static_state.gd`'s `SESSION_DEBT` list is empty and gone: no screen state is kept process-wide.

### Breaking changes for anyone with work in progress

- Paths only for the moves: rebase and run #513's step 4 migration script.
- `WaxSeal.hear(tick, ids)` is `WaxSeal.hear(session, tick, ids)`; the heard record is
  `session.heard_*`. `TitleRealm.take_handed()` takes the session. `MainMenu.landing_frame`
  is `session.landing_frame`.

## Flow and shell: `GameRoot` splits in two

**Date:** 2026-12-09. Issue #513, step 5 (Tommy on the `Session` correction: "行我觉得你的想法合理，做吧").
`GameRoot` was 1,493 lines that changed for two reasons:
- the application's lifecycle: launch, title, reign entry, clock, pause menu, settings, music;
- the in-game orchestration of the overlays, tool doors, battles, missives and news.

It is now two classes on one node. The flow extends the shell, so the shell never names
the flow.

### What changed

| Before | After |
|---|---|
| `scripts/ui/game_root.gd`, `GameRoot` (1,493 lines) | `scripts/app/game_root.gd`, `GameRoot` (layer 4, about 370 lines): `_enter_tree` (makes and provides the session), `_ready`, the title, the four reign entries, `_process` (steps the clock with the shell's `time_may_run` / `on_day_ended`), the Space and Esc keys, the pause menu, the settings' effects, the music |
| (the same file) | `scripts/ui/game_shell.gd`, `GameShell` (layer 3, about 1,170 lines): the screens' switch (`_switch_to`), every overlay and its door, battles and prisoners, missives and reports, the bottom bar and news, the map view switches, audiences, the day's and month's news; the shared state (`state`, `current_screen`, `session`, `game_settings`) |
| shell code calling `_start_bgm`, `toggle_pause_menu`, `quit_button`, `_apply_dev_mode`, `restart_reign`, `begin_new_reign` | hooks the shell declares and the flow overrides (`toggle_pause_menu`, `quit_button`, `_apply_dev_mode`, `_build_pause_menu`, `_wire_title`); the music starts on the shell's `overlays_ready` |
| `__make_overlays`, `__time_may_run`, `__no_report_waiting`, `__on_day_ended`, `__on_day_stopped`, `__place_overlay`, `__settings` | public on the shell (the flow uses them): `make_overlays`, `time_may_run`, …, `game_settings` |
| `MissiveScreen` and `WarRoomScreen` cast their parent `as GameRoot` | `as GameShell` |
| `GameRoot.State`, `GameRoot.stepwise_overlays`, `GameRoot.OVERLAY_SCENES` in tests and tools | `GameShell.…` (79 references, by regex) |

`Session` and `PlayClock` stay in layer 3 (#513, "Step 5 correction"): every game screen
names them; the flow makes and provides the instance. The split was made by a script
(#513, Migration) that routes `game_root.gd`'s top-level items by name; the shared state
stays in the shell.

### Breaking changes for anyone with work in progress

- `game_root.gd`'s code is now in two files. A branch that edited it: re-apply the edit
  to whichever half holds the function (#513 lists which).
- A screen that reaches its root uses `as GameShell`. Shell code never calls the flow;
  it calls a hook or emits a signal.
- `GameRoot.State` / `stepwise_overlays` / `OVERLAY_SCENES` → `GameShell.…`.

## Step 16 — opinion and attribute reasons become messages

**Date:** 2026-12-09. Issue #528. Every opinion and attribute change carries its reason
(invariant 4). That reason was an English sentence built at about 25 call sites:
`ActionSystem`, `TickEngine`, `OpinionDrift`, `DevelopmentSystem`, `DefeatSystem`,
`SiegeSystem`, `FamilyLosses`, `PrisonerDisposition`. It was saved as written in
`opinion_log` / `attribute_log` and in the outcome rows that carry the same reason.

### What changed

| Before | After |
|---|---|
| `change_opinion(delta, reason: String, tick)`, `change_attribute(…)` | `reason: Variant`: a message, `opinion.reason.*` / `attribute.reason.*`, ids and numbers as params |
| `OpinionDrift.apply`: `"<label> (<stance>, <axis>)"` | `opinion.reason.drift` {label, stance, axis}; `stance` and `axis` are param names with words (`opinion.stance.*`, `ideology.axis.*`) |
| a lost or taken town's council line built from the town's and realm's labels | `town_lost` / `town_taken` with the town's and kingdom's codes |
| `SAVE_VERSION` 8 | 9: `GameState.from_dict` wraps a version 6–8 save's reasons as `Msg.legacy` (`Character.wrap_old_reasons`); a version 9 save reads as written, so it round-trips bit-exact |
| `CharacterPortrait.opinion_summary(c)` | `opinion_summary(c, data, state)`, worded through `Words.text` |

Left as given, and read through `Words.text` like the rest:
- an event's effect reason: authored text from `RANDOM_EVENTS.md`, a data row's words (`I18N.md` §1);
- `WorldLedger`'s reasons (step 18);
- a battle event choice's reason column.

A data row's label inside a reason (an action's or an event choice's, behind `OpinionDrift.apply`) travels as a `label` param.

`test_message_guard` adds a scan: no `change_opinion` / `change_attribute` call in the kernel
passes a sentence of its own. `tools/state_golden.gd`'s hashes change once, by design (a
reason is now a dictionary in the save). The inventory: 1114 (saved 462 → 443).

### Breaking changes for anyone with work in progress

- A call to `change_opinion` / `change_attribute` passes `Msg.make("opinion.reason.<what>", {…})`
  and adds its English to `locale/en.po`.
- A reader of a log entry's or a drift row's `reason` words it with `Words.text`; tests
  assert the key (or render it through `Words.text`), never `String(reason)`.
- Saves are version 9; version 6–8 saves load with their reasons shown as written.

## Step 17 — a manor's and a province's moves carry messages

**Date:** 2026-12-09. Issue #532. A manor or a province never moves without a reason
(invariant 4). That reason was English built at the move:
- in `ActionSystem` (bought, sold, seized, begun, hurried, pulled down, focus turned);
- in `MapManors` (a work finished);
- in `SiegeSystem` (taken in a siege, liberated).

It was saved in `manor_log` / `territory_log`, and printed raw by the fact card's
"Changed hands" line.

### What changed

| Before | After |
|---|---|
| `MapManors.set_owner` / `annex` / `build` / `start_work` / `rush_work` / `demolish` / `set_focus`, `MapOwnership.set_owner`: `reason: String` | `reason: Variant`; the kernel's own reasons are `manor.reason.*` (14 keys); "no reason" is `MapManors.no_reason` (a blank String or `Msg.ok()`) |
| the fact card's "Changed hands" value, a String built in `MapObjects` | `card.changed_hands_*`, the log's reason nested; the detail panel already words card fields (`_worded_fields`) |
| `SiegeSystem._give_back(reason: String)` | a message; the siege's event `reason` for the letters stays English (step 20) |
| `SAVE_VERSION` 9 | 10: `GameState.from_dict` wraps a version 6–9 save's land log reasons as `Msg.legacy` (`GameState.wrap_old_reasons`, which `Character` now uses too) |

`Words` reads a param named `<kind>_from` / `<kind>_to` as `<kind>`, so one message can name
two kingdoms or two focuses. `test_message_guard`'s reason scan covers the seven land
functions. The inventory: 1098 (saved 443 → 429).

### Breaking changes for anyone with work in progress

- A call to a land function passes `Msg.make("manor.reason.<what>", {…})`; a test that
  passes its own String still may.
- A reader of a land log's `reason` words it with `Words.text`.
- Saves are version 10.

## Step 18 — the world ledger's reasons become messages

**Date:** 2026-12-09. Issue #533. Every change through `WorldLedger.apply` / `set_enum` carries a
reason, logged in `world_log` and echoed in the line it returns: the ledger lines a
typed order prints (invariant 8), a month's report, the defeat and sack lines. The
kernel built about ten of those reasons in English. A typed order's delta reason came
from the model and was stored as a plain String.

### What changed

| Before | After |
|---|---|
| `WorldLedger.apply` / `set_enum` / `_write`: `reason: String`, a blank one refused by `strip_edges()` | `reason: Variant`; `Msg.is_blank` refuses `ok()` or a blank String |
| raid spoils and raided purses, unlawful foraging, military wages, a siege engine, a lost town's treasury and morale, prisoner postage, a recruitment payment, a sack: English built in the kernel | `world.reason.*` (10 keys), names by id, the raider host's label and a battle's place as given |
| a typed order's world delta reason, the model's String | `Msg.model(text)` (`model.text`, shown as written; blank is `ok()`, so a reasonless delta is still refused) |
| `SAVE_VERSION` 10 | 11: `GameState.from_dict` wraps a version 6–10 save's `world_log` reasons as `Msg.legacy` |

Left as given: an event's effect reason (authored data), a cost row's reason column
(data), a prisoner deal's reason (typed by the player), a military transition's reason
(step 19). `OrderPipeline.describe_effects` already nests a message reason in
`court.effects`, so the typed order's ledger needed no change. `test_message_guard`'s
reason scan covers `WorldLedger.apply` / `set_enum`. The inventory: 1089 (saved 429 → 420).

Two gameplay suites fail on `main` as they do here, unrelated to reasons:
- `test_raid`, "the battle is fought out";
- `test_invasion_end_to_end`, "the real encounters cost the garrison".

CI does not run gameplay by default; both are filed separately.

### Breaking changes for anyone with work in progress

- A kernel call to `WorldLedger.apply` passes `Msg.make("world.reason.<what>", {…})`; a
  model's words go through `Msg.model`.
- A reader of a ledger line's or `world_log`'s `reason` words it with `Words.text`.
- Saves are version 11.

## Step 19a — army groups, development and records carry messages

**Date:** 2026-12-10. Issue #540. Three saved logs still held English the kernel built:
`army_group_log` ("formed by the crown", "too few regiments left", …), the rest of
`development_log` (a foreign ruler's lean, the untended decay, a range law's drift), and
`records`, a man's permanent record ("Caught skimming …"). `ArmyGroups.form` also
refused in English. Step 19 is split like step 15: 19a moves these logs; 19b moves the
military transitions' reasons and the hazard labels, which are concatenated into them.

### What changed

| Before | After |
|---|---|
| `ArmyGroups.form` / `disband` / `leave` / `_log`: `reason: String` | `reason: Variant`; the kernel's own are `army.group.reason.*` (6 keys) |
| `ArmyGroups.form`'s two refusals, English | `order.refused.army_too_small`, `order.refused.army_names_used`; the army card words them through `Words.text` |
| `DevelopmentSystem.ai_lines` / `decay_line` / `law_drift` (a range law): English | `development.reason.ruler_favours` / `ruler_turns_from` / `untended`, `law.reason.development_range` |
| `records[who]`: a sentence | `record.caught_skimming` {flow, season, year, gold}; the ledger card already words its lines |
| — | `Words`: a `character` param (an id, shown as his name), a `season` param (`calendar.season.<code>`) |
| `SAVE_VERSION` 11 | 12: `GameState.from_dict` wraps a version 6–11 save's `army_group_log` and `development_log` reasons and `records` lines as `Msg.legacy` |

Left as given: a tier row's reason column (`DevelopmentSystem.month_lines`, data, like a
cost row's in step 18) and an army group's name in `army.group.reason.joined` (the
name the group was given and keeps in the save; the group itself may be gone). `test_message_guard`'s reason scan covers
`ArmyGroups`' calls and `DevelopmentSystem.move`. The unused `_signed` helper and a
leftover `label` in `decree_opinions` are gone. The inventory: 1078 (saved 420 → 414,
other 370 → 365).

### Breaking changes for anyone with work in progress

- A kernel call to `ArmyGroups.form` / `disband` / `leave` passes
  `Msg.make("army.group.reason.<what>")`.
- A reader of `army_group_log`, `development_log` or `records` words the entry with
  `Words.text`; so does a reader of `form_army_group`'s `error`.
- Saves are version 12.

## Step 19b — a regiment's personnel and command changes carry messages

**Date:** 2026-12-10. Issue #540. Every move of a regiment's people (`MilitaryRoster`) and
every change of its command (`Commanders`, `UnitRoster`) carries a reason. The reason
is kept in the event's receipt, the population line it costs (`world_log`), the
commander history and a prisoner batch. About twenty kernel sources wrote it in
English. After 19a the rest of step 19 is split into 19b
(these), 19c (hazard labels) and 19d (task and warrant history, recruitment pauses).

### What changed

| Before | After |
|---|---|
| `MilitaryRoster.mobilize` / `transition` / `transfer_units` / `activate` / `assign_commander`, `Commanders.assign` / `clear_unfit`, `UnitRoster.appoint` / `vacate`, `BattleSystem.apply_round`, `TownMilitia._release`: `reason: String`, a blank one refused by `strip_edges()` | `reason: Variant`; `Msg.is_blank` refuses a blank one; `PrisonerSystem._normalize` takes a String or a message |
| desertion, wound recovery, hazard wounds, foraging harassment, prisoners unguarded or accounted for, a surrender, a siege's hunger, a militia raised, broken or stood down, a paid assembly enlisted, completed and commanded, the opening command, a migration's and a split's appointment, a vacancy: English | `army.personnel.*` (18 keys); a hazard's label goes in as given (it is step 19c's) |
| `UnitRoster.vacancy_reason`: a String | a String or a message, copied deep |

No save change. Every reader takes a String too, so an older save's sentences stay
as written. A receipt is never rewritten: `request_digest` hashes the request, reason
included, and a message's canonical JSON is stable, so a message reason replays after a
save (`test_military_receipts`). `test_message_guard`'s reason scan covers these calls;
it found the migration's appointment reason in `MilitaryBootstrap`, which the survey had
missed.

A battle round's reason stays a sentence: the battle letter quotes it through its data
template, and letters move in step 20 (as step 17 left the siege event's reason).
`apply_round` takes a message all the same. 19a's `records` lines hold whole-number
params, and `to_dict` wrote them as they stand, so a loaded record held floats and the
save did not round-trip bit-exact. They now go through `encode_values` / `decode_values`
(`test_save_load`). The inventory: 1060 (saved 414 → 408, other 365 → 353).

### Breaking changes for anyone with work in progress

- A kernel call to a personnel or command function passes
  `Msg.make("army.personnel.<what>", {…})`.
- A reader of a receipt's, a commander history's or a prisoner batch's `reason` words
  it with `Words.text`.

## Step 19d — a unit task's, a warrant's and an assembly's transitions carry messages

**Date:** 2026-12-10. Issue #540. A unit task (`BattleTaskSystem`, saved in `unit_tasks`), an
area task (`ArmyTasks`, saved in `army_tasks`) and a battlefield warrant (`BattleOrders`,
saved in `battle_orders`) record every change of status with its reason. A paid
assembly (`RecruitmentSystem`) records why it is paused. Since step 15a a refusal among
those was a message; the other transitions and the assembly's own pause reasons were
English.

### What changed

| Before | After |
|---|---|
| `BattleTaskSystem`: awaiting delivery, received, superseded, cancelled, replaced, flank obstructed or cleared, pursuit bounds, completed, search failed | `army.task.*` |
| `ArmyTasks`: a task awaiting delivery, reaching the unit, set aside, the search phases, paused by battle | `army.task.*`; `_note`, `_revise` and `lapse` take a `Variant` reason |
| `BattleOrders`: the reward reserved and paid, surrender refused, the warrant executed | `army.warrant.*` |
| `RecruitmentSystem._progress_refusal`: seven English refusals, `""` for none | `order.refused.recruit_*`, `Msg.ok()` for none; `test_message_guard` lists it with the moved refusals |
| a pursuit bound handed along the march (`pursuit_walk`, `credit_pursuit`, `ArmySystem`'s march): a sentence tested with `String(…) != ""` | a message tested with `Msg.is_blank` |

37 keys in all. No save change: every field takes a String too, and an older save's
sentences stay as written. 19c (hazard labels) is moved to step 21: every reader of a
label builds a sentence for a screen or a letter, and those are steps 20 and 21. The
battle side actions' own reasons (`BattleSystem`, a delivered warrant's order) stay
sentences until step 21. They now carry a task's message as given, so `BattleSystem`
hands an action's reason on without `String()`. `test_message_guard`'s reason scan
covers the task transitions. The inventory: 1021 (saved 408 → 381, other 353 → 341).

### Breaking changes for anyone with work in progress

- A kernel transition of a unit task, an area task or a warrant passes
  `Msg.make("army.task.<what>")` / `Msg.make("army.warrant.<what>")`.
- A reader of those `reason`s, or of an assembly's `pause_reason`, words it with
  `Words.text` and tests it with `Msg.is_blank`.

## Step 21, the ledger part — the LEDGER's node names carry messages

**Date:** 2026-12-10. Issue #547. `LedgerResolvers.label_of` names every LEDGER node. The
kernel composed many of those names in English ("Peasants of …", "Market of …",
"Supply line from … to …", "Courier #…", "+3 more"), and a report node's name was its
letter's title. Step 20a makes letter titles messages, and the kernel cannot word a
message, so this part of step 21 goes first.

### What changed

| Before | After |
|---|---|
| `label_of` / `_label_of_raw` → `String`, `""` for none | → `Variant`: a `ledger.label.*` message for a name the kernel composes, a data table's label as it stands, a report's title as it stands, `""` for none |
| `Ledger` tests a label with `== ""` / `!= ""` | `Msg.is_blank` |
| `LedgerCards.thread_entry`'s title and `_line`, with `_count_prefix`: sentences that embed labels | `ledger.card.*` messages nesting the labels; a card's `lines` holds Strings and messages |
| `LedgerResolvers.instances` sorts ties by English name | by a data label's name, else by the node's id |
| the 3D view and the search read `label` as text | the ledger screen words each snapshot node's label (`_worded`); `LedgerSearch` and the crumb word theirs; the detail panel words a card's title |

The ledger's other card text (account sources, notes, rows, action labels) stays as it
stands until the rest of step 21; `Words.text` shows a String as it is. Labels are
derived, never saved. `test_message_guard` checks that `_label_of_raw` returns no
sentence of its own.

### Breaking changes for anyone with work in progress

- A reader of `LedgerResolvers.label_of`, a ledger node's `label` or a ledger card's
  `title` words it with `Words.text` and tests it with `Msg.is_blank`.

## Step 20a — a letter's title and its facts' labels carry messages

**Date:** 2026-12-10. Issue #546. A letter (`GameState.missives`) had an English title
("Receipt — …", "Marshal's report", "Decree reached 3 of 5 — …") and English labels on
its facts ("Couriers sent", "Day 3", "Bought from House A (units)"). The screens
printed them as they stood. Step 20 is split in three: 20a the frame, 20b the letters'
texts, 20c the battle report. 20a waited for #547, so that the LEDGER's report nodes
could carry a title that is a message.

### What changed

| Before | After |
|---|---|
| `MissiveLog.make(… title: String …)`, `words` / `exact` / `span(… label: String …)` | `Variant`: a `letter.title.*` / `letter.label.*` message, or a data table's label as it stands |
| titles and labels written in code: `MissiveWriter` (the receipt, the steward's and the marshal's months, the supply and conduct dispatches, the law letters, the battle report's labels, the sighting letters, the raid rumour, host news), `AuditWriter`, `ActionSystem`'s audit, `CourierSystem`'s king report, `SpySystem` | 73 keys; a supply or conduct event's label is `letter.label.supply_<type>` / `conduct_<type>`, a supply event's data row label where it has one |
| the month in a title: `Calendar.month_label` | `{Season} {month}` params (`calendar.season.*`, the month's ordinal) |
| the letters screen, the report popup, the war room's intel ink, the steward's news line: `String(title)` / `String(label)` | `Words.text` |
| `WarRoom.intel_hints`' `title`: `String(m["title"])` | the title as it stands |

Left as they stand: a battle template's title (`battle_words`, step 20c) and a data
table's label (an intel fact's, a supply event row's, an event's title). No save change:
every reader takes a String too, so an older save's letters show as written, and
`missives` are already saved through `encode_values`. `test_message_guard` checks that
no title or label argument in the kernel is a sentence or a `"%"`-format. The inventory:
975 (missive 84 → 59).

### Breaking changes for anyone with work in progress

- A kernel letter builder passes `Msg.make("letter.title.<what>", {…})` /
  `letter.label.*`.
- A reader of a letter's `title` or a fact's `label` words it with `Words.text`.

## Step 20b — the letters' texts carry messages, but the battle report's

**Date:** 2026-12-10. Issue #546. After 20a a letter's frame was keyed, but its facts' texts
were still English built in the kernel: a receipt's orders ("Stance: Hold, from the next
day"), the steward's change ("+12 gold"), the supply news ("The road from … to … is
cut by …"), the marshal's rows, a decree's places not reached, a spy's "House …".

### What changed

| Before | After |
|---|---|
| `MissiveWriter.order_said` → `String` | → a `letter.order.*` message; a courier's `said` already takes one |
| `_SUPPLY_WORDS` (nine `%`-formats), `_fed_from` | `letter.supply.*`, the town and the regiment by code |
| the marshal's row: one `%`-format with labels | `letter.marshal.row`, nesting `letter.marshal.where` / `loss` / `loss_robbed` |
| the steward's change, a decree's places not reached, a spy's holder | `letter.gold_change` (`{gold_signed}`), `letter.places` (`{items}`), `letter.house` |

28 keys. Left as they stand: a battle template's words (`battle_words`: the sighting
letters, the raid rumour, host news and the battle report, step 20c), a supply row's
template (`SupplyLines.event_words`), and the data and helper words the texts quote
(terrain, weather, `Intel`'s stance and wealth, compass words). No save change: every
reader takes a String too. `test_message_guard`'s letter scan now checks a fact's text
as well. The inventory: 953 (missive 59 → 37).

### Breaking changes for anyone with work in progress

- `MissiveWriter.order_said` returns a message.
- A reader of a letter fact's `text` words it with `Words.text`.

## Step 20c — the battle letters' words are lines of the English table

**Date:** 2026-12-10. Issue #546. `MissiveWriter.battle_words` read the battle letters' words
from `data/council/templates.csv` (`battle_*`, `siege_*`, `raid_*`, `defeat_*`,
`scout_*`, `contact_*`, `host_news_*`), filled them with the realm names and the
kernel's figures, and saved English in the letter. Each key had one row, so its `pick`
chose nothing.

### What changed

| Before | After |
|---|---|
| 47 `templates.csv` rows the letters read | `letter.battle.<key>` lines of `locale/en.po`, their text unchanged |
| `battle_words(repo, key, vars, pick)` → English, in every letter builder | `MissiveWriter.letter_words(key, vars)` → `Msg.make("letter.battle.<key>", vars)` (21 calls); the dead `pick` arguments are gone |
| the realm slots filled from `realm_vars()` in the kernel | `Words.text` fills a `{*_realm}` slot the message does not carry, from the map pack (invariant 5) |
| a battle round's reason, a sentence (19b) | `army.personnel.battle_round`, nested in the letter's loss line |
| `king_report_payload` took `String(title)` | the title as it stands |

Left in `templates.csv` under `battle_words`: the news lines and the sighting labels
(`raid_news_*`, `army_*`, `sighting_*`), whose readers are typed-String presentation
code (`RaidSystem.headlines`, `ArmySystem.arrival_headline`, `Sighting.label_of` /
`line_of`): step 21. The tests that guard invariant 5 for these words read the English
table's lines now. No save change: every reader takes a String too.

### Breaking changes for anyone with work in progress

- A battle, siege, raid, defeat, scouting or host-news letter asks for its words with
  `MissiveWriter.letter_words`; their text lives in `locale/en.po`.
- A reader of a battle round's `reason` words it with `Words.text`.

## Step 21a — the map's cards carry messages

**Date:** 2026-12-10. Issue #556. `MapObjects` builds the cards the map shows: a town's,
a province's, a manor's, a regiment's and a kingdom's. Their values, tooltips and
orders were English the kernel composed ("12 days at today's draw", "Tax — 40 gold a
month, 6 of it the town's tariff", "BUILD MILL — 125 civil, 30d", "Capital: …"). Step
21 is split in five (#556): the map's cards, the war room, battles and news, the rest of
the LEDGER, hazard labels.

### What changed

| Before | After |
|---|---|
| card values, the manor's and the regiment's tooltips, the manor's orders, `landmark_lines`, `kingdom_lines`, `holdings_text`, a card's subtitle and its question: English | `card.*` messages (113 keys; `card.tip.*`, `card.order.*`, `card.kingdom.*`), names by code; four plurals (`msgid_plural`) |
| a manor tooltip read another field's text (`_field_text`) and sliced the estate's size out of it | `_field_value` nests the field's value; the estate's size is its own message (`estate_size`) |
| `landmark_lines` → `PackedStringArray` | → `Array` of Strings and messages (the panel already words them) |
| the detail panel and the country panel printed a card's strings | they word the whole card once (`Words.worded`, new in `Words`); `show_entry` words its question |

A card field's name ("In store", "Held by") stays as it is: it is the
`fact_card_sections.csv` key that places the field under its section. `Intel`'s rows
(the fogged card's facts and their sources) are 21d's, and a hazard's label (nested as
given) is 21e's. `test_message_guard` checks that `MapObjects` builds no `%`- or
`{…}`-string holding words.

### Breaking changes for anyone with work in progress

- A `MapObjects` card holds messages: a screen words it with `Words.worded` (or a field
  with `Words.text`) before it prints it; a test compares the worded card.
- `MapObjects.landmark_lines` returns an `Array`; `holdings_text` returns a message.

## Step 21b — the war room's builders carry messages

**Date:** 2026-12-10. Issue #556. The WAR ROOM's builders wrote the English the room
shows: a courier's title and cargo ("Courier to …", "Orders to carry 10 days"), the
folio's rows ("Under arms", "4,200 · 3,900 fit"), the ground slip ("Open field — no road
within 2 km", "Pace ×0.80 · about 18 km a day · 3 days away"), a supposed piece's slip,
a piece's slip ("Readiness 81% · Morale 75") and a piece's tag ("4,200 · stores 3 mo").

### What changed

| Before | After |
|---|---|
| `CourierCard.title`, the cargo, the card's values and subtitle: English | messages (`courier.title.*`, `courier.order.*`, `courier.card.*`, `courier.ground.*`, `courier.kind.*`); `title` returns a message |
| `WarFolio`'s row labels and texts: English, but for the rows from word tables | `war.folio.label.*` (a row's label), `war.folio.*` (its text) |
| `WarGround.lines` / `plan_lines`, `hazard_words`, `side_label` ("Unknown"): English | `war.ground.*`, `war.ground.effect.*`, `war.plan.*`; `hazard_words` returns a message, `side_label` a data label or a message |
| `WarPieceSlip.lines`, `supplies_text`: English | `war.slip.*`; `supplies_text` returns a message |
| `WarRoom.tag_text`: English | the bare figure, or `war.tag.stores` |
| the war pieces' tags and the plan form's side list printed the builder's String | they word it (`Words.text`) |
| `Words`: a list param joined by `words.sep` or `words.comma` | also `words.semi` for a list named `clauses` |

The hover slip, the folio panel, the plan desk and the detail panel already worded
every line, row and card. A courier card's field names stay its keys, as a map card's
do (21a). Words other files build are nested as they come and move in their own steps:
`SupplyLines`' line words, `ArmySystem.terrain_label` / `ground_word`,
`BattleSystem.stance_words`, `Weather.describe_kind`, `Intel.place_label`, a hazard's
label. `test_message_guard` checks that the five builders hold no string of two words
outside a comment.

### Breaking changes for anyone with work in progress

- `CourierCard.title`, `WarGround.hazard_words`, `WarPieceSlip.supplies_text` return a
  message; `WarGround.side_label`, `WarRoom.tag_text` and `CourierCard.weather_short` a
  String or a message. A reader words them with `Words.text`.
- A `WarFolio` row's label is a message: a test that keys rows by label words it first.
- A key with a param named `n` is read in its plural form (`Words.text`); a count in a
  key without a plural takes another name.

## Step 21c — a battle's words and its own reasons carry messages

**Date:** 2026-12-10. Issue #556 (21c re-split there: battles here, news and sightings
in 21c2). The battle kernel wrote English into the state it saves: a side action's
reason ("Attack falls back to hold: insufficient personnel or carried supplies"), a
strength factor's ("Height against the opposing line", "storming the walls of …"), a
withdrawal's, a battle's end ("Battle ended: rout_attacker"), a battle event's choice
refusals and the journal's merges and parleys. `BattlePresentation` added its own labels
to the battle view.

### What changed

| Before | After |
|---|---|
| a battle's reasons in `state.battles`, `state.battle_orders`, `state.battle_events` and a regiment's `withdrawal_reason`: English | `battle.reason.*`; a warrant's `army.warrant.*` (its end names the end's code, `army.warrant.end.*`); saved through the fields' existing `encode_values` / `whole` |
| a battle event's choice refusals: English | `battle.choice.*` |
| `BattlePresentation`'s labels, `effect_text`: English | `battle.*`; `effect_text` returns a message |
| `BattleSystem.stance_words`: a String | a data label, or `battle.stance_next` |
| a battle event's receipt in a letter: its reason String()ed, the metrics appended | the reason nested, each metric nested in turn (`letter.battle_event.metric`) |
| `BattleStrength` checked a factor's reason with `String()` | `Msg.is_blank` |
| the battle panel, the report panel, the prisoner panel, the encounter panel, `GameShell`'s decision and the folio's task block formatted the battle view's fields with `%s` | each words the view once on entry (`Words.worded`) |

An older save's English reasons still read: every reader takes a String too. The
battles' integrity errors (a battle round's or a participant's) are step 22's.
`test_message_guard` checks that no `battle_*.gd` file sets a reason to a sentence of its
own, and that `BattlePresentation` holds no two-word string.

### Breaking changes for anyone with work in progress

- A battle's saved reasons are messages: a reader words them (`Words.text`) or checks
  them with `Msg.is_blank`, never `String()`.
- `BattlePresentation.effect_text` and `BattleSystem.stance_words` return a message or
  a String; `BattleOrders.end_battle` takes a message.
- A screen that shows the battle view words it first.

## Step 21c2 — the news bar and the sightings carry messages

**Date:** 2026-12-10. Issue #556. The news bar's raid and arrival lines and a
sighting's name, line and card read their words from 13 rows of `templates.csv` through
`MissiveWriter.battle_words`, which filled them in the kernel; an arrival without a
template was English in `ArmySystem`.

### What changed

| Before | After |
|---|---|
| `RaidSystem.headlines(repo, events, pick)` → `Array[String]` | `headlines(events)` → messages (`news.raid.*`); `DayNews` words them |
| `ArmySystem.arrival_headline` → a String | a message (`news.army.*`), or `""`; `DayNews` words it |
| `Sighting.label_of` / `line_of` / `card_line`, `ghost_card`'s subtitle, men and tooltip: Strings | messages (`sighting.*`); a unit ghost's name stays its roster label |
| `MapObjects.label_of` → a String | a data label or a message; the picker's hover and the king's line word it (the selection's title already was) |
| `templates.csv`: `raid_news_*`, `army_halt_short`, `army_road_blocked`, `sighting_*` | lines of `locale/en.po`; `MissiveWriter.battle_words` is gone |

`test_message_guard` checks that `templates.csv` holds no news or sighting row and that
no kernel file calls `battle_words`. `MissiveWriter`'s comments name the `letter.battle.*`
lines its letters use since step 20c.

### Breaking changes for anyone with work in progress

- `RaidSystem.headlines` takes only the events and returns messages.
- `ArmySystem.arrival_headline`, `Sighting.label_of`, `card_line` and `MapObjects.label_of`
  may return a message: a reader words it with `Words.text`, and tests it with
  `Msg.is_blank`.
- `MissiveWriter.battle_words` is removed: a line is `Msg.make` with a `locale/en.po` key.

## Step 21d — the rest of the LEDGER and a typed order's ledger carry messages

**Date:** 2026-12-10. Issue #556 (21d re-split there: the LEDGER and the orders here,
`Intel`'s words in 21d2). A LEDGER card's lines ("Not yet built (…)", "Folds 37 manors",
"governs the trade tolls (6) — runs it at 85% …", "Accounts differ:"), an account's
words ("1,240 · own records, 3 days ago") and where an account comes from (a governor's
word, "the regiment's own count", "the audit of …") were English the kernel composed.
So were a typed order's ledger lines (`OrderPipeline.describe_effects`) when no reason
in them was a message, and the words 21b nested as given: a supply line's refill and a
regiment's ground in a town's works.

### What changed

| Before | After |
|---|---|
| `LedgerCards`' lines, `factors_text`, `_account` | `ledger.card.*`; `factors_text` returns a message, `_head` and `_folds_line` a message or `""` |
| an account's source: English, merged by concatenation (`"a; b"`) | `ledger.source.*`; a merge nests (`ledger.source.both`), and every account's text and source pass on as given |
| a man's records on his card: `String(rec)` (a message since 19a, printed raw) | the record, nested |
| `OrderPipeline.describe_effects`: a String unless a reason was a message | always a message (`court.effects`, `court.effect`, `court.effect_law*`, `court.effect_what.*`); the clerk's note is `court.clerk_struck` |
| `SupplyLines.refill_words` / `fed_from_words`, `ArmySystem.terrain_label`: Strings | a message or a String (`supply.refill.*`, `army.ground.*`); their readers test them with `Msg.is_blank` |

A data table's words stay data, as step 20b decided: the weather's road words and the
supply hint rows, with their fallbacks. `test_message_guard` adds `OrderPipeline` to the
builders that hold no two-word string and `LedgerCards` to the card builders that format
no sentence.

### Breaking changes for anyone with work in progress

- An account's `text` and `source` may be messages: word them, never `String()` them.
- `OrderPipeline.describe_effects`, `LedgerCards.factors_text`, `SupplyLines.refill_words`,
  `fed_from_words` and `ArmySystem.terrain_label` return a message (or a String).

## Step 21d2 — Intel's words carry messages

**Date:** 2026-12-10. Issue #556. `Intel` is the one gate for what the crown knows; its
words reached most of the kernel as Strings: a headcount's magnitude ("many thousands"),
a fact's source ("own records", "common knowledge"), a report's estimate ("≈ 500–700",
"none", "1,240 (he reported 1,100)"), "unclear", and the own realm's stance ("Our realm").

### What changed

| Before | After |
|---|---|
| `Intel.magnitude` → a String | a message (`intel.magnitude.*`) |
| `Intel.fact`'s `source`: English for the crown's own records and common knowledge | messages (`intel.source.*`); a report's source stays its letter's kind |
| `Intel.text_of`: English for "none", an estimate, a span, an audit's "he reported" | messages (`intel.none`, `intel.about`, `intel.span`, `intel.reported`) |
| `Intel.UNCLEAR` = "unclear" | `Intel.unclear()`, a message; `Intel.is_unclear` also counts an older save's String |
| `Intel.stance_of` returned "Our realm" for the own realm, and the screens showed a stance code as it stood | the own realm's code is `Intel.OUR_REALM` (`ours`); `Intel.stance_word(code)` gives every code its word from one literal table, `STANCE_WORDS` |
| `MapObjects._intel_rows` told the crown's own records by comparing the source's English | by the fact's column (`truth`) |

Logic keeps matching stance codes (`Forage`, `SupplyLines`' hostile stances).
`test_words` checks that every stance in the data has its word. `Intel.place_label`'s
"the open sea" waits for the step that moves the UI layer's own English, since its
readers include `CourierSystem`'s news headlines.

### Breaking changes for anyone with work in progress

- `Intel.magnitude`, `Intel.fact`'s `text` and `source` and `Intel.text_of` may be
  messages: word them, never `String()` them.
- `Intel.UNCLEAR` is gone: use `Intel.unclear()`, and `Intel.is_unclear` to test.
- A screen shows a stance through `Intel.stance_word`; the own realm's code is `ours`.

## Step 21e — a hazard's label carries a message

**Date:** 2026-12-10. Issue #556. The kernel wrote the label of the hazards it makes
("foraging in <province>", "raid on <manor>"), saved it in `state.hazards`, and the
readers concatenated it into news ("The raid on Walbover is over.", "The 10th Archers
loses 40 to the plague."), a supply line's hazards and a marshal's robbers.

### What changed

| Before | After |
|---|---|
| `ArmyConduct.lay_hazard`, `RaidSystem`: an English label | `hazard.label.foraging` (`province`), `hazard.label.raid` (`manor`), saved through `state.hazards`' `encode_values` |
| `Hazards.add(…, label: String, …)` | `label: Variant`: a map pack's data label or a kernel-made message |
| `Hazards.settle_month` / `settle_regiments` → `Array[String]` | messages (`hazard.news.*`); `DayNews` words them |
| `SupplySystem`'s line hazards, `SupplyLines`' robbers, `WarGround`, `WarIntelInk`: `String(label)` | the label nested (the ink, a view, words it); an unknown hazard is `hazard.trouble_on_the_road` |

A save holding an English label shows it as it stands: every reader takes a String
too. `test_message_guard` checks that no `Hazards.add` in the kernel passes a label of
its own words.

### Breaking changes for anyone with work in progress

- A hazard's `label` may be a message: nest it or word it, never `String()` it.
- `Hazards.settle_month` and `settle_regiments` return messages.

## Step 22a — the integrity reasons' path carries messages

**Date:** 2026-12-10. Issue #564. A reign that cannot start or load, and a day that
stops, reach the player through `Kernel.last_error_detail` and the `day_stopped` event.
Both were Strings (`Kernel` `String()`ed the day's error), and `CampaignMessages` and
`GameShell.on_day_stopped` wrapped them in English of their own.

### What changed

| Before | After |
|---|---|
| `Kernel.last_error_detail: String`; `day_stopped` sent `String(result["error"])` | a message or a String, passed on as given |
| `CampaignMessages.text(result, detail)`: English | `text(data, state, result, detail)`: `campaign.*`, the detail worded inside; `CampaignMessages.day_stopped` words the news line |
| `GameShell.on_day_stopped(error: String)` built its English line | it publishes `CampaignMessages.day_stopped` |

The reasons themselves are 22b's (#564). `test_words` checks that a message detail is
worded inside the sentence and that a String one is shown as it stands.

### Breaking changes for anyone with work in progress

- `CampaignMessages.text` takes `data` and `state` first.
- `Kernel.last_error_detail` and `day_stopped`'s payload may be messages: word them.

## Step 22b — the load path's integrity reasons are developer diagnostics

**Date:** 2026-12-10. Issue #564. A reign that cannot begin or load showed the kernel's
English diagnostic as it stood ("saved tactical substep order does not match this build",
"Initialized unit has no personnel roster: …"). Tommy ruled that these are developer
diagnostics, not player sentences: the player reads one translated sentence per Result,
then a stable code with its raw params for a bug report, never translated.

### What changed

| Before | After |
|---|---|
| `DayResolution.incompatibility_reason` and its helpers, `MilitaryBootstrap`'s integrity and receipt checks, `CampaignFactory.last_error`: English Strings | `Msg.diag("<file>.<what>", params)` (`Msg.DIAG`, key `diag.<code>`), or `""` for none; the functions return `Variant` |
| their readers compared with `!= ""` | `Msg.is_blank` (`.is_empty()` readers already took both) |
| a reason wrapped with an id by concatenation | `military_bootstrap.receipt_invalid` with the reason and the id as params |
| `CampaignMessages` showed a CAMPAIGN_INVALID detail bare | `campaign.invalid` ("This reign cannot begin: …") before it |
| `Words` | `Words.diagnostic`: a `diag.` key shows as its code and its params' values |

The codes were derived from each sentence's words by a script and reviewed by hand.
A saved military receipt's own reason stays text: the receipt validators read it as
text. `test_words` checks that no language's table holds a `diag.` key;
`test_message_guard` checks that the moved files return no English reason.

### Breaking changes for anyone with work in progress

- `DayResolution.incompatibility_reason`, `MilitaryBootstrap.integrity_error` and their
  helpers return a diagnostic or `""`: test them with `Msg.is_blank`, never `!= ""`.
- A new integrity reason in these files is `Msg.diag("<file>.<what>", params)`.

## Step 22b2 — the battles' and the organization's integrity errors are diagnostics

**Date:** 2026-12-10. Issue #564. The rest of step 22's producers, as 22b: the battles'
integrity errors (`BattleSystem`, `BattleGroups`, `BattleGroupGeometry`'s `_error`,
`BattleStrength`), the organization's (`MilitaryReorganization`, `ArmySplit`,
`MilitaryRoster.cohort_error` / `record_error`), and the battle journal's migration notes
(`group_size_reason`, `geometry_reason`, `geometry_deferred_reason`, a unit's
`organization_reason`) are `Msg.diag` codes; the functions that returned them return
`Variant`, and their readers test them with `Msg.is_blank` and nest them, never
`String()` them.

`BattleGroups.standing_off` is not a diagnostic: it is the reason a unit holds, which the
player reads as its side action's reason. It is a battle reason (`battle.reason.forming`,
`battle.reason.standing_off`), and its eight readers test it with `Msg.is_blank`.

### Breaking changes for anyone with work in progress

- `BattleGroups.standing_off`, `onto_ground`, `MilitaryRoster.cohort_error` /
  `record_error`, `ArmySplit._configuration_error` and `MilitaryReorganization`'s steps
  return a message or `""`: test them with `Msg.is_blank`.
- `MilitaryReorganization.REASON` is `MilitaryReorganization.partition_reason()`.

## Step 22c1 — a clicked order's outcome carries messages

**Date:** 2026-12-10. Issue #564. A clicked order's outcome lists its effects, each with
the reason it is saved with in `recent_outcomes` ("fresh levies drilled", "bought Walbover
from House Vane", "A courier rides for the 10th Archers with orders to march; about 3
days"). `ActionSystem` wrote those reasons, and the "with orders to …" a courier carries,
in English; so did `KingSystem` for its refusals and the king's journey.

### What changed

| Before | After |
|---|---|
| `ActionSystem`'s effect reasons and courier phrases | `outcome.*` (`outcome.carry.*` for what a courier carries; the counts are plurals); names by id (`manor`, `regiment`, `town`, `building`, `kingdom`, `character`) |
| `_apply`, `_send_courier`, `_send_supply`, `_courier_fee` took a String reason | a message (`Variant`) |
| `KingSystem`'s refusals and `king_state`'s journey reason: English | `order.refused.king_*` (the validators' own keys where they exist), `outcome.king.*` |
| `EventEffects.apply`'s reason label: a String compared with `""` | a String or a message, tested with `Msg.is_blank` |

The court screens and `OrderPipeline.describe_effects` word every effect reason already,
and `GameState.from_dict` wraps an older save's String reason. A building is now named
by its label where `MANOR_RUSH` printed its code. `test_message_guard` adds
`ActionSystem` and `KingSystem` to the files that hold no two-word string.

### Breaking changes for anyone with work in progress

- An order's effect reason is a message: word it, never `String()` it.
- `KingSystem.set_route` takes its reason as a message (or a String).

## Step 22c2 — a courier's news carries messages

**Date:** 2026-12-10. Issue #564. The news bar's courier and decree lines ("A courier
rides for the 10th Archers.", "The decree on Tax rate is sent: 4 couriers.") were English
`CourierSystem.headline` and `news` built, and so were a courier's `said` when newer orders
stood and the reasons a lost courier lapsed its warrants with.

### What changed

| Before | After |
|---|---|
| `CourierSystem.headline` / `news` → Strings | messages (`news.courier.*`, `news.decree.*`; a law named by its label as it stands); `DayNews` and `PlayClock` word them |
| `STALE_SAID`, a departure without a commander | `CourierSystem.stale_said()`, `courier.said.no_commander` |
| the reasons `_invalidate_battle_orders` passes on | `army.warrant.*`; `BattleTaskSystem.invalidate_task` takes a message |

`test_message_guard` adds `CourierSystem` to the files that hold no two-word string.

### Breaking changes for anyone with work in progress

- `CourierSystem.headline` and `news` return messages: word them.
- `CourierSystem.STALE_SAID` is `CourierSystem.stale_said()`.

## Step 22c3 — the prisoners', the assemblies' and the war plans' words

**Date:** 2026-12-10. Issue #564 (22c3 re-split there: the sieges are 22c4).

| Before | After |
|---|---|
| `PrisonerSystem`'s integrity checks: English | diagnostics (`Msg.diag`) |
| `PrisonerCommunications`' answers and a courier's fate, a batch's place "the field": English | `prisoner.*`; `prepare` returns a message or `""` (read with `Msg.is_blank`); `FamilyLosses` passes the place on as given |
| `RecruitmentSystem`'s saved-assembly checks | diagnostics; an assembly's pause and completion reasons are `army.assembly.*` |
| `WarPlans.refusal` / `stroke_refusal` / `_shape_refusal`: Strings | messages (`war.plan.refused.*`) or `""`; the plan desk words the tooltip and the news line |

A promise not to fight nests its reason. The relationship log's reasons stay Strings
(that log is not in this step). `test_message_guard` adds `PrisonerCommunications` and
`WarPlans` to the files holding no two-word string, and `PrisonerSystem` and
`RecruitmentSystem` to the diagnostics guard.

### Breaking changes for anyone with work in progress

- `WarPlans.refusal` and `stroke_refusal`, `PrisonerCommunications.prepare` return a
  message or `""`: test with `Msg.is_blank`, word for the player.

## Step 22c4 — the sieges' words and the saved military receipts' reasons

**Date:** 2026-12-10. Issue #564.

| Before | After |
|---|---|
| `SiegeSystem.side_label` / `host_label`: Strings ("…'s royal army", "…'s main host") | messages (`siege.royal_army`, `siege.host`); an occupation's `by` keeps the message as given |
| how a town was taken or liberated: English reasons | `siege.reason.taken`, `siege.reason.liberated` |
| `SiegeTactics.refusal`: a String | a message (`siege.refused.*`) or `""`; a siege's history lines are `siege.history.*` |
| `SiegeTactics`' and `SiegeBlockade`'s errors, `SiegeRecord`'s migration notes | diagnostics (`Msg.diag`) |
| `MilitaryBootstrap`'s opening service and import notes, `ArmySplit`'s estimated origin | `army.personnel.opening_service`; the import's notes are diagnostics, its estimates kept as given (`origin_estimates`); the joined `organization_reason` copy is gone |

A receipt's reason may be text (an older save's) or a non-blank message
(`MilitaryBootstrap._receipt_reason`). An enemy host's `why` for a change of mode stays
an internal code the player never reads. `test_message_guard` adds `SiegeTactics`,
`SiegeBlockade` and `SiegeRecord` to the files holding no two-word string, and checks
that no `siege_*.gd` file sets a reason or a `by` to a sentence of its own.

### Breaking changes for anyone with work in progress

- `SiegeSystem.side_label` and `host_label`, `SiegeTactics.refusal` return messages:
  word them with `Words.text`; test a refusal with `Msg.is_blank`.
- `military_migration.organization_reason` is no longer written: read `origin_estimates`.

## Step 22d1 — a card's field names are codes

**Date:** 2026-12-10. Issue #564 (22d's split into 22d1–22d5 recorded there).

| Before | After |
|---|---|
| a card's field name: English (`["Held by", …]`), which `fact_card_sections.csv` matched by its label | a code (`["held_by", …]`); the table's `fields` column lists codes, a regiment's rows its stats' keys; the detail panel words a name as `card.field.<code>` (`MapDetailPanel._field_name`) |
| a stat's own name (`"Headcount"`, `"Under arms"`, `"Quartered in"`): English | a message (`card.field.*`); a sighting's headcount has one too |
| `Intel.place_label` off the manors: "the open sea" | `intel.open_sea`; `Intel.place_label` and `BattleSystem.place_label` (and `MissiveWriter.battle_place`) return a name or a message, and their readers pass it on as given |

A field's name may still be a message (`WarFolio`'s conduct rows on a regiment's card);
the sections match codes only. A row's node is `Field_<code>`. The sections table's
`label` column stays a data label (`I18N.md`, open question 9).

### Breaking changes for anyone with work in progress

- A card's field names are codes: match `"held_by"`, not `"Held by"`; a new field needs
  its `card.field.<code>` line and, to stand under a heading, its code in
  `fact_card_sections.csv`.
- `Intel.place_label` and `BattleSystem.place_label` return a Variant: hand it on, or word
  it with `Words.text`; never `String()` it.

## Step 22d2 — the map's menus and panels word their own lines

**Date:** 2026-12-10. Issue #564.

| Before | After |
|---|---|
| the map's order menus, the march confirmation and the detail panel wrote their own English (`"The march is given up."`, `"Form army — %d regiments"`, a building's yield) | lines of `locale/en.po` (`ui.map.*`), said with `Words.say(data, state, key, params)`; a count is `n` and reads the plural form |
| `Words`: `text` only | `Words.say`: a screen's own line, `Words.text(Msg.make(key, params))` in one call |
| a building's yield: Strings joined with ", " | each part a message, joined as a list (`items`) |
| the menus' English fallbacks for rows of `army_route_orders.csv` and `army_supply_orders.csv` | `""`: the tables always hold those rows |

`test_message_guard` checks that no script in `scripts/ui/map/` holds a string of two
words or more outside a comment or a developer call; each later part of 22d adds its
folders. The army group's rows are named `Field_men` and `Field_slowest`.

### Breaking changes for anyone with work in progress

- A new line in `scripts/ui/map/` is a `ui.map.*` key said with `Words.say`; a literal
  sentence there fails `test_message_guard`.

## Step 22d3 — the war room's screens and views word their own lines

**Date:** 2026-12-10. Issue #564.

| Before | After |
|---|---|
| the deploy scroll, the folio panel, the plan desk and form, the screen: English lines | `ui.war.*` keys said with `Words.say`; a count is `n` |
| `WarMarginKey.LEGEND`: `{key, label}` with an English label | `{key}`; the mark's name is `ui.war.legend.<key>` |
| `WarPennants.SLIPS`: English formats by status | the statuses; a slip is `ui.war.pennant.<status>` with `date` and `why` |
| `WarPlanDesk.COLOURS`: colour code to English | the codes; a colour's name is `ui.war.plan.colour.<code>` |
| `WarPlanInput`'s refusals and the board's tooltip: English | `ui.war.input.*`, `ui.war.view.*` |

`test_message_guard`'s worded-screens guard adds `scripts/ui/war_room/` and
`scripts/war_room/`.

### Breaking changes for anyone with work in progress

- `WarMarginKey.LEGEND` rows have no `label`: word a mark with
  `Words.say(repo, null, "ui.war.legend." + key)`; a new mark needs its line.

## Step 22d4 — the other panels word their own lines

**Date:** 2026-12-10. Issue #564.

| Before | After |
|---|---|
| the battle report, battle, encounter, prisoner, recruitment, manor master, military, court, missive, dashboard, info and dossier screens: English lines | `ui.report.*`, `ui.battle.*`, `ui.prisoner.*`, `ui.recruit.*`, `ui.manors.*`, `ui.military.*`, `ui.court.*`, `ui.missive.*`, `ui.dashboard.*`, `ui.info.*`, `ui.dossier.*`, said with `Words.say`; a count is `n` |
| `MissiveScreen.HEADERS`: column code to English | the column codes; a column's name is `ui.missive.column.<code>` |
| the manor master's rows matched the crown by its English name | a row carries `crowns` |
| a signed percentage from per-mille, `%+.1f` | a `_tenths` param, with a real minus sign |

The court's speaker "Herald" stays a code the conversation screen matches; 22d5 takes
it. `test_message_guard`'s worded-screens guard adds these files by name
(`WORDED_UI_FILES`), since `scripts/ui/` is not done whole until 22d5.

### Breaking changes for anyone with work in progress

- `MissiveScreen.HEADERS` is an array of codes: word a column with
  `Words.say(data, state, "ui.missive.column." + code)`.

## Step 22d5 — the rest of the UI layer words its own lines

**Date:** 2026-12-10. Issue #564 (22d5's plan recorded there).

| Before | After |
|---|---|
| the shell, the title and pause menus, the conversation, the top bar, the ticker, the seal, the settings' labels, `DayNews`, `CourtWords`, the king's map card: English lines | `ui.*` keys said with `Words.say`; a count is `n`, a signed figure `_signed` |
| the speakers `"Herald"` and `"The Council"`: names that code matched | the codes `herald` and `council`; `ConversationScene.speaker_name` words them (`ui.speaker.<code>`) where a name is shown |
| `SpeechBubble.text`'s English default | `""`; the seal sets `ui.seal.bubble` |
| the main menu's number words | `ui.menu.number.<n>` |

`test_message_guard`'s worded-screens guard covers `scripts/ui/` (with its subfolders),
`scripts/app/`, `scripts/war_room/`, `scripts/common/words/` and
`scripts/common/settings/`, and the king's card and picker in `scripts/map3d/`. A string
with no lower-case letter is a code; `NOT_WORDED` names the two files that hold no
player text, each with its reason. The map views' validation and build notices stay
developer text. The scenes' own texts are step 23's.

### Breaking changes for anyone with work in progress

- A speaker that is not a character is `"herald"` or `"council"`; show a speaker with
  `ConversationScene.speaker_name`.
- Every new line in the UI layer, the flow, `Words` or the settings is a `ui.*` key said
  with `Words.say`.

## Step 23a — a language choice in the settings

**Date:** 2026-12-10. Issue #581.

| Before | After |
|---|---|
| the game spoke the fallback, `en`, with no way to choose | the settings' Language row (`GameSettings.language`, `languages`, `set_language`, `cycle_language`) offers each loaded table's locale; `TranslationServer.set_locale` applies it at launch and on a press; `settings.cfg` remembers it |
| a menu row's node was named by its words (`"Start Game"` → `StartGame`) | by an explicit name (`GameSettings.menu_button(text, handler, node_name)`, `MainMenu._menu_button`), so a translated row keeps its name |
| the Music and Graphics rows' words: English | `ui.settings.*` |

`test_words` checks that every translation file listed in `project.godot` holds the same
lines as `en.po`. A table names its own language in `ui.settings.language_name`.

### Breaking changes for anyone with work in progress

- `MainMenu._menu_button` takes the row's node name.

## Step 23b — the model writes in the player's language

**Date:** 2026-12-10. Issue #581.

| Before | After |
|---|---|
| the typed order's prompt said nothing of a language; the model answered in English | `PromptBuilder.order_prompts` ends with `language_line()`: the narrative and every reason in the current locale's language (named in English for the model), every code, path, id and tone as given |

The language is read at each call, so a reign that changes language mid-way keeps each
line in the language it was written in (I18N.md §1; open question 6 stays open). The
order-parsing prompt asks for codes only and is unchanged. `ResponseValidator` is
unchanged: action codes, paths and tones are codes in every language.

## Step 24a — the month's reasons and the world ledger's refusals

**Date:** 2026-12-10. Issue #584 (step 24's plan, after Tommy's rulings on I18N.md's open questions).

| Before | After |
|---|---|
| `TickEngine`'s month: English reasons for each metric's change (taxes, shares, salaries, ration, harvest, drift) | `world.month.*` messages; `_set_metric` and `_drift_toward` take a message |
| `WorldLedger.apply` / `set_enum` refusals: English, which the clerk printed when it struck a model's world line | `world.refused.*` messages; `OrderPipeline` hands the refusal on as given |
| `LawSystem.prisoner_share` and `impose` errors, `TickEngine`'s "Cannot reconcile military organization." | diagnostics (`Msg.diag`); `EventEffects` logs a refused law or world line with its value as given |

`WorldLedger.prompt_catalog`'s lines are the model's instructions and stay English.

## Step 24b — the suggestions' tradeoffs and the small lines

**Date:** 2026-12-10. Issue #584.

| Before | After |
|---|---|
| `SuggestionGenerator`: each suggestion's tradeoff an English sentence beside its pitch key | `order.tradeoff.<pitch_key>`, a message `_sug` makes; the conversation, the beats and the court word it |
| `Governance.factors`' reasons, `IndustrySystem`'s inputs reason and idle words, `ManorBars.words_of`, the trade's tolls and the war workshops' month reasons: English | `ledger.governance.*`, `world.reason.*`, `manor.idle*`, `manor.bars.*`; `IndustrySystem.idle_words` / `idle_text` and `ManorBars.words_of` return messages, which `DayNews` and the picker word |
| `MilitaryCommanders`' appointment checks, `MilitaryQuality`'s breakdown reason | diagnostics |

`WorkshopSystem.rate_word`'s fallback for a rate no row names stays (a data row's word
names every rate the game sets). `RelationshipGraph.describe_for` serves both the model's
prompt and the dossier; its split is a later part's.

### Breaking changes for anyone with work in progress

- A suggestion's `tradeoff` is a message: word it with `Words.text`.
- `IndustrySystem.idle_words` and `ManorBars.words_of` return messages.

## Step 24c — the battles' fallbacks

**Date:** 2026-12-11. Issue #584.

| Before | After |
|---|---|
| `BattleRules.summary`: the parley's terms as one English String | a message (`battle.agreements.*`, its lines a `lines` list) or `""`; the battle panel words it with the view, the encounter panel words it in its sentence |
| `BattleReport`'s fallbacks ("The field", "The field officers", "Our side", "Battlefield event") | `battle.report.*` messages |
| `BattleCommand`'s appointment reasons and its refusal | `battle.reason.by_*`, `battle.refused.commander_unavailable` |
| `BattleReport`'s, `BattleSystem`'s and `FamilyLosses`' integrity errors | diagnostics |
| `Words`: a list joined by `words.sep`, `words.comma` (`items`) or `words.semi` (`clauses`) | also a line break for a list named `lines` |

## Step 24d — the army order tables' words move to the translation table

**Date:** 2026-12-11. Issue #584 (I18N.md question 9: these two tables' words move; other label columns wait).

| Before | After |
|---|---|
| `data/army/army_route_orders.csv`, `army_supply_orders.csv`: key → English label and hint, loaded into `DataRepository.army_route_orders` / `army_supply_orders` | gone; their rows are `order.route.<key>.label` / `.hint` and `order.supply.<key>.label` / `.hint` lines of `locale/en.po`; `{rate}` there is `{times}` (`rate` is a workshop rate's param) |
| `SupplyLines.words(repo, key, fields, col, fallback)`: the row's English with labels filled in | `SupplyLines.words(key, fields, col)`: a message, with the town's and the regiment's codes; `front_words`, `slip_words`, `event_words` and `news` hand messages on |
| a letter's supply line: the row's English plus "." | `letter.supply.sentence` around the row's message |
| `ArmyOrderMenu` read the dictionaries | `Words.say` on the keys; a fleet's own rows are `FLEET_ROWS` |

### Breaking changes for anyone with work in progress

- `DataRepository.army_route_orders` and `army_supply_orders` are gone: a row's words are
  `order.route.<key>.*` / `order.supply.<key>.*`, said with `Words.say`; a new row is a
  pair of lines in `locale/en.po`.
- `SupplyLines.words` drops its `repo` and `fallback` and returns a message.

## Step 24e — the scenes' own texts read from the table

**Date:** 2026-12-11. Issue #584 (the plan recorded there before the code; Tommy's ruling A: set from code, the editor keeps English).

| Before | After |
|---|---|
| 256 texts in `.tscn` files (captions, tooltips, placeholders, titles), shown as written in every language | lines of `locale/en.po` under `ui.scene.<scene>.<node>.<property>`; `SceneWords.apply` sets a scene's texts from the table, and `GameRoot` applies it to each scene root as it enters the tree |
| — | `tools/scene_words.py` writes the scene lines into `en.po` (`--check` reports a missing or differing one); `test_words` reads each scene through `SceneState` and checks its texts against the table |

A screen standing open does not re-word when the language changes: it is worded when it
is built.

### Breaking changes for anyone with work in progress

- A new or changed text in a `.tscn` needs `python3 tools/scene_words.py`, or `test_words`
  fails.

## Step 24f — a first Chinese table

**Date:** 2026-12-11. Issue #584 (#581's question 1: Tommy ruled a first table of core lines).

| Before | After |
|---|---|
| one table, `locale/en.po`; `test_words` required every table to hold all its lines | `locale/zh.po` beside it, listed in `project.godot`: 134 lines; a line it lacks reads in English (the fallback) |
| — | `test_words` checks that no table holds a line `en.po` lacks, that each fills the English line's placeholders, and that a choice of Chinese reads its lines |

The settings' Language row now offers English and 中文. The game's own fonts (Cinzel,
Crimson Pro, Alegreya SC) carry no Chinese glyphs: Godot draws them from a system font
where the player's machine has one. A bundled Chinese face is an art decision
(`ART_DIRECTION.md`), not this step's.

## Guards and fixes after the I18N steps

**Date:** 2026-12-11. Issue #593.

| Before | After |
|---|---|
| a message read as text (`String(x["reason"])`) failed only at run time | `test_message_guard` scans every script for `String()` on a reason, why, said, error or headline field; the reads that are text by construction are listed with their reasons. It found two live bugs: `RecruitmentSystem._complete` and `MainMenu` read diagnostics as text |
| `Words` looked params up by name with no list of the names | `Words.RESERVED`; `test_words` checks it is exactly the formatter's names and that no `ui.*` line hands a plain value under one (`ui.manors.tip`'s province name is now `{province_name}`) |
| a language change re-worded only screens built afterwards | `GameRoot.reword_all`: every scene's texts again (`SceneWords`), then each node with a `reword()` (the top bar, the bottom bar's badges, the title) |
| the galaxy's and the war ground's timing tripwires in milliseconds, with a CI factor | in units of `TimeBudget.reference_ms`, a fixed workload timed in the same run; the wires sit at twice the measured ratio |

## Per-language text 1 — a character's ties are messages

**Date:** 2026-12-11. Issue #596 (step 1 of its migration order).

| Before | After |
|---|---|
| `RelationshipGraph.describe_for`: one English String for both the model's prompt and the dossier's ties tab | `describe_for` stays the prompt's (English, as every prompt line is); `ties_for` returns the same edges as messages (`opinion.tie.feels` / `opinion.tie.regarded`, the other person as `character`, the type as `opinion.tie.type.<type>`, the sentiment as `sentiment_signed`, the latest logged reason as given); both read `strongest` |
| the dossier set `%TiesText` from `describe_for` | it words `ties_for` with `Words.each` |
| the type of an edge made by a shock: `"acquaintance"` | `RelationshipGraph.MET` |

`test_words` checks that every type the data uses, and `MET`, has its word. The reasons
themselves (`relationships.csv`'s `reason`, an event's `rel:` reason) are authored text
and stay as written until #596's data step.

## Split 1 — `army_system.gd` by responsibility

**Date:** 2026-12-11. Issue #595 (the plan for every file over ~1,100 lines).

`ArmySystem` held the roster, the stores, the terrain, the power, the route and the
march day in 2,324 lines. It now holds the roster and its counts, a regiment's
starting state, the month's settlement, the grades and bars, and the order and stance
constants (335 lines); the rest moved, unchanged, to classes of the kernel:

| Class | Public functions now there |
|---|---|
| `ArmyStores` | `supply_use`, `day_bite`, `eat_day`, `eat_one`, `days_in_hand`, `max_units`, `carry_of`, `load_permille`, `stores_permille`, `supply_score`, `hunger_day`, `morale_mark`, `drift_morale`, `morale_band` |
| `ArmyTerrain` | `terrain_of`, `terrain_at`, `forget_grids`, `town_reach_px`, `town_at`, `town_of`, `held_town_of`, `works_of`, `terrain_factor`, `terrain_label`, `province_of`, `elevation_of`, `height_tier`, `height_factor`, `road_at`, `ground_permille`, `ground_word` |
| `ArmyPower` | `float_factor`, `arm_base`, `power`, `power_on`, `power_of_arms`, `battle_odds`, `power_of_personnel` |
| `ArmyRoute` | `base_pace_km`, `pace_tenths`, `speed_km_per_day`, `metres_per_pack_px`, `pack_to_metres`, `metres_to_pack`, `position_of`, `apply_hold`, `drop_hold`, `facing_of`, `piece_heading`, `camped`, `order_of`, `destination_of`, `heading_of`, `day_step_m`, `day_march_m`, `day_march_at`, `set_march`, `set_march_m`, `aim_entry`, `is_naval`, `route_m_of`, `leg_clear`, `curve_px`, `route_px`, `waypoints_of`, `path_of`, `clear_route`, `set_garrison`, `days_out`, `march_days_between`, `march_days` |
| `ArmyMarch` | `march_day`, `resume_departure`, `spread_foe`, `arrival_headline`, `march_ahead`, `day_walk_budget`, `march_day_saved`, `entry_of`, `retire_saved_march`, `march_one` |
| `MarchClearance` | `clearance_blockers`, `hostile`, `ahead_blockers`, `clearance` |

The helpers moved with their callers; the four another class now calls are public
(`MarchClearance.enemies`, `note_place`, `ArmyRoute.facing_to`, `ArmyMarch.halt_before`,
`test_no_private_reach`). The town and road grid caches moved with
`ArmyTerrain` (`test_static_state.gd`). The march's blockers joined `MarchClearance`,
which held the geometry they apply. The move and the rewrite of every caller
(2,032 references in 264 files) were made by a script, attached to #595; nothing
forwards from the old names. `tools/state_golden.gd -- --days 20` prints the same
hashes before and after.

### Breaking changes for anyone with work in progress

- `ArmySystem.<f>` for a moved function is `<Class>.<f>` (the table); the `ORDER_*` and
  `STANCE_DEFAULT` constants stay on `ArmySystem`. Run the script from #595 on the
  branch, or rename from the table.

## Per-language text 2 — authored data columns mirrored into the table; the templates first

**Date:** 2026-12-11. Issue #596 (Tommy's ruling: option A, the CSV stays the English source and the table mirrors it).

| Before | After |
|---|---|
| `data/council/templates.csv`'s 197 lines read in English in every language | each is a line of `locale/en.po` (`council.template.<key>.<trait or any>.<n>.text`); `TemplateVoicer.line_for` reads its row with `Words.data_line`, so a language's table translates it |
| — | `data/words/words.csv`: the mirrored columns; `DataRepository.key_words` keys each row (`WORDS_KEY`); `tools/data_words.py` writes the lines; `test_words` checks every mirrored cell against its line |
| `tools/scene_words.py` read and wrote `en.po` itself | both generators use `tools/po_table.py` |

### Breaking changes for anyone with work in progress

- A changed or new row of `templates.csv` needs `python3 tools/data_words.py`, or
  `test_words` fails.

## Per-language text 3 — the council's seats and traits

**Date:** 2026-12-11. Issue #596 (step 3, the council group).

| Before | After |
|---|---|
| a seat's and a trait's name: the CSV's English `label`, read by the kernel (`LedgerResolvers`' office and seat labels, `Governance.seat_label`) and the screens | mirrored (`council.seat.<code>.label`, `council.trait.<code>.label` and `.notes`); the kernel hands the code (`seat` param: `ledger.source.office`, `ledger.label.seat`); `Words` names a `seat` or a `trait`; the dossier and the seal read `Words.data_line` |
| `data/words/words.csv`: `table, key, columns, prefix`, lists only | a `field` column names the repository member, a list or a dictionary by code |
| — | `zh.po`: the nine seats' names |

`Governance.seat_label` had no caller and is gone. The model's prompt keeps the English
trait labels (prompt lines are English).

### Breaking changes for anyone with work in progress

- `ledger.source.office` takes `seat` (a code), not `office` (a label).
- A changed seat or trait label needs `python3 tools/data_words.py`.

## Split 2 — `battle_system.gd` by responsibility

**Date:** 2026-12-11. Issue #595.

`BattleSystem` (1,509 lines) keeps a battle's life: stances, lookup, `step_battle`,
`fight`, the day's settlement and a battle's close (486 lines). The rest moved,
unchanged, by the script in #595:

| Class | Public functions now there |
|---|---|
| `BattleRounds` | `eff_permille`, `tier_of`, `odds_permille`, `unit_action`, `participants`, `attack_supply`, `side_power`, `unit_strength`, `split_losses`, `apportion`, `apply_round` |
| `BattleContacts` | `siege_town_of`, `town_contact`, `town_contact_at`, `contact_scan`, `halt`, `side_for`, `join`, `detect_contacts`, `detect`, `contact_skeleton_candidate`, `start_battle`, `prepare_day`, `discover_contacts` |
| `BattleRetreat` | `homeward`, `withdraw_homeward`, `mark_rout`, `stop_withdrawal`, `may_withdraw`, `separated`, `start_retreat`, `exit_why`, `exits`, `fall_back`, `march_out`, `call_off` |

Four helpers another class now calls are public: `BattleSystem.close` (was `_end`) and
`stance_row`, `BattleRetreat.withdraw_homeward` and `mark_rout`. `test_message_guard`'s
diagnostics list covers the three new files. `tools/state_golden.gd -- --days 20` prints
the same hashes before and after.

### Breaking changes for anyone with work in progress

- `BattleSystem.<f>` for a moved function is `<Class>.<f>` (the table); run the script
  from #595 with `battle.json`, or rename from the table.

## Split 3 — `ledger_resolvers.gd` by responsibility

**Date:** 2026-12-12. Issue #595.

`LedgerResolvers` (1,191 lines) keeps the readers' dispatch (`run`), the memo, the
plans it caches, properties, instances and names (~455 lines). The link readers and the
flow readers moved, unchanged, by the script in #595:

| Class | Public functions now there |
|---|---|
| `LedgerLinks` | `type_link`, `link`, `rest`, `static_links`, `static_node`, `manor_subj`, `intake_of`, `intake`, `controlled_manors`, `works`, `part_of`, `yields`, `stands_on`, `holds`, `member`, `sits`, `province_now`, `regiment_provinces`, `based_in`, `couriers`, `describes`, `relations` |
| `LedgerFlows` | `workshops`, `supply`, `stocks`, `dispatches`, `sells_to`, `instances_of_flow`, `governs`, `skims`, `garrisons`, `builds`, `consumes`, `trades`, `routes_to_gold` |

The readers `run` dispatches to were private; they are public now, under their names
without the underscore (`works`, `yields`, `supply`, …), since `run` calls them in
another class. The moved readers used the memo's private `_memo` / `_memo_on`; every
reader outside the memo's own functions now goes through `memo_active`, `memo_has`,
`memo_value` and `memo_put` (new, beside `memo_bucket`). `tools/state_golden.gd --
--days 20` prints the same hashes before and after.

### Breaking changes for anyone with work in progress

- `LedgerResolvers.<f>` for a moved reader is `LedgerLinks.<f>` / `LedgerFlows.<f>`, and
  a moved `_reader` drops its underscore; run the script from #595 with `ledger.json`.
- Code outside `ledger_resolvers.gd` reads the memo through its public functions.

## Per-language text 4 — laws, buildings, focuses and flows

**Date:** 2026-12-12. Issue #596 (step 3b; its plan recorded there first).

| Before | After |
|---|---|
| the names of laws, buildings, focuses and governed flows, and a law effect's reason: English in every language, put into kernel messages by `MapObjects`, `LawEffects`, `EventEffects` | mirrored (`data.law.*`, `data.building.*`, `data.focus.*`, `data.flow.*`, `data.law_effect.*`); the kernel hands codes (`building`, `focus`, `law_label` params, `building_upper`, `focus_upper`) and a mirrored cell as `DataRepository.authored(row, column)` |
| `LawEffects.once_lines`: an English sentence built with `%s` | `law.reason.once` / `law.reason.once_tenths` |
| `GameShell`'s build milestone news: an English sentence | `ui.news.build_milestone` |
| the manor card's focus stat: the focus's label as text | a message (`card.focus`); the detail panel words a stat's text |
| `Words` | `data_line` for `building`, `prereq`, `focus`, `flow`, `law`, `law_label` and a land token's focus; `Words.law_label`; the `*_upper` suffix |

Unused locals holding labels in `ActionSystem` and `MissiveWriter` are gone, and
`ActionSystem._catch` drops its unused `label`. `test_message_guard` gains a scan: no
kernel script but the loader reads the label of a mirrored table's row; `law_effects.gd`
and `development_system.gd` join the files that hold no two-word string.

### Breaking changes for anyone with work in progress

- `card.estate*` take `focus` (a code), `card.work` and `card.building_idle` take
  `building`, `card.order.work/build/hurry` take `focus_upper` / `building_upper`,
  `court.effect_law*` take `law_label`; a manor card's `works` rows have no `label`.
- A kernel line that needs a mirrored table's words hands the code or
  `DataRepository.authored`; reading its `label` fails `test_message_guard`.

## Split 4 — `battle_groups.gd` by responsibility

**Date:** 2026-12-12. Issue #595.

`BattleGroups` (1,134 lines) keeps a unit's groups: their sizes, layout, refresh,
placement and motion, and how many are engaged (457 lines). The rest moved, unchanged,
by the script in #595:

| Class | Public functions now there |
|---|---|
| `BattleGroupMigration` | `migrate_size`, `migrate_geometry`, `onto_ground`, `overlapping`, `relayout` |
| `BattleDeployment` | `deployment_axis`, `deployment`, `standoff_back`, `standoff_on`, `standing_off`, `meeting`, `line_offset_m`, `deploy_day` |

`BattleGroupGeometry` is read-only legacy geometry, so the migration did not join it.
Three helpers another class now calls are public (`overlapping`, `relayout`,
`deployment_axis`). `test_message_guard`'s diagnostics list covers the two new files.
`tools/state_golden.gd -- --days 20` prints the same hashes before and after.

### Breaking changes for anyone with work in progress

- `BattleGroups.<f>` for a moved function is `<Class>.<f>` (the table); run the script
  from #595 with `groups.json`, or rename from the table.

## Split 5 — `enemy_ai.gd` by responsibility

**Date:** 2026-12-12. Issue #595.

`EnemyAi` (1,062 lines) keeps a host's mind: spawning, the day, modes and their
changes, thinking, warnings, engaging and retreating, arrival, and its march orders
(614 lines). The rest moved, unchanged, by the script in #595:

| Class | Public functions now there |
|---|---|
| `EnemyTargets` | `forget`, `score`, `overlap_of`, `target_value`, `rank`, `taken_by_others`, `seen_by`, `candidates`, `supply_reach_days`, `least_days`, `anchor_of`, `target_point_m`, `target_cell`, `target_held`, `defenders_of`, `gather`, `choose_target` |
| `EnemyHostMarch` | `eat_day`, `station_at_town`, `aim_with_camp_gate`, `occupation_column`, `stands_halted`, `ensure_deployments`, `start_deployment`, `update_deployment` |

The per-repository town cells (`_town_cells`, `test_static_state.gd`) moved with
`target_cell`; `DataRepository.forget_derived` calls `EnemyTargets.forget`. Helpers
another class now calls are public: `EnemyAi.place_m` (was `_at_m`), `within_m`
(`_within`), `EnemyTargets.least_days`, `choose_target` (`_choose`), and
`EnemyHostMarch.station_at_town`, `occupation_column`, `aim_with_camp_gate`,
`start_deployment`, `update_deployment`. `tools/state_golden.gd -- --days 20` prints the
same hashes before and after.

### Breaking changes for anyone with work in progress

- `EnemyAi.<f>` for a moved function is `<Class>.<f>` (the table); run the script from
  #595 with `enemy.json`.

## Split 6 — `map_manors.gd` by responsibility

**Date:** 2026-12-12. Issue #595.

`MapManors` (1,064 lines) keeps a manor's identity, its province shades, ownership,
buying land, land and people, and its price (549 lines). Its buildings and its focus
moved, unchanged, by the script in #595:

| Class | Public functions now there |
|---|---|
| `ManorBuildings` | `buildings_of`, `has_building`, `build`, `land_allows`, `building_prereqs`, `building_land_ok`, `building_blocked`, `slots_of`, `works_of`, `is_building`, `slots_used`, `free_slots`, `start_work`, `work_days_left`, `work_progress`, `rush_work`, `work_speed_permille`, `advance_works`, `demolish`, `building_effects`, `crown_building_effects`, `is_idle`, `building_output_of`, `building_bonus`, `building_cost` |
| `ManorFocus` | `is_coastal`, `focus_allowed`, `focuses_for`, `default_focus`, `focus_of`, `focus_ramp`, `set_focus`, `rent_of`, `defence_of`, `output_of` |

The repository cache's accessor is public (`MapManors.repo_cache`, was `_repo_cache`),
since the buildings read it. `test_message_guard`'s moved-refusals table names
`building_blocked` in `manor_buildings.gd`. `tools/state_golden.gd -- --days 20` prints
the same hashes before and after.

### Breaking changes for anyone with work in progress

- `MapManors.<f>` for a moved function is `ManorBuildings.<f>` / `ManorFocus.<f>`; run the
  script from #595 with `manors.json`.

## Split 7 — `map_objects.gd` by responsibility

**Date:** 2026-12-12. Issue #595.

`MapObjects` (1,132 lines) keeps the map's labels and descriptions, the estates, the
kingdoms' and landmarks' lines and a burg's visibility (229 lines). Its info cards and
its regiments moved, unchanged, by the script in #595:

| Class | Public functions now there |
|---|---|
| `MapCards` | `good_tag`, `production_of`, `burg_card`, `province_card`, `manor_card`, `stat_row`, `estate_key`, `production_rates`, `slot_actions`, `manor_actions`, `holdings_text` |
| `MapRegiments` | `regiments_of`, `regiment_size`, `regiment_equipment_count`, `regiment_personnel`, `regiment_arm`, `army_piece`, `grouped`, `army_card` |

Helpers another class now calls are public: `MapObjects.label_in` (was `_label`),
`spy_send_action`, `MapCards.stat_row` (was `_stat`). `test_message_guard`'s card guards
cover the two new files. `tools/state_golden.gd -- --days 20` prints the same hashes
before and after.

### Breaking changes for anyone with work in progress

- `MapObjects.<f>` for a moved function is `MapCards.<f>` / `MapRegiments.<f>`; run the
  script from #595 with `objects.json`.

## Per-language text 5 — the events' choices

**Date:** 2026-12-12. Issue #596 (step 3c; plan recorded there first).

| Before | After |
|---|---|
| an event's and a battle event's choices: the CSV's English, copied into `pending_event` and a battle decision, and a battle choice's reason saved on effects, modifiers and the receipt | mirrored (`data.event_choice.*`, `data.chapter_choice.*`, `data.battle_choice.*`); the kernel hands `DataRepository.authored(row, column)`, so a saved choice or reason keeps its line's key |
| `OpinionDrift.apply(…, label: String)` | `label: Variant` (a message or text) |
| `BattleEvents.factors` read a modifier's reason with `String()` | hands it on as given |
| the battle panel built `"%s — %d gold"` itself | `ui.battle.choice_gold` |
| the model's prompt named a choice by the pending label | by the choice row's English cell (`PromptBuilder._choice_label`) |

### Breaking changes for anyone with work in progress

- A pending event's choice `label`, and a battle choice's `label`, `effects_text` and
  saved `reason`, may be messages: word them with `Words.text`, never `String()`.

## Split 8 — `action_system.gd`: the validators

**Date:** 2026-12-12. Issue #595 (the design note for the instance classes recorded there first).

`ActionSystem` is an instance callers hold (`engine.actions`), with hundreds of
`actions.validate(…)` sites, so its entry points stay and keep dispatching:
`validate`, `validate_place`, `execute`, `gold_cost`, the courier helpers and the
prisoner commands (902 of 1,409 lines). The per-kind checks behind them moved to the
static class `ActionValidators`, each taking the repository first (524 lines):
`validate_king_move`, `validate_king_follow`, `validate_king_safe_departure`,
`validate_army`, `place_refusal`, `validate_army_task`, `validate_task`,
`validate_battle_order`, `validate_formation`, `validate_stance`, `validate_supply`,
`validate_law`, `validate_manor`, the warrants (`task_warrant`, `battle_warrant`) and
replays (`task_replay`, `army_task_replay`, `battle_replay`), `manor_of`,
`goods_trade_gold`, `at_market`, `fee_for` — the underscore dropped, since
`ActionSystem` calls them.

`BattlePresentation` reached the instance's private `_battle_warrant` and `_fee_for`;
it calls `ActionValidators.battle_warrant` / `fee_for` now. The move was made by a
script (attached to #595) that turns each method static with `data` first and adds
`data` to every call. `test_message_guard`'s validator scan reads both files.
`execute` (one 450-line `match`) stays whole. `tools/state_golden.gd -- --days 20`
prints the same hashes before and after.

### Breaking changes for anyone with work in progress

- A call to a moved `_validate_*` or helper inside `ActionSystem` is
  `ActionValidators.<name without underscore>(data, …)`.

## Split 9 — `data_repository.gd`: the files and the loading steps

**Date:** 2026-12-12. Issue #595 (the design note for the instance classes recorded there first).

`DataRepository` (1,676 lines) keeps its fields, `load_all`, `_load` as the sequence
of steps, `load_look`, the map pack (`load_map` and its helpers), the realm names, the
mirrored-words keys and the lookups (1,087 lines).

| Before | After |
|---|---|
| `_load`: 580 lines of table loads | five static steps of `DataLoad` (`court_and_story`, `cards_and_ground`, `laws_and_ledger`, `intel_and_battle`, `army_and_world`), cut by line range so every table loads in the same order; `_load` calls them between the index check and the words keys (19 lines) |
| `DataRepository.parse_csv`, `table_path`, `check_index`, `table_folders`, `load_balance` and the index cache | `DataCsv` (the index cache moved in `test_static_state.gd`); a failure still sets `DataRepository.last_error` |
| `_load_if_present`, `_add_law`, `_add_matchup`, `_add_weather_odds`, `_locomotion_row`, `_order_params` | public (`load_if_present`, …), since the loading steps call them |

Both moves were made by scripts (attached to #595): the steps by line range, each bare
member prefixed with `repo.` (`DataRepository.` for a static one), refusing a local
named like a member; the file helpers by `split_tool.py`. `test_message_guard`'s
mirrored-label scan treats `data_load.gd` as part of the loader. `MapPackLoader`
from the design note is not needed: the file is under 1,100 lines without it.
`tools/state_golden.gd -- --days 20` prints the same hashes before and after.

### Breaking changes for anyone with work in progress

- `DataRepository.parse_csv` / `table_path` / `check_index` / `table_folders` /
  `load_balance` are `DataCsv.<f>`.
- A new table's load goes into the `DataLoad` step of its neighbours, through
  `repo.load_if_present`.

## Per-language text 6 — the events' and the prologue's prose

**Date:** 2026-12-12. Issue #596 (step 4; Tommy's ruling P1; plan recorded there first).

| Before | After |
|---|---|
| an event's title and scene: the English document's text, put into battle views, reports and letters by the kernel | `story.title` / `story.scene` messages naming the event (`StorySource.title_of`, `scene_of`); `Words.story_title` / `story_scene` read the current locale's document (`locale/<lang>/…`) and fall back to English per entry |
| `Voicer.scene_text`, the conversation's event banner: `event_scenes` / `event_titles` | `Words.story_scene` / `story_title` |
| `OpeningNarration`: `game_start.md` | its locale's copy when there is one (`StorySource.path_for`) |
| — | `locale/zh/RANDOM_EVENTS.md`: EV-01's title and scene in Chinese; `test_story_languages` guards every language's documents |

`Words` caches each language's documents once (`__stories`, listed in
`test_static_state.gd`). The kernel never reads the locale.

### Breaking changes for anyone with work in progress

- An event title or scene the kernel hands on is a message: word it with `Words.text`.

## Per-language text 7 — the LEDGER's labels

**Date:** 2026-12-12. Issue #596 (step 3d; plan recorded there first).

| Before | After |
|---|---|
| the LEDGER's orders, types, lenses, clusters and loops: English in every language | mirrored (`data.ledger_action.*`, `data.ledger_type.*`, `data.ledger_lens.*`, `data.ledger_cluster.*`, `data.ledger_loop.*`) |
| `Ledger.order_text`: the label formatted in English, "(+N fee)" / "(N gold)" appended, a councillor's name joined in | a message: the label's line with its params, `ledger.order.for_character`, `ledger.order.fee` / `ledger.order.cost`; a per-councillor row carries `character` |
| `LedgerResolvers`' gauges "Supplies", "Morale", "Stock" | `ledger.gauge.*` |
| a type's or a written node's label, a folded type's words | `DataRepository.authored`; `ledger.card.*` take `what_lower` |
| `Words`' `_lower` / `_upper` skipped a message | case a message too |
| the ledger screen's crumb began "Realm" | `ui.ledger.realm` |

### Breaking changes for anyone with work in progress

- `Ledger.order_text` returns a message, and an order row's `label` and `hint` may be
  messages: word them with `Words.text`.

## Split 10 — `map_detail_panel.gd`: the card's components

**Date:** 2026-12-12. Issue #595.

`MapDetailPanel` (1,413 lines) keeps the card's frame, its showing and clearing, the
fields, the boxes, the orders, the army group and the intel rows (877 lines). Three parts
that own their nodes and state became components the panel makes in `_ready` and holds:

| Component | Holds | Was |
|---|---|---|
| `CardStats` (`card_stats`) | the Stats grid and Rates box, the value cell of each fact; `fill_grid`, `fill_rows`, `fill_rates`, `as_rows`, `text_of`, `tooltip_of`, `rates_box`; `ICON_PX` | `_fill_stats`, `_fill_stat_rows`, `_stat_row`, `_fill_rates`, `_as_rows`, `stat_text`, `stat_tooltip`, `stats_grid`, `rates_box`, `STAT_ICON_PX` |
| `CardSlots` (`card_slots`) | the Slots row, the build menu and button, the panel's order giver; `fill`, `add_menu`, `menu_codes`, `select`, `building_tooltip` | `_fill_slots`, `_add_build_menu`, `build_menu`, `build_button`, `build_menu_codes`, `select_build`, `slots_row`, the slot styles |
| `CardPainting` (`card_painting`) | the Painting box, its image and source; `show`, `fit`, `draw_fade`, `clear` | `_show_painting`, `_fit_painting`, `_draw_painting_fade`, `painting_box`, `painting_texture` |

A component is not in the scene tree, so it keeps no session of its own: it holds its
panel (`host`) and reads `host.session`, which the panel found as it entered the tree
(`test_session_lookup.gd`). The panel's line helper is the public static `MapDetailPanel.card_line` (was `_line`),
since the components write lines too. The move was made by a script (attached to #595);
`tests/ui/test_map_detail_panel.gd` reads the components (`p.card_slots.menu`,
`p.card_stats.text_of(key)`, …).

### Breaking changes for anyone with work in progress

- A test or screen reaching the panel's stats, slots or painting seams reads the
  component: `card_stats`, `card_slots`, `card_painting`.

## Split 11 — `conversation_scene.gd`: the speaker's dossier

**Date:** 2026-12-12. Issue #595.

`ConversationScene` (1,364 lines) keeps the audience, the talk and its record, the
replies, the location panel and the left column (1,087 lines). The person who holds the
window became a component, `SpeakerDossier` (312 lines): the portrait, the name plate
with the house's arms, seat, opinion and its reasons, trait chips, skill badges and bars,
and the BIO / SKILLS / TIES pages (`show_speaker`, `show`, `refresh`, `select_tab`,
`tab_page`, `tab_index`, `up`, the static `fill_portrait`). `ConversationScene` and
`CharacterDossier` (which extends it to reuse the dossier) each make one in `_ready`
(`dossier`); the component reads its scene's nodes and session through `host`.

### Breaking changes for anyone with work in progress

- `_show_speaker`, `select_tab`, `tab_page`, `dossier_up`, `_fill_portrait` are the
  dossier's: `scene.dossier.show_speaker(…)`, `scene.dossier.select_tab(i)`,
  `scene.dossier.up`, `SpeakerDossier.fill_portrait(…)`.

## Split 12 — `army_order_menu.gd`: the checks

**Date:** 2026-12-12. Issue #595.

`ArmyOrderMenu` (1,198 lines) is a state machine over the aim, the waypoints, the group
and the supply pick, and keeps it (1,096 lines). What it asks before offering or giving
an order reads only the session and its arguments, and moved to the static class
`ArmyOrderChecks` (110 lines): `refusal` (with the menu's `drafting`), `paused_reason`,
`route_row`, `row_key`, `name_of`, `rate_of`, `place_why`, `fit_route`, `march_reqs` —
each taking the session first. The move was made by a script (attached to #595).

### Breaking changes for anyone with work in progress

- `menu._refusal(a, code)` is `ArmyOrderChecks.refusal(session, menu.drafting, a, code)`;
  the other moved helpers take the session first.

## Split 13 — `game_shell.gd`: the spy-report queue

**Date:** 2026-12-12. Issue #595.

`GameShell` (1,173 lines) keeps the overlays and their doors, the battles, the day's
news, the map views and the screen switch (1,095 lines). The spy reports waiting to
open became a component, `ShellReports` (97 lines): the queue (`pending`),
`on_new_missives`, `none_waiting`, `on_sealed`, `reset`. The shell makes it (`reports`)
and keeps the report dialog it opens, which the component reaches with the shell's
`report_popup()`, `bottom_bar()` and `news_ticker()` through `host`. The move was made
by a script (attached to #595).

### Breaking changes for anyone with work in progress

- `shell.on_new_missives(ids)`, `pending_reports()`, `no_report_waiting`, `_reset_reports()`
  are `shell.reports.on_new_missives(ids)`, `reports.pending`, `reports.none_waiting`,
  `reports.reset()`.

## Split 14 — `war_room_view.gd`: a shared state and two components

**Date:** 2026-12-12. Issue #595 (Tommy's ruling on the views: a shared state object and components).

`WarRoomView` (1,166 lines) is one node whose parts read the same fields. What the parts
share about the table now moved into `WarRoomViewState` (`st`: `repo`, `sheet`, `rect`,
`table_w`), which the view and its components read; two parts with state of their own
became components the view makes in `_ready`:

| Component | Holds | Was |
|---|---|---|
| `WarRoomBoard` (`board`) | the BoardPanel mesh, its mode, the camera's fly to it and back, its drag; `enter`, `leave`, `step`, `input`, `uv`, `visible`, `set_texture`, `mode` | `enter_board`, `leave_board`, `_step_board`, `_board_input`, `_board_uv`, `board_visible`, `set_board_texture`, `board_mode()`, the `_board_*` and fly fields |
| `WarSupplyMarks` (`supply_marks`) | the SupplyFlow and SupplyBroken meshes and their routes; `read`, `lay`, `flow_mesh`, `flow_look`, `broken_mesh`, `broken_look` | `_read_supply`, `_lay_supply`, `_lay_broken`, `supply_*()` |

The view keeps 965 lines. `_apply_camera` is public (`apply_camera`), since the board
flies the camera. The move was made by a script (attached to #595).

### Breaking changes for anyone with work in progress

- The view's `_repo`, `_sheet`, `_rect`, `_table_w` are `st.repo`, `st.sheet`, `st.rect`,
  `st.table_w`; the board's and the supply roads' functions are `view.board.*` and
  `view.supply_marks.*`.

## Split 15 — `ledger_view_3d.gd`: a shared state and two components

**Date:** 2026-12-12. Issue #595 (Tommy's ruling on the views: a shared state object and components).

`LedgerView3D` (1,408 lines) is one node whose parts read the same fields. What they
share about the galaxy now moved into `LedgerViewState` (`st`: the repo and palette, the
snapshot and its nodes, the stars' order, sizes and drawn places, the links drawn, the
selection, hover and lineage, the cluster in view), and two parts became components the
view makes in `_ready`:

| Component | Holds | Was |
|---|---|---|
| `LedgerLinkStyle` (`link_style`) | the Links mesh and the styled strands; `rebuild`, `relay`, `build_strands`, `split`, `width_px`, `count_width_px`, `link_colours`, `ink`, `lit_web`, `link_fade`, the static `link_id_of` | `_rebuild_links`, `_relay_links`, `_segments`, `_split`, `_width_px`, … , `link_id_of` |
| `LedgerNames` (`names`) | the Hud; `update_hud`, `drawn_name`, `hubs`, `seen`, `may_be_hub`, `dash_paths`, `title_width` | `_update_hud`, `drawn_name`, `_hubs`, `_seen`, … |

The view keeps 944 lines. Six view functions the components call are public:
`cluster_of`, `look`, `update_link_uniforms`, `window_scale`, `m_per_px_at`,
`screen_radius`. The move was made by a script (attached to #595); the ledger3d suites
read the state and the components (`view.st.nodes`, `view.names.drawn_name(id)`).

### Breaking changes for anyone with work in progress

- The view's `_nodes`, `_snap`, `_drawn`, `_selected`, … are `st.nodes`, `st.snap`,
  `st.drawn`, `st.selected`, …; `LedgerView3D.link_id_of` is `LedgerLinkStyle.link_id_of`;
  `view.drawn_name(id)` is `view.names.drawn_name(id)`.

## Per-language text 8 — the cards' labels

**Date:** 2026-12-12. Issue #596 (step 3e; plan recorded there first).

| Before | After |
|---|---|
| `resource_icons.csv`'s `label` and `tooltip`, `manor_estates.csv`'s and the card sections' `label`: English in every language | mirrored (`data.icon.*`, `data.estate.*`, `data.card_section.*`, `data.manor_section.*`) |
| the screens read an icon's label as `String(row["label"])` | `Words.icon_label(data, key, fallback)`; the icon's tooltip and the cards' section heads read `Words.data_line` |
| `WarFolio._arm_label` and a regiment's unit name: the English label | `WarFolio.arm_label` and the regiment's card hand `DataRepository.authored`; the matchups' items are `war.folio.arm_lower` |
| a manor card's `estate_label`: English text | the estate's mirrored cell (a message, blank when the row has none) |
| `test_message_guard`'s mirrored reads | also `resource_icons`, `manor_estates`, the card sections |

### Breaking changes for anyone with work in progress

- A manor card's `estate_label` and a regiment card's unit name may be messages: word
  them with `Words.text`. Read an icon's label with `Words.icon_label`.

## Per-language text 9 — the war room's labels

**Date:** 2026-12-12. Issue #596 (step 3f; plan recorded there first).

| Before | After |
|---|---|
| `war_marks.csv`'s `note`, `war_equipment.csv`'s `label` and `note`, `war_folio_sections.csv`'s and `war_drills.csv`'s `label`: English in every language | mirrored (`data.war_mark.*`, `data.kit.*`, `data.folio_section.*`, `data.drill.*`) |
| `WarMarks.inked`'s `note`, `WarFolio.sections`, `drills_for` and the arms rows handed the English label | `DataRepository.authored`; the folio panel's section heads and drill tabs word it with `Words.text`, the exploded figure's tags and notes with `Words.data_line` |
| `test_message_guard`'s mirrored reads | also the four war room tables |

`war_plan_kinds.csv`'s `label` reaches no screen, and its `name_default` patterns name a stroke the player may rename (the name is saved as text), so neither is mirrored.

### Breaking changes for anyone with work in progress

- A folio section's and a drill's `label` and an inked mark's `note` are messages: word them with `Words.text`.

## Per-language text 10 — the army's and the battle's labels

**Date:** 2026-12-17. Issue #596 (step 3g).

| Before | After |
|---|---|
| the labels of the training grades, carried loads, army orders (and their `hint`), battle stances, formations, battle orders, unit tasks and parley clauses, and `prisoner_terms.csv`'s `reason`: English in every language | mirrored (`data.training_grade.*`, `data.carry_load.*`, `data.army_order.*`, `data.stance.*`, `data.formation.*`, `data.battle_order.*`, `data.battle_task.*`, `data.parley_clause.*`, `data.prisoner_term.*`) |
| four lookups of a stance's English label | `BattleSystem.stance_label(repo, stance)`, a message |
| `ArmySystem.training_grade` returned the English label | its mirrored cell (a message); a supposed piece's line takes `grade_lower` |
| the folio joined a unit task with " against " and " in " | `ui.war.folio.task_against`, `ui.war.folio.task_formed` |
| `test_message_guard`'s mirrored reads | also the seven tables the kernel reads |

Not mirrored: `army_group_names.csv` (the name is saved as text and tells the armies apart), and the labels of `task_kinds.csv`, `prisoner_terms.csv`, `game_arms.csv` and `unit_models.csv`, which no screen shows.

### Breaking changes for anyone with work in progress

- `ArmySystem.training_grade`, and the `label`, `task` and `formation` of a march's load,
  a battle order or a unit task, are messages: word them with `Words.text`, and type the
  variable (`var grade: Variant = …`). Name a stance with `BattleSystem.stance_label`.

## Per-language text 11 — the weather, the hazards and the spies' facts

**Date:** 2026-12-17. Issue #596 (step 3h).

| Before | After |
|---|---|
| `weather.csv`'s `label` and `road_words`, `hazard_kinds.csv`'s and `intel_facts.csv`'s `label`: English in every language | mirrored (`data.weather.*`, `data.hazard_kind.*`, `data.intel_fact.*`) |
| `Weather.label_of`, `describe_kind` and `describe` returned English text | messages; the roads' words are joined by `card.weather_roads` |
| the courier news took the weather's lower-cased label as `weather` | `weather_lower`, the label's message |
| a fogged card's rows were labelled "People", "Tax", … in code, the chief good's row "<Good> a month" | `card.field.*`, `letter.label.good_a_month` |
| `test_message_guard`'s mirrored reads | also the three tables |

Not mirrored: `claim_types.csv`'s `label`, which nothing reads, and the map pack's own names (`zones.csv`).

### Breaking changes for anyone with work in progress

- `Weather.label_of`, `describe_kind` and `describe`, and the labels of a spy's facts and
  of a fogged card's rows, are messages: word them with `Words.text`.

## Per-language text 12 — the actions, the development tiers and the court's places

**Date:** 2026-12-17. Issue #596 (step 3i).

| Before | After |
|---|---|
| the `label` of `policy_actions_court_additions.csv` and `policy_actions_domain.csv`, `development_tier_effects.csv`'s `reason`, `locations.csv`'s `label` and `notes`, `regions.csv`'s `label`: English in every language | mirrored (`data.action.*`, `data.tier_effect.*`, `data.location.*`, `data.region.*`) |
| an outcome's `notes`, the opinion reasons and the courtiers' tools took the action's English label | its mirrored cell (a message) |
| the cavalry's upkeep line joined its reason and the horse count in code | `development.reason.cavalry_upkeep` |
| `test_message_guard`'s mirrored reads | also the actions |

Not mirrored, because nothing shows them: the `label` of `claim_types.csv`, `development_axes.csv`, `faction_escalation.csv` and `world_schema.csv`.

### Breaking changes for anyone with work in progress

- An outcome's `notes`, the `label` of `CharacterTools`' rows and a development month
  line's `reason` are messages: word them with `Words.text`.

## Per-language text 13 — the reasons in effect ops and the ties

**Date:** 2026-12-17. Issue #596 (step 3j).

| Before | After |
|---|---|
| the reason an op carries in `event_choices.csv`, `chapter_event_choices.csv` (`effects`), `laws.csv` (`cost_ops`) and `order_costs.csv` (`cost`): English in the opinion log, the world log and the outcomes | a message, `<row key>.<column>.<n>`; `words.csv` has a column `ops` naming the column, and `EventEffects.apply` takes the key as `line` |
| `relationships.csv`'s `reason` and every reason a tie logs: a String | mirrored (`data.tie.*`), and `RelationshipGraph.adjust` takes a message |
| a resolved claim's reason: "lied about …", "told the truth about …" in code | `opinion.reason.lied`, `opinion.reason.told_truth` |
| `RelationshipGraph.describe_for` built the prompt's ties beside `ties_for`'s | removed: the prompt words `ties_for` |
| the battle panel and the battle report showed an order's and a formation's code | their mirrored labels |

### Breaking changes for anyone with work in progress

- A tie's and a trust entry's logged `reason`, and the `reason` in `EventEffects.apply`'s
  results for a mirrored row, are messages: word them with `Words.text`.
- `RelationshipGraph.describe_for` is gone: word `ties_for`.
- `words.csv` has a sixth column, `ops`.

## Per-language text 14 — the codes a screen showed as words

**Date:** 2026-12-17. Issue #596 (step 3k).

| Before | After |
|---|---|
| a terrain and a height tier: the code capitalised in the kernel and on the map | `army.terrain.*` (`ArmyTerrain.word`) |
| a battle round's outcome: the code with its underscores removed | `battle.outcome.*` (`BattleSystem.outcome_word`); the sides' orders by their mirrored labels |
| the realm's fields in an order's ledger line and a battle choice's effects: parts of the path | `world_schema.csv`'s `label`, mirrored (`data.world_field.*`, `WorldLedger.label_of`) |
| a warrant's and a proposal's status, the king's travel, the graphics quality, a letter's column on the war room's ink: the code capitalised | `battle.warrant_status.*`, `prisoner.status.*`, `card.king.travel.*`, `ui.settings.quality.*`, `ui.missive.column.*` |
| a proposal's and a settlement's kind, a battle choice in the report: the code capitalised | `prisoner_terms.csv`'s and `battle_event_choices.csv`'s mirrored labels |

The English follows the authored labels, so a few lines read otherwise than the code did:
`metrics.grain` is "civil goods", a realm's population line no longer opens with the
path's "kingdoms".

### Breaking changes for anyone with work in progress

- `OrderPipeline.describe_effects(effects, data)` takes the repository, not the state.
- `ArmyTerrain.terrain_label` always returns a message.

## Per-language text 15 — no English left on the screens

**Date:** 2026-12-18. Issue #596.

| Before | After |
|---|---|
| `Calendar.date_string` / `date_of_day`, `CourierCard.date_of`, `Ledger._date_words`, `Calendar.month_label`: English dates built in the kernel | `Calendar.date(tick, day)` and `Calendar.date_of_day(day)` return a `calendar.date` message; `CourierCard.date_of`, `Ledger._date_words` and `month_label` are gone |
| a good's and a biome's label read from the map pack's rows as English | mirrored: `words.csv` rows `economy/goods`, `geography/biomes` (a map pack's table, keyed by `load_map`); `MapEconomy.good_label` hands the message; a `good` param words a good's code; `WarEconomy.good_label` is gone |
| a workshop rate's word, a compass point, a regiment's strength, a town's group and type, `MapObjects.house_of` | `data.workshop_rate.*` (mirrored), `army.compass.*` / `army.facing`, `army.strength.*`, `map.town_group.*` / `map.town_type.*`, `card.house`: all messages |
| lists joined with `", "` and `" and "` in the kernel and the screens | `words.items`, `words.and`, `words.comma` |
| a manor's `"%d/mo"` stat, trimmed by the card | `MapCards.month_row`: the `card.per_month` message and its `bare` figure |
| the BUY button sliced its label on `" from "`; the steward's report news sliced its title on `" — "` | the card action's `short` message; the title's own params |
| words the screens and views glued on (`MENU`, `LOG`, `/mo`, `Sheet`, `Observe`, `Cancel`, `Stay`, the skills, the dossier tabs, the manor table's columns, the families' headers, `You` / `Ledger`, the map's bar key, a day count, a town's fine print) | lines of the table, re-worded on a language change (`reword()`) |
| `UiPalette.SKILL_NAMES`, `SKILL_SHORT` | `ui.skill.*`, `ui.skill_short.*` |
| a wealth tier and a law choice without a line shown as the data's code, capitalised | `intel.wealth.*` (`Intel.wealth_word` returns a message), a `law.value_*` line for every choice and toggle value |
| nodes that word themselves when built (law rows, resource icons, the settings rows, Quit, the title's sound button) kept the language they were built in; `load_look`'s rows had no line keys | `GameRoot.reword_all` calls `GameSettings.reword` and each node's `reword()`; `GameSettings.quit_button` makes the Quit row; `load_look` keys its rows |
| `test_words` required every table to hold every line | a table may hold some lines; the rest read in English |
| the Chinese table held 134 lines; one event's prose | every line of the English table, every event, the prologue and the opening narration |

`test_marked_language` shows the screens in a language whose lines are marked, and fails
on a word outside the marks.

### Breaking changes for anyone with work in progress

- `Calendar.date_string`, `Calendar.month_label`, `CourierCard.date_of` and
  `WarEconomy.good_label` are gone: `Calendar.date`, `Calendar.date_of_day`,
  `MapEconomy.good_label`, worded with `Words.text`.
- `ArmySystem.strength_grade`, `WarFront.compass_words`, `WorkshopSystem.rate_word` and
  `MapObjects.house_of` return messages.
- `DataRepository.key_words(pack)` takes whether to key the map pack's tables, not a folder.
- `Intel.wealth_word` returns a message; `GameRoot.quit_button` makes its row through
  `GameSettings.quit_button`.

## House purses — `GameState.houses` and `HouseContract`

**Date:** 2026-12-18. Issue #691, stage 1 (`docs/design/ECONOMY_SYSTEM.md` §4).

| Before | After |
|---|---|
| a house was a name with no state; the tax it did not pay the crown went nowhere | `GameState.houses`: family → `{purse, unpaid, memory, enemy_days, log}`, written by `HouseContract` (`scripts/kernel/house_contract.gd`, new) alone |
| `RealmEconomy.purses` split the tax by the house that controls the province | the tax is split by the house that holds each manor (`RealmEconomy.realm`'s `by_house`), each house's month under `houses`; the goods are split as before |
| gold paid for land or for the army's goods, and a raid's take, touched the player's purses alone | the other side is a house's purse: `HouseContract.pay_in`, `pay_out` |
| `MapManors.house_opinion` took the first member in the order of `state.council` and `state.characters`, which a load changes | `MapManors.house_voice` picks who speaks, in the order of the seats and the roles tables, then by id |

`SAVE_VERSION` stays: a save without `houses` is seeded on load (`HouseContract.ensure`).

### Breaking changes for anyone with work in progress

- `MapManors.house_voice(repo, state, family)` takes the repository, as `house_opinion` does.
- `RealmEconomy.purses`' `lord.tax` is the tax of the manors the crown's house holds, not of
  the provinces it controls, and `realm_share.tax` is the dues paid, not a flat share.
- `MANOR_SELL` is refused when the buying house's purse does not hold the price.

## The 3D map keys on the kernel revision; three map scripts split by job

**Date:** 2026-12-18. Issue #679, after PR #680.

| Before | After |
|---|---|
| the units layer, the army counters and the king's map snapshot hashed the state's tables every frame to see whether it changed | they work their key out once a kernel revision: `Map3DContext.per_revision` (the screen feeds `Kernel.revision`), `KingMapBridge.make(..., kernel_revision)`; a state with no kernel behind it is keyed on every read, as before |
| `Map3DContext.regiments()` worked the drawn units out on each call, several times a frame | once a revision, through `per_revision` |
| `Map3DView` kept the state, clock and day Callables itself | `Map3DFeed` (`scripts/map3d/map3d_feed.gd`, new) keeps what the screen hands in, the revision with them, and sets it on the context |
| `Map3DBattleGroups` held the walk into place: the lanes, the turn-walk-turn shape and its seconds | `Map3DBattleWalk` (`scripts/map3d/map3d_battle_walk.gd`, new); `Map3DBattleGroups` keeps sampling, building, syncing, placing and boxing the groups |
| `Map3DLayerUnits` checked the battle blocks' size for their signals, chose which pieces stand a scouting fan and looked up a piece's action clips | `Map3DBattleSignals.follow`, `Map3DUnitScout.wanted`, `Map3DUnitRig.play_piece` |

PR #680, #657 and #660 had put early returns on one line, removed blank lines and joined
statements to keep these files under their line bounds; they are written out again, and
the files got room under their bounds by the splits above.

### Breaking changes for anyone with work in progress

- `Map3DBattleGroups.lanes`, `eased`, `turn_share`, `walk_share`, `paced_s`, `walk_in_s`,
  `TURN_SHARE` and `FILE_OUT` are `Map3DBattleWalk`'s.
- `Map3DView.feed` takes a fourth Callable, the kernel's revision; `MapScreen.feed_from` passes it.
- Code that hands a map view a state edited outside the kernel, with the session's revision
  fed, sees the edit only on the next revision: feed such a state without one.

## House levies, summons and army pay — `HouseLevies`, `HouseSummons`, `ArmyPay`

**Date:** 2026-12-19. Issue #691, stage 2 (`docs/design/ECONOMY_SYSTEM.md` §5, §8 steps 1–4).

| Before | After |
|---|---|
| every regiment of the realm took the king's orders | a regiment belongs to the house that controls the province it was raised from, or to the crown (`state.regiments[code].house`); `HouseLevies` (`scripts/kernel/house_levies.gd`, new) alone writes `house`, `free_days`, `service` and moves them with the land both ways at the month's end |
| `ActionSystem.validate` checked an order's own rules only | `HouseLevies.order_refusal` runs first for every request naming `regiment` or `unit_codes`: a house regiment takes orders only while it serves; `ArmyGroups.eligible` lists only the king's |
| `MilitaryQuality.settle_month` paid every rostered man a month's wage from the treasury | `ArmyPay` (`scripts/kernel/army_pay.gd`, new) counts each regiment's days at home and in the field and who kept it (`pay_days`), and settles them at the month's end, floored once per payer, the crown's shortfall kept as `owed` / `owed_months` per regiment |
| a house had no men to give | `HouseSummons` (`scripts/kernel/house_summons.gd`, new): `HOUSE_SUMMON` rides an ordinary courier and is answered by the house's regard and the danger (`data/realm/summons_answers.csv`); `HOUSE_COUNTER` and `HOUSE_SEND_HOME` are new orders |
| letters were text | a letter may carry `actions` (`MissiveLog`), validated live through `ActionSystem.validate` and issued from the missive desk through the session, as the map panel's orders are |
| a house's log had no writer of its own | `HouseContract.log_line` is the one writer, and soldiers' pay is a line in it |

The month's end runs `ArmySystem.settle_month` (which pays) before `HouseLevies.settle_owners`, so a house pays for the days it kept a regiment that passes to the crown that night; in the day, `ArmyPay.step_day` runs before `HouseLevies.step_day` (`KERNEL_INTERNALS.md` §7). Three battle rules changed with this work (`GAME_RULES.md`, battles): a held column takes the longest shorter step its rows allow, a battle nobody attacks while someone withdraws ends after `battle_quiet_end_days`, and a column so let go is out of new contacts with those it left until it is apart from them.

`SAVE_VERSION` stays: a save without `house` on its regiments is seeded on load (`HouseLevies.ensure`), the regiments in the field counted as summoned that day.

### Breaking changes for anyone with work in progress

- An order to a house regiment that does not serve is refused (`order.refused.house_regiment`, `_late`, `going_home`); tests that order one put it in service first (`SuiteData.summoned`, through `fixture` on a session).
- `MilitaryQuality.settle_month` is gone; the month's wages are `ArmyPay.settle_month`'s result (`{crown, houses, owed}`) under the same `military_wages:<tick>` event.
- Made public: `HouseContract.foe_provinces`, `MissiveWriter.house_province`, `TownStores.nearest`; new `MapManors.controller_among` (`controller_of` delegates to it), `ArmyTasks.held_units`.
- `ArmyMarch.march_one` halves a refused step down to `battle_held_step_min_m` instead of holding the column whole.

## Per-language text 16 — the rooms and panels, and the I18N document as it stands

**Date:** 2026-12-19. Issue #596.

| Before | After |
|---|---|
| the recruitment panel's arms read the map pack's `unit_types` label as English; its targets glued `"Reinforce · "` to a regiment | `words.csv` mirrors `military/unit_types` (`map.unit_type.*`), read with `Words.data_line`; `ui.recruit.reinforce` with the regiment's code |
| the prisoner panel's Kind menu kept the scene's English entries | `PrisonerPanel.KINDS`, worded by `prisoner_terms.csv`'s labels, again on a language change (`reword()`) |
| `test_marked_language` read the cards and the court's tabs | also the war room, the ledger, the prisoner, report and recruitment panels, the pause menu, and 3D labels |
| I18N.md opened with the migration's progress and held a step-by-step inventory of the kernel's English | it states the current state; §10 lists the English the kernel may still write and why |

### Breaking changes for anyone with work in progress

- The prisoner panel's third kind reads "Release" (its `prisoner_terms.csv` label), not
  the scene's "Unconditional release".

## The flow's last two classes move to `scripts/app/`

**Date:** 2026-12-19. Issue #734 (the loose ends of #513 step 5).

| Before | After |
|---|---|
| `scripts/ui/boot_loads.gd`, `scripts/ui/user_dir_migration.gd` (layer 3), though only the flow starts them | `scripts/app/` (layer 4), with `GameRoot` |
| `MainMenu` asked `BootLoads.title_ready()` | the flow hands the title `world_ready` (`GameRoot._wire_title`); a title with none makes its map at once |
| the log opened with a status table of steps 1–14 from the first architecture branch | "How to read it": what the log keeps and where the rules live |

### Breaking changes for anyone with work in progress

- `BootLoads` and `UserDirMigration` are at `scripts/app/`; their class names are unchanged.
- A layer-3 script cannot name `BootLoads`: the title reads `MainMenu.world_ready`.

## Split 16 — `data_repository.gd`: the map pack's loading

**Date:** 2026-12-19. Issue #734, item 2 (the `MapPackLoader` of #595's design note).

`DataRepository` had grown back to 1,127 lines. Loading a map pack is its own job: it
clears what the last pack left and reads the new one's tables, bindings and manors.

| Before | After |
|---|---|
| `repo.load_map(id)` and its helpers (`_add_province`, `_add_province_border_loop`, `_add_border_loop`, `_with_polyline`, `_typed_cell`, `_id_list`) on `DataRepository` | `MapPackLoader.load_map(repo, id)` (static, `repo` first); the helpers are its privates (921 lines left in `DataRepository`, 214 in `MapPackLoader`) |
| `_register_table`, `_resolve_realm_slots` | public (`register_table`, `resolve_realm_slots`), since the loader calls them |

The move was made by a script (attached to #734): each moved function becomes static
with the repository first, each bare member gets `repo.`, the 16 callers in the kernel,
the map preview, tests and tools are rewritten, and it refuses a local named like a
member. `test_message_guard` treats `map_pack_loader.gd` as part of the loader.
`tools/state_golden.gd -- --days 20` prints the same hashes before and after.

### Breaking changes for anyone with work in progress

- `repo.load_map(id)` is `MapPackLoader.load_map(repo, id)`.
- `repo._register_table(...)` is `repo.register_table(...)`; `_resolve_realm_slots` is
  `resolve_realm_slots`.

## Split 17 — `game_shell.gd`: the battles, the day and the tools

**Date:** 2026-12-19. Issue #743.

`GameShell` had grown to 1,098 lines. Besides its own job (making and stacking the
overlays, switching screens, the bottom bar, the map view switches, audiences) it held
three others, which become components on the `ShellReports` pattern (Split 13): a
`RefCounted` with `host: GameShell`, made as a field of the shell.

| Component | Field | Lines | What it holds |
|---|---|---|---|
| `ShellBattles` | `battles` | 189 | the encounter and battle panels, prisoners, battle reports, a man's record |
| `ShellDay` | `day` | 176 | the waiting matter, the king's map, the clock's gate, the day's end, works, milestones, the month |
| `ShellTools` | `tools` | 296 | ledger, war room (door, leave prompt), missives (badge, seen), laws |

552 lines are left in `GameShell`. What the components need from it became public:
`pending_report`, `new_overlay`, `raise_overlays`, `sync_map_view`, `set_switch_rule`
and `pause_menu()` (moved down from `GameRoot`, since `ShellDay.time_may_run` reads it and
layer 3 does not name the flow). The move was made by a script attached to #743; every
caller in the flow, the screens, tests and tools is rewritten, with no shims.

### Breaking changes for anyone with work in progress

- Battle members are on `battles`, without the `battle` in their names:
  `_battle_encounter` → `battles.encounter`, `_show_battle_decision` →
  `battles.show_decision`, `open_battle_reports` → `battles.open_reports`,
  `_open_character_record` → `battles.open_character_record`, `_on_battle_order` →
  `battles.on_order`, and so on.
- `time_may_run`, `on_day_ended`, `on_day_stopped`, `announce_milestones`,
  `announce_month`, `works_progress`, `hold_clock_before_month_end`,
  `_announce_waiting_matter`, `_refresh_king_map` are on `day` (public, no underscore).
- `toggle_ledger`, `toggle_war_room`, `toggle_missives`, `toggle_laws`,
  `leave_war_room`, `refresh_missive_badge`, `open_missive_over_war_room`,
  `missive_board_shown`, `war_room_rect` and the `_fit_*` / `_on_*_show` handlers are on
  `tools`.
- `_pending_report`, `__new_overlay`, `_raise_overlays`, `_sync_map_view` are public
  without the underscore.

## The 3D map starts every clip through `Map3DAnimator`

**Date:** 2026-12-19. Issue #740 (part 1 of #739).

The map's figures were put into clips in about twenty places across thirteen scripts,
each with its own `AnimationPlayer.play` / `seek` / `stop`. What a figure does is now
started in one static class, `Map3DAnimator` (`scripts/map3d/`, layer 2), so #739's
situation table has one seam to drive:

| Before | After |
|---|---|
| `Map3DUnits.clip_named(anim, action)` | `Map3DAnimator.clip_named(anim, action)` |
| `Map3DUnitRig.play(anims, action, blend_s, code, chain)` | `Map3DAnimator.act(...)`, same arguments; `Map3DUnitRig.play_piece` calls it |
| `anim.play(clip, blend)` | `Map3DAnimator.play(anim, clip, blend)` |
| `anim.play(clip, blend)` then `anim.seek(t, true)` | `Map3DAnimator.play_at(anim, clip, blend, t)` |
| `anim.play(clip, blend)` then `anim.seek(share * length, true)` | `Map3DAnimator.play_from(anim, clip, blend, share)` |
| `Map3DPivotProvider.seek`'s play, seek and stop | `Map3DAnimator.pose(anim, clip, time_s)` |

Callers still decide when a figure changes clip; blends, seeks and fallbacks are
unchanged, so nothing plays differently. A figure's pace (`speed_scale`) stays with the
clock and the gait. `tests/map3d/test_map3d_animator.gd` scans `scripts/map3d/` and fails
on a player's `play`, `seek` or `stop` anywhere but the animator. The war room's figures
(`scripts/war_room/`) are not in this move. The rewrite was made by a script attached
to #740.

### Breaking changes for anyone with work in progress

- `Map3DUnits.clip_named` is `Map3DAnimator.clip_named`; `Map3DUnitRig.play` is
  `Map3DAnimator.act`.
- A new `anim.play(...)` in `scripts/map3d/` fails the guard: call `Map3DAnimator`.

## The 3D map's figures pick their clip from `map3d_animation.csv`

**Date:** 2026-12-19. Issue #741 (part 2 of #739).

Which clip a regiment's figures played was decided in code in several places:
`Map3DUnitRig.action_for` (MARCH, then the stance's `stand_clip`, then GARRISON or STANDBY),
`Map3DBattleSignals.action_for`'s whitelist of battle actions, the battle groups' and the
duel's step-or-halt, the volleys' loose-or-aim, and the struck and fallen figures' clip
kinds, each with its blend written in code. Now:

- **Situations.** `Map3DSituations` (layer 2) lists every situation code and holds the
  resolvers: `regiment` (walking, the battle projection's action, the stance, the
  order), `figure` (a battle figure stepping or halted), `volley`; a struck or fallen
  figure is in `arrow_struck` or `fallen`.
- **The table.** `data/screens/map3d/map3d_animation.csv` (situation, arm, action,
  priority, blend_s), read once into `DataRepository.map3d_animation`.
  `Map3DAnimator.pick(rows, situations, arm)` takes the row of highest priority, the arm's
  own before `all`; `row_of` reads one situation's.
- **The guard.** `tests/map3d/test_map3d_animation_table.gd`: every required situation
  has an `all` row, every row is a situation a resolver emits, and every action is a clip
  a model carries or a clip kind its art lists.

Rows reproduce the old choices and blends exactly. `battle_stances.csv` loses
`stand_clip`: Hold's DEFEND is the `stance_hold` row. The duel's strikes, replies and
their timing stay with its schedule (`Map3DDuel`). Who strikes and whether a blow is
blocked are schedule logic, the `hit` share is already in `balance.csv`, and each clip's
contact timing is tied to its kind. The king, the couriers, the commander rider, the
rally and the turn are #742.

### Breaking changes for anyone with work in progress

- `Map3DUnitRig.action_for` is gone: `Map3DAnimator.pick(repo.map3d_animation,
  Map3DSituations.regiment(...))`.
- `Map3DBattleSignals.action_for(code, fallback)` is `action_of(code)`: the projection's
  raw action, "" outside a battle.
- `battle_stances.csv` has no `stand_clip` column, and `repo.battle_stances[...]` no
  `stand_clip` key.
- `Map3DBattleGroups.pace_walk` takes the rows first; `Map3DDuelDriver.fall` and the
  volleys read `tune["rows"]` (`tune_of` puts them there). A hand-built tune passes
  `"rows": repo.map3d_animation`.

## The rest of the 3D map's figures pick their clip from the table

**Date:** 2026-12-19. Issue #742 (part 3 of #739).

The figures #741 left out now read `map3d_animation.csv` as well. Each one below gets
situations in `Map3DSituations` and rows in the table:

| Figure | Situations | Was |
|---|---|---|
| the king (`Map3DKing`) | `king_riding`, `king_commanding`, `king_observing`, `king_standing` (`Map3DSituations.king`) | `Map3DKing.action_for`, its `blend_s` export |
| a courier (`Map3DLayerCouriers`) | `courier_galloping`, `courier_waiting` (`Map3DSituations.courier`) | `Map3DLayerCouriers.action_for`, `GALLOP` / `IDLE`, the units layer's blend |
| a mounted commander (`Map3DCommanderRider`) | `commander_gallop`, `commander_walk`, `commander_fighting`, `commander_standing` (`Map3DSituations.commander`) | `Map3DCommanderRider.clip_for`, `WALK`, the units layer's blend |
| a rallying man, a beaten unit leaving | `rally_closing`, `leaving_field` | `"MARCH"` and 0.15 in `Map3DRally` |
| a battle figure's turn ending | `turn_walking_off`, `turn_settled` (`Map3DSituations.turn_end`) | `Map3DUnitTurn._release`'s MARCH / GARRISON, its blend from `map3d_battle_pivot_blend_s` |
| a ghost piece, a battle's herald and standard-bearer | `ghost_standing`, `signal_herald`, `signal_standard` | `STANDBY`, `"IDLE"` / `"GARRISON"` in code |
| a duellist's guard, a chain's guard, a figure let go | `duel_guard`, `chain_guard`, `figure_released` | `"GARRISON"` with 0.15, 0.25 or 0.2 in `Map3DDuelDriver`, `Map3DClipChain` and `Map3DVolleys` |

Rows reproduce the old choices and blends. `map3d_battle_pivot_blend_s` stays: it times
the bone ease into a turn, which is a pose and not a clip. Settling out of the turn is the
`turn_settled` row. The guard test now looks for each action among every figure the map
draws (`scenes/models/units`, `characters`, `signals`), not only the army's models.

Three things still name a clip in code, and stay. A duel's strike and reply (#741). A
chain's strike blend, because its clips are the art's list and their timing is the
chain's. A clip read to measure something, not to choose it: a MARCH's length for a
stride, the pose solvers' sampled clips, or an "is it marching" check.

### Breaking changes for anyone with work in progress

- `Map3DKing.action_for(moving)` is `row_for(moving)` (a row), and its `blend_s` export is
  gone.
- `Map3DLayerUnits.blend_s` (the export) is gone: every piece plays at its row's blend.
- `Map3DLayerCouriers.action_for`, `GALLOP` and `IDLE` are gone: `Map3DSituations.courier`.
- `Map3DCommanderRider.clip_for` and `WALK` are gone: `Map3DSituations.commander`. Its
  `_gait` and `_clip_s` take situation codes.
- `Map3DClipChain.start(anim, action, chain, code, index, blend_s)` takes the chain
  dictionary, which carries its `guard` row. `Map3DVolleys._hand_back` takes the rows.
- `Map3DUnitTurn._release` takes the rows in place of a blend.

## Drawn text goes through `DrawText`, and the language guard reads it

**Date:** 2026-12-19. Issue #729 (part of #596).

The language guard (`test_marked_language`) could read a control's text and a 3D label,
but not text a view draws itself. 54 calls in 21 scripts drew it directly
(`draw_string`, `draw_string_outline`, `draw_char`, a font's own `draw_string`). Each
now calls `DrawText` (`scripts/common/draw/draw_text.gd`, layer 1), whose functions take
the canvas item (or the font and its RID) and then the engine call's own arguments.
While a test sets `DrawText.listening`, the strings drawn are kept in `DrawText.heard`.
Lettering laid out glyph by glyph (`MapLettering.draw_tracked`, the war room's river
names) passes its whole word to `DrawText.note`. The two static vars are listed as
instruments in `test_static_state`.

`tests/ui/test_drawn_text.gd` refuses a direct draw of text under `scripts/`. The guard
now also opens an event in the audience window, a man's record, the missive board over
the war room and a battle's encounter and panel. It reads the strings drawn there, and
treats the story's prose as its own documents'. It found no new offence.

### Breaking changes for anyone with work in progress

- A view that draws text calls `DrawText.line` / `halo` / `glyph` / `glyph_halo` /
  `on_item` / `halo_on_item` in place of the engine's draw (the arguments after the
  canvas item are unchanged); a direct call fails `test_drawn_text`.

## Credit and diplomacy — `CrownLoans`, `ForeignCourts`, `RealmCards`

**Date:** 2026-12-20. Issue #691, stage 3 (`docs/design/ECONOMY_SYSTEM.md` §6, §7, §8 step 5).

| Before | After |
|---|---|
| the crown had no way to borrow | `CrownLoans` (`scripts/kernel/crown_loans.gd`, new) alone writes `GameState.loans` and `loan_next_id`: `LOAN_BORROW` from a house, the guilds or a foreign realm, answered at once; `LOAN_REPAY`; at the month's end, before the ministers' salaries, the lender's letters, payment or default, the security taken or a town's revenue (its whole month of tax, security kind code `tariff`) paid down, and the chaplain's frown at debt |
| a foreign realm's stance was the pack's, read by `Intel.stance_of(repo, kingdom)` | `ForeignCourts` (`scripts/kernel/foreign_courts.gd`, new) alone writes `GameState.realms`: each realm's standing and the band it shows (`data/realm/standing_bands.csv`, new), the lock after its host crosses (`step_day`, in `DAILY_ECONOMY`), trade drift, gifts (`REALM_GIFT`), tribute (`TRIBUTE_SET`, paid after the men's pay), plots and the treasury's refill (`settle_month`); `Intel.stance_of(repo, state, kingdom)` reads the band |
| tolls on a route were the same whoever bought | `MarketSystem.routes` scales a route's toll by the buyer realm's band (`ForeignCourts.toll_permille`) |
| every enemy host crossed on its `appear_day` | `EnemyAi` asks `ForeignCourts.keeps_home`: a host whose `raid_hosts.csv` `stays_if_flag` is set, or a reserve whose realm has had three months of full tribute, stays assembled for good, its columns at its assembly point; its mind records `kept_home` |
| the houses gave dues only | `HouseContract.ask_aid` (`AID_ASK`): the aid by custom, once a reign per occasion (`GameState.aids_asked`), or outside custom at a cost in memory |
| a kingdom had no page | `RealmCards` (`scripts/kernel/realm_cards.gd`, new): a foreign realm's page (standing and its orders) and the crown's own credit page, opened from a province card's `stance` field (`MapDetailPanel.show_realm`); the house page shows what the crown owes it with [Borrow] and [Repay] |

`SAVE_VERSION` stays: a save without `loans` or `aids_asked` owes nothing and has asked nothing; a save without `realms` is seeded from the pack's stances on load (`ForeignCourts.ensure`, from `Kernel`); a raider host already in the realm sets its realm's lock on the next day stepped (`ForeignCourts.step_day`).

### Breaking changes for anyone with work in progress

- `Intel.stance_of` takes the state: `Intel.stance_of(repo, state, kingdom)`. With `null` it answers the pack's stance.
- `MarketSystem.routes`' `toll` reads the buyer realm's band: none from an Enemy, so the foray ends the raider's tolls.
- `EnemyAi` reads `ForeignCourts.keeps_home` on a host's day; `EnemyAi.row_of` (was `_row_of`) and `MapCards.signed` (was `__signed`) are public.
- Bands Rival and Friendly are new stances: `Forage` counts their land as grey.

## `Map3DView`'s methods are no longer pinned

**Date:** 2026-12-20. Issue #770 (step 0 of the 3D map's structural cleanup).

`tests/map3d/test_map3d_api.gd` pinned every name and argument count of `Map3DView`
that the screens, tools and tests used, and required that a name moved into a layer
leave a forwarder of the same shape on the view. That rule is the opposite of the split
rule in #595 (no forwarders; every caller is rewritten in the same PR), and it is why the
view grew to 123 methods and 16 constant aliases. The method table and its test are
removed; the test keeps the view's seven signals and its entry points' behaviour on a
bare fixture world. A moved name is now found by the compiler at its typed callers;
the few untyped ones (the order menus' string calls) are replaced with typed access in
step 1.

### Breaking changes for anyone with work in progress

None: nothing is removed from the view in this step.

## The 3D map is one display module; `Map3DView` stops being a hub

**Date:** 2026-12-20. Issue #770 (step 1).

`Map3DView` forwarded about a hundred one-line methods to its parts. The parts
(Input, Picker, Selection, RouteEdit, the HUD pieces, the supply lines) held the
view and called back through it to reach one another, so any part could reach and
change any other and nothing showed who depended on whom. The order menus drove
both map views with `call` / `set` / `has_method` by name. The rule that replaces
this is `docs/architecture/MAP3D.md`; `tests/map3d/test_map3d_structure.gd`
guards it.

- **Owners.** `Map3DSelection` owns the selection, the drag box and what glows,
  and takes the clicks that change them; it has its own signals, which the view
  relays. `Map3DAim` (new) owns the order being aimed and the supply pick, one
  per map view. `Map3DDisplayMode` (new) owns whether the regiments show, symbols
  or figures, and the ground's theme. DEV MODE stays `Map3DContext.dev`.
- **Wiring.** Each part gets the owners it reads at `bind`; no part holds the
  view. The HUD's pieces read theirs through `Map3DHudSources`. `Map3DHud` has
  typed getters for its pieces; `Map3DHudArmies.unit_rects()` answers the
  regiments' click boxes and `stack_toggled` says a stack opened or shut.
- **The two views.** `Map3DOrderView` (new) is the base of `Map3DView` and
  `WarRoomView`: the shared signals, `aim`, and the methods the order menus call.
- **The view** keeps its signals, loading, `_process` and the screens' commands
  (listed in `MAP3D.md`); its parts are private.

### Breaking changes for anyone with work in progress

| Was | Now |
|---|---|
| `Map3DView.PRIORITY_*`, `SELECTED_RING_ALWAYS_M`, `CLICK_SLOP`, `TOOLTIP_OFFSET`, `FIELD_MAP_M_PER_TEXEL` | `Map3DPriority.*`, `Map3DLayerSettlements.`, `Map3DInput.`, `Map3DPicker.`, `Map3DLayerThemes.` |
| `view.aiming`, `aim_code`, `aim_dest`, `aim_waypoints`, `aim_group`, `supply_pick`, `supply_town`, `supply_preview` (both views) | `view.aim.aiming`, `.code`, `.dest`, `.waypoints`, `.group`, `.supply_towns`, `.supply_town`, `.supply_road` (`Map3DAim`) |
| `WarRoomView.position_of` read by the menu by name; `hover_cleared` emitted by the menu | `Map3DOrderView.believed_position`, `confirm_opened` |
| `ArmyOrderMenu.follow(map: Node)`, `SpyOrderMenu.follow(map: Node, …)`, `MapDetailPanel.follow(map: Control)`, `CountryPanel.follow(map: Control)` | typed: `Map3DOrderView`, `Map3DOrderView`, `Map3DView`, `Map3DView` |
| `view.unit_symbol_mode`, `military()`, `manor_theme()`, `heat_on()` | `Map3DDisplayMode.symbols`, `.military`, `.theme`, `.heat_on()` |
| `Map3DLayerThemes.set_theme`, `theme()`, `heat_on()` | the layer reads its `mode` (`Map3DDisplayMode`); the view's `set_manor_theme` sets it |
| `view.box_rect`, `box_add`, `lit_armies()`, `toggle_at`, `select_box`, `select_at`, `right_click`, `refresh_hud()` | `Map3DSelection.box_rect`, `.box_add`, `.lit()`, `.toggle_at`, `.select_box`, `.select_at`, `.right_click`, its `lit_changed` signal |
| `view.unit_rects()`, `army_markers()`, `route_ends()`, `manor_badges()`, `landmark_marks()`, `label_entries()`, `heat_legend_*()`, `compass_rect()` | `Map3DHud.armies().unit_rects()` / `.markers()` / `.route_ends()`, `.badges().badges()`, `.landmarks().marks()`, `.labels().entries()`, `.heat_legend()`, `.compass_rect()` |
| `view.unit_positions()`, `unit_has_piece`, `unit_count`, `unit_moves`, `courier_rects`, `courier_positions`, `king_rect`, `select_king`, `king_entry` | `Map3DLayerUnits.drawn_positions()`, `.has_piece`, `.drawn_count`, `.moves`; `Map3DLayerCouriers.screen_rects` / `.shown_positions`; `Map3DKing.screen_rect`, `.selected`, `Map3DKing.entry` |
| `view.target()`, `distance()`, `yaw()`, `ground_at`, `metres_per_pixel`, `pick_reach_px`, `water_normals`, `map_unit()`, `map_units_per_metre()` | `view.context().target` … ; `Map3DGeometry.map_unit(repo.map_info, ctx.meta)` |
| `view.hover_pick`, `hovered_kingdom`, `hover_tooltip`, `tooltip_rect`, `request_hover`, `clear_hover`, `kingdom_of_pick` | `Map3DPicker` (the view's `_picker` in tests) |
| `view.line_mesh`, `camera()`, `cloud_count()`, `sea_material()`, `river_material()`, `cell_lut()`, `bridges()`, `marker_counts()`, `world()`, `viewport()`, `notice()`, `component(key)`, `selected_province()` … | the part itself: in tests and tools `view._lines`, `view._rig`, `view._clouds`, `view._roads`, `view._world`, `view._selection.province` …; scripts never reach the parts |
| `Map3DPicker.bind`, `Map3DSelection.bind`, `Map3DInput.bind`, `Map3DRouteEdit.bind` / `control_points`, `Map3DSupplyLines.bind`, `Map3DHud.bind`, `Map3DHudPiece.view` | each takes the owners it reads (see the signatures); `Map3DRouteEdit` says `bent` |
| a test stand-in for the order map (a bare `Node` with the old names) | extends `tests/ui/fake_order_map.gd` (a `Map3DOrderView`) |

## The units layer and the duel driver split by job, each part owning its state

**Date:** 2026-12-20. Issue #770 (step 2).

`map3d_layer_units.gd` (487 lines) built the pieces, walked them, picked their clips
and kept their boxes in one class over one set of dictionaries. `map3d_duel_driver.gd`
(517) paired the duellists, stepped them, ran each pair's turns and kept the fallen.
Both now split by job under `MAP3D.md`'s rule: each part owns its state and another
part changes it only through its methods. Behaviour is unchanged. The pieces and
figures themselves are still dictionaries written by several parts, which is step 3.

| Was | Now |
|---|---|
| `Map3DLayerUnits._pieces`, `_live`, `_roster_was`, `_same_state`, `_leaving`, `_piece_of`, `_part`, `_drop`, `_build`, `_roster`, `_roster_key` | `Map3DUnitBuild.pieces`, `.live`, `.roster_was`, `.same_state`, `.leaving`, `.piece_of(ctx, code)`, `.part(ctx, code)`, `.drop`, `.build(ctx, …)`, `._cut(ctx)`, `Map3DUnitBuild.roster_key(ctx)`; signals `piece_ready`, `dropped` |
| `Map3DLayerUnits._shown_xz`, `_track`, `_want_yaw`, `_yaw`, `_days`, `_day_of`, `_target_xz` | `Map3DUnitWalk` (`put`, `position_of`, `has_position`, `yaw_of`, `wanted_yaw_of`, `has_day`, `day_of`, `reset`, `forget`, `Map3DUnitWalk.target_xz(ctx, reg)`) |
| `Map3DLayerUnits._settle`, the clip choice in `_sync_action` | `Map3DUnitAction.settle`, `.sync`, `Map3DUnitAction.play` |
| `Map3DDuelDriver.step_rate`, `hand_back`, `_claim`, `_guard`, `_release`, `_pace`, `_aim`, `_start`, `_length` | `Map3DDuelPace.step_rate`, `.hand_back`, `.claim`, `.guard`, `.release`, `.pace`, `.aim`, `.start`, `.length` |
| `Map3DDuelDriver._begin`, `_advance` | `Map3DDuelBout.begin`, `.advance(…, impacts, bursts, swings)` |
| `Map3DDuelDriver._bodies`, `_losses`, `_fade`, `_wait_for_bodies` | `Map3DDuelDriver.falls` (`Map3DDuelFalls`: `plan`, `fall`, `fade`, `wait_for_bodies`); the driver's `plan_falls` and `fall` stay its commands |
| the pairing inside `Map3DDuelDriver.run` | `Map3DDuelPairing.pair_up(battles, pairs, scrum, due, tune)` |

## The 3D map's screen footprints are typed records

**Date:** 2026-12-20. Issue #770 (step 3a).

What the HUD and the drawing parts hand the picker, the selection's box and one another
about their place on screen were dictionaries a reader had to know the keys of. Each is
now a class with typed fields, built where it is made and read by field. Picks and
selection entries keep their shape: it is the kernel's map-object reference and card
shape, shared with `MapObjects`, `MapCards` and the ledger.

| Was | Now |
|---|---|
| `ArmyCounters.layout` → `{code, pos, size, text, font_px, rect, icon, count, glyph, piece, color, naval, royal}` | `ArmyCounter` (extends `ArmyMark`, `scripts/common/draw/`); `ArmyCounters.draw` takes them |
| `Map3DUnitSymbols.marker` → `{code, codes, cards, pos, anchor, arm, frame, royal, ink, symbol_rect, rect}` | `Map3DSymbolMarker` (extends `ArmyMark`) |
| `Map3DHudArmies.route_ends()` → `{code, pos}` | `ArmyMark` |
| `Map3DPicker.army_pick(m: Dictionary)` | `army_pick(m: ArmyMark)` |
| `ManorBadges.place(repo, [{cell, burg, good, units, center}], …)` → the same dictionaries with `text, badge, label, ring, texture, glyph, rect` | `ManorBadge` in and out (`has_label` in place of a null `label`); `ManorBadges.draw` takes them |
| `Map3DHudLandmarks.marks()` → `{cell, kind, pos, rect, text}` | `Map3DLandmarkMark` |
| `Map3DLayerCouriers.screen_rects()` → `id -> {rect, counter, lead, waiting}` | `id -> Map3DCourierBox` |

## The graphics tier leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4a).

The first of the context's groups to come out, by what `docs/architecture/MAP3D.md`
says a part is given: the 15 parts whose look or cost follows the graphics tier now get
a `Map3DQualityView` at `bind` / `build` (unset: high's, today's look); the rest no longer
reach it.

| Was | Now |
|---|---|
| `Map3DContext.quality`, `q()`, `render_scale()`, `line_step()`, `road_step()`, `river_step()` | `Map3DQualityView.row`, `.q()`, `.render_scale()`, `.line_step()`, `.road_step()`, `.river_step()`; the context keeps `qual` for its own pixel scale |
| `bind(ctx, …)` / `build(ctx, …)` of the borders, roads, rivers, themes, sward, trees, houses, dust, units, selection and supply lines | each takes a trailing `p_qual: Map3DQualityView = null` |
| `Map3DEnvironment.follow_camera(repo, sky, sun, ctx)`, `Map3DLayerBake.build_layers(ctx, scene_path, …)` | `follow_camera(repo, sky, sun, ctx, qual)`, `build_layers(ctx, qual, scene_path, …)` |
| `Map3DSupplyLines.world(ctx, route)`, `road_of`, `roads_world`, `lines_world(ctx, shown)`; `Map3DLayerRivers.arrays_for(ctx, dir)`; `Map3DLayerRoads.plan_for(ctx, courses)`; `Map3DUnitCamps.sync(layer, ctx, code, …)` | each takes the step it resamples at: `world(ctx, route, step)`, `lines_world(ctx, step, shown)`, `arrays_for(ctx, dir, step)`, `plan_for(ctx, courses, step)`, `sync(layer, ctx, road_step, code, …)` |

## The game leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4b).

The second group: the live state, the clock, the day's share, the revision, DEV MODE and
what the map may see of the regiments are `Map3DGameView`. The 35 parts that draw the game
get it at `bind` / `build`, or as an argument right after the context; the others no longer
reach it. The context assembles it (`ctx.game`): the view, the feed and the preview fill it.

| Was | Now |
|---|---|
| `Map3DContext.state_fn`, `clock_fn`, `day_fn`, `revision_fn`, `dev`, `state()`, `clock_speed()`, `day_share()`, `per_revision()`, `regiments()`, `fogged()`, `ghosts()`, `couriers()` | the same on `Map3DGameView`; `ctx.game` holds the view's |
| `bind(ctx, …)` / `build(ctx, …)` of the units, king, couriers, dust, clouds, precipitation, weather, borders, themes, houses, national flags, picker, selection, supply lines and broken supply lines | each takes `p_game: Map3DGameView` right after the context |
| `Map3DHudSources.new(mode, units, selection, couriers, aim)` | `…, aim, game)`; the HUD pieces read `src.game` |
| `Map3DInput.bind(…, units)`, `Map3DRouteEdit.bind(aim, units, rig)` | `…, units, game)`, `bind(aim, units, rig, game)` |
| `Map3DBattleGroups.sample(ctx, code)`, `Map3DDuelDriver.gather(ctx, pieces)` / `step(ctx, pieces, …)`, `Map3DDuelScrum.line_back(ctx, battle, code)`, `Map3DRouteEdit.control_points(aim, ctx, units, …)`, `Map3DSupplyLines.roads_world` / `lines_world` / `to_piece(ctx, …)`, `Map3DUnitBuild.roster_key` / `recut` / `piece_of` / `part` / `_cut(ctx, …)`, `Map3DUnitWalk.target_xz` / `day_of` / `walking` / `seat` / `step_piece` / `turn_piece(ctx, …)`, `Map3DUnitAction.sync(ctx, …)`, `Map3DUnitCamps.sync(layer, ctx, …)`, `Map3DVolleys.step` / `shots_of(ctx, …)` | each takes the game right after the context: `sample(ctx, game, code)`, … |

## The camera leaves `Map3DContext`

**Date:** 2026-12-20. Issue #770 (step 4c).

The last group: the camera, the SubViewport, the view's size, the rig's pose and what the
camera makes of the ground and the settlements on screen are `Map3DCameraView`. The 42
parts that read the camera get it at `bind` / `build` (the HUD pieces through
`Map3DHudSources.cam`), or right after the context in a helper. What `Map3DContext` holds
now is the ground, and it assembles the three views (`qual`, `game`, `cam`); see
`docs/architecture/MAP3D.md`, "What a part is given".

| Was | Now |
|---|---|
| `Map3DContext.camera`, `viewport`, `view_size`, `target`, `distance`, `yaw`, `sea_natural`, `camera_moved`, `window_scale_fn`, `window_scale()`, `viewport_px_scale()`, `project()`, `ground_at()`, `metres_per_pixel()`, `px_per_dist()`, `projected_settlements()`, `settlement_rects()`, `pick_reach_px()` | the same on `Map3DCameraView`; `ctx.cam` holds the view's |
| `bind(ctx, …)` / `build(ctx, …)` of the camera rig, the units, king, couriers, dust, clouds, precipitation, weather, wind, sward, trees, houses, aprons, lines, settlements, picker and selection | each takes `p_cam: Map3DCameraView` right after the context (before the game, where both) |
| `Map3DHudSources.new(…, game)` | `…, game, cam)`; a HUD piece's `cam` |
| `Map3DBattleGroups.place(ctx, piece, …)` / `boxes(ctx, piece)`, `Map3DEnvironment.follow_camera(repo, sky, sun, ctx, qual)`, `Map3DUnitWalk.seat(ctx, game, …)`, `Map3DDuelDriver.step(ctx, game, …)`, `Map3DVolleys.step` / `shots_of(ctx, game, …)` | each takes the camera right after the context |

## The shell knows its screen's type: `ReignScreen`

**Date:** 2026-12-21. Issue #787.

`GameShell.current_screen` was a bare `Node`, and the shell, `GameRoot`, the table's landing
and the war room screen found out what it was by asking for method names (27
`has_method("map3d_view")`, `has_method("map_panel")`, …). The two screens that answered,
`CourtScreen` and `ConversationScene`, now extend the abstract `ReignScreen`, which holds the
code they had in two copies and declares what the shell needs from either. The shell asks
`reign_screen()`; the MANORS switch, which only the court has, is called as `CourtScreen`.
How classes call each other is in `CLAUDE.md`, "Code architecture".

| Was | Now |
|---|---|
| `GameShell.current_screen: Node` | `current_screen: Control`; `GameShell.reign_screen() -> ReignScreen` (null on the title) |
| `current_screen.has_method("map3d_view")` / `"map_panel"` / `"left_column"` / `"top_bar"` / `"council_handle"` / `"military_panel"` / `"set_military_view"` / `"set_map3d_view"` / `"set_map3d_theme"`, then the call | `reign_screen()`, then the typed call |
| `current_screen.has_method("set_manor_view")` | `current_screen is CourtScreen` |
| `session`, `_map3d`, `_map3d_theme`, `_map3d_military`, `_military`, `_military_view`, `set_military_view`, `set_map3d_view`, `set_map3d_theme`, `map3d_view`, `military_panel` on `CourtScreen` and on `ConversationScene` | once, on `ReignScreen` |
| `TableLanding.play(root, screen: Control, …)` | `screen: ReignScreen` |
| a stand-in screen in a test, a `Control` with `map3d_view()` | a `ReignScreen` |
