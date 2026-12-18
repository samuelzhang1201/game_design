extends GutTest
## The gun crew as installed (tools/units3d/artillery_arp/): one gunner and his gun on ONE
## skeleton, one mesh of one surface, ten clips, the barrel's two sockets; and the artillery
## arm's wearing of it (army_models.tres, the army_art.csv row measured off the installed file).

const SuiteData := preload("res://tests/suite_data.gd")
const SCENE := "res://scenes/models/units/artillery.tscn"
const GLB := "res://assets/3D/units/artillery/artillery.glb"
## clip -> [frames, loops]: at 30 a second a clip of N frames is N / 30 s long
const CLIPS := {
	"MARCH": [80, true], "GARRISON": [180, true], "STANDBY": [120, true],
	"ATTACK": [124, false], "ATTACK_2": [136, false], "ATTACK_3": [158, false],
	"HIT": [44, false], "DEATH": [69, false], "PIVOT_RIGHT": [120, false], "PIVOT_LEFT": [120, false],
}
const MAX_TRIS := 25000


func _piece() -> Node:
	var node: Node = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(node)
	return node


func test_the_scene_inherits_its_glb_and_owns_its_material() -> void:
	var text := FileAccess.get_file_as_string(SCENE)
	assert_true(text.contains('path="%s"' % GLB) and text.contains("instance=ExtResource("),
		"the scene inherits the .glb (New Inherited Scene), so a re-export carries over")
	var meshes := Map3DUnits.meshes(_piece())
	assert_eq(meshes.size(), 1, "gunner, gun and linstock are one skinned mesh")
	var mesh: MeshInstance3D = meshes[0]
	assert_eq(String(mesh.name), "artillery")
	assert_eq(mesh.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "the piece casts its shadow")
	assert_eq(mesh.mesh.get_surface_count(), 1, "one surface on one atlas")
	var mat := mesh.get_surface_override_material(0) as BaseMaterial3D
	assert_not_null(mat, "the surface wears a material set in the scene, editable there")
	assert_ne(mat, mesh.mesh.surface_get_material(0), "not the .glb's imported one")
	assert_eq(mat.cull_mode, BaseMaterial3D.CULL_DISABLED, "the skirt and the planks are open sheets: drawn two-sided")
	for key: String in ["albedo_texture", "normal_texture", "roughness_texture", "metallic_texture"]:
		var tex := mat.get(key) as Texture2D
		assert_not_null(tex, key)
		assert_false(tex.resource_path.contains("::"), key + " is a file beside the .glb")
		var cf := ConfigFile.new()
		cf.load(tex.resource_path + ".import")
		assert_eq(int(cf.get_value("params", "compress/mode", -1)), 4, tex.resource_path + " is Basis Universal")
	var tris := 0
	for s in mesh.mesh.get_surface_count():
		tris += mesh.mesh.surface_get_array_index_len(s) / 3
	assert_between(tris, 20000, MAX_TRIS, "the piece stays at its game budget (24,738 as installed)")


func test_one_skeleton_carries_the_man_the_gun_and_the_sockets() -> void:
	var node := _piece()
	assert_not_null(node.get_node_or_null("artillery_rig"), "the armature is artillery_rig")
	var skeleton: Skeleton3D = node.find_child("Skeleton3D", true, false)
	assert_eq(skeleton.get_bone_count(), 78)
	var base := skeleton.find_bone("base")
	assert_eq(skeleton.get_bone_parent(base), -1, "everything hangs from the one still bone at the piece's origin")
	for bone: String in ["root.x", "carriage", "linstock"]:
		assert_eq(skeleton.get_bone_parent(skeleton.find_bone(bone)), base, bone + " hangs from base")
	var carriage := skeleton.find_bone("carriage")
	for bone: String in ["barrel", "wheel_F.l", "wheel_F.r", "wheel_B.l", "wheel_B.r"]:
		assert_eq(skeleton.get_bone_parent(skeleton.find_bone(bone)), carriage, bone + " rides the carriage")
	var barrel := skeleton.find_bone("barrel")
	for socket: String in ["muzzle", "vent"]:
		assert_eq(skeleton.get_bone_parent(skeleton.find_bone(socket)), barrel,
			socket + " is the barrel's socket: the shot's fire and smoke are born there")
	assert_ne(skeleton.find_bone("head"), -1, "the gunner's head bone is named as the other figures'")
	# at rest the muzzle is ahead of the vent along the game's forward (-Z), and the gun stands at the origin (the
	# armature node carries the half turn that faces the piece to -Z, so the bones are read through it)
	var to_piece := (node as Node3D).global_transform.affine_inverse() * skeleton.global_transform
	var muzzle := to_piece * skeleton.get_bone_global_rest(skeleton.find_bone("muzzle")).origin
	var vent := to_piece * skeleton.get_bone_global_rest(skeleton.find_bone("vent")).origin
	assert_lt(muzzle.z, vent.z - 1.0, "the bore points to -Z: muzzle %s, vent %s" % [muzzle, vent])
	assert_almost_eq(muzzle.x, 0.0, 0.01, "the gun stands on the piece's centre line")


