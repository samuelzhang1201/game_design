# Battle phase to the view + commander on the left (PR 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each unit in a battle reads as FORMING / STANDOFF / FIGHT, and its mounted commander always stands beside the left end of its first rank, never between the lines or in the crowd.

**Architecture:** One pure engine function, `BattlePresentation.unit_phase`, derives the phase from `BattleGroups.standing_off` and the battle's round journal (`report_events`). `Map3DCommanderRider` calls it with `_ctx.state()` (as it already calls `BattleSystem.battle_of`) instead of testing `rounds > 0`, and places him with one rule in every battle phase.

**Tech Stack:** Godot 4.7, GDScript, GUT.

**Spec:** `docs/superpowers/specs/2026-12-03-battle-standoff-and-lanes-design.md` § "2. View: commander on the left + phase (PR 2)".

## Global Constraints

- `scripts/map3d/` never reads `Game`; engine code is pure `RefCounted`, no wall clock (root invariants 2, 3).
- Royal-carrier pins (`Map3DRoyalCarrierSource._SOURCES`): `map3d_context.gd`, `map3d_battle_groups.gd`, `map3d_layer_units.gd`, `map3d_units.gd`, `map3d_formation.gd` are NOT edited. `map3d_commander_rider.gd` is not pinned.
- Design values in `data/`; a removed rule removes its balance key (`map3d_commander_standoff_share`; `map3d_commander_rear_back` once unused).
- Per-unit melee lanes are PR 3 — not built here.

## Rulings (builder's, for the owner)

1. **Fight test.** `fight` = clear of the stand-off AND the battle's journal has a `round` event listing the unit in `att`/`def`. A battle with `rounds > 0` and no round event in its journal (an older save, a path that journals none) counts every clear unit as fighting (the old `rounds > 0` view).
2. **Interim fight anchor (no lanes yet).** In the fight he stands beside the left end of the REAR rank of his unit's SAVED block (its saved points drawn in, `stand_xz`), outside the left file by `map3d_commander_rear_gap`; forming and standing off, beside the left end of its first rank. He moves only when the saved points move (the engine's closing), never with the men's mean step (`fighting_step` and `map3d_commander_rear_back` go). Bracketed in the real window against "first rank in the fight too": there his COMMAND banner sweep lay over the melee and read as "commander in the fight" (independent critic); the rear rank keeps it over his own line and matches the owner's 2026-11-27 ruling (左边靠后).
3. **Through the context.** The rider reads the phase as `BattlePresentation.unit_phase(_repo, _ctx.state(), battle, _code)`: no new `Map3DContext` method, because that file is pinned.
4. **Scope.** The duel driver's and volleys' battle-level `rounds > 0` stay (per-unit fighting figures are PR 3's lanes).

## Review Focus

- A late reinforcement in a battle already fighting: its commander stays on its line (`standoff`) until a round lists it.
- A town battle (no stand-off) keeps the old view: `fight` iff `rounds > 0`.
- A unit not in any battle (`battle_of` empty): never `fight`.
- Out of the battle the commander returns ahead of his block (march/stand rule unchanged).
- A loaded old save with `rounds > 0` and no `formed_day`: fighting at once.

---

### Task 1: `BattlePresentation.unit_phase`

**Files:**
- Modify: `scripts/engine/battle_presentation.gd`
- Test: `tests/engine/test_battle_unit_phase.gd` (new)

**Interfaces:**
- Produces: `static func unit_phase(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> String` returning `"forming"`, `"standoff"` or `"fight"`.

- [ ] **Step 1: Write the failing test** (`SuiteData.with_standoff()`; `battle_standoff_days` = 2 hand-set) — a hand-built field battle dict:
  - no `formed_day[code]` → `"forming"`;
  - `formed_day[code] = today - 1` → `"standoff"`; `= today - 2` and `rounds` 0 → `"standoff"`;
  - `= today - 2`, `rounds` 1, `report_events` `[{kind: "round", att: [code], def: [...]}]` → `"fight"`;
  - same but the round lists only other units (a newcomer) → `"standoff"`;
  - `rounds` 1, no round event, clear → `"fight"` (old save);
  - a town battle (`town` set), `rounds` 0 → `"standoff"`; `rounds` 1 → `"fight"`.
- [ ] **Step 2: Run** `./run_tests.sh --test tests/engine/test_battle_unit_phase.gd` — FAIL (no function).
- [ ] **Step 3: Implement** in `battle_presentation.gd` from `BattleGroups.standing_off` (non-empty with no `formed_day[code]` → forming; non-empty → standoff), then `rounds` and the journal per ruling 1.
- [ ] **Step 4: Run** the test — PASS.

### Task 2: Commander on the left in every battle phase

**Files:**
- Modify: `scripts/map3d/map3d_commander_rider.gd` (`stand`, `_place`; delete `standoff_lead`, `fighting_step`, `_room`)
- Modify: `data/screens/map3d/balance.csv` (delete `map3d_commander_standoff_share`, `map3d_commander_rear_back`)
- Modify: `scripts/map3d/guide/national_flags.md` (the commander's places)
- Test: `tests/map3d/test_map3d_commander_rider.gd`

**Interfaces:**
- Consumes: `BattlePresentation.unit_phase` (Task 1).

- [ ] **Step 1: Rewrite the tests.** Stand-off (close and wide lines): `at.dot(across) == left - (half.x + 2·half.y·rear_gap)·k`, `at.dot(face) == rank` (first rank's line), facing the enemy, STANDBY. Fight start: he rides down the outside of his left file to the left rear, COMMAND. Men claimed by the mixed fight and sent 30 m ahead: he does not move. Saved block walking to new points: he keeps with it. Delete the `standoff_lead` and `fighting_step` unit tests.
- [ ] **Step 2: Run** `./run_tests.sh --test tests/map3d/test_map3d_commander_rider.gd` — FAIL.
- [ ] **Step 3: Implement.** `fight := battle and phase == "fight"`; a claimed group counts at its stand (no mean step); battle goal = (`left_rear_of` in the fight, else `first_rank_left_of`) `- across * side`; non-battle goal = `front + face * lead` unchanged.
- [ ] **Step 4: Run** the test file — PASS; then `./run_tests.sh --category map3d` and the engine military category.
- [ ] **Step 5: Visual review** (`.claude/skills/visual-review/`) of a field battle with 3+ units a side in forming, standoff and fight, real-window `tools/snapshot_screen.gd` shots (never `--headless`).
- [ ] **Step 6: Commit and PR** (`prd_step: Step 7`, `player_outcome:`, `wired: true`).
