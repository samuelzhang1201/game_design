# Ranged fire (`BattleRanged`, `BattleGroups`, `BattleSystem`)

`BattleRanged` uses saved whole-metre group positions and `group_facing` for
direct fire. A shot lies beyond `battle_group_contact_m`, within the inclusive
`battle_ranged_reach_m`, both measured beyond the sum of the two drawn pieces’
`unit_footprints` radii, and inside the forward cone whose lateral/forward
ratio is at most `battle_ranged_cone_permille`. The saved whole-degree facing
is converted to a transient integer direction. Squared distances, dot and
cross products decide reach, cone and obstruction; no projectile, rendering,
wall-clock or random draw decides eligibility.

**Arrows arc over friends** (owner 2026-11-29): a bow unit (`ranged` arms only)
looses over its own lines, so no friendly group blocks it and its rear ranks fire
too. Flat fire — any `machinery` crew in the unit (`BattleRanged.flat`, the
cannon) — is blocked: every positive-count friendly group, including the
shooter's own front ranks, obstructs the open firing segment with its own
installed footprint radius. A trebuchet arm would need its own arcing flag.
`clear_shot`’s point-only arithmetic adapter retains its explicitly configured
blocker discs; production supplies the actual heterogeneous pieces.
Tangency within the segment blocks; touching only an excluded endpoint does
not. Only the shooter itself is excluded. Each eligible group counts once,
regardless of how many enemy groups it can reach. A flat-firing unit's rear ranks
receive no automatic reserve firing allowance.

Targets must be live opposing battle members, allowed by current received
laws and bilateral agreements, and within the recipient's own local sight
(`player_sight_km` or `ai_sight_km`), irrespective of player camera/global
sightings. A received designated target restricts shots to that target; an attacking
close interceptor still permits lawful local self-defence.
Pursuit remains bounded by its received region and protected withdrawal bars
fire. Captured, withdrawing and uncommitted reserve shooters cannot fire;
close reserves may still defend. Incoming context alone retains reachable rear-guard
melee exposure; withdrawing shooters retain zero firing and strength output.
No fresh route, target, task or hidden-position cache is written by this helper.

**Return fire** (owner 2026-11-29): a ranged-equipped unit that is not attacking
(and not retreating) fires at any opposing unit of the SAME field whose own action
is `attack`, foot, horse or shooters alike, with the same reach, cone, blocker,
sight, law and withdrawal rules. Like close self-defence it is not narrowed by a
received designated target or pursuit region; an uncommitted reserve stays silent.
Two holders never shoot each other, and a foe attacking on another field draws no
return fire, so cross-field probes and ranged merges still need an attacking shooter.

At actual close group contact, a ranged-dominant unit's attack becomes local
hold/defence; an already received retreat remains retreat. Front groups in
contact contribute melee defence, with no ranged shots or reserve firing.
Received pursuit keeps its attack/region semantics rather than becoming hold.
A round still requires an opponent's actual attack. Mixed equipment uses its
crew-weighted ranged personnel share; other equipment retains the existing
melee/contact and mounted charge rules.

`BattleSystem.unit_strength` replaces the generic contact factor for ranged
personnel with the fraction actually firing or in melee. Incoming casualty
contexts also scale the ranged share by that fraction against EACH specific
target; reaching one enemy never exposes its remote ally. Non-ranged threat
requires actual reachable front-personnel contact too. The reserve strength
factor remains unchanged and does not grant remote casualty or morale output.
Incoming geometry retains reachable holding melee defence. Actual round planning
requires an attack or lawful self-defence on each specific pair, so a remote
attack cannot make two contacting holders inflict casualties or negative morale.
Potential context queries retain their withdrawal hand values without starting a round. Safe-withdrawal protection is applied once by the context's
opposing-power share, rather than again by the incoming contact fraction. Ranged context uses actual firing personnel;
close defence uses melee. Every factor has its source and readable reason.

The existing atomic round freezes per-unit loss rates, contexts, negative morale exposure and actions
before personnel writes. Failed writes and JSON retries reuse those frozen
inputs, never move groups or reroll. Successful settlement retains the daily
round receipt and the existing charge-consumption semantics. No new top-level saved
state is required: integer groups, facings and pending rounds already serialize.

