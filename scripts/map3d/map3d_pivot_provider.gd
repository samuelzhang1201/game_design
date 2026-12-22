class_name Map3DPivotProvider
extends RefCounted
## The shared turn -> pose provider shell (every arm; Map3DUnitTurn poses figures through it).
## An arm script supplies
##   static func solve(player: AnimationPlayer, skeleton: Skeleton3D, clip: String,
##       turn_udeg: int, phase: float, plan_path: String) -> Dictionary   # {ok, reason, pose: {bone name: local Transform3D}}
## where `plan_path` is the arm's own (unit_locomotion.csv `plan`), bound by Map3DLocomotionPolicy.
## A positive turn plays PIVOT_RIGHT and the world yaw is yaw0 - turn x phase (Map3DUnitTurn). The
## consumer (Map3DUnitTurn) seeks the pivot clip, then sets the solve's pose. `solve` may sample
## the arm's own clips through `seek` / `locals`; pose entries the skeleton lacks (a solver's rig
## root) are ignored, so a solver can never move the root: the figure's yaw and position stay
## the caller's. A consumer keeps the figure's player stopped while it is posed.


## Plays `clip` at `time_s` and leaves the skeleton there (the player stopped, its state kept).
static func seek(player: AnimationPlayer, skeleton: Skeleton3D, clip: String, time_s: float) -> void:
	Map3DAnimator.pose(player, clip, time_s)
	skeleton.force_update_all_bone_transforms()


## Parent-relative locals of `clip` at `time_s` for `bones` ([{name, local}]); a bone the skeleton
## lacks keeps its own `local` (the rig root of a solver's hierarchy).
static func locals(player: AnimationPlayer, skeleton: Skeleton3D, clip: String, time_s: float,
		bones: Array) -> Dictionary:
	seek(player, skeleton, clip, time_s)
	var out := {}
	for bone: Dictionary in bones:
		var index := skeleton.find_bone(bone.name)
		out[bone.name] = bone.local if index < 0 else skeleton.get_bone_pose(index)
	return out


static func set_pose(skeleton: Skeleton3D, pose: Dictionary) -> void:
	for name: String in pose:
		var bone := skeleton.find_bone(name)
		if bone >= 0:
			skeleton.set_bone_pose(bone, pose[name])
	skeleton.force_update_all_bone_transforms()
