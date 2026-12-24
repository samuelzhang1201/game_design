extends GutTest
## Every house type is a SCENE: scenes/models/buildings/<type>.tscn (a moored
## ship's scenes/models/ships/<type>.tscn) inherits its .glb and gives each
## surface its house_surface.gdshader material in the editor, and the map
## draws exactly those materials, adding only the Houses node's tints and the
## weather to its own copies.

const SuiteData := preload("res://tests/suite_data.gd")
const HOUSE_SHADER := preload("res://scripts/map3d/house_surface.gdshader")

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func test_every_type_names_a_scene_that_inherits_its_glb() -> void:
	for type: String in repo.map3d_houses:
		if not Map3DHouses.has_model(repo.map3d_houses[type]):
			continue
		var path := GameArt.path(GameArt.HOUSE_MODELS, type)
		assert_eq(path.get_extension(), "tscn", type + " is drawn from its scene, not the bare .glb: " + path)
		if not FileAccess.file_exists(path):
			fail_test(type + " has no scene at " + path)
			continue
		# a building's scene under buildings/, a moored ship's under ships/ (role ship)
		var kind := "ships" if String(repo.map3d_houses[type]["role"]) == "ship" else "buildings"
		assert_true(path.begins_with("res://scenes/models/%s/" % kind), type + "'s scene is a scene, so it lives under scenes/: " + path)
		var text := FileAccess.get_file_as_string(path)
		var glb := "res://assets/3D/%s/%s/%s.glb" % [kind, type, type]
		assert_true(text.contains('path="%s"' % glb) and text.contains("instance=ExtResource("),
			type + "'s scene inherits " + glb + " (New Inherited Scene), so a re-export carries over")


func test_every_surface_wears_a_house_material_set_in_its_scene() -> void:
	for type: String in repo.map3d_houses:
		if not Map3DHouses.has_model(repo.map3d_houses[type]):
			continue
		var model := Map3DAssetCache.house_model(GameArt.path(GameArt.HOUSE_MODELS, type))
		if model.is_empty():
			fail_test(type + " has no mesh in its scene")
			continue
		var mats: Array = model["materials"]
		assert_eq(mats.size(), (model["mesh"] as Mesh).get_surface_count(), type + ": a material per surface")
		for i in mats.size():
			var mat := mats[i] as ShaderMaterial
			var where := "%s surface %d" % [type, i]
			if mat == null or mat.shader != HOUSE_SHADER:
				fail_test(where + " is drawn by house_surface.gdshader")
				continue
			var tex := mat.get_shader_parameter("albedo_tex") as Texture2D
			assert_not_null(tex, where + " has its texture")
			if tex != null:
				assert_false(tex.resource_path.contains("::"),
					where + "'s texture is a file beside the .glb, not one embedded in it: " + tex.resource_path)
			assert_has([0, 1, 2, 3], int(mat.get_shader_parameter("role")), where + "'s role is trim, wall, roof or untinted")
			assert_eq(int(mat.get_shader_parameter("wall_count")), 0,
				where + " carries no tints of its own: the editor shows the house as built")


## A colour picture is Basis Universal; a normal map keeps its detail in the card's own format.
func test_the_textures_import_compressed_for_the_card_with_mipmaps() -> void:
	var seen := {}
	for type: String in repo.map3d_houses:
		if not Map3DHouses.has_model(repo.map3d_houses[type]):
			continue
		var model := Map3DAssetCache.house_model(GameArt.path(GameArt.HOUSE_MODELS, type))
		for mat: Variant in model.get("materials", []):
			if not (mat is ShaderMaterial):
				continue
			for key: String in ["albedo_tex", "normal_tex"]:
				var tex := (mat as ShaderMaterial).get_shader_parameter(key) as Texture2D
				if tex != null and not tex.resource_path.contains("::"):
					seen[tex.resource_path] = 2 if key == "normal_tex" else 4
	assert_gt(seen.size(), 0, "the house textures were found")
	for path: String in seen:
		var cf := ConfigFile.new()
		assert_eq(cf.load(path + ".import"), OK, path + " has its .import")
		assert_eq(int(cf.get_value("params", "compress/mode", -1)), int(seen[path]),
			path + " is GPU-compressed: 4 is Basis Universal, 2 the card's own format")
		assert_true(bool(cf.get_value("params", "mipmaps/generate", false)), path + " has mipmaps")


