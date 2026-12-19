extends RefCounted
## Where an installed figure's blow strikes at a share of a clip: of the
## vertices bound to what its hands hold (`cc_weapon.r`, `cc_weapon.l` and
## their children: the blade, the spear, the shield of a shield bash), the one
## reaching farthest forward, skinned on the CPU, in the figure's model frame as
## Vector3(side, up, forward) metres (side + = the figure's right; the models
## face -Z). Used by tests that hold `army_art.csv` `reach` to the clips.


## `root` (instantiated in the tree, its AnimationPlayer `anim`) posed at `share` of `clip`.
static func at(root: Node3D, anim: AnimationPlayer, clip: String, share: float) -> Vector3:
	var name := Map3DAnimator.clip_named(anim, clip)
	anim.play(name)
	anim.seek(anim.get_animation(name).length * share, true)
	anim.advance(0.0)
	var skel: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	skel.force_update_all_bone_transforms()
	var held_by := [skel.find_bone("cc_weapon.r"), skel.find_bone("cc_weapon.l")]
	var to_root := Map3DUnitRig.local_to(root, skel)
	var tip := Vector3(0.0, 0.0, INF)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null:
			continue
		var mats: Array[Transform3D] = []
		var held: Array[bool] = []
		for b in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(b)
			if bone < 0:
				bone = skel.find_bone(mi.skin.get_bind_name(b))
			mats.append(to_root * skel.get_bone_global_pose(bone) * mi.skin.get_bind_pose(b))
			var up := bone
			while up >= 0 and not up in held_by:
				up = skel.get_bone_parent(up)
			held.append(up >= 0)
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var per := bones.size() / verts.size()
			for i in verts.size():
				var top := i * per
				for k in per:
					if w[i * per + k] > w[top]:
						top = i * per + k
				if not held[bones[top]]:
					continue
				var p := Vector3.ZERO
				for k in per:
					p += (mats[bones[i * per + k]] * verts[i]) * w[i * per + k]
				if p.z < tip.z:
					tip = p
	return Vector3(tip.x, tip.y, -tip.z)
