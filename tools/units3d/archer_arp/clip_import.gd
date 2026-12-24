@tool
extends "res://tools/units3d/archer_arp/pivot_import.gd"
## The post-import script of the units whose clips key bones that never move (the horse, the commander, the spy,
## the gun crew, the militia): the PIVOT pair re-keyed exactly, then the clips rid of every channel that stands at
## its bone's rest in all of them. A figure's player works each channel out whenever it is posed. A channel that stands still away from the rest, or moves in one clip alone, stays in every clip:
## `animation/remove_immutable_tracks` would take it out of the clips it stands still in, and the bone would keep
## what the clip before left there.

const NEAR_M := 0.0001  ## a place or a scale this near the rest is at it
const NEAR_DOT := 0.9999995  ## and so is a turn whose quaternion's product with the rest's is this


func _post_import(scene: Node) -> Object:
	if super(scene) == null:
		return null
	drop_still(scene)
	return scene


static func drop_still(scene: Node) -> void:
	var player := scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var skeleton := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var clips: Array[Animation] = []
	for clip in player.get_animation_list():
		clips.append(player.get_animation(clip))
	var kept: Dictionary[String, bool] = {}
	for clip in clips:
		for track in clip.get_track_count():
			var channel := channel_of(clip, track)
			if not kept.has(channel) and not __at_rest(clip, track, skeleton):
				kept[channel] = true
	for clip in clips:
		for track in range(clip.get_track_count() - 1, -1, -1):
			if not kept.has(channel_of(clip, track)):
				clip.remove_track(track)


## What `track` of `clip` drives: its type and its bone.
static func channel_of(clip: Animation, track: int) -> String:
	return "%d:%s" % [clip.track_get_type(track), clip.track_get_path(track)]


static func __at_rest(clip: Animation, track: int, skeleton: Skeleton3D) -> bool:
	var bone := skeleton.find_bone(clip.track_get_path(track).get_concatenated_subnames())
	if bone < 0:
		return false
	var rest := skeleton.get_bone_rest(bone)
	var type := clip.track_get_type(track)
	for key in clip.track_get_key_count(track):
		var value: Variant = clip.track_get_key_value(track, key)
		match type:
			Animation.TYPE_ROTATION_3D:
				if absf((value as Quaternion).dot(rest.basis.get_rotation_quaternion())) < NEAR_DOT:
					return false
			Animation.TYPE_POSITION_3D:
				if (value as Vector3).distance_to(rest.origin) > NEAR_M:
					return false
			Animation.TYPE_SCALE_3D:
				if (value as Vector3).distance_to(rest.basis.get_scale()) > NEAR_M:
					return false
			_:
				return false
	return true
