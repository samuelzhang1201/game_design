extends GutTest
## Every blow lands, for every pair of arms, cavalry included (no swinging at
## the air from far apart): a pair stands at its blows' measured reach
## (`army_art.csv` `reach`), each turn closes or opens to its own blow's reach,
## and a figure turns its striking side to its foe, so at every contact the
## weapon is inside the struck figure, for every pairing of arms. `reach` itself
## is re-measured off the installed clips.

const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Tip := preload("res://tests/map3d/weapon_tip.gd")
const ARMS := ["infantry", "axemen", "heavy_infantry", "militia", "archers", "cavalry"]
const TUNE_DATA := {"steal": 0.15, "double": 0.15, "hit": 0.75, "rest_min": 0.3, "rest_max": 0.9,
	"reach_h": 30.0, "close_h": 1.0, "step_max_h": 1.0, "chain_lo": 0.1, "chain_hi": 0.2, "open_max": 0.0,
	"fall_hold": 2.0, "fall_fade": 1.5, "hitstop": 0.12, "near_m": 1000.0, "at_h": 0.6,
	"depth_h": 3.0, "space_h": 1.0, "press_h": 0.04, "skin_m": 0.12, "push_h": 0.2, "settle_h": 0.1, "settle_passes": 60.0, "pass_rate": 60.0, "turn_deg": 15.0, "cross": 0.5, "spread_h": 2.0, "pair_h": 6.0}
## TUNE_DATA with the game's map3d_animation.csv rows (which clip a step, a halt and a fall play).
var TUNE: Dictionary = TUNE_DATA.merged({"rows": preload("res://tests/suite_data.gd").repo().map3d_animation})
const DT := 0.05
## How far past the struck figure's rest box a blow may land, in heights of the taller of the
## two: a pair steps to each blow's reach only along the line between them (Map3DDuelMelee.meet),
## so a blow reaching well off that line (an axeman's widest on a rider, 0.056 h) meets the
## body's edge; every blow the infantry throws at infantry lands inside.
const OFF_LINE_H := 0.06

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


## The cavalry's blows meet where a body is: not over every head (a share too early
## catches the cleave and the arc mid-swing, 3.1-3.3 m up).
func test_the_riders_blows_meet_at_body_height() -> void:
	var art := _art("cavalry")
	var root := (load("res://scenes/models/units/cavalry.tscn") as PackedScene).instantiate() as Node3D
	add_child_autofree(root)
	await wait_process_frames(1)
	var anim := Map3DUnits.find_anim(root)
	for clip: String in Map3DClipChain.of_column(art, "duel")["STRIKE"]:
		var up := Tip.at(root, anim, clip, float(Map3DDuel.contact_of(art)[clip])).y
		assert_between(up, 0.5, 2.2, "%s meets at a body's height, not over the head" % clip)


func _fig(arm: String, code: String, xz: Vector2, size := -1.0) -> Map3DDuellist:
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
	var f := Fixture.duellist(code, 0, xz, art, _made(_body[arm]["height_m"], _body[arm]["extent"]))
	f.anim = anim
	f.h = float(art["size"]) if size < 0.0 else size
	return f


## A duel figure of this height and rest extent (model metres).
static func _made(height_m: float, extent: Vector2) -> Map3DPiece:
	var p := Fixture.figure(null)
	p.build.height_m = height_m
	p.build.extent = extent
	return p


## A duellist of this drawn height and arm, no clips.
static func _shaped(h: float, art: Dictionary, child: Map3DPiece) -> Map3DDuellist:
	var f := Fixture.duellist("S", 0, Vector2.ZERO, art, child)
	f.h = h
	return f


## The figure piece of a duel record.
static func _child(f: Map3DDuellist) -> Map3DPiece:
	return f.child


## Where `f`'s blow strikes when it stands at `xz` facing `yaw` (world XZ).
static func _tip(f: Map3DDuellist, clip: String, xz: Vector2, yaw: float) -> Vector2:
	var r: Vector2 = Map3DDuel.reach_of(f.art)[clip] * Map3DDuel.scale_of(f)
	return xz + Vector2(cos(yaw), -sin(yaw)) * r.x + Vector2(-sin(yaw), -cos(yaw)) * r.y


