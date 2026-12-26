class_name ArmyGround
extends RefCounted
## The ground the units hold: who defends a town, what every unit stands on, and how one settles,
## leaves its camp, takes a seat or is moved out of another's way. Where a camp may stand is
## CampSlots', who holds a seat ArmySeats'.


## The town a player's land unit DEFENDS (the enemy's town battles and
## sieges):
## the town whose seat it holds (ArmySeats.seated_in) or whose camp it stands in
## (ArmySeats.camped_by) — a town and its camp are invested together, whatever the
## standing order — else a held town within whose reach it stands under a
## garrison order (a column halted there). Only the seat fights from the
## works (ArmyTerrain.works_of); the camp fights on the field's ground. ""
## on the march, in the field, and for a foe, a fleet or another kingdom's unit.
static func garrison_town(repo: DataRepository, state: GameState, code: String) -> String:
	if state == null or not state.regiments.has(code):
		return ""
	var order := ArmyRoute.order_of(repo, state, code)
	if order == ArmySystem.ORDER_MARCH:
		return ""
	var town := ArmySeats.seated_in(repo, state, code)
	if town == "":
		town = ArmySeats.camped_by(repo, state, code)
	if town != "" or order != ArmySystem.ORDER_GARRISON:
		return town
	var reg := Units.row(repo, code, state)
	town = ArmyTerrain.town_of(repo, reg, state)
	return town if town != "" and ArmySeats.holds(repo, state, reg.kingdom_code, town) else ""


## The ground every OTHER land unit holds now, metres — a column on the march
## too (it stands somewhere, and clearance counts it); a fleet none. Built per
## settle (arrivals are rare), never per frame.
static func held_taken(repo: DataRepository, state: GameState, except_code: String) -> Dictionary:
	var taken := CampSlots.new_taken(repo)
	var all := ArmySystem.roster(repo, state)
	for c: String in all:
		var r: Unit = all[c]
		if c != except_code:
			take_unit(repo, state, taken, r)
	return taken


## Hold the ground the unit of roster row `reg` stands on; a fleet holds none.
static func take_unit(repo: DataRepository, state: GameState, taken: Dictionary, reg: Unit) -> void:
	if not reg.is_naval:
		CampSlots.take(taken, MapCoords.pack_to_metres(repo, Units.position_of(repo, state, reg)), CampSlots.unit_radius(repo, reg))


## Those of `codes` whom a battle left inside another unit's clearance (its blocks pass through one
## another) each go to the free slot nearest to where they stand; one on the march goes on from
## there by the way it was ordered (ArmyRoute.resume_road). A unit on a town's seat keeps it, and one with no free slot its place.
static func open_out(repo: DataRepository, state: GameState, codes: Array) -> void:
	if not CampSlots.clearance_on(repo):
		return
	for code: String in codes:
		var entry := Units.record(state, code)
		if entry == null or ArmySystem.living_count(repo, state, code) <= 0 or ArmySeats.seated_in(repo, state, code) != "":
			continue
		var at := Units.at_m(repo, state, code)
		var reg := Units.row(repo, code, state)
		var taken := held_taken(repo, state, code)
		if CampSlots.is_clear(repo, taken, at, CampSlots.unit_radius(repo, reg)):
			continue
		var slot := CampSlots.free_slot(repo, at, Units.arm_of(repo, reg), taken, "", true, at, 1)
		if slot == CampSlots.NONE:
			continue
		entry = Regiment.edit_of(state, code)
		if entry.order != ArmySystem.ORDER_MARCH:
			put(entry, slot)
			continue
		entry.x_m = slot.x
		entry.y_m = slot.y
		ArmyRoute.resume_road(repo, state, code)


static func put(entry: Regiment, p_m: Vector2i) -> void:
	entry.x_m = p_m.x
	entry.y_m = p_m.y
	entry.dest_x_m = p_m.x
	entry.dest_y_m = p_m.y


