class_name Map3DFireShadows
extends RefCounted
## Which of the night's fires throw shadows: of those that burn on the ground the few nearest the
## camera (graphics_quality.csv `fire_shadows`), none farther from it than `map3d_fire_shadow_m`.
## A shadow comes and goes slowly, and thins with the distance, so none is seen to pop. The Fires
## layer owns it and dresses its lights by it. View-only.

## The player's switch, over the tier's number: off, no fire draws a shadow map.
static var on := true

## How long a shadow takes to come or go, in seconds.
const FADE_S := 0.7
## It is whole within this share of the farthest distance.
const WHOLE := 0.65
## A fire that throws one keeps it until another is this much nearer.
const KEEP := 0.85

var __wanted: Dictionary[String, float] = {}  ## fire -> how strong its shadow is to be, 0 to 1
var __strength: Dictionary[String, float] = {}  ## fire -> how strong it is


## Choose among `fires` (fire -> its place) for a camera `camera_m` from the ground point `target`:
## at most `most`, none farther than `reach_m`.
func choose(fires: Dictionary[String, Vector3], target: Vector2, camera_m: float, most: int, reach_m: float) -> void:
	var far: Dictionary[String, float] = {}
	for fire in fires:
		var m := Vector2(Vector2(fires[fire].x, fires[fire].z).distance_to(target), camera_m).length()
		if m < reach_m:
			far[fire] = m
	var order := far.keys()
	var rank := func(fire: String) -> float: return far[fire] * (KEEP if __wanted.has(fire) else 1.0)
	order.sort_custom(func(a: String, b: String) -> bool: return rank.call(a) < rank.call(b))
	var next: Dictionary[String, float] = {}
	for fire: String in order.slice(0, most if on else 0):
		next[fire] = 1.0 - smoothstep(WHOLE, 1.0, far[fire] / reach_m)
	__wanted = next


func step(delta: float) -> void:
	for fire: String in __wanted:
		if not __strength.has(fire):
			__strength[fire] = 0.0
	for fire: String in __strength.keys():
		__strength[fire] = move_toward(__strength[fire], __wanted.get(fire, 0.0), delta / FADE_S)
		if __strength[fire] <= 0.0 and not __wanted.has(fire):
			__strength.erase(fire)


func of(fire: String) -> float:
	return __strength.get(fire, 0.0)


func any() -> bool:
	return not __strength.is_empty()
