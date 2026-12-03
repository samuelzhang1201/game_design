# Battle Stand-off (engine, PR 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A field battle's units form up on stand-off lines `battle_standoff_gap_m` apart, stand off at least `battle_standoff_days`, and only then (if their side attacks) close and fight; a unit still forming or standing off is out of the rounds entirely.

**Architecture:** Per-unit clock in the battle dictionary (`formed_day`), written by `BattleGroups.deploy_day` the first day a unit's anchor does not move; `BattleGroups.standing_off` is the one predicate. `BattleTaskSystem.combat_action` turns it into a HOLD with a reason; `BattleSystem.participants` filters the round's members; the deployment line gap and closing read the same predicate. Legacy battles (already fighting, no `standoff` flag) are untouched.

**Tech Stack:** Godot 4.7, GDScript (typed), GUT.

**Spec:** `docs/superpowers/specs/2026-12-03-battle-standoff-and-lanes-design.md` (section 1 only).

## Global Constraints

- Deterministic, whole numbers, no wall clock, no new RNG draw; a day with no round draws nothing (root `CLAUDE.md` invariant 2).
- Every value in `data/battle/balance.csv`: `battle_standoff_days` = 2, `battle_standoff_gap_m` = 300.
- The gate applies to FIELD battles only (`battle.town == ""`).
- Retreat/rout always wins over the stand-off hold.
- `formed_day` survives JSON (it is plain ints in the battle dictionary) and merges as a union.
- The production path is `BattleSystem.step_battle` → `_fight`; the `BodyBattle` candidate path is opt-in — it gets the gate through `combat_action` and the same membership filter in `BodyBattleRounds`.
- Tests take data from `tests/suite_data.gd`. `SuiteData.repo()` sets `battle_standoff_days` to 0 (the stand-off OFF) so the existing suite keeps its meaning; stand-off tests call `SuiteData.with_standoff(repo)` (2 days, 300 m).

## Review Focus

1. A battle started mid-day by `_detect` (after `deploy_day` ran) must not fight that same day — no `formed_day` yet ⇒ every unit is "Forming". (Task 2, `test_new_battle_does_not_fight_on_contact_day`.)
2. A saved battle already fighting (rounds > 0, no `standoff` key) keeps fighting with its old 100 m lines. (Task 1, `test_legacy_battle_is_never_standing_off`; Task 3, `test_legacy_battle_keeps_line_gap`.)
3. A unit that can never reach its target (blocked) still becomes formed. (Task 1, `test_blocked_unit_is_formed_where_it_stops`.)
4. One side clear and attacking, the other's only unit standing off: no round and no RNG draw. (Task 2, `test_no_round_when_one_side_has_no_participant`.)
5. A reinforcement joining a fighting battle does not shift formed units' targets. (Task 3, `test_newcomer_takes_the_line_end`.)

---

### Task 1: Data, the clock and the predicate

**Files:**
- Modify: `data/battle/balance.csv` (two rows after `battle_line_gap_m`)
- Modify: `scripts/engine/battle_groups.gd` (`deploy_day`, new statics)
- Modify: `tests/suite_data.gd` (`repo()` sets 0; new `with_standoff`)
- Create: `tests/engine/test_battle_standoff.gd`

**Interfaces:**
- Produces:
  - `BattleGroups.standoff_on(repo: DataRepository, battle: Dictionary) -> bool` — `bal("battle_standoff_days") > 0`, `town == ""`, and (`battle.has("standoff")` or `int(rounds) == 0`).
  - `BattleGroups.standing_off(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> String` — "" when the unit may fight; else the reason: `"Forming: not yet on its line"` (no `formed_day[code]`) or `"Standing off: formed on day %d, may fight from day %d"`.
  - Battle keys: `standoff: true` (set by `deploy_day` when `standoff_on` and the key is absent), `formed_day: {code: int absolute day}`.
  - `SuiteData.with_standoff(data: DataRepository) -> DataRepository` — sets `battle_standoff_days` 2, `battle_standoff_gap_m` 300, returns `data`.

