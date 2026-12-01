extends GutTest
## Every blow lands (owner 2026-12-01: 兵人战斗间隔太近，完全没有碰撞，特别是骑兵对战，
## 双方完全是隔着很远的距离对空挥舞兵器; 所有不同兵种之间都要有近距离碰撞战斗的场景):
## a pair stands at its blows' measured reach (`army_art.csv` `reach`), each turn
## closes or opens to its own blow's reach, and a figure turns its striking side
## to its foe, so at every contact the weapon is inside the struck figure, for
## every pairing of arms. `reach` itself is re-measured off the installed clips.

const SuiteData := preload("res://tests/suite_data.gd")
const Tip := preload("res://tests/map3d/weapon_tip.gd")
const ARMS := ["infantry", "axemen", "heavy_infantry", "militia", "archers", "cavalry"]
const TUNE := {"steal": 0.15, "double": 0.15, "hit": 0.75, "rest_min": 0.3, "rest_max": 0.9,
	"reach_h": 30.0, "close_h": 1.0, "step_max_h": 1.0, "chain_lo": 0.1, "chain_hi": 0.2, "open_max": 0.0,
	"fall_hold": 2.0, "fall_fade": 1.5, "hitstop": 0.12, "knock_h": 0.35, "knock_out": 0.08, "knock_back": 0.45,
	"block_knock": 0.4, "near_m": 1000.0, "at_h": 0.6,
	"depth_h": 3.0, "space_h": 1.0, "push_h": 0.2, "settle_h": 0.1, "cross": 0.5, "spread_h": 2.0, "pair_h": 6.0}
const DT := 0.05

var _body: Dictionary = {}  ## arm -> {height_m, extent}: the installed model's rest box, as Map3DBattleGroups measures it


func before_all() -> void:
	for arm: String in ARMS:
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child(root)
		var box := Map3DBattleGroups.model_bounds(root)
		_body[arm] = {"height_m": box.size.y, "extent": Vector2(maxf(absf(box.position.x), absf(box.end.x)),
			maxf(absf(box.position.z), absf(box.end.z)))}
		root.free()


func _art(arm: String) -> Dictionary:
	return SuiteData.repo().army_art[arm]


func test_reach_is_measured_off_the_installed_clips() -> void:
	for arm: String in ARMS:
		var art := _art(arm)
		var strikes: Array = Map3DClipChain.of_column(art, "duel").get("STRIKE", [])
		assert_eq(Map3DDuel.reach_of(art).keys(), strikes, "%s: one reach per strike" % arm)
		if strikes.is_empty():
			continue
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		await wait_process_frames(1)
		var anim := Map3DUnits.find_anim(root)
		for clip: String in strikes:
			var tip := Tip.at(root, anim, clip, float(Map3DDuel.contact_of(art)[clip]))
			var reach: Vector2 = Map3DDuel.reach_of(art)[clip]
			assert_almost_eq(reach.x, tip.x, 0.02, "%s %s: side at contact" % [arm, clip])
			assert_almost_eq(reach.y, tip.z, 0.02, "%s %s: forward at contact" % [arm, clip])


## The cavalry's blows meet where a body is: not over every head (the old shares
## caught the cleave and the arc mid-swing, 3.1-3.3 m up).
func test_the_riders_blows_meet_at_body_height() -> void:
	var art := _art("cavalry")
	var root := (load("res://scenes/models/units/cavalry.tscn") as PackedScene).instantiate() as Node3D
	add_child_autofree(root)
	await wait_process_frames(1)
	var anim := Map3DUnits.find_anim(root)
	for clip: String in ["ATTACK", "ATTACK_CLEAVE", "ATTACK_ARC"]:
		var up := Tip.at(root, anim, clip, float(Map3DDuel.contact_of(art)[clip])).y
		assert_between(up, 0.5, 2.2, "%s meets at a body's height, not over the head" % clip)


