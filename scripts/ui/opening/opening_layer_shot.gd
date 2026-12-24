class_name OpeningLayerShot
extends OpeningShotKind
## One shot of the opening from a still cut into layers (OpeningFilm.KIND_LAYERS): each
## picture layer is drawn over the whole stage and grows about the push's focus by its own
## share of the push (`depth`), so the near layers come on faster than the far ones and the
## still gains depth. Between them lie the lights that flicker and the dust
## (opening_layers.csv). The layers' pictures are GameArt.OPENING_ART; the look of a light
## and of the dust is their scenes' (scenes/screens/opening).

const PICTURE := preload("res://scenes/screens/opening/layer_picture.tscn")
const GLOW := preload("res://scenes/screens/opening/layer_glow.tscn")
const DUST := preload("res://scenes/screens/opening/layer_dust.tscn")

var __stage: Control
var __data: DataRepository
var __nodes: Array[Control] = []   ## one for each layer of the shot, in its order
var __picture := Vector2.ZERO      ## the size the still was cut at


## Whether every picture `shot` is made of is there.
static func complete(shot: OpeningFilm.Shot) -> bool:
	var pictures := shot.layers.filter(func(layer: OpeningFilm.Layer) -> bool: return layer.kind == OpeningFilm.LAYER_PICTURE)
	return not pictures.is_empty() and pictures.all(func(layer: OpeningFilm.Layer) -> bool: return art_of(layer) != null)


## The picture of a picture layer, or null.
static func art_of(layer: OpeningFilm.Layer) -> Texture2D:
	return GameArt.table(GameArt.OPENING_ART).of(layer.art) as Texture2D


## Where a picture `picture` large is drawn on a screen `screen` large by a layer that
## takes `depth` of `push`: filling the screen at rest, grown about the push's focus.
static func rect_of(screen: Vector2, picture: Vector2, push: OpeningFilm.Push, depth: float) -> Rect2:
	var fill := maxf(screen.x / picture.x, screen.y / picture.y)
	var rest := Rect2((screen - picture * fill) / 2.0, picture * fill)
	var grown := 1.0 + (push.zoom - 1.0) * depth
	var focus := rest.position + rest.size * push.focus
	return Rect2(focus + (rest.position - focus) * grown, rest.size * grown)


## How bright a light is `t` seconds in, from 0 at the bottom of a flicker to 1; `nth`
## sets lights apart, so that two candles do not flicker as one.
static func flicker(t: float, nth: int) -> float:
	var at := t + 3.7 * float(nth)
	return clampf(0.62 + 0.2 * sin(at * 11.3) + 0.12 * sin(at * 23.9 + 1.3) + 0.08 * sin(at * 5.1 + 0.4), 0.0, 1.0)


## Lays the layers of `shot` on `stage`, at the shot's first moment. False, with nothing
## laid, when a picture of it is missing.
func begin(stage: Control, data: DataRepository, shot: OpeningFilm.Shot) -> bool:
	if not complete(shot):
		return false
	__stage = stage
	__data = data
	for layer: OpeningFilm.Layer in shot.layers:
		var node := __node_of(layer)
		stage.add_child(node)
		__nodes.append(node)
	frame(shot, 0.0)
	return true


func frame(shot: OpeningFilm.Shot, t: float) -> void:
	if __stage == null:
		return
	var push := shot.push_at(t)
	for i: int in __nodes.size():
		var layer := shot.layers[i]
		var whole := rect_of(__stage.size, __picture, push, layer.depth)
		var node := __nodes[i]
		if layer.kind == OpeningFilm.LAYER_PICTURE:
			node.position = whole.position
			node.size = whole.size
			continue
		node.size = whole.size * layer.size
		node.position = whole.position + whole.size * layer.at - node.size / 2.0
		if node is OpeningDust:
			__drift(node as OpeningDust, layer, whole.size.x / __picture.x, t)
		else:
			node.modulate = Color(layer.colour, layer.colour.a * (1.0 - layer.amount * (1.0 - flicker(t, i))))


func end() -> void:
	for node: Control in __nodes:
		node.queue_free()
	__nodes.clear()
	__stage = null


func __node_of(layer: OpeningFilm.Layer) -> Control:
	match layer.kind:
		OpeningFilm.LAYER_PICTURE:
			var picture := PICTURE.instantiate() as TextureRect
			picture.texture = art_of(layer)
			__picture = picture.texture.get_size()
			return picture
		OpeningFilm.LAYER_DUST:
			return DUST.instantiate() as Control
	return GLOW.instantiate() as Control


## The dust of `layer` at `t`, its motes sized for a picture drawn `scale` times its size.
func __drift(dust: OpeningDust, layer: OpeningFilm.Layer, scale: float, t: float) -> void:
	dust.motes = int(layer.amount)
	dust.colour = layer.colour
	dust.radius = __data.bal("opening_dust_radius_px") * scale
	dust.drift = __data.bal("opening_dust_drift_px_s") * scale
	dust.show_at(t)
