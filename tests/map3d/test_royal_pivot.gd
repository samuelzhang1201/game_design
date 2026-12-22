extends GutTest
## Map3DRoyalPivot: the royal pivot for any turn, leaving and rejoining MARCH (LOCO-ROY-PROVIDER).

const Provider = preload("res://scripts/map3d/map3d_royal_pivot.gd")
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
	_model = load("res://scenes/models/units/royal.tscn").instantiate()
	add_child(_model)
	_sk = _model.find_children("*", "Skeleton3D", true, false)[0]
	_player = _model.find_children("*", "AnimationPlayer", true, false)[0]
	var bound: Dictionary = Provider.bind(_player, _sk)
	_rest = bound.rest
	_patches = bound.patches
	_stand = bound.stand
	# As the provider seeks it: from the rest pose after a PIVOT clip (MARCH lacks some constant tracks).
	_sk.reset_bone_poses()
	Shell.seek(_player, _sk, "PIVOT_RIGHT", 0.0)
	_march = _native("MARCH", Provider.plan().march_phase)


func after_all() -> void:
	_model.free()


func test_the_binding_is_built_once_for_every_figure_of_the_model() -> void:
	assert_true(is_same(Provider.bind(_player, _sk), _sk.get_meta(Provider.BOUND)), "a second bind reads it")
	var other: Node3D = load(_model.scene_file_path).instantiate()
	add_child_autofree(other)
	var sk: Skeleton3D = other.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = other.find_children("*", "AnimationPlayer", true, false)[0]
	assert_true(is_same(Provider.bind(player, sk), Provider.bind(_player, _sk)), "another figure shares it")
	var own: Dictionary = Provider.solve(_player, _sk, "PIVOT_LEFT", -60000000, 0.4)
	assert_eq(Provider.solve(player, sk, "PIVOT_LEFT", -60000000, 0.4).pose, own.pose, "and is posed the same")


func _native(clip: String, phase: float) -> Dictionary:
	return Shell.locals(_player, _sk, clip, phase * _player.get_animation(clip).length, _rest.bones)


func _pose(turn: int, phase: float) -> Dictionary:
	var out: Dictionary = Provider.solve(_player, _sk, "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT", turn, phase)
	assert_true(out.ok, "%s %s %s" % [turn, phase, out.reason])
	return out.pose


## A hoof frame in the world the kernel draws: the body yawed by turn x phase (positive = RIGHT).
func _world(turn: int, phase: float, hoof: String) -> Transform3D:
	var yaw: Transform3D = Transform3D(Basis(Provider.TURN_AXIS, deg_to_rad(float(turn) / 1e6) * phase), Vector3.ZERO)
	return yaw * Math.fk(_rest.bones, _pose(turn, phase))[hoof]


func test_plan_admits_one_march_phase() -> void:
	var plan: Dictionary = Provider.plan()
	assert_eq(plan.march_phase, 0.4375, "MARCH key 7/16")
	assert_eq(plan.step_deg, 15.0)
	assert_eq(plan.support_m, 0.003)
	assert_eq(plan.blend, 0.25)
	assert_eq(plan.rider_root, "Saddle")


func test_only_the_rider_eases_over_the_long_blend() -> void:
	var rider: Dictionary = Provider.riders(_rest, "Saddle")
	for name: String in ["R_Hips", "R_Chest", "R_Hand.R", "Sword", "head", "R_Foot.L"]:
		assert_true(rider.has(name), name)
	for name: String in ["Saddle", "Spine1", "Chest", "FrontForearm.R", "Neck1", "head_h", "Pelvis"]:
		assert_false(rider.has(name), name)
	# A 90 degree turn has 6 steps: past phase 1/6 the horse is the stand (bar the hoof chains the
	# kernel solves); the rider is still easing until 0.25.
	var pose: Dictionary = _pose(90000000, 0.2)
	assert_eq(pose["Neck1"], _stand["Neck1"])
	assert_ne(pose["R_Chest"], _stand["R_Chest"])
	assert_eq(_pose(90000000, 0.3)["R_Chest"], _stand["R_Chest"])


