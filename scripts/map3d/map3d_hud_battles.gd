class_name Map3DHudBattles
extends Map3DHudPiece
## One mark for each battle the crown knows (BattlePresentation.map_snapshot, `fields`), far out,
## where units are symbols: two crossed swords in ink over the symbols that stand in it. Near, the
## figures show the fight and there is no mark. A click on one turns the camera to its battle. The
## look is these exports, edited on the Hud's Battles node in world_map_3d.tscn.

## A mark's box, and the clear ground between it and the symbols under it, design px.
@export var size_px := 30.0
@export var gap_px := 5.0
## The ink, and the pale line round it that keeps it readable on dark ground.
@export var ink := Color("1d1712")
@export var halo := Color("f3eedf")
@export var halo_px := 1.8

## A sword lying along x, its point to the right, out of a box one unit wide: the blade, the guard,
## the grip and the pommel.
const BLADE: Array[Vector2] = [Vector2(-0.2, -0.045), Vector2(0.46, -0.035), Vector2(0.6, 0.0), Vector2(0.46, 0.035), Vector2(-0.2, 0.045)]
const GUARD: Array[Vector2] = [Vector2(-0.25, -0.16), Vector2(-0.19, -0.16), Vector2(-0.19, 0.16), Vector2(-0.25, 0.16)]
const GRIP: Array[Vector2] = [Vector2(-0.45, -0.03), Vector2(-0.24, -0.03), Vector2(-0.24, 0.03), Vector2(-0.45, 0.03)]
const POMMEL: Array[Vector2] = [Vector2(-0.55, 0.0), Vector2(-0.495, -0.055), Vector2(-0.44, 0.0), Vector2(-0.495, 0.055)]

var __fields: Array[BattleMapView.Site] = []


## The battles the crown knows (the snapshot's `fields`).
func set_fields(fields: Array[BattleMapView.Site]) -> void:
	if not BattleMapView.same_sites(fields, __fields):
		__fields = fields
		queue_redraw()


## Battle `id`, null for one the crown does not know.
func field(id: int) -> BattleMapView.Site:
	for site in __fields:
		if site.id == id:
			return site
	return null


## The marks on the screen now. One stands over the symbols of the units in its battle, clear of
## them; where two would meet the later one stands above the earlier.
func marks() -> Array[Map3DBattleMark]:
	var out: Array[Map3DBattleMark] = []
	if not bound() or not src.mode.military or not src.mode.symbols or __fields.is_empty():
		return out
	var symbols: Array = hud().armies().markers()
	var frame := Rect2(Vector2.ZERO, cam.view_size)
	for site in __fields:
		var place: Variant = on_ground(ctx.to_world(site.at_pack))
		if place == null:
			continue
		var top: float = (place as Vector2).y
		for symbol: Map3DSymbolMarker in symbols:
			if symbol.codes.any(func(code: String) -> bool: return code in site.units):
				top = minf(top, symbol.rect.position.y)
		var mark := Map3DBattleMark.new()
		mark.id = site.id
		mark.at = Vector2((place as Vector2).x, top - gap_px - size_px / 2.0)
		mark.rect = __box(mark.at)
		for other in out:
			if other.rect.intersects(mark.rect):
				mark.at.y = other.rect.position.y - size_px / 2.0
				mark.rect = __box(mark.at)
		if frame.intersects(mark.rect):
			out.append(mark)
	return out


func __box(at: Vector2) -> Rect2:
	return Rect2(at - Vector2.ONE * size_px / 2.0, Vector2.ONE * size_px)


## The battle whose mark is at `pos`, -1 for none.
func battle_at(pos: Vector2) -> int:
	for mark in marks():
		if mark.rect.has_point(pos):
			return mark.id
	return -1


func _draw() -> void:
	for mark in marks():
		for pass_ink: bool in [false, true]:
			for turn: float in [-PI / 4.0, -PI * 3.0 / 4.0]:
				var lay := Transform2D(turn, mark.at).scaled_local(Vector2.ONE * size_px)
				for part: Array[Vector2] in [BLADE, GUARD, GRIP, POMMEL]:
					var shape := lay * PackedVector2Array(part)
					if pass_ink:
						draw_colored_polygon(shape, ink)
					else:
						draw_polyline(shape + PackedVector2Array([shape[0]]), halo, halo_px * 2.0, true)
