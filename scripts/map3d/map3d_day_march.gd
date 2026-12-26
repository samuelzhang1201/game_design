class_name Map3DDayMarch
extends RefCounted
## A piece's march of one day, in world XZ: from where it is drawn to where the kernel's next day
## leaves it, by the corners its route passes today. It is walked by the day's `share`, so a stopped
## clock holds the piece. Map3DUnitWalk keeps one for each regiment. View-only.

const __ARRIVED_M := 0.5  ## a few world metres: the last frame of a day lands just short of its end

var from := Vector2.ZERO
var to := Vector2.ZERO
var via := PackedVector2Array()  ## the route's corners between the two, none for a straight way
var starts := 0.0  ## the day's share it sets off at: an order may come in the middle of a day
var ends := 1.0  ## the day's share it is there at: before the day is over where a foe in sight stops it
## Whether the regiment marches nowhere; `to` is then the stand it is drawn on (Map3DUnitStands).
var stands := false
var day := 0  ## the absolute day it is the march of
var key: Array = []  ## what of the game's state it was reckoned from (Map3DUnitWalk.day_of)


func _init(p_from := Vector2.ZERO, p_to := Vector2.ZERO, p_starts := 0.0, p_via := PackedVector2Array()) -> void:
	from = p_from
	to = p_to
	starts = p_starts
	via = p_via


## The day `code` marches from the day's `share` on: from where it is `drawn` (or `here`, past the
## snap). `ground` as ArmyMarch.day_walk_of takes it.
static func of(repo: DataRepository, state: GameState, code: String, meta: Dictionary,
		here: Vector2, drawn: Vector2, share: float, ground: MarchGround) -> Map3DDayMarch:
	if state == null:
		return Map3DDayMarch.new(here, here)
	var start := here if drawn != here and drawn.distance_to(here) > Map3DUnits.snap_m(repo, state, code, meta) else drawn
	var walked := ArmyMarch.day_walk_of(repo, state, code, ground)
	var way := PackedVector2Array()
	for p: Vector2i in walked.passed + [walked.at]:
		way.append(Map3DGeometry.pack_to_world(meta, MapCoords.metres_to_pack(repo, p)))
	var out := Map3DDayMarch.new(start, way[way.size() - 1], share, way.slice(0, way.size() - 1))
	out.ends = lerpf(share, 1.0, walked.share)
	return out


## Makes `at` the stand of a regiment that marches nowhere.
func stand_on(at: Vector2) -> void:
	to = at
	via = PackedVector2Array()


## Where the piece is drawn at the day's `share`.
func at(share: float) -> Vector2:
	if via.is_empty():
		return from.lerp(to, __done(share))
	# along the route's corners it passes today, never across them (a scarp)
	return MarchRoute.along(__route(), __done(share))


## Whether it has somewhere to go today.
func goes() -> bool:
	return from.distance_to(to) > __ARRIVED_M


## Whether the piece walks at the day's `share`: it has somewhere to go, its start has come and no foe
## has stopped it. It does not ask whether the piece moved this frame.
func walks(share: float) -> bool:
	return goes() and share >= starts and (share < ends or ends >= 1.0)


## The way a walking piece faces at the day's `share`: its route from `reach_m` world metres behind
## where it is drawn to as far ahead (held to the day's ends); ZERO when that span is too short to say.
func heading(share: float, reach_m: float) -> Vector2:
	var route := __route()
	var total := __length_m(route)
	if total <= 0.0:
		return Vector2.ZERO
	var done := __done(share)
	var reach := reach_m / total
	var span := MarchRoute.along(route, done + reach) - MarchRoute.along(route, done - reach)
	return span.normalized() if span.length() > Map3DTrack.MIN_M else Vector2.ZERO


## The world metres a second it is walked at: its route over what a day of `day_s` seconds has from
## its start to its end, at `clock` times the pace; 0 on a stopped clock. The gait is timed from this plan,
## never from a frame's own step, which would read a frame that happened not to move as a standstill.
func speed(day_s: float, clock: int) -> float:
	if clock <= 0 or day_s <= 0.0:
		return 0.0
	return __length_m(__route()) / maxf((ends - starts) * day_s / float(clock), 0.001)


## The share of the march done at the day's `share`.
func __done(share: float) -> float:
	return clampf((share - starts) / maxf(ends - starts, 0.001), 0.0, 1.0)


func __route() -> PackedVector2Array:
	return PackedVector2Array([from]) + via + PackedVector2Array([to])


static func __length_m(route: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, route.size()):
		total += route[i - 1].distance_to(route[i])
	return total
