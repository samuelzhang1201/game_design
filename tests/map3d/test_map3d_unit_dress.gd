extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## Map3DUnitDress: each map figure's tunic wears its realm's colour,
## through an overlay material one realm's figures of a model share; the scene's own
## material is left alone.
const SuiteData := preload("res://tests/suite_data.gd")


func _figure(with_standard := false) -> Node3D:
	var fig := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = BoxMesh.new()
	body.set_surface_override_material(0, StandardMaterial3D.new())
	fig.add_child(body)
	if with_standard:
		var flag := Map3DNationalFlag.new()
		var cloth := MeshInstance3D.new()
		cloth.mesh = BoxMesh.new()
		flag.add_child(cloth)
		fig.add_child(flag)
	return fig


func _piece(n: int, model := "infantry") -> Map3DPiece:
	var root := Node3D.new()
	add_child_autofree(root)
	var figs: Array = []
	for i in n:
		var fig := _figure(i == 0)
		root.add_child(fig)
		figs.append(fig)
	return Fixture.of_model(model, root, [], figs)


func _table() -> ArtTable:
	var table := ArtTable.new()
	table.art["infantry"] = ShaderMaterial.new()
	return table


func _body(fig: Node3D) -> MeshInstance3D:
	return fig.get_child(0) as MeshInstance3D


## `node`'s meshes that take one of the renderer's places for per-instance shader values: a value
## was set on them, or a material they wear reads one.
func _placed(node: Node) -> Array[String]:
	var out: Array[String] = []
	for m: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false):
		var worn: Array[Material] = [m.material_override, m.material_overlay]
		if m is MeshInstance3D and (m as MeshInstance3D).mesh != null:
			for i in (m as MeshInstance3D).mesh.get_surface_count():
				worn.append((m as MeshInstance3D).get_active_material(i))
		var takes := m.get_property_list().any(func(p: Dictionary) -> bool:
			return String(p["name"]).begins_with("instance_shader_parameters/") and m.get(p["name"]) != null)
		for mat: Material in worn:
			while mat != null:
				takes = takes or mat is ShaderMaterial and (mat as ShaderMaterial).shader != null \
					and (mat as ShaderMaterial).shader.code.contains("instance uniform")
				mat = mat.next_pass
		if takes:
			out.append(String(m.name))
	return out


func test_tint_takes_the_realm_hue() -> void:
	var c := Map3DUnitDress.tint(Color.from_hsv(0.6, 0.2, 0.9), 0.55, 0.08)
	assert_almost_eq(c.h, 0.6, 1e-3)
	assert_almost_eq(c.s, 0.55, 1e-3)
	assert_almost_eq(Map3DUnitDress.luminance(c), 0.08, 1e-4)
	# every realm's tunic as saturated as every other's (a vivid palette colour is dulled to the key)
	assert_almost_eq(Map3DUnitDress.tint(Color.from_hsv(0.1, 0.8, 0.9), 0.55, 0.08).s, 0.55, 1e-3)


func test_tint_is_the_value_of_that_luminance() -> void:
	# grey: sRGB 0.5 is linear ((0.5 + 0.055) / 1.055) ^ 2.4 = 0.21404
	assert_almost_eq(Map3DUnitDress.tint(Color(0.3, 0.3, 0.3), 0.0, 0.21404).v, 0.5, 1e-4)
	# every realm's tunic as light as every other's: only the hue tells them apart
	var red := Map3DUnitDress.tint(Color("#EE7B6E"), 0.55, 0.08)
	var blue := Map3DUnitDress.tint(Color("#58B4E3"), 0.55, 0.08)
	assert_almost_eq(Map3DUnitDress.luminance(red), Map3DUnitDress.luminance(blue), 1e-4)


func test_a_grey_realm_stays_grey() -> void:
	# MapPalette.FALLBACK (no slot, no colour) has hue 0: forced to the key's saturation it
	# would read as the red side
	var c := Map3DUnitDress.tint(Color(0.6, 0.6, 0.6), 0.5, 0.08)
	assert_almost_eq(c.s, 0.0, 1e-3)
	assert_almost_eq(Map3DUnitDress.luminance(c), 0.08, 1e-4)


func test_tint_of_reads_the_palette_and_the_keys() -> void:
	var repo := SuiteData.repo()
	var code := repo.resolve_realm("raider_realm")
	var want := Map3DUnitDress.tint(MapPalette.color_of(repo, code),
		float(repo.bal("map3d_unit_tint_sat")), float(repo.bal("map3d_unit_tint_lum")))
	assert_eq(Map3DUnitDress.tint_of(repo, code), want)
	assert_ne(Map3DUnitDress.tint_of(repo, code), Map3DUnitDress.tint_of(repo, repo.resolve_realm("player_realm")))


