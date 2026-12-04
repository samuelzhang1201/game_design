# Ranged against ranged: fight at bow range, shooting you can see

Owner (2026-12-03, after watching a staged archers-vs-archers field battle):
"不对！ 双方都是远程士兵战斗的时候，应该是隔了一段距离，要有清晰的远程射击的场景，我要看到弓箭射击和击中身体".

## Findings (real-window repro, 2026-12-03)

Repro: `snapshot_screen --battle-case field --battle-arm archers --zoom3d 250 --speed 4`, with a
temporary per-50-frame print of each unit's action, `BattleRanged.counts().firing`, fit count and
anchor (not committed).

1. **Nobody ever shoots (engine).** From day 4 the attacker (`attack`) and the holder face each other
   on the stand-off lines and rounds tick (7 by day 11), but `firing` is 0 on both sides, no man is
   lost and neither anchor moves. Cause: the stand-off puts the two lines' SURFACES
   `battle_standoff_gap_m` (400) apart, exactly `battle_ranged_reach_m` (400). The staged lines are 2
   front rows against 3, staggered 977 m across, so the nearest row pair is
   `sqrt(2264² + 977²) − 932 − 932 = 602 m` beyond the bodies — out of reach. A ranged attacker never
   steps forward: `BattleGroups.standoff_back` is clamped to `0..half`, so it can only stand BACK, and
   `_deploy_steps` skips `_close_front` for it. The view is right to draw no arrows (it shows only
   what the engine fires); with nothing firing, a fought battle reads as two blocks idling.
2. **Arrows stick in the ground, not in men (view).** `Map3DVolleys` lands every arrow at a hashed
   ground point near a target figure; a hit (`map3d_volley_hit`) only plays a HIT clip on the nearest
   figure. No arrow is ever seen in a body.
3. **Archers against archers almost never fall (view).** A fall is shown on a duellist
   (`Map3DFall.plan` / `rear_fall`); two shooting arms never duel, so every extra fall owed for men
   lost (`map3d_fall_men`) is dropped and only a whole removed group falls (about once in five days).
4. **Arrows are drawn only within `map3d_volley_near_m` (300 world m) of the camera.** At the
   framing the owner used (~700 m) no arrow is drawn at all.

## Design

### Step 1 — engine: a ranged attacker steps INTO bow range (PR #464, merged)

`standoff_back` may return a negative offset: when no row pair is in reach from the stand-off line,
the attacking ranged unit steps forward exactly as far as its best-placed row pair needs to come into
reach (the same diagonal arithmetic and √2 rounding margin), never further. After the step every pair
is at or beyond the reach edge, so with reach (400) > contact (100) it never closes to melee. The back
cap (`half`) is unchanged. Verified in the repro: the attacker steps 223 m in, both sides fire
(195 / 290 men), men are lost each day, and the lines stand 177 m apart surface to surface.

Holding archers still never advance (they return fire once the attacker is in reach). Two attacking
archer units: deployment moves units one after another against the foes' rows where they stand now,
so the second finds itself already in reach and stays.

### Step 2 — view: arrows in bodies, men falling to arrows (built 2026-12-05)

As built (rules in `scripts/map3d/guide/battle_duels.md`, "Arrows in bodies and men shot down"): a
hitting arrow flies at the struck figure's chest and is pinned to his nearest spine bone; a fall
owed with no duellist lands on a front-half figure, who is struck by an arrow flying in as he falls
when his unit is under fire; the rearmost waits until the body lies, then walks up. All view-only,
hashed, no engine change and no pinned source touched.

The design as written before building:

- A hitting arrow (`map3d_volley_hit`) lands IN the struck figure (its tip at chest height on the
  figure, the arrow parented to it while it sticks) instead of the ground; the figure plays its HIT.
- When the engine owes a fall on an archer unit that is not duelling (`Map3DFall.extra_falls`), the
  faller is a front figure under fire: the next arrow aimed at it is a hit, and it plays DEATH where it
  stands (the rear man steps up as now).
- Optional: raise `map3d_volley_near_m` so arrows show at the owner's usual framing (ruled no, R4).
- From the step-1 critic pass (2026-12-03, before/after sheet at the 250 m framing): after step 1
  arrows fly and land between the lines, but 2–4 dark shafts at a time read as stray shots, not
  volleys, and vanish over grass; the flights are high rather than visibly from line to line. Step 2
  should judge volley density (`map3d_volley_rate`) and the arrows' value against grass at the
  playing zoom, with variants.

## Owner rulings (2026-12-03)

- R1 distance: **刚进射程就停** — an attacking archer unit steps in only until its best-placed row pair is
  in reach (step 1 above); a holding one returns fire where it stands.
- R2 closing: **永不主动近战** — archers never close on their own; only a foe's attack brings melee.
- R3 bodies: **箭插在人身上 + 中箭倒下** — step 2: a hitting arrow sticks in the man and stays with him
  (and with his body when he falls); each loss the engine owes on a non-duelling archer unit is shown
  as a front man struck by an arrow who plays DEATH.
- R4 visible range: **保持 300 m** — `map3d_volley_near_m` unchanged.