## A unit has ARRIVED (ArmyMarch.march_day) or halted on the road
## (ArmyRoute.set_garrison): it takes an empty seat of a held town it
## stands in the reach of, else the first free slot round the town, or round
## the point it reached in the field — outside the town's reach, on any
## terrain when the free ground is all blocked (a mountain hold, as the split
## places); with none free it holds the point it reached. Its
## camp_town is the town, "" in the field. `near_m` (a halt point) makes it the
## camp slot nearest that point (CampSlots.free_slot). A column halted short of a held
## town it was bound for (its `halt_aim_m` within that town's reach),
## within army_spread_reach_m of the town's point, camps by that town as a
## host spreads round its target: the free slot nearest its
## halt point inside that circle; with none free there, in the field.
## A seat it holds it gives up first: where it stands now decides, and on the seat's own point it
## takes it again.
static func settle(repo: DataRepository, state: GameState, code: String, near_m := CampSlots.NONE) -> void:
	var entry: Regiment = state.regiments.get(code)
	var reg := Units.row(repo, code, state)
	if entry == null or reg == null or reg.is_naval:
		return
	__give_up_seat(state, code)
	var here := entry.at()
	var kingdom := reg.kingdom_code
	var town := ArmyTerrain.town_at(repo, MapCoords.metres_to_pack(repo, here))
	if town != "" and not ArmySeats.holds(repo, state, kingdom, town):
		town = ""
	var arm := Units.arm_of(repo, reg)
	var aim: Array = entry.march.halt_aim_m
	if town == "" and near_m != CampSlots.NONE and aim.size() == 2:
		var bound := ArmyTerrain.town_at(repo, MapCoords.metres_to_pack(repo, Vector2i(int(aim[0]), int(aim[1]))))
		var reach := int(repo.bal("army_spread_reach_m"))
		if bound != "" and ArmySeats.holds(repo, state, kingdom, bound) \
				and MapCoords.dist2(here, MapManors.town_point_m(repo, bound)) <= reach * reach:
			var point := MapManors.town_point_m(repo, bound)
			var held_now := held_taken(repo, state, code)
			var open_slot := CampSlots.free_slot(repo, point, arm, held_now, bound, false, near_m, 0, reach)
			if open_slot == CampSlots.NONE:
				open_slot = CampSlots.free_slot(repo, point, arm, held_now, bound, true, near_m, 0, reach)
			if open_slot != CampSlots.NONE:
				Regiment.edit_of(state, code).camp_town = bound
				CampLaws.on_settle(repo, state, code)
				put(Regiment.edit_of(state, code), open_slot)
				return
	__camp(repo, state, code, town, near_m)


## `code`, standing before `town`, which its kingdom has taken, camps by it as one that arrives there
## does: on its empty seat or in a camp round it.
static func camp_by(repo: DataRepository, state: GameState, code: String, town: String) -> void:
	__camp(repo, state, code, town, Regiment.edit_of(state, code).at())


static func __camp(repo: DataRepository, state: GameState, code: String, town: String, near_m: Vector2i) -> void:
	var reg := Units.row(repo, code, state)
	var arm := Units.arm_of(repo, reg)
	Regiment.edit_of(state, code).camp_town = town
	# it takes the newer of its own laws and the camp's
	CampLaws.on_settle(repo, state, code)
	var centre := MapManors.town_point_m(repo, town) if town != "" else Regiment.edit_of(state, code).at()
	var taken := held_taken(repo, state, code)
	# the seat is the town's point: taken only while no other unit stands within clearance of it
	if town != "" and ArmySeats.seat_of(repo, state, town) == "" \
			and (not CampSlots.clearance_on(repo) or CampSlots.is_clear(repo, taken, centre, CampSlots.unit_radius(repo, reg))):
		state.town_seat[town] = code
		put(Regiment.edit_of(state, code), centre)
		return
	var slot := CampSlots.free_slot(repo, centre, arm, taken, town, false, near_m)
	if slot == CampSlots.NONE:
		slot = CampSlots.free_slot(repo, centre, arm, taken, town, true, near_m)
	if slot != CampSlots.NONE:
		put(Regiment.edit_of(state, code), slot)


## A unit's march order has taken effect (ArmyRoute.set_march): it leaves
## its camp and, holding a seat, empties it. The seat stays empty 
## (no camped unit is moved in to fill it); a unit that arrives in
## the town (`settle`) or is ordered to it (ARMY_SEAT, `take_seat`) takes it.
static func leave(repo: DataRepository, state: GameState, code: String) -> void:
	# what it followed in camp marches on as its own: read while its
	# camp_town still names the camp
	CampLaws.on_leave(repo, state, code)
	if state.regiments.has(code):
		Regiment.edit_of(state, code).camp_town = ""
	__give_up_seat(state, code)


