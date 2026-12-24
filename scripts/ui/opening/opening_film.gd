class_name OpeningFilm
extends RefCounted
## The opening as a list of shots, read from data/screens/opening: `opening_shots.csv` is the
## list in the order it plays; a shot on the map has its camera path in `opening_camera.csv`,
## a layered shot its layers in `opening_layers.csv` and its push in `opening_push.csv`. A
## new shot is rows of those tables; a new KIND of shot is a class that draws it
## (OpeningShotKind), named in OpeningPlayer.

## A shot drawn on the game's own 3D map (OpeningMapShot).
const KIND_MAP := "map"
## A shot drawn from a still cut into layers (OpeningLayerShot).
const KIND_LAYERS := "layers"

## The kinds of layer of a layered shot: a picture of the cut still, a light that flickers,
## motes of dust in a shaft of light.
const LAYER_PICTURE := "picture"
const LAYER_GLOW := "glow"
const LAYER_DUST := "dust"


## Where the camera of a shot is at one moment: a key of its path, or a moment between two.
class Pose:
	extends RefCounted
	var at_s := 0.0
	var along_m := 0.0     ## from the near line's middle toward the far line, world metres
	var across_m := 0.0    ## to the right of that way
	var distance_m := 0.0
	var yaw_deg := 0.0     ## from facing the far line
	var tilt_deg := 0.0    ## negative looks down

	## The pose `share` of the way from this one to `next`.
	func toward(next: Pose, share: float) -> Pose:
		var k := Pose.new()
		k.at_s = lerpf(at_s, next.at_s, share)
		k.along_m = lerpf(along_m, next.along_m, share)
		k.across_m = lerpf(across_m, next.across_m, share)
		k.distance_m = lerpf(distance_m, next.distance_m, share)
		k.yaw_deg = lerpf(yaw_deg, next.yaw_deg, share)
		k.tilt_deg = lerpf(tilt_deg, next.tilt_deg, share)
		return k


## One layer of a layered shot.
class Layer:
	extends RefCounted
	var code := ""
	var kind := ""
	var art := ""              ## LAYER_PICTURE: its key in GameArt.OPENING_ART
	var depth := 0.0           ## how much of the push it takes: 1 the nearest
	var at := Vector2.ZERO     ## a light's or the dust's middle, shares of the picture
	var size := Vector2.ZERO   ## and its size
	var amount := 0.0          ## a light: how far it dims; the dust: how many motes
	var colour := Color.WHITE  ## a light's or the dust's colour and strength


## Where the camera of a layered shot is at one moment: a key of its push, or a moment
## between two.
class Push:
	extends RefCounted
	var at_s := 0.0
	var focus := Vector2(0.5, 0.5)   ## the point of the picture it looks at, shares of its size
	var zoom := 1.0                  ## 1: the picture fills the screen

	## The push `share` of the way from this one to `next`.
	func toward(next: Push, share: float) -> Push:
		var k := Push.new()
		k.at_s = lerpf(at_s, next.at_s, share)
		k.focus = focus.lerp(next.focus, share)
		k.zoom = lerpf(zoom, next.zoom, share)
		return k


