class_name CompassLayer
extends Node2D
## The map's compass as game art: aged oak with a ship's
## wheel and brass gears (library I-73, assets/2D/ui/compass/compass.png), drawn in the
## top-left box Map3DHud.compass_rect() gives, and TURNING clockwise
## while time runs — map_compass_turn_deg_per_s at 1x, faster at 2x and 4x —
## holding still when the clock is paused. A child of the view over its own
## drawing, so a turning compass redraws itself and never the map. When the
## art is not installed the layer draws nothing and the HUD's needle draws a
## plain ring (Map3DHudNeedle). Purely a look: the angle is never game state.

## The data it reads its turn rate and alpha from, and the clock speed it turns
## at (0 holds it still): handed by its owner (Map3DHud.bind), so the compass
## draws in a preview or a test with no session above it and turns with the
## clock it is given, not with whichever session is in the tree.
var data: DataRepository
var speed_fn: Callable = func() -> int: return 0

const ART_PATH := "res://assets/2D/ui/compass/compass.png"

## Asked every frame for the box to draw in (screen px of the view).
var box: Callable = func() -> Rect2: return Rect2()
var texture: Texture2D = null
var angle := 0.0

func setup() -> void:
	texture = UiPalette.load_art(ART_PATH)

## Whether the art is in: the HUD's needle leaves its plain ring out when it is.
func has_art() -> bool:
	return texture != null

func _process(delta: float) -> void:
	if texture == null or data == null:
		return
	var speed := int(speed_fn.call())
	if speed > 0:
		angle = fposmod(angle + deg_to_rad(data.bal("map_compass_turn_deg_per_s"))
			* float(speed) * delta, TAU)
		queue_redraw()

func _draw() -> void:
	if texture == null:
		return
	var r := box.call() as Rect2
	if r.size.x <= 0.0:
		return
	var alpha := data.bal(MapPalette.table_key(data, data.balance, "map_compass_alpha")) \
		if data != null else 1.0
	draw_set_transform(r.get_center(), angle, Vector2.ONE)
	draw_texture_rect(texture, Rect2(-r.size * 0.5, r.size), false, Color(1.0, 1.0, 1.0, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
