class_name OpeningDust
extends Control
## Motes of dust drifting in a shaft of light, for a layered shot of the opening
## (OpeningLayerShot): its own rectangle is the shaft, and its scene
## (scenes/screens/opening/layer_dust.tscn) adds it over what lies behind. Each mote's home,
## way, size and glint come from its number alone, so the same moment always draws the same
## dust.

## How much of the shaft's width a mote takes to fade in from its edge.
const EDGE_SHARE := 0.15

var motes := 0
var colour := Color.WHITE   ## the motes' colour, and the brightest they glint
var radius := 1.0           ## a mote's radius, pixels on the screen
var drift := 0.0            ## how far a mote drifts in a second, pixels on the screen
var __t := 0.0


## Shows the dust as it is `t` seconds into its shot.
func show_at(t: float) -> void:
	__t = t
	queue_redraw()


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	for i: int in motes:
		var at := place_of(i, __t)
		var glint := 0.3 + 0.7 * (0.5 + 0.5 * sin(TAU * (__share(i, 5) + __t * (0.15 + 0.35 * __share(i, 6)))))
		draw_circle(at, radius * (0.5 + __share(i, 7)), Color(colour, colour.a * glint * __edge(at)))


## Where mote `i` is `t` seconds in: it drifts its own way from its home and comes in again
## at the far side of the shaft.
func place_of(i: int, t: float) -> Vector2:
	var home := Vector2(__share(i, 1), __share(i, 2)) * size
	var way := Vector2.from_angle(TAU * __share(i, 3)) * drift * (0.4 + __share(i, 4))
	var at := home + way * t
	return Vector2(fposmod(at.x, size.x), fposmod(at.y, size.y))


## How bright a mote at `at` is for where it stands in the shaft: none at its edge, full
## EDGE_SHARE of the way in.
func __edge(at: Vector2) -> float:
	var near := minf(minf(at.x, size.x - at.x) / size.x, minf(at.y, size.y - at.y) / size.y)
	return clampf(near / EDGE_SHARE, 0.0, 1.0)


## A share from 0 to 1 that mote `i` keeps for its trait `k`.
static func __share(i: int, k: int) -> float:
	return fposmod(sin(float(i) * 127.1 + float(k) * 311.7) * 43758.5453, 1.0)
