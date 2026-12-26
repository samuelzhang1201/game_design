class_name OpeningPush
extends RefCounted
## Where the camera of a shot is at one moment: a key of its move (a row of
## data/screens/opening/opening_push.csv), or a moment between two.

var at_s := 0.0
var focus := Vector2(0.5, 0.5)   ## the point of the picture it looks at, shares of its size
var zoom := 1.0                  ## 1: the picture fills the screen
var shift := Vector2.ZERO        ## how far the nearest layer has slid, shares of the picture's size
var light := Color.WHITE         ## the light on the pictures; white is the still's own


static func of(line: CsvLine) -> OpeningPush:
	var out := OpeningPush.new()
	out.at_s = line.number("at_s")
	out.focus = line.point("focus_x", "focus_y")
	out.zoom = line.number("zoom")
	out.shift = line.point("shift_x", "shift_y")
	out.light = OpeningLayer.colour_of(line, "light")
	return out


## The push `share` of the way from this one to `next`.
func toward(next: OpeningPush, share: float) -> OpeningPush:
	var out := OpeningPush.new()
	out.at_s = lerpf(at_s, next.at_s, share)
	out.focus = focus.lerp(next.focus, share)
	out.zoom = lerpf(zoom, next.zoom, share)
	out.shift = shift.lerp(next.shift, share)
	out.light = light.lerp(next.light, share)
	return out
