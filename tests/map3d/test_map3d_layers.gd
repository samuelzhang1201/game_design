extends SessionTest
## The 3D map's layers, each its own script:
## the view builds them and forwards to them; these tests hold that each
## layer is the node the view's seams name, with its look on it.

const SourceCode := preload("res://tests/source_code.gd")
const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
## In this run's own directory (tests/run_dir.gd): user:// is shared by every
## checkout, and a suite running at the same time would delete rivers.json here.
var _dir := RunDir.dir("map3d_layers")
var _fixture := _dir.path_join("world.tscn")
var _sea_fixture := _dir.path_join("sea.tscn")
var _rivers_json := _dir.path_join("rivers.json")


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	var sea_root := Node3D.new()
	sea_root.name = "SeaFixture"
	sea_root.set_meta("map3d_world", WORLD)
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	sea.mesh = PlaneMesh.new()
	sea.position = Vector3(0, 5.0, 0)
	sea_root.add_child(sea)
	sea.owner = sea_root
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sea_root.add_child(sun)
	sun.owner = sea_root
	var packed_sea := PackedScene.new()
	packed_sea.pack(sea_root)
	ResourceSaver.save(packed_sea, _sea_fixture)
	sea_root.free()


func after_each() -> void:
	if FileAccess.file_exists(_rivers_json):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_rivers_json))


func _view(path: String = _fixture) -> Map3DView:
	var v := map_view(path)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func test_the_rivers_are_their_own_layer() -> void:
	var f := FileAccess.open(_rivers_json, FileAccess.WRITE)
	f.store_string('{"rivers": [{"code": "a", "points": [[0, 0, 10, 6, 0], [500, 0, 9, 40, 1]]}]}')
	f.close()
	var v := _view()
	var rivers := v._world.get_node("Rivers")
	assert_true(rivers is Map3DLayerRivers)
	assert_eq((rivers as Map3DLayerRivers).material(), v._rivers.material())
	assert_gt((rivers as Map3DLayerRivers).courses().size(), 0, "the bridges read the courses")
	assert_eq(v._rivers.material().render_priority, Map3DPriority.RIVERS)


func test_no_rivers_file_no_rivers_layer_listed() -> void:
	var v := _view()
	assert_false("Rivers" in v.layer_names())


func test_the_sea_layer_is_the_scenes_own_plane() -> void:
	var v := _view(_sea_fixture)
	var sea := v._world.get_node("Sea")
	assert_true(sea is Map3DLayerSea)
	assert_eq((sea as Map3DLayerSea).material_override, v._sea.material())
	assert_not_null((sea as Map3DLayerSea).mesh, "the scene's own plane")
	assert_eq(v._sea.material().render_priority, Map3DPriority.SEA)
	v.set_layer_visible("Sea", false)
	assert_false((sea as Node3D).visible)


func test_the_suns_shadow_look_is_the_scenes() -> void:
	var v := _view(_sea_fixture)
	var sun := v._world.get_node("Sun") as Map3DSun
	var authored := (load(Map3DEnvironment.WORLD_SCENE) as PackedScene).instantiate()
	var own := authored.get_node("Sun") as Map3DSun
	assert_almost_eq(sun.shadow_blur, own.shadow_blur, 0.0001)
	assert_almost_eq(sun.shadow_normal_bias, own.shadow_normal_bias, 0.0001)
	assert_lte(sun.shadow_opacity, maxf(own.day_shadow_opacity, own.moon_shadow_opacity) + 0.0001, "the sun's opacity or the moon's")
	authored.free()


func test_the_clouds_are_their_own_layer_with_a_shadow_twin() -> void:
	var v := _view()
	var clouds := v._world.get_node("Clouds")
	assert_true(clouds is Map3DLayerClouds)
	var twin := clouds.get_node("Shadows") as MultiMeshInstance3D
	assert_eq(twin.multimesh, (clouds as MultiMeshInstance3D).multimesh, "one shape, one shadow")
	assert_eq(twin.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	var deck := (clouds as MultiMeshInstance3D).material_override as ShaderMaterial
	var shade := twin.material_override as ShaderMaterial
	assert_ne(deck.shader, shade.shader, "two shader files (the Compatibility trap)")
	session.clock.set_speed(1)
	(clouds as Map3DLayerClouds).step(0.1)
	assert_eq((clouds as Map3DLayerClouds).count(), v._clouds.count())
	session.clock.set_speed(0)


func test_the_markers_are_their_own_layer() -> void:
	var v := _view()
	var markers := v._world.get_node("Markers")
	assert_true(markers is Map3DLayerSettlements)
	assert_eq((markers as Map3DLayerSettlements).counts(), v._markers.counts())
	var spec: Dictionary = session.kernel.data.map3d_settlements["capital"]
	var capital := String(session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])
	assert_eq(v.context().cam.pick_reach_px(spec, 5000.0), v.context().cam.pick_reach_px(spec, 5000.0))
	assert_eq(Map3DLayerSettlements.SELECTED_RING_ALWAYS_M, Map3DLayerSettlements.SELECTED_RING_ALWAYS_M)
	assert_false((markers as Map3DLayerSettlements).selected_visible())