func test_sync_dresses_every_figure() -> void:
	var repo := SuiteData.repo()
	var piece := _piece(3)
	var table := _table()
	var code := repo.resolve_realm("player_realm")
	Map3DUnitDress.dress(repo, piece, code, table)
	for fig: Node3D in piece.build.figs:
		assert_same(_body(fig).material_overlay, Map3DUnitDress.dyed(table.of("infantry"), Map3DUnitDress.tint_of(repo, code)))
	# the bearer's standard is not a tunic
	var cloth := (piece.build.figs[0] as Node3D).get_child(1).get_child(0) as MeshInstance3D
	assert_null(cloth.material_overlay)


func test_physical_groups_and_late_figures_are_dressed() -> void:
	var repo := SuiteData.repo()
	var a := _piece(2)
	var b := _piece(1)
	var piece := Fixture.battle(null, [a])
	piece.build.model = "infantry"
	var table := _table()
	var code := repo.resolve_realm("player_realm")
	Map3DUnitDress.dress(repo, piece, code, table)
	piece.battle.groups.append(Fixture.group(b, 1))   # a group placed after the first dressing
	Map3DUnitDress.dress(repo, piece, code, table)
	var worn := Map3DUnitDress.dyed(table.of("infantry"), Map3DUnitDress.tint_of(repo, code))
	assert_same(_body(b.build.figs[0]).material_overlay, worn)
	assert_same(_body(a.build.figs[1]).material_overlay, worn)


## The colour is a unit's, not a figure's: one material a model and colour, whoever wears it, with
## every pass of the overlay in it, and the table's own left as the editor made it.
func test_one_realms_figures_share_one_dyed_material() -> void:
	var plain := GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DCommanderFigure.TINT) as ShaderMaterial
	var red := Map3DUnitDress.dyed(plain, Color.RED) as ShaderMaterial
	assert_same(Map3DUnitDress.dyed(plain, Color.RED), red)
	assert_ne(Map3DUnitDress.dyed(plain, Color.BLUE), red as Material)
	assert_eq(red.get_shader_parameter("realm_tint"), Color.RED)
	assert_eq((red.next_pass as ShaderMaterial).get_shader_parameter("realm_tint"), Color.RED, "his horse's trapper too")
	assert_eq(red.render_priority, plain.render_priority)
	assert_same(red.get_shader_parameter("tunic_mask"), plain.get_shader_parameter("tunic_mask"))
	assert_ne(plain.get_shader_parameter("realm_tint"), Color.RED)
	assert_ne((plain.next_pass as ShaderMaterial).get_shader_parameter("realm_tint"), Color.RED)


## The renderer has 4096 places for per-instance shader values, and a mesh keeps the one it took until
## it is freed. A few hundred units are of a dozen figures each, so a figure must take none
## (docs/architecture/MAP3D.md).
func test_no_figure_takes_a_place_for_a_value_of_its_own() -> void:
	var repo := SuiteData.repo()
	var realm := repo.resolve_realm("player_realm")
	for key: String in ["infantry", "cavalry", "royal", "archers", "axemen", "militia"]:
		var fig := (GameArt.table(GameArt.ARMY_MODELS).of(key) as PackedScene).instantiate() as Node3D
		add_child_autofree(fig)
		Map3DUnitDress.dress(repo, Fixture.of_model(key, null, [], [fig]), realm, GameArt.table(GameArt.UNIT_REALM_TINT))
		Map3DFigureFront.apply(fig)
		assert_eq(_placed(fig), [] as Array[String], key)
	var he := (load(Map3DCommanderFigure.SCENE) as PackedScene).instantiate() as Node3D
	add_child_autofree(he)
	Map3DCommanderFigure.set_tint(he, repo, realm)
	Map3DFigureFront.apply(he)
	assert_eq(_placed(he), [] as Array[String], "the commander")


func test_a_model_with_no_mask_is_left_bare() -> void:
	var repo := SuiteData.repo()
	var piece := _piece(2, "cavalry")
	Map3DUnitDress.dress(repo, piece, repo.resolve_realm("player_realm"), _table())
	for fig: Node3D in piece.build.figs:
		assert_null(_body(fig).material_overlay)


func test_war_room_material_untouched() -> void:
	var repo := SuiteData.repo()
	var piece := _piece(1)
	var before := _body(piece.build.figs[0]).get_active_material(0)
	Map3DUnitDress.dress(repo, piece, repo.resolve_realm("player_realm"), _table())
	assert_same(_body(piece.build.figs[0]).get_active_material(0), before)


