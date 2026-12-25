@tool
class_name PaperStyle
extends StyleBox
## A sheet of vellum lying on THE WAR TABLE: the map's sheet, the steward's
## report, the news slip, the page the talk is written on. Each is a window of
## ONE picture of real calfskin (assets/2D/ui/war_table/vellum.jpg) at one density
## (`texture_scale`), never the picture stretched over the sheet, so the skin's
## grain is the same size on a slip and on the map's sheet; `place` says where
## on the skin the window lies, so two sheets side by side are not twins. The
## edge is cut by hand: it wanders in by up to `edge_px` in long soft waves
## drawn from a fixed `seed` (presentation only, never the kernel's stream), and
## its rim is thumbed darker (`rim_px`, `rim_color`). The sheet is optionally
## drawn `tilt_deg` off square about its centre (the paper turns; the panel's
## content does not), over a soft shadow thrown down and to the right by the
## table's one light. `rules` draws that many ink rules round the content (the
## sheet's frame round the map); `pin` a brass pin at the head. Each paper's look
## is a .tres in assets/2D/ui/war_table/styles/, edited in the inspector.

## Design px between two points of the edge.
const EDGE_STEP := 6.0
## Design px from a corner over which the edge's wave dies away, so that two
## sides always meet in the corner and never cross.
const CORNER_CALM := 14.0

@export var texture: Texture2D = null
## Texture px per design px (the window grows to ~3x the design size). A sheet
## larger than the picture at this density takes as much of it as fits, evenly.
@export var texture_scale := 1.6
## Where the window's top left lies on the skin, as a share of the picture.
@export var place := Vector2.ZERO
@export var tint := Color.WHITE
@export var edge_px := 1.6
@warning_ignore("shadowed_global_identifier")
@export var seed := 7
## How far in the thumbed rim reaches, and its colour at the edge itself.
@export var rim_px := 9.0
@export var rim_color := Color(0.36, 0.22, 0.09, 0.42)
@export var tilt_deg := 0.0
@export var shadow_offset := Vector2(6, 10)
@export var shadow_alpha := 0.34
@export var shadow_soft := 7.0
@export var shadow_color := Color.BLACK
## Ink rules round the content rect: count, width, the gap between them and how
## far outside the content the first sits.
@export var rules := 0
@export var rule_width := 1.5
@export var rule_gap := 4.0
@export var rule_out := 3.0
@export var rule_color := Color("3b2a1b")
@export var pin := false
## When > 0, the paper is drawn only this tall from the top of its rect (a
## report sized to its content; the table shows below it).
var fit_height := 0.0
@export var pin_px := 12.0
@export var brass: Array[Color] = [Color("f4db9a"), Color("b08a3e"), Color("6b4e1c")]

## The paper's outline for `rect`, clockwise from its top left, turned by tilt_deg.
func outline(rect: Rect2) -> PackedVector2Array:
	return _turned(rect, _edge(rect, 0.0))

## The window of the picture a sheet of `size` shows, in texture px.
func window(size: Vector2) -> Rect2:
	var tex := texture.get_size()
	var density := minf(texture_scale, minf(tex.x / maxf(size.x, 1.0), tex.y / maxf(size.y, 1.0)))
	var span := size * density
	return Rect2((place * tex).clamp(Vector2.ZERO, tex - span), span)

