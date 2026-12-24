class_name Map3DBridges
extends RefCounted
## Stone bridges where a road crosses a river on the 3D map.
## Pure and tested headless.
##
## `plan` walks each road line (world XZ, already resampled), finds where it
## crosses a river's centreline (Map3DRivers courses: pos.y the water line,
## a width per point) and, for each crossing, straightens the road over a
## SPAN — the river's width seen along the road, plus an abutment each side
## — and gives that stretch the bridge DECK's height: a gentle hump from the
## bank at one end to the bank at the other, its crown clear of the water.
## The roads are drawn over the deck (Map3DBorders.ribbon_arrays' heights);
## `mesh_arrays` builds the stone under them: spandrel walls pierced by
## arches, piers, the arches' soffits, the deck and a parapet each side.

## The game's numbers for a bridge (screens/map3d/balance.csv map3d_bridge_*).
class Rules:
	var abut_m := 0.0
	var clear_m := 0.0
	var clear_per_width := 0.0
	var hump_m := 0.0
	var min_sin := 0.0
	var merge_m := 0.0
	var deck_step_m := 0.0
	var deck_m := 0.0
	var parapet_h_m := 0.0
	var parapet_w_m := 0.0
	var arch_max_m := 0.0
	var pier_m := 0.0
	var end_over_water_m := 0.0
	var max_drop_m := INF

	static func of(repo: DataRepository) -> Rules:
		var out := Rules.new()
		out.abut_m = repo.bal("map3d_bridge_abut_m")
		out.clear_m = repo.bal("map3d_bridge_clear_m")
		out.clear_per_width = repo.bal("map3d_bridge_clear_per_width")
		out.hump_m = repo.bal("map3d_bridge_hump_m")
		out.min_sin = repo.bal("map3d_bridge_min_sin")
		out.merge_m = repo.bal("map3d_bridge_merge_m")
		out.deck_step_m = repo.bal("map3d_bridge_deck_step_m")
		out.deck_m = repo.bal("map3d_bridge_deck_m")
		out.parapet_h_m = repo.bal("map3d_bridge_parapet_h_m")
		out.parapet_w_m = repo.bal("map3d_bridge_parapet_w_m")
		out.arch_max_m = repo.bal("map3d_bridge_arch_max_m")
		out.pier_m = repo.bal("map3d_bridge_pier_m")
		out.end_over_water_m = repo.bal("map3d_bridge_end_over_water_m")
		out.max_drop_m = repo.bal("map3d_bridge_max_drop_m")
		return out


## A straight piece of a river's centreline, from `a` to `b` (world XZ), with the water's height and
## the river's width at each.
class Reach:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var water_a := 0.0
	var water_b := 0.0
	var width_a := 0.0
	var width_b := 0.0


## Where a road crosses a river.
class Crossing:
	var arc := 0.0  ## metres along the road
	var at := Vector2.ZERO
	var water_y := 0.0
	var width := 0.0  ## the river's
	var river_dir := Vector2.ZERO
	var road_dir := Vector2.ZERO


## The stretch of a road one bridge takes, in metres along it, over the lowest water and the
## greatest width it crosses.
class Span:
	var from := 0.0
	var to := 0.0
	var water_y := 0.0
	var width := 0.0


class Bridge:
	var a := Vector2.ZERO  ## its two ends, world XZ
	var b := Vector2.ZERO
	var ya := 0.0  ## the deck's height at each
	var yb := 0.0
	var crown := 0.0  ## and at its middle
	var water_y := 0.0
	var foot := 0.0  ## the foundations' depth, under both banks and the water
	var deck_w := 0.0  ## metres; its road's (Map3DLayerRoads.plan_for)

	## The deck's height `t` (0..1) of the way from end a to end b.
	func deck_at(t: float) -> float:
		return Map3DBridges.deck_y(ya, yb, crown, t)


