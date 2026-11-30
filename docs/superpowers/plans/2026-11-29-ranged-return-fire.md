# Ranged return fire Implementation Plan

**Goal:** A holding ranged-equipped unit returns fire on an attacking foe of its own field.

**Spec:** `docs/superpowers/specs/2026-11-29-ranged-return-fire-design.md`

### Task 1: `BattleRanged.counts` and `counts_candidate`

**Files:** `scripts/engine/battle_ranged.gd`, `tests/engine/test_ranged_fire_geometry.gd`,
`tests/engine/test_body_direct_fire.gd`, `scripts/engine/guide/battle_ranged.md`

- [ ] Tests (fail first):
  - `test_holding_archers_return_fire_on_an_attacking_foe` — fixture with the enemy as 100
    holding archers and `a` attacking: `counts(enemy).firing == 100`; `a` set to hold → 0
    (two holders); enemy retreat → 0; enemy in reserves → 0; enemy designated elsewhere still 100.
  - `test_return_fire_casualties_hand_computed` — fixed losses 100 permille, both 50 archers
    300 m apart, att attacks, def holds: each side loses 50 × 100 / 1000 = 5 dead
    (archer ranged share 1000, all firing).
  - `counts_candidate`: holding enemy archers vs attacking `a` fire 100; cross-field 0.
- [ ] Implement: per-foe `returning` flag (same field, not in melee, own action not `attack`,
  foe action `attack`) beside `self_defence`; it passes the active-round gate, skips the
  designated / pursuit-region filters, and enables the fire branch. In `counts_candidate`,
  a non-attacking, non-retreating shooter fires only at same-field attacking foes, with no
  designated target or region.
- [ ] Run `./run_tests.sh --test` on both files plus `test_ranged_contact_merge.gd`.
- [ ] Guide paragraph in `battle_ranged.md`; commit; PR.
