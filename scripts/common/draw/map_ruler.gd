class_name MapRuler
extends RefCounted
## The ruler's look and arithmetic, all static: the MARCH aim's ruler on the
## 3D map and the march routes' dashes draw with it. Lengths
## read in the pack's own measure (map_info.csv distance_scale, distance_unit).
##
## draw() is the look: an ink dashed line on a pale halo, a dot and a crossbar
## at each end (or an arrowhead), a one-sided tick at every 1-2-5 step, the
## reading at the middle (political_palette ruler_*, balance map_ruler_*).


## A length in the pack's unit: whole from 10 up, one decimal under it.
static func reading(dist: float, unit: String) -> String:
	var num := ScaleBar.trim_zeros(snappedf(dist, 0.1)) if dist < 10.0 \
		else str(int(roundf(dist)))
	return "%s %s" % [num, unit] if unit != "" else num


## The tick step: the 1-2-5 step nearest above `min_px` screen px, given
## how many measuring units one screen px spans.
static func tick_step(units_per_px: float, min_px: float) -> float:
	return MapGeometry.nice_step(units_per_px * min_px)


## Distances from the anchor of every tick strictly inside a ruler of
## `length`, `step` apart.
static func ticks(length_units: float, step: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if step <= 0.0:
		return out
	var d := step
	while d < length_units - step * 1e-4:
		out.append(d)
		d += step
	return out


## The ruler on `ci` in its own px, its ink and sizes from `data`: `a` the anchor, `b` the other end, `tick_pts`
## the ticks' screen points along it, `text` the reading. `px` scales every
## balance px value (1 for a Control drawn in design px). `ink_over` (alpha
## > 0) replaces the ink, and `arrow` ends the rule at `b` in an arrowhead
## instead of a crossbar — the MARCH aim's ruler, in the player's realm's colour. `path` (a..b, at least two
## points) lays the rule along it instead of the straight line — the aim's,
## draped on the ground the column will walk.
static func draw(ci: CanvasItem, data: DataRepository, a: Vector2, b: Vector2, tick_pts: PackedVector2Array,
		text: String, px: float = 1.0, ink_over := Color(0, 0, 0, 0), arrow := false,
		path := PackedVector2Array()) -> void:
	var ink := ink_over if ink_over.a > 0.0 else MapPalette.named(data, "ruler_ink")
	var halo := MapPalette.named(data, "ruler_halo")
	halo.a = data.bal("map_ruler_halo_alpha")
	var w := data.bal("map_ruler_width_px") * px
	var hw := w + 2.0 * data.bal("map_ruler_halo_px") * px
	var anchor_r := data.bal("map_ruler_anchor_px") * px
	var tick_len := data.bal("map_ruler_tick_px") * px
	var line := path if path.size() >= 2 else PackedVector2Array([a, b])
	var dir := (b - a).normalized() if a.distance_to(b) > 0.001 else Vector2.RIGHT
	var side := Vector2(-dir.y, dir.x)
	# each end is square to the line where it ends, which a draped rule bends
	var side_a := _normal(line[1] - line[0], side)
	var side_b := _normal(line[line.size() - 1] - line[line.size() - 2], side)
	var dir_b := Vector2(side_b.y, -side_b.x)
	# Ticks stand on ONE side, off the line's edge (the side away from the
	# reading), so a tick never crosses a dash into a "+" or a gap into a
	# "T"; each end is a crossbar over a dot, the way a rule ends — nothing
	# a settlement ring or a border could be mistaken for.
	var up := side if side.y < 0.0 else -side
	var down := -up
	var foot := w * 0.5
	var tick_segs: Array = []
	for t in tick_pts:
		tick_segs.append([t + down * foot, t + down * (foot + tick_len)])
	var caps: Array = [[a - side_a * tick_len * 1.6, a + side_a * tick_len * 1.6]]
	if not arrow:
		caps.append([b - side_b * tick_len * 1.6, b + side_b * tick_len * 1.6])
	var head := PackedVector2Array()
	if arrow:
		var hl := data.bal("map_ruler_arrow_px") * px
		head = PackedVector2Array([b, b - dir_b * hl + side_b * hl * 0.55, b - dir_b * hl - side_b * hl * 0.55])
	# Halo first — the line, every tick, both ends — so the ink above reads
	# over snow, sea and grass alike.
	if a.distance_to(b) > 0.001:
		ci.draw_polyline(line, halo, hw, true)
	for seg in tick_segs + caps:
		ci.draw_line(seg[0], seg[1], halo, hw, true)
	ci.draw_circle(a, anchor_r + hw * 0.5, halo)
	if arrow:
		ci.draw_polyline(head + PackedVector2Array([b]), halo, hw, true)
	else:
		ci.draw_circle(b, anchor_r + hw * 0.5, halo)
	if a.distance_to(b) > 0.001:
		dashed_path(ci, line, ink, w, data.bal("map_ruler_dash_px") * px)
	for seg in tick_segs + caps:
		ci.draw_line(seg[0], seg[1], ink, w, true)
	ci.draw_circle(a, anchor_r, ink)
	if arrow:
		# as it is, not triangulated: an end far off the screen leaves a head too thin for that
		ci.draw_primitive(head, PackedColorArray([ink, ink, ink]), PackedVector2Array())
	else:
		ci.draw_circle(b, anchor_r, ink)
	var font := UiPalette.display_font()
	if font == null or text == "":
		return
	var font_px := int(data.bal("map_ruler_font_px") * px)
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px)
	# The reading sits off the line's middle on the side that points up the
	# screen, so it never lies across the dashes or the ticks.
	var centre := line[int(line.size() * 0.5)] if line.size() > 2 else (a + b) * 0.5
	centre += up * (data.bal("map_ruler_label_offset_px") * px + size.y * 0.5)
	var pos := centre + Vector2(-size.x * 0.5, size.y * 0.25)
	DrawText.halo(ci, font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px,
		int(data.bal("map_ruler_label_outline_px") * px), halo)
	DrawText.line(ci, font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, ink)