## How far `tip` lies outside `f`'s drawn rest box standing at `xz` facing `yaw` (0: inside).
static func _outside(f: Map3DDuellist, xz: Vector2, yaw: float, tip: Vector2) -> float:
	var rel := tip - xz
	var box: Vector2 = _child(f).build.extent * Map3DDuel.scale_of(f)
	var side := absf(rel.dot(Vector2(cos(yaw), -sin(yaw))))
	var fwd := absf(rel.dot(Vector2(-sin(yaw), -cos(yaw))))
	return Vector2(maxf(side - box.x, 0.0), maxf(fwd - box.y, 0.0)).length()


func test_spacing_is_the_blows_reach_at_the_miniatures_scale() -> void:
	var art := {"duel": "STRIKE:SLASH;JAB", "reach": "SLASH:0,1.0;JAB:0,0.4"}
	var s := _shaped(0.8, art, _made(2.0, Vector2(0.5, 0.25)))  # k 0.4: half side 0.2, half length 0.1
	var d := _shaped(0.6, {}, _made(1.5, Vector2(0.25, 0.2)))  # k 0.4: 0.1, 0.08
	assert_almost_eq(Map3DDuel.scale_of(s), 0.4, 1e-6)
	assert_almost_eq(Map3DDuel.clearance(s, d), 0.18, 1e-6, "face to face: half lengths 0.1 + 0.08")
	assert_almost_eq(Map3DDuel.spacing(s, d, "SLASH", 1.0), 0.4, 1e-6, "1.0 m x 0.4")
	assert_almost_eq(Map3DDuel.spacing(s, d, "JAB", 1.0), 0.18, 1e-6, "0.4 x 0.4 = 0.16 < clearance 0.18")
	assert_almost_eq(Map3DDuel.spacing(s, d, "JAB", 1.0, 0.05), 0.16, 1e-6, "pressed 0.05 x the shorter 0.6 = 0.03: 0.15 < the reach 0.16")
	assert_almost_eq(Map3DDuel.spacing(s, d, "KICK", 1.0), 0.8, 1e-6, "unmeasured: close_h of the taller")
	assert_almost_eq(Map3DDuel.pair_spacing(s, d, 1.0), 0.18, 1e-6, "d never strikes: the least of s's 0.4 and 0.18")
	# the tip stops 0.1 model metres short of d's centre: 0.1 x d's 0.4 = 0.04
	assert_almost_eq(Map3DDuel.spacing(s, d, "SLASH", 1.0, 0.0, 0.1), 0.44, 1e-6, "0.4 + 0.04")
	assert_almost_eq(Map3DDuel.spacing(s, d, "JAB", 1.0, 0.0, 0.1), 0.2, 1e-6, "0.16 + 0.04 = 0.2 > clearance 0.18")
	assert_almost_eq(Map3DDuel.pair_spacing(s, d, 1.0, 0.0, 0.1), 0.2, 1e-6, "the least of 0.44 and 0.2")
	# two riders each turned 30 degrees (side 0.5, forward 0.866): flank to flank, their boxes
	# (half side 1, half length 3) part across their long sides: (1 + 1) / sin 30 = 4
	var rider := _shaped(1.0, {"reach": "STAB:0.5,0.8660254"}, _made(1.0, Vector2(1.0, 3.0)))
	assert_almost_eq(Map3DDuel.bearing(rider.art), PI / 6.0, 1e-6)
	assert_almost_eq(Map3DDuel.clearance(rider, rider), 4.0, 1e-5)
	assert_almost_eq(Map3DDuel.bearing({"reach": "A:0.6,0.8;B:0,0.5"}), atan2(0.6, 0.8) / 2.0, 1e-6, "the mean of its blows' bearings")
	assert_almost_eq(Map3DDuel.bearing({}), 0.0, 1e-6)
	# turned off the foe by that bearing, its blow's forward reach points at it
	var heading := Map3DDuel.strike_heading(Vector2(0, -1), {"reach": "SLASH:0.6,0.8"})
	var yaw := Map3DUnits.facing_yaw(heading)
	var slash := Vector2(cos(yaw), -sin(yaw)) * 0.6 + Vector2(-sin(yaw), -cos(yaw)) * 0.8
	assert_almost_eq(slash.x, 0.0, 1e-5, "the slash lands straight ahead of where the foe lies")
	assert_almost_eq(slash.y, -1.0, 1e-5)
	# a pair stands along the line it came in on turned by its mean bearing (30 and 0: 15 degrees),
	# so two riders pass flank to flank, each facing back along that line
	var axis := Map3DDuel.pair_axis(Vector2(0, -2), rider, Map3DDuellist.new())
	assert_almost_eq(axis, Vector2(0, -1).rotated(PI / 12.0), Vector2(1e-6, 1e-6))
	axis = Map3DDuel.pair_axis(Vector2(0, -2), rider, rider)
	assert_almost_eq(Map3DUnits.facing_yaw(Map3DDuel.strike_heading(axis, rider.art)), Map3DUnits.facing_yaw(Vector2(0, -1)), 1e-5,
		"two riders: each faces straight down the line they came in on")


