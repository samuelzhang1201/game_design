extends GutTest
## The gun crew as installed (tools/units3d/artillery_arp/): one gunner and his gun on ONE
## skeleton, one mesh of one surface, eight clips, the barrel's two sockets. No arm wears it
## yet, so nothing here goes through army_models.tres.

const SCENE := "res://scenes/models/units/artillery.tscn"
const GLB := "res://assets/3D/units/artillery/artillery.glb"
## clip -> [frames, loops]: at 30 a second a clip of N frames is N / 30 s long
const CLIPS := {
	"MARCH": [80, true], "GARRISON": [180, true], "STANDBY": [120, true],
	"ATTACK": [124, false], "ATTACK_2": [136, false], "ATTACK_3": [158, false],
	"HIT": [44, false], "DEATH": [69, false],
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


func test_the_eight_clips_are_there_at_their_lengths_and_loops() -> void:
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