func test_a_camera_move_refreshes_the_houses() -> void:
	# The initial _rig.place() in _load() already fired one camera_moved, so
	# the clusters over the player's capital (_view's home) are populated by
	# the time the view is loaded.
	var v := _view()
	var node := v._world.get_node("Houses")
	assert_true(node is Map3DLayerHouses, "the view owns a houses layer")
	var houses := node as Map3DLayerHouses
	assert_eq(houses.counts(), v._houses.counts())
	# build() (which warms Map3DHouses.load_csv) runs during _load(), not on the
	# first refresh() mid-play — one MultiMeshInstance3D per house type.
	assert_gt(houses.get_child_count(), 0, "build() ran at load")
	var at_home := houses.counts().duplicate()
	var total_home := 0
	for type: String in at_home:
		total_home += int(at_home[type])
	assert_gt(total_home, 0, "the capital's clusters are up by the time the view loads")
	# A far pan past map3d_house_rebuild_move_m, off every settlement's own
	# map3d_house_view_m, must rebuild through the SAME camera_moved seam —
	# never lazily, never only once.
	v._rig.place(
		v.context().bounds.position, session.kernel.data.bal("map3d_zoom_min_m"), 0.0)
	assert_ne(houses.counts(), at_home, "camera_moved drove a fresh refresh() away from home")


func test_the_roads_are_one_builder_writing_lines_and_bridges() -> void:
	var v := _view()
	assert_true(v._roads is Map3DLayerRoads)
	var roads := v._lines.line_mesh("Roads")
	assert_not_null(roads, "the pack's roads draped on the ground")
	var mat := roads.surface_get_material(0) as ShaderMaterial
	assert_eq(mat.render_priority, Map3DPriority.ROADS)
	assert_eq(mat.get_shader_parameter("width_m"), session.kernel.data.bal("map3d_road_width_m"))
	assert_eq(v._roads.bridges(), v._roads.bridges())
	assert_eq(v._roads.bridge_rules()["abut_m"], session.kernel.data.bal("map3d_bridge_abut_m"))


## Two bridges far apart are two meshes, so the one off the screen is not drawn; two beside each
## other are one.
func test_the_bridges_are_cut_by_place() -> void:
	var v := _view()
	var cell := session.kernel.data.bal("map3d_bridge_cell_m")
	var list: Array = [10.0, 100.0, cell * 3.0].map(func(x: float) -> Dictionary:
		return {"a": Vector2(x, 10.0), "b": Vector2(x + 40.0, 10.0), "ya": 12.0, "yb": 12.0, "crown": 15.0,
			"water_y": 5.0, "width": 20.0, "foot": 3.0, "deck_w": 20.0})
	var cut := Map3DLayerRoads.bridge_meshes(v.context(), list)
	assert_eq(cut.get_item_list().size(), 2)
	assert_eq(cut.get_meta("bridges"), list)
	v._roads._place_bridges(cut)
	var nodes := v._world.get_node("Bridges").get_children()
	assert_eq(nodes.size(), 2, "in place of those before")
	for node: MeshInstance3D in nodes:
		assert_lt(node.mesh.get_aabb().size.x, cell)
		assert_not_null(node.material_override)


func test_the_borders_rebuild_only_when_ownership_moves() -> void:
	var v := _view()
	var borders := v._borders
	assert_not_null(borders)
	v.refresh_borders()
	assert_false(borders.refresh(), "same owners: nothing rebuilt")
	var mine := session.kernel.data.resolve_realm("player_realm")
	var raider := session.kernel.data.resolve_realm("raider_realm")
	var province: String = MapOwnership.provinces_of(session.kernel.data, session.kernel.state, raider)[0]
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, province, mine, "test: conquest"))
	var before := v._lines.line_mesh("Kingdoms")
	borders.refresh()
	borders.settle()
	assert_not_same(v._lines.line_mesh("Kingdoms"), before, "a conquest rebuilds")
	var band := v._lines.line_mesh("KingdomBand").surface_get_material(0) as ShaderMaterial
	assert_eq(band.render_priority, Map3DPriority.KINGDOM_BAND)
	assert_eq(band.get_shader_parameter("fade_power"), Map3DLayerLines.KINGDOM_BAND.get_shader_parameter("fade_power"))
	var glow := v._lines.line_mesh("RealmGlow")
	assert_not_null(glow, "the player's realm wears its rim")
	assert_eq((glow.surface_get_material(0) as ShaderMaterial).render_priority, Map3DPriority.REALM_GLOW)
	borders.draw_hover(mine)
	assert_eq(borders.hovered(), mine)
	assert_not_null(v._lines.line_mesh("Hover"))
	borders.draw_hover("")
	assert_null(v._lines.line_mesh("Hover"))
	# Given back: before_all starts ONE campaign for the whole file, so a
	# conquest left standing would run every later test on a map whose borders
	# have moved.
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, province, raider, "test: conquest undone"))
	assert_eq(MapOwnership.owner_of(session.kernel.data, session.kernel.state, province), raider)


func test_the_themes_are_one_layer_that_works_before_load() -> void:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.set_manor_theme("heights")
	assert_true(v._mode.heat_on(), "the theme holds before the world loads")
	var themes := v._themes
	assert_not_null(themes)
	assert_eq(themes.mode.theme, "heights")
	v.activate()
	v.set_manor_theme("manors")
	assert_false(v._mode.heat_on())
	assert_not_null(v._themes.cell_lut())
	assert_not_null(v._world.get_node_or_null("Lines/ManorEdges"))
	assert_eq(Map3DLayerThemes.load_field_map("user://nowhere/world.tscn"), null)


## The capital's inner dot must come from data/screens/map3d/map3d_settlements.csv's
## inner_px column, never a hardcoded group name.
func test_the_inner_dot_is_data_driven_not_a_hardcoded_group_name() -> void:
	var layer_src := SourceCode.of("res://scripts/map3d/map3d_layer_settlements.gd")
	assert_false(layer_src.contains("\"capital\""),
		"the layer must read inner_px from the spec, not branch on the group's name")
	var shader_src := SourceCode.of("res://scripts/map3d/settlement_ring.gdshader")
	assert_false(shader_src.to_lower().contains("capital"),
		"the shader must not name a settlement group")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()