## Roads laid over their bridges.
class Laid:
	var lines: Array[PackedVector2Array] = []  ## the roads, each span straightened
	## For each line the deck's height at its points on a span, NAN elsewhere; empty with no span.
	var heights: Array[PackedFloat32Array] = []
	var bridges: Array[Bridge] = []


## A river segment grid's cell, metres: a road point looks only at its own
## and the neighbouring cells.
const GRID_M := 500.0


## Every river's centreline segments bucketed by grid cell: cell -> its Reaches.
static func river_grid(courses: Array) -> Dictionary[Vector2i, Array]:
	var grid: Dictionary[Vector2i, Array] = {}
	for c: Dictionary in courses:
		var pos: PackedVector3Array = c["pos"]
		var width: PackedFloat32Array = c["width"]
		for i in pos.size() - 1:
			var reach := Reach.new()
			reach.a = Vector2(pos[i].x, pos[i].z)
			reach.b = Vector2(pos[i + 1].x, pos[i + 1].z)
			reach.water_a = pos[i].y
			reach.water_b = pos[i + 1].y
			reach.width_a = width[i]
			reach.width_b = width[i + 1]
			var lo := Vector2i(floori(minf(reach.a.x, reach.b.x) / GRID_M), floori(minf(reach.a.y, reach.b.y) / GRID_M))
			var hi := Vector2i(floori(maxf(reach.a.x, reach.b.x) / GRID_M), floori(maxf(reach.a.y, reach.b.y) / GRID_M))
			for gx in range(lo.x, hi.x + 1):
				for gy in range(lo.y, hi.y + 1):
					grid.get_or_add(Vector2i(gx, gy), []).append(reach)
	return grid


## Where `line` crosses a river, by arc length along the line.
static func crossings(line: PackedVector2Array, grid: Dictionary[Vector2i, Array]) -> Array[Crossing]:
	var out: Array[Crossing] = []
	var arc := 0.0
	for i in line.size() - 1:
		var p := line[i]
		var q := line[i + 1]
		var seen: Dictionary[Reach, bool] = {}
		var lo := Vector2i(floori(minf(p.x, q.x) / GRID_M), floori(minf(p.y, q.y) / GRID_M))
		var hi := Vector2i(floori(maxf(p.x, q.x) / GRID_M), floori(maxf(p.y, q.y) / GRID_M))
		for gx in range(lo.x, hi.x + 1):
			for gy in range(lo.y, hi.y + 1):
				for reach: Reach in grid.get(Vector2i(gx, gy), []):
					if seen.has(reach):
						continue
					seen[reach] = true
					var hit: Variant = Geometry2D.segment_intersects_segment(p, q, reach.a, reach.b)
					if hit == null:
						continue
					var long := reach.a.distance_to(reach.b)
					var one := Crossing.new()
					one.at = hit
					var t := 0.0 if long <= 0.0 else reach.a.distance_to(one.at) / long
					one.arc = arc + p.distance_to(one.at)
					one.water_y = lerpf(reach.water_a, reach.water_b, t)
					one.width = lerpf(reach.width_a, reach.width_b, t)
					one.river_dir = (reach.b - reach.a).normalized()
					one.road_dir = (q - p).normalized()
					out.append(one)
		arc += p.distance_to(q)
	out.sort_custom(func(a: Crossing, b: Crossing) -> bool: return a.arc < b.arc)
	return out


## `lines` laid over the bridges they need.
## A river's course runs on into the bay it ends in: no bridge where `at_sea` (world XZ).
static func plan(lines: Array, courses: Array, height_fn: Callable, rules: Rules,
		at_sea := Callable()) -> Laid:
	var grid := river_grid(courses)
	var out := Laid.new()
	for line: PackedVector2Array in lines:
		var hits := crossings(line, grid)
		if at_sea.is_valid():
			hits = hits.filter(func(h: Crossing) -> bool: return not at_sea.call(h.at))
		var spans := _spans(line, hits, rules)
		if spans.is_empty():
			out.lines.append(line)
			out.heights.append(PackedFloat32Array())
		else:
			_splice(out, line, spans, height_fn, rules)
	return out


