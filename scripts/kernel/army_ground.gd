class_name ArmyGround
extends RefCounted
## The ground a unit holds (clearance): every land unit holds ground — a column on the march too (`held_taken`), a
## fleet never — and no two stand within the sum of their arms' clearance radii (army_clearance.csv) of each other
## (MarchClearance, the march's side of the rule). Around a centre the camps lie on a hex lattice of
## army_slot_spacing_m, ring by ring (ring k has 6k slots, taken from the east counter-clockwise); a unit takes
## the first free slot at its arm's ring (data/army/army_split.csv start_ring) or further out. Ring 0 is a town's
## SEAT, never a camp; in the field it goes to whoever comes first. Round a TOWN the camps stand outside the
## walls: the arm's ring counts from the first past the town's reach.

## No slot (none free within army_slot_max_rings).
const NONE := Vector2i(-1, -1)
## The walk round a ring from its east corner: to NE, NW, W, SW, SE, E corners.
const _WALK := [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
	Vector2i(1, 0), Vector2i(1, -1)]


## Ring k's axial cells, east first, counter-clockwise on the map (y down).
static func ring(k: int) -> Array:
	if k <= 0:
		return [Vector2i.ZERO]
	var out: Array = []
	var at := Vector2i(k, 0)
	for side in 6:
		for i in k:
			out.append(at)
			at += _WALK[side]
	return out


## An axial cell's camp in whole metres around `centre_m`.
static func slot_m(centre_m: Vector2i, axial: Vector2i, spacing: int) -> Vector2i:
	return centre_m + Vector2i(int(round(spacing * (axial.x + axial.y * 0.5))),
		int(round(spacing * axial.y * sqrt(3.0) / 2.0)))


## The first ring an arm camps on (data/army/army_split.csv); 1 for an arm with no row.
static func start_ring(repo: DataRepository, arm: String) -> int:
	for row: Dictionary in repo.army_split:
		if String(row["arm"]) == arm:
			return int(row["start_ring"])
	return 1


## Whether the clearance rule is on (army_clearance_on).
static func clearance_on(repo: DataRepository) -> bool:
	return int(repo.bal("army_clearance_on")) > 0


## An arm's clearance radius in whole metres (data/army/army_clearance.csv); 0 off.
static func arm_radius(repo: DataRepository, arm: String) -> int:
	return int(repo.army_clearance.get(arm, 0)) if clearance_on(repo) else 0


## A unit's clearance radius: its chief arm's (a royal unit too); a fleet's 0.
static func unit_radius(repo: DataRepository, reg: Dictionary) -> int:
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return 0
	return arm_radius(repo, MapRegiments.regiment_arm(repo, reg))


## The largest radius of any arm.
static func max_radius(repo: DataRepository) -> int:
	var best := 0
	for arm: String in repo.army_clearance:
		best = maxi(best, arm_radius(repo, arm))
	return best


## An empty record of held ground: points bucketed by the pitch.
static func new_taken(repo: DataRepository) -> Dictionary:
	return {"cell": maxi(int(repo.bal("army_slot_spacing_m")), 1), "grid": {}, "max_r": 0}


## Hold the ground at `p_m` with a unit of clearance radius `radius`.
static func take(taken: Dictionary, p_m: Vector2i, radius := 0) -> void:
	var key := _bucket(taken, p_m)
	if not (taken["grid"] as Dictionary).has(key):
		taken["grid"][key] = []
	(taken["grid"][key] as Array).append(Vector3i(p_m.x, p_m.y, radius))
	taken["max_r"] = maxi(int(taken["max_r"]), radius)


## Give back ground `take` held: one unit of `radius` at `p_m`.
static func give_back(taken: Dictionary, p_m: Vector2i, radius: int) -> void:
	(taken["grid"].get(_bucket(taken, p_m), []) as Array).erase(Vector3i(p_m.x, p_m.y, radius))


static func _bucket(taken: Dictionary, p_m: Vector2i) -> Vector2i:
	var cell := int(taken["cell"])
	return Vector2i(floori(float(p_m.x) / cell), floori(float(p_m.y) / cell))


