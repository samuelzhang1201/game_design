# Battle groups

`BattleGroups` saves each unit's fit personnel as independent `battle_group_size` rows (the last is the remainder): `{slot, count, role, x_m, y_m}`. Slots never recycle; `group_next_slot` exceeds every assigned identity. Losses trim tails, growth fills the last row then appends reserves behind the rear; surviving points and optional `path_m` persist. `group_anchor_m` is the committed anchor snapshot. Refresh stages rows and slot counters before publication. Before any placement check (and again after an overlap-only deployment relayout), `BattleGroups.onto_ground` moves each row this refresh creates that stands on closed ground to the nearest clear point of its unit's own pitch lattice (across/back from its facing) within `battle_deploy_ground_rings` pitches, reached by an open line from where it stood, that overlaps no row of this or any other field (units in code order; nearest first, then same rank, rear before front, across ascending); an admitted or clear row never moves and the field is never relocated for terrain. No such point rejects the whole candidate with a reason (`refresh(..., why)`) before anchors, slots or versions publish; occupied-disc conflicts reject it as before. Only a seed whose own rows overlap (an initial disc-overlap rejection, or a ground failure among overlapping rows) may try the existing complete deployment. A new contact so rejected starts no battle, halts no one and consumes no id; `BattleSystem._decline` journals `{kind: "declined", battle_id: -1, ..., reason}` (the letter's `battle_declined` line) once per standoff, `contact_declined` on the player's regiment holding the last declined day per foe. Geometry migration (below) keeps rejecting blocked rows.

Production layouts (`BattleGroups.layout`) put every unit in ONE fixed block, `BattleFormation.DEFAULT`'s 5 files x 2 ranks whatever its formation (owner R-H), at the drawn piece's `unit_footprints` pitch on both axes: diameter + `unit_body_gap_m`, nearly shoulder to shoulder, never overlapping. Deployment projects the actual saved row offsets plus each piece radius onto the battle axis and across it; only a unit without physical rows uses freshly rounded formation slots. The admitted whole-degree `deployment_axis_deg` stays fixed while a unit flanks. A seated or captured opponent keeps its actual occupied front, so the moving side reserves the full clearance against that fixed front. Opposing fronts retain `battle_line_gap_m` between occupied envelopes; friendly units' complete envelopes stand abreast in sorted code order. Initial overlapping participants may form this validated deployment before the new battle is published. A joiner (a unit with no saved rows in a battle that has them) whose rows overlap takes its own deployment target the same way — its side's line end once places are saved (the stand-off below) — while every unit already on the field holds its rows; its rows and anchor snapshot translate together, its anchor is written once admitted, and any remaining overlap or blocked ground still declines it. A conflict with another field refuses admission instead of relocating that field. Empty fit rosters draw no rows; fractional final groups still draw one complete piece. A deployed unit's march clearance covers its saved rows (`ArmySystem.clearance_blockers`); a column in `battle_retreat` falls back to its undeployed radius, because it is leaving that ground and `BattleGroups.motion` still keeps its rows off every disc. A withdrawing column (`battle_retreat`, `disengaging`, or a homeward host) also goes round an enemy on its road instead of halting before it, the one exception to "an enemy is never gone round"; it still halts when its destination is occupied or inside the way round.

## The stand-off

Spec `2026-12-03-battle-standoff-and-lanes-design.md` (owner: 先列队对峙，再参与战斗; 引擎拉开; 完全不参战). A FIELD battle begun under it (`BattleGroups.standoff_on`: `battle_standoff_days` > 0, no town, the `standoff` flag or no round fought yet; a battle already fighting with no flag is an older save and keeps the old rules) stands its lines `battle_standoff_gap_m` apart instead of `battle_line_gap_m`, which stays the room between units abreast. `deploy_day` sets the flag and freezes `deployment_axis_deg` the first day, then records `formed_day[code]` the first day a unit's anchor does not move (on its line, or stopped short — formed where it stopped); a day with no deployment step (a unit withdrawing, a round pending) forms every unit where it stands, so a battle can never stay "Forming". A formed unit's place is saved as `line_slot_m[code]` = [across, behind the battle's place] (whole metres) and never re-laid; the gap is at least `battle_group_contact_m` + `battle_charge_runup_m`, so a mounted unit closing from its line earns its charge. `BattleGroups.standing_off` is the one predicate ("" or the reason: forming, or standing off until `formed_day` + `battle_standoff_days`). While it holds, `BattleTaskSystem.combat_action` gives HOLD (`standoff`, the reason; retreat and rout still win), `deploy_day` / the candidate twin never close the unit, and `BattleSystem.participants` leaves it out of the round: no power, no loss, no morale, no exit from the round's odds or rout, never shot at nor shooting (`BattleRanged.counts`, `incoming_permille`), never charged or closed on (`BattleCharge.target`, `_close_front`), out of `combat_context`; a unit standing off in contact draws back to its line; a side with no participant fights no round and draws nothing. The fight is joined in the MIDDLE (owner 2026-12-05: 战斗开始后快速行进到战场双方战斗; 混战战场就是双方对峙的中间那一块; `BattleGroups.meeting`): once both sides have a unit in the round and a melee one of them attacks, every unit of BOTH sides that is clear of its stand-off steps (`battle_standoff_gap_m` − `battle_group_contact_m`) / 2 forward of its line — where a battle with no stand-off deploys, fronts in contact about the battle's place — the holders too; `_deploy_steps` steps them up first, both sides, so an attacker then closes (`_close_front`, with what is left of its day's step) on a foe already there. Not stepping up: a ranged unit (its own distance, `standoff_back`), a reserve, a unit under any task but an attacking advance, a seated or captured one, a unit standing off, and a mounted attacker, which charges from its line; an attacker closes on to one of these where it stands. With nobody attacking, a unit not in contact goes back to its line. `line_offset_m` gives the view where a unit's saved place lies from where it stands now. A newcomer (no saved place while its side has some; before any is saved, no `formed_day`) takes the end of its side's line nearer where it stands, its front dressed on the saved units' front surface. `BattleMerge._fold_standoff` unions the formed days; a fought older battle's units count as formed on day 0. The view's per-unit phase is `BattlePresentation.unit_phase` (`forming`: standing off with no formed day; `standoff`: standing off, or clear but no `round` event in `report_events` lists it yet; `fight`: a round took it; a fought battle with no round in its journal counts every clear unit as fighting).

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


The opt-in passive `UnitBodies` candidate API is documented in
`guide/cluster_formations.md`. It validates and transfers existing body rows
without calling ordinary `BattleGroups.refresh` or changing production lifecycle.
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

## Candidate lawful body contact

`BodyBattleContact.query_candidate(repo, source, battle_id, unit, enemies,
boundary)` is a read-only query on an admitted current-body world. It resolves
battle aliases, requires an actual source member and unique sorted hostile
battlefield targets, and rejects absent stores, duplicate owners and invalid
boundaries without repairing them. Targets on another live field retain both
fields' bilateral source-party protections. Received attack/pursuit laws,
ceasefire, restrained tactics and protected withdrawal filter outgoing pairs
with a readable reason;
physical occupancy remains unchanged. Frozen or otherwise unadmitted inputs
return a query error rather than apparently valid zero contact.

Contact uses checked squared integer centre distances between the sum of the
installed radii and that sum plus `battle_group_contact_m`, inclusively, with
an open land segment between the rows. Overlap errors; blocked ground yields
no pair. Row roles grant no reach and do not suppress real physical contact.
The closed result is `{status,reason,error,battle_id,unit,fit,engaged,pairs}`;
pairs sort by own unit/slot then target unit/slot. Each own row contributes its
actual personnel once across all touching targets, including the partial last
row. Querying changes no state, RNG, law parties, rows or costs. This candidate
entry does not discover/merge battles or replace production melee damage.

`BodyBattleContact.exposure_candidate` has the same closed result and pair
schema but skips the outgoing law/agreement filter: its `engaged` is the unit's
physically contactable personnel, once per identity. It is defensive evidence,
never permission to attack, and a protected pair cannot erase exposure to an
unprotected opponent. Capture is not a filter there: a captured body still
occupies its disc. `BattleGroups.melee_counts(repo,state,battle,unit,enemies)`
is CF06's three-field `{engaged,fit,reason}` adapter over the lawful query at the
state's own boundary (its saved battle day, or the safe boundary with no day open).
A rejection returns `-1` counts and a `Rejected:` reason, never a legitimate zero;
there is no front/reserve fallback. Neither entry replaces production damage.

## Candidate contact enrollment

`BodyBattle.plan_candidate` / `commit_candidate` accept the closed
`contacts`, `enter`, `merge` and advance-stage `withdraw`, `end` and `cancel` requests from the CF05 contract at an admitted contact
boundary. Planning leaves the source unchanged; commit independently replans
and compares the entire canonical plan before publishing one detached state.
Unsupported requests error; valid other stages and frozen rounds/decisions
defer. Raw corruption errors before deferral. Ordinary encounter/day dispatch
continues to use the existing production lifecycle.

Discovery tests lawful physical surface contact through `BodyBattleContact` on
private exact transfers. It uses existing stable founder sides, received laws,
doctrine, town/siege exclusions and enrollment reports. Reinforcement validates
canonical membership, side capacity and every allegiance pair, freezes old
parties before appending the newcomer, and requires lawful contact in either
direction. Friendly frames and anchor proximity cannot start an encounter.
Distinct contacting fields merge through the candidate field union
(`guide/battle_merge.md`). The `contacts`, `enter` and `merge` requests run at
the contact stage, `withdraw` at advance.

Existing row identities, homes, counts, points, facing, paths, slot counters and
owner anchor/facing snapshots transfer without refresh, seeding or movement.
Halting changes received command metadata, never a pose. Active movement closes
through the accepted Q-boundary helper before any enrollment. Only private
staging endpoints are resealed for the existing transfer/query validators;
the original endpoint is validated first and the enclosing transaction consumes
one sequence and seals one final plan/endpoint receipt. Failed private transfers
or queries discard the whole staged field, reports and counters.

`enter` retains contact stage and has no discovery payload. `contacts` freezes
the canonical live unprocessed round queue, preserving the daily unit barrier;
no eligible fields yields advance. It creates no acknowledgement, damage or
public day driver. Latest exact-plan direct/JSON retries validate the saved
endpoint and return a detached no-op; stale or changed inputs reject. The
existing hash context still requires its accepted per-arm policy binding;
isolated injected test policies certify neither installed art nor live play.

## Candidate deployment

`BattleGroups.deployment_intent_candidate` contributes only the existing unit's
anchor path to `BodyBattleMotion`'s exclusive deployment writer. It requires an
admitted move boundary, current measured bodies and supported locomotion policy;
missing rows or invalid controls error without refresh, seeding or repair. The
provider reads a detached copy of the sealed source; shared gait payment stays
in the transaction's staging copy. Planning changes no source or RNG.

Occupied-line targets project actual body offsets and measured radii, using
local scalar coordinates without narrowing world points. Internal homes, counts,
roles and identities never become tactical formation slots. Captured, seated,
packing, empty and reserved units hold with a reason; actual lawful contact holds.
Ranged standoff retains its existing reach policy. At the line, an eligible melee
unit can close toward an opponent already at its line using actual surface reach;
a moving, charging or flanking opponent keeps its own writer. Closed swept ground
holds rather than substituting an unsafe straight fallback.

The collector installs this provider by default and caps it by the same daily
walk quotient and deployment quotient. All battlefield members and stationary
peers enter one full-Q TIME reservation, with their real circles, pivots and
terrain checks; an empty disc gap is not a unit rectangle. The existing outer
commit settles only actual common route-prefix anchor progress and seals the
complete endpoint. Direct/JSON retries add no preparation, movement or cost.
Ordinary `translate`, `follow_anchor` and day dispatch retain their production
entrances until the later atomic activation. Isolated test policies certify
candidate arithmetic only, not installed animation or live play.

## Candidate withdrawal

`BattleSystem.retreat_intent_candidate` is the default exclusive withdrawal
provider. Received retreat, an existing withdrawal or the routed side selects
that writer; a request reason alone supplies no authority. It uses the existing
retreat route, morale/store abandonment and departure rules on private staging.
A whole desired route must have a safe destination outside the opponents'
anchor and occupied-disc encounter reach and clear full-radius terrain. Missing
safe ground yields a reasoned hold at the existing pose without abandonment.
Protected enemies remain occupied obstacles in the same shared TIME sweep.

The enclosing union transaction stages withdrawal costs once, pays gait once,
and settles only the minimum actually reached ordered route prefix. Unreached
route points remain in the received march snapshot for subsequent slices; body
identities, partial counts and next-slot counters do not change. A blocked rear
guard retains battle ownership and normal lawful incoming exposure. No provider
moves rows, removes membership, adds personnel losses or grants an attack.

`BodyBattle` additionally accepts the exact CF05 `withdraw` request at advance.
It validates the original endpoint, legal retreat and actual anchor/body
separation, transfers the exact store and anchor/facing snapshots to owner zero
through `UnitBodies.transfer_battle_candidate`, then freezes the departure report
and journal. The battle remains live for its separate terminal consumer. Frozen
rounds/decisions and unseparated or unsafe departures defer unchanged; malformed
requests and stale/forged receipts error without publication. Exact latest-plan
retries through direct and JSON saves are detached no-ops. Ordinary day writers,
damage and campaign activation remain separate entrances.

## Candidate terminal release

`BodyBattle` accepts the closed CF05 `{kind:"end"|"cancel",battle_id,reason}`
request at advance (a nonempty reason; the request is not authority). `end`
needs a field that is already over, a side emptied by exits, and words it as
production does (`rout_attacker` / `rout_defender` when a side routed, else
`emptied`); a field with both sides occupied defers. `cancel` is the call-off
(`called_off`). On private staging every member's exact store, anchor and
facing transfers to owner zero through `UnitBodies.transfer_battle_candidate`
first, an empty zero-fit store included, then `BattleSystem._end` runs with the
recorded sides: warrants become terminal receipts with their reservations
released, the end event and outcome are noted and the immutable report is
snapshotted. Only then is the field deleted and dropped from the exhausted
advance queue (its index shifts; `processed_battle_ids` keep it). The event is
journaled with the request's reason. No personnel, death, capture or cost is
invented; RNG is untouched. A frozen round or decision or another stage defers; a
safe-boundary release (allowed by the contract) is not implemented yet and also
defers; a missing repo, unknown or non-canonical field and malformed
request error. Any failure discards the whole staged world. Ordinary `call_off`
and `step_battle` are unchanged.

## Candidate day driver

`TickEngine.begin_body_battle_candidate` / `step_body_battle_candidate` (bodies in
`BodyBattle.begin_candidate` / `step_candidate`) drive one isolated candidate
day; ordinary `resolve_day` never dispatches here. Begin is the CF05 `begin`
request at the safe boundary: it freezes the accepted march setup (a budget for
every non-naval unit, battle-owned and holding peers included; march entries for
marching units) into a fresh `day_resolution.body_battle` at move, consumes one
outer operation and returns no plan; on a frozen day it defers. Each step runs
exactly one transition through the existing transactions: move (the union
sweep), `contacts`, then at round the current field's `round_ready`, and at
advance an `end` for a field with an emptied side, else a `withdraw` that
completes, else `advance` (clear both queues, next slice, `complete` at the
count). Complete defers; it is not tomorrow.

`round_ready` acts only on `battle_ids[battle_index]`. A new encounter first
publishes its existing decision token and returns `blocked`; the `acknowledge`
request consumes exactly that token and keeps the queue. Then readiness saves
`battle.body_round` (token `bodyround:<id>:<day>:<rounds + 1>`, this slice's
closed motion receipt, the field's lawful pairs from `BodyBattleContact` and
their digest, every member's `BattleSystem.unit_action`, and the basis hash over
bodies, personnel, rosters, entries, battles without round envelopes, aliases,
tasks, laws, diplomacy, closed motion and the terrain/policy context; the outer
sequence and receipt are not in it) and returns `blocked`. It draws no RNG and
applies no damage or cost. Until the CF06 consumer settles it, every step returns
`blocked` on an identical basis and errors on a changed one. A merge
canonicalizes `processed_battle_ids`, so no unit resolves twice through an alias.

## Candidate power and incoming exposure

CF06's candidate arithmetic (`docs/reviews/cluster-formations/cf06-power-contract.md`).
`BattleSystem.candidate_power` takes a source's union of eligible melee (M) and
direct-fire (J) personnel from `BattleRanged.counts_candidate` and runs the
ORIGINAL equipment chain once through `BattleStrength.unit(..., melee, firing)`:
each arm uses E = M (ranged/machinery E = M + J) in
`BattleStrength.arm_power` (m0 = trunc(N·E·H·1000/(C·F)), one arm-base and one
upward development rounding per arm), quality on the summed equipment, then the
usual categories. With E = F it equals the full-personnel path; zero eligible
personnel is zero before any clamp, and a legacy `contact:` factor is refused,
since E already is the participation. Defence keeps the full H chain.
`BattleSystem.candidate_sources` admits, per target, only opposing units with a
positive eligible equipped numerator (H > 0, C > 0), so remote, protected or
blocked opponents neither create nor dilute exposure. `BattleStrength.exposure`
is trunc(Σ(1000·M_t + R·J_t)/ΣF) over those sources (0 when none) and
`BattleSystem.candidate_context` classifies withdrawal/pursuit, then ranged by the
arm-by-arm crew numerator, then shock by earned impact, then melee, applies the
exposure once and the target's authored event exposures in order;
`BattleStrength.loss_rate` freezes trunc(tier loss · context / 1000).

**`placement` is the hot validator** (every refresh, march leg, deploy step and merge pass): a row of another field is tested only against the battle's own rows, and only when its disc reaches into their bounds; two "plain" rows (whole coordinates and radii under `PLAIN_M`) are tested by the integer overlap in place, anything else by `BattleGroupGeometry.pair`. Its answer, errors and their order are `pair`'s — `test_battle_groups.gd` holds the first form as the reference. `motion` likewise hands `rigid_step` only the rows whose discs reach into the moving rows' sweep (start and end of every row, grown by the piece radius); a row that is not plain is always handed over.
