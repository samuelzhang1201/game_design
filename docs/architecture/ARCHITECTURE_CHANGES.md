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
| 1 | Cut the 3D map off the body layer; delete the 3D candidate renderer and the royal proof chain | done, awaiting local test run |
| 2 | Delete the engine body layer, its candidate functions and their tests | planned |
| 3 | Delete the body fields from the save format and the body-only data tables / balance keys | planned |
| 4 | Update the nested `CLAUDE.md` files and topic guides | planned |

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
