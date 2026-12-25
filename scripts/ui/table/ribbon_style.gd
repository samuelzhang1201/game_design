@tool
class_name RibbonStyle
extends StyleBox
## THE WAR TABLE's bookmark: a pennon of woven cloth hanging from under the map
## sheet's lower edge, a gold cord sewn round it, its foot cut to a point, its
## shadow on the table. The cloth is one undyed picture (`cloth`), dyed here in
## the tab's group colour; the cord (`cord`, the same frame) keeps its own gold.
## The LIT pennon, the lens or screen that is open, hangs a little longer and
## brighter; a hovered one warms. Each colour and state is a .tres in
## assets/2D/ui/war_table/styles/ribbons/, edited in the inspector,
## worn by scenes/hud/bottom_bar.tscn's tabs.

## The cloth's dye (the tab's group: vert the lenses, gules realm and war,
## azure people and law, purpure the church, or the books and letters).
@export var color := Color("35583e"):
	set(v):
		color = v
		emit_changed()
## Lit: the open lens or screen, longer and brighter.
@export var lit := false:
	set(v):
		lit = v
		emit_changed()
## Under the pointer: a touch warmer.
@export var hover := false:
	set(v):
		hover = v
		emit_changed()
@export var cloth: Texture2D = null:
	set(v):
		cloth = v
		emit_changed()
@export var cord: Texture2D = null:
	set(v):
		cord = v
		emit_changed()
## The share of the picture, from its foot, that is the pointed foot.
@export var foot_share := 0.3:
	set(v):
		foot_share = v
		emit_changed()
## How deep the pointed foot is drawn, and how much further the lit one hangs, px.
@export var foot := 16.0:
	set(v):
		foot = v
		emit_changed()
@export var drop := 6.0:
	set(v):
		drop = v
		emit_changed()
## Its shadow on the table (the light is upper left).
@export var shadow_offset := Vector2(3.3, 5.5):
	set(v):
		shadow_offset = v
		emit_changed()
@export var shadow_alpha := 0.34:
	set(v):
		shadow_alpha = v
		emit_changed()

func _draw(ci: RID, rect: Rect2) -> void:
	if cloth == null or rect.size.x < 1.0 or rect.size.y <= foot:
		return
	var hung := rect.grow_individual(0.0, 0.0, 0.0, drop if lit else 0.0)
	for step in 2:
		var soft := Rect2(hung.position + shadow_offset * (0.6 + 0.6 * step), hung.size)
		_draw_cut(ci, cloth, soft, Color(0, 0, 0, shadow_alpha * 0.6))
	var gain := 1.3 if lit else (1.15 if hover else 1.0)
	_draw_cut(ci, cloth, hung, Color(color.r * gain, color.g * gain, color.b * gain))
	if cord != null:
		_draw_cut(ci, cord, hung, Color(gain, gain, gain))
	# where it comes out from under the sheet: the sheet's shadow across it
	var fall := 6.0
	RenderingServer.canvas_item_add_polygon(ci, PackedVector2Array([hung.position, Vector2(hung.end.x, hung.position.y),
		Vector2(hung.end.x, hung.position.y + fall), Vector2(hung.position.x, hung.position.y + fall)]),
		PackedColorArray([Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.42), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]))

## `art` on `at`: the foot at its own depth, and above it as much of the cloth
## as the pennon is long, at the scale its width gives, so neither the weave
## nor the point is ever stretched by a longer label or a longer pennon.
func _draw_cut(ci: RID, art: Texture2D, at: Rect2, dye: Color) -> void:
	var tex := art.get_size()
	var shoulder := tex.y * (1.0 - foot_share)
	var body := at.size.y - foot
	var length := minf(body * tex.x / at.size.x, shoulder)
	RenderingServer.canvas_item_add_texture_rect_region(ci, Rect2(at.position, Vector2(at.size.x, body)),
		art.get_rid(), Rect2(0.0, shoulder - length, tex.x, length), dye)
	RenderingServer.canvas_item_add_texture_rect_region(ci,
		Rect2(at.position + Vector2(0.0, body), Vector2(at.size.x, foot)),
		art.get_rid(), Rect2(0.0, shoulder, tex.x, tex.y - shoulder), dye)