## Each crossing's span on the line, overlapping spans (a road crossing a meander twice) merged
## into one bridge.
static func _spans(line: PackedVector2Array, hits: Array[Crossing], rules: Rules) -> Array[Span]:
	var total := 0.0
	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])
	var spans: Array[Span] = []
	for h in hits:
		var sine := absf(h.road_dir.cross(h.river_dir))
		var across := h.width / maxf(sine, rules.min_sin)
		var half := 0.5 * across + rules.abut_m
		var from := maxf(h.arc - half, 0.0)
		var to := minf(h.arc + half, total)
		if to - from < 1.0:
			continue
		if not spans.is_empty() and from <= spans[-1].to + rules.merge_m:
			var last := spans[-1]
			last.to = maxf(last.to, to)
			last.water_y = minf(last.water_y, h.water_y)
			last.width = maxf(last.width, h.width)
			continue
		var span := Span.new()
		span.from = from
		span.to = to
		span.water_y = h.water_y
		span.width = h.width
		spans.append(span)
	return spans


## The point `arc` metres along `line`.
static func point_at(line: PackedVector2Array, arc: float) -> Vector2:
	var run := 0.0
	for i in line.size() - 1:
		var d := line[i].distance_to(line[i + 1])
		if run + d >= arc:
			return line[i].lerp(line[i + 1], 0.0 if d <= 0.0 else (arc - run) / d)
		run += d
	return line[line.size() - 1]


## The deck's height `t` (0..1) of the way from end a to end b: the banks'
## line plus a hump that puts the middle at `crown`.
static func deck_y(ya: float, yb: float, crown: float, t: float) -> float:
	var base := lerpf(ya, yb, t)
	return base + (crown - lerpf(ya, yb, 0.5)) * 4.0 * t * (1.0 - t)


## Adds `line` to `out`, with a bridge on each of `spans`.
static func _splice(out: Laid, line: PackedVector2Array, spans: Array[Span], height_fn: Callable,
		rules: Rules) -> void:
	var pts := PackedVector2Array()
	var hs := PackedFloat32Array()
	var arcs := PackedFloat32Array([0.0])
	for i in range(1, line.size()):
		arcs.append(arcs[i - 1] + line[i - 1].distance_to(line[i]))
	var k := 0
	for s in spans:
		while k < line.size() and arcs[k] < s.from:
			pts.append(line[k])
			hs.append(NAN)
			k += 1
		var a := point_at(line, s.from)
		var b := point_at(line, s.to)
		var ga := float(height_fn.call(a))
		var gb := float(height_fn.call(b))
		# no bridge whose two ends lie that far apart in height (one on a
		# cliff top, one at its foot): the deck would stand on a curtain of masonry
		# down the cliff; the road keeps to the ground there
		if absf(ga - gb) > rules.max_drop_m:
			while k < line.size() and arcs[k] <= s.to:
				pts.append(line[k])
				hs.append(NAN)
				k += 1
			continue
		# a deck end never lies under the water it crosses (the drawn water
		# line can stand over a carved bank)
		var bridge := Bridge.new()
		bridge.a = a
		bridge.b = b
		bridge.water_y = s.water_y
		bridge.ya = maxf(ga, s.water_y + rules.end_over_water_m)
		bridge.yb = maxf(gb, s.water_y + rules.end_over_water_m)
		var clear := s.water_y + rules.clear_m + rules.clear_per_width * s.width
		bridge.crown = maxf(maxf(bridge.ya, bridge.yb), clear) + rules.hump_m
		bridge.foot = minf(minf(ga, gb), s.water_y) - 2.0
		out.bridges.append(bridge)
		var n := maxi(2, ceili(a.distance_to(b) / rules.deck_step_m))
		for j in n + 1:
			var t := float(j) / float(n)
			pts.append(a.lerp(b, t))
			hs.append(bridge.deck_at(t))
		while k < line.size() and arcs[k] <= s.to:
			k += 1
	while k < line.size():
		pts.append(line[k])
		hs.append(NAN)
		k += 1
	out.lines.append(pts)
	out.heights.append(hs)