func test_the_map_draws_a_copy_of_the_scenes_materials_with_the_tints() -> void:
	var model := Map3DAssetCache.house_model(GameArt.path(GameArt.HOUSE_MODELS, "cottage_a"))
	var walls := PackedVector3Array([Vector3.ONE, Vector3(0.9, 0.8, 0.7)])
	var roofs := PackedVector3Array([Vector3.ONE])
	var made: Array = []
	var drawn := Map3DHouseMaterials.tinted(model["mesh"], model["materials"], walls, roofs,
		{"weather_on": 1.0}, made)
	var mats: Array = model["materials"]
	assert_eq(made.size(), mats.size(), "a copy of every surface's material")
	for i in mats.size():
		var scene_mat := mats[i] as ShaderMaterial
		var mat := drawn.surface_get_material(i) as ShaderMaterial
		assert_ne(mat, scene_mat, "surface %d is the layer's own copy, never the scene's" % i)
		assert_eq(mat.get_shader_parameter("albedo_tex"), scene_mat.get_shader_parameter("albedo_tex"),
			"surface %d keeps the scene's texture" % i)
		assert_eq(mat.get_shader_parameter("role"), scene_mat.get_shader_parameter("role"),
			"surface %d keeps the scene's role" % i)
		assert_eq(int(mat.get_shader_parameter("wall_count")), 2, "the Houses node's wall tints")
		assert_eq(float(mat.get_shader_parameter("weather_on")), 1.0, "the weather is laid on the copy")
		assert_eq(int(scene_mat.get_shader_parameter("wall_count")), 0, "the scene's material is untouched")


## A moored ship rocks on the swell:
## every surface of a ship's scene turns its bob on, and nothing else does.
func test_a_ship_and_only_a_ship_rides_the_swell() -> void:
	var ships := 0
	for type: String in repo.map3d_houses:
		if not Map3DHouses.has_model(repo.map3d_houses[type]):
			continue
		var model := Map3DAssetCache.house_model(GameArt.path(GameArt.HOUSE_MODELS, type))
		var is_ship := String(repo.map3d_houses[type]["role"]) == "ship"
		ships += int(is_ship)
		for mat: Variant in model.get("materials", []):
			var raw: Variant = (mat as ShaderMaterial).get_shader_parameter("bob_on") if mat is ShaderMaterial else null
			var bob := float(raw) if raw != null else 0.0   # a scene made before the bob never wrote it
			assert_eq(bob > 0.0, is_ship, type + (" rocks on the swell" if is_ship else " stands still"))
	assert_gt(ships, 0, "the table has ships")


## A building's own numbers (which windows are lit, the phase of a ship's roll or a mill's sails)
## come from whole numbers. The sin of a place tens of kilometres from the map's middle is another
## number on another graphics card: with it whole towns stood dark all night.
func test_a_buildings_own_share_is_made_of_whole_numbers_of_its_place() -> void:
	var code := HOUSE_SHADER.code
	assert_string_contains(code, "float own_share(vec2 at, int n)")
	assert_string_contains(code, "luck = own_share(MODEL_MATRIX[3].xz")
	var own := code.substr(code.find("float own_share("))
	own = own.substr(0, own.find("\n}"))
	for float_only: String in ["sin(", "fract(", "dot("]:
		assert_false(own.contains(float_only), "own_share takes no " + float_only)
	for line: String in code.split("\n"):
		if line.contains("MODEL_MATRIX[3]"):
			assert_string_contains(line, "own_share(MODEL_MATRIX[3].xz", "a building's place is hashed by own_share only")
