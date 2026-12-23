extends GutTest
## The map's own day and night (Map3DDaylight, Map3DSun, Map3DSky): the sun is up from 5 to 20,
## 44 degrees high at half past twelve; the moon crosses in the hours between.

const SuiteData := preload("res://tests/suite_data.gd")

var sun: Map3DSun
var sky: Map3DSky
var __hour: float


func before_each() -> void:
	__hour = Map3DDaylight.hour()
	sun = Map3DSun.new()
	sky = Map3DSky.new()
	sky.environment = Environment.new()


func after_each() -> void:
	Map3DDaylight.set_hour(__hour)
	Map3DDaylight.mode = "month"
	sun.free()
	sky.free()


## Which way the light comes from at `hour`, as (x east, y up, z south).
func __from(hour: float) -> Vector3:
	sun.stand(hour)
	return sun.transform.basis.z


func test_the_sun_rises_in_the_east_and_sets_in_the_west() -> void:
	assert_gt(__from(7.0).x, 0.5, "the morning's from the east")
	assert_lt(__from(18.0).x, -0.5, "the evening's from the west")
	assert_almost_eq(sun.angles(12.5), Vector2(-44.0, 0.0), Vector2(0.001, 0.001), "highest in the south")
	assert_gt(__from(12.5).z, 0.5)
	# a third of the 15 hours in, sin(60 degrees) of 44
	assert_almost_eq(sun.height_deg(10.0), 38.1051, 0.001)


func test_the_moon_has_the_night() -> void:
	assert_false(sun.is_sun(0.5))
	assert_true(sun.is_sun(12.0))
	assert_almost_eq(sun.angles(0.5), Vector2(-46.0, 0.0), Vector2(0.001, 0.001), "highest halfway through")
	sun.stand(0.5)
	assert_eq(sun.light_color, sun.moon_color)
	assert_almost_eq(sun.light_energy, sun.moon_energy, 0.0001)
	sun.stand(12.5)
	assert_eq(sun.light_color, sun.day_color)
	assert_almost_eq(sun.light_energy, sun.day_energy, 0.0001)


## The light turns from the west back to the east between them, so it must be out as it does.
func test_no_light_is_seen_to_jump() -> void:
	for edge: float in [sun.rise_h, sun.set_h]:
		for h: float in [edge - 0.01, edge + 0.01]:
			sun.stand(h)
			assert_lt(sun.light_energy, 0.01, "at %.2f" % h)
	var before := 0.0
	for i in 2401:
		sun.stand(i * 0.01)
		if i > 0:
			assert_lt(absf(sun.light_energy - before), 0.04)
		before = sun.light_energy


func test_no_light_stands_lower_than_its_floor() -> void:
	for i in 240:
		assert_lte(sun.angles(i * 0.1).x, -sun.least_deg + 0.0001)


## On its own the sky turns by real seconds, stands still with the clock, and hurries through the night.
func test_the_sky_turns_at_its_own_pace() -> void:
	Map3DDaylight.mode = "own"
	var repo := SuiteData.repo()
	var day := Map3DDaylight.new(repo)
	var pace := 24.0 / repo.bal("map3d_daylight_turn_s")
	Map3DDaylight.set_hour(10.0)
	day.step(1.0, 0, 3.0, sun)
	assert_almost_eq(Map3DDaylight.hour(), 10.0, 0.0001, "it waits while the clock is stopped")
	day.step(1.0, 4, 3.0, sun)
	assert_almost_eq(Map3DDaylight.hour(), 10.0 + pace, 0.0001, "at every speed")
	Map3DDaylight.set_hour(23.9)
	day.step(1.0, 1, 3.0, sun)
	assert_almost_eq(Map3DDaylight.hour(), fposmod(23.9 + pace * repo.bal("map3d_daylight_night_pace"), 24.0), 0.0001, "past midnight")