func test_the_ten_clips_are_there_at_their_lengths_and_loops() -> void:
	var anim := Map3DUnits.find_anim(_piece())
	assert_not_null(anim, "the piece has its AnimationPlayer")
	for clip: String in CLIPS:
		assert_true(anim.has_animation(clip), clip + " is in the installed file")
		if not anim.has_animation(clip):
			continue
		var a := anim.get_animation(clip)
		assert_almost_eq(a.length, float(CLIPS[clip][0]) / 30.0, 0.001, clip + " keeps its length")
		assert_eq(a.loop_mode != Animation.LOOP_NONE, bool(CLIPS[clip][1]),
			clip + (" loops (the importer loops nothing by itself)" if CLIPS[clip][1] else " plays once"))


## The linstock is stowed on the carriage for the whole of MARCH: a constant key, away from its
## rest in his hand. An import that drops immutable tracks would spring it back into the hand.
func test_march_keeps_the_stowed_linstocks_constant_track() -> void:
	var node := _piece()
	var skeleton: Skeleton3D = node.find_child("Skeleton3D", true, false)
	var anim := Map3DUnits.find_anim(node)
	var linstock := skeleton.find_bone("linstock")
	var rest := skeleton.get_bone_global_rest(linstock).origin
	anim.play("MARCH")
	anim.seek(1.0, true)
	var stowed := skeleton.get_bone_global_pose(linstock).origin
	assert_gt(stowed.distance_to(rest), 0.5, "in MARCH the linstock lies on the carriage, not in the hand it rests in")
	anim.seek(2.2, true)
	assert_almost_eq(skeleton.get_bone_global_pose(linstock).origin.distance_to(stowed), 0.0, 0.001,
		"and stays there through the cycle")


func test_the_built_units_record_names_what_is_installed() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/3D/units/units3d.json"))
	assert_true(info.has("artillery"), "units3d.json records the gun crew")
	var row: Dictionary = info["artillery"]
	var node := _piece()
	var skeleton: Skeleton3D = node.find_child("Skeleton3D", true, false)
	assert_eq(int(row["bones"]), skeleton.get_bone_count())
	var mesh: MeshInstance3D = Map3DUnits.meshes(node)[0]
	assert_eq(int(row["tris"]), mesh.mesh.surface_get_array_index_len(0) / 3)
	for clip: String in CLIPS:
		assert_eq(int(row["actions"][clip][1]), int(CLIPS[clip][0]), clip + "'s last frame")


## The arm wears the piece, the gunner at the infantry's own scale: Map3DUnits.scale_for is the
## shared world height over the model's rest height times `size`, so size / rest height must agree
## (0.669 / 1.7646 = 0.3791, the infantry's 0.62 / 1.6357 = 0.3790).
func test_the_artillery_arm_wears_the_piece_at_the_infantrys_scale() -> void:
	assert_eq(GameArt.path(GameArt.ARMY_MODELS, "artillery"), SCENE)
	var repo := SuiteData.repo()
	var foot: Node3D = (load(GameArt.path(GameArt.ARMY_MODELS, "infantry")) as PackedScene).instantiate()
	add_child_autofree(foot)
	var gun_k := float(repo.army_art["artillery"]["size"]) / Map3DUnits.model_size(_piece() as Node3D).y
	var foot_k := float(repo.army_art["infantry"]["size"]) / Map3DUnits.model_size(foot).y
	assert_almost_eq(gun_k / foot_k, 1.0, 0.002, "a gunner is drawn as tall as the foot soldier beside him")


## MARCH turns the wheels once a cycle at an even rate, so the ground one loop covers is a wheel's
## rim: 2 pi x the axle's height (0.1578 m) = 0.9915 m, the row's stride_m.
func test_the_march_stride_is_one_turn_of_the_wheel() -> void:
	var node := _piece()
	var skeleton: Skeleton3D = node.find_child("Skeleton3D", true, false)
	var art: Dictionary = SuiteData.repo().army_art["artillery"]
	var to_piece := (node as Node3D).global_transform.affine_inverse() * skeleton.global_transform
	for wheel: String in ["wheel_F.l", "wheel_F.r", "wheel_B.l", "wheel_B.r"]:
		var axle := (to_piece * skeleton.get_bone_global_rest(skeleton.find_bone(wheel)).origin).y
		assert_almost_eq(TAU * axle, float(art["stride_m"]), 0.001, wheel + " rolls the stride in one turn")
	var anim := Map3DUnits.find_anim(node)
	var bone := skeleton.find_bone("wheel_F.l")
	anim.play("MARCH")
	anim.seek(0.0, true)
	var from := skeleton.get_bone_pose_rotation(bone)
	anim.seek(anim.get_animation("MARCH").length / 8.0, true)
	assert_almost_eq(rad_to_deg(from.angle_to(skeleton.get_bone_pose_rotation(bone))), 45.0, 0.1,
		"an eighth of the loop is an eighth of a turn")
	assert_eq(String(art["exact_pace"]), "1", "never held or jittered: the rim keeps the ground at any clock")
	assert_eq(Map3DUnitSettle.steps_of(art), [0.1625, 0.6625], "the left and the right foot down (README)")