## Ground a unit of clearance `radius` may camp on: its whole piece on DRY
## land (`is_dry_disc`: the drawn shore, never cell_at's nearest land), not a
## blocked terrain, and no unit held within the sum of the two radii
## (`is_clear`). `any_terrain` waives the blocked terrains, for a
## town that stands among them (a mountain hold): its camps lie on the
## mountain, the one ground it has.
static func is_free(repo: DataRepository, taken: Dictionary, p_m: Vector2i,
		any_terrain := false, radius := 0) -> bool:
	# the units first: most ground refused is held, and that costs less to find than the shore
	if not is_clear(repo, taken, p_m, radius) or not is_dry_disc(repo, p_m, radius):
		return false
	return any_terrain or not repo.army_camp_blocked.has(ArmyTerrain.terrain_at(repo, ArmyRoute.metres_to_pack(repo, p_m)))


## The piece a unit of clearance `radius` draws round `p_m` (the radius is
## its drawn half extent, army_clearance.csv) stands on dry land: the centre
## and eight points round it at the radius (MapEconomy.is_dry).
static func is_dry_disc(repo: DataRepository, p_m: Vector2i, radius := 0) -> bool:
	if not MapEconomy.is_dry(repo, ArmyRoute.metres_to_pack(repo, p_m)):
		return false
	for i in 8 if radius > 0 else 0:
		var a := TAU * float(i) / 8.0
		var at := p_m + Vector2i(roundi(radius * cos(a)), roundi(radius * sin(a)))
		if not MapEconomy.is_dry(repo, ArmyRoute.metres_to_pack(repo, at)):
			return false
	return true


## No unit held within the sum of the two radii of `p_m` (half a pitch with
## the rule off), whatever the ground: a town's seat is its own point.
static func is_clear(repo: DataRepository, taken: Dictionary, p_m: Vector2i, radius := 0) -> bool:
	var on := clearance_on(repo)
	var cell := int(taken["cell"])
	var half := float(cell) / 2.0
	var reach := maxi(1, ceili(float(radius + int(taken["max_r"])) / float(cell))) if on else 1
	var home := _bucket(taken, p_m)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			for q: Vector3i in (taken["grid"] as Dictionary).get(home + Vector2i(dx, dy), []):
				var limit := float(radius + q.z) if on else half
				if Vector2(q.x - p_m.x, q.y - p_m.y).length() < limit:
					return false
	return true


## The whole rings a town's reach covers at `pitch`: ceil(reach / pitch), at
## least 1. A town's camps count their arm's ring from the last of them.
static func clear_rings(reach_m: float, pitch: int) -> int:
	return maxi(ceili(reach_m / float(maxi(pitch, 1))), 1)


## A town's reach in metres (data/army/army_town_reach.csv by its group).
static func town_reach_m(repo: DataRepository, town: String) -> float:
	var b: Dictionary = repo.burgs.get(town, {})
	return float(repo.army_town_reach.get(String(b.get("group", "")), 0.0)) * 1000.0


## The first ring a unit of `arm` camps on round `town` ("" in the field).
static func first_ring(repo: DataRepository, arm: String, town: String) -> int:
	if town == "":
		return maxi(start_ring(repo, arm), 1)
	var clear := clear_rings(town_reach_m(repo, town), int(repo.bal("army_slot_spacing_m")))
	return maxi(clear + start_ring(repo, arm) - 1, 1)


## Whether `p_m` lies within `town`'s reach, as ArmyTerrain.town_at measures it.
static func in_reach(repo: DataRepository, town: String, p_m: Vector2i) -> bool:
	var b: Dictionary = repo.burgs[town]
	var d := ArmyRoute.metres_to_pack(repo, p_m).distance_to(Vector2(float(b["x"]), float(b["y"])))
	return d <= ArmyTerrain.town_reach_px(repo, b)


## The slot a unit of `arm` takes around `centre_m`: in the FIELD (`town` "")
## the centre itself while it is free; else the first free slot at the arm's
## ring (first_ring) or further out, ring by ring — round a town never one
## within its reach, as a ring's mid-sides stand nearer than its corners —
## NONE past army_slot_max_rings. With `near_m` (not NONE) the slot taken is the
## nearest to that point among the FREE slots of the first ring that has any (a
## column halted before a unit camps on the side it came from), the ring's own
## order breaking ties. `from_ring` > 0 starts the search at that ring whatever the arm.
## `max_radius_m` >= 0 bounds every candidate to that circle round the centre.
## Round a town the slot lies in the town's own province while any ring has
## one there (a harbour's dry slots can cross a border), else anywhere.
static func free_slot(repo: DataRepository, centre_m: Vector2i, arm: String, taken: Dictionary,
		town: String, any_terrain := false, near_m := NONE, from_ring := 0, max_radius_m := -1) -> Vector2i:
	var radius := arm_radius(repo, arm)
	if town == "" and is_free(repo, taken, centre_m, any_terrain, radius):
		return centre_m
	if town != "":
		var home := String(repo.burgs[town].get("province_code", ""))
		var own := _ring_slot(repo, centre_m, arm, taken, town, any_terrain, near_m, from_ring, max_radius_m, radius, home)
		if own != NONE:
			return own
	return _ring_slot(repo, centre_m, arm, taken, town, any_terrain, near_m, from_ring, max_radius_m, radius, "")