- [ ] **Step 1: Write failing tests** in `test_battle_standoff.gd`, fixture copied from `test_battle_deployment_lines.gd::_fixture` with `SuiteData.with_standoff(...)`, the crown unit 4000 m from the foe:
  - `test_unit_is_formed_the_day_it_stops`: day by day `deploy_day`; while the anchor moves `formed_day` lacks the unit; on the first day it does not move `formed_day[a] == state.absolute_day()`; it is never rewritten on later days.
  - `test_blocked_unit_is_formed_where_it_stops`: put an unclear grid cell across its path (as `test_battle_deployment_lines` does for water); it is formed the first day its step waits.
  - `test_standing_off_reasons`: no entry ⇒ begins with `"Forming"`; formed on day D ⇒ `"Standing off: formed on day D, may fight from day D+2"` on D and D+1, `""` on D+2.
  - `test_legacy_battle_is_never_standing_off`: `rounds = 3`, no `standoff` key ⇒ `""` for every unit and `deploy_day` writes no `standoff` key.
  - `test_town_battle_is_never_standing_off`: `town` = any burg code ⇒ `""`.
  - `test_formed_day_survives_json`: round-trip through the save format (`SuiteData.campaign` copier or `GameState` to/from dict as the existing save tests do) keeps `formed_day` and `standoff`.

- [ ] **Step 2: Run** `./run_tests.sh --test tests/engine/test_battle_standoff.gd` — expect FAIL (unknown keys / functions).

