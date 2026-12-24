class_name WarPlanHud
extends Control
## The staff's strokes LIVE on the screen: the one being drawn, one being
## dragged, the march pending on its confirm, a chosen stroke's chalk handles
## and a chosen front's facing arrow — in screen px, drawn as the
## plan layer draws (WarPlanDraw) until the release paints them into
## plan_tex. Under them all, every march's blue crayon arrow, drafted or
## sealed (WarRoomPointer.orders), redrawn from the state so it
## follows its piece. Takes no mouse.


## A small arrow on the glass, screen px.
class Arrow extends RefCounted:
	var at := Vector2.ZERO
	var dir := Vector2.RIGHT   # a unit vector
	var text := ""             # what is written by it, "" nothing

	func _init(p_at: Vector2, p_dir: Vector2, p_text := "") -> void:
		at = p_at
		dir = p_dir
		text = p_text


var _ink: WarPlanInk   # what is in the hand now, screen px; null: nothing
var _look: WarPlanDraw
var _handles := PackedVector2Array()
var _chalk := Color.WHITE
var _handle_r := 7.0
var _facing: Arrow = null   # a chosen front's; null: none
var _facing_len := 14.0
var _road: Array = []   # runs of PackedVector2Array, screen px
var _exit: Arrow = null   # where the road leaves the sheet; null: it does not
var _exit_px := 18
var _exit_halo_px := 5
var _exit_halo_alpha := 0.85
var _orders: WarPlanInk   # the marches' arrows, screen px; null: none
var _orders_look: WarPlanDraw
var _gold := Color.GOLD
var _road_w := 6.0
var _road_dash := 16.0
var _slope: Array[WarSlopeBars.Bar] = []   # barrier bars where the ground is too steep to climb, screen px
var _slope_colour := Color.WHITE
var _slope_w := 4.0
var _hatch_gap := 6.0
var _hatch_len := 6.0


func show_live(ink: WarPlanInk, look: WarPlanDraw, handles: PackedVector2Array, chalk: Color, handle_r: float,
		p_facing: Arrow = null, facing_len := 14.0) -> void:
	# the wax tooth's UVs run past 1 across a stroke: it tiles (a sampling rule, not a look)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_ink = ink
	_look = look
	_handles = handles
	_chalk = chalk
	_handle_r = handle_r
	_facing = p_facing
	_facing_len = facing_len
	queue_redraw()


## The bold dashed gold supply road of a pending march, under its
## crayon; empty: none.
func show_road(road: Array, gold: Color, width: float, dash: float, p_exit_mark: Arrow = null,
		font_px := 18, halo_px := 5, halo_alpha := 0.85) -> void:
	_road = road
	_exit = p_exit_mark
	_exit_px = font_px
	_exit_halo_px = halo_px
	_exit_halo_alpha = halo_alpha
	_gold = gold
	_road_w = width
	_road_dash = dash
	queue_redraw()


## Every march's blue crayon arrow, UNDER the pending march and the supply
## road. `null`: none.
func show_orders(ink: WarPlanInk, look: WarPlanDraw) -> void:
	if ink == null and _orders == null:
		return
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_orders = ink
	_orders_look = look
	queue_redraw()


## Barrier bars across the marches where the ground is too steep for a column
## (WarSlopeBars): each a bar with hachure ticks,
## over every crayon, the pending one too; `width`, `hatch_gap` and `hatch_len`
## in screen px. Empty clears.
func show_slope(bars: Array[WarSlopeBars.Bar], colour: Color, width: float, hatch_gap: float, hatch_len: float) -> void:
	if bars.is_empty() and _slope.is_empty():
		return
	_slope = bars
	_slope_colour = colour
	_slope_w = width
	_hatch_gap = hatch_gap
	_hatch_len = hatch_len
	queue_redraw()


## The barrier bars drawn now (tests read them).
func slope_bars() -> Array[WarSlopeBars.Bar]:
	return _slope


## The marches' arrows drawn now, null for none (tests read them).
func orders_ink() -> WarPlanInk:
	return _orders


## The road drawn now (tests read it).
func runs() -> Array:
	return _road


