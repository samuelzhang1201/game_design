class_name OpeningLayerShot
extends RefCounted
## Draws one shot of the opening from a still cut into layers: each picture is drawn over the
## whole stage and takes its own share (`depth`) of the camera's move, so the near layers grow
## and slide faster than the far ones and the still gains depth. Between them lie the lights
## that flicker, the dust and the mist. The look of those is their scenes'
## (scenes/screens/opening).
##
## A shot's pictures are large, so they are held only while it plays: `fetch` starts to read
## them on a thread, `begin` takes them, `end` lets them go. What was fetched and never begun
## is let go by `drop`.

const PICTURE_SCENE := preload("res://scenes/screens/opening/layer_picture.tscn")
const GLOW_SCENE := preload("res://scenes/screens/opening/layer_glow.tscn")
const DUST_SCENE := preload("res://scenes/screens/opening/layer_dust.tscn")
const MIST_SCENE := preload("res://scenes/screens/opening/layer_mist.tscn")

var __stage: Control
var __shot: OpeningShot
var __fetched := ""               ## the art table being read ahead; "" while none is
var __dust_radius := 0.0           ## thousandths of the picture's width
var __dust_drift := 0.0            ## the same, a second
var __nodes: Array[Control] = []   ## one for each layer of the shot, in its order
var __picture := Vector2.ZERO      ## the size of the pictures


func _init(stage: Control, data: DataRepository) -> void:
	__stage = stage
	__dust_radius = data.bal("opening_dust_radius_px")
	__dust_drift = data.bal("opening_dust_drift_px_s")


## Starts to read the pictures of `shot`, so that `begin` need not wait for them.
func fetch(shot: OpeningShot) -> void:
	drop()
	var path := GameArt.opening_layers(shot.code)
	if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
		__fetched = path


## Lets go what was fetched and not begun: a threaded read is held until somebody takes it.
func drop() -> void:
	if __fetched != "":
		ResourceLoader.load_threaded_get(__fetched)
	__fetched = ""


## Where a picture `picture` large is drawn on a screen `screen` large by a layer that takes
## `depth` of `push`: filling the screen at rest, grown about the push's focus, slid by its
## shift.
static func rect_of(screen: Vector2, picture: Vector2, push: OpeningPush, depth: float) -> Rect2:
	var fill := maxf(screen.x / picture.x, screen.y / picture.y)
	var rest := Rect2((screen - picture * fill) / 2.0, picture * fill)
	var grown := 1.0 + (push.zoom - 1.0) * depth
	var focus := rest.position + rest.size * push.focus
	var slid := rest.size * push.shift * depth
	return Rect2(focus + (rest.position - focus) * grown + slid, rest.size * grown)


## How bright a light is `t` seconds in, from 0 at the bottom of a flicker to 1; `nth` sets
## lights apart, so that two candles do not flicker as one.
static func flicker(t: float, nth: int) -> float:
	var at := t + 3.7 * float(nth)
	return clampf(0.62 + 0.2 * sin(at * 11.3) + 0.12 * sin(at * 23.9 + 1.3) + 0.08 * sin(at * 5.1 + 0.4), 0.0, 1.0)


## Lays the layers of `shot` on the stage, at the shot's first moment. False, with nothing
## laid, when it has no pictures.
func begin(shot: OpeningShot) -> bool:
	var art := __art_of(shot)
	if art == null:
		return false
	__shot = shot
	for layer in shot.layers:
		var node := __node_of(layer, art)
		__stage.add_child(node)
		__nodes.append(node)
	frame(0.0)
	return true


## The picture `t` seconds into the shot.
func frame(t: float) -> void:
	var push := __shot.push_at(t)
	for i in __nodes.size():
		var layer := __shot.layers[i]
		var node := __nodes[i]
		var whole := rect_of(__stage.size, __picture, push, layer.depth)
		if layer.kind == OpeningLayer.PICTURE:
			node.position = whole.position
			node.size = whole.size
			node.modulate = push.light
			continue
		node.size = whole.size * layer.size
		node.position = whole.position + whole.size * layer.at - node.size / 2.0
		match layer.kind:
			OpeningLayer.GLOW:
				node.modulate = Color(layer.colour, layer.colour.a * (1.0 - layer.amount * (1.0 - flicker(t, i))))
			OpeningLayer.DUST:
				var dust := node as OpeningDust
				dust.radius = __dust_radius * whole.size.x / 1000.0
				dust.drift = __dust_drift * whole.size.x / 1000.0
				dust.modulate = push.light
				dust.show_at(t)
			OpeningLayer.MIST:
				node.modulate = layer.colour * push.light
				(node.material as ShaderMaterial).set_shader_parameter("drifted", layer.amount * t)


func end() -> void:
	for node in __nodes:
		node.queue_free()
	__nodes.clear()
	__shot = null


## The pictures of `shot`, from its art table; null when it has none.
func __art_of(shot: OpeningShot) -> ArtTable:
	if __fetched != GameArt.opening_layers(shot.code):
		fetch(shot)
	if __fetched == "":
		return null
	var art := ResourceLoader.load_threaded_get(__fetched) as ArtTable
	__fetched = ""
	return art


func __node_of(layer: OpeningLayer, art: ArtTable) -> Control:
	match layer.kind:
		OpeningLayer.GLOW:
			return GLOW_SCENE.instantiate() as Control
		OpeningLayer.MIST:
			return MIST_SCENE.instantiate() as Control
		OpeningLayer.DUST:
			var dust := DUST_SCENE.instantiate() as OpeningDust
			dust.motes = int(layer.amount)
			dust.colour = layer.colour
			return dust
	var picture := PICTURE_SCENE.instantiate() as TextureRect
	picture.texture = art.of(layer.art) as Texture2D
	__picture = picture.texture.get_size()
	return picture
