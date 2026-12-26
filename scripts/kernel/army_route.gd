class_name ArmyRoute
extends RefCounted
## A unit's place, its order and its route: the pack's metres, where a unit
## stands and faces, its pace, the march it is set on and the days it takes.
## The day's walking is ArmyMarch.


## The km a day a regiment's SLOWEST arm marches (ArmRule.km_per_day): horse
## waits for foot, and everyone waits for the guns. 0 for an empty banner.
static func base_pace_km(repo: DataRepository, reg: Unit) -> int:
	var slowest := 0
	for arm in repo.arm_rules:
		if reg.men(arm) <= 0:
			continue
		var km := repo.arm_rules[arm].km_per_day
		if slowest == 0 or km < slowest:
			slowest = km
	return slowest


## The march in TENTHS of a km a day: base_km x 10 x readiness / 1000.
static func pace_tenths(repo: DataRepository, base_km: int, supply_permille: int, morale: int,
		training: int) -> int:
	@warning_ignore("integer_division")  # whole tenths of a km
	return base_km * 10 * ArmySystem.readiness_permille(repo, supply_permille, morale, training) / 1000


## A regiment's march in km a day, from its arms, its state and the ground it
## stands on (weather-free); 0 for a regiment that is not the player's (no
## state) or has no one under arms.
static func speed_km_per_day(repo: DataRepository, state: GameState, code: String) -> float:
	var reg := Units.row(repo, code, state)
	var st := Units.record_or_start(repo, state, code)
	if reg == null or st == null:
		return 0.0
	# the ground it stands on now; the weather is its own line
	return pace_tenths(repo, base_pace_km(repo, reg),
		ArmyStores.supply_score(repo, st.supplies, ArmyStores.supply_use(repo, reg, state)),
		st.morale, st.training) / 10.0 \
		* float(ArmyStores.load_permille(repo, ArmyStores.carry_of(repo, st))) / 1000.0 \
		* float(ArmyTerrain.ground_permille(repo, reg, position_of(repo, state, reg), state)) / 1000.0 \
		* float(LawEffects.unit_pace_permille(repo, state, code)) / 1000.0 \
		* float(PrisonerBurden.pace_permille(repo, state, code)) / 1000.0


## --- Metres ---------------------------------------------
##
## A regiment's LIVE position is whole METRES on the pack's own measure —
## map_info's distance_scale in its distance_unit, the same measure the scale
## bar and the ruler show, so a day's march covers the distance the ruler
## says it does. It lives in GameState.regiments beside the morale; the
## pack's own x,y stay what the regiment STARTED from and are never written.
##
## Whole metres, and not pack pixels and not a float. Not pixels because a
## pack pixel is a kilometre here and a day's march would round to nothing;
## not a float because the save is JSON and "identical save + identical
## inputs => identical state" (architecture invariant 2) then rests on a
## float surviving a round trip through text. A day's march is
## pace_tenths x 100 metres, which is already a whole number, so nothing is
## lost by keeping the whole thing in metres.

## Where a regiment IS, in pack pixels: its marched position when it has one,
## else the pack's own row. Everything that draws or measures a regiment goes
## through this — the counters, the 3D pieces, the terrain it fights on — so
## a regiment on the road is somewhere else on every one of them at once.
## No unit (a code with no row) stands at the origin.
static func position_of(repo: DataRepository, state: GameState, reg: Unit) -> Vector2:
	if reg == null:
		return Vector2.ZERO
	var home := Vector2(float(reg.x), float(reg.y))
	if state == null:
		return home
	var code := reg.regiment_code
	var entry := Regiment.of(state, code)   # a foe's live place is its own
	if entry == null:
		return home
	return MapCoords.metres_to_pack(repo, entry.at())


## A battle stance taking hold: `stance_next` and its newest-wins
## `stance_order_id`; BattleSystem.settle_stances makes it the stance at the
## day's end. `facing` >= 0 is a whole degree the regiment faces (WarFront's
## frame); < 0 leaves the facing alone.
static func apply_hold(entry: Regiment, stance: String, facing: int, order_id: int) -> void:
	entry.stance_next = stance
	entry.stance_order_id = order_id
	if facing >= 0:
		entry.facing_deg = posmod(facing, 360)


## A hold parked for a march's arrival (`hold_after`) is dropped by any new
## order or a halt: a column caught on the road takes no front.
static func drop_hold(entry: Regiment) -> void:
	entry.hold_after = null
