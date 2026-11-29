# Ranged return fire — design

## Intent

Owner, 2026-11-29, watching the staged field battle (`snapshot_screen --battle-case field
--battle-arm archers`): 为什么敌方没有反击？ The attacker's archers fire (firing 200); the
defender's archers, holding, report firing 0 and only take arrows. Today only a unit whose
`BattleSystem.unit_action` kind is `attack` fires; a holder only fights back at melee contact
(the `self_defence` path).

## Rule (owner-agreed)

A holding ranged-equipped unit **returns fire** on any opposing unit of the SAME field whose own
action is `attack` (foot, horse or shooters alike — owner: 任何进攻的敌人都射), when that foe is
within the shooter's local sight and the row has a shot under the existing `clear_shot` geometry
(reach, contact gap, forward cone, blockers).

- Like melee self-defence, return fire is not narrowed by a received designated target or
  pursuit region.
- Unchanged bars: a retreating/routed shooter, an uncommitted reserve, capture or incapacity,
  ceasefire / protected withdrawal / law terms, a withdrawing target without lawful pursuit,
  actual close contact (fire suppressed, melee defence instead).
- Two holders never shoot each other: the foe must be attacking.
- Cross-field (`opposing_battle`, `BattleMerge`'s probe; `counts_candidate` with another field):
  no return fire — that foe attacks its own field, not this unit, so only an attacking shooter
  can trigger a ranged merge (as today).

Both direct-fire entry points get it: `BattleRanged.counts` and `BattleRanged.counts_candidate`.

## Approaches

1. **Return fire as a per-foe self-defence flag in the existing loops (picked).** Mirrors the
   melee `self_defence` path; smallest diff; every other filter stays where it is.
2. A new action kind (`return_fire`) set in `unit_action`. Rejected: an action is per unit, but
   whether a foe attacks is per pair; it would also leak into strength/orders tables.
3. Treat holding archers as attacking when foes are in range. Rejected: it would change their
   strength factors, supply bite and merge triggers, not just whether they shoot.

## Follow-up (separate PR, owner-agreed)

Arrows arc over friends: drop friendly blockers for arrow/bolt shooters and trebuchets (attack
and return fire alike); cannon fire stays flat and blocked. Terrain occlusion unchanged.

## Left to the builder

Test fixtures, guide wording, reason strings.
