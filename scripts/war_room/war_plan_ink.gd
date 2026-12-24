class_name WarPlanInk
extends RefCounted
## The ink of the plans at one scale, in the px of what it is drawn on, every
## width a table millimetre (`war_plan_*_mm`): CRAYON polygons (an axis arrow's
## band and head, a front's line and teeth) filled with the wax tooth, PEN lines
## (phase lines, objective rings) in plain ink, and NAMES. One is a sheet's whole
## plan layer (`strokes`: a stroke shows on every sheet its box touches); others
## are what the HUD draws live. WarPlanDraw draws it. A `colour` is a WarPlans
## colour name, or one of WarPlanDraw's own.

const RING_SEGMENTS := 72

var crayon: Array[Fill] = []
var pen: Array[Line] = []
var names: Array[Name] = []

var __repo: DataRepository
var __mm := 0.0   # px a table millimetre


## A polygon filled in crayon.
class Fill:
	extends RefCounted
	var poly: PackedVector2Array
	var colour: String

	func _init(p_poly: PackedVector2Array, p_colour: String) -> void:
		poly = p_poly
		colour = p_colour


## A line of the pen.
class Line:
	extends RefCounted
	var points: PackedVector2Array
	var colour: String
	var width: float

	func _init(p_points: PackedVector2Array, p_colour: String, p_width: float) -> void:
		points = p_points
		colour = p_colour
		width = p_width


## A stroke's name, centred on `at`.
class Name:
	extends RefCounted
	var at: Vector2
	var text: String
	var colour: String
	var size: float
	var caps: bool   ## in small capitals

	func _init(p_at: Vector2, p_text: String, p_colour: String, p_size: float, p_caps := false) -> void:
		at = p_at
		text = p_text
		colour = p_colour
		size = p_size
		caps = p_caps


func _init(repo: DataRepository, mm: float) -> void:
	__repo = repo
	__mm = mm


## `sheet` is the laid sheet's key (WarSheets.union) or a sheet index.
static func cache_key(state: GameState, sheet: Variant) -> int:
	return hash([sheet, int(state.war_plans.get("rev", 0))])


## The strokes on `sheet`, `tex_px` wide; without the stroke `hidden`.
static func strokes(repo: DataRepository, state: GameState, sheet: Dictionary, tex_px: int, table_w_m: float, hidden := "") -> WarPlanInk:
	var ink := WarPlanInk.new(repo, float(tex_px) / (table_w_m * 1000.0))
	var rect: Rect2 = sheet["rect"]
	var k := float(tex_px) / rect.size.x
	for s: Dictionary in WarPlans.strokes_in(repo, state, rect):
		if hidden != "" and String(s.get("id", "")) == hidden:
			continue
		var ctrl := PackedVector2Array()
		for p in WarPlans.points_px(repo, s):
			ctrl.append((p - rect.position) * k)
		ink.add_stroke(s, ctrl, WarPlans.radius_px(repo, s) * k)
	return ink


## Whether there is nothing to draw.
func is_empty() -> bool:
	return crayon.is_empty() and pen.is_empty() and names.is_empty()


## One stroke, its control points and its radius already in the ink's px. A
## stroke of a kind the pack does not know leaves nothing.
func add_stroke(s: Dictionary, ctrl: PackedVector2Array, r: float) -> void:
	var kind: Dictionary = __repo.war_plan_kinds.get(String(s["kind"]), {})
	if kind.is_empty():
		return
	var colour := String(s["colour"])
	var dashed := int(s.get("dashed", 0)) != 0
	var name := String(s.get("name", ""))
	if String(kind["gesture"]) == "ring":
		if not ctrl.is_empty() and r > 0.0:
			__add_ring(ctrl[0], r, colour, dashed, name)
		return
	if ctrl.size() < 2:
		return
	var path := __curve(ctrl)
	if bool(kind["pen"]):
		__add_pen(path, colour, __px("war_plan_pen_mm"), true)
	elif bool(kind["head"]):
		__add_arrow(path, colour, dashed)
		return   # an arrow carries no name
	else:
		var width := __px("war_plan_front_mm")
		for run: PackedVector2Array in __dashes(path) if dashed else [path]:
			__add_band(run, width, colour)
		if bool(kind["teeth"]):
			var side := -1 if int(s.get("flip", 0)) != 0 else 1
			for tooth: PackedVector2Array in WarPlanGeometry.teeth(path, __px("war_plan_tooth_every_mm"),
					__px("war_plan_tooth_base_mm"), __px("war_plan_tooth_h_mm") + width * 0.5, side):
				crayon.append(Fill.new(tooth, colour))
	if name != "":
		__add_end_names(path, name, colour)