- [ ] **Step 3: Implement.** Add the two CSV rows (notes cite the spec and the owner's words 引擎拉开 / 对峙). In `deploy_day`: after the `deployed_day` guard, if `standoff_on` and no `standoff` key, set it; record each target code's anchor before the loop; after the loop, every code in `targets` with no `formed_day` entry whose anchor is unchanged gets today (`ArmyGround.seated_in` / captured units included — they never move). `standing_off` returns "" when `not standoff_on(...)`.

- [ ] **Step 4: Run** the test file — PASS. Run `./run_tests.sh --category engine-military` — PASS (stand-off is off by default in SuiteData).

- [ ] **Step 5: Commit** `feat(battle): stand-off clock and predicate`.

### Task 2: The gate and the round's membership

**Files:**
- Modify: `scripts/engine/battle_task_system.gd` (`combat_action`, after the retreat/rout block)
- Modify: `scripts/engine/battle_system.gd` (`participants`, `_fight`)
- Modify: `scripts/engine/body_battle_rounds.gd` (pending `att` / `def` at line ~104)
- Test: `tests/engine/test_battle_standoff.gd`

**Interfaces:**
- Consumes: `BattleGroups.standing_off`.
- Produces: `BattleSystem.participants(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> Array` — `battle[side]` in its order, without codes whose `standing_off` is non-empty. A stand-off hold from `combat_action` is `{"kind": "hold", "task_id": "", "standoff": true, "reason": <standing_off reason>}`.

- [ ] **Step 1: Write failing tests:**
  - `test_new_battle_does_not_fight_on_contact_day`: both sides' orders attack, `step_battle` on the contact day ⇒ `rounds == 0`, no casualties, `state.rng` state unchanged.
  - `test_first_round_comes_on_formed_day_plus_two`: formed on D; `step_battle` on D and D+1 ⇒ no round; after closing to contact (call `deploy_day` daily) the first round is fought no earlier than D+2 and `rounds == 1`.
  - `test_joining_unit_stands_off_while_others_fight`: a running stand-off battle past its stand-off; `BattleSystem.join` a second crown unit; for the next two formed days its fit count and morale do not change and it is absent from the round event's `att`/`def`, while the first unit's round is fought.
  - `test_no_round_when_one_side_has_no_participant`: crown side clear and attacking, foe's only unit formed today ⇒ no round, rng unchanged.
  - `test_retreat_wins_over_standoff`: side order `retreat` while standing off ⇒ `combat_action(...).kind == "retreat"`.
  - `test_standoff_hold_carries_reason`: `combat_action` while standing off ⇒ `kind == "hold"`, `standoff == true`, reason equals `standing_off`.

- [ ] **Step 2: Run** — FAIL.

- [ ] **Step 3: Implement.** `combat_action`: after the retreat return, `var why := BattleGroups.standing_off(repo, state, battle, unit)`; non-empty ⇒ return the stand-off hold (it precedes task records, so a delivered task waits too). `_fight`: after the rout/broken block compute `att := participants(..., "att")`, `def := participants(..., "def")`; the `engaging` loop, the side attack-supply loop, `side_power` and the new `pending` use them; if either is empty treat the day as not engaging (the existing quiet path, `last_resolved_day` set, no draw). `BodyBattleRounds`: the pending lists take `BattleSystem.participants` likewise.

- [ ] **Step 4: Run** the file and `--category engine-military` — PASS.

- [ ] **Step 5: Commit** `feat(battle): units standing off hold and stay out of rounds`.

### Task 3: Stand-off lines, closing, newcomers at the line end

**Files:**
- Modify: `scripts/engine/battle_groups.gd` (`deployment`, `deploy_day` `close_line` at ~861 and the candidate twin at ~1011)
- Test: `tests/engine/test_battle_standoff.gd`

**Interfaces:**
- Consumes: `standoff_on`, `standing_off`.
- Produces: nothing new; `deployment()` output changes only when `standoff_on`.

- [ ] **Step 1: Write failing tests:**
  - `test_standoff_lines_are_gap_apart`: one unit a side, `standoff_on` ⇒ the front surfaces of the two targets are `battle_standoff_gap_m` apart along the axis (hand-compute from the fixture's radius 20, as `test_battle_deployment_lines` does for 100).
  - `test_legacy_battle_keeps_line_gap`: `rounds = 1`, no `standoff` ⇒ the old 100 m result, byte-identical to `deployment()` before this change.
  - `test_holding_side_does_not_close`: past the stand-off, crown holds ⇒ its anchor stays on its stand-off target; the attacking foe closes toward it.
  - `test_attacker_closes_after_standoff_only`: attacking crown unit standing off ⇒ no closing (`_close_front` not applied, anchor on its target); from D+2 it closes.
  - `test_newcomer_takes_the_line_end`: two formed crown units; a third joins approaching from the + across side ⇒ the two formed targets are unchanged and the newcomer's target lies beyond the + end, `battle_line_gap_m` past the last width.

- [ ] **Step 2: Run** — FAIL.

- [ ] **Step 3: Implement.** In `deployment()` keep `gap` for spacing abreast; the line separation (`back := front + gap / 2.0` and the enemy term `+ gap -`) uses `line_gap := bal("battle_standoff_gap_m") if standoff_on(repo, battle) else gap`. Order each side's codes: units with a `formed_day` entry first (code order), centred as today over THEIR widths only; then each unformed unit (code order) appended at the low or high end, whichever is nearer its current anchor's across coordinate relative to the place (ties: high). With no formed units the old centred layout holds. `close_line` (both copies) additionally requires `action.kind == "attack"` and `standing_off(...) == ""` when `standoff_on`; legacy battles keep the old expression.

- [ ] **Step 4: Run** the file and `--category engine-military` — PASS. Also `./run_tests.sh --category engine-body-day` (the candidate twin) — PASS.

- [ ] **Step 5: Commit** `feat(battle): stand-off lines, closing gate, newcomers at the line end`.

### Task 4: Merge, guides, full selection, PR

**Files:**
- Modify: `scripts/engine/battle_merge.gd` (survivor keeps the union of both `formed_day` maps and `standoff` if either has it)
- Modify: `scripts/engine/guide/battle_and_ai.md` (a **Stand-off** bullet: keys, predicate, membership, legacy, town exemption), `scripts/engine/guide/battle_groups.md` (line gap, formed clock, newcomer order, closing gate)
- Test: `tests/engine/test_battle_merge.gd` (add `test_merge_unions_formed_day`)

- [ ] **Step 1:** Write `test_merge_unions_formed_day` (two battles, each with one formed unit and `standoff`, merged ⇒ survivor has both days and `standoff`). Run — FAIL. Implement. Run — PASS.
- [ ] **Step 2:** Update both guides (rule as it stands now; `test_claude_md_size.gd` caps guides — keep within).
- [ ] **Step 3:** `./run_tests.sh` (diff-selected categories) — PASS; report counts.
- [ ] **Step 4:** Commit, push `claude/battle-standoff-design`, open a PR to `main` with body lines `prd_step: battle system — stand-off before melee`, `player_outcome: a field battle forms up 300 m apart and stands off two days before any side can fight; late units stand off too`, `wired: yes`, the town-exemption and SuiteData-default notes, and no `GUT_INCLUDE` line (no expensive suites).
