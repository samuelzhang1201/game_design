class_name Map3DCourierPalace
extends RefCounted
## A courier sets out from the PALACE at the very centre of the crown's seat.
## The kernel rides him
## from the town's own point (CourierSystem.origin — it cannot read the bake's
## houses), which stands beside the palace, so this is presentation only: the
## map draws his road from the palace's DOOR — the edge of its footprint facing
## the way he leaves, `gap_m` out so the rider never stands in its walls — to
## the town's point and on; a road that ends at the town's point rides on into
## that door, where he fades as he delivers. Pure; read by Map3DLayerCouriers.

## Metres within which a drawn point IS the town's point (whole-metre rounding).
const SAME_M := 2.0


## The palace as he meets it: a square on the ground, in world metres.
class Seat:
	var centre := Vector2.ZERO
	var half := 0.0  ## half its side
	var yaw_deg := 0.0
	var town := Vector2.ZERO  ## the town's own point, which the kernel rides him from


## The town couriers ride from (`origin_px`, pack px; `town_xz`, world XZ) as its
## centre building; null when no burg stands there or its rank-0 house is no
## landmark (data/screens/map3d/map3d_houses.csv `role`).
static func seat_of(repo: DataRepository, houses: Dictionary, origin_px: Vector2, town_xz: Vector2) -> Seat:
	for code: String in repo.burgs:
		var b: Dictionary = repo.burgs[code]
		if Vector2(float(b["x"]), float(b["y"])) != origin_px:
			continue
		var list: Array = houses.get(code, [])
		if list.is_empty() or int((list[0] as Dictionary)["rank"]) != 0:
			return null
		var h: Dictionary = list[0]
		var row: Dictionary = repo.map3d_houses.get(String(h["type"]), {})
		if String(row.get("role", "")) != "landmark":
			return null
		var side := maxf(float(row.get("width_m", 0.0)), float(row.get("depth_m", 0.0)))
		if side <= 0.0:
			side = float(row.get("footprint_m", 0.0))
		var out := Seat.new()
		out.centre = h["at"]
		out.half = 0.5 * side * float(h["scale"])
		out.yaw_deg = float(h["yaw_deg"])
		out.town = town_xz
		return out
	return null


## Whether `p` stands within the seat's square footprint grown by `margin`.
static func inside(seat: Seat, p: Vector2, margin: float = 0.0) -> bool:
	# a house turned by yaw about +Y puts local x at world (cos, -sin): local = world.rotated(+yaw)
	var local := (p - seat.centre).rotated(deg_to_rad(seat.yaw_deg))
	var h := seat.half + margin
	return absf(local.x) <= h and absf(local.y) <= h


## The door facing `toward`: where the line from the centre to it leaves the
## footprint grown by `gap_m`.
static func door(seat: Seat, toward: Vector2, gap_m: float) -> Vector2:
	var c := seat.centre
	var d := toward - c
	var local := d.rotated(deg_to_rad(seat.yaw_deg))
	var far := maxf(absf(local.x), absf(local.y))
	if far < 0.001:
		return c + Vector2(seat.half + gap_m, 0.0)
	return c + d * ((seat.half + gap_m) / far)


## `road` dressed for the seat, a new one: a rider standing at the town's point starts at the door
## facing his road instead, riding to the town's point and on (every point within the footprint
## dropped); one whose road ends at the town's point rides on to the door. With no `seat` the road
## stays as it is.
static func dress(seat: Seat, road: Map3DCourierRoad, gap_m: float) -> Map3DCourierRoad:
	if seat == null:
		return road
	var town := seat.town
	var from := road.from
	var a: Array[Vector2] = road.ahead.duplicate()
	var r: Array[Vector2] = road.rest.duplicate()
	if from.distance_to(town) < SAME_M:
		if a.is_empty() or a[0].distance_to(town) >= SAME_M:
			a.push_front(town)
		while not a.is_empty() and inside(seat, a[0], gap_m):
			a.pop_front()
		while a.is_empty() and not r.is_empty() and inside(seat, r[0], gap_m):
			r.pop_front()
		var toward := town
		if not a.is_empty():
			toward = a[0]
		elif not r.is_empty():
			toward = r[0]
		from = door(seat, toward, gap_m)
	var out := Map3DCourierRoad.new(from, a, r)
	var tail := out.tail()
	if not tail.is_empty() and tail[-1].distance_to(town) < SAME_M:
		if inside(seat, town, gap_m):
			tail.pop_back()
		tail.append(door(seat, town, gap_m))
	return out


## `road` dressed at the towns it leaves (`departing`) and reaches, found from the road alone: a
## travelling king cannot relocate an older rider, and an end in the field is never dressed as a
## palace.
static func dress_physical(repo: DataRepository, houses: Dictionary, road: Map3DCourierRoad, gap_m: float,
		to_world: Callable, departing: bool) -> Map3DCourierRoad:
	var out := road
	if departing:
		out = dress(__physical_seat(repo, houses, road.from, to_world), road, gap_m)
	var tail := out.tail()
	if tail.is_empty():
		return out
	var seat := __physical_seat(repo, houses, tail[-1], to_world)
	if seat == null:
		return out
	# Only the arrival is dressed here: passing a town on the way is no departure.
	var arrival := dress(seat, Map3DCourierRoad.new(Vector2.INF, out.ahead, out.rest), gap_m)
	return Map3DCourierRoad.new(out.from, arrival.ahead, arrival.rest)


static func __physical_seat(repo: DataRepository, houses: Dictionary, at: Vector2, to_world: Callable) -> Seat:
	for code: String in houses:
		var b: Dictionary = repo.burgs.get(code, {})
		if b.is_empty():
			continue
		var px := Vector2(float(b["x"]), float(b["y"]))
		var town: Vector2 = to_world.call(px)
		if at.distance_to(town) < SAME_M:
			return seat_of(repo, houses, px, town)
	return null