## One march's crayon (WarOrderArrows): `lines` the members' walked curves in
## the ink's px, the lead's first — it is the arrow with its head, each other a
## feeder war_order_feeder_mm wide; `start_cut` px cut off each line's start
## (the plinth's edge: a mark never lies on a standing piece).
func add_march(lines: Array[PackedVector2Array], colour: String, start_cut: float) -> void:
	var own := WarPlanInk.new(__repo, __mm)
	for i in lines.size():
		var ctrl := WarPlanGeometry.cut(lines[i], start_cut, WarPlanGeometry.length(lines[i]))
		if ctrl.size() < 2:
			continue
		if i == 0:
			own.__add_arrow(__curve(ctrl), colour, false)
		else:
			own.__add_band(__curve(ctrl), __px("war_order_feeder_mm"), colour)
	# ONE crayon outline for the arrow: a feeder's or the head's own rim never
	# shows through the band it joins, nor a paler draft darkens where they overlap
	for poly: PackedVector2Array in WarOrderArrows.union(own.crayon.map(func(f: Fill) -> PackedVector2Array: return f.poly)):
		crayon.append(Fill.new(poly, colour))


## A balance width in table millimetres, in px.
func __px(balance_key: String) -> float:
	return __repo.bal(balance_key) * __mm


func __curve(ctrl: PackedVector2Array) -> PackedVector2Array:
	return WarPlanGeometry.curve(ctrl, maxf(__mm, 0.5))


func __dashes(line: PackedVector2Array) -> Array:
	return WarPlanGeometry.dashes(line, __px("war_plan_dash_mm"), __px("war_plan_gap_mm"))


## An objective: two rims of the pen, the outer the bolder, and the name above.
func __add_ring(centre: Vector2, r: float, colour: String, dashed: bool, name: String) -> void:
	var width := __px("war_plan_pen_mm")
	for rim: float in [r, maxf(r - width * 3.0, width)]:
		var ring := PackedVector2Array()
		for i in RING_SEGMENTS + 1:
			ring.append(centre + Vector2.from_angle(TAU * float(i) / RING_SEGMENTS) * rim)
		__add_pen(ring, colour, width * (1.6 if rim == r else 1.0), dashed)
	if name != "":
		var size := __px("war_plan_name_mm")
		names.append(Name.new(centre + Vector2(0, -r - size * 0.9), name, colour, size, true))


## An axis arrow: a band narrowing to its neck, and a filled head.
func __add_arrow(path: PackedVector2Array, colour: String, dashed: bool) -> void:
	var a := WarPlanGeometry.arrow(path, __px("war_plan_arrow_tail_mm"), __px("war_plan_arrow_neck_mm"),
		__px("war_plan_arrow_head_mm"), __px("war_plan_arrow_head_w_mm"))
	var neck := WarPlanGeometry.length(path) - __px("war_plan_arrow_head_mm")
	var body := WarPlanGeometry.cut(path, 0.0, maxf(neck, 0.0))
	var width := (__repo.bal("war_plan_arrow_tail_mm") + __repo.bal("war_plan_arrow_neck_mm")) * 0.5 * __mm
	if dashed:
		# a dash a few widths long, or the broad band breaks into squares
		for d: PackedVector2Array in WarPlanGeometry.dashes(body, maxf(__px("war_plan_dash_mm"), width * 2.5),
				maxf(__px("war_plan_gap_mm"), width * 0.8)):
			__add_band(d, width, colour)
	elif Geometry2D.triangulate_polygon(a["band"]).is_empty():
		__add_band(body, width, colour)   # a band crossing itself on a tight turn: an even one instead
	else:
		crayon.append(Fill.new(a["band"], colour))
	crayon.append(Fill.new(a["head"], colour))


## A crayon line of even width as simple polygons (Clipper's offset: a tight
## turn never crosses itself, which a polygon fill would refuse).
func __add_band(line: PackedVector2Array, width: float, colour: String) -> void:
	if line.size() < 2:
		return
	var polys := Geometry2D.offset_polyline(line, width * 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT)
	for poly: PackedVector2Array in polys:
		if polys.size() == 1 or not Geometry2D.is_polygon_clockwise(poly):   # a hole (clockwise) is left unfilled
			crayon.append(Fill.new(poly, colour))


func __add_pen(line: PackedVector2Array, colour: String, width: float, dashed: bool) -> void:
	for run: PackedVector2Array in __dashes(line) if dashed else [line]:
		pen.append(Line.new(run, colour, width))


## A line's name at both its ends, a little beyond each, upright.
func __add_end_names(path: PackedVector2Array, name: String, colour: String) -> void:
	var size := __px("war_plan_name_mm")
	var n := path.size()
	for end: Array in [[path[0], path[0] - path[mini(1, n - 1)]], [path[n - 1], path[n - 1] - path[maxi(n - 2, 0)]]]:
		var dir: Vector2 = (end[1] as Vector2).normalized()
		names.append(Name.new((end[0] as Vector2) + dir * size * 0.9, name, colour, size))