func test_the_installed_table_tints_every_land_arm() -> void:
	var models := GameArt.table(GameArt.ARMY_MODELS)
	var tints := GameArt.table(GameArt.UNIT_REALM_TINT)
	assert_not_null(tints)
	if tints == null: return
	var infantry := models.of("infantry")
	for key: String in models.art:
		var mat := tints.of(key) as ShaderMaterial
		assert_not_null(mat, key + " wears its realm's colour")
		if mat == null: continue
		if models.of(key) == infantry:
			assert_same(mat, tints.of("infantry"), key + " shares the infantry model's tint")
		assert_not_null(mat.get_shader_parameter("tunic_mask"), key)
		# a fading figure (a fall, Map3DCourierRide.apply) draws in the transparent pass too:
		# the overlay must sort after it there, or the tint may vanish while it fades
		assert_gt(mat.render_priority, 0, key)


## Each installed model, dressed: its body takes the overlay, a prop on its own texture does not.
func test_every_installed_model_dresses_its_body_and_not_its_props() -> void:
	var repo := SuiteData.repo()
	var models := GameArt.table(GameArt.ARMY_MODELS)
	var tints := GameArt.table(GameArt.UNIT_REALM_TINT)
	for key: String in ["infantry", "cavalry", "royal", "archers", "axemen", "militia"]:
		var fig := (models.of(key) as PackedScene).instantiate() as Node3D
		add_child_autofree(fig)
		Map3DUnitDress.dress(repo, Fixture.of_model(key, null, [], [fig]), "", tints)
		var atlas: Texture2D = (tints.of(key) as ShaderMaterial).get_shader_parameter("albedo_atlas")
		var dressed := 0
		for m: MeshInstance3D in Map3DUnits.meshes(fig):
			var own := m.get_active_material(0) as BaseMaterial3D
			if own != null and own.albedo_texture == atlas:
				dressed += 1
				assert_same(m.material_overlay, Map3DUnitDress.dyed(tints.of(key), Map3DUnitDress.tint_of(repo, "")), key + ": the body wears the tint")
			else:
				assert_null(m.material_overlay, key + ": a prop keeps its own colours (" + m.name + ")")
		var crests := 1 if fig.find_child(Map3DDuelShow.CREST, true, false) != null else 0   # the champion's (Map3DDuelShow)
		assert_eq(dressed, 1 + crests, key + ": one body mesh on the tinted atlas, and the cavalry's crest")
		assert_eq(crests, 1 if key == Map3DDuelShow.ARM else 0, key + ": only the champions' model has a crest")


## The cavalry's crest takes its realm's colour only where the installed tunic mask covers its dye half. The
## mask is baked from the exported atlas (tools/units3d/helpers/cloth_mask.py), so a cavalry re-export not
## followed by cloth_mask.py leaves the crest's square unmasked, and this fails.
func test_the_cavalry_crest_is_masked() -> void:
	var fig := (GameArt.table(GameArt.ARMY_MODELS).of(Map3DDuelShow.ARM) as PackedScene).instantiate() as Node3D
	add_child_autofree(fig)
	var crest := fig.find_child(Map3DDuelShow.CREST, true, false) as MeshInstance3D
	assert_not_null(crest, "the cavalry carries the champion's crest")
	if crest == null:
		return
	var tint := GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DDuelShow.ARM) as ShaderMaterial
	var mask := (tint.get_shader_parameter("tunic_mask") as Texture2D).get_image()
	if mask.is_compressed():
		mask.decompress()
	var uvs: PackedVector2Array = crest.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var dyed := 0
	for uv: Vector2 in uvs:
		var px := Vector2i(clampi(int(uv.x * mask.get_width()), 0, mask.get_width() - 1),
			clampi(int(uv.y * mask.get_height()), 0, mask.get_height() - 1))
		if mask.get_pixelv(px).r > 0.5:
			dyed += 1
	assert_gt(dyed, uvs.size() / 4, "the crest's dye half is masked: re-run cloth_mask.py after a cavalry export")
	assert_lt(dyed, uvs.size(), "and its silver half is left bare")


## The crest is hidden on every cavalry figure but stays in its model, so it must never raise the box every
## figure of the arm is sized and laid out by (Map3DUnits.model_size, stand_extent).
func test_the_hidden_crest_never_raises_the_cavalry_box() -> void:
	var scene := GameArt.table(GameArt.ARMY_MODELS).of(Map3DDuelShow.ARM) as PackedScene
	var with_crest := scene.instantiate() as Node3D
	var bare := scene.instantiate() as Node3D
	add_child_autofree(with_crest)
	add_child_autofree(bare)
	var crest := bare.find_child(Map3DDuelShow.CREST, true, false)
	assert_not_null(crest)
	if crest == null:
		return
	crest.get_parent().remove_child(crest)
	crest.free()
	assert_eq(Map3DUnits.model_size(with_crest), Map3DUnits.model_size(bare), "the crest raises no figure's height or width")
	assert_eq(Map3DUnits.stand_extent(with_crest), Map3DUnits.stand_extent(bare), "nor its footprint")
