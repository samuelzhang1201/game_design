class_name Map3DDaylight
extends RefCounted
## The map's own time of day: a true day and night over the land.
##
## It is not the hour of the game's day, which is a few seconds long: a sun that rose and set
## with it would flash. By the player's choice (`mode`, GameSettings.daylight) the sky turns
## once in `map3d_daylight_days` game days, so that the hour tells how much of the month is over;
## or by itself in `map3d_daylight_turn_s` real seconds; or it stays day or night. The night
## passes in fewer of these than its hours. A turning sky stands still while the clock does.
## Nothing in the game's rules reads it.
##
## It hands the hour to the light (Map3DSun) and the sky (Map3DSky), and to every shader
## that gives off colour of its own (the water, the far roads, the clouds, rain) as the
## shader global `daylight`, and lights the towns by `night_lamps`.

const HOURS := 24.0
## Farther than this many hours from the date's, the sky is set to it at once (a reign loaded);
## nearer, it is drawn there within about SETTLE_S seconds.
const JUMP_H := 2.0
const SETTLE_S := 2.0

## GameSettings.DAYLIGHTS: "month", "own", "day" or "night". For every view of the map.
static var mode := "month"

## The hour every view of the map shows, kept from one screen's view to the next.
static var _hour := -1.0
static var __lamps := 0.0
static var __held := -1.0

## A picture of the map, no reign in play (the title): it has no date for the sky to follow.
var picture := false

var __repo: DataRepository


func _init(p_repo: DataRepository) -> void:
	__repo = p_repo
	if _hour < 0.0:
		_hour = __repo.bal("map3d_daylight_start_h")


static func hour() -> float: return _hour


## How far the towns are lit, 0 by day to 1 by night: the shader global `night_lamps`.
static func lamps() -> float: return __lamps


static func set_hour(h: float) -> void:
	_hour = fposmod(h, HOURS)


## Every view stands at hour `h` whatever the mode (a shot, a bench); below 0 lets go.
static func hold(h: float) -> void:
	__held = h


## One frame of `delta` seconds at the clock's `speed`, 0 when it is stopped. `date`: the days
## gone since the first, and the share of this one; below 0 while a day is being settled.
func step(delta: float, speed: int, date: float, sun: Map3DSun) -> void:
	if __held >= 0.0:
		set_hour(__held)
	elif mode == "day" or mode == "night":
		set_hour(__repo.bal("map3d_daylight_day_h" if mode == "day" else "map3d_daylight_night_h"))
	elif mode == "own" or picture or __days() <= 0.0:
		if speed > 0:
			__turn(HOURS / maxf(__repo.bal("map3d_daylight_turn_s"), 1.0) * delta, sun)
	else:
		__follow(delta, speed, date, sun)


## With the date: on at the clock's pace, and drawn to where the date has it, never back.
func __follow(delta: float, speed: int, date: float, sun: Map3DSun) -> void:
	var on := __whole(sun) * speed * delta / (__days() * maxf(__repo.bal("time_day_seconds"), 0.001))
	if date >= 0.0:
		var want := hour_of(date, sun)
		var off := wrapf(want - _hour, -HOURS * 0.5, HOURS * 0.5)
		if absf(off) > JUMP_H:
			set_hour(want)
			return
		if speed > 0:
			on += off * (1.0 - exp(-delta / SETTLE_S))
	__turn(maxf(on, 0.0), sun)


## The hour the sky shows at `date` when it turns with the calendar: `map3d_daylight_start_h`
## as a turn begins.
func hour_of(date: float, sun: Map3DSun) -> float:
	var gone := fposmod(date, __days()) / __days() * __whole(sun)
	var at := fposmod(__repo.bal("map3d_daylight_start_h") - sun.rise_h + gone, __whole(sun))
	var day := sun.set_h - sun.rise_h
	return fposmod(sun.rise_h + (at if at < day else day + (at - day) * __repo.bal("map3d_daylight_night_pace")), HOURS)


func __days() -> float: return __repo.bal("map3d_daylight_days")


## A whole turn in hours of the day: the night's count for fewer, as they pass faster.
func __whole(sun: Map3DSun) -> float:
	var day := sun.set_h - sun.rise_h
	return day + (HOURS - day) / __repo.bal("map3d_daylight_night_pace")


## The sky on by `hours` of the day, or that much faster by night.
func __turn(hours: float, sun: Map3DSun) -> void:
	set_hour(_hour + hours * (1.0 if sun.is_sun(_hour) else __repo.bal("map3d_daylight_night_pace")))


## Light the world as it is at this hour.
func show(sun: Map3DSun, sky: Map3DSky) -> void:
	sun.stand(_hour)
	var up := sun.height_deg(_hour)
	sky.stand(up)
	RenderingServer.global_shader_parameter_set(&"daylight", sky.own_light(up))
	__lamps = sky.lamps(up)
	RenderingServer.global_shader_parameter_set(&"night_lamps", __lamps)
