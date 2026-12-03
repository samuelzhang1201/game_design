# Architecture changes

The running log of the architecture cleanup that started on 2026-12-03. Every step
records what structure was **removed**, what was **moved** and **where to**, which
files changed, and what to run. Read this before working in `scripts/engine/` or on the
3D map's unit pieces: when an older guide, spec or comment still names a class listed
here as removed, this log wins.

Owner of the decisions: the architecture lead (Tommy). Each step is one PR.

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

## Status

| Step | What | Status |
| --- | --- | --- |
| 1 | Cut the 3D map off the body layer; delete the 3D candidate renderer and the royal proof chain | committed (branch `claude/arch-step1-map3d-off-body-layer`); GUT not run |
| 2 | Delete the engine body layer, its candidate functions and their tests | written to the working tree; import parses clean; GUT not run |
| 3 | Delete the body fields and markers from the save format, the day transaction and the tick guard; the body-only data tables and balance keys | written to the working tree; GUT not run |
| 4 | Update the nested `CLAUDE.md` files and topic guides; delete the bearer leftovers | written to the working tree; GUT not run |

---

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
| `scripts/map3d/map3d_unit_standard.gd` (`Map3DUnitStandard`), `scripts/map3d/map3d_standard_bearer.gd` (`Map3DStandardBearer`) | dead since the owner's 2026-11-23 ruling; kept only because the royal carrier's source gate pinned them. With the gate gone (step 1) nothing references them |

### Changed

- `scripts/engine/CLAUDE.md` — the opening line adds "nothing finer than the regiment (invariant 12)".
- `guide/battle_and_ai.md`, `guide/siege.md`, `scripts/map3d/CLAUDE.md`, `scripts/map3d/guide/pivots.md`, `scripts/map3d/guide/national_flags.md` — single mentions of removed classes reworded (`Map3DCandidateGait.policy` → `Map3DLocomotionPolicy.policy`).
- `tools/units3d/certify_locomotion.py` — comments no longer point at `BodyMotion` as the live reference; the arithmetic is unchanged.

### Not touched

Specs and plans under `docs/superpowers/` and reviews under `docs/reviews/` keep their
history; where they name a removed class, this log is the current word.

