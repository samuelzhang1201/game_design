extends SceneTree
## The gun crew's model SCENE: scenes/models/units/artillery.tscn, an inherited scene of
## assets/3D/units/artillery/artillery.glb (game_export.py) whose surface wears an editable copy of
## its material - what the editor's New Inherited Scene and the inspector make, as the commander's
## scene is. Run after the .glb's import:
##
##   Godot --headless --path . -s res://tools/units3d/artillery_arp/make_scene.gd
##
## A scene already there keeps its UID. A script run (-s) writes every ext_resource by path alone:
## put each uid back afterwards (from its .import) and check `git diff`. Every value is a starting
## point for the editor: the look is tuned in the scene afterwards.

const SCENE := "res://scenes/models/units/artillery.tscn"
const GLB := "res://assets/3D/units/artillery/artillery.glb"
const NOTE := "ONE gun and its gunner (tools/units3d/artillery_arp/README.md): a single skinned mesh on artillery_rig, the gun's carriage, barrel, four wheels and the linstock bones of the same skeleton; `muzzle` and `vent` are the barrel's socket bones, where the shot's fire and smoke belong (not built yet). Clips MARCH, GARRISON, STANDBY (loops), ATTACK, ATTACK_2, ATTACK_3, HIT, DEATH. NOT WIRED: no arm wears it yet (army_models.tres still stands the infantry in for the artillery). The material is drawn two-sided (the tunic's skirt and the gun's planks are open sheets); material, shadow and look are edited HERE; the clips' loops are the .glb's import settings."


func _init() -> void:
	if not FileAccess.file_exists(SCENE):
		var f := FileAccess.open(SCENE, FileAccess.WRITE)
		f.store_string('[gd_scene format=3]\n\n[ext_resource type="PackedScene" path="%s" id="1_glb"]\n\n[node name="Artillery" instance=ExtResource("1_glb")]\n' % GLB)
		f.close()
	var uid := ResourceLoader.get_resource_uid(SCENE)
	if uid == ResourceUID.INVALID_ID:
		uid = ResourceUID.create_id()
	var base: PackedScene = ResourceLoader.load(SCENE, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	var scene_root := base.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	scene_root.editor_description = NOTE
	var mesh: MeshInstance3D = scene_root.find_children("*", "MeshInstance3D", true, false)[0]
	for i in mesh.mesh.get_surface_count():
		var mat: StandardMaterial3D = mesh.mesh.surface_get_material(i).duplicate()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.set_surface_override_material(i, mat)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var packed := PackedScene.new()
	packed.pack(scene_root)
	scene_root.free()
	print("%s: %s" % [SCENE, error_string(ResourceSaver.save(packed, SCENE))])
	ResourceSaver.set_uid(SCENE, uid)  # a fresh PackedScene saves without one
	quit()