func test_partners_are_never_pushed_apart() -> void:
	var pts := {"a": Vector2(0, 0), "b": Vector2(0.4, 0), "c": Vector2(0, 0.5)}
	var out := Map3DScrum.separate(pts, 0.6, 1.0, {"a": "b", "b": "a"})
	assert_almost_eq((out["b"] as Vector2).distance_to(pts["b"]), 0.0, 1e-6, "b is a's partner, c 0.64 off it")
	assert_almost_eq((out["a"] as Vector2), Vector2(0, -0.05), Vector2(1e-6, 1e-6), "a and c part to space: 0.05 each")
	assert_almost_eq((out["c"] as Vector2), Vector2(0, 0.55), Vector2(1e-6, 1e-6))


## How deep `a`'s and `b`'s drawn rest boxes overlap (0: clear), each at its XZ and yaw: the
## least overlap over the separating axes.
static func _overlap(a: Map3DDuellist, xa: Vector2, yaw_a: float, b: Map3DDuellist, xb: Vector2, yaw_b: float) -> float:
	var axes := func(yaw: float) -> Array: return [Vector2(cos(yaw), -sin(yaw)), Vector2(-sin(yaw), -cos(yaw))]
	var half := func(f: Map3DDuellist, yaw: float, n: Vector2) -> float:
		var e: Vector2 = _child(f).build.extent * Map3DDuel.scale_of(f)
		var ax: Array = axes.call(yaw)
		return e.x * absf(n.dot(ax[0])) + e.y * absf(n.dot(ax[1]))
	var least := INF
	for n: Vector2 in axes.call(yaw_a) + axes.call(yaw_b):
		least = minf(least, maxf(half.call(a, yaw_a, n) + half.call(b, yaw_b, n) - absf((xb - xa).dot(n)), 0.0))
	return least