## The way a regiment of the crown FACES where it stands (WarFront's frame,
## a unit vector in pack px): ZERO while marching or with none set; a foe's too
## (a column halted before a unit faces it).
static func facing_of(state: GameState, code: String) -> Vector2:
	var entry := Regiment.of(state, code)
	if entry == null or entry.order == ArmySystem.ORDER_MARCH or entry.facing_deg < 0:
		return Vector2.ZERO
	return WarFront.facing_vector(entry.facing_deg)


## The way its piece is turned: its road while marching, else its facing.
static func piece_heading(repo: DataRepository, state: GameState, code: String) -> Vector2:
	var h := heading_of(repo, state, code)
	return h if h != Vector2.ZERO else facing_of(state, code)


## Whether a regiment currently occupies its saved, fully built physical camp.
static func camped(repo: DataRepository, state: GameState, code: String) -> bool:
	var e: Regiment = state.regiments.get(code)
	if e == null or e.camp_state == null or e.camp_state.phase != CampSystem.CAMPED:
		return false
	return e.camp_state.stands_at(e.at()) and ArmyGround.garrison_town(repo, state, code) == ""


## The order a regiment is under: "march", "garrison" or "standby" (no order).
static func order_of(repo: DataRepository, state: GameState, code: String) -> String:
	var entry := Units.record_or_start(repo, state, code)
	return entry.order if entry != null and entry.order != "" else ArmySystem.ORDER_STANDBY


## Where a marching regiment is headed, in pack pixels; its own position when
## it is not marching.
static func destination_of(repo: DataRepository, state: GameState, code: String) -> Vector2:
	var entry := Units.record_or_start(repo, state, code)
	if entry == null:
		return position_of(repo, state, Units.row(repo, code, state))
	return MapCoords.metres_to_pack(repo, Vector2i(entry.dest_x_m, entry.dest_y_m))


## The way a marching regiment faces, as a unit vector in PACK space (y down,
## as the pack's own coordinates are); Vector2.ZERO when it stands. The 3D
## pieces turn by this, so a column faces the road it is on.
static func heading_of(repo: DataRepository, state: GameState, code: String) -> Vector2:
	if order_of(repo, state, code) != ArmySystem.ORDER_MARCH:
		return Vector2.ZERO
	# the next point of its route, else the end
	var ahead := route_px(repo, state, code)
	var next := ahead[0] if not ahead.is_empty() else destination_of(repo, state, code)
	var away := next - position_of(repo, state, Units.row(repo, code, state))
	return away.normalized() if away.length() > 0.0001 else Vector2.ZERO


## Metres a regiment covers in one day: pace_tenths (tenths of a km) x 100,
## under the carried load (load_permille: a heavier train marches slower),
## then under the camp laws it follows (LawEffects.unit_pace_permille).
## 0 for a banner with no one under arms, which is why an order to march is
## refused for one rather than leaving it crawling toward a place forever.
## `carry` (days) prices another load than the standing order — the march
## confirm's rows; -1 is the regiment's own.
static func day_step_m(repo: DataRepository, state: GameState, code: String, carry := -1) -> int:
	var reg := Units.row(repo, code, state)
	var st := Units.record_or_start(repo, state, code)
	if reg == null or st == null:
		return 0
	@warning_ignore("integer_division")  # whole metres
	var step := pace_tenths(repo, base_pace_km(repo, reg),
		ArmyStores.supply_score(repo, st.supplies, ArmyStores.supply_use(repo, reg, state)),
		st.morale, st.training) * 100 \
		* ArmyStores.load_permille(repo, carry if carry >= 0 else ArmyStores.carry_of(repo, st)) / 1000
	@warning_ignore("integer_division")  # whole metres
	step = step * LawEffects.unit_pace_permille(repo, state, code) / 1000
	@warning_ignore("integer_division")
	return step * PrisonerBurden.pace_permille(repo, state, code) / 1000


## Metres a regiment covers TODAY: its
## day_step_m under the weather of the province it stands in and on the ground
## under it — on `abs_day` when given (the map's preview of the next day),
## else today.
static func day_march_m(repo: DataRepository, state: GameState, code: String, abs_day: int = -1) -> int:
	return day_march_at(repo, state, code, position_of(repo, state, Units.row(repo, code, state)), abs_day)


