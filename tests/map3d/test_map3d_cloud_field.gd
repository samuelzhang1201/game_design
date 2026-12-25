extends GutTest
## Map3DCloudField: the 3D clouds' drift, spawn, retire and pause fade —
## pure, so no frames are needed.

const VIEW := Rect2(0, 0, 100000, 50000)
var _sky := _plain_sky()


func _plain_sky() -> Map3DCloudField.Drift:
	var out := Map3DCloudField.Drift.new()
	out.most = 24
	out.size_min = 3000.0
	out.size_max = 8000.0
	out.speed_m_s = 100.0
	out.fade_s = 1.0
	out.interval_s = 2.0
	return out


func test_play_fills_the_sky_at_once() -> void:
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, _sky)
	assert_eq(f.clouds.size(), 24)
	for c in f.clouds:
		assert_true(VIEW.has_point(c.pos), "the first sky is over the view")


func test_clouds_drift_downwind_times_the_clock() -> void:
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, _sky)
	var x0 := f.clouds[0].pos.x
	f.step(1.0, true, 4, VIEW, _sky)
	assert_almost_eq(f.clouds[0].pos.x - x0, 400.0, 0.01, "east at 100 m/s x4")


func test_a_pause_fades_them_out_and_clears_them() -> void:
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, _sky)
	f.step(1.0, true, 1, VIEW, _sky)
	assert_eq(f.fade, 1.0, "faded in")
	f.step(0.5, false, 0, VIEW, _sky)
	assert_almost_eq(f.fade, 0.5, 0.2)
	f.step(1.0, false, 0, VIEW, _sky)
	assert_eq(f.fade, 0.0)
	assert_eq(f.clouds.size(), 0)


func test_clouds_far_past_the_view_are_retired_and_replaced_upwind() -> void:
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, _sky)
	f.clouds[0].pos = Vector2(900000, 0)
	f.step(0.1, true, 1, VIEW, _sky)
	for c in f.clouds:
		assert_lt(c.pos.x, 300000.0)
	assert_eq(f.clouds.size(), 24, "a new one came in upwind at once (the spawn timer was due)")


func test_the_same_seed_is_the_same_sky() -> void:
	var a := Map3DCloudField.new(5)
	var b := Map3DCloudField.new(5)
	a.step(0.1, true, 1, VIEW, _sky)
	b.step(0.1, true, 1, VIEW, _sky)
	assert_eq(a.clouds[3].pos, b.clouds[3].pos)


## Clouds scattered with no regard for each other read as one fused landmass
## of shadow at 24 km. A min_gap_m best-effort keeps them apart when the
## sky has room (VIEW here is huge next to the gap, so every pair clears it).
func test_the_first_fill_keeps_a_minimum_gap() -> void:
	var sky := _plain_sky()
	sky.min_gap_m = 5000.0
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, sky)
	for i in f.clouds.size():
		for j in range(i + 1, f.clouds.size()):
			var d: float = f.clouds[i].pos.distance_to(f.clouds[j].pos)
			assert_gt(d, 4999.0, "cloud %d and %d are only %.0f m apart" % [i, j, d])


## The weather's look: with a weight, the
## first sky gathers where the overcast is.
func test_a_weight_gathers_the_sky_over_bad_weather() -> void:
	var sky := _plain_sky()
	sky.min_gap_m = 4000.0
	sky.weight_fn = func(xz: Vector2) -> float: return 1.0 if xz.x > 50000.0 else 0.0
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, sky)
	var east := 0
	for c in f.clouds:
		east += 1 if c.pos.x > 50000.0 else 0
	assert_gt(east, 20, "of 24, nearly all over the overcast east (%d)" % east)


## With `spread` the sky is
## even — best of many candidates, the furthest wins — and the overcast only
## nudges it, so a cloudy half does not draw the whole sky to itself.
func test_spread_keeps_the_sky_even_under_a_weight() -> void:
	var sky := _plain_sky()
	sky.most = 8
	sky.min_gap_m = 20000.0
	sky.spread = true
	sky.candidates = 16
	sky.weight_pull = 0.3
	sky.weight_fn = func(xz: Vector2) -> float: return 1.0 if xz.x > 50000.0 else 0.0
	var f := Map3DCloudField.new(11)
	f.step(0.1, true, 1, VIEW, sky)
	var east := 0
	var nearest := INF
	for i in f.clouds.size():
		east += 1 if f.clouds[i].pos.x > 50000.0 else 0
		for j in range(i + 1, f.clouds.size()):
			nearest = minf(nearest, f.clouds[i].pos.distance_to(f.clouds[j].pos))
	assert_between(east, 2, 6, "of 8, spread over both halves (%d east)" % east)
	assert_gt(nearest, 15000.0, "no two clouds bunched (nearest pair %.0f m)" % nearest)
