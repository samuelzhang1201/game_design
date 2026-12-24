class_name Map3DHudStrength
extends Map3DHudPiece
## A small bar over each unit in a battle, near, where units are figures: the one thing that floats
## over a piece (ART_DIRECTION.md). Its length is the unit's men out of a full unit's
## (`battle_unit_full_men`), so a weak unit's bar is short however full its block stands; a thin line
## runs on to the full length. A mark stands at what the unit brought, and the ground it has lost
## since is dark. It says what the crown knows and no more (KnownStrength): a foe's is cut into the
## steps his strength is reckoned in; that of an own unit which has fought since the king last had
## word of it is dimmed; one close to breaking wears a second, warning outline with a point at
## either end. The look is these exports, edited on the Hud's Strength node in world_map_3d.tscn.

## A full unit's bar: this share of the room of a battle cell, between these widths, design px.
@export var width_share := 0.5
@export var min_px := 34.0
@export var max_px := 110.0
## The bar's height, and how far it stands over the block's heads, design px.
@export var height_px := 5.0
@export var above_px := 9.0
## The ink round it, the ground of what is lost, and the thin line on to a full unit.
@export var ink := Color("1d1712")
@export var ink_px := 1.0
@export var lost := Color(0.11, 0.09, 0.07, 0.62)
@export var line_color := Color(0.95, 0.93, 0.87, 0.55)
## The mark at what the unit brought: how far it stands out over and under the bar, and its width.
@export var mark := Color("f3eedf")
@export var mark_out_px := 2.0
@export var mark_px := 1.5
## How much of a bar is seen when the unit has fought since the king last had word of it.
@export var stale_alpha := 0.45
## The outline of a unit close to breaking: its colour, width, and the points at the bar's ends.
@export var warn := Color("f2b233")
@export var warn_px := 1.5
@export var warn_point_px := 5.0


## One unit's bar as cut: where its left end's middle stands, design px, how long a full one is, and
## the unit's men and what it brought as shares of a full unit.
class Bar:
	var code := ""
	var at := Vector2.ZERO
	var full_px := 0.0
	var men := 0.0
	var brought := 0.0
	var hue := Color()
	var steps := 0  ## a foe's: how many steps a full unit is reckoned in; 0 an own unit
	var stale := false
	var shaken := false


var _known_was: Dictionary = {}


## What the crown knows of each unit in a battle, code -> KnownStrength.Reading: worked out once a
## revision of the kernel.
func readings() -> Dictionary:
	var state := src.game.state()
	if state == null:
		return {}
	return src.game.per_revision(&"strength", func() -> Dictionary:
		var out := {}
		for battle: Battle in state.battles:
			for code: String in battle.att.units + battle.def.units:
				out[code] = KnownStrength.of(ctx.repo, state, battle, code)
		return out)


## A day's losses show though nothing on the map moved.
func _process(_delta: float) -> void:
	if not bound() or src.game.settling():
		return
	var now := readings()
	if not is_same(now, _known_was):
		_known_was = now
		queue_redraw()


## The bars on the screen now, the farthest first.
func bars() -> Array[Bar]:
	var out: Array[Bar] = []
	if not bound() or not src.mode.military or src.mode.symbols or src.game.state() == null or src.game.state().battles.is_empty():
		return out
	var known := readings()
	var full := ctx.repo.bal("battle_unit_full_men")
	var width := clampf(Map3DBattleGroups.lane_m(ctx) / maxf(cam.metres_per_pixel(), 0.0001) * width_share, min_px, max_px)
	var frame := Rect2(Vector2.ZERO, cam.view_size).grow(max_px)
	for code: String in known:
		var piece := src.units.built_piece(code)
		if piece == null or not piece.in_battle() or piece.battle.groups.is_empty() or not piece.build.node.is_visible_in_tree():
			continue
		var over: Variant = __over(piece)
		if over == null:
			continue
		var at: Vector2 = over - Vector2(width / 2.0, above_px)
		if not frame.has_point(at):
			continue
		var reading: KnownStrength.Reading = known[code]
		var bar := Bar.new()
		bar.code = code
		bar.at = at
		bar.full_px = width
		bar.men = minf(reading.men / full, 1.0)
		bar.brought = minf(reading.brought / full, 1.0)
		bar.hue = MapPalette.color_of(ctx.repo, String(Units.row(ctx.repo, code, src.game.state()).get("kingdom_code", "")))
		bar.steps = int(ctx.repo.bal("battle_foe_strength_steps")) if reading.estimate else 0
		bar.stale = reading.stale
		bar.shaken = reading.shaken
		out.append(bar)
	out.sort_custom(func(a: Bar, b: Bar) -> bool: return a.at.y < b.at.y)
	return out


## The middle of `piece`'s block as it is drawn, over the highest of its men's heads, design px: the
## bar stands clear of the men behind the first, and a lance held up does not lift it. Null with a
## man of it behind the camera.
func __over(piece: Map3DPiece) -> Variant:
	var heads := Rect2()
	for group in piece.battle.groups:
		var build := group.figure.build
		var head := build.node.global_position + Vector3.UP * build.head_m * build.node.global_basis.get_scale().y
		if cam.camera.is_position_behind(head):
			return null
		var at := cam.camera.unproject_position(head) / cam.viewport_px_scale()
		heads = Rect2(at, Vector2.ZERO) if heads == Rect2() else heads.expand(at)
	return Vector2(heads.get_center().x, heads.position.y)


func _draw() -> void:
	for bar in bars():
		__draw_bar(bar)


func __draw_bar(bar: Bar) -> void:
	var seen := stale_alpha if bar.stale else 1.0
	var half := height_px / 2.0
	var top := bar.at - Vector2(0.0, half)
	var brought_px := bar.full_px * bar.brought
	var men_px := bar.full_px * bar.men
	draw_line(bar.at + Vector2(brought_px, 0.0), bar.at + Vector2(bar.full_px, 0.0), __seen(line_color, seen), ink_px, true)
	var body := Rect2(top, Vector2(brought_px, height_px))
	draw_rect(body.grow(ink_px), __seen(ink, seen))
	draw_rect(body, __seen(lost, seen))
	draw_rect(Rect2(top, Vector2(men_px, height_px)), __seen(bar.hue, seen))
	for i in range(1, bar.steps):
		var x := bar.full_px * i / bar.steps
		if x < brought_px - 0.5:
			draw_line(top + Vector2(x, 0.0), top + Vector2(x, height_px), __seen(ink, seen), ink_px)
	draw_line(top + Vector2(brought_px, -mark_out_px), top + Vector2(brought_px, height_px + mark_out_px), __seen(mark, seen), mark_px)
	if bar.shaken:
		var round_it := body.grow(ink_px + warn_px)
		draw_rect(round_it, __seen(warn, seen), false, warn_px)
		for end: float in [-1.0, 1.0]:
			var x := round_it.position.x if end < 0.0 else round_it.end.x
			draw_colored_polygon(PackedVector2Array([Vector2(x, bar.at.y - warn_point_px), Vector2(x + end * warn_point_px, bar.at.y),
				Vector2(x, bar.at.y + warn_point_px)]), __seen(warn, seen))


static func __seen(color: Color, alpha: float) -> Color:
	return Color(color, color.a * alpha)