## By the month: morning on its first day, night in its last week, the same every month.
func test_the_sky_turns_once_a_month() -> void:
	var repo := SuiteData.repo()
	var day := Map3DDaylight.new(repo)
	assert_eq(repo.bal("map3d_daylight_days"), float(Calendar.DAYS_PER_TICK))
	assert_almost_eq(day.hour_of(0.0, sun), repo.bal("map3d_daylight_start_h"), 0.0001)
	assert_almost_eq(day.hour_of(90.0, sun), repo.bal("map3d_daylight_start_h"), 0.0001)
	for d in 20:
		assert_true(sun.is_sun(day.hour_of(d, sun)), "day %d is light" % (d + 1))
	for d in range(22, 27):
		assert_false(sun.is_sun(day.hour_of(d, sun)), "day %d is dark" % (d + 1))


## Played at each speed with the day's bank running short of its end and past it, as the clock
## does while a day settles, the sky never steps back nor leaps, and keeps with the date.
func test_the_sky_glides_with_the_date() -> void:
	var repo := SuiteData.repo()
	var day := Map3DDaylight.new(repo)
	for speed: int in [1, 4]:
		Map3DDaylight.set_hour(day.hour_of(0.0, sun))
		var date := 0.0
		var before := Map3DDaylight.hour()
		var most := 0.0
		for i in roundi(60.0 * 40.0 * repo.bal("time_day_seconds") / speed):
			date += speed / repo.bal("time_day_seconds") / 60.0
			var share := date - floorf(date)
			var seen := -1.0 if share > 0.9 else floorf(date) + (0.0 if share < 0.05 else share)
			day.step(1.0 / 60.0, speed, seen, sun)
			var by := wrapf(Map3DDaylight.hour() - before, -12.0, 12.0)
			assert_true(by >= 0.0, "it never goes back")
			most = maxf(most, by)
			before = Map3DDaylight.hour()
		assert_lt(most, 0.03, "nor leaps")
		assert_almost_eq(wrapf(Map3DDaylight.hour() - day.hour_of(date, sun), -12.0, 12.0), 0.0, 0.7)
	day.step(1.0, 0, 3.0, sun)
	assert_almost_eq(Map3DDaylight.hour(), day.hour_of(3.0, sun), 0.0001, "a reign loaded shows its date's hour at once")


func test_the_sky_may_stay_day_or_night() -> void:
	var day := Map3DDaylight.new(SuiteData.repo())
	Map3DDaylight.mode = "night"
	day.step(0.1, 0, 3.0, sun)
	assert_false(sun.is_sun(Map3DDaylight.hour()), "at once, the clock stopped or not")
	Map3DDaylight.mode = "day"
	day.step(0.1, 4, 25.0, sun)
	assert_true(sun.is_sun(Map3DDaylight.hour()))


func test_the_lamps_burn_by_night_alone() -> void:
	assert_eq(Map3DSky.lamps(30.0), 0.0)
	assert_eq(Map3DSky.lamps(-20.0), 1.0)
	assert_between(Map3DSky.lamps(0.0), 0.2, 0.8, "they are lit one by one as the sun goes")


func test_the_sky_fills_the_shadows_by_the_hour() -> void:
	sky.stand(sun.height_deg(12.5))
	assert_almost_eq(sky.environment.ambient_light_energy, sky.ambient_energy.x, 0.0001)
	assert_eq(sky.own_light(50.0), Color.WHITE, "by day the water keeps its own colour")
	sky.stand(sun.height_deg(0.5))
	assert_almost_eq(sky.environment.ambient_light_energy, sky.ambient_energy.z, 0.0001)
	assert_almost_eq(sky.environment.adjustment_saturation, sky.saturation.z, 0.0001, "the night is poor in colour")
	assert_lt(sky.own_light(-46.0).get_luminance(), 0.3)


## The shadows reach a share of the camera's distance, between the sun's floor
## and the tier's (or its own) ceiling.
func test_the_shadows_follow_the_camera() -> void:
	sun.follow(10000.0, 0.0)
	assert_almost_eq(sun.directional_shadow_max_distance, sun.shadow_per_view * 10000.0, 0.01)
	sun.follow(10.0, 0.0)
	assert_almost_eq(sun.directional_shadow_max_distance, sun.shadow_min_m, 0.01, "never under the floor")
	sun.follow(1e9, 30000.0)
	assert_almost_eq(sun.directional_shadow_max_distance, 30000.0, 0.01, "never past the tier's reach")