## day_march_m for a column standing at `at` (pack px): its day_step_m under
## that place's weather on the day and on its ground (ground_permille) — a
## march reads where the column IS each day.
static func day_march_at(repo: DataRepository, state: GameState, code: String, at: Vector2,
		abs_day: int = -1, carry := -1) -> int:
	var step := day_step_m(repo, state, code, carry)
	if step <= 0 or state == null:
		return step
	var kind := Weather.at(repo, state, at, state.absolute_day() if abs_day < 0 else abs_day)
	@warning_ignore("integer_division")  # whole metres
	step = step * Weather.speed_permille(repo, kind) / 1000
	if step <= 0:
		return step
	@warning_ignore("integer_division")  # whole metres
	return maxi(1, step * ArmyTerrain.ground_permille(repo, Units.row(repo, code, state), at, state) / 1000)


## Send a regiment to `dest` (pack pixels) through `waypoints` (pack px, in
## order). The kernel's only writer of a
## march order; ActionSystem calls it after ARMY_MARCH validates. The unit
## leaves its camp and, holding a seat, empties it (ArmyGround.leave).
static func set_march(repo: DataRepository, state: GameState, code: String, dest: Vector2,
		waypoints: Array = []) -> void:
	var wps: Array = []
	for w: Vector2 in waypoints:
		wps.append(MapCoords.pack_to_metres(repo, w))
	set_march_m(repo, state, code, MapCoords.pack_to_metres(repo, dest), wps)


## set_march in whole metres — the courier's order carries metres. The
## regiment keeps the road from where it stands NOW (`route_m`, route_m_of):
## through waypoints the curve (MarchRoute) and the waypoints still ahead
## (`waypoints_m`); without, the way round any ground it cannot climb
## (MarchPath) — and when the straight line is clear, no route at all.
static func set_march_m(repo: DataRepository, state: GameState, code: String, dest: Vector2i,
		waypoints: Array = [], march_already_done := false) -> void:
	ArmySystem.ensure(repo, state)
	if not state.regiments.has(code):
		return
	CampSystem.ensure_legacy(repo, state, code)
	var entry := Regiment.edit_of(state, code)
	entry.dest_x_m = dest.x
	entry.dest_y_m = dest.y
	entry.order = ArmySystem.ORDER_MARCH
	CampSystem.request_departure(state, code, state.absolute_day(), march_already_done)
	entry = Regiment.edit_of(state, code)
	if entry.camp_state != null and entry.camp_state.phase == CampSystem.PACKING:
		entry.march.departure = Regiment.Departure.new(dest, StateRecord.to_pairs(waypoints), state.absolute_day())
	drop_hold(entry)
	entry.unset("facing_deg")   # a column on the march faces its road
	for k: String in ["halted_by", "halt_day", "halt_aim_m", "road_blocked_by", "waited", "wait_on"]:
		entry.march.unset(k)          # a new march is no halt before anyone
	entry.unset("follow_foe")   # nor after anyone: ArmyAttack and the courier name the foe anew
	clear_route(entry)
	var here := entry.at()
	var route := route_m_of(repo, here, waypoints, dest, is_naval(repo, state, code))
	if not waypoints.is_empty() or route.size() > 1:
		entry.march.route_m = StateRecord.to_pairs(route)
	if not waypoints.is_empty():
		entry.march.waypoints_m = StateRecord.to_pairs(waypoints)
	if entry.march.departure == null:
		ArmyGround.leave(repo, state, code)


## Point a column's state row (a foe's, a retreat's) at `to` (whole metres)
## on the road set_march_m would give it through `waypoints` (a retreat's way round the field): the
## route it already walks is kept when it ends there (the hosts re-aim every day).
static func aim_entry(repo: DataRepository, entry: Regiment, to: Vector2i, naval := false, waypoints: Array = []) -> void:
	drop_hold(entry)
	for k: String in ["halted_by", "halt_day", "halt_aim_m", "road_blocked_by"]:
		entry.march.unset(k)
	var same := entry.order == ArmySystem.ORDER_MARCH and entry.dest_x_m == to.x \
		and entry.dest_y_m == to.y
	entry.dest_x_m = to.x
	entry.dest_y_m = to.y
	entry.order = ArmySystem.ORDER_MARCH
	if entry.march.departure != null:
		var departure := entry.march.departure
		departure.dest_x_m = to.x
		departure.dest_y_m = to.y
		if not same:
			departure.waypoints_m = StateRecord.to_pairs(waypoints)
	if same:
		return
	entry.unset("facing_deg")   # a new destination: no halt's facing
	clear_route(entry)
	var route := route_m_of(repo, entry.at(), waypoints, to, naval)
	if not waypoints.is_empty() or route.size() > 1:
		entry.march.route_m = StateRecord.to_pairs(route)
	if not waypoints.is_empty():
		entry.march.waypoints_m = StateRecord.to_pairs(waypoints)