## Where the road leaves the sheet (null none; tests read it).
func exit_mark() -> Arrow:
	return _exit


## The facing arrow drawn now (null none; tests read it).
func facing() -> Arrow:
	return _facing


func clear_live() -> void:
	if _ink == null and _handles.is_empty() and _facing == null and _road.is_empty() and _exit == null:
		return
	_ink = null
	_handles = PackedVector2Array()
	_facing = null
	_road = []
	_exit = null
	queue_redraw()


## True while anything is drawn (tests read it).
func drawing() -> bool:
	return _ink != null or not _handles.is_empty() or _facing != null or not _road.is_empty() \
		or (_orders != null and not _orders.is_empty()) or not _slope.is_empty()


func _draw() -> void:
	if _orders != null:
		_orders_look.paint(self, _orders)
	if not _road.is_empty():
		var edge := _gold.darkened(0.5)
		var dashed: Array = []
		for road: PackedVector2Array in _road:
			dashed.append_array(WarPlanGeometry.dashes(road, _road_dash, _road_dash * 0.5))
		for run: PackedVector2Array in dashed:
			draw_polyline(run, edge, _road_w + 2.0, true)
		for run: PackedVector2Array in dashed:
			draw_polyline(run, _gold, _road_w, true)
	if _exit != null:
		_draw_exit()
	if _ink != null:
		_look.paint(self, _ink)
	_draw_slope()   # over every crayon, the pending one too: one stacking for draft and pending
	for h in _handles:
		draw_circle(h, _handle_r, Color(_chalk, 0.35))
		draw_arc(h, _handle_r, 0.0, TAU, 20, _chalk, 1.5, true)
	if _facing != null:
		# a chalk arrow off the line's middle, pointing where the teeth point:
		# a click flips them, a drag across the line turns them there
		var at := _facing.at
		var d := _facing.dir
		var tail := at - d * _facing_len * 0.5
		var tip := at + d * _facing_len * 0.5
		var side := Vector2(-d.y, d.x) * _facing_len * 0.32
		draw_circle(at, _facing_len * 0.75, Color(_chalk, 0.3))
		draw_line(tail, tip - d * _facing_len * 0.3, _chalk, 2.5, true)
		draw_colored_polygon(PackedVector2Array([tip, tip - d * _facing_len * 0.45 + side, tip - d * _facing_len * 0.45 - side]), _chalk)


func _draw_slope() -> void:
	for bar in _slope:
		var ticks := bar.hatches(_hatch_gap, _hatch_len)
		for i in range(0, ticks.size(), 2):
			draw_line(ticks[i], ticks[i + 1], _slope_colour, maxf(1.5, _slope_w * 0.4), true)
		draw_line(bar.a, bar.b, _slope_colour.darkened(0.45), _slope_w + 2.0, true)
		draw_line(bar.a, bar.b, _slope_colour, _slope_w, true)


## The named exit: a small arrowhead at the sheet's edge pointing off it, and
## "from TOWN · SHEET" in the edge arrows' lettering, inked as the plan is.
func _draw_exit() -> void:
	var at := _exit.at
	var d := _exit.dir
	var side := Vector2(-d.y, d.x) * _road_w * 1.1
	var back := at - d * _road_w * 2.2
	var tri := PackedVector2Array([at + d * _road_w * 0.4, back + side, back - side])
	draw_colored_polygon(tri, _gold.darkened(0.5))
	var inner := PackedVector2Array([at, back + side * 0.6, back - side * 0.6])
	draw_colored_polygon(inner, _gold)
	var font := _look.font if _look.font != null else ThemeDB.fallback_font
	var text := _exit.text
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _exit_px).x
	# the name is ink lifted just above the road, running inward from the arrowhead
	var pos := Vector2(back.x - d.x * 10.0 - (w if d.x > 0.0 else 0.0), back.y - _road_w * 2.2 - 2.0)
	DrawText.halo(self, font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, _exit_px, _exit_halo_px, Color(_look.halo, _exit_halo_alpha))
	DrawText.line(self, font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, _exit_px, _look.colours["ink"])
