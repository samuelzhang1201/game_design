extends GutTest
## The commander's coat in his realm's colour (Map3DCommanderFigure.set_tint, called by
## Map3DCommanderRider.sync; owner 2026-11-28: 做阵营染色遮罩): the dye his realm's soldiers wear
## (Map3DUnitDress.tint_of), on the body surface only, so a foe's commander is not the crown's man
## under another banner. The mask itself: test_commander_model.gd.

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const FLAGS := "res://assets/2D/flags/realms/national_flags.tres"
const DIR := "res://assets/3D/units/commander/"


func _mesh(figure: Node) -> MeshInstance3D:
	return Map3DUnits.meshes(figure)[0]


func _commander() -> Node:
	var node: Node = (load(Map3DCommanderFigure.SCENE) as PackedScene).instantiate()
	autofree(node)
	return node


func _dye(figure: Node) -> Color:
	return _mesh(figure).get_instance_shader_parameter("realm_tint")


func _overlay() -> ShaderMaterial:
	return GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DCommanderFigure.TINT) as ShaderMaterial


## The colour Map3DUnitDress puts on a foot soldier of `realm`.
func _soldiers_dye(repo: DataRepository, realm: String) -> Color:
	var fig := (GameArt.table(GameArt.ARMY_MODELS).of("infantry") as PackedScene).instantiate() as Node3D
	add_child_autofree(fig)
	var piece := {"figs": [fig], "model": "infantry"}
	Map3DUnitDress.dress(repo, piece, realm, GameArt.table(GameArt.UNIT_REALM_TINT))
	return piece["tint"]


func _layer(repo: DataRepository, state: GameState) -> Map3DLayerUnits:
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.state_fn = func() -> GameState: return state
	ctx.view_size = Vector2(2560, 1600)
	ctx.camera = Camera3D.new()
	add_child_autofree(ctx.camera)
	ctx.camera.position = Vector3(0, 500, 500)
	ctx.camera.look_at(Vector3.ZERO)
	var layer := Map3DLayerUnits.new()
	layer.realm_flags = load(FLAGS)
	add_child_autofree(layer)
	layer.bind(ctx)
	layer.shown = true
	layer.refresh()
	return layer


func test_the_overlay_is_the_shared_tint_shader_on_his_own_atlas_and_mask() -> void:
	var overlay := _overlay()
	assert_not_null(overlay, "the commander's overlay is in the realm tint table")
	if overlay == null: return
	var soldiers := GameArt.table(GameArt.UNIT_REALM_TINT).of("infantry") as ShaderMaterial
	assert_same(overlay.shader, soldiers.shader, "the soldiers' own shader, not a second mechanism")
	var body := _mesh(_commander()).get_surface_override_material(0) as BaseMaterial3D
	assert_same(overlay.get_shader_parameter("albedo_atlas"), body.albedo_texture)
	assert_same(overlay.get_shader_parameter("mr_atlas"), body.roughness_texture)
	assert_same(overlay.get_shader_parameter("normal_atlas"), body.normal_texture)
	assert_eq((overlay.get_shader_parameter("tunic_mask") as Texture2D).resource_path, DIR + "commander_tunic_mask.png")
	# the coat's MEDIAN linear luminance in the atlas, printed by tunic_mask.py: a mid-coat texel is the realm's colour
	assert_almost_eq(float(overlay.get_shader_parameter("tunic_luminance")), 0.012, 0.0005)
	assert_gt(overlay.render_priority, 0, "after the body in the transparent pass too")