## Lay the road of a column on the march again from where it stands now, through the waypoints still
## ahead to the destination it has: its order, and the front parked for its arrival, stay.
static func resume_road(repo: DataRepository, state: GameState, code: String) -> void:
	var entry := Regiment.edit_of(state, code)
	var waypoints := StateRecord.from_pairs(entry.march.waypoints_m)
	var route := route_m_of(repo, entry.at(), waypoints,
		Vector2i(entry.dest_x_m, entry.dest_y_m), is_naval(repo, state, code))
	entry.march.unset("route_m")
	if not waypoints.is_empty() or route.size() > 1:
		entry.march.route_m = StateRecord.to_pairs(route)


## Where a march of `reg` to `at` (pack px) ends, its waypoints too: a column sent to the water near a
## shore goes to that shore (MapEconomy.ashore). A fleet's end is as given.
static func march_end(repo: DataRepository, reg: Unit, at: Vector2) -> Vector2:
	if reg.is_naval:
		return at
	return MapEconomy.ashore(repo, at, repo.bal("army_march_shore_step_m") / MapCoords.metres_per_pack_px(repo))


## True for a fleet.
static func is_naval(repo: DataRepository, state: GameState, code: String) -> bool:
	return Units.is_naval(repo, code, state)


## The road from `from` (left off) through `waypoints` to `to`, whole metres —
## what a march through them walks: the curve through the waypoints
## (MarchRoute), each leg that would cross ground a column cannot climb
## replaced by MarchPath's way round it;
## [to] for a straight march with nothing in the way. A fleet (`naval`) keeps
## the curve as it is.
static func route_m_of(repo: DataRepository, from: Vector2i, waypoints: Array, to: Vector2i,
		naval := false) -> Array:
	var grid: MarchPath = null if naval else MarchPath.of_pack(repo)
	if waypoints.is_empty():
		return [to] if grid == null else grid.road(from, to)
	var pts: Array = [from]
	pts.append_array(waypoints)
	pts.append(to)
	var ctrl := MarchRoute.distinct(pts)
	var out: Array = []
	var legs := MarchRoute.legs(ctrl, int(repo.bal("army_route_sample_m")))
	for i in legs.size():
		var leg: Array = legs[i]
		if grid != null and not leg_clear(grid, ctrl[i], leg):
			leg = grid.road(ctrl[i], ctrl[i + 1])
		out.append_array(leg)
	return out


## True when a leg's samples, from `start`, cross no closed cell of `grid`
## but its two ends', and no water (MarchPath.walkable).
static func leg_clear(grid: MarchPath, start: Vector2i, leg: Array) -> bool:
	if grid == null:
		return true
	if leg.is_empty():
		return false
	var ends := [grid.cell_of(start), grid.cell_of(leg[leg.size() - 1])]
	var prev := start
	for p: Vector2i in leg:
		if not grid.walkable(prev, p, ends):
			return false
		prev = p
	return true


## The road a march from `from` through `waypoints` to `to` (all pack px) would
## walk, the start included, in pack px — the line the maps draw while it is
## planned (round a scarp). `naval` for a fleet's.
static func curve_px(repo: DataRepository, from: Vector2, waypoints: Array, to: Vector2,
		naval := false) -> PackedVector2Array:
	var out := PackedVector2Array([from])
	var wps: Array = []
	for w: Vector2 in waypoints:
		wps.append(MapCoords.pack_to_metres(repo, w))
	var route := route_m_of(repo, MapCoords.pack_to_metres(repo, from), wps, MapCoords.pack_to_metres(repo, to), naval)
	if waypoints.is_empty() and route.size() <= 1:
		out.append(to)
		return out
	for p: Vector2i in route:
		out.append(MapCoords.metres_to_pack(repo, p))
	return out