## `v`'s left normal, or `fallback` for a segment too short to have one.
static func _normal(v: Vector2, fallback: Vector2) -> Vector2:
	return Vector2(-v.y, v.x).normalized() if v.length() > 0.001 else fallback


## A dashed polyline whose dashes run on across its joints (draw_dashed_line
## per segment would restart the pattern at every sample) — the draped rule
## and a march's road ahead. The dashes go down as ONE draw_multiline (a draw
## call per dash is ~30 calls a route at mid zoom).
static func dashed_path(ci: CanvasItem, pts: PackedVector2Array, ink: Color, w: float,
		dash: float, view := Rect2()) -> void:
	if dash <= 0.0:
		ci.draw_polyline(pts, ink, w, true)
		return
	var pieces := dash_pieces(pts, dash, view.grow(w) if view.has_area() else view)
	if not pieces.is_empty():
		ci.draw_multiline(pieces, ink, w, true)


## The dashes of dashed_path as segment pairs [a0, b0, a1, b1, …]: each dash
## `dash` long, running on across the polyline's joints (a dash that turns a
## corner is one piece a side of it). With a `view` only what lies in it is cut, each
## dash where the whole path has it: a road seen close runs a hundred screens on.
static func dash_pieces(pts: PackedVector2Array, dash: float, view := Rect2()) -> PackedVector2Array:
	var out := PackedVector2Array()
	var gone := 0.0  # the path's length before this leg
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg <= 0.0:
			continue
		var span := _span_in(a, b, view) * seg if view.has_area() else Vector2(0.0, seg)
		var at := floorf((gone + span.x) / (dash * 2.0)) * dash * 2.0 - gone  # a dash's start along the leg
		while at < span.y:
			var from := maxf(at, span.x)
			var to := minf(at + dash, span.y)
			if to > from:
				out.append(a.lerp(b, from / seg))
				out.append(a.lerp(b, to / seg))
			at += dash * 2.0
		gone += seg
	return out


## The shares of the way from `a` to `b` between which it lies in `view`; (1, 0) when it never does.
static func _span_in(a: Vector2, b: Vector2, view: Rect2) -> Vector2:
	var span := Vector2(0.0, 1.0)
	for axis: int in 2:
		var way := b[axis] - a[axis]
		if is_zero_approx(way):
			if a[axis] < view.position[axis] or a[axis] > view.end[axis]:
				return Vector2(1.0, 0.0)
			continue
		var one := (view.position[axis] - a[axis]) / way
		var other := (view.end[axis] - a[axis]) / way
		span = Vector2(maxf(span.x, minf(one, other)), minf(span.y, maxf(one, other)))
	return span if span.x < span.y else Vector2(1.0, 0.0)
