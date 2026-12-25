class_name FigureClip
extends RefCounted
## The clip a figure of the 3D map plays in a situation, for one arm or for all: a row of
## data/screens/map3d/map3d_animation.csv (Map3DSituations, Map3DAnimator.pick).

var situation := ""
var arm := ""   ## `all` for every arm with no row of its own
var action := ""   ## "" for a situation with no row
var priority := 0   ## the highest of the situations he is in is played
var blend_s := 0.0   ## the seconds he takes into it


static func of(line: CsvLine) -> FigureClip:
	var out := FigureClip.new()
	out.situation = line.text("situation")
	out.arm = line.text("arm")
	out.action = line.text("action")
	out.priority = line.whole("priority")
	out.blend_s = line.number("blend_s")
	return out