## The shot is a chain of the three shot clips; the duel row names the HIT an
## arrow plays and the fall; no contact share, so the guns are never gathered into the mixed fight
## (and a contact ATTACK share looses the archers' arrows, Map3DVolleys).
func test_the_shot_is_chained_and_nothing_else_is_claimed() -> void:
	var art: Dictionary = SuiteData.repo().army_art["artillery"]
	var chain: Array = Map3DClipChain.of_art(art).get("ATTACK", [])
	assert_eq(chain, ["ATTACK", "ATTACK_2", "ATTACK_3"])
	var anim := Map3DUnits.find_anim(_piece())
	for clip: String in chain:
		assert_eq(anim.get_animation(clip).loop_mode, Animation.LOOP_NONE, clip + " plays once, then the guard pause")
	assert_eq(Map3DClipChain.of_column(art, "duel"), {"HIT": ["HIT"], "DEATH": ["DEATH"]}, "an arrow strikes a crew, a lost one falls")
	assert_false(Map3DDuel.duels(art, anim), "with no contact share the guns never join the mixed fight")
	assert_true(Map3DDuel.contact_of(art).is_empty(), "no contact share: no arrow leaves a gun")


## Files and ranks are set from the piece's SKINNED box (the rest box only sizes a slot): no gun
## or gunner reaches the next file at a shot's widest step, nor the next rank standing or firing,
## at the tallest stature. Ranks are as deep as the 2200 m clearance radius allows 
## (2026-12-02; test_map3d_unit_clearance.gd): on the MARCH the piece, 3.19 m with the man behind
## his gun, fits its 3.24 m at stature 1 only, and a taller gunner's heels reach the muzzle behind.
func test_files_and_ranks_clear_the_piece_in_every_stance() -> void:
	var repo := SuiteData.repo()
	var art: Dictionary = repo.army_art["artillery"]
	var layer := Map3DLayerUnits.new()
	var gap := layer.formation_gap
	layer.free()
	var built := Map3DFormation.piece(repo, load(SCENE), art, {"figures": 1, "slots": [Vector2.ZERO]}, gap)
	(built["node"] as Node).free()
	var pitch: Vector2 = built["pitch"]
	# rest half extents 1.35359 x 0.999536 m, gap 1.6, spacing 0.6, rank_depth 1.69
	assert_almost_eq(pitch.x, 2.0 * 1.35359 * 1.6 * 0.6, 0.005, "files 2.60 m apart")
	assert_almost_eq(pitch.y, 2.0 * 0.999536 * 1.6 * 0.6 * 1.69, 0.005, "ranks 3.24 m apart")
	var tallest := 1.0 + repo.bal("map3d_march_stature_spread")
	var node := _piece()
	var wide := 0.0
	var deep := 0.0
	for clip: String in ["STANDBY", "GARRISON", "ATTACK", "ATTACK_2", "ATTACK_3", "HIT"]:
		var span := _span(node, clip)
		wide = maxf(wide, span.x)
		deep = maxf(deep, span.y)
	assert_lt(wide * tallest, pitch.x, "abreast: %.2f m of gun and man in %.2f m" % [wide, pitch.x])
	assert_lt(deep * tallest, pitch.y, "in file, standing or firing: %.2f m in %.2f m" % [deep, pitch.y])
	var long := _span(node, "MARCH").y
	assert_lt(long, pitch.y, "in file on the MARCH, at stature 1: %.2f m in %.2f m" % [long, pitch.y])


## The piece's skinned width (x) and length (z) over `clip`, in its own metres: every fourth
## vertex at 17 moments.
func _span(node: Node, clip: String) -> Vector2:
	var mesh: MeshInstance3D = Map3DUnits.meshes(node)[0]
	var skeleton := mesh.get_node(mesh.skeleton) as Skeleton3D
	var arrays := mesh.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	@warning_ignore("integer_division")
	var per := bones.size() / verts.size()
	var anim := Map3DUnits.find_anim(node)
	var to_piece := (node as Node3D).global_transform.affine_inverse() * skeleton.global_transform
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	anim.play(clip)
	for s in 17:
		anim.seek(anim.get_animation(clip).length * 0.9999 * s / 16.0, true)
		skeleton.force_update_all_bone_transforms()
		var poses: Array[Transform3D] = []
		for b in mesh.skin.get_bind_count():
			var bone := mesh.skin.get_bind_bone(b)
			if bone < 0:
				bone = skeleton.find_bone(mesh.skin.get_bind_name(b))
			poses.append(to_piece * skeleton.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(b))
		for i in range(0, verts.size(), 4):
			var p := Vector3.ZERO
			for j in per:
				var w := weights[i * per + j]
				if w > 0.0:
					p += (poses[bones[i * per + j]] * verts[i]) * w
			lo = lo.min(Vector2(p.x, p.z))
			hi = hi.max(Vector2(p.x, p.z))
	anim.stop()
	return hi - lo