## The road still ahead of a marching regiment, pack px, ending on its
## destination ([] when it is not marching): its route's points, else the end.
static func route_px(repo: DataRepository, state: GameState, code: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	if order_of(repo, state, code) != ArmySystem.ORDER_MARCH:
		return out
	for p: Vector2i in path_of(Units.record_or_start(repo, state, code)):
		out.append(MapCoords.metres_to_pack(repo, p))
	return out


## The waypoints a marching regiment has still to pass, pack px.
static func waypoints_of(repo: DataRepository, state: GameState, code: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	if order_of(repo, state, code) != ArmySystem.ORDER_MARCH:
		return out
	for p: Vector2i in StateRecord.from_pairs(Units.record_or_start(repo, state, code).march.waypoints_m):
		out.append(MapCoords.metres_to_pack(repo, p))
	return out


## An entry's road ahead in whole metres: its route, else the straight line's
## end. A route that no longer ends on the destination (a writer that moved the
## end without set_march_m / aim_entry) is stale and walks the straight line.
static func path_of(entry: Regiment) -> Array:
	var route_m := entry.march.route_m
	if not route_m.is_empty():
		var last: Array = route_m.back()
		if int(last[0]) == entry.dest_x_m and int(last[1]) == entry.dest_y_m:
			return StateRecord.from_pairs(route_m)
	return [Vector2i(entry.dest_x_m, entry.dest_y_m)]


static func clear_route(entry: Regiment) -> void:
	entry.march.unset("route_m")
	entry.march.unset("waypoints_m")


## Halt where the regiment stands. Outside a battle a marcher settles as an
## arrival does; admitted battle rows retain their physical halt point.
static func set_garrison(repo: DataRepository, state: GameState, code: String) -> void:
	ArmySystem.ensure(repo, state)
	if not state.regiments.has(code):
		return
	var entry := Regiment.edit_of(state, code)
	var marching := entry.order == ArmySystem.ORDER_MARCH
	entry.order = ArmySystem.ORDER_GARRISON
	entry.dest_x_m = entry.x_m
	entry.dest_y_m = entry.y_m
	entry.march.departure = null
	entry.unset("follow_foe")
	drop_hold(entry)
	clear_route(entry)
	if marching and BattleSystem.battle_of(state, code) == null:
		ArmyGround.settle(repo, state, code)


## The facing from `at` toward `target` (whole metres): WarFront's whole degree.
static func facing_to(at: Vector2i, target: Vector2i) -> int:
	return WarFront.facing_deg(Vector2(target - at))


## Days still on the road, rounded up; 0 for a regiment that is not marching.
## Its own route walked, as it stands.
static func days_out(repo: DataRepository, state: GameState, code: String) -> int:
	if order_of(repo, state, code) != ArmySystem.ORDER_MARCH or day_step_m(repo, state, code) <= 0:
		return 0
	var st := Units.record_or_start(repo, state, code)
	var entry := Regiment.from_dict({"x_m": st.x_m, "y_m": st.y_m, "dest_x_m": st.dest_x_m,
		"dest_y_m": st.dest_y_m, "order": ArmySystem.ORDER_MARCH})
	if not st.march.route_m.is_empty():
		entry.march.route_m = st.march.route_m.duplicate(true)
	if st.camp_state != null:
		entry.camp_state = st.camp_state.clone() as Regiment.Camp
	if st.march.departure != null:
		entry.march.departure = st.march.departure.clone() as Regiment.Departure
	if MarchRoute.length_from(st.at(), path_of(entry)) <= 0.0:
		return 0
	return _days_walking(repo, state, code, entry, state.absolute_day() if state != null else 0)


## Whole days for a regiment to march from `from` to `to` (pack px) through
## `waypoints` (pack px, along the curve it would walk) starting on
## `start_day` (today when -1) under the load `carry` (days; -1 its own):
## the march walked day by day exactly as march_day will walk it
## (march_one), each day on the ground and in the weather where the column
## then stands — the weather is a seeded function of the day, so the figure
## is the day it will arrive, unless it meets a foe or a friend on the march.
## A regiment of the crown goes round its own side's camps (MarchGround.camps_beside). 0 for a regiment that cannot move. `max_days` >= 0
## stops the walk there (the figure is then min(the true days, max_days)): a
## caller that only needs to know "more than N" (EnemyAi's supply reach) walks
## N + 1 days, never army_march_days_cap.
static func march_days_between(repo: DataRepository, state: GameState, code: String, from: Vector2,
		to: Vector2, start_day: int = -1, waypoints: Array = [], carry := -1, max_days: int = -1) -> int:
	if day_step_m(repo, state, code, carry) <= 0:
		return 0
	var a := MapCoords.pack_to_metres(repo, from)
	var b := MapCoords.pack_to_metres(repo, to)
	if a == b and waypoints.is_empty():
		return 0
	if not BattleRetreat.may_withdraw(state, code):
		return _days_cap(repo, max_days)   # its battle keeps it: no day of the walk moves it
	var entry := Regiment.from_dict({"x_m": a.x, "y_m": a.y, "dest_x_m": b.x, "dest_y_m": b.y,
		"order": ArmySystem.ORDER_MARCH})
	if carry >= 0:
		entry.carry_days = carry
	var wps: Array = []
	for w: Vector2 in waypoints:
		wps.append(MapCoords.pack_to_metres(repo, w))
	var route := route_m_of(repo, a, wps, b, is_naval(repo, state, code))
	if not waypoints.is_empty() or route.size() > 1:
		entry.march.route_m = StateRecord.to_pairs(route)
	var day := (state.absolute_day() if state != null else 0) if start_day < 0 else start_day
	var unit := Regiment.of(state, code)
	if unit != null and unit.camp_state != null and unit.x_m == a.x and unit.y_m == a.y:
		entry.camp_state = CampSystem.forecast_departure(unit.camp_state, day, true)
	return _days_walking(repo, state, code, entry, day, max_days)


## Days an `entry` (a copy) takes to arrive, walked from `day`.
static func _days_walking(repo: DataRepository, state: GameState, code: String, entry: Regiment,
		day: int, max_days: int = -1) -> int:
	var cap := _days_cap(repo, max_days)
	var ground: MarchGround = MarchGround.camps_beside(repo, state, code) if state != null and state.regiments.has(code) else null
	for n in range(1, cap + 1):
		var walked := ArmyMarch.march_one(repo, state, code, entry, day + n - 1, ground)
		if walked.arrived:
			return n
		if walked.held:
			# ponytail: nothing in a forecast ends the battle, so a held column never
			# arrives — the cap at once, not cap days of rigid steps (minutes of
			# work while the march confirm waits). A step refused only at today's pace is not retried.
			return cap
	return cap


## The most days a forecast counts: army_march_days_cap, or `max_days` (>= 0) if fewer.
static func _days_cap(repo: DataRepository, max_days: int) -> int:
	var cap := int(repo.bal("army_march_days_cap"))
	return cap if max_days < 0 else mini(cap, max_days)


## Whole days, rounded up, for a regiment to march `metres` at today's pace
## where it stands (day_march_m, the weather in): the card's "days out" and
## the aim ruler's figure, so the two agree. 0 for a regiment that cannot move.
static func march_days(repo: DataRepository, state: GameState, code: String, metres: float) -> int:
	var step := day_march_m(repo, state, code)
	if step <= 0:
		return 0
	return int(ceil(metres / float(step)))


## Whether a column halted before a unit (ArmyMarch.halt_before) is still in
## its standoff: bound for the same `to` it was, its enemy still obstructing
## the onward road, or its friendly blocker beside the target camp.
## Such a column is not re-aimed (a new aim_entry would wipe
## its halt and facing); a changed target, or a blocker gone, releases it.
static func stands_halted(repo: DataRepository, state: GameState, code: String, e: Regiment, to: Vector2i) -> bool:
	if e.march.halted_by == "" or e.march.halt_aim_m.is_empty():
		return false
	var aim: Array = e.march.halt_aim_m
	if int(aim[0]) != to.x or int(aim[1]) != to.y:
		return false
	var b := e.march.halted_by
	var be := Regiment.of(state, b)
	if be == null or ArmySystem.living_count(repo, state, b) <= 0:
		return false
	var reach := int(repo.bal("army_spread_reach_m"))
	var here := e.at()
	if not MapCoords.within_m(here, be.at(), reach):
		return false
	# A displaced enemy releases the march; friendly camps hold their target slot.
	var theirs := Units.realm_of(repo, b, state)
	if theirs != repo.resolve_realm("raider_realm"):
		var radius := ArmyGround.unit_radius(repo, Units.row(repo, code, state)) \
			+ ArmyGround.unit_radius(repo, Units.row(repo, b, state))
		return MarchClearance.first_entry(here, [to],
			[be.at()], [radius]) != null
	return MapCoords.within_m(here, Vector2i(aim[0], aim[1]), reach)
