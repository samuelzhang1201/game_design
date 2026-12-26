extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## The commander's coat in his realm's colour (Map3DCommanderFigure.set_tint, called by
## Map3DCommanderRider.sync): the dye his realm's soldiers wear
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
	var body := _mesh(figure).get_surface_override_material(0)
	return (body.next_pass as ShaderMaterial).get_shader_parameter("realm_tint")


## The overlay in the colour of `realm`, as his body's next pass wears it.
func _dyed(repo: DataRepository, realm: String) -> Material:
	return Map3DUnitDress.dyed(_overlay(), Map3DUnitDress.tint_of(repo, realm))


func _overlay() -> ShaderMaterial:
	return GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DCommanderFigure.TINT) as ShaderMaterial


## The colour Map3DUnitDress puts on a foot soldier of `realm`.
func _soldiers_dye(repo: DataRepository, realm: String) -> Color:
	var fig := (GameArt.table(GameArt.ARMY_MODELS).of("infantry") as PackedScene).instantiate() as Node3D
	add_child_autofree(fig)
	var piece := Fixture.of_model("infantry", null, [], [fig])
	Map3DUnitDress.dress(repo, piece, realm, GameArt.table(GameArt.UNIT_REALM_TINT))
	return piece.looks.tint


func _layer(repo: DataRepository, state: GameState) -> Map3DLayerUnits:
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	var layer := Map3DLayerUnits.new()
	layer.realm_flags = load(FLAGS)
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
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


## The horse's trapper too. It is a second pass of the same shader with its own mask, chained in
## the editor as the coat overlay's next pass, at the CAVALRY overlay's anchor: the horse is the cavalry's
## horse, so on that anchor its trapper is the dye of the cavalry trappers beside him. That anchor is the trapper cloth's median, for both, so a realm's trappers are its coats' dye.
func test_the_trapper_is_a_second_pass_at_the_cavalrys_anchor() -> void:
	var coat := _overlay()
	var trapper := coat.next_pass as ShaderMaterial
	assert_not_null(trapper, "the coat's overlay passes on to the trapper's")
	if trapper == null: return
	assert_same(trapper.shader, coat.shader, "the same shader, so one `realm_tint` colours both")
	for key: String in ["albedo_atlas", "mr_atlas", "normal_atlas"]:
		assert_same(trapper.get_shader_parameter(key), coat.get_shader_parameter(key), key)
	assert_eq((trapper.get_shader_parameter("tunic_mask") as Texture2D).resource_path, DIR + "commander_trapper_mask.png")
	var cavalry := GameArt.table(GameArt.UNIT_REALM_TINT).of("cavalry") as ShaderMaterial
	assert_eq(float(trapper.get_shader_parameter("tunic_luminance")), float(cavalry.get_shader_parameter("tunic_luminance")),
		"the cavalry's anchor: the same horse's cloth draws the same colour")
	# the trapper cloth's median linear luminance in the atlas (cloth_mask.py prints it for the cavalry's
	# horse region, tunic_mask.py -- ROOT horse for the commander's): a mid-trapper texel is the realm's
	# colour, as a mid-coat and a mid-tunic texel are. On the whole cavalry mask's mean, 0.034, the trapper
	# would draw 0.041 / 0.034 = 1.2 times the realm's colour: lighter than the coats, salmon on a red realm.
	assert_almost_eq(float(cavalry.get_shader_parameter("tunic_luminance")), 0.041, 0.0005)
	assert_gt(float(trapper.get_shader_parameter("tunic_luminance")), 2.0 * float(coat.get_shader_parameter("tunic_luminance")),
		"far lighter cloth than the coat: under the coat's anchor it drew pale and flat")
	assert_gt(trapper.render_priority, 0)
	assert_null(trapper.next_pass, "two passes, no third")
	# worn by the figure through the body's one shared material, and never by the cloth
	var repo := SuiteData.repo()
	var he := _commander()
	Map3DCommanderFigure.set_tint(he, repo, repo.resolve_realm("player_realm"))
	var body := _mesh(he).get_surface_override_material(0)
	var worn := body.next_pass.next_pass as ShaderMaterial
	assert_same(worn.get_shader_parameter("tunic_mask"), trapper.get_shader_parameter("tunic_mask"), "body, coat overlay, trapper overlay")
	assert_eq(worn.get_shader_parameter("realm_tint"), _dye(he), "the trapper in the coat's colour")
	assert_null(_mesh(he).get_surface_override_material(1).next_pass, "the banner's cloth takes no pass")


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
	assert_same(worn.next_pass, _dyed(repo, crown), "the overlay is the body surface's next pass")
	assert_same(worn.albedo_texture, (plain as BaseMaterial3D).albedo_texture, "otherwise the scene's body")
	assert_null(_mesh(a).material_overlay, "never an overlay on the whole mesh: it would paint the mask across the flag")
	assert_same(_mesh(a).get_surface_override_material(1), cloth, "the cloth keeps its flag material")
	assert_null((cloth as BaseMaterial3D).next_pass, "and is never tinted")
	assert_eq(_dye(a), _soldiers_dye(repo, crown), "the crown's commander wears the crown's soldiers' dye")
	assert_eq(_dye(b), _soldiers_dye(repo, raider), "the raiders' commander wears theirs")
	assert_ne(_dye(a), _dye(b), "two realms, two colours")
	var theirs := _mesh(b).get_surface_override_material(0)
	assert_same(_mesh(c).get_surface_override_material(0), worn, "one realm's commanders share one dyed body")
	assert_eq(_dye(c), _dye(a), "two commanders of one realm wear one colour")
	# a realm with no palette colour (MapPalette.FALLBACK) has no dye: the model's own coat
	assert_eq(MapPalette.color_of(repo, ""), MapPalette.FALLBACK)
	Map3DCommanderFigure.set_tint(a, repo, "")
	assert_same(_mesh(a).get_surface_override_material(0), plain, "no colour: the scene's own body again")
	assert_same(_mesh(b).get_surface_override_material(0), theirs, "the others keep theirs")


