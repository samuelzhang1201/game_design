extends GutTest
## The cavalry in the mixed fight (owner 2026-11-29: 无论是何种兵种，都应该接触混战):
## its `duel` row names STRIKE clips only (the heavy knight has no hit, block or
## fall clip), so it pairs and strikes, a blow it takes lands with no reply clip
## (it holds its guard and is knocked back), two riders strike by turns, and a
## lost rider is freed at once (Map3DDuel.duels).

const SuiteData := preload("res://tests/suite_data.gd")
const FOOT := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1"}
const TUNE := {"steal": 0.0, "double": 0.0, "hit": 0.5, "rest_min": 0.2, "rest_max": 0.2,
	"reach_h": 30.0, "close_h": 0.6, "step_max_h": 1.0, "chain_lo": 0.1, "chain_hi": 0.2, "open_max": 0.0,
	"fall_hold": 2.0, "fall_fade": 1.5,
	"hitstop": 0.0, "knock_h": 0.15, "knock_out": 0.12, "knock_back": 0.35, "block_knock": 0.4, "near_m": 1000.0}
const DT := 0.05
const RIDER_STRIKES := ["ATTACK", "ATTACK_CLEAVE", "ATTACK_ARC"]


func _anim(clips: Array) -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for name: String in clips:
		var clip := Animation.new()
		clip.length = 0.8
		lib.add_animation(name, clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return anim


func _fig(code: String, slot: int, xz: Vector2, art: Dictionary, clips: Array) -> Dictionary:
	return {"key": "%s:%d" % [code, slot], "code": code, "slot": slot, "anim": _anim(clips), "child": {},
		"xz": xz, "h": 1.0, "art": art, "piece": {"action": "ATTACK"}}


func _rider(code: String, slot: int, xz: Vector2) -> Dictionary:
	return _fig(code, slot, xz, SuiteData.repo().army_art["cavalry"], ["GARRISON", "MARCH"] + RIDER_STRIKES)


func _foot(code: String, slot: int, xz: Vector2) -> Dictionary:
	return _fig(code, slot, xz, FOOT, ["GARRISON", "MARCH", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"])


func _battle(a: Array, b: Array) -> Array:
	return [{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": a, "b": b}]


## Runs `frames` frames; each figure's clips seen, and every impact told.
func _run(a: Array, b: Array, frames: int) -> Dictionary:
	var driver := Map3DDuelDriver.new()
	var seen: Dictionary = {}
	var impacts: Array = []
	for i in frames:
		driver.run(_battle(a, b), DT, true, TUNE)
		impacts.append_array(driver.take_impacts())
		for f: Dictionary in a + b:
			if not seen.has(f["key"]):
				seen[f["key"]] = {}
			seen[f["key"]][(f["anim"] as AnimationPlayer).current_animation] = true
	return {"driver": driver, "seen": seen, "impacts": impacts}


func test_the_installed_rider_strikes_with_his_three_blows() -> void:
	var art: Dictionary = SuiteData.repo().army_art["cavalry"]
	var root := (load("res://assets/3D/units/cavalry/cavalry.glb") as PackedScene).instantiate()
	add_child_autofree(root)
	var anim := Map3DUnits.find_anim(root)
	var kinds := Map3DClipChain.of_column(art, "duel")
	assert_eq(kinds.get("STRIKE"), RIDER_STRIKES, "the cavalry's three blows")
	assert_false(kinds.has("HIT") or kinds.has("BLOCK"), "the knight has no reply clip")
	assert_eq(kinds.get("DEATH"), ["DEATH"], "his fall (owner 2026-12-02)")
	assert_true(anim.has_animation("DEATH"), "installed")
	assert_true(Map3DDuel.strikes(art))
	assert_true(Map3DDuel.duels(art, anim), "every STRIKE clip installed with its contact share")
	for clip: String in RIDER_STRIKES:
		var share := float(Map3DDuel.contact_of(art).get(clip, -1.0))
		assert_true(share > 0.0 and share < 1.0, "%s lands inside its clip" % clip)


func test_rider_and_foot_strike_by_turns() -> void:
	var a := [_rider("K", 0, Vector2(0, 10))]
	var b := [_foot("F", 0, Vector2(0, -10))]
	var out := _run(a, b, 160)  # 8 s: several turns
	var driver: Map3DDuelDriver = out["driver"]
	assert_true(driver.is_duelling(a[0]["anim"]) and driver.is_duelling(b[0]["anim"]), "the rider and the foot soldier pair")
	var rider: Dictionary = out["seen"]["K:0"]
	var foot: Dictionary = out["seen"]["F:0"]
	assert_true(RIDER_STRIKES.any(func(c: String) -> bool: return rider.has(c)), "the rider strikes")
	assert_true(foot.has("ATTACK") or foot.has("SLASH"), "the foot soldier strikes back")
	assert_true(foot.has("HIT") or foot.has("BLOCK"), "and takes the rider's blows")
	assert_true((out["impacts"] as Array).any(func(i: Dictionary) -> bool: return is_same(i["struck"], a[0])),
		"a blow on the rider lands: he holds his guard and is knocked back")


func test_two_riders_strike_by_turns() -> void:
	var a := [_rider("K", 0, Vector2(0, 10))]
	var b := [_rider("L", 0, Vector2(0, -10))]
	var out := _run(a, b, 160)
	var both := ["K:0", "L:0"].all(func(k: String) -> bool:
		return RIDER_STRIKES.any(func(c: String) -> bool: return (out["seen"][k] as Dictionary).has(c)))
	assert_true(both, "each rider strikes in his turn")
	assert_true((out["impacts"] as Array).size() >= 2, "every blow is told")


func test_the_rider_charges_the_archers() -> void:
	var archers: Dictionary = SuiteData.repo().army_art["archers"]
	var a := [_fig("B", 0, Vector2(0, 10), archers, ["GARRISON", "MARCH", "ATTACK", "HIT", "HIT_2", "HIT_3", "DEATH"])]
	var b := [_rider("K", 0, Vector2(0, -10))]
	var out := _run(a, b, 120)
	assert_true((out["driver"] as Map3DDuelDriver).is_duelling(a[0]["anim"]), "the archer is paired with the rider")
	var archer: Dictionary = out["seen"]["B:0"]
	assert_true(archer.has("HIT") or archer.has("HIT_2") or archer.has("HIT_3"), "the archer takes the lance")
	assert_true((out["impacts"] as Array).all(func(i: Dictionary) -> bool: return is_same(i["striker"], b[0])),
		"only the rider strikes")