func test_each_realms_commander_wears_his_soldiers_dye_on_his_body_only() -> void:
	var repo := SuiteData.repo()
	var flags := load(FLAGS) as ArtTable
	var crown := repo.resolve_realm("player_realm")
	var raider := repo.resolve_realm("raider_realm")
	var a := _commander()
	var b := _commander()
	var c := _commander()
	var plain := _mesh(a).get_surface_override_material(0)
	Map3DCommanderFigure.set_flag(a, Map3DNationalFlag.texture_for(repo, flags, crown))
	var cloth := _mesh(a).get_surface_override_material(1)
	Map3DCommanderFigure.set_tint(a, repo, crown)
	Map3DCommanderFigure.set_tint(b, repo, raider)
	Map3DCommanderFigure.set_tint(c, repo, crown)
	var worn := _mesh(a).get_surface_override_material(0) as BaseMaterial3D
	assert_ne(worn, plain, "a copy: the scene's own material is never written to")
	assert_null(plain.next_pass, "the scene's body has no tint of its own")
	assert_same(worn.next_pass, _overlay(), "the overlay is the body surface's next pass")
	assert_same(worn.albedo_texture, (plain as BaseMaterial3D).albedo_texture, "otherwise the scene's body")
	assert_null(_mesh(a).material_overlay, "never an overlay on the whole mesh: it would paint the mask across the flag")
	assert_same(_mesh(a).get_surface_override_material(1), cloth, "the cloth keeps its flag material")
	assert_null((cloth as BaseMaterial3D).next_pass, "and is never tinted")
	assert_eq(_dye(a), _soldiers_dye(repo, crown), "the crown's commander wears the crown's soldiers' dye")
	assert_eq(_dye(b), _soldiers_dye(repo, raider), "the raiders' commander wears theirs")
	assert_ne(_dye(a), _dye(b), "two realms, two colours")
	assert_same(_mesh(b).get_surface_override_material(0), worn, "every commander shares the one dyed body")
	assert_eq(_dye(c), _dye(a), "two commanders of one realm wear one colour")
	# a realm with no palette colour (MapPalette.FALLBACK) has no dye: the model's own coat
	assert_eq(MapPalette.color_of(repo, ""), MapPalette.FALLBACK)
	Map3DCommanderFigure.set_tint(a, repo, "")
	assert_same(_mesh(a).get_surface_override_material(0), plain, "no colour: the scene's own body again")
	assert_same(_mesh(b).get_surface_override_material(0), worn, "the others keep theirs")


func test_on_the_map_the_crowns_commanders_share_their_soldiers_colour() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var frozen := SaveLoad.state_hash(state)
	var layer := _layer(repo, state)
	var crown := repo.resolve_realm("player_realm")
	var bodies: Array = []
	for reg: Dictionary in MapObjects.regiments_of(repo, crown, state):
		var piece := layer.built_piece(String(reg["regiment_code"]))
		var rider := Map3DCommanderRider.of_piece(piece) if not piece.is_empty() else null
		if rider == null:
			continue
		assert_eq(_dye(rider), piece["tint"], "%s: his coat is his unit's tunic colour" % reg["regiment_code"])
		assert_eq(_dye(rider), Map3DUnitDress.tint_of(repo, crown))
		bodies.append(_mesh(rider).get_surface_override_material(0))
	assert_gt(bodies.size(), 1, "the fixture has several commanded crown units")
	for body: Material in bodies:
		assert_same(body, bodies[0], "one realm's commanders share one material")
		assert_same(body.next_pass, _overlay())
	assert_eq(SaveLoad.state_hash(state), frozen, "drawing only: nothing is saved")


func test_on_the_map_a_seen_foes_commander_wears_the_foes_colour() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := Scenario.contact(repo, 10)
	var frozen := SaveLoad.state_hash(state)
	var layer := _layer(repo, state)
	var foe := String(state.foes.keys()[0])
	var realm := String(ArmySystem.regiment(repo, foe, state)["kingdom_code"])
	var crown := repo.resolve_realm("player_realm")
	assert_ne(realm, crown)
	var theirs := Map3DCommanderRider.of_piece(layer.built_piece(foe))
	assert_not_null(theirs, "a seen enemy unit shows its commander")
	if theirs == null: return
	assert_eq(_dye(theirs), layer.built_piece(foe)["tint"], "in his own soldiers' colour")
	assert_eq(_dye(theirs), Map3DUnitDress.tint_of(repo, realm))
	assert_ne(_dye(theirs), Map3DUnitDress.tint_of(repo, crown), "not the crown's: the sides part without reading the flag")
	var mesh := _mesh(theirs)
	var cloth := mesh.get_surface_override_material(Map3DCommanderFigure.cloth_surface(mesh)) as BaseMaterial3D
	assert_eq(cloth.albedo_texture, Map3DNationalFlag.texture_for(repo, layer.realm_flags, realm), "his banner is untouched")
	assert_eq(SaveLoad.state_hash(state), frozen)