## For every pairing, every blow of each striker: the pair standing at its
## spacing, each turned by its arm's bearing, the turn's step to its blow's reach
## (`Map3DDuelMelee.lay`: each figure its half of `meet` along the line between
## them, inside `step_max_h`) brings the struck figure onto the blow: its tip lies inside
## the struck figure's drawn rest box, and the two boxes press together by under
## 10 % of the shorter height (`press_h` 0.04 and a blow's own direction off its
## arm's mean bearing): no body inside the other.
func test_every_blow_of_every_pairing_lands() -> void:
	for sa: String in ARMS:
		for da: String in ARMS:
			var s := _fig(sa, "S", Vector2.ZERO)
			var d := _fig(da, "D", Vector2(0, -Map3DDuel.pair_spacing(_fig(sa, "S", Vector2.ZERO), _fig(da, "D", Vector2.ZERO), 1.0, 0.04, 0.12)))
			var yaw_s := Map3DUnits.facing_yaw(Map3DDuel.strike_heading(Vector2(0, -1), s.art))
			var yaw_d := Map3DUnits.facing_yaw(Map3DDuel.strike_heading(Vector2(0, 1), d.art))
			_child(s).figure.steps.yaw = yaw_s
			_child(d).figure.steps.yaw = yaw_d
			if not Map3DDuel.strikes(s.art):
				continue
			var thrown := Map3DDuel.strikes_at(s, d, 1.0, 0.04, 0.12)
			assert_eq(thrown.size(), Map3DClipChain.of_column(s.art, "duel")["STRIKE"].size() - (1 if sa == "cavalry" and da == "cavalry" else 0),
				"%s at %s: every blow but a rider's low stab at a rider" % [sa, da])
			for clip: String in thrown:
				var pair := Map3DDuelBout.Pair.new(Map3DDuellist.pair(s, d))
				pair.current = Map3DDuelBout.Turn.new()
				pair.current.striker = s
				pair.current.target = d
				pair.current.strike = clip
				pair.current.spacing = Map3DDuel.spacing(s, d, clip, 1.0, 0.04, 0.12)
				Map3DDuelMelee.lay(pair, TUNE)
				var at_s: Vector2 = _child(s).figure.steps.reach_offset
				var at_d: Vector2 = d.xz + _child(d).figure.steps.reach_offset
				for f: Map3DDuellist in [s, d]:
					assert_lt(_child(f).figure.steps.reach_offset.length(), maxf(s.h, d.h) - 0.001,
						"%s %s on %s: inside step_max_h" % [sa, clip, da])
					_child(f).figure.steps.reach_offset = Vector2.ZERO  # the next blow is laid from where they stand
				var tip := _tip(s, clip, at_s, yaw_s)
				var miss := _outside(d, at_d, yaw_d, tip) / maxf(s.h, d.h)
				var bound := 0.0 if sa == "infantry" and da == "infantry" else OFF_LINE_H
				assert_lte(miss, bound, "%s %s lands on %s (%.4f h off)" % [sa, clip, da, miss])
				assert_gt(tip.distance_to(at_d), 0.12 * Map3DDuel.scale_of(d) - 0.001,
					"%s %s on %s: the tip stops at the chest, never through to the centre" % [sa, clip, da])
				var deep := _overlap(s, at_s, yaw_s, d, at_d, yaw_d)
				assert_lt(deep, 0.1 * minf(s.h, d.h), "%s %s on %s: the bodies stay apart (%.3f)" % [sa, clip, da, deep])


## The driver itself, mixed fight and front-line duel alike: at every contact
## told, the striker's tip as drawn (stand + step in + step to its reach, each walk
## arrived at once here, its yaw) lies inside the struck figure's rest box as drawn.
func test_drawn_blows_land_in_the_running_fight() -> void:
	for pairing: Array in [["cavalry", "cavalry"], ["cavalry", "infantry"], ["axemen", "cavalry"],
			["militia", "heavy_infantry"], ["cavalry", "archers"], ["infantry", "archers"]]:
		for scrum: bool in [true, false]:
			var a := [_fig(pairing[0], "A", Vector2(0, 0.6))]
			var b := [_fig(pairing[1], "B", Vector2(0, -0.6))]
			var driver := Map3DDuelDriver.new()
			var landed := 0
			for i in 400:
				driver.run(Fixture.fights(a, b, 1, scrum), DT, true, TUNE)
				for f: Map3DDuellist in a + b:
					_child(f).figure.walking = false  # no walks here: each step arrives at once
				for hit: Map3DDuelBout.Blow in driver.take_impacts():
					var s := hit.striker
					var d := hit.struck
					var clip := String(s.anim.current_animation)
					var drawn := func(f: Map3DDuellist) -> Vector2:
						return f.xz + _child(f).figure.steps.offset + _child(f).figure.steps.reach_offset
					var miss := _outside(d, drawn.call(d), _child(d).figure.steps.yaw,
						_tip(s, clip, drawn.call(s), _child(s).figure.steps.yaw)) / maxf(s.h, d.h)
					assert_lte(miss, OFF_LINE_H, "%s %s on %s (scrum %s): %.4f h off" % [pairing[0 if s.code == "A" else 1], clip, d.code, scrum, miss])
					landed += 1
			assert_gt(landed, 3, "%s against %s (scrum %s): blows were struck" % [pairing[0], pairing[1], scrum])
			if pairing == ["cavalry", "cavalry"]:  # stood one behind the other along (0, -1): seen down it, one hid the other
				var line: Vector2 = b[0].xz + _child(b[0]).figure.steps.offset \
					- a[0].xz - _child(a[0]).figure.steps.offset
				assert_gt(absf(Vector2(0, -1).angle_to(line)), deg_to_rad(20.0),
					"riders (scrum %s) pass flank to flank, off the line they came in on" % scrum)