## One mesh for every bridge in `bridges`: UV in metres over `tile_m` (the stone texture's repeat),
## normals per face.
static func mesh_arrays(bridges: Array[Bridge], rules: Rules, tile_m: float) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in bridges:
		_bridge(st, b, rules, tile_m)
	var arrays := st.commit_to_arrays()
	# With nothing committed SurfaceTool leaves ARRAY_VERTEX null, and `as`
	# on a null prints "Invalid cast": ask the variant, never cast it.
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return []
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if typeof(verts) != TYPE_PACKED_VECTOR3_ARRAY or (verts as PackedVector3Array).is_empty():
		return []
	return arrays


## The soffit's height (the underside) `t` of the way along one bridge: a
## solid abutment down to the bed over each bank (abut_m), and between them
## arches, each a segmental (parabolic) arch springing at the water, on piers of pier_m;
## never above the deck's underside.
static func soffit_y(b: Bridge, rules: Rules, t: float, span: float) -> float:
	var under := b.deck_at(t) - rules.deck_m
	var bed := minf(b.foot, under)
	var ta := clampf(rules.abut_m / span, 0.0, 0.45)
	if t <= ta or t >= 1.0 - ta:
		return bed
	var water_len := (1.0 - 2.0 * ta) * span
	var n := maxi(1, ceili(water_len / rules.arch_max_m))
	var cell := (1.0 - 2.0 * ta) / float(n)
	var local := t - ta
	var i := mini(int(local / cell), n - 1)
	var u := (local - float(i) * cell) / cell  # 0..1 across this arch's cell
	var half_pier := 0.5 * rules.pier_m / (cell * span)
	var lo := half_pier if i > 0 else 0.0
	var hi := 1.0 - half_pier if i < n - 1 else 1.0
	if u < lo or u > hi:
		return bed
	# a segmental arch: a low parabola off the pier's face, never the
	# vertical springing of a half-ellipse (it draws a dark slab at each bank)
	var x := (u - lo) / maxf(hi - lo, 0.0001) * 2.0 - 1.0
	var spring := minf(b.water_y, under)
	var rise := maxf(under - spring - 0.3, 0.0)
	return minf(spring + rise * (1.0 - x * x), under)


