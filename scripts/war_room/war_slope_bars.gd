class_name WarSlopeBars
extends RefCounted
## Where the router goes round ground too steep for a column:
## the march's runs of closed dry cells on the legs the router replaces
## by a detour (MarchPath.blocked_runs) each get ONE barrier bar laid across the
## crayon where it turns off to go round the run's ENTRY, so the table says "no
## passing here, the column goes round" exactly where the crayon bends. A leg the
## router walks straight (walled in, or clear) has none. Pure, pack px; sizes
## `war_slope_bar_*`, the colour is the palette's `slope_bar`. A fleet has none,
## nor a pack with no march grid.


## A bar across a march, on the map (pack px) or on the screen (screen px).
class Bar:
	extends RefCounted
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var dir := Vector2.RIGHT   ## the way the column goes there, a unit vector
	var reach := 0.0           ## how far the steep run goes on along it

	func _init(p_a: Vector2, p_b: Vector2, p_dir: Vector2, p_reach: float) -> void:
		a = p_a
		b = p_b
		dir = p_dir
		reach = p_reach

	func middle() -> Vector2:
		return a.lerp(b, 0.5)

	## This bar grown about its middle to at least `min_len` (a far, small bar
	## must still be seen).
	func at_least(min_len: float) -> Bar:
		var span := a.distance_to(b)
		if span >= min_len or span < 0.001:
			return self
		var half := (b - a) / span * min_len * 0.5
		return Bar.new(middle() - half, middle() + half, dir, reach)

	## The hatch ticks: short strokes `gap` apart along the bar, `length` long,
	## each two points. They stand on the far side of the bar (the side the
	## column would climb toward), like a scarp's hachures.
	func hatches(gap: float, length: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		var span := a.distance_to(b)
		if span < 1.0 or gap <= 0.0:
			return out
		var along := (b - a) / span
		for i in int(floor(span / gap)) + 1:
			var at := a + along * minf(float(i) * gap, span)
			out.append(at)
			out.append(at + dir * length)
		return out

	## This bar kept off `keep_off` (standing pieces, towns' names): the whole
	## bar moved along `dir`, ahead or back, the nearest spot first, `step` at a
	## time and at most `reach`; when no spot clears it whole, the longest
	## stretch that touches none of them, nearest spot first, kept when at least
	## `min_len` long. Null when nothing is kept (the bar is then not drawn).
	func clear_of(keep_off: Array[Rect2], step: float, min_len := INF) -> Bar:
		var shifts: Array[float] = [0.0]
		if step > 0.0:
			var s := step
			while s <= reach + 0.001:
				shifts.append(s)
				shifts.append(-s)
				s += step
		var whole := a.distance_to(b)
		for need: float in [whole, minf(min_len, whole)]:
			for shift in shifts:
				var kept := __stretch_off(keep_off, shift, need)
				if kept != null:
					return kept
		return null

	## The longest stretch of this bar, moved `shift` along `dir`, that touches
	## none of `keep_off`; null when it is shorter than `need`.
	func __stretch_off(keep_off: Array[Rect2], shift: float, need: float) -> Bar:
		var from := a + dir * shift
		var to := b + dir * shift
		var gaps: Array[Vector2] = [Vector2(0.0, 1.0)]   # the clear stretches, as t along from -> to
		for r in keep_off:
			var cut := WarSlopeBars._span(from, to - from, r.position, r.end)
			if cut.x < 0.0:
				continue
			var next: Array[Vector2] = []
			for g in gaps:
				if cut.y <= g.x or cut.x >= g.y:
					next.append(g)
					continue
				if cut.x > g.x:
					next.append(Vector2(g.x, cut.x))
				if cut.y < g.y:
					next.append(Vector2(cut.y, g.y))
			gaps = next
		var best := Vector2(-1.0, -1.0)
		for g in gaps:
			if g.y - g.x > best.y - best.x:
				best = g
		if best.x < 0.0 or (best.y - best.x) * from.distance_to(to) < need - 0.001:
			return null
		return Bar.new(from.lerp(to, best.x), from.lerp(to, best.y), dir, reach)


## Where a line meets a cell (metres), and which way it goes there.
class Crossing:
	extends RefCounted
	var at := Vector2.ZERO
	var dir := Vector2.RIGHT

	func _init(p_at: Vector2, p_dir: Vector2) -> void:
		at = p_at
		dir = p_dir


## chain: pack-px points, from the regiment's TRUE spot through its waypoints
## to the tip — which cells are blocked stays the router's truth. Each bar is
## laid across the CRAYON the player sees: the route the column walks
## (ArmyRoute.curve_px, as WarOrderArrows.screen_line draws it), starting from
## `shown`, the piece's DISPLAYED spot (WarPieces spreads a camp's pieces
## apart; Vector2(-1, -1), the default, = the true spot), at the place it meets
## the run — where it goes round, its nearest pass, the bend.
static func bars(repo: DataRepository, chain: Array, shown := Vector2(-1, -1)) -> Array[Bar]:
	var out: Array[Bar] = []
	var grid := MarchPath.of_pack(repo)
	if grid == null or chain.size() < 2:
		return out
	var pts: Array = []
	for p: Vector2 in chain:
		pts.append(ArmyRoute.pack_to_metres(repo, p))
	var wps: Array = pts.slice(1, pts.size() - 1)
	var line: Array = []
	for p: Vector2 in ArmyRoute.curve_px(repo, chain[0], chain.slice(1, chain.size() - 1), chain[chain.size() - 1]):
		line.append(ArmyRoute.pack_to_metres(repo, p))
	if shown.x >= 0.0:
		line[0] = ArmyRoute.pack_to_metres(repo, shown)
	var meant: Array = [pts[0], pts[pts.size() - 1]]   # the line the router cuts into runs
	if not wps.is_empty():
		meant = [pts[0]]
		for leg: Array in MarchRoute.legs(MarchRoute.distinct(pts), int(repo.bal("army_route_sample_m"))):
			meant.append_array(leg)
	var half := (repo.bal("war_slope_bar_pad_cells") + 0.5) * float(grid.cell_m)   # metres
	var cell_px := float(grid.cell_m) / float(ArmyRoute.metres_per_pack_px(repo))
	for run: Array in MarchPath.blocked_runs(repo, pts[0], wps, pts[pts.size() - 1]):
		var hit := _meet(line, meant, run, float(grid.cell_m))
		var across := Vector2(-hit.dir.y, hit.dir.x) * half
		var a := hit.at - across   # `hit` lies on the crayon, by the run's entry
		var b := hit.at + across
		var n := maxi(absi((run[1] as Vector2i).x - (run[0] as Vector2i).x),
			absi((run[1] as Vector2i).y - (run[0] as Vector2i).y)) + 1
		out.append(Bar.new(ArmyRoute.metres_to_pack(repo, Vector2i(a.round())),
			ArmyRoute.metres_to_pack(repo, Vector2i(b.round())), hit.dir, float(n) * cell_px))
	return out


## Where the crayon meets a run [entry cell, exit cell] (metres): where it
## touches the entry cell, else (it goes round) its point nearest the place the
## meant line (`meant`, from the true spot) enters the run.
static func _meet(crayon: Array, meant: Array, run: Array, cell_m: float) -> Crossing:
	var c0: Vector2i = run[0]
	var lo := Vector2(c0) * cell_m
	var hit := _touch(crayon, lo, lo + Vector2(cell_m, cell_m))
	if hit != null:
		return hit
	var anchor := _entry(meant, c0, cell_m).at
	var best: Crossing = null
	var best_d := INF
	for i in crayon.size() - 1:
		var p := Vector2(crayon[i] as Vector2i)
		var q := Vector2(crayon[i + 1] as Vector2i)
		if p.distance_to(q) < 1.0:
			continue
		var at := Geometry2D.get_closest_point_to_segment(anchor, p, q)
		if at.distance_to(anchor) < best_d - 0.001:
			best_d = at.distance_to(anchor)
			best = Crossing.new(at, (q - p).normalized())
	return best if best != null else _entry(crayon, c0, cell_m)


## Where the line first touches the box lo..hi (metres), null when never.
static func _touch(line: Array, lo: Vector2, hi: Vector2) -> Crossing:
	for i in line.size() - 1:
		var p := Vector2(line[i] as Vector2i)
		var q := Vector2(line[i + 1] as Vector2i)
		if p.distance_to(q) < 1.0:
			continue
		var t := _clip(p, q - p, lo, hi)
		if t >= 0.0:
			return Crossing.new(p + (q - p) * t, (q - p).normalized())
	return null


## Where the sampled route line first touches `cell`'s box (a corner touch
## counts), clipped to the box. Falls back to the cell's centre and the first chord.
static func _entry(line: Array, cell: Vector2i, cell_m: float) -> Crossing:
	var lo := Vector2(cell) * cell_m
	var hi := lo + Vector2(cell_m, cell_m)
	var first := Vector2.RIGHT
	for i in line.size() - 1:
		var p := Vector2(line[i] as Vector2i)
		var q := Vector2(line[i + 1] as Vector2i)
		if p.distance_to(q) < 1.0:
			continue
		if i == 0:
			first = (q - p).normalized()
		var t := _clip(p, q - p, lo, hi)
		if t >= 0.0:
			return Crossing.new(p + (q - p) * t, (q - p).normalized())
	return Crossing.new((lo + hi) * 0.5, first)


## Liang-Barsky: the parameter t (0..1) where p + t * d first enters the closed
## box lo..hi, or -1.0 when the segment never touches it.
static func _clip(p: Vector2, d: Vector2, lo: Vector2, hi: Vector2) -> float:
	var t0 := 0.0
	var t1 := 1.0
	var ps := [-d.x, d.x, -d.y, d.y]
	var qs := [p.x - lo.x, hi.x - p.x, p.y - lo.y, hi.y - p.y]
	for k in 4:
		if is_zero_approx(ps[k]):
			if qs[k] < 0.0:
				return -1.0
		else:
			var r: float = qs[k] / ps[k]
			if ps[k] < 0.0:
				t0 = maxf(t0, r)
			else:
				t1 = minf(t1, r)
	if t0 > t1 + 1e-9:
		return -1.0
	return t0


## Liang-Barsky both ways: Vector2(t in, t out) of p + t * d (0..1) through the
## closed box lo..hi, Vector2(-1, -1) when the segment never touches it.
static func _span(p: Vector2, d: Vector2, lo: Vector2, hi: Vector2) -> Vector2:
	var t0 := 0.0
	var t1 := 1.0
	var ps := [-d.x, d.x, -d.y, d.y]
	var qs := [p.x - lo.x, hi.x - p.x, p.y - lo.y, hi.y - p.y]
	for k in 4:
		if is_zero_approx(ps[k]):
			if qs[k] < 0.0:
				return Vector2(-1.0, -1.0)
		else:
			var r: float = qs[k] / ps[k]
			if ps[k] < 0.0:
				t0 = maxf(t0, r)
			else:
				t1 = minf(t1, r)
	if t0 > t1 + 1e-9:
		return Vector2(-1.0, -1.0)
	return Vector2(t0, t1)


## The name boxes (ring, name, marks; WarSheetInk's layout) of every town on
## `sheet` whose name could reach into `around`, pack px: what a bar must keep
## off (the seat's town and any other name by the march's start).
static func town_boxes(repo: DataRepository, sheet: Dictionary, around: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if sheet.is_empty():
		return out
	var r: Rect2 = sheet["rect"]
	var k := float(WarRoomInk.tex_size(repo, r).x) / r.size.x   # ink px per pack px
	# a name runs a dozen letters past its ring (WarSheetInk.strokes' window)
	var reach := around.grow(repo.bal("war_ink_label_px") * 16.0 * repo.bal("war_ink_char_w") / k)
	var name_tier := int(repo.bal("war_union_label_min_tier")) \
		if int(sheet.get("cols", 1)) * int(sheet.get("rows", 1)) > 1 else 0
	var codes: Array = repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		var b: Dictionary = repo.burgs[code]
		var at := Vector2(float(b["x"]), float(b["y"]))
		if not reach.has_point(at) or not r.has_point(at):
			continue
		var tier := 3 if String(b.get("is_capital", "0")) == "1" else int(WarSheetInk.TOWN_TIERS.get(String(b.get("group", "")), 0))
		var t := {"at": (at - r.position) * k, "tier": tier, "label": String(b["label"]) if tier >= name_tier else "",
			"name_dx": WarSheetInk.name_dx(repo, tier, 1.0, sheet), "walls": String(b.get("features", "")).split("|").has("walls")}
		t.merge(WarSheetInk.town_marks(repo, code))
		var box := WarSheetInk.town_label_box(repo, t)
		out.append(Rect2(box.position / k + r.position, box.size / k))
	return out
