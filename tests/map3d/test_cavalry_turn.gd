extends GutTest
## Map3DHorsePivot on the cavalry's plan. The solver's schedule (step counts,
## partitions, planted hooves) is tested by test_horse_pivot.gd; this holds the cavalry's binding.

const Horse = preload("res://scripts/map3d/map3d_horse_pivot.gd")
const PLAN := "res://assets/3D/units/cavalry/cavalry_pivot_plan.json"
const Math = preload("res://scripts/map3d/map3d_cavalry_pivot_math.gd")
const Shell = preload("res://scripts/map3d/map3d_pivot_provider.gd")

var _model: Node3D
var _sk: Skeleton3D
var _player: AnimationPlayer
var _rest: Dictionary
var _patches: Dictionary
var _stand: Dictionary
var _march: Dictionary


func before_all() -> void:
	_model = load("res://scenes/models/units/cavalry.tscn").instantiate()
	add_child(_model)
	_sk = _model.find_children("*", "Skeleton3D", true, false)[0]
	_player = _model.find_children("*", "AnimationPlayer", true, false)[0]
	var bound: Dictionary = Horse.bind(_player, _sk, PLAN)
	assert_true(bound.ok, String(bound.get("reason", "")))
	_rest = bound.rest
	_patches = bound.patches
	_stand = bound.stand
	_march = Shell.locals(_player, _sk, "MARCH", Horse.load_plan(PLAN).march_phase * _player.get_animation("MARCH").length,
		_rest.bones)


func after_all() -> void:
	_model.free()


func test_the_binding_is_built_once_for_every_figure_of_the_model() -> void:
	assert_true(is_same(Horse.bind(_player, _sk, PLAN), _sk.get_meta(Horse.BOUND)), "a second bind reads it")
	var other: Node3D = load(_model.scene_file_path).instantiate()
	add_child_autofree(other)
	var sk: Skeleton3D = other.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = other.find_children("*", "AnimationPlayer", true, false)[0]
	assert_true(is_same(Horse.bind(player, sk, PLAN), Horse.bind(_player, _sk, PLAN)), "another figure shares it")
	var own: Map3DPivotPose = Horse.solve(_player, _sk, "PIVOT_LEFT", -60000000, 0.4, PLAN)
	assert_eq(Horse.solve(player, sk, "PIVOT_LEFT", -60000000, 0.4, PLAN).pose, own.pose, "and is posed the same")


func _pose(turn: int, phase: float) -> Dictionary:
	var out: Map3DPivotPose = Horse.solve(_player, _sk, "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT", turn, phase, PLAN)
	assert_true(out.ok, "%s %s %s" % [turn, phase, out.reason])
	return out.pose


func test_plan_admits_one_march_phase() -> void:
	var plan: Dictionary = Horse.load_plan(PLAN)
	assert_eq(plan.march_phase, 63.0 / 104.0, "MARCH key 63/104")
	assert_eq(plan.rider_root, "Saddle")
	assert_eq(plan.stand_clip, "MARCH", "the stand is the held MARCH pose, seated")


func test_landmarks_connect_every_leg_chain_exactly() -> void:
	# Map3DCavalryPivot requires each chain bone's head (in its parent's frame) on its parent's tail.
	for hoof: String in Horse.HOOVES:
		var chain: Array = _rest.chains[hoof].bones
		for i: int in range(1, chain.size()):
			var child: Dictionary = Math.bone_named(_rest.bones, chain[i])
			var parent: Dictionary = Math.bone_named(_rest.bones, chain[i - 1])
			assert_almost_eq((child.bind * child.head).distance_to(parent.tail), 0.0, 1e-5, chain[i])
	for bone: Dictionary in _rest.bones:
		assert_ne(bone.head, bone.tail, bone.name)


## At 63/104 of the heavy knight's run the left hind and the right fore stand (the run's only
## two-hooves-down keys are 63-70 and 84-91; at 84-91 both hinds are 0.26-0.56 m up and flexed), and
## the left fore and right hind are up 131 / 124 mm, swinging: they step first and last.
func test_two_hooves_stand_at_the_admitted_phase() -> void:
	var march_g: Dictionary = Math.fk(_rest.bones, _march)
	var down: Array = []
	for hoof: String in Horse.HOOVES:
		if Horse.lowest(march_g, _patches[hoof]) <= Horse.load_plan(PLAN).support_m:
			down.append(hoof)
	assert_eq(down, ["HindHoof.L", "FrontHoof.R"])
	for hoof: String in ["FrontHoof.L", "HindHoof.R"]:
		assert_between(Horse.lowest(march_g, _patches[hoof]), 0.1, 0.15, hoof)


