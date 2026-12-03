extends GutTest
## Map3DUnitTurn (owner 2026-12-01: 必须有转弯的动作): a walking piece wheels round its road's
## corners, a standing one steps its turn through its arm's certified pivot provider.

const SuiteData := preload("res://tests/suite_data.gd")
const ARMS := ["infantry", "heavy_infantry", "axemen", "militia", "archers", "cavalry", "royal"]

var _repo: DataRepository


func before_all() -> void:
	_repo = SuiteData.repo()


func _piece(arm: String) -> Dictionary:
	var model := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
	add_child_autofree(model)
	return {"model": arm, "node": model, "anims": [Map3DUnits.find_anim(model)], "action": "STANDBY"}


func _locals(anim: AnimationPlayer) -> Array:
	var skeleton := Map3DLocomotionPolicy.skeleton(anim)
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
