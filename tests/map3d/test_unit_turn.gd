extends GutTest
## Map3DUnitTurn (owner 2026-12-01: 必须有转弯的动作): a walking piece wheels round its road's
## corners, a standing one steps its turn through its arm's certified pivot provider.

const SuiteData := preload("res://tests/suite_data.gd")
const ARMS := ["infantry", "heavy_infantry", "axemen", "militia", "archers", "cavalry", "royal", "artillery"]

var _repo: DataRepository


func before_all() -> void:
	_repo = SuiteData.repo()


func _piece(arm: String) -> Dictionary:
	var model := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
	add_child_autofree(model)
	return {"model": arm, "node": model, "anims": [Map3DUnits.find_anim(model)], "action": "STANDBY"}


func _locals(anim: AnimationPlayer) -> Array:
	var skeleton := Map3DCandidateGait._skeleton(anim)
	return range(skeleton.get_bone_count()).map(func(b: int) -> Transform3D: return skeleton.get_bone_pose(b))


## An L road: 100 m east, then 100 m south. Hand-computed: the heading spans `reach` either side.
func test_walk_heading_wheels_round_a_corner() -> void:
	var day := {"from": Vector2.ZERO, "via": PackedVector2Array([Vector2(100, 0)]), "to": Vector2(100, 100), "s0": 0.0}
	# share 0.25 = 50 m along: 40..60 m, all on the first leg -> east
	assert_almost_eq(Map3DUnitTurn.walk_heading(day, 0.25, 10.0), Vector2(1, 0), Vector2.ONE * 1e-5)
	# share 0.5 = at the corner: (90,0) -> (100,10), half way round -> (1,1)/sqrt2
	assert_almost_eq(Map3DUnitTurn.walk_heading(day, 0.5, 10.0), Vector2(1, 1).normalized(), Vector2.ONE * 1e-5)
	# share 0.475 = 95 m: (85,0) -> (100,5): (15,5)/|..| — still turning, not yet half
	assert_almost_eq(Map3DUnitTurn.walk_heading(day, 0.475, 10.0), Vector2(15, 5).normalized(), Vector2.ONE * 1e-5)
	# past it: south
	assert_almost_eq(Map3DUnitTurn.walk_heading(day, 0.75, 10.0), Vector2(0, 1), Vector2.ONE * 1e-5)
	assert_eq(Map3DUnitTurn.walk_heading({"from": Vector2.ONE, "to": Vector2.ONE, "s0": 0.0}, 0.5, 10.0), Vector2.ZERO)


func test_every_arm_steps_a_standing_turn() -> void:
	for arm: String in ARMS:
		var piece := _piece(arm)
		var anim: AnimationPlayer = piece["anims"][0]
		var standing := _locals(anim)
		var s := minf(Map3DUnitTurn._clip_s(piece, "PIVOT_LEFT"), _repo.bal("map3d_unit_pivot_max_s"))
		assert_gt(s, 0.0, "%s has a PIVOT clip" % arm)
		# a quarter turn left (+90 deg yaw): half way through, half way round, and the figure is posed
		var yaw := Map3DUnitTurn.pivot(_repo, piece, 0.0, PI / 2, s * 0.5, 0.0)
		assert_true(Map3DUnitTurn.turning(piece), "%s is stepping" % arm)
		assert_almost_eq(yaw, PI / 4, 1e-4, "%s turns with its step" % arm)
		assert_eq(int(piece["turn"]["udeg"]), -90000000, "%s: a left turn is a negative pack turn" % arm)
		assert_eq(piece["turn"]["clip"], "PIVOT_LEFT")
		assert_ne(_locals(anim), standing, "%s's figure is posed by its provider, not just turned" % arm)
		yaw = Map3DUnitTurn.pivot(_repo, piece, yaw, PI / 2, s, 0.0)
		assert_almost_eq(yaw, PI / 2, 1e-4, "%s ends on its new way" % arm)
		assert_false(Map3DUnitTurn.turning(piece), "%s's step is over" % arm)
		assert_eq(piece["action"], "", "%s replays its clip" % arm)


