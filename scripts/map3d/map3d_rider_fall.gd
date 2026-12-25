class_name Map3DRiderFall
extends RefCounted
## A rider thrown from a horse that stays on its feet, posed from the cavalry's own clips: the
## horse's bones play its clip (STANDBY), and the rider's bones play DEATH's roll out of the
## saddle as the clip moves him in the figure's space, so he lands and lies on the ground where
## DEATH lays him, beside a horse that never went down. The rider is the bones below the
## horse's saddle (the cavalry's pivot plan, `rider_root`) that carry bones of their own; the
## saddle's leaf bones (the stirrups) stay the horse's. The figure's player is kept stopped
## while it is posed (Map3DPivotProvider). Reads no clock or state.

const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
const FALL := "DEATH"
const ARM := "cavalry"  ## whose horse and rider these are (unit_locomotion.csv)


## The bones of a skeleton that are the rider's.
class Bones:
	var saddle := -1
	var roots: Array[int] = []  ## the saddle's children that carry him
	var below: Array[int] = []  ## every bone under those, parents first


## The rider's bones of `skeleton`; null when the rig has no saddle.
static func rider(repo: DataRepository, skeleton: Skeleton3D) -> Bones:
	var locomotion: Dictionary = repo.unit_footprints[ARM]["locomotion"]
	var out := Bones.new()
	out.saddle = skeleton.find_bone(String(Map3DHorsePivot.load_plan(String(locomotion["plan"]))["rider_root"]))
	if out.saddle < 0:
		return null
	for bone in skeleton.get_bone_count():  # parents come before children
		var parent := skeleton.get_bone_parent(bone)
		if parent == out.saddle and not skeleton.get_bone_children(bone).is_empty():
			out.roots.append(bone)
		elif parent >= 0 and (out.roots.has(parent) or out.below.has(parent)):
			out.below.append(bone)
	return out


## Poses `skeleton` (of `player`, its bones `bones` from `rider`, null poses nothing): the horse at `horse_s` into
## `horse_clip`, the rider `fall_s` into his fall.
static func pose(player: AnimationPlayer, skeleton: Skeleton3D, bones: Bones, horse_clip: String,
		horse_s: float, fall_s: float) -> void:
	if bones == null:
		return
	var fall := Map3DAnimator.clip_named(player, FALL)
	var horse := Map3DAnimator.clip_named(player, horse_clip)
	if fall == "" or horse == "":
		return
	skeleton.reset_bone_poses()  # a clip keys only some channels: each pose from the rest
	Provider.seek(player, skeleton, fall, clampf(fall_s, 0.0, player.get_animation(fall).length))
	var lies := {}  # bone -> its fall pose: a root's in the figure's space, the rest their own
	for bone: int in bones.roots:
		lies[bone] = skeleton.get_bone_global_pose(bone)
	for bone: int in bones.below:
		lies[bone] = skeleton.get_bone_pose(bone)
	skeleton.reset_bone_poses()
	Provider.seek(player, skeleton, horse, fposmod(horse_s, maxf(player.get_animation(horse).length, 0.0001)))
	var saddle := skeleton.get_bone_global_pose(bones.saddle)
	for bone: int in bones.roots:
		skeleton.set_bone_pose(bone, saddle.affine_inverse() * (lies[bone] as Transform3D))
	for bone: int in bones.below:
		skeleton.set_bone_pose(bone, lies[bone])
	skeleton.force_update_all_bone_transforms()