static func _ring_slot(repo: DataRepository, centre_m: Vector2i, arm: String, taken: Dictionary,
		town: String, any_terrain: bool, near_m: Vector2i, from_ring: int, max_radius_m: int,
		radius: int, province: String) -> Vector2i:
	var spacing := int(repo.bal("army_slot_spacing_m"))
	for k in range(from_ring if from_ring > 0 else first_ring(repo, arm, town), int(repo.bal("army_slot_max_rings")) + 1):
		var best := NONE
		var best_d := -1
		for ax: Vector2i in ring(k):
			var p := slot_m(centre_m, ax, spacing)
			if max_radius_m >= 0 and MarchClearance.dist2(p, centre_m) > max_radius_m * max_radius_m:
				continue
			if town != "" and in_reach(repo, town, p):
				continue
			if province != "" and MapManors.province_of(repo, MapEconomy.cell_at(repo, ArmyRoute.metres_to_pack(repo, p))) != province:
				continue
			if is_free(repo, taken, p, any_terrain, radius):
				if near_m == NONE:
					return p
				var d := MarchClearance.dist2(p, near_m)
				if best_d < 0 or d < best_d:
					best = p
					best_d = d
		if best != NONE:
			return best
	return NONE


## A town's own point (its seat) in whole metres.
static func town_point_m(repo: DataRepository, town: String) -> Vector2i:
	var b: Dictionary = repo.burgs[town]
	return ArmyRoute.pack_to_metres(repo, Vector2(float(b["x"]), float(b["y"])))


## --- Seats and camps -----------------------------

## The seats in play: the campaign's, else — no state, or a state with no
## roster, as ArmySystem.roster reads it — the pack's opening ones.
static func _seats(repo: DataRepository, state: GameState) -> Dictionary:
	return state.town_seat if state != null and not state.army_roster.is_empty() else ArmySplit.seats_of(repo)


## Whether kingdom `k` holds `town` now (SiegeSystem.holder_of): its occupier
## while it is occupied (a town taken by siege, either side's: its province does
## not move, yet the old holder's units hold no seat or camp by it until it is
## freed, and the occupier's do), else its province's owner.
static func holds(repo: DataRepository, state: GameState, k: String, town: String) -> bool:
	return repo.burgs.has(town) and SiegeSystem.holder_of(repo, state, town) == k


## The unit holding `town`'s seat, "" for an empty one.
static func seat_of(repo: DataRepository, state: GameState, town: String) -> String:
	return String(_seats(repo, state).get(town, ""))


## The town whose seat `code` holds — one its own kingdom holds — else "".
## What earns the works and the garrison's morale. A unit holds one seat at
## most; were it ever on two, the earlier town code is the one.
static func seated_in(repo: DataRepository, state: GameState, code: String) -> String:
	if ArmySystem.is_foe(state, code) and String(state.foes[code].get("host", "")) != "":
		return ""   # a raised host's unit left its camp (EnemyAi.spawn); a host-less foe (a militia) may hold one
	var seats := _seats(repo, state)
	if seats.find_key(code) == null:
		return ""
	var found := ""
	for town: String in seats:
		if String(seats[town]) == code and (found == "" or town < found):
			found = town
	if found == "":
		return ""
	var reg := Units.row(repo, code, state)
	return found if not reg.is_empty() and holds(repo, state, String(reg["kingdom_code"]), found) else ""


## The held town a STANDING land unit settled around (the town it camped by,
## `camp_town`), the seat's own town included; "" on the march, in the field,
## afloat, or round a town its kingdom no longer holds. What feeds it.
static func camped_by(repo: DataRepository, state: GameState, code: String) -> String:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1" or ArmySystem.is_foe(state, code):
		return ""
	var town := String(reg.get("camp_town", ""))
	if state != null and state.regiments.has(code):
		var entry: Dictionary = state.regiments[code]
		if String(entry.get("order", "")) == ArmySystem.ORDER_MARCH:
			return ""
		town = String(entry.get("camp_town", ""))
	return town if town != "" and holds(repo, state, String(reg["kingdom_code"]), town) else ""


