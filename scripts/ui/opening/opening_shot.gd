class_name OpeningShot
extends RefCounted
## One shot of the opening: a row of data/screens/opening/opening_shots.csv, with the layers
## it is made of and the keys of its camera (OpeningFilm hands them over as it reads them).

var code := ""
var seconds := 0.0     ## the whole shot, its fades included
var fade_in_s := 0.0
var fade_out_s := 0.0
var layers: Array[OpeningLayer] = []   ## the farthest first
var pushes: Array[OpeningPush] = []    ## in the order of their time


static func of(line: CsvLine) -> OpeningShot:
	var out := OpeningShot.new()
	out.code = line.text("shot")
	out.seconds = line.number("seconds")
	out.fade_in_s = line.number("fade_in_s")
	out.fade_out_s = line.number("fade_out_s")
	return out


## The camera `t` seconds into the shot: between two keys it moves evenly, before the first
## and after the last it stands. With no key the picture fills the screen, at rest.
func push_at(t: float) -> OpeningPush:
	if pushes.is_empty():
		return OpeningPush.new()
	if t <= pushes[0].at_s:
		return pushes[0]
	for i in pushes.size() - 1:
		var next := pushes[i + 1]
		if t < next.at_s:
			return pushes[i].toward(next, inverse_lerp(pushes[i].at_s, next.at_s, t))
	return pushes[-1]


## How black the screen is `t` seconds into the shot, 0 clear to 1 black: out of black over
## its fade in, into black over its fade out.
func black_at(t: float) -> float:
	var black := 0.0
	if fade_in_s > 0.0:
		black = maxf(black, 1.0 - t / fade_in_s)
	if fade_out_s > 0.0:
		black = maxf(black, (t - (seconds - fade_out_s)) / fade_out_s)
	return clampf(black, 0.0, 1.0)
