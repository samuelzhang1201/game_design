# Per-unit melee lanes (PR 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** In a field battle every fighting unit fights in its OWN lane straight ahead of its front — never in front of another unit — and its commander stands beside that lane's left edge, level with its rear.

**Architecture:** `Map3DScrum` gains pure lane geometry: each duelling unit's span along the battle's front (its stands ± `map3d_melee_lane_margin_h`), same-side spans clipped at their overlap's midpoint, and one fighting AREA per opposed unit PAIRING (the overlap of the two spans, `map3d_melee_depth_h` deep, centred between the two units' means). `Map3DDuelScrum.pair` runs today's target / pair / separate / inside loop once per pairing instead of once per battle. `Map3DDuelDriver.gather` takes only units whose `BattlePresentation.unit_phase` is `fight`; the driver hangs each unit's areas on its piece (`piece["melee_areas"]`), which `Map3DCommanderRider` reads for his fight place.

**Tech Stack:** Godot 4.7, GDScript, GUT.

**Spec:** `docs/superpowers/specs/2026-12-03-battle-standoff-and-lanes-design.md` § "3. View: per-unit melee lanes (PR 3)" (and § 2's fight place for the commander).

## Global Constraints

- `scripts/map3d/` never reads `Game`; it reads engine state through `Map3DContext` (`ctx.state()`).
- Royal-carrier pins (`Map3DRoyalCarrierSource._SOURCES`): `map3d_battle_groups.gd`, `map3d_layer_units.gd`, `map3d_units.gd`, `map3d_formation.gd`, `map3d_unit_rig.gd`, `map3d_context.gd` are NOT edited. `map3d_scrum.gd`, `map3d_duel_scrum.gd`, `map3d_duel_driver.gd`, `map3d_volleys.gd`, `map3d_commander_rider.gd` are not pinned.
- Design values in `data/screens/map3d/balance.csv` (`map3d_melee_*`); view-only: no engine state, no save field, no RNG draw.
- Layer files are at their shape caps (`test_map3d_shape.gd`): new code goes into the scrum files, not `map3d_layer_units.gd`.

## Rulings (builder's, for the owner)

1. **Lane depth sits between the two units.** A pairing's area is centred across the line midway between the two units' drawn means (today's rule, per pairing), `map3d_melee_depth_h` deep. The drawn fronts can stand farther apart than the depth, so "D deep ahead of each front" would leave no overlap; the overlap is read along the front (each unit's own width), the depth is the middle ground between them.
2. **One frame per battle.** Every lane is measured along the battle's one front axis (the attackers' facing, as today), not each unit's own facing.
3. **A crowded zone widens and pushes its neighbours apart, never deepens.** The owner's 2026-11-29 rule (taste.md: a fight short of room spreads wider along its front) stands: a zone too small for its figures `space` apart grows along the front; zones that then overlap push each other apart along the front by half the overlap each. (First draft "deepen when bounded" was dropped after the real window: a 2 v 3 battle hemmed one zone to 86 m and deepened it to 564 m.)
4. **Archers own no lane and never seek a fight.** An archer unit is never given a turned lane and two non-striking units never form an area. A striker's lane that meets an archer unit's front still draws in the archers it pairs with (owner 2026-11-28: 把弓手的被击中和死亡接进战斗). Artillery and the king have no `duel` clips and are never gathered (unchanged).
5. **A unit facing no foe's span (offset lines) turns.** A striker unit in the fight whose span overlaps no foe's pairs with the nearest foe unit along the front (ties: code). That area runs along the gap from the foe's near edge to the unit's near edge (at least the unit's own width, extended away from the foe), and figures in it are hashed anywhere along it (not near their stands), so both sides meet.
6. **A unit in several pairings splits its men.** Its figures, sorted along the front, are dealt in contiguous runs to its pairings in order along the front, each run sized by the pairing's share of the unit's total pairing length.
7. **Phase per unit.** Only a unit whose `unit_phase` is `fight` is gathered (duels, the mixed fight, its lane); a unit standing off or forming keeps its block on its line. The volleys likewise shoot only for a unit in `fight` (the engine's `firing` gate stays).
8. **Commander's fight place.** Beside the LEFT edge (in his unit's facing frame) of the union of his unit's areas, outside it by `map3d_commander_rear_gap` of his lengths plus half his width, level with its rear edge (the edge on his own side). A unit with no area this frame (an archer unit, no foe drawn) keeps PR 2's place (its saved block's left rear).

9. **Review staging.** A unit's battle rows are ~9.6 km wide (`unit_footprints.csv`) but `battle_contact_km` is 5, so a newcomer close enough to make contact always overlaps the battle's rows and `BattleSystem.join` declines it ("Occupied battle discs overlap"). The review stages the late reinforcement abreast (`BattleStage.reinforce`, `snapshot_screen --battle-reinforce F`) under `--bal battle_contact_km=11`. That the engine refuses a real reinforcement at the data's contact reach is a PR 1 follow-up, not fixed here.

10. **Tuned numbers (real window, independent critic, 2026-12-04).** `map3d_melee_depth_h` 3 → 1.5 (bracketed 3 / 2 / 1.5: 1.5 the tightest readable band, 3 trailed riders back with no front); `map3d_melee_space_h` stays 1 (0.8 fused bodies, breaking "a melee is a crowd of separate bodies"); `map3d_melee_lane_margin_h` 0.5. A fight covers about its figures x space², so the depth only shapes it (shallower = longer); "tighter" needs a smaller space, which the bodies refuse.

## Review Focus

- A reinforcement that has just finished its stand-off joins: the lanes are re-clipped; figures whose pairing changed take new points (no figure kept in a lane it no longer owns).
- A foe unseen (a side with no drawn figure): no area, nobody claimed (unchanged rule).
- One unit against two (2 v 1): the single unit's men split, each half in its own area; areas never overlap.
- An old fought save (no round journal): `unit_phase` reads `fight` for clear units, so its scrum still shows.
- A pairing of an archer unit and a striker: archers drawn in only when paired; an archer-only battle stays in blocks.

---

### Task 1: Lane geometry in `Map3DScrum`

**Files:**
- Modify: `scripts/map3d/map3d_scrum.gd`
- Modify: `data/screens/map3d/balance.csv` (add `map3d_melee_lane_margin_h`; `map3d_melee_depth_h` 3 → 2 first draft)
- Test: `tests/map3d/test_map3d_scrum.gd`

**Interfaces:**
- Produces:
  - `static func spans(units: Dictionary, along: Vector2, margin: float) -> Dictionary` — `units`: code -> `{"side": "a"|"b", "pts": Array[Vector2]}`; returns code -> `Vector2(lo, hi)` along `along`, ± margin, same-side overlaps clipped at their midpoint.
  - `static func lanes(units: Dictionary, along: Vector2, margin: float, depth: float, space: float, strikes: Dictionary) -> Array` — `strikes`: code -> bool; returns `[{"a": code, "b": code, "zone": area dict (as `area`), "loose": bool}]` sorted by (a, b): one per overlapping opposed pair with at least one striker, plus a turned one per unpaired striker (ruling 5, `loose` true).
  - `static func deal(keys_by_along: Array, shares: Array) -> Array` — contiguous runs by share (ruling 6).

- [ ] **Step 1: Failing tests** (hand-computed): two `a` units at x 0..4 and 10..14 and two `b` units opposite, along +X, margin 1 → spans (-1,5), (9,15); two `a` units 0..4 and 5..9, margin 1 → clipped at 4.5: (-1,4.5), (4.5,10); 1 `b` unit at 0..14 against those two → two zones, along ranges (-1,4.5) and (4.5,10), each centred across midway between the pair's means, `half_depth` = depth/2; 3 figures need 3 × space² over the zone's length → deeper, never longer; an `a` unit at 30..34 with no opposite → a `loose` zone from the foe's near edge to its own near edge; two archer-only units → no zone; `deal(["k1".."k6"], [1, 2])` → [["k1","k2"], ["k3".."k6"]].
- [ ] **Step 2: Run** `./run_tests.sh --test tests/map3d/test_map3d_scrum.gd` — FAIL.
- [ ] **Step 3: Implement** in `map3d_scrum.gd`; `area` stays for the front-line path's tests only if still used, else it is deleted with its tests.
- [ ] **Step 4: Run** — PASS. Commit.

### Task 2: Per-pairing scrum, per-unit phase, areas on the piece

**Files:**
- Modify: `scripts/map3d/map3d_duel_scrum.gd` (`pair` per lane; `_areas[id]` → the battle's lane list; figure → lane key kept, re-targeted when it changes)
- Modify: `scripts/map3d/map3d_duel_driver.gd` (`gather`: per-unit `unit_phase == "fight"`, rows carry `code`; `step`: write `piece["melee_areas"]`)
- Modify: `scripts/map3d/map3d_volleys.gd` (per-unit `fight`)
- Test: `tests/map3d/test_map3d_duel_scrum.gd` or the existing driver/scrum tests that call `scrum.pair` (find with grep)

**Interfaces:**
- Consumes: Task 1's `lanes`, `deal`; `BattlePresentation.unit_phase(repo, state, battle, code) -> String`.
- Produces: `Map3DDuelScrum.lanes_of(id: int) -> Array` (the battle's lanes, world XZ); `piece["melee_areas"]: Array` of zone dicts for each piece whose unit has a lane this frame (erased otherwise).

- [ ] **Step 1: Failing tests:** a hand-built 2 v 2 scrum battle (two opposed pairs 100 m apart along the front) → every figure's point lies inside its OWN pairing's zone and no zone overlaps another; a unit standing off (formed_day today) is not gathered; a pair is never formed across two zones.
- [ ] **Step 2: Run** the test — FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test and `./run_tests.sh --category map3d` — PASS. Commit.

### Task 3: Commander beside his lane's left edge

**Files:**
- Modify: `scripts/map3d/map3d_commander_rider.gd` (`_place`: fight goal from `piece["melee_areas"]`, fallback `left_rear_of`; add `static func lane_left_rear(zones: Array, face: Vector2) -> Vector2`)
- Test: `tests/map3d/test_map3d_commander_rider.gd`

- [ ] **Step 1: Failing tests:** `lane_left_rear` of one zone (centre (0,0), along +X, half_len 5, half_depth 2) facing -Z → (-5, 2) (left = −X, rear = +Z); of two zones → the union's left and rear; in a staged fight with `melee_areas` set, he stands `side_m` outside the left edge, level with the rear edge, and does not move when the men move.
- [ ] **Step 2–4:** run (FAIL), implement, run file + map3d (PASS). Commit.

### Task 4: Guides, review, PR

- [ ] Update `scripts/map3d/guide/battle_duels.md` (mixed fight: lanes, per-unit phase, volleys) and `scripts/map3d/guide/national_flags.md` (commander's fight place); `test_claude_md_size.gd`.
- [ ] Visual review (`.claude/skills/visual-review/`): real-window `tools/snapshot_screen.gd` battle shots (never `--headless`), variants of `map3d_melee_depth_h` / `map3d_melee_space_h`, independent critic; 2+ units a side and a late reinforcement, or the staging limit documented.
- [ ] `./run_tests.sh --category map3d` on the final tree; PR with `prd_step: Step 7`, `player_outcome:`, `wired: true`; Auto-fix on.
