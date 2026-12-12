class_name CardPainting
extends RefCounted
## A card's painted estate: the band over the card, cut to its scene, its
## edges fading into the card. MapDetailPanel makes one over its Painting box.

## The panel: its session, its size bounding the band, its ground the fade blends into.
var host: MapDetailPanel
var box: Control
var image: TextureRect
## The painting as loaded, before the band is cut from it.
var source: Texture2D


func _init(panel: MapDetailPanel, painting_box: Control, painting_image: TextureRect) -> void:
	host = panel
	box = painting_box
	image = painting_image


## No painting: the box hidden.
func clear() -> void:
	box.visible = false
	image.texture = null
	source = null


## The painted estate over the card, when the card names one and it is on
## disk; the box is hidden otherwise.
func show(path: String) -> void:
	var tex: Texture2D = UiPalette.load_art(path) if path != "" else null
	source = tex
	image.texture = tex
	box.visible = tex != null
	fit()


## Four soft edges in the card's own colour, `ui_manor_painting_fade_px` deep.
func draw_fade(on: Control) -> void:
	var d := host.session.kernel.data.bal("ui_manor_painting_fade_px")
	var r := Rect2(Vector2.ZERO, on.size)
	if d <= 0.0:
		# Framed like the audience window's portrait: a gilt hairline.
		on.draw_rect(r.grow(-0.5), UiPalette.BORDER_GOLD, false, 1.0)
		return
	var solid := UiPalette.card_ground(host)
	var clear := Color(solid, 0.0)
	var quads := [
		[r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + d), Vector2(r.position.x, r.position.y + d), true],
		[Vector2(r.position.x, r.end.y - d), Vector2(r.end.x, r.end.y - d), r.end, Vector2(r.position.x, r.end.y), false],
	]
	for q: Array in quads:
		var top_solid: bool = q[4]
		on.draw_polygon(PackedVector2Array([q[0], q[1], q[2], q[3]]), PackedColorArray(
			[solid, solid, clear, clear] if top_solid else [clear, clear, solid, solid]))
	on.draw_polygon(PackedVector2Array([r.position, Vector2(r.position.x + d, r.position.y),
		Vector2(r.position.x + d, r.end.y), Vector2(r.position.x, r.end.y)]),
		PackedColorArray([solid, clear, clear, solid]))
	on.draw_polygon(PackedVector2Array([Vector2(r.end.x - d, r.position.y), Vector2(r.end.x, r.position.y),
		r.end, Vector2(r.end.x - d, r.end.y)]), PackedColorArray([clear, solid, solid, clear]))


## The painting cut to its scene (second critique: a third
## of the card, a third of it bare paper, pushed the facts below the fold):
## a band `ui_manor_painting_aspect` wide to 1 high, centred
## `ui_manor_painting_focus_y` down the picture where the estates stand, and
## never more than `ui_manor_painting_max_share` of the card. Was a third of
## the card's height.
func fit() -> void:
	if box == null:
		return
	var aspect := maxf(host.session.kernel.data.bal("ui_manor_painting_aspect"), 0.5)
	var w := box.size.x if box.size.x > 0.0 else host.size.x
	var h := minf(w / aspect, host.size.y * host.session.kernel.data.bal("ui_manor_painting_max_share"))
	box.custom_minimum_size = Vector2(0.0, maxf(h, 72.0))
	if source == null:
		return
	var tw := float(source.get_width())
	var th := float(source.get_height())
	var band := minf(th, tw / aspect)
	var y0 := clampf(th * host.session.kernel.data.bal("ui_manor_painting_focus_y") - band * 0.5, 0.0, th - band)
	var atlas := image.texture as AtlasTexture
	if atlas == null or atlas.atlas != source:
		atlas = AtlasTexture.new()
		atlas.atlas = source
		image.texture = atlas
	atlas.region = Rect2(0.0, y0, tw, band)
