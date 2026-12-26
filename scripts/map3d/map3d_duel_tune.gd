class_name Map3DDuelTune
extends RefCounted
## The balance of the battles' duels and falls (balance.csv `map3d_duel_*`, `map3d_melee_*`,
## `map3d_fall_*`), read once for a repo. Seconds are real seconds, not game time.


## How the fallen lie.
class Fall:
	var hold_s := 0.0  ## a body lies this long after its battle is over
	var fade_s := 0.0  ## and then fades over this
	var apart_s := 0.0  ## between two men a unit loses at once
	var fan := 0.0  ## radians a body turns off the one it falls on
	var aside_h := 0.0  ## and how far aside, figure heights


var clips := Map3DClipTune.new()
var fall := Fall.new()
var steal := 0.0  ## the share of turns the attacker takes from his foe
var double := 0.0  ## the share of turns the striker strikes again
var hit := 0.0  ## the share of blows met by a HIT, not a BLOCK
var rest_min_s := 0.0  ## the shortest guard after a turn
var rest_max_s := 0.0  ## the longest
var open_max_s := 0.0  ## the longest guard before a pair's first turn
var hitstop_s := 0.0  ## how long both hold still as a blow meets
var hitstop_late_s := 0.0  ## how long after a HIT meets they do
var swing_lead_s := 0.0  ## how long before that its whoosh is told
var impact_at_h := 0.5  ## how high a blow meets, figure heights
var impact_off_m := 0.0  ## how far before the centre of a man who is hit at least, model metres
var parry_off_m := 0.0  ## and of one who parries: where his shield is


static func of(repo: DataRepository) -> Map3DDuelTune:
	var out := Map3DDuelTune.new()
	out.clips = Map3DClipTune.of(repo)
	out.fall.hold_s = repo.bal("map3d_fall_hold_s")
	out.fall.fade_s = repo.bal("map3d_fall_fade_s")
	out.fall.apart_s = repo.bal("map3d_fall_apart_s")
	out.fall.fan = deg_to_rad(repo.bal("map3d_fall_fan_deg"))
	out.fall.aside_h = repo.bal("map3d_fall_aside_h")
	out.steal = repo.bal("map3d_duel_steal")
	out.double = repo.bal("map3d_duel_double")
	out.hit = repo.bal("map3d_duel_hit")
	out.rest_min_s = repo.bal("map3d_duel_rest_min_s")
	out.rest_max_s = repo.bal("map3d_duel_rest_max_s")
	out.open_max_s = repo.bal("map3d_duel_open_max_s")
	out.hitstop_s = repo.bal("map3d_melee_hitstop_s")
	out.hitstop_late_s = repo.bal("map3d_melee_hitstop_late_s")
	out.swing_lead_s = repo.bal("map3d_swing_lead_s")
	out.impact_at_h = repo.bal("map3d_impact_at_h")
	out.impact_off_m = repo.bal("map3d_impact_off_m")
	out.parry_off_m = repo.bal("map3d_impact_parry_off_m")
	return out


## The guard after a turn whose hashed share is `u` (Map3DDuel.turn's `rest_u`).
func rest_s(u: float) -> float:
	return lerpf(rest_min_s, rest_max_s, u)