func test_leaves_and_rejoins_march_exactly_and_never_moves_the_root() -> void:
	for turn: int in [1, -1, 90000000, 180000000, -179999999]:
		for phase: float in [0.0, 1.0]:
			var pose: Dictionary = _pose(turn, phase)
			for name: String in _march:
				assert_eq(pose[name], _march[name], "%s %s %s" % [turn, phase, name])
	# The horse's root bone (h_root.x) eases between the held MARCH pose and the stand seated from it:
	# it never yaws or moves sideways, and its height and fore-aft stay between the two: the body's
	# yaw and ground position stay the caller's (Map3DUnitTurn).
	for phase: float in [0.05, 0.2, 0.5, 0.95]:
		var root: Transform3D = _pose(90000000, phase)["h_root.x"]
		assert_almost_eq(root.basis.x, _march["h_root.x"].basis.x, Vector3.ONE * 1e-5, str(phase))
		assert_almost_eq(root.origin.x, _march["h_root.x"].origin.x, 1e-6, str(phase))
		for axis: int in [1, 2]:  # height and the bob's few mm fore-aft stay between MARCH's and the stand's
			var lo: float = minf(_march["h_root.x"].origin[axis], _stand["h_root.x"].origin[axis])
			var hi: float = maxf(_march["h_root.x"].origin[axis], _stand["h_root.x"].origin[axis])
			assert_between(root.origin[axis], lo - 1e-6, hi + 1e-6, "%s axis %d" % [phase, axis])


func test_the_stand_is_seated_on_the_plane() -> void:
	var seated: Dictionary = Math.fk(_rest.bones, _stand)
	for hoof: String in Horse.HOOVES:
		assert_gt(_patches[hoof].size(), 0, hoof)
		assert_almost_eq(Horse.lowest(seated, _patches[hoof]), 0.0, 1e-4, hoof)


func test_every_grid_turn_solves_through_the_turn() -> void:
	# A failure would fall back to the seeked clip.
	var turns: Array[int] = [1, -1, 2000000, -2000000, 45000000, -45000000, 90000000, -90000000,
		135000000, -135000000, 179999999, -179999999, 180000000]
	for turn: int in turns:
		var clip: String = "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT"
		for i: int in 25:
			var out: Map3DPivotPose = Horse.solve(_player, _sk, clip, turn, float(i) / 24.0, PLAN)
			assert_true(out.ok, "%d at %d/24: %s" % [turn, i, out.reason])


func test_a_clip_that_does_not_match_the_turn_is_refused() -> void:
	var out: Map3DPivotPose = Horse.solve(_player, _sk, "PIVOT_LEFT", 90000000, 0.5, PLAN)
	assert_false(out.ok)
	assert_eq(out.pose, {})


func test_a_prepared_turn_refuses_another_turn_and_a_bad_request() -> void:
	var bound: Dictionary = Horse.bind(_player, _sk, PLAN)
	var turn: Dictionary = Horse.prepared(_player, _sk, bound, 90000000)
	var op: Dictionary = turn.op.duplicate()
	op.turn_degrees = 45.0
	assert_false(Horse._Pivot.sample_prepared(turn.kernel, _march, op).ok, "another turn's operation")
	assert_false(Horse.solve(_player, _sk, "PIVOT_RIGHT", 90000000, 1.5, PLAN).ok, "phase out of range")


func test_a_pose_never_depends_on_what_the_figure_showed_before() -> void:
	# MARCH and STANDBY key only some channels: binding and preparing seek them from the rest pose,
	# so a figure first posed from some other pose gets the same pivot as a fresh one.
	var model: Node3D = load("res://scenes/models/units/cavalry.tscn").instantiate()
	add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	Shell.seek(player, sk, "PIVOT_LEFT", 0.3)
	Shell.set_pose(sk, _pose(90000000, 0.5))
	var out: Map3DPivotPose = Horse.solve(player, sk, "PIVOT_RIGHT", 45000000, 1.0 / 12.0, PLAN)
	assert_true(out.ok, out.reason)
	assert_eq(var_to_bytes(out.pose), var_to_bytes(_pose(45000000, 1.0 / 12.0)), "same pose from a foreign start")
	model.free()


## The clips leave out the channels that stand at the rest in all of them (tools/units3d/archer_arp/clip_import.gd):
## a turn that posed such a bone otherwise would leave the horse crooked for the rest of the reign.
func test_a_turn_leaves_no_bone_off_that_the_clips_do_not_bring_back() -> void:
	var march := _player.get_animation("MARCH")
	var driven := {}
	for track in march.get_track_count():
		driven["%d:%s" % [march.track_get_type(track), march.track_get_path(track).get_concatenated_subnames()]] = true
	for turn: int in [60000000, -120000000]:
		for phase: float in [0.2, 0.5, 0.8]:
			_sk.reset_bone_poses()
			Shell.set_pose(_sk, _pose(turn, phase))
			for bone in _sk.get_bone_count():
				var name := _sk.get_bone_name(bone)
				var rest := _sk.get_bone_rest(bone)
				if not driven.has("%d:%s" % [Animation.TYPE_POSITION_3D, name]):
					assert_lt(_sk.get_bone_pose_position(bone).distance_to(rest.origin), 0.001, "%s stands where it hangs" % name)
				if not driven.has("%d:%s" % [Animation.TYPE_ROTATION_3D, name]):
					assert_lt(_sk.get_bone_pose_rotation(bone).angle_to(rest.basis.get_rotation_quaternion()), 0.01, "%s is not turned" % name)
