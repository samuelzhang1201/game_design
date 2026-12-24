class_name Map3DVolleyTune
extends RefCounted
## The balance of the arrow rain (balance.csv `map3d_volley_*`), read once for a repo. Lengths ending
## in `_h` are in heights of the figure they belong to; seconds are real seconds.


## An arrow's way through the air.
class Flight:
	var speed_m := 1.0  ## metres a second
	var min_s := 0.0
	var max_s := 0.0
	var apex := 0.0  ## how high it climbs, a share of its distance

	## How long it flies `dist` metres.
	func seconds(dist: float) -> float:
		return clampf(dist / speed_m, min_s, max_s)


## How an arrow stands in what it struck.
class Stay:
	var sink_h := 0.0  ## how deep its tip is
	var stick_s := 0.0  ## how long it stands before it fades


## The figure an arrow strikes.
class Hit:
	var share := 0.0  ## of the landed arrows, how many strike one
	var reach_h := 0.0  ## at most this far from where it lands, the shooter's heights
	var cool_s := 0.0  ## before he can be struck again
	var chest_h := 0.0  ## where it enters him
	var arrows_max := 0  ## how many stand in one man


## The arrow that strikes a man as he falls.
class Pierce:
	var from_m := 0.0  ## it comes from this far before him
	var drawn_s := 0.0  ## only this much of its flight is drawn


var clips := Map3DClipTune.new()
var flight := Flight.new()
var ground := Stay.new()
var body := Stay.new()
var hit := Hit.new()
var pierce := Pierce.new()
var near_m := 0.0  ## farther from the camera no arrow is loosed
var from_h := 0.0  ## how high the bow is
var scatter_h := 0.0  ## how far from its man an arrow lands
var rate := 1.0  ## how much quicker than its clip a figure shoots
var arrows_max := 0  ## how many are drawn at once
var fade_s := 0.0


static func of(repo: DataRepository) -> Map3DVolleyTune:
	var out := Map3DVolleyTune.new()
	out.clips = Map3DClipTune.of(repo)
	out.flight.speed_m = repo.bal("map3d_volley_speed_m")
	out.flight.min_s = repo.bal("map3d_volley_min_s")
	out.flight.max_s = repo.bal("map3d_volley_max_s")
	out.flight.apex = repo.bal("map3d_volley_apex")
	out.ground.sink_h = repo.bal("map3d_volley_sink_h")
	out.ground.stick_s = repo.bal("map3d_volley_stick_s")
	out.body.sink_h = repo.bal("map3d_volley_body_sink_h")
	out.body.stick_s = repo.bal("map3d_volley_body_stick_s")
	out.hit.share = repo.bal("map3d_volley_hit")
	out.hit.reach_h = repo.bal("map3d_volley_hit_h")
	out.hit.cool_s = repo.bal("map3d_volley_hit_cool_s")
	out.hit.chest_h = repo.bal("map3d_volley_body_h")
	out.hit.arrows_max = int(repo.bal("map3d_volley_body_max"))
	out.pierce.from_m = repo.bal("map3d_volley_pierce_m")
	out.pierce.drawn_s = repo.bal("map3d_volley_pierce_s")
	out.near_m = repo.bal("map3d_volley_near_m")
	out.from_h = repo.bal("map3d_volley_from_h")
	out.scatter_h = repo.bal("map3d_volley_scatter_h")
	out.rate = repo.bal("map3d_volley_rate")
	out.arrows_max = int(repo.bal("map3d_volley_max"))
	out.fade_s = repo.bal("map3d_volley_fade_s")
	return out
