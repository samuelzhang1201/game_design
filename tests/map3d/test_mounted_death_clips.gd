extends GutTest
## The mounted arms' falls (owner 2026-12-02: Blender 里做 DEATH): the cavalry and the king each ship a DEATH clip their
## `duel` row names, played once, at whose end rider and horse lie on the ground (Map3DDuelDriver.fall plays it).

const SuiteData := preload("res://tests/suite_data.gd")
const ARMS := {"cavalry": "res://assets/3D/units/cavalry/cavalry.glb", "royal": "res://assets/3D/units/royal/royal.glb"}


func _height(root: Node3D, skeleton: Skeleton3D, bone: String) -> float:
	var i := skeleton.find_bone(bone)
	assert_true(i >= 0, "bone %s" % bone)
	return (skeleton.global_transform * skeleton.get_bone_global_pose(i)).origin.y - root.global_position.y


func _pose(anim: AnimationPlayer, skeleton: Skeleton3D, clip: String, at: float) -> void:
	anim.play(clip)
	anim.seek(at, true)
	skeleton.force_update_all_bone_transforms()


func test_each_mounted_arm_falls_to_the_ground() -> void:
	for arm: String in ARMS:
		var duel := Map3DClipChain.of_column(SuiteData.repo().army_art[arm], "duel")
		assert_eq(duel.get("DEATH"), ["DEATH"], "%s: its row names the fall" % arm)
		var root := (load(ARMS[arm]) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		var anim := Map3DUnits.find_anim(root)
		assert_true(anim.has_animation("DEATH"), "%s: DEATH installed" % arm)
		var death := anim.get_animation("DEATH")
		assert_eq(death.loop_mode, Animation.LOOP_NONE, "%s: the fall plays once" % arm)
		var skeleton := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		_pose(anim, skeleton, "GARRISON", 0.0)
		var up := {"head": _height(root, skeleton, "head"), "head_h": _height(root, skeleton, "head_h")}
		_pose(anim, skeleton, "DEATH", death.length)
		for bone: String in up:
			var down := _height(root, skeleton, bone)
			assert_lt(down, float(up[bone]) * 0.45, "%s: %s comes down (%.2f from %.2f)" % [arm, bone, down, up[bone]])
			assert_gt(down, 0.0, "%s: %s stays over the ground" % [arm, bone])