## The town a player's land unit DEFENDS (the enemy's town battles and
## sieges):
## the town whose seat it holds (seated_in) or whose camp it stands in
## (camped_by) — a town and its camp are invested together, whatever the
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
	var town := seated_in(repo, state, code)
	if town == "":
		town = camped_by(repo, state, code)
	if town != "" or order != ArmySystem.ORDER_GARRISON:
		return town
	var reg := Units.row(repo, code, state)
	town = ArmyTerrain.town_of(repo, reg, state)
	return town if town != "" and holds(repo, state, String(reg.get("kingdom_code", "")), town) else ""


## The ground every OTHER land unit holds now, metres — a column on the march
## too (it stands somewhere, and clearance counts it); a fleet none. Built per
## settle (arrivals are rare), never per frame.
static func held_taken(repo: DataRepository, state: GameState, except_code: String) -> Dictionary:
	var taken := new_taken(repo)
	var all := ArmySystem.roster(repo, state)
	for c: String in all:
		var r: Dictionary = all[c]
		if c != except_code:
			take_unit(repo, state, taken, r)
	return taken


## Hold the ground the unit of roster row `reg` stands on; a fleet holds none.
static func take_unit(repo: DataRepository, state: GameState, taken: Dictionary, reg: Dictionary) -> void:
	if String(reg.get("is_naval", "0")) != "1":
		take(taken, ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, reg)), unit_radius(repo, reg))


## Those of `codes` whom a battle left inside another unit's clearance (its blocks pass through one
## another) each go to the free slot nearest to where they stand; one on the march sets out again
## from there. A unit on a town's seat keeps it, and one with no free slot its place.
static func open_out(repo: DataRepository, state: GameState, codes: Array) -> void:
	if not clearance_on(repo):
		return
	for code: String in codes:
		var entry := Units.record(state, code)
		if entry.is_empty() or ArmySystem.living_count(repo, state, code) <= 0 or seated_in(repo, state, code) != "":
			continue
		var at := Units.at_m(repo, state, code)
		var reg := Units.row(repo, code, state)
		var taken := held_taken(repo, state, code)
		if is_clear(repo, taken, at, unit_radius(repo, reg)):
			continue
		var slot := free_slot(repo, at, MapRegiments.regiment_arm(repo, reg), taken, "", true, at, 1)
		if slot == NONE:
			continue
		if String(entry.get("order", "")) != ArmySystem.ORDER_MARCH:
			put(entry, slot)
			continue
		var aim := Vector2i(int(entry["dest_x_m"]), int(entry["dest_y_m"]))
		entry["x_m"] = slot.x
		entry["y_m"] = slot.y
		entry["order"] = ArmySystem.ORDER_STANDBY   # aim_entry keeps the road of a march already bound there
		ArmyRoute.aim_entry(repo, entry, aim)


static func put(entry: Dictionary, p_m: Vector2i) -> void:
	entry["x_m"] = p_m.x
	entry["y_m"] = p_m.y
	entry["dest_x_m"] = p_m.x
	entry["dest_y_m"] = p_m.y