func test_a_right_turn_plays_pivot_right_and_a_small_one_just_turns() -> void:
	var piece := _piece("infantry")
	Map3DUnitTurn.pivot(_repo, piece, 0.0, -PI / 2, 0.1, 0.0)
	assert_eq(piece["turn"]["clip"], "PIVOT_RIGHT")
	assert_eq(int(piece["turn"]["udeg"]), 90000000)
	Map3DUnitTurn.stop(piece)
	var small := deg_to_rad(_repo.bal("map3d_unit_pivot_min_deg") - 5.0)
	assert_almost_eq(Map3DUnitTurn.pivot(_repo, piece, 0.0, small, 1.0, deg_to_rad(2.0)), deg_to_rad(2.0), 1e-5)
	assert_false(Map3DUnitTurn.turning(piece))
	var none := {"model": "fleet", "anims": piece["anims"]}  # no locomotion policy: it turns at the rate
	assert_almost_eq(Map3DUnitTurn.pivot(_repo, none, 0.0, PI / 2, 1.0, 0.5), 0.5, 1e-5)
	assert_false(Map3DUnitTurn.turning(none))


## Owner 2026-12-05 (the debugger's error flood): a left turn that rounds to 180 degrees is a
## -180 degree pack turn, outside every provider's (-180, 180] domain; it is posed as 179.
func test_an_about_turn_is_posed_by_the_provider() -> void:
	for arm: String in ARMS:
		var piece := _piece(arm)
		var s := minf(Map3DUnitTurn._clip_s(piece, "PIVOT_LEFT"), _repo.bal("map3d_unit_pivot_max_s"))
		var yaw := Map3DUnitTurn.pivot(_repo, piece, 0.0, deg_to_rad(179.8), s * 0.5, 0.0)
		assert_almost_eq(yaw, deg_to_rad(90.0), 1e-4, "%s is half way round its whole-degree turn" % arm)
		var udeg := int(piece["turn"]["udeg"])
		assert_true(udeg > -180000000 and udeg <= 180000000, "%s: the turn is inside the provider's domain" % arm)
		var solved: Array = Map3DUnitTurn._solved.keys().filter(func(k: Array) -> bool: return k[0] == arm and k[2] == udeg)
		assert_false(solved.is_empty(), "%s solved its about-turn" % arm)
		for key: Array in solved:
			assert_true(Map3DUnitTurn._solved[key].ok, "%s about-turn at phase %s" % [arm, key[3]])


## A piece off screen has its players stopped (Map3DUnits.show_piece): a seek poses nothing, the
## provider would read a stale skeleton and fail. It turns at the plain rate and solves nothing.
func test_a_piece_off_screen_turns_without_the_provider() -> void:
	var piece := _piece("infantry")
	Map3DUnits.show_piece(piece, true, false)
	var before := Map3DUnitTurn._solved.size()
	var yaw := Map3DUnitTurn.pivot(_repo, piece, 0.0, deg_to_rad(63.0), 1.0, deg_to_rad(10.0))
	assert_almost_eq(yaw, deg_to_rad(10.0), 1e-5, "it turns at the plain rate")
	assert_false(Map3DUnitTurn.turning(piece), "no stepped turn off screen")
	assert_eq(Map3DUnitTurn._solved.size(), before, "nothing was solved")
	# one stepping as it leaves the screen ends its step where it stands
	Map3DUnits.show_piece(piece, true, true)
	yaw = Map3DUnitTurn.pivot(_repo, piece, 0.0, PI / 2, 0.5, deg_to_rad(10.0))
	assert_true(Map3DUnitTurn.turning(piece))
	Map3DUnits.show_piece(piece, true, false)
	Map3DUnitTurn.pivot(_repo, piece, yaw, PI / 2, 0.1, deg_to_rad(10.0))
	assert_false(Map3DUnitTurn.turning(piece), "the step ends off screen")