func test_on_the_map_the_crowns_commanders_share_their_soldiers_colour() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var frozen := SaveLoad.state_hash(state)
	var layer := _layer(repo, state)
	var crown := repo.resolve_realm("player_realm")
	var bodies: Array = []
	for reg: Unit in Units.regiments_of(repo, crown, state):
		var piece := layer.built_piece(reg.regiment_code)
		var rider := Map3DCommanderRider.of_piece(piece)
		if rider == null:
			continue
		assert_eq(_dye(rider), piece.looks.tint, "%s: his coat is his unit's tunic colour" % reg.regiment_code)
		assert_eq(_dye(rider), Map3DUnitDress.tint_of(repo, crown))
		bodies.append(_mesh(rider).get_surface_override_material(0))
	assert_gt(bodies.size(), 1, "the fixture has several commanded crown units")
	for body: Material in bodies:
		assert_same(body, bodies[0], "one realm's commanders share one material")
		assert_same(body.next_pass, _dyed(repo, crown))
	assert_eq(SaveLoad.state_hash(state), frozen, "drawing only: nothing is saved")


func test_on_the_map_a_seen_foes_commander_wears_the_foes_colour() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := Scenario.contact(repo, 10)
	var frozen := SaveLoad.state_hash(state)
	var layer := _layer(repo, state)
	var foe := String(state.foes.keys()[0])
	var realm := Units.realm_of(repo, foe, state)
	var crown := repo.resolve_realm("player_realm")
	assert_ne(realm, crown)
	var theirs := Map3DCommanderRider.of_piece(layer.built_piece(foe))
	assert_not_null(theirs, "a seen enemy unit shows its commander")
	if theirs == null: return
	assert_eq(_dye(theirs), layer.built_piece(foe).looks.tint, "in his own soldiers' colour")
	assert_eq(_dye(theirs), Map3DUnitDress.tint_of(repo, realm))
	assert_ne(_dye(theirs), Map3DUnitDress.tint_of(repo, crown), "not the crown's: the sides part without reading the flag")
	var mesh := _mesh(theirs)
	var cloth := Map3DFigureFront.source_of(mesh.get_surface_override_material(Map3DCommanderFigure.cloth_surface(mesh))) as BaseMaterial3D
	assert_eq(cloth.albedo_texture, Map3DNationalFlag.texture_for(repo, layer.realm_flags, realm), "his banner is untouched")
	assert_eq(SaveLoad.state_hash(state), frozen)


## By night he carries a torch (Map3DUnitFires), a mesh of its own on his hand: his realm's dye is
## his coat's, whichever mesh comes first.
func test_the_torch_in_his_hand_is_not_dyed() -> void:
	var repo := SuiteData.repo()
	var he := _commander()
	var torch := MeshInstance3D.new()
	torch.mesh = BoxMesh.new()
	he.add_child(torch)
	he.move_child(torch, 0)
	Map3DCommanderFigure.set_tint(he, repo, repo.resolve_realm("player_realm"))
	assert_null(torch.get_surface_override_material(0), "the torch keeps its own look")
	assert_null(torch.material_overlay)
	var coat := (Map3DUnits.meshes(he)[1] as MeshInstance3D).get_surface_override_material(0)
	assert_eq((coat.next_pass as ShaderMaterial).get_shader_parameter("realm_tint"),
		_soldiers_dye(repo, repo.resolve_realm("player_realm")), "and he wears his realm's colour")