## A unit has ARRIVED (ArmyMarch.march_day) or halted on the road
## (ArmyRoute.set_garrison): it takes an empty seat of a held town it
## stands in the reach of, else the first free slot round the town, or round
## the point it reached in the field — outside the town's reach, on any
## terrain when the free ground is all blocked (a mountain hold, as the split
## places); with none free it holds the point it reached. Its
## camp_town is the town, "" in the field. `near_m` (a halt point) makes it the
## camp slot nearest that point (free_slot). A column halted short of a held
## town it was bound for (its `halt_aim_m` within that town's reach),
## within army_spread_reach_m of the town's point, camps by that town as a
## host spreads round its target: the free slot nearest its
## halt point inside that circle; with none free there, in the field.
static func settle(repo: DataRepository, state: GameState, code: String, near_m := NONE) -> void:
	var entry: Dictionary = state.regiments.get(code, {})
	var reg := Units.row(repo, code, state)
	if entry.is_empty() or reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return
	var here := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	var kingdom := String(reg["kingdom_code"])
	var town := ArmyTerrain.town_at(repo, ArmyRoute.metres_to_pack(repo, here))
	if town != "" and not holds(repo, state, kingdom, town):
		town = ""
	var arm := MapRegiments.regiment_arm(repo, reg)
	var aim: Array = entry.get("halt_aim_m", [])
	if town == "" and near_m != NONE and aim.size() == 2:
		var bound := ArmyTerrain.town_at(repo, ArmyRoute.metres_to_pack(repo, Vector2i(int(aim[0]), int(aim[1]))))
		var reach := int(repo.bal("army_spread_reach_m"))
		if bound != "" and holds(repo, state, kingdom, bound) \
				and MarchClearance.dist2(here, town_point_m(repo, bound)) <= reach * reach:
			var point := town_point_m(repo, bound)
			var held_now := held_taken(repo, state, code)
			var open_slot := free_slot(repo, point, arm, held_now, bound, false, near_m, 0, reach)
			if open_slot == NONE:
				open_slot = free_slot(repo, point, arm, held_now, bound, true, near_m, 0, reach)
			if open_slot != NONE:
				entry["camp_town"] = bound
				LawSystem.on_settle(repo, state, code)
				put(entry, open_slot)
				return
	entry["camp_town"] = town
	# it takes the newer of its own laws and the camp's
	LawSystem.on_settle(repo, state, code)
	var centre := town_point_m(repo, town) if town != "" else here
	var taken := held_taken(repo, state, code)
	# the seat is the town's point: taken only while no other unit stands within clearance of it
	if town != "" and seat_of(repo, state, town) == "" \
			and (not clearance_on(repo) or is_clear(repo, taken, centre, unit_radius(repo, reg))):
		state.town_seat[town] = code
		put(entry, centre)
		return
	var slot := free_slot(repo, centre, arm, taken, town, false, near_m)
	if slot == NONE:
		slot = free_slot(repo, centre, arm, taken, town, true, near_m)
	if slot != NONE:
		put(entry, slot)


## A unit's march order has taken effect (ArmyRoute.set_march): it leaves
## its camp and, holding a seat, empties it. The seat stays empty 
## (no camped unit is moved in to fill it); a unit that arrives in
## the town (`settle`) or is ordered to it (ARMY_SEAT, `take_seat`) takes it.
static func leave(repo: DataRepository, state: GameState, code: String) -> void:
	# what it followed in camp marches on as its own: read while its
	# camp_town still names the camp
	LawSystem.on_leave(repo, state, code)
	if state.regiments.has(code):
		state.regiments[code]["camp_town"] = ""
	var towns := state.town_seat.keys()
	towns.sort()
	for town: String in towns:
		if String(state.town_seat[town]) == code:
			state.town_seat.erase(town)


## Fill `town`'s empty seat from the units camped round it that are not on
## the march: the most infantry (ties to the earlier code), else the largest.
## The one chosen steps onto the town's point. Returns it, "" for none.
static func refill(repo: DataRepository, state: GameState, town: String) -> String:
	if seat_of(repo, state, town) != "":
		return seat_of(repo, state, town)
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	var pick := ""
	for pass_foot: bool in [true, false]:
		var best := 0
		for c: String in codes:
			if camped_by(repo, state, c) != town:
				continue
			var r: Dictionary = all[c]
			var n := int(float(r.get("infantry", 0))) if pass_foot else int(MapRegiments.regiment_personnel(repo, r))
			if n > best:
				best = n
				pick = c
		if pick != "":
			break
	if pick == "":
		return ""
	state.town_seat[town] = pick
	if state.regiments.has(pick):
		put(state.regiments[pick], town_point_m(repo, town))
	return pick


## ARMY_SEAT delivered: `code`, camped by a held town, takes its
## seat; the unit that held it takes the newcomer's camp. False when `code`
## no longer camps by a town — the order lapses.
static func take_seat(repo: DataRepository, state: GameState, code: String) -> bool:
	var town := camped_by(repo, state, code)
	if town == "" or not state.regiments.has(code):
		return false
	var held := seat_of(repo, state, town)
	if held == code:
		return true
	var entry: Dictionary = state.regiments[code]
	var mine := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	state.town_seat[town] = code
	put(entry, town_point_m(repo, town))
	if held != "" and state.regiments.has(held):
		put(state.regiments[held], mine)
		state.regiments[held]["camp_town"] = town
	LawSystem.on_settle(repo, state, code)
	return true


## A seat whose town its holder's kingdom no longer holds is cleared. An empty
## seat is never refilled from the camp.
static func reconcile(repo: DataRepository, state: GameState) -> void:
	var towns := state.town_seat.keys()
	towns.sort()
	for town: String in towns:
		var reg := Units.row(repo, String(state.town_seat[town]), state)
		if reg.is_empty() or not holds(repo, state, String(reg["kingdom_code"]), town):
			state.town_seat.erase(town)

