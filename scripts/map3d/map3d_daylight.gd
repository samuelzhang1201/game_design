class_name Map3DDaylight
extends RefCounted
## The map's own time of day: a true day and night over the land.
##
## It is not the game's clock. A game day is a few seconds long and passes faster still at
## speed, and a sun that rose and set with it would flash; so the sky turns once in
## `map3d_daylight_turn_s` real seconds at every speed, the night in fewer than its hours. It
## stands still while the clock does. Nothing in the game's rules reads it.
##
## It hands the hour to the light (Map3DSun) and the sky (Map3DSky), and to every shader
## that gives off colour of its own (the water, the far roads, the clouds, rain) as the
## shader global `daylight`, and lights the towns by `night_lamps`.

const HOURS := 24.0

## The hour every view of the map shows, kept from one screen's view to the next.
static var _hour := -1.0
static var __lamps := 0.0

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


## One frame of `delta` seconds, the game's clock `running` or stopped.
func step(delta: float, running: bool, sun: Map3DSun) -> void:
	if not running:
		return
	var pace := HOURS / maxf(__repo.bal("map3d_daylight_turn_s"), 1.0)
	if not sun.is_sun(_hour):
		pace *= __repo.bal("map3d_daylight_night_pace")
	set_hour(_hour + pace * delta)


## Light the world as it is at this hour.
func show(sun: Map3DSun, sky: Map3DSky) -> void:
	sun.stand(_hour)
	var up := sun.height_deg(_hour)
	sky.stand(up)
	RenderingServer.global_shader_parameter_set(&"daylight", sky.own_light(up))
	__lamps = sky.lamps(up)
	RenderingServer.global_shader_parameter_set(&"night_lamps", __lamps)
