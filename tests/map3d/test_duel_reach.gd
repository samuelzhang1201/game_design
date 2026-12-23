extends GutTest
## Every blow lands, for every pair of arms, cavalry included (no swinging at
## the air from far apart): two blocks stand a weapon's length apart by their
## blows' measured reach (`army_art.csv` `reach`, Map3DBlock.shape_of), and a
## figure throws only the blows that land from where it stands, so at every
## contact the weapon is inside the struck figure's body. `reach` itself is
## re-measured off the installed clips.

const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Tip := preload("res://tests/map3d/weapon_tip.gd")
const ARMS := ["infantry", "axemen", "heavy_infantry", "militia", "archers", "cavalry"]
const TUNE_DATA := {"steal": 0.15, "double": 0.15, "hit": 0.75, "rest_min": 0.3, "rest_max": 0.9,
	"chain_lo": 0.1, "chain_hi": 0.2, "open_max": 0.0,
	"fall_hold": 2.0, "fall_fade": 1.5, "hitstop": 0.12, "near_m": 1000.0, "at_h": 0.6}
## TUNE_DATA with the game's map3d_animation.csv rows (which clip a step, a halt and a fall play).
var TUNE: Dictionary = TUNE_DATA.merged({"rows": preload("res://tests/suite_data.gd").repo().map3d_animation})
const DT := 0.05
const LANE := 155.0  ## one battle cell to the next, world metres (BattleCells.pitch_m)

var _body: Dictionary = {}  ## arm -> {height_m, extent, box}: the installed model's rest box, as Map3DBattleGroups measures it


func before_all() -> void:
	for arm: String in ARMS:
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child(root)
		var box := Map3DBattleGroups.model_bounds(root)
		_body[arm] = {"height_m": box.size.y, "extent": Vector2(maxf(absf(box.position.x), absf(box.end.x)),
			maxf(absf(box.position.z), absf(box.end.z))), "box": box}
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
	# a pair stands along the line it came in on turned by its mean bearing (30 and 0: 15 degrees),
	# so two riders pass flank to flank, each facing back along that line
	var axis := Map3DDuel.pair_axis(Vector2(0, -2), rider, Map3DDuellist.new())
	assert_almost_eq(axis, Vector2(0, -1).rotated(PI / 12.0), Vector2(1e-6, 1e-6))
	axis = Map3DDuel.pair_axis(Vector2(0, -2), rider, rider)
	assert_almost_eq(axis, Vector2(0, -1).rotated(PI / 6.0), Vector2(1e-6, 1e-6), "two riders: the whole bearing")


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


## The front rank of a block of `arm` in the cell at `at`, looking `yaw`, drawn at a miniature's
## scale (`K` world metres to its model metre), closed on the block a lane before it.
const K := {"infantry": 25.84, "axemen": 25.84, "heavy_infantry": 25.84, "militia": 25.84, "archers": 25.72, "cavalry": 18.19}
func _front(arm: String, code: String, at: Vector2, yaw: float) -> Array[Map3DDuellist]:
	var repo := SuiteData.repo()
	var k: float = K[arm]
	var b := Map3DPieceBuild.new()
	b.bounds_model = _body[arm]["box"]
	b.pitch = Vector2(1.2, 1.2)
	var shape := Map3DBlock.shape_of(repo, b, _art(arm), k, LANE, 0.0, true)
	var face := Vector2(-sin(yaw), -cos(yaw))
	var out: Array[Map3DDuellist] = []
	for slot in 4:
		var spot := Map3DBlock.spot(shape, Map3DBlock.place_of(repo, "", slot))
		var f := _fig(arm, code, at + Vector2(-face.y, face.x) * spot.x + face * spot.y, _body[arm]["height_m"] * k)
		f.slot = slot
		f.key = "%s:%d" % [code, slot]
		f.yaw = yaw
		out.append(f)
	return out


## Two blocks of every pairing of arms in cells that face each other: no man's body in another's,
## a blow that lands stops in the chest, and all four files of an arm that duels fight.
func test_two_closed_blocks_of_any_arms_stand_a_weapons_length_apart() -> void:
	for sa: String in ARMS:
		for da: String in ARMS:
			var a := _front(sa, "A", Vector2.ZERO, 0.0)
			var b := _front(da, "B", Vector2(0, -LANE), PI)
			var landed := 0
			for s in a:
				for d in b:
					assert_lt(_overlap(s, s.xz, s.yaw, d, d.xz, d.yaw), 0.001, "%s in %s" % [sa, da])
					for clip: String in Map3DDuel.strikes_from(s, d):
						landed += 1
						var tip := _tip(s, clip, s.xz, s.yaw)
						assert_almost_eq(_outside(d, d.xz, d.yaw, tip), 0.0, 0.001, "%s %s lands on %s" % [sa, clip, da])
						assert_gt((d.xz - tip).dot(Vector2(0, -1)), -0.15 * Map3DDuel.scale_of(d),
							"%s %s on %s: in his chest, never out behind him" % [sa, clip, da])
			if not Map3DDuel.strikes(_art(sa)) and not Map3DDuel.strikes(_art(da)):
				continue
			var pairs := Map3DDuelPairing.pair_up(Fixture.fights(a, b), {})
			assert_eq(pairs.size(), 4, "%s against %s: all four files fight (%d blows land)" % [sa, da, landed])


## The driver itself: at every contact told, the striker's tip as drawn lies inside the struck
## figure's rest box as drawn.
func test_drawn_blows_land_in_the_running_fight() -> void:
	for pairing: Array in [["cavalry", "cavalry"], ["cavalry", "infantry"], ["axemen", "cavalry"],
			["militia", "heavy_infantry"], ["cavalry", "archers"], ["infantry", "archers"]]:
		var a := _front(pairing[0], "A", Vector2.ZERO, 0.0)
		var b := _front(pairing[1], "B", Vector2(0, -LANE), PI)
		var driver := Map3DDuelDriver.new()
		var landed := 0
		for i in 400:
			driver.run(Fixture.fights(a, b), DT, true, TUNE)
			for hit: Map3DDuelBout.Blow in driver.take_impacts():
				var s := hit.striker
				var d := hit.struck
				var clip := String(s.anim.current_animation)
				var miss := _outside(d, d.xz, d.yaw, _tip(s, clip, s.xz, s.yaw))
				assert_almost_eq(miss, 0.0, 0.001, "%s %s on %s" % [pairing[0 if s.code == "A" else 1], clip, d.code])
				landed += 1
		assert_gt(landed, 12, "%s against %s: blows were struck" % pairing)