func test_the_rekeyed_march_survives_the_import() -> void:
	# LOCO-ROY-MARCH re-keys the hoof chains at 64 intervals; royal.glb.import's animation/fps 120 keeps
	# them (at 30, Godot re-bakes MARCH back to the shipped 17 keys and the hooves slide again).
	var march: Animation = _player.get_animation("MARCH")
	var counted: int = 0
	for t: int in march.get_track_count():
		var bone: String = str(march.track_get_path(t)).get_slice(":", 1)
		for hoof: String in Provider.HOOVES:
			if march.track_get_type(t) == Animation.TYPE_ROTATION_3D and _rest.chains[hoof].bones.has(bone):
				assert_gt(march.track_get_key_count(t), 17, bone)
				counted += 1
	assert_eq(counted, 18, "every hoof-chain bone's rotation track")


func test_leaves_and_rejoins_march_exactly() -> void:
	# The seams MARCH(7/16) -> pivot(0) and pivot(1) -> MARCH(7/16) are exact,
	# and the root is never moved (the figure's yaw stays the caller's, Map3DUnitTurn).
	for turn: int in [1, -1, 90000000, 180000000, -179999999]:
		for phase: float in [0.0, 1.0]:
			var pose: Dictionary = _pose(turn, phase)
			for name: String in _march:
				assert_eq(pose[name], _march[name], "%s %s %s" % [turn, phase, name])
	# The solver never moves the root: MARCH and STANDBY key it alike, so every eased phase keeps it.
	assert_eq(_march["root"], _stand["root"])
	for phase: float in [0.05, 0.2, 0.5, 0.95]:
		assert_eq(_pose(90000000, phase)["root"], _stand["root"], str(phase))


func test_step_count_follows_the_turn() -> void:
	# ceil(|turn| / 15 degrees), at least two (a first and a last step).
	for pair: Array in [[1e-6, 2], [15.0, 2], [30.0, 2], [30.000001, 3], [90.0, 6], [-180.0, 12]]:
		assert_eq(Provider.steps_for(pair[0], Provider.plan()), pair[1], str(pair))
		var contacts: Dictionary = Provider.contacts_for(Math.fk(_rest.bones, _march),
			Math.fk(_rest.bones, _stand), _patches, pair[0], Provider.plan())
		var swings: int = 0
		for segment: Dictionary in contacts["FrontHoof.L"].segments:
			swings += 1 if segment.mode == "swing" else 0
		assert_eq(swings, 2 * int(pair[1]), str(pair))


func test_three_hooves_are_down_at_the_admitted_phase() -> void:
	var march_g: Dictionary = Math.fk(_rest.bones, _march)
	var down: Array = []
	for hoof: String in Provider.HOOVES:
		if Provider.lowest(march_g, _patches[hoof]) <= Provider.plan().support_m:
			down.append(hoof)
	assert_eq(down, ["FrontHoof.L", "FrontHoof.R", "HindHoof.R"])


func test_planted_hoof_holds_the_ground_while_the_body_turns() -> void:
	# A right half turn: 12 steps of 1/12. In the first step the airborne left hind leads,
	# so the right hind (planted at 7/16) is fourth: it stands on its MARCH frame to 3/48.
	var turn: int = 180000000
	var hoof: String = "HindHoof.R"
	var anchor: Vector3 = Math.fk(_rest.bones, _march)[hoof].origin
	for phase: float in [0.0, 0.02, 0.04, 0.06]:
		assert_lt(_world(turn, phase, hoof).origin.distance_to(anchor), 1e-4, str(phase))
	# It lands at 4/48 on the stand turned by 15 degrees and stands there until 7/48.
	var stand_g: Dictionary = Math.fk(_rest.bones, _stand)
	var landed: Vector3 = (Transform3D(Basis(Provider.TURN_AXIS, deg_to_rad(15.0)), Vector3.ZERO) * stand_g[hoof]).origin
	for phase: float in [4.0 / 48.0, 5.0 / 48.0, 6.5 / 48.0]:
		assert_lt(_world(turn, phase, hoof).origin.distance_to(landed), 1e-4, str(phase))


func test_airborne_hoof_never_hangs() -> void:
	# The left hind is up at 7/16: it swings from phase 0 and its last swing ends at phase 1.
	var contacts: Dictionary = Provider.contacts_for(Math.fk(_rest.bones, _march),
		Math.fk(_rest.bones, _stand), _patches, 90.0, Provider.plan())
	var segments: Array = contacts["HindHoof.L"].segments
	assert_eq(segments[0].mode, "swing")
	assert_eq(segments[0].start, 0.0)
	assert_eq(segments[-1].mode, "swing")
	assert_eq(segments[-1].end, 1.0)


