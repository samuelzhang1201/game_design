# Battle groups

`BattleGroups` saves each unit's fit personnel as independent `battle_group_size` rows (the last is the remainder): `{slot, count, role, x_m, y_m}`. Slots never recycle; `group_next_slot` exceeds every assigned identity. Losses trim tails, growth fills the last row then appends reserves behind the rear; surviving points and optional `path_m` persist. `group_anchor_m` is the committed anchor snapshot. Refresh stages rows and slot counters before publication. Before any placement check (and again after an overlap-only deployment relayout), `BattleGroups.onto_ground` moves each row this refresh creates that stands on closed ground to the nearest clear point of its unit's own pitch lattice (across/back from its facing) within `battle_deploy_ground_rings` pitches, reached by an open line from where it stood, that overlaps no row of this or any other field (units in code order; nearest first, then same rank, rear before front, across ascending); an admitted or clear row never moves and the field is never relocated for terrain. No such point rejects the whole candidate with a reason (`refresh(..., why)`) before anchors, slots or versions publish; occupied-disc conflicts reject it as before. Only a seed whose own rows overlap (an initial disc-overlap rejection, or a ground failure among overlapping rows) may try the existing complete deployment. A new contact so rejected starts no battle, halts no one and consumes no id; `BattleSystem._decline` journals `{kind: "declined", battle_id: -1, ..., reason}` (the letter's `battle_declined` line) once per standoff, `contact_declined` on the player's regiment holding the last declined day per foe. Geometry migration (below) keeps rejecting blocked rows.

Production layouts (`BattleGroups.layout`) put every unit in ONE fixed block, `BattleFormation.DEFAULT`'s 5 files x 2 ranks whatever its formation (owner R-H), at the drawn piece's `unit_footprints` pitch on both axes: diameter + `unit_body_gap_m`, nearly shoulder to shoulder, never overlapping. Deployment projects the actual saved row offsets plus each piece radius onto the battle axis and across it; only a unit without physical rows uses freshly rounded formation slots. The admitted whole-degree `deployment_axis_deg` stays fixed while a unit flanks. A seated or captured opponent keeps its actual occupied front, so the moving side reserves the full clearance against that fixed front. Opposing fronts retain `battle_line_gap_m` between occupied envelopes; friendly units' complete envelopes stand abreast in sorted code order. Initial overlapping participants may form this validated deployment before the new battle is published. A joiner (a unit with no saved rows in a battle that has them) whose rows overlap takes its own deployment target the same way — its side's line end once places are saved (the stand-off below) — while every unit already on the field holds its rows; its rows and anchor snapshot translate together, its anchor is written once admitted, and any remaining overlap or blocked ground still declines it. A conflict with another field refuses admission instead of relocating that field. Empty fit rosters draw no rows; fractional final groups still draw one complete piece. A deployed unit's march clearance covers its saved rows (`ArmySystem.clearance_blockers`); a column in `battle_retreat` falls back to its undeployed radius, because it is leaving that ground and `BattleGroups.motion` still keeps its rows off every disc. A withdrawing column (`battle_retreat`, `disengaging`, or a homeward host) also goes round an enemy on its road instead of halting before it, the one exception to "an enemy is never gone round"; it still halts when its destination is occupied or inside the way round.

## The stand-off

Spec `2026-12-03-battle-standoff-and-lanes-design.md` (owner: 先列队对峙，再参与战斗; 引擎拉开; 完全不参战). A FIELD battle begun under it (`BattleGroups.standoff_on`: `battle_standoff_days` > 0, no town, the `standoff` flag or no round fought yet; a battle already fighting with no flag is an older save and keeps the old rules) stands its lines `battle_standoff_gap_m` apart instead of `battle_line_gap_m`, which stays the room between units abreast. `deploy_day` sets the flag and freezes `deployment_axis_deg` the first day, then records `formed_day[code]` the first day a unit's anchor does not move (on its line, or stopped short — formed where it stopped); a day with no deployment step (a unit withdrawing, a round pending) forms every unit where it stands, so a battle can never stay "Forming". A formed unit's place is saved as `line_slot_m[code]` = [across, behind the battle's place] (whole metres) and never re-laid; the gap is at least `battle_group_contact_m` + `battle_charge_runup_m`, so a mounted unit closing from its line earns its charge. `BattleGroups.standing_off` is the one predicate ("" or the reason: forming, or standing off until `formed_day` + `battle_standoff_days`). While it holds, `BattleTaskSystem.combat_action` gives HOLD (`standoff`, the reason; retreat and rout still win), `deploy_day` never close the unit, and `BattleSystem.participants` leaves it out of the round: no power, no loss, no morale, no exit from the round's odds or rout, never shot at nor shooting (`BattleRanged.counts`, `incoming_permille`), never charged or closed on (`BattleCharge.target`, `_close_front`), out of `combat_context`; a unit standing off in contact draws back to its line; a side with no participant fights no round and draws nothing. The fight is joined in the MIDDLE (owner 2026-12-05: 战斗开始后快速行进到战场双方战斗; 混战战场就是双方对峙的中间那一块; `BattleGroups.meeting`): once both sides have a unit in the round and a melee one of them attacks, every unit of BOTH sides that is clear of its stand-off steps (`battle_standoff_gap_m` − `battle_group_contact_m`) / 2 forward of its line — where a battle with no stand-off deploys, fronts in contact about the battle's place — the holders too; `_deploy_steps` steps them up first, both sides, so an attacker then closes (`_close_front`, with what is left of its day's step) on a foe already there. Not stepping up: a ranged unit (its own distance, `standoff_back`), a reserve, a unit under any task but an attacking advance, a seated or captured one, a unit standing off, and a mounted attacker, which charges from its line; an attacker closes on to one of these where it stands. With nobody attacking, a unit not in contact goes back to its line. `line_offset_m` gives the view where a unit's saved place lies from where it stands now. A newcomer (no saved place while its side has some; before any is saved, no `formed_day`) takes the end of its side's line nearer where it stands, its front dressed on the saved units' front surface. `BattleMerge.fold_standoff` unions the formed days; a fought older battle's units count as formed on day 0. The view's per-unit phase is `BattlePresentation.unit_phase` (`forming`: standing off with no formed day; `standoff`: standing off, or clear but no `round` event in `report_events` lists it yet; `fight`: a round took it; a fought battle with no round in its journal counts every clear unit as fighting).

`BattleGroupGeometry` decides overlap, contact, range and swept movement with squared integer arithmetic. Occupied circles may touch; melee and ranged reach are inclusive distances beyond the sum of both piece radii. Friendly fire uses each blocking piece's actual disc. Closed ground blocks melee contact. These metrics apply to contact strength, direct fire, flank exposure, charge approach and cross-field merging; encounter discovery remains its separate broad phase. A merge validates both complete occupied fields before publishing aliases, parties, warrants or reports; a dry contacting front cannot hide a closed reserve.

`translate` validates the swept rows before writing an anchor, then translates rows, optional paths and snapshot once. Daily deployment, charge and flank share that guard. Legacy and saved marches stage their entry and validate every traversed leg before publishing movement or pursuit credit; previews publish nothing. Live synchronization rechecks the traversed legs, never their obstacle-crossing chord, and is idempotent. A column still carrying battlefield rows retains its admitted arrival or garrison-command halt point instead of snapping into a town or camp slot, including while a round is frozen. Existing time, camp and supply rules remain in force. At or ahead of the nominal line, an unengaged melee front takes a guarded straight step toward the nearest actual occupied row of an opponent already at its line; moving, charging and flanking opponents retain their routes. Exact reach and the metre-rounding neighbours admit it. A front already in contact keeps its point. Ranged standoff, pursuit bounds and uncommitted reserves retain their existing routes. Pending rounds freeze rows and movement. Withdrawal retains membership while either anchors or actual occupied rows remain inside encounter reach.

The reserve contribution in `engaged_permille` remains a strength factor. Incoming casualties and negative morale exposure instead use each target's reachable melee/ranged personnel shares; distant non-ranged reserves cannot inflict losses. Mixed equipment retains crew weighting. An actual incoming pair requires an attack or lawful local self-defence; a remote attacker cannot make two holders hurt each other. Context queries retain potential withdrawal arithmetic; actual round planning gates both casualties and negative morale by the active pair. Every new round freezes per-unit exposure alongside actions, costs and its RNG draw, and retries reuse that plan.

**Geometry boundary migration.** `geometry_version` is separate from living-cap and people-per-group versions. `MilitaryReorganization.reconcile` stages a geometry-only migration even after those versions are complete. At a safe boundary it validates existing rows, retaining already clear points and paths. Unsafe spacing is expanded using installed footprints, preserving personnel, equipment, IDs, counts and costs, translating row paths and rebuilding anchor snapshots. An internally overlapping field may use the complete deployment; invalid geometry, blocked ground or another field's occupied discs rejects the whole candidate with a reason. Repetition and JSON reload are inert. A running day or any frozen round defers migration. Historical frozen rounds retain their planned result; uncomputed rounds of that old day wait for its existing boundary instead of mixing geometry into saved day inputs. Subsequent rounds require admitted geometry.

**Group-size boundary migration.** `MilitaryReorganization.reconcile` checks live
battles independently of completed living-cap organization. Its private candidate
calls `BattleGroups.migrate_size` before publication: saved slot order is consumed
into configured-size groups, retaining the first surviving row's slot, point,
role and optional path. Other slots retire permanently; `group_next_slot` never
falls. Exact fit totals, integer points/paths, unique slots and facing are
validated before any candidate is published. `saved_size` validates the known
version and its matching size; saved metadata cannot override the configured
current people-per-group rule. One invalid battle rolls back the
whole candidate. Completed battles carry `group_size_version`, `group_size_men`
and a causal reason. Repeated migration and JSON loads are inert. A pending day
or round retains its frozen rows and saved size until the safe boundary; ordinary
refresh preserves their partial rows rather than regrouping them.

A living-cap partition of already current-size rows marks regrouping only inside
that private candidate, so a group crossing a child boundary is consumed into
canonical child groups before publication. The transient flag is removed by the
same boundary migration; it never turns ordinary refresh into regrouping.

Flank target snapshots use the target battle’s saved group size while its legacy
transaction remains frozen; nonbattle targets use the configured current size.

Group-size migration waits while any live round remains pending. New encounters
inside a resumed legacy day seed the same legacy size as its live battles, so
merges never mix group contracts before the common safe boundary. Living-cap
work on unrelated idle units retains its private-candidate publication rules.

Monthly wound recovery stages active-battle personnel and row growth on one detached candidate (a new rear row on closed ground takes the ground shift above). A rejected placement publishes neither people, slot counters nor recovery receipt; it may retry while the monthly marker remains unconsumed. Successful admission publishes personnel and rows together, retaining surviving slots and points. Pending rounds defer recovery of their participants until the frozen plan settles.

Its explicit reconciliation handles staged personnel only on detached current
worlds; a strictly validated pending descriptor requests future placement.
Neither partial candidates nor frozen deferred results are live battle inputs.

## Pure physical metrics

`BattleGroupGeometry` supplies the read-only metrics explicitly consumed by
legacy production placement, movement and combat.
`footprint` resolves `MapObjects.army_piece` against `unit_footprints.csv` and
returns a detached radius/pitch record. Missing pieces or a pitch smaller than
the diameter reject; there is no substitute radius or candidate-body dependency.

`pair` compares squared integer centre distance with the squared sum of the two
radii: strict overlap, inclusive edge-distance reach (radii plus caller-supplied
configured reach). Encounter discovery remains a separate policy. `segment_disc`
tests a heterogeneous blocking disc against an open shot segment: interior
tangency blocks, endpoint-only tangency does not, endpoint overlap does. Its
`tangent_blocks=false` mode tests swept occupied space, allowing tangency.
A zero-length segment tests strict endpoint overlap.

`envelope` expands the actual rounded row centres by their piece radius and
returns world-axis extrema, width and depth, never a nominal slot count.
`rigid_step` checks a straight translation's inclusive distance budget, existing
internal separation, and every swept row disc against supplied stationary
blocking discs. It returns the translated envelope but never writes anchors,
rows, paths or snapshots. It does not establish terrain clearance, a route,
concurrent obstacle motion, animation fit or production admission.

Points use two-element Arrays and row dictionaries (`x_m`, `y_m`), retaining
64-bit whole metres rather than narrowing world positions through `Vector2i`.
Whole finite JSON numbers are accepted; fractions and malformed rows reject.
Every query returns `ok`; invalid geometry or an unrepresentable intermediate
integer yields `ok=false` with a reason, never an apparently clear result.
Callers must reject that result. Signed sums, differences, squared lengths,
dot/cross products and their comparison products are checked before evaluation;
a mathematically representable final comparison can still reject when an
intermediate exceeds int64 (including negating its minimum). No float square
root or approximate fallback changes a boundary. These are arithmetic limits,
not configurable physical distances. Existing footprint calibration remains its
own input contract; this helper does not certify assets or animations.