func _fig(arm: String, code: String, xz: Vector2, size := -1.0) -> Dictionary:
	var art := _art(arm)
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	var names: Array = ["GARRISON", "MARCH"]
	for clips: Array in Map3DClipChain.of_column(art, "duel").values():
		names.append_array(clips)
	for name: String in names:
		var clip := Animation.new()
		clip.length = 1.0
		lib.add_animation(name, clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return {"key": code + ":0", "code": code, "slot": 0, "anim": anim, "xz": xz, "art": art, "piece": {},
		"h": float(art["size"]) if size < 0.0 else size,
		"child": {"height_m": _body[arm]["height_m"], "extent": _body[arm]["extent"]}}


## Where `f`'s blow strikes when it stands at `xz` facing `yaw` (world XZ).
static func _tip(f: Dictionary, clip: String, xz: Vector2, yaw: float) -> Vector2:
	var r: Vector2 = Map3DDuel.reach_of(f["art"])[clip] * Map3DDuel.scale_of(f)
	return xz + Vector2(cos(yaw), -sin(yaw)) * r.x + Vector2(-sin(yaw), -cos(yaw)) * r.y


## How far `tip` lies outside `f`'s drawn rest box standing at `xz` facing `yaw` (0: inside).
static func _outside(f: Dictionary, xz: Vector2, yaw: float, tip: Vector2) -> float:
	var rel := tip - xz
	var box: Vector2 = (f["child"]["extent"] as Vector2) * Map3DDuel.scale_of(f)
	var side := absf(rel.dot(Vector2(cos(yaw), -sin(yaw))))
	var fwd := absf(rel.dot(Vector2(-sin(yaw), -cos(yaw))))
	return Vector2(maxf(side - box.x, 0.0), maxf(fwd - box.y, 0.0)).length()


func test_spacing_is_the_blows_reach_at_the_miniatures_scale() -> void:
	var art := {"duel": "STRIKE:SLASH;JAB", "reach": "SLASH:0.6,0.8;JAB:0,0.5"}
	var s := {"h": 0.8, "art": art, "child": {"height_m": 2.0, "extent": Vector2(0.5, 1.0)}}  # k 0.4, half width 0.2
	var d := {"h": 0.6, "art": {}, "child": {"height_m": 1.5, "extent": Vector2(0.25, 0.2)}}  # k 0.4, half width 0.1
	assert_almost_eq(Map3DDuel.scale_of(s), 0.4, 1e-6)
	assert_almost_eq(Map3DDuel.spacing(s, d, "SLASH", 1.0), 0.4, 1e-6, "|(0.6, 0.8)| = 1.0 m x 0.4")
	assert_almost_eq(Map3DDuel.spacing(s, d, "JAB", 1.0), 0.3, 1e-6, "0.5 x 0.4 = 0.2 < half widths 0.2 + 0.1")
	assert_almost_eq(Map3DDuel.spacing(s, d, "KICK", 1.0), 0.8, 1e-6, "unmeasured: close_h of the taller")
	assert_almost_eq(Map3DDuel.pair_spacing(s, d, 1.0), 0.35, 1e-6, "d never strikes: the mean of s's 0.4 and 0.3")
	assert_almost_eq(Map3DDuel.bearing(art), (atan2(0.6, 0.8) + 0.0) / 2.0, 1e-6, "the mean of its blows' bearings")
	assert_almost_eq(Map3DDuel.bearing({}), 0.0, 1e-6)
	# turned off the foe by that bearing, its blow's forward reach points at it
	var heading := Map3DDuel.strike_heading(Vector2(0, -1), {"reach": "SLASH:0.6,0.8"})
	var yaw := Map3DUnits.facing_yaw(heading)
	var slash := Vector2(cos(yaw), -sin(yaw)) * 0.6 + Vector2(-sin(yaw), -cos(yaw)) * 0.8
	assert_almost_eq(slash.x, 0.0, 1e-5, "the slash lands straight ahead of where the foe lies")
	assert_almost_eq(slash.y, -1.0, 1e-5)


func test_a_turn_closes_in_to_its_blow_then_back() -> void:
	var tt := {"contact_at": 0.5, "total": 1.5}
	assert_almost_eq(Map3DDuelMelee.closing(tt, 0.0, 0.45), 0.0, 1e-6)
	assert_almost_eq(Map3DDuelMelee.closing(tt, 0.25, 0.45), 0.5, 1e-6, "smoothstep half way to contact")
	assert_almost_eq(Map3DDuelMelee.closing(tt, 0.5, 0.45), 1.0, 1e-6, "at its reach as the blow meets")
	assert_almost_eq(Map3DDuelMelee.closing(tt, 0.725, 0.45), 0.5, 1e-6, "half way back")
	assert_almost_eq(Map3DDuelMelee.closing(tt, 0.95, 0.45), 0.0, 1e-6)
	assert_almost_eq(Map3DDuelMelee.closing({"contact_at": 0.5, "total": 0.7}, 0.6, 0.45), 0.5, 1e-6,
		"back within what is left of the turn: 0.2 s")


func test_partners_are_never_pushed_apart() -> void:
	var pts := {"a": Vector2(0, 0), "b": Vector2(0.4, 0), "c": Vector2(0, 0.5)}
	var out := Map3DScrum.separate(pts, 0.6, 1.0, {"a": "b", "b": "a"})
	assert_almost_eq((out["b"] as Vector2).distance_to(pts["b"]), 0.0, 1e-6, "b is a's partner, c 0.64 off it")
	assert_almost_eq((out["a"] as Vector2), Vector2(0, -0.05), Vector2(1e-6, 1e-6), "a and c part to space: 0.05 each")
	assert_almost_eq((out["c"] as Vector2), Vector2(0, 0.55), Vector2(1e-6, 1e-6))


## For every pairing, every blow of each striker: the pair standing at its
## spacing, each turned by its arm's bearing, the turn's close-in at its full
## (`Map3DDuelMelee.meet`, inside `step_max_h`) brings the struck figure onto
## the blow: its tip lies inside the struck figure's drawn rest box.
func test_every_blow_of_every_pairing_lands() -> void:
	for sa: String in ARMS:
		for da: String in ARMS:
			var s := _fig(sa, "S", Vector2.ZERO)
			var d := _fig(da, "D", Vector2(0, -Map3DDuel.pair_spacing(_fig(sa, "S", Vector2.ZERO), _fig(da, "D", Vector2.ZERO), 1.0)))
			s["child"]["duel_yaw"] = Map3DUnits.facing_yaw(Map3DDuel.strike_heading(Vector2(0, -1), s["art"]))
			var yaw_d := Map3DUnits.facing_yaw(Map3DDuel.strike_heading(Vector2(0, 1), d["art"]))
			for clip: String in Map3DClipChain.of_column(s["art"], "duel").get("STRIKE", []):
				var tt := {"sf": s, "df": d, "strike": clip, "spacing": Map3DDuel.spacing(s, d, clip, 1.0)}
				var shift := Map3DDuelMelee.meet(tt, TUNE)
				assert_lt(shift.length(), maxf(float(s["h"]), float(d["h"])) - 0.001, "%s %s on %s: inside step_max_h" % [sa, clip, da])
				var miss := _outside(d, (d["xz"] as Vector2) + shift, yaw_d, _tip(s, clip, -shift, float(s["child"]["duel_yaw"])))
				assert_almost_eq(miss, 0.0, 0.001, "%s %s lands on %s" % [sa, clip, da])


## The driver itself, mixed fight and front-line duel alike: at every contact
## told, the striker's tip as drawn (stand + step in + close-in, its yaw) lies
## inside the struck figure's rest box as drawn.
func test_drawn_blows_land_in_the_running_fight() -> void:
	for pairing: Array in [["cavalry", "cavalry"], ["cavalry", "infantry"], ["axemen", "cavalry"],
			["militia", "heavy_infantry"], ["cavalry", "archers"], ["infantry", "archers"]]:
		for scrum: bool in [true, false]:
			var a := [_fig(pairing[0], "A", Vector2(0, 0.6))]
			var b := [_fig(pairing[1], "B", Vector2(0, -0.6))]
			var driver := Map3DDuelDriver.new()
			var landed := 0
			for i in 400:
				driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": a, "b": b, "scrum": scrum}], DT, true, TUNE)
				for hit: Dictionary in driver.take_impacts():
					var s: Dictionary = hit["striker"]
					var d: Dictionary = hit["struck"]
					var clip := String((s["anim"] as AnimationPlayer).current_animation)
					var drawn := func(f: Dictionary) -> Vector2:
						return (f["xz"] as Vector2) + f["child"].get("duel_offset", Vector2.ZERO) + f["child"].get("knock_offset", Vector2.ZERO)
					var miss := _outside(d, drawn.call(d), float(d["child"]["duel_yaw"]),
						_tip(s, clip, drawn.call(s), float(s["child"]["duel_yaw"])))
					assert_almost_eq(miss, 0.0, 0.001, "%s %s on %s (scrum %s)" % [pairing[0 if s["code"] == "A" else 1], clip, d["code"], scrum])
					landed += 1
			assert_gt(landed, 3, "%s against %s (scrum %s): blows were struck" % [pairing[0], pairing[1], scrum])
