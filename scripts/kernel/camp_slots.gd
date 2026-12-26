class_name CampSlots
extends RefCounted
## Where a camp may stand (clearance). Every land unit holds ground — a column on the march too (ArmyGround.held_taken), a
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


## The first ring an arm camps on; 1 for an arm that has none of its own.
static func start_ring(repo: DataRepository, arm: String) -> int:
	var rule: ArmRule = repo.arm_rules.get(arm)
	return rule.split.start_ring if rule != null and rule.split != null else 1


## Whether the clearance rule is on (army_clearance_on).
static func clearance_on(repo: DataRepository) -> bool:
	return int(repo.bal("army_clearance_on")) > 0


## An arm's clearance radius in whole metres (ArmRule.clear_m); 0 off.
static func arm_radius(repo: DataRepository, arm: String) -> int:
	return repo.arm_rules[arm].clear_m if clearance_on(repo) and repo.arm_rules.has(arm) else 0


## A unit's clearance radius: its chief arm's (a royal unit too); a fleet's 0.
static func unit_radius(repo: DataRepository, reg: Unit) -> int:
	if reg == null or reg.is_naval:
		return 0
	return arm_radius(repo, Units.arm_of(repo, reg))


## The largest radius of any arm.
static func max_radius(repo: DataRepository) -> int:
	var best := 0
	for arm: String in repo.arm_rules:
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
	return any_terrain or not repo.army_camp_blocked.has(ArmyTerrain.terrain_at(repo, MapCoords.metres_to_pack(repo, p_m)))


## The piece a unit of clearance `radius` draws round `p_m` (the radius is
## its drawn half extent, army_clearance.csv) stands on dry land: the centre
## and eight points round it at the radius (MapEconomy.is_dry).
static func is_dry_disc(repo: DataRepository, p_m: Vector2i, radius := 0) -> bool:
	if not MapEconomy.is_dry(repo, MapCoords.metres_to_pack(repo, p_m)):
		return false
	for i in 8 if radius > 0 else 0:
		var a := TAU * float(i) / 8.0
		var at := p_m + Vector2i(roundi(radius * cos(a)), roundi(radius * sin(a)))
		if not MapEconomy.is_dry(repo, MapCoords.metres_to_pack(repo, at)):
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
	return ArmyTerrain.town_reach_km(repo, repo.burgs.get(town)) * 1000.0


## The first ring a unit of `arm` camps on round `town` ("" in the field).
static func first_ring(repo: DataRepository, arm: String, town: String) -> int:
	if town == "":
		return maxi(start_ring(repo, arm), 1)
	var clear := clear_rings(town_reach_m(repo, town), int(repo.bal("army_slot_spacing_m")))
	return maxi(clear + start_ring(repo, arm) - 1, 1)


## Whether `p_m` lies within `town`'s reach, as ArmyTerrain.town_at measures it.
static func in_reach(repo: DataRepository, town: String, p_m: Vector2i) -> bool:
	var b := repo.burgs[town]
	var d := MapCoords.metres_to_pack(repo, p_m).distance_to(b.at)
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
		var home := repo.burgs[town].province_code
		var own := _ring_slot(repo, centre_m, arm, taken, town, any_terrain, near_m, from_ring, max_radius_m, radius, home)
		if own != NONE:
			return own
	return _ring_slot(repo, centre_m, arm, taken, town, any_terrain, near_m, from_ring, max_radius_m, radius, "")


## The free ground nearest to `place_m` for a unit of clearance `radius`, tried on a lattice of `step`
## metres, much finer than the camps', ring by ring up to `rings` of them; NONE when there is none. It is
## for a unit that must stand by this place, wherever the camps lie. With `suits` (point -> bool) only
## ground it allows. `any_terrain` as in is_free.
static func nearest_free(repo: DataRepository, taken: Dictionary, place_m: Vector2i, radius: int, step: int, rings: int,
		any_terrain := false, suits := Callable()) -> Vector2i:
	for k: int in rings + 1:
		var best := NONE
		for hex: Vector2i in ring(k):
			var at := slot_m(place_m, hex, step)
			if (not suits.is_valid() or suits.call(at)) and is_free(repo, taken, at, any_terrain, radius) \
					and (best == NONE or MapCoords.dist2(at, place_m) < MapCoords.dist2(best, place_m)):
				best = at
		if best != NONE:
			return best
	return NONE


static func _ring_slot(repo: DataRepository, centre_m: Vector2i, arm: String, taken: Dictionary,
		town: String, any_terrain: bool, near_m: Vector2i, from_ring: int, max_radius_m: int,
		radius: int, province: String) -> Vector2i:
	var spacing := int(repo.bal("army_slot_spacing_m"))
	for k in range(from_ring if from_ring > 0 else first_ring(repo, arm, town), int(repo.bal("army_slot_max_rings")) + 1):
		var best := NONE
		var best_d := -1
		for ax: Vector2i in ring(k):
			var p := slot_m(centre_m, ax, spacing)
			if max_radius_m >= 0 and MapCoords.dist2(p, centre_m) > max_radius_m * max_radius_m:
				continue
			if town != "" and in_reach(repo, town, p):
				continue
			if province != "" and MapManors.province_of(repo, MapEconomy.cell_at(repo, MapCoords.metres_to_pack(repo, p))) != province:
				continue
			if is_free(repo, taken, p, any_terrain, radius):
				if near_m == NONE:
					return p
				var d := MapCoords.dist2(p, near_m)
				if best_d < 0 or d < best_d:
					best = p
					best_d = d
		if best != NONE:
			return best
	return NONE
