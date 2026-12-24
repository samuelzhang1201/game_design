class_name WarOrderArrows
extends RefCounted
## A march stays the BLUE CRAYON ARROW it was drawn as: pending on its
## confirm, pencilled as a draft, sealed and riding, marching — until the
## column arrives or the order is struck or cancelled. Never a dashed line.
## Columns sharing one drawn path are ONE arrow: the lead (the most bends
## left) with its head, the others crayon feeders joining it. Pure grouping
## (`group`) and geometry; WarPlanInk.add_march draws them.

const DRAFT := "draft"
const SEALED := "sealed"


## One regiment's march, in pack px: from where its piece is drawn, by its bends, to its end.
class March:
	extends RefCounted
	var code := ""
	var kind := DRAFT             ## DRAFT or SEALED
	var start := Vector2.ZERO
	var bends: Array[Vector2] = []
	var end := Vector2.ZERO

	func _init(p_code: String, p_kind: String, p_start: Vector2, p_bends: Array, p_end: Vector2) -> void:
		code = p_code
		kind = p_kind
		start = p_start
		bends.assign(p_bends)
		end = p_end

	func ending_at(p_end: Vector2) -> March:
		return March.new(code, kind, start, bends, p_end)

	## Whether `other` walks this march's path from one of its bends on.
	func takes_in(other: March) -> bool:
		return kind == other.kind and WarOrderArrows._end_key(end) == WarOrderArrows._end_key(other.end) \
				and WarOrderArrows._is_tail(other.bends, bends)


## The marches drawn as one crayon arrow.
class Arrow:
	extends RefCounted
	var members: Array[March] = []             ## the lead first: the head is its
	var lines: Array[PackedVector2Array] = []  ## each member's walked curve on the screen, the lead's first

	func _init(first: March) -> void:
		members = [first]

	func lead() -> March:
		return members[0]

	func kind() -> String:
		return lead().kind

	## Where the head points.
	func end() -> Vector2:
		return lead().end

	func codes() -> Array[String]:
		var out: Array[String] = []
		for m in members:
			out.append(m.code)
		return out

	## The lead's path as a chain of points, from its start to the head.
	func chain() -> Array[Vector2]:
		var out: Array[Vector2] = [lead().start]
		out.append_array(lead().bends)
		out.append(end())
		return out


## `marches` as arrows. Two marches are one
## arrow when they are of one kind, end at one point and the one's bends are
## the tail of the other's (they joined one drawn path: WarOrderSketch.
## route_for); the lead has the most bends, a tie to the lower code. Units sent
## to one point stand side by side there: ends no further than `near_px` from
## another of the arrow's count as its end, and the head points at their middle.
static func group(marches: Array[March], near_px := 0.0) -> Array[Arrow]:
	var sorted := __gathered(marches, near_px)
	sorted.sort_custom(func(a: March, b: March) -> bool:
		if a.kind != b.kind:
			return a.kind < b.kind
		var ka := _end_key(a.end)
		var kb := _end_key(b.end)
		if ka != kb:
			return ka.x < kb.x if ka.x != kb.x else ka.y < kb.y
		if a.bends.size() != b.bends.size():
			return a.bends.size() > b.bends.size()
		return a.code < b.code)
	var out: Array[Arrow] = []
	for m in sorted:
		var at := out.find_custom(func(arrow: Arrow) -> bool: return arrow.lead().takes_in(m))
		if at < 0:
			out.append(Arrow.new(m))
		else:
			out[at].members.append(m)
	return out


## The marches with each line of ends side by side drawn together: a march's `end` is the middle of the
## ends that reach it by steps of at most `near_px`, among the marches of its kind.
static func __gathered(marches: Array[March], near_px: float) -> Array[March]:
	if near_px <= 0.0:
		return marches.duplicate()
	var out: Array[March] = []
	var left: Array[March] = marches.duplicate()
	while not left.is_empty():
		var line: Array[March] = [left.pop_back()]
		var i := 0
		while i < line.size():
			for m: March in left.duplicate():
				if m.kind == line[i].kind and m.end.distance_to(line[i].end) <= near_px:
					line.append(m)
					left.erase(m)
			i += 1
		if line.size() == 1:
			out.append(line[0])
			continue
		var middle := Vector2.ZERO
		for m in line:
			middle += m.end / float(line.size())
		for m in line:
			out.append(m.ending_at(middle))
	return out


## The end as a key: one point to a hundredth of a pack px (both ends come
## from whole metres, so one end is one key).
static func _end_key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * 100.0), roundi(p.y * 100.0))


## True when `wps` are the last bends of `of` (none: every path ends so).
static func _is_tail(wps: Array, of: Array) -> bool:
	if wps.size() > of.size():
		return false
	var off := of.size() - wps.size()
	for i in wps.size():
		if _end_key(wps[i]) != _end_key(of[off + i]):
			return false
	return true


## The union of simple polygons: each overlapping or touching pair merged
## into one outline (a hole is filled), the rest kept as they are. Each is
## grown by `seam` px first so parts that only touch (a band and its head at
## the neck) close up.
static func union(polys: Array, seam := 0.5) -> Array:
	var out: Array = []
	for q: PackedVector2Array in polys:
		var grown: Array = Geometry2D.offset_polygon(q, seam, Geometry2D.JOIN_MITER) if seam > 0.0 else [q]
		if grown.is_empty():
			continue
		var cur: PackedVector2Array = grown[0]
		var i := 0
		while i < out.size():
			var outers: Array = Geometry2D.merge_polygons(out[i], cur).filter(func(m: PackedVector2Array) -> bool:
				return not Geometry2D.is_polygon_clockwise(m))
			if outers.size() == 1:
				cur = outers[0]
				out.remove_at(i)
				i = 0
			else:
				i += 1
		out.append(cur)
	return out


## A column's walked curve (ArmyRoute.curve_px from `from_px` through `wps`
## to `to_px`) in the view's screen px, leaving the piece where it is drawn
## (spread clear of its neighbours, mid-push included); empty when a point
## lies behind the camera.
static func screen_line(repo: DataRepository, view: WarRoomView, code: String, from_px: Vector2, wps: Array,
		to_px: Vector2) -> PackedVector2Array:
	var curve := ArmyRoute.curve_px(repo, from_px, wps, to_px)
	var out := PackedVector2Array()
	var piece := view.piece_node(code)
	if piece != null and not view.camera().is_position_behind(piece.global_position) and curve.size() > 0:
		curve = curve.slice(1)
		out.append(view.camera().unproject_position(piece.global_position) / view.window_scale())
	for p: Vector2 in curve:
		var at: Variant = view.screen_pos_of_px(p)
		if at == null:
			return PackedVector2Array()
		out.append(at)
	return out
