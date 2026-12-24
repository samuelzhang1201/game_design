extends GutTest
## Map3DFootPivot: a foot figure's pivot for any turn, on every arm's own plan.

const Loco = preload("res://scripts/map3d/map3d_foot_pivot.gd")
const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
const ARMS: Array[String] = ["infantry", "archers", "axemen", "heavy_infantry", "militia"]

var _model: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _plan: String


func before_each() -> void:
	_stand_up("infantry")


## The figure of `arm`, its player, skeleton and plan, in place of the one before.
func _stand_up(arm: String) -> void:
	_model = (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
	add_child_autofree(_model)
	_player = _model.find_children("*", "AnimationPlayer", true, false)[0]
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0]
	_plan = "res://assets/3D/units/%s/%s_pivot_plan.json" % [arm, arm]


func _clip_globals(clip: String, phase: float) -> Array[Transform3D]:
	Provider.seek(_player, _skeleton, clip, phase * _player.get_animation(clip).length)
	var out: Array[Transform3D] = []
	for bone: int in _skeleton.get_bone_count():
		out.append(_skeleton.get_bone_global_pose(bone))
	return out


func _solved_globals(clip: String, turn: int, phase: float) -> Array[Transform3D]:
	var result := Loco.solve(_player, _skeleton, clip, turn, phase, _plan)
	assert_true(result.ok, "%s %d @%s: %s" % [clip, turn, phase, result.reason])
	Provider.set_pose(_skeleton, result.pose)
	var out: Array[Transform3D] = []
	for bone: int in _skeleton.get_bone_count():
		out.append(_skeleton.get_bone_global_pose(bone))
	return out


func _max_joint_m(a: Array[Transform3D], b: Array[Transform3D]) -> float:
	var worst := 0.0
	for i: int in a.size():
		worst = maxf(worst, (a[i].origin - b[i].origin).length())
	return worst


func test_contact_plan_partitions_the_pivot() -> void:
	var legs := Loco.expand(Loco.load_plan(_plan), 45000000)
	assert_eq(legs.size(), 2)
	for hip: String in legs:
		var intervals := legs[hip].intervals
		assert_eq(intervals[0].t0, 0.0, hip)
		assert_eq(intervals[-1].t1, 1.0, hip)
		for i: int in range(1, intervals.size()):
			assert_eq(intervals[i].t0, intervals[i - 1].t1, "%s gap at %d" % [hip, i])


func test_a_plan_file_that_lacks_a_value_is_refused_by_name() -> void:
	# Otherwise the arm's first turn stops on a script error that does not say which file or value.
	var file := FileAccess.get_file_as_string(_plan)
	for row: Array in [["plan", "march_phase"], ["bone", "local"], ["rest leg", "pole"], ["leg", "toe_bind"], ["swing", "future"]]:
		var raw: Dictionary = JSON.parse_string(file)
		(({"plan": raw, "bone": raw.rest.bones[1], "rest leg": raw.rest.legs[1], "leg": raw.legs[1],
			"swing": raw.legs[1].swings[0]} as Dictionary)[row[0]] as Dictionary).erase(row[1])
		var plan := Loco.read_plan(raw)
		assert_eq(plan.error, "the plan's %s has no %s" % row)
		assert_eq(Loco.prepared(plan, _player, _skeleton, "PIVOT_RIGHT", 90000000).error, plan.error, "no turn is made on it")
	assert_eq(Loco.read_plan(JSON.parse_string(file)).error, "")


func test_ninety_degrees_reproduces_the_installed_clips() -> void:
	# The clips are each plan's +/-90 solve: re-solving them changes no joint (float noise only).
	for arm: String in ARMS:
		_stand_up(arm)
		for row: Array in [["PIVOT_RIGHT", 90000000], ["PIVOT_LEFT", -90000000]]:
			for phase: float in [0.0, 0.2, 0.55, 0.9, 1.0]:
				var clip := _clip_globals(row[0], phase)
				assert_lt(_max_joint_m(_solved_globals(row[0], row[1], phase), clip), 0.001, "%s %s @%s" % [arm, row[0], phase])


func test_every_grid_turn_solves_and_keeps_the_march_endpoints() -> void:
	for arm: String in ARMS:
		_stand_up(arm)
		for turn: int in [1, -1, 45000000, -2000000, 179999999, -179999999, 180000000]:
			var clip := "PIVOT_RIGHT" if turn > 0 else "PIVOT_LEFT"
			for phase: float in [0.0, 1.0]:
				var native := _clip_globals(clip, phase)
				assert_lt(_max_joint_m(_solved_globals(clip, turn, phase), native), 0.001, "%s endpoint %d @%s" % [arm, turn, phase])
			_solved_globals(clip, turn, 0.5)


func test_a_small_turn_holds_the_body_above_the_legs() -> void:
	# Near zero turn the clip's MARCH arm swing is scaled out: the head stays at its entry place.
	var head := _skeleton.find_bone("head")
	var entry := _clip_globals("PIVOT_RIGHT", 0.0)[head].origin
	var clip := _clip_globals("PIVOT_RIGHT", 0.5)[head].origin
	var held := _solved_globals("PIVOT_RIGHT", 1, 0.5)[head].origin
	assert_gt(clip.distance_to(entry), 0.01, "the 90-degree clip swings the upper body")
	assert_lt(held.distance_to(entry), 0.001, "a 1 microdegree turn holds it")
	var half := _solved_globals("PIVOT_RIGHT", 45000000, 0.5)[head].origin
	assert_almost_eq(half.distance_to(entry), 0.5 * clip.distance_to(entry), 0.25 * clip.distance_to(entry),
		"45 degrees carries about half the swing")


func test_the_skirt_keeps_the_clip_at_every_turn() -> void:
	_stand_up("militia")
	# The skirt's keys were made for the held legs: a small turn eases the arms toward the entry
	# pose, never the skirt (a leg would cut it).
	var skirt := _skeleton.find_bone("skirt_00_a")
	var arm := _skeleton.find_bone("arm_stretch.r")
	assert_gt(skirt, -1)
	Provider.seek(_player, _skeleton, "PIVOT_RIGHT", 0.5 * _player.get_animation("PIVOT_RIGHT").length)
	var clip_skirt := _skeleton.get_bone_pose(skirt)
	var clip_arm := _skeleton.get_bone_pose(arm)
	var result := Loco.solve(_player, _skeleton, "PIVOT_RIGHT", 2000000, 0.5, _plan)
	assert_true(result.ok, str(result.reason))
	assert_true((result.pose["skirt_00_a"] as Transform3D).is_equal_approx(clip_skirt), "the skirt follows the clip")
	assert_false((result.pose["arm_stretch.r"] as Transform3D).is_equal_approx(clip_arm), "the arm is eased to the entry")
