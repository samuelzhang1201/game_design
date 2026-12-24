class_name RoadLoss
extends RefCounted
## What is taken from the goods on a supply road, by the brigands and pirates it passes and the
## hazards it crosses, each once.

## Who takes it: a hazard mark of the map, or an active hazard.
class Taker:
	extends RefCounted
	var code := ""
	## Its name; "trouble on the road" for a hazard the crown does not know.
	var label: Variant = ""
	var permille := 0

	func _init(p_code: String, p_label: Variant, p_permille: int) -> void:
		code = p_code
		label = p_label
		permille = p_permille


## All they take together, before the road's length and the cap (`whole`).
var permille := 0
## The marks in code order, then the hazards in id order.
var takers: Array[Taker] = []


## What the length of a road alone costs, held to army_supply_loss_cap_permille.
static func of_length(repo: DataRepository, km: int) -> int:
	@warning_ignore("integer_division")
	var loss := km * int(repo.bal("army_supply_loss_permille_per_100km")) / 100
	return mini(loss, int(repo.bal("army_supply_loss_cap_permille")))


## Everything that takes from a land regiment's road `route` (pack px, SupplyLines.road_px); a
## fleet's road is no road they can rob.
static func of(repo: DataRepository, state: GameState, code: String, route: PackedVector2Array) -> RoadLoss:
	var out := RoadLoss.new()
	if String(Units.row(repo, code, state).get("is_naval", "0")) == "1":
		return out
	out.add_marks(repo, route)
	out.add_hazards(repo, state, route)
	return out


## The whole loss of a road `km` long: its length's (`of_length`) and its takers', held to
## army_supply_loss_cap_permille.
func whole(repo: DataRepository, km: int) -> int:
	return mini(of_length(repo, km) + maxi(permille, 0), int(repo.bal("army_supply_loss_cap_permille")))


## The brigands and pirates along a route: each hazard mark (data/army/war_mark_hazards.csv) whose
## reach the route passes through, in code order. Pirates need no water test: their marks stand at
## sea, so a road within their reach runs along the coast they raid.
func add_marks(repo: DataRepository, route: PackedVector2Array) -> void:
	if route.size() < 2:
		return
	var per_px := WarMarks.km_per_px(repo)
	var codes: Array = repo.markers.keys()
	codes.sort()
	for code: String in codes:
		var m: Dictionary = repo.markers[code]
		var hz: Dictionary = repo.war_mark_hazards.get(String(m.get("type", "")), {})
		if hz.is_empty():
			continue
		var at := Vector2(float(m["x"]), float(m["y"]))
		if __distance(route, at) * per_px <= float(hz["reach_km"]):
			__add(Taker.new(code, String(m.get("label", code)), int(hz["permille"])))


## The active hazards a route crosses: each with a supply_loss_permille, in id order, sampled along
## the route every war_hazard_sample_km. Only the hazards that take from a supply line are looked
## for, and a cell is looked up only within reach of one not met yet: a lookup per sample of every
## road was most of what the month's plan cost.
func add_hazards(repo: DataRepository, state: GameState, route: PackedVector2Array) -> void:
	if state == null or route.size() < 2:
		return
	var ahead := {}   # the hazards not met yet: id -> where a point must be to meet it
	for id: String in Hazards.active_ids(state):
		if int(Hazards.kind_of(repo, String(state.hazards[id]["kind"])).get("supply_loss_permille", 0)) > 0:
			ahead[id] = Hazards.reach_px(repo, state, id)
	var step := repo.bal("war_hazard_sample_km") / WarMarks.km_per_px(repo)
	var hit: Dictionary = {}
	for i in route.size() - 1:
		var a := route[i]
		var b := route[i + 1]
		if ahead.is_empty():
			break
		var n := maxi(1, ceili(a.distance_to(b) / step))
		for j in n + 1:
			var at := a.lerp(b, float(j) / float(n))
			if not ahead.values().any(func(reach: Rect2) -> bool: return reach.has_point(at)):
				continue
			for id: String in Hazards.at_point(repo, state, at):
				if ahead.erase(id):
					hit[id] = true
	var ids: Array = hit.keys()
	ids.sort()
	for id: String in ids:
		var h: Dictionary = state.hazards[id]
		__add(Taker.new(id, h["label"] if Hazards.known(repo, state, id) else Msg.make("hazard.trouble_on_the_road"),
			int(Hazards.kind_of(repo, String(h["kind"]))["supply_loss_permille"])))


## The takers' names, in order.
func names() -> Array:
	return takers.map(func(t: Taker) -> Variant: return t.label)


func __add(taker: Taker) -> void:
	takers.append(taker)
	permille += taker.permille


## The nearest a polyline comes to a point, pack px.
static func __distance(poly: PackedVector2Array, at: Vector2) -> float:
	var best := INF
	for i in poly.size() - 1:
		best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, poly[i], poly[i + 1])))
	return best
