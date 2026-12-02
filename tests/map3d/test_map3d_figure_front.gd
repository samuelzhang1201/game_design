extends GutTest
## Map3DFigureFront: a map figure is drawn over houses and woods (owner 2026-12-01) by wearing a
## depth-pulled copy of its scene's own material; the scene's material (the WAR ROOM's) is untouched.

const SCENE := "res://scenes/models/units/infantry.tscn"


func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var m := _first_mesh(c)
		if m != null:
			return m
	return null


func test_figure_wears_the_pulled_copy_of_its_own_material() -> void:
	var a := (load(SCENE) as PackedScene).instantiate()
	var b := (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(a)
	add_child_autofree(b)
	var own := _first_mesh(a).get_active_material(0) as StandardMaterial3D
	assert_not_null(own, "the scene's own glTF material")
	Map3DFigureFront.apply(a)
	Map3DFigureFront.apply(b)
	var fa := _first_mesh(a).get_active_material(0) as ShaderMaterial
	assert_not_null(fa, "the figure now wears a ShaderMaterial")
	assert_eq(fa.shader, Map3DFigureFront.FRONT.shader, "the figure_front shader")
	assert_eq(fa.get_shader_parameter("albedo_texture"), own.albedo_texture, "its own atlas")
	assert_eq(fa.get_shader_parameter("metallic_channel"), Vector4(0, 0, 1, 0), "metallic from blue")
	assert_eq(fa.get_shader_parameter("roughness_channel"), Vector4(0, 1, 0, 0), "roughness from green")
	assert_eq(Map3DFigureFront.source_of(fa), own, "the source is kept for the tunic's atlas check")
	assert_same(_first_mesh(b).get_active_material(0), fa, "one copy shared by every figure")
	var fresh := (load(SCENE) as PackedScene).instantiate()
	assert_true(_first_mesh(fresh).get_active_material(0) is StandardMaterial3D, "the scene is untouched")
	fresh.free()


func test_next_passes_kept_and_overrides_left_alone() -> void:
	var own := StandardMaterial3D.new()
	var tint := ShaderMaterial.new()
	own.next_pass = tint
	assert_same(Map3DFigureFront.front_of(own).next_pass, tint, "the tint overlay chain stays")
	var m := MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	var flag := ShaderMaterial.new()
	m.material_override = flag
	add_child_autofree(m)
	Map3DFigureFront.apply(m)
	assert_null(m.get_surface_override_material(0), "a mesh drawn by material_override is left alone")


func test_pull_is_a_project_global_and_the_tint_pulls_alike() -> void:
	assert_gt(float(ProjectSettings.get_setting("shader_globals/figure_pull")["value"]), 0.0)
	var tint := (load("res://scenes/map3d/materials/unit_realm_tint.gdshader") as Shader).code
	assert_string_contains(tint, "figure_front_depth(")
