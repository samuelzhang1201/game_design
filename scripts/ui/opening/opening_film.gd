class_name OpeningFilm
extends RefCounted
## The opening as a list of shots, read from data/screens/opening: `opening_shots.csv` is the
## list in the order it plays, `opening_camera.csv` each shot's camera path. A new shot is a
## row of the list (and the keys of its path); a new KIND of shot is a class that draws it,
## named in OpeningPlayer.

## A shot drawn on the game's own 3D map (OpeningMapShot).
const KIND_MAP := "map"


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

	## The camera `t` seconds into the shot: between two keys it moves evenly, before the
	## first and after the last it stands. Null for a shot with no key.
	func pose_at(t: float) -> Pose:
		if keys.is_empty():
			return null
		for i: int in keys.size() - 1:
			var next := keys[i + 1]
			if t < next.at_s:
				var from := keys[i]
				return from.toward(next, clampf((t - from.at_s) / maxf(next.at_s - from.at_s, 0.001), 0.0, 1.0))
		return keys[-1]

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
		film.shots.append(shot)
	return film


static func __key(row: Dictionary) -> Pose:
	var k := Pose.new()
	k.at_s = float(row["at_s"])
	k.along_m = float(row["along_m"])
	k.across_m = float(row["across_m"])
	k.distance_m = float(row["distance_m"])
	k.yaw_deg = float(row["yaw_deg"])
	k.tilt_deg = float(row["tilt_deg"])
	return k