## One shot of the opening.
class Shot:
	extends RefCounted
	var code := ""
	var kind := ""
	var field := ""        ## KIND_MAP: the staged_fields rows that stand on it
	var hour := 0.0        ## KIND_MAP: the sky's hour
	var weather := ""      ## KIND_MAP: the weather drawn over the map, a kind of weather.csv
	var seconds := 0.0     ## the whole shot, its fades included
	var fade_in_s := 0.0
	var fade_out_s := 0.0
	var keys: Array[Pose] = []
	var layers: Array[Layer] = []  ## KIND_LAYERS: its layers, the farthest first
	var pushes: Array[Push] = []   ## KIND_LAYERS: the keys of its push

	## The camera `t` seconds into the shot: between two keys it moves evenly, before the
	## first and after the last it stands. Null for a shot with no key.
	func pose_at(t: float) -> Pose:
		if keys.is_empty():
			return null
		for i: int in keys.size() - 1:
			var next := keys[i + 1]
			if t < next.at_s:
				return keys[i].toward(next, OpeningFilm.share_between(keys[i].at_s, next.at_s, t))
		return keys[-1]

	## The push `t` seconds into the shot, as `pose_at` gives the camera; a shot with no
	## key stands at rest, the picture filling the screen.
	func push_at(t: float) -> Push:
		if pushes.is_empty():
			return Push.new()
		for i: int in pushes.size() - 1:
			var next := pushes[i + 1]
			if t < next.at_s:
				return pushes[i].toward(next, OpeningFilm.share_between(pushes[i].at_s, next.at_s, t))
		return pushes[-1]

	## How black the screen is `t` seconds into the shot, 0 clear to 1 black: out of black
	## over its fade in, into black over its fade out.
	func black_at(t: float) -> float:
		var black := 0.0
		if fade_in_s > 0.0:
			black = maxf(black, 1.0 - t / fade_in_s)
		if fade_out_s > 0.0:
			black = maxf(black, (t - (seconds - fade_out_s)) / fade_out_s)
		return clampf(black, 0.0, 1.0)


var shots: Array[Shot] = []


## The opening `data` holds; no shots when its tables are absent.
static func of(data: DataRepository) -> OpeningFilm:
	var film := OpeningFilm.new()
	for row: Dictionary in data.opening_shots:
		var shot := Shot.new()
		shot.code = String(row["shot"])
		shot.kind = String(row["kind"])
		shot.field = String(row["field"])
		shot.hour = float(row["hour"])
		shot.weather = String(row["weather"])
		shot.seconds = float(row["seconds"])
		shot.fade_in_s = float(row["fade_in_s"])
		shot.fade_out_s = float(row["fade_out_s"])
		for key_row: Dictionary in data.opening_camera:
			if String(key_row["shot"]) == shot.code:
				shot.keys.append(__key(key_row))
		shot.keys.sort_custom(func(a: Pose, b: Pose) -> bool: return a.at_s < b.at_s)
		for layer_row: Dictionary in data.opening_layers:
			if String(layer_row["shot"]) == shot.code:
				shot.layers.append(__layer(layer_row))
		for push_row: Dictionary in data.opening_push:
			if String(push_row["shot"]) == shot.code:
				shot.pushes.append(__push(push_row))
		shot.pushes.sort_custom(func(a: Push, b: Push) -> bool: return a.at_s < b.at_s)
		film.shots.append(shot)
	return film


## How far `t` is from `from_s` to `to_s`, 0 to 1.
static func share_between(from_s: float, to_s: float, t: float) -> float:
	return clampf((t - from_s) / maxf(to_s - from_s, 0.001), 0.0, 1.0)


static func __key(row: Dictionary) -> Pose:
	var k := Pose.new()
	k.at_s = float(row["at_s"])
	k.along_m = float(row["along_m"])
	k.across_m = float(row["across_m"])
	k.distance_m = float(row["distance_m"])
	k.yaw_deg = float(row["yaw_deg"])
	k.tilt_deg = float(row["tilt_deg"])
	return k


static func __layer(row: Dictionary) -> Layer:
	var layer := Layer.new()
	layer.code = String(row["layer"])
	layer.kind = String(row["kind"])
	layer.art = String(row["art"])
	layer.depth = float(row["depth"])
	layer.at = Vector2(float(row["x"]), float(row["y"]))
	layer.size = Vector2(float(row["w"]), float(row["h"]))
	layer.amount = float(row["amount"])
	if String(row["colour"]) != "":
		layer.colour = Color.html(String(row["colour"]))
	return layer


static func __push(row: Dictionary) -> Push:
	var k := Push.new()
	k.at_s = float(row["at_s"])
	k.focus = Vector2(float(row["focus_x"]), float(row["focus_y"]))
	k.zoom = float(row["zoom"])
	return k
