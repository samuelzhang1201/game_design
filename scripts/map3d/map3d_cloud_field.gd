class_name Map3DCloudField
extends RefCounted
## Where the 3D map's clouds are:
## a pure field the view steps every frame and draws. While the clock runs
## the sky fills at once over the view, clouds drift downwind at the clock's
## speed, drop out once well past the view and come in again upwind; when it
## stops they fade and are cleared. Look only: its own seeded generator,
## never the kernel's stream. Positions are world XZ metres.

class Cloud:
	var pos := Vector2.ZERO
	var size := 0.0  ## metres
	var rot := 0.0  ## radians
	var life := 1.0  ## 0..1, how far it has faded in


## How a sky is filled and blown along.
class Drift:
	var most := 0  ## clouds at once
	var size_min := 0.0
	var size_max := 0.0
	var speed_m_s := 0.0
	var wind_deg := 0.0
	var fade_s := 0.0
	var interval_s := 0.0  ## between two that come in
	var min_gap_m := 0.0  ## how far apart they are to stand; 0: wherever they fall
	## Mitchell's best candidate: every one of `candidates` is tried and the furthest from the others
	## wins, so the sky is even, and the weather's overcast only nudges it by `weight_pull` instead
	## of gathering it.
	var spread := false
	var candidates := 6
	var weight_pull := 1.0
	## The view is the whole map, and a cloud blown off its downwind side comes back in on the upwind
	## side, so the sky stays spread over the map instead of thinning out.
	var wrap := false
	## World XZ -> 0..1, the weather's overcast: the sky favours bad weather. Unset: none.
	var weight_fn := Callable()


var clouds: Array[Cloud] = []
var fade := 0.0
var _rng := RandomNumberGenerator.new()
var _spawn_in := 0.0


func _init(seed_value: int) -> void:
	_rng.seed = seed_value


func step(delta: float, running: bool, clock_speed: int, view: Rect2, sky: Drift) -> void:
	var fade_s := maxf(sky.fade_s, 0.01)
	if not running:
		fade = maxf(fade - delta / fade_s, 0.0)
		if fade <= 0.0:
			clouds.clear()
			_spawn_in = 0.0
		return
	var first := clouds.is_empty() and fade <= 0.0
	fade = minf(fade + delta / fade_s, 1.0)
	var wind := Vector2.from_angle(deg_to_rad(sky.wind_deg))
	var move := wind * sky.speed_m_s * float(maxi(clock_speed, 1)) * delta
	var keep: Array[Cloud] = []
	var margin := sky.size_max * 2.0
	var span := absf(view.size.x * wind.x) + absf(view.size.y * wind.y) + margin * 2.0
	for c in clouds:
		c.pos += move
		c.life = minf(c.life + delta / fade_s, 1.0)
		if sky.wrap and not view.grow(margin).has_point(c.pos):
			c.pos -= wind * span
			c.life = 0.0
		if view.grow(margin).has_point(c.pos):
			keep.append(c)
	clouds = keep
	if first:
		while clouds.size() < sky.most:
			clouds.append(_cloud(view, sky, Vector2.ZERO, _positions()))
		return
	_spawn_in -= delta
	if _spawn_in <= 0.0 and clouds.size() < sky.most:
		clouds.append(_cloud(view, sky, wind, _positions()))
		_spawn_in = sky.interval_s * _rng.randf_range(0.5, 1.5)


func _positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in clouds:
		out.append(c.pos)
	return out


## A cloud over the view, or — with a wind — just off its upwind side. With
## `min_gap_m` and room in the sky (a gap-blind sky reads as one fused
## landmass of shadow at 24 km), it
## is a BEST EFFORT at a few candidates apart from every `existing` cloud,
## keeping the furthest found even when none clears the gap outright. With
## neither `min_gap_m` (or an empty sky) nor a `weight_fn` it draws exactly ONE
## candidate, in the rng order pos.x, pos.y, size, then rot.
func _cloud(view: Rect2, sky: Drift, wind: Vector2, existing: PackedVector2Array) -> Cloud:
	var min_gap := sky.min_gap_m
	# With a `weight_fn`, of the candidates the one under the most overcast wins, a well-spaced one
	# breaking ties.
	var weigh := sky.weight_fn
	var attempts := 6 if (min_gap > 0.0 and not existing.is_empty()) or weigh.is_valid() else 1
	if sky.spread and attempts > 1:
		attempts = sky.candidates
	var best_pos := Vector2.ZERO
	var best_size := 0.0
	var best_d := -1.0
	for attempt in attempts:
		var pos := Vector2(_rng.randf_range(view.position.x, view.end.x),
			_rng.randf_range(view.position.y, view.end.y))
		var size := _rng.randf_range(sky.size_min, sky.size_max)
		if wind != Vector2.ZERO:
			pos -= wind * (view.size.length() * 0.5 + size)
		var d := INF
		for e in existing:
			d = minf(d, pos.distance_to(e))
		if sky.spread:
			d = (minf(d / min_gap, 2.0) if min_gap > 0.0 else 1.0) \
				+ (sky.weight_pull * float(weigh.call(pos)) if weigh.is_valid() else 0.0)
		elif weigh.is_valid():
			d = float(weigh.call(pos)) + 0.35 * (minf(d / min_gap, 1.0) if min_gap > 0.0 else 1.0)
		if d > best_d:
			best_pos = pos
			best_size = size
			best_d = d
		if d >= min_gap and not weigh.is_valid() and not sky.spread:
			break
	var out := Cloud.new()
	out.pos = best_pos
	out.size = best_size
	out.rot = _rng.randf_range(0.0, TAU)
	out.life = 1.0 if wind == Vector2.ZERO else 0.0
	return out


## One cloud's shape: a soft simplex-noise puff fading to clear at its edge,
## white with the shape in its alpha — the deck and its shadow twin both
## sample it.
const TEX_W := 192
const TEX_H := 112

static func cloud_texture(seed_value: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.frequency = 0.03
	var img := Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	for y in TEX_H:
		for x in TEX_W:
			var u := (float(x) / float(TEX_W - 1)) * 2.0 - 1.0
			var v := (float(y) / float(TEX_H - 1)) * 2.0 - 1.0
			var fall := clampf(1.0 - (u * u + v * v), 0.0, 1.0)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var a := clampf((n * 1.5 - 0.3) * sqrt(fall) * 1.6, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a * (3.0 - 2.0 * a)))
	return ImageTexture.create_from_image(img)