func test_the_stand_is_seated_on_the_plane() -> void:
	# STANDBY(0) stands 0-5 mm up; every seated hoof's lowest patch vertex is on y = 0.
	var raw: Dictionary = Math.fk(_rest.bones, _native("STANDBY", 0.0))
	var seated: Dictionary = Math.fk(_rest.bones, _stand)
	var lifted: float = 0.0
	for hoof: String in Provider.HOOVES:
		assert_gt(_patches[hoof].size(), 0, hoof)
		lifted = maxf(lifted, Provider.lowest(raw, _patches[hoof]))
		assert_almost_eq(Provider.lowest(seated, _patches[hoof]), 0.0, 1e-4, hoof)
	assert_gt(lifted, 0.002, "the native stand is above the plane")


func test_bad_requests_return_no_pose() -> void:
	for args: Array in [[0.5, 0], [1.5, 1], [-0.1, 1]]:
		var out: Dictionary = Provider.sample(_rest, args[0], args[1], _march, _stand, _patches, Provider.plan())
		assert_false(out.ok)
		assert_eq(out.locals, {})


func test_every_grid_turn_solves_through_the_turn() -> void:
	# A failure would fall back to the seeked clip.
	var turns: Array[int] = [1, -1, 2000000, -2000000, 45000000, -45000000, 90000000, -90000000,
		135000000, -135000000, 179999999, -179999999, 180000000]
	for turn: int in turns:
		var clip: String = "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT"
		for i: int in 25:
			var out: Dictionary = Provider.solve(_player, _sk, clip, turn, float(i) / 24.0)
			assert_true(out.ok, "%d at %d/24: %s" % [turn, i, out.reason])


func test_contact_schedules_partition_the_operation() -> void:
	# Every step count: segments start at 0, end at exactly 1 and abut with no gap or overlap.
	var march_g: Dictionary = Math.fk(_rest.bones, _march)
	var stand_g: Dictionary = Math.fk(_rest.bones, _stand)
	for steps: int in range(2, 13):
		var contacts: Dictionary = Provider.contacts_for(march_g, stand_g, _patches, 15.0 * steps, Provider.plan())
		for hoof: String in Provider.HOOVES:
			var segments: Array = contacts[hoof].segments
			assert_eq(segments[0].start, 0.0)
			assert_eq(segments[-1].end, 1.0, "%d %s" % [steps, hoof])
			for k: int in range(1, segments.size()):
				assert_eq(segments[k].start, segments[k - 1].end, "%d %s %d" % [steps, hoof, k])
				assert_eq(segments[k].from, segments[k - 1].to)


func test_a_clip_that_does_not_match_the_turn_is_refused() -> void:
	var out: Dictionary = Provider.solve(_player, _sk, "PIVOT_LEFT", 90000000, 0.5)
	assert_false(out.ok)
	assert_eq(out.pose, {})


func test_the_cached_solve_is_the_uncached_sample_bit_for_bit() -> void:
	# solve() keeps the MARCH pose, riders and contact plan per figure and turn; sample() derives them
	# again. The MARCH pose is the one seeked from the rest pose after the turn's PIVOT clip (the
	# import drops MARCH's constant Saddle, Sword and Chest tracks), whatever the figure showed before.
	for turn: int in [37000000, -101000000, 3, -179999998]:  # off the turn grid: cache misses
		var clip: String = "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT"
		_sk.reset_bone_poses()
		Shell.seek(_player, _sk, clip, 0.0)
		var march: Dictionary = _native("MARCH", Provider.plan().march_phase)
		for phase: float in [0.0, 0.13, 0.5, 0.871, 1.0]:
			Shell.seek(_player, _sk, "ATTACK", 0.3)
			Shell.set_pose(_sk, _stand)
			var cached: Dictionary = _pose(turn, phase)
			var plain: Dictionary = Provider.sample(_rest, phase, turn, march, _stand, _patches, Provider.plan())
			assert_true(plain.ok)
			assert_eq(cached, plain.locals, "%d at %s" % [turn, phase])
	# A figure bound and first turned after another pose solves the same pose.
	var other: Node3D = load("res://scenes/models/units/royal.tscn").instantiate()
	add_child(other)
	var sk: Skeleton3D = other.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = other.find_children("*", "AnimationPlayer", true, false)[0]
	Shell.seek(player, sk, "ATTACK", 0.3)
	Shell.set_pose(sk, _pose(90000000, 0.4))
	var out: Dictionary = Provider.solve(player, sk, "PIVOT_RIGHT", 90000000, 0.4)
	assert_eq(out.pose, _pose(90000000, 0.4))
	other.free()