static func _bridge(st: SurfaceTool, b: Bridge, rules: Rules, tile_m: float) -> void:
	var a := b.a
	var e := b.b
	var deck_w := b.deck_w
	var span := a.distance_to(e)
	if span < 1.0:
		return
	var along := (e - a) / span
	var side := Vector2(-along.y, along.x)
	var hw := 0.5 * deck_w
	var pw := rules.parapet_w_m
	var ph := rules.parapet_h_m
	var n := maxi(8, ceili(span / 1.5))
	var ts := PackedFloat32Array()
	for j in n + 1:
		ts.append(float(j) / float(n))
	# the parapets die into the banks over the abutments, so an end is never
	# a slab standing on the road
	var ramp := clampf(rules.abut_m / span, 0.01, 0.5)
	var under := func(t: float) -> float: return soffit_y(b, rules, t, span)
	var at := func(t: float, off: float, y: float) -> Vector3:
		var p := a.lerp(e, t) + side * off
		return Vector3(p.x, y, p.y)
	var s3 := Vector3(side.x, 0.0, side.y)
	for j in n:
		var t0 := ts[j]
		var t1 := ts[j + 1]
		var u0 := t0 * span / tile_m
		var u1 := t1 * span / tile_m
		var y0t: float = b.deck_at(t0)
		var y1t: float = b.deck_at(t1)
		var y0u: float = under.call(t0)
		var y1u: float = under.call(t1)
		var ph0 := ph * smoothstep(0.0, ramp, minf(t0, 1.0 - t0))
		var ph1 := ph * smoothstep(0.0, ramp, minf(t1, 1.0 - t1))
		for sgn: float in [1.0, -1.0]:
			var nrm := s3 * sgn
			# the outer wall, soffit to parapet top
			_quad(st, nrm,
				at.call(t0, sgn * hw, y0u), at.call(t1, sgn * hw, y1u),
				at.call(t1, sgn * hw, y1t + ph1), at.call(t0, sgn * hw, y0t + ph0),
				Vector2(u0, y0u / tile_m), Vector2(u1, y1u / tile_m),
				Vector2(u1, (y1t + ph1) / tile_m), Vector2(u0, (y0t + ph0) / tile_m))
			# the parapet's inner face and its coping
			var inner := sgn * (hw - pw)
			_quad(st, -nrm,
				at.call(t0, inner, y0t), at.call(t1, inner, y1t),
				at.call(t1, inner, y1t + ph1), at.call(t0, inner, y0t + ph0),
				Vector2(u0, y0t / tile_m), Vector2(u1, y1t / tile_m),
				Vector2(u1, (y1t + ph1) / tile_m), Vector2(u0, (y0t + ph0) / tile_m))
			_quad(st, Vector3.UP,
				at.call(t0, inner, y0t + ph0), at.call(t1, inner, y1t + ph1),
				at.call(t1, sgn * hw, y1t + ph1), at.call(t0, sgn * hw, y0t + ph0),
				Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, pw / tile_m), Vector2(u0, pw / tile_m))
		# the deck between the parapets, and the soffit under the whole width
		_quad(st, Vector3.UP,
			at.call(t0, -(hw - pw), y0t), at.call(t1, -(hw - pw), y1t),
			at.call(t1, hw - pw, y1t), at.call(t0, hw - pw, y0t),
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, deck_w / tile_m), Vector2(u0, deck_w / tile_m))
		_quad(st, Vector3.DOWN,
			at.call(t0, -hw, y0u), at.call(t1, -hw, y1u),
			at.call(t1, hw, y1u), at.call(t0, hw, y0u),
			Vector2(u0, 0.0), Vector2(u1, 0.0), Vector2(u1, deck_w / tile_m), Vector2(u0, deck_w / tile_m))
	# the two ends, foundations to deck, so a bridge standing proud of a low
	# bank is never an open box
	for t: float in [0.0, 1.0]:
		var yt: float = b.deck_at(t)
		var yu := minf(b.foot, yt - 0.5)
		var out3 := Vector3(-along.x, 0.0, -along.y) if t == 0.0 else Vector3(along.x, 0.0, along.y)
		_quad(st, out3,
			at.call(t, -hw, yu), at.call(t, hw, yu), at.call(t, hw, yt), at.call(t, -hw, yt),
			Vector2(0.0, yu / tile_m), Vector2(deck_w / tile_m, yu / tile_m),
			Vector2(deck_w / tile_m, yt / tile_m), Vector2(0.0, yt / tile_m))


## One quad, its normal the face's own, turned to the side of `nrm` (a
## soffit rising steeply off a pier faces along the bridge, not down).
static func _quad(st: SurfaceTool, nrm: Vector3, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2) -> void:
	var face := (p1 - p0).cross(p3 - p0)
	if face.length_squared() > 1e-8:
		face = face.normalized()
		nrm = face if face.dot(nrm) >= 0.0 else -face
	for pair: Array in [[p0, uv0], [p1, uv1], [p2, uv2], [p0, uv0], [p2, uv2], [p3, uv3]]:
		st.set_normal(nrm)
		st.set_uv(pair[1])
		st.add_vertex(pair[0])
