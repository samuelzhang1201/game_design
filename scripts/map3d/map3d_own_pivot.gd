class_name Map3DOwnPivot
extends RefCounted
## The turn -> pose provider of an arm whose model carries its OWN pivot clips and no pivot plan
## (`army_art.csv` `pivot` `own`: the artillery's gun crew, whose installed locomotion certificate
## is still the stand-in infantry's): the clip itself, scaled to the turn. A PIVOT clip is authored
## for a quarter turn, in place in the model's frame (planted feet ride the ground the map turns
## under the piece). At `phase` of a turn of T degrees every bone stands min(|T| / 90, 1) of the
## way from the clip's first pose to its pose at `phase` — a smaller turn is a smaller heave and
## shorter steps — and a bone that ROLLS (its name begins `wheel`) turns as far as the ground under
## it has: the clip's own pose at `phase` x |T| / 90, a whole clip's roll added for each whole
## quarter past the first. A turn past a quarter plays the body as authored, so its planted feet
## slip on the map: a view consumer's pose (Map3DUnitTurn), outside the certificates.

const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
const QUARTER_UDEG := 90000000.0


static func solve(player: AnimationPlayer, skeleton: Skeleton3D, clip: String, turn_udeg: int,
		phase: float) -> Dictionary:
	if not player.has_animation(clip):
		return {"ok": false, "reason": "the model has no clip %s" % clip, "pose": {}}
	var length := player.get_animation(clip).length
	var k := absf(float(turn_udeg)) / QUARTER_UDEG
	var bones := range(skeleton.get_bone_count())
	var rolls := bones.filter(func(b: int) -> bool: return skeleton.get_bone_name(b).begins_with("wheel"))
	Provider.seek(player, skeleton, clip, 0.0)
	var first: Array = bones.map(skeleton.get_bone_pose)
	Provider.seek(player, skeleton, clip, length)
	var last: Array = bones.map(skeleton.get_bone_pose)
	var roll := phase * k  # quarter turns of ground gone by under the wheels
	var whole := mini(int(floorf(roll)), maxi(int(ceilf(k)) - 1, 0))
	Provider.seek(player, skeleton, clip, (roll - whole) * length)
	var rolled: Array = bones.map(skeleton.get_bone_pose)
	Provider.seek(player, skeleton, clip, phase * length)
	var pose := {}
	for b: int in bones:
		if b in rolls:
			var t: Transform3D = rolled[b]
			for i in whole:
				t = t * ((first[b] as Transform3D).affine_inverse() * (last[b] as Transform3D))
			pose[skeleton.get_bone_name(b)] = t
		else:
			pose[skeleton.get_bone_name(b)] = (first[b] as Transform3D).interpolate_with(skeleton.get_bone_pose(b), minf(k, 1.0))
	return {"ok": true, "reason": "", "pose": pose}