## The hand-cut edge of an unturned sheet, `inset` px further in.
func _edge(rect: Rect2, inset: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for side in 4:
		var from: Vector2 = corners[side]
		var to: Vector2 = corners[(side + 1) % 4]
		var length := from.distance_to(to)
		var along := (to - from) / maxf(length, 0.001)
		var inward := Vector2(-along.y, along.x)
		var wave := Vector3(rng.randf_range(90.0, 160.0), rng.randf_range(34.0, 60.0), rng.randf_range(13.0, 21.0))
		var phase := Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU
		var steps := maxi(int(length / EDGE_STEP), 1)
		for i in steps:
			var at := length * float(i) / float(steps)
			var wander := 0.5 + 0.28 * sin(at * TAU / wave.x + phase.x) \
				+ 0.15 * sin(at * TAU / wave.y + phase.y) + 0.07 * sin(at * TAU / wave.z + phase.z)
			var calm := clampf(minf(at, length - at) / CORNER_CALM, 0.0, 1.0)
			# the inner line keeps clear of the corners by as much as it lies in
			var run := clampf(at, minf(inset, length * 0.5), maxf(length - inset, length * 0.5))
			pts.append(from + along * run + inward * (edge_px * wander * calm + inset))
	return pts

func _turned(rect: Rect2, pts: PackedVector2Array) -> PackedVector2Array:
	if absf(tilt_deg) <= 0.001:
		return pts
	var c := rect.get_center()
	return Transform2D(0.0, c) * Transform2D(deg_to_rad(tilt_deg), Vector2.ZERO) * Transform2D(0.0, -c) * pts

func _draw(ci: RID, rect: Rect2) -> void:
	if fit_height > 0.0 and fit_height < rect.size.y:
		rect = Rect2(rect.position, Vector2(rect.size.x, fit_height))
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var flat := _edge(rect, 0.0)
	var pts := _turned(rect, flat)
	if pts.size() < 3:
		return
	var c := rect.get_center()
	# the shadow: three layers, each grown by shadow_soft, their alphas summing to shadow_alpha at the core
	var shares := [0.5, 0.3, 0.2]
	for i in 3:
		var grow := shadow_soft * float(i)
		var sx := (rect.size.x + 2.0 * grow) / maxf(rect.size.x, 1.0)
		var sy := (rect.size.y + 2.0 * grow) / maxf(rect.size.y, 1.0)
		var sh := PackedVector2Array()
		for p in pts:
			sh.append(c + shadow_offset + Vector2((p.x - c.x) * sx, (p.y - c.y) * sy))
		var col := Color(shadow_color.r, shadow_color.g, shadow_color.b, shadow_alpha * shares[i])
		RenderingServer.canvas_item_add_polygon(ci, sh, PackedColorArray([col]))
	if texture != null:
		var skin := window(rect.size)
		var tex := texture.get_size()
		var uvs := PackedVector2Array()
		for p in flat:
			uvs.append((skin.position + (p - rect.position) / rect.size * skin.size) / tex)
		RenderingServer.canvas_item_add_polygon(ci, pts, PackedColorArray([tint]), uvs, texture.get_rid())
	else:
		RenderingServer.canvas_item_add_polygon(ci, pts, PackedColorArray([tint]))
	_draw_rim(ci, rect, pts)
	_draw_rules(ci, rect)
	if pin:
		_draw_pin(ci, Vector2(c.x, rect.position.y + pin_px * 0.9))

## The rim the hands have darkened, fading inwards.
func _draw_rim(ci: RID, rect: Rect2, outer: PackedVector2Array) -> void:
	var reach := minf(rim_px, minf(rect.size.x, rect.size.y) * 0.25)
	if reach <= 0.0 or rim_color.a <= 0.0:
		return
	var inner := _turned(rect, _edge(rect, reach))
	var n := outer.size()
	var points := outer + inner
	var colors := PackedColorArray()
	var edge := Color(rim_color, rim_color.a * tint.a)
	for i in n * 2:
		colors.append(edge if i < n else Color(edge, 0.0))
	var indices := PackedInt32Array()
	for i in n:
		var j := (i + 1) % n
		indices.append_array([i, j, n + i, j, n + j, n + i])
	RenderingServer.canvas_item_add_triangle_array(ci, indices, points, colors)

func _draw_rules(ci: RID, rect: Rect2) -> void:
	var inner := Rect2(rect.position + Vector2(content_margin_left, content_margin_top),
		rect.size - Vector2(content_margin_left + content_margin_right, content_margin_top + content_margin_bottom))
	for i in rules:
		var r := inner.grow(rule_out + float(i) * (rule_gap + rule_width))
		var w := rule_width if i == 0 else rule_width * 0.6
		var col := rule_color if i == 0 else Color(rule_color, rule_color.a * 0.6)
		RenderingServer.canvas_item_add_rect(ci, Rect2(r.position, Vector2(r.size.x, w)), col)
		RenderingServer.canvas_item_add_rect(ci, Rect2(Vector2(r.position.x, r.end.y - w), Vector2(r.size.x, w)), col)
		RenderingServer.canvas_item_add_rect(ci, Rect2(r.position, Vector2(w, r.size.y)), col)
		RenderingServer.canvas_item_add_rect(ci, Rect2(Vector2(r.end.x - w, r.position.y), Vector2(w, r.size.y)), col)

## A brass pin seen from above: its shadow, the dark rim, the body, a lit spot.
func _draw_pin(ci: RID, at: Vector2) -> void:
	var r := pin_px * 0.5
	BrassStyle.draw_brass(ci, at, r, brass, shadow_alpha)