This step supplies geometric eligibility only. Prepare/fire/reprepare timing,
machinery deployment/loading and moving output, indirect trajectories/terrain
occlusion, require
separate steps; no visual pass is claimed here.

Legacy arithmetic adapters without any group field retain their old incoming
context until production refreshes their groups; normal contact creation and
daily preparation always supply the geometry.

Daily deployment offsets an actively attacking ranged-dominant unit behind its
ordinary line (`BattleGroups.standoff_back`) by half the positive difference between
ranged reach and line gap, cut so the best-placed pair of its front rows and the
foes' rows stays within reach once moved: two lines whose rows stagger laterally
(two front rows against three) are measured on the diagonal, not straight ahead.
When no pair is in reach from its line (the stand-off lines stand `battle_standoff_gap_m`
apart, surface to surface, wider than the reach) the offset is negative: the unit steps IN just far enough for its best-placed pair, so every
pair ends at or beyond the reach edge and never in contact (owner 2026-12-03: 刚进射程就停, 永不主动近战;
spec `2026-12-03-ranged-duel-at-range-design.md`). No pair ahead within reach across means no offset. The offset reserves the combined half-diagonal
error of the two whole-metre roundings, so opposing diagonal lines stay within reach too. Movement
still uses the ordinary daily budget and passability check. Received pursuit and
actual close defence retain their existing deployment path.

`counts` optionally accepts an opposing battle for `BattleMerge`'s cross-field
contact probe. Default same-field calls retain their original behavior. The
probe uses the shooter's original action/task/facing, the target's actual unit
withdrawal action (including rout and received tasks), friendly groups from both
fields, and party-scoped protection
from both source records (including absorbed sources). It never joins fields,
moves personnel, spends supplies or rolls RNG. `prepare_day` freezes source
agreements before probing; copied target agreements keep the probe read-only.
Only an actually attacking ranged-equipped unit's positive firing count can
trigger a ranged merge; geometry without a firing action cannot.

## Candidate direct fire

`BattleRanged.counts_candidate(repo,source,battle_id,unit,target,opposing_battle_id,boundary)`
is CF06's fire query on an admitted body world, with the closed result
`{status,reason,error,battle_id,unit,fit,firing,melee,pairs}` (pairs sorted by
unit/slot/target/target slot/kind, kind `fire` or `melee`). `opposing_battle_id`
0 is the same field; `target` "" is every hostile opponent there. Physical surface
contact (`BodyBattleContact.exposure_candidate`, no law filter) with ANY hostile
opponent of the unit's own field or the queried one suppresses fire, even where
the law bars attacking that opponent; the melee pairs come from the lawful query,
keep only queried, positive rows, and outside self-defence against an attacking
(or close-defending) foe the designated target and local sight still restrict them; otherwise an attacking ranged-equipped unit fires, and a holding one
returns fire on the attacking foes of its own field only (a received retreat, an
uncommitted reserve, capture or incapacity fire nothing).
Each row shoots through `clear_shot`'s production geometry: reach and contact as
surface gaps beyond both measured radii (`battle_ranged_reach_m` stays 400; with
real 749–932 m bodies that is 101–400 m of open gap), the forward cone, for flat fire every
positive friendly row of both fields as a measured blocker with only the shooter
row excluded (bows arc over them), and an open terrain segment. The original designated-target, local
sight, pursuit-region, withdrawal and party rules apply per pair, with both
fields' terms. Firing and melee are disjoint unions of row identities. The
candidate merge uses positive firing in place of the old dependency; ordinary
`counts` and `clear_shot` callers are unchanged.

**Reach is asked unit by unit first.** `BattleRanged.touching` and `BattleSystem._separated` pair a unit's rows with an enemy unit's only when `BattleGroupGeometry.apart` cannot tell the two units' rows apart (their bounds, grown by the piece radii, more than the reach apart on an axis means no row pair is in reach); a new all-rows reach loop takes the same first test.
