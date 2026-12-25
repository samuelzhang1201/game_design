class_name AudienceBackdrop
extends Control
## The scene behind the person in the character record window
## (character_dossier.tscn; after Crusader Kings III, where a courtier stands
## before the room they are met
## in). No location names a room painting yet, so the scene is drawn: the location
## kind's tint (LocationView.KIND_COLORS) washing down into the dark, a warm
## glow on the floor where the figure stands, and a vignette closing the
## corners. A location that names a painting in data/story/locations.csv `backdrop`
## gets the painting instead, cover-cropped, with the same vignette over it.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

## Where the audience is held (data/story/locations.csv); "" draws the fallback tint.
var location_code := "":
	set(value):
		location_code = value
		queue_redraw()

## The glow and the vignette are smooth radial gradients (stacked rings and
## circles show as steps). Built once, stretched over the rect.
static var _vignette: GradientTexture2D
static var _glow: GradientTexture2D

func _enter_tree() -> void:
	session = Session.of(self)


static func _radial(stops: PackedFloat32Array, colors: PackedColorArray, reach: float) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = stops
	g.colors = colors
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5 + reach, 0.5)
	t.width = 256
	t.height = 256
	return t

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _row() -> Location:
	if session == null or session.kernel.data == null or location_code == "":
		return null
	return LocationSystem.location(session.kernel.data, location_code)

## The location's painting, or null while it has none (the usual case today).
func painting() -> Texture2D:
	var place := _row()
	var path := place.backdrop if place != null else ""
	return UiPalette.load_art(path) if path != "" else null

func tint() -> Color:
	var place := _row()
	return LocationView.KIND_COLORS.get(place.kind if place != null else "", LocationView.KIND_FALLBACK)

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var art := painting()
	if art != null:
		_draw_cover(art, r)
	else:
		_draw_wash(r)
	_draw_vignette(r)

## A vertical wash from the kind's tint, lifted a little, down to near-black,
## with a warm ellipse of light on the floor under the figure.
func _draw_wash(r: Rect2) -> void:
	var top := tint().lightened(0.12)
	var bottom := UiPalette.BG_SCREEN
	var colors := PackedColorArray([top, top, bottom, bottom])
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),
		r.end, Vector2(r.position.x, r.end.y)]), colors)
	if _glow == null:
		_glow = _radial(PackedFloat32Array([0.0, 1.0]),
			PackedColorArray([Color(UiPalette.GOLD, 0.2), Color(UiPalette.GOLD, 0.0)]), 0.5)
	var gw := r.size.x * 1.1
	var gh := gw * 0.32
	var center := Vector2(r.get_center().x, r.end.y - r.size.y * 0.1)
	draw_texture_rect(_glow, Rect2(center - Vector2(gw, gh) * 0.5, Vector2(gw, gh)), false)

func _draw_cover(art: Texture2D, r: Rect2) -> void:
	var img := Vector2(art.get_width(), art.get_height())
	var aspect := r.size.x / r.size.y
	var region: Rect2
	if img.x / img.y > aspect:
		var w := img.y * aspect
		region = Rect2((img.x - w) / 2.0, 0.0, w, img.y)
	else:
		var h := img.x / aspect
		region = Rect2(0.0, (img.y - h) / 2.0, img.x, h)
	draw_texture_rect_region(art, r, region)

func _draw_vignette(r: Rect2) -> void:
	if _vignette == null:
		_vignette = _radial(PackedFloat32Array([0.0, 0.5, 1.0]),
			PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0.6)]), 0.72)
	draw_texture_rect(_vignette, r, false)