## The gun crew turns by its model's own pivot clips (army_art.csv `pivot` `own`; its certificate is
## the stand-in infantry's), scaled to the turn. Hand-computed: a wheel standing x m off the axis the
## piece turns about, its axle r m up, rolls x * turn / r; the installed gun's fore wheels stand
## 0.446 m out on 0.158 m, so the first half of a 90 degree turn (45 degrees) rolls each
## 0.446 * 0.7854 / 0.158 = 2.22 rad, the same half of a 45 degree turn half of that, and the
## left pair rolls against the right.
func test_the_gun_crews_own_pivot_is_scaled_to_the_turn() -> void:
	assert_eq(String(_repo.army_art["artillery"].get("pivot", "")), "own")
	assert_eq(String(_repo.army_art["infantry"].get("pivot", "")), "", "every other arm keeps its certified provider")
	var piece := _piece("artillery")
	var anim: AnimationPlayer = piece["anims"][0]
	var skeleton := Map3DCandidateGait._skeleton(anim)
	var rest := func(bone: String) -> Transform3D: return skeleton.get_bone_global_rest(skeleton.find_bone(bone))
	var out := absf((rest.call("wheel_F.l") as Transform3D).origin.x)
	var up := (rest.call("wheel_F.l") as Transform3D).origin.y
	assert_almost_eq(out, 0.446, 0.002)
	assert_almost_eq(up, 0.158, 0.002)
	var first: Dictionary = Map3DOwnPivot.solve(anim, skeleton, "PIVOT_RIGHT", 90000000, 0.0).pose
	var rolled := func(pose: Dictionary, bone: String) -> float:
		return (first[bone] as Transform3D).basis.get_rotation_quaternion().angle_to((pose[bone] as Transform3D).basis.get_rotation_quaternion())
	var quarter: Dictionary = Map3DOwnPivot.solve(anim, skeleton, "PIVOT_RIGHT", 90000000, 0.5)
	assert_true(quarter.ok)
	assert_almost_eq(rolled.call(quarter.pose, "wheel_F.l"), out * (PI / 4) / up, 0.01, "half of a quarter turn: 2.22 rad")
	assert_almost_eq(rolled.call(quarter.pose, "wheel_F.r"), out * (PI / 4) / up, 0.01, "the right wheel as far")
	var apart := ((quarter.pose["wheel_F.l"] as Transform3D).basis.inverse() * (first["wheel_F.l"] as Transform3D).basis).get_rotation_quaternion().get_axis() \
		.dot(((quarter.pose["wheel_F.r"] as Transform3D).basis.inverse() * (first["wheel_F.r"] as Transform3D).basis).get_rotation_quaternion().get_axis())
	var same_side := (first["wheel_F.l"] as Transform3D).basis.y.dot((first["wheel_F.r"] as Transform3D).basis.y)
	assert_lt(apart * same_side, 0.0, "the left pair rolls against the right")
	var eighth: Dictionary = Map3DOwnPivot.solve(anim, skeleton, "PIVOT_RIGHT", 45000000, 0.5).pose
	assert_almost_eq(rolled.call(eighth, "wheel_F.l"), out * (PI / 8) / up, 0.01, "half of an eighth turn: 1.11 rad")
	# the gunner: half the turn, half the way from the clip's first pose (his hips' place)
	var hips := "c_root_master.x" if skeleton.find_bone("c_root_master.x") >= 0 else "root.x"
	var full := (quarter.pose[hips] as Transform3D).origin - (first[hips] as Transform3D).origin
	var half := (eighth[hips] as Transform3D).origin - (first[hips] as Transform3D).origin
	assert_gt(full.length(), 0.01, "he moves in the turn")
	assert_almost_eq(half, full * 0.5, Vector3.ONE * 1e-4, "half as far in half the turn")
	# an about-turn: the body as authored, the wheels twice round
	var about: Dictionary = Map3DOwnPivot.solve(anim, skeleton, "PIVOT_RIGHT", 180000000, 0.25).pose
	assert_almost_eq(rolled.call(about, "wheel_F.l"), out * (PI / 4) / up, 0.01, "a quarter of 180 degrees is 45 again")
	assert_false(Map3DOwnPivot.solve(anim, skeleton, "PIVOT_NONE", 90000000, 0.5).ok, "no clip, no pose")