## No town's seat is `code`'s any more.
static func __give_up_seat(state: GameState, code: String) -> void:
	for town: String in state.town_seat.keys():
		if String(state.town_seat[town]) == code:
			state.town_seat.erase(town)


## Fill `town`'s empty seat from the units camped round it that are not on
## the march: the most infantry (ties to the earlier code), else the largest.
## The one chosen steps onto the town's point. Returns it, "" for none.
static func refill(repo: DataRepository, state: GameState, town: String) -> String:
	if ArmySeats.seat_of(repo, state, town) != "":
		return ArmySeats.seat_of(repo, state, town)
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	var pick := ""
	for pass_foot: bool in [true, false]:
		var best := 0
		for c: String in codes:
			if ArmySeats.camped_by(repo, state, c) != town:
				continue
			var r: Unit = all[c]
			var n := r.infantry if pass_foot else ArmySystem.headcount(repo, r)
			if n > best:
				best = n
				pick = c
		if pick != "":
			break
	if pick == "":
		return ""
	state.town_seat[town] = pick
	if state.regiments.has(pick):
		put(Regiment.edit_of(state, pick), MapManors.town_point_m(repo, town))
	return pick


## ARMY_SEAT delivered: `code`, camped by a held town, takes its
## seat; the unit that held it takes the newcomer's camp. False when `code`
## no longer camps by a town — the order lapses.
static func take_seat(repo: DataRepository, state: GameState, code: String) -> bool:
	var town := ArmySeats.camped_by(repo, state, code)
	if town == "" or not state.regiments.has(code):
		return false
	var held := ArmySeats.seat_of(repo, state, town)
	if held == code:
		return true
	var entry := Regiment.edit_of(state, code)
	var mine := entry.at()
	state.town_seat[town] = code
	put(entry, MapManors.town_point_m(repo, town))
	if held != "" and state.regiments.has(held):
		var other := Regiment.edit_of(state, held)
		put(other, mine)
		other.camp_town = town
	CampLaws.on_settle(repo, state, code)
	return true


## A seat whose town its holder's kingdom no longer holds is cleared. An empty
## seat is never refilled from the camp.
static func reconcile(repo: DataRepository, state: GameState) -> void:
	var towns := state.town_seat.keys()
	towns.sort()
	for town: String in towns:
		var reg := Units.row(repo, String(state.town_seat[town]), state)
		if reg == null or not ArmySeats.holds(repo, state, reg.kingdom_code, town):
			state.town_seat.erase(town)


## The player's regiments that GARRISON a town (garrison_town), in
## code order.
static func garrison_of(repo: DataRepository, state: GameState, town: String) -> Array:
	var out: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		if garrison_town(repo, state, String(c)) == town:
			out.append(String(c))
	return out


## Who defends `town`: the crown's garrison (garrison_of) while the
## crown holds it; else the holder's foes standing at it (not marching, at_town) with fit men,
## in code order, its militia among them. A garrison (`garrison_of`) defends its own town alone,
## from its post there (TownMilitia.at_post, its camp's too), however near it stands to the next.
static func defenders_of(repo: DataRepository, state: GameState, town: String) -> Array:
	var holder := MapOwnership.town_holder(repo, state, town)
	if holder == repo.resolve_realm("player_realm"):
		return garrison_of(repo, state, town)
	var out: Array = []
	var codes: Array = state.foes.keys()
	codes.sort()
	for c: String in codes:
		if ArmySystem.realm_of(repo, c, state) == holder \
				and state.foes[c].order != ArmySystem.ORDER_MARCH \
				and ArmySystem.fit_count(repo, state, c) > 0 \
				and (SiegeGround.at_town(repo, state, c, town) if state.foes[c].garrison_of == "" else TownMilitia.at_post(repo, state, c, town)):
			out.append(c)
	return out


## The foes the crown shuts up in a town it besieges, unit code -> town: the town's defenders
## (defenders_of) once besiegers are stationed there, without a host that came to its relief.
static func shut_in(repo: DataRepository, state: GameState) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for id: String in state.sieges:
		var rec := state.sieges[id]
		if rec.units.is_empty() or SiegeGround.stationed(repo, state, id).is_empty():
			continue
		for code: String in defenders_of(repo, state, rec.town):
			var foe := state.foes[code] if state.foes.has(code) else null
			var mind := HostMind.of(state, foe.host) if foe != null and foe.host != "" else null
			if mind == null or mind.target_kind != HostMind.KIND_RELIEF:
				out[code] = rec.town
	return out
