extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

func test_every_bound_realm_has_an_approved_texture() -> void:
	var repo := SuiteData.repo()
	var table := load("res://assets/2D/flags/realms/national_flags.tres") as ArtTable
	assert_not_null(table)
	if table == null: return
	assert_eq(table.art.size(), 7)
	for slot: String in repo.realm_bindings:
		if slot == "rebel_realm":
			continue   # it holds no town until a revolt is fought, and its cloth is not made yet (#1232)
		assert_not_null(Map3DNationalFlag.texture_for(repo, table, repo.resolve_realm(slot)), slot)
	assert_null(Map3DNationalFlag.texture_for(repo, table, "unbound"))

func test_city_flag_follows_current_province_owner() -> void:
	var repo := SuiteData.repo()
	var state := GameState.new()
	var burg: String = repo.burgs.keys()[0]
	var province := repo.province_of_burg(burg)
	var owner := Map3DNationalFlag.city_realm(repo, state, burg)
	var next := repo.resolve_realm("player_realm")
	if next == owner: next = repo.resolve_realm("raider_realm")
	state.province_owner[province] = next
	assert_eq(Map3DNationalFlag.city_realm(repo, state, burg), next)
	assert_eq(Map3DNationalFlag.city_realm(repo, null, burg), owner)

func test_roof_mount_is_a_real_mesh_vertex() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(4, 8, 6)
	var top := Map3DCityFlags.roof_top(box)
	assert_eq(top.y, 4.0)
	assert_eq(absf(top.x), 2.0)
	assert_eq(absf(top.z), 3.0)

func test_distant_conquest_does_not_hide_city_flag_after_zooming_back() -> void:
	var repo := SuiteData.repo()
	var context := Map3DContext.new(repo, {})
	context.cam.distance = repo.bal("map3d_lod_houses_m") * 2.0
	var houses := Map3DLayerHouses.new()
	add_child_autofree(houses)
	houses.bind(context, context.cam, context.game)
	var flags := Map3DCityFlags.new()
	add_child_autofree(flags)
	flags.flag_scene = load("res://scenes/models/flags/national_standard.tscn")
	flags.realm_flags = load("res://assets/2D/flags/realms/national_flags.tres")
	flags.bind(context, context.cam, context.game, houses)
	var code: String = repo.burgs.keys()[0]
	var h := Map3DHouse.new("cottage_a")
	h.seat = Vector2.ZERO
	flags.sync([code], {code: [h]})
	flags._process(0.0)
	assert_false(flags.visible)
	context.cam.distance = 1000.0
	flags._process(0.0)
	assert_true(flags.visible)
	assert_true((flags._flags[code] as Node3D).visible, "admitted flag returns without panning")

func test_same_realm_flags_share_the_cloth_material() -> void:
	var scene := load("res://scenes/models/flags/national_standard.tscn") as PackedScene
	var flags := load("res://assets/2D/flags/realms/national_flags.tres") as ArtTable
	var first := scene.instantiate() as Map3DNationalFlag
	var second := scene.instantiate() as Map3DNationalFlag
	add_child_autofree(first); add_child_autofree(second)
	first.set_texture(flags.of("player_realm"))
	second.set_texture(flags.of("player_realm"))
	assert_same(first.cloth.material_override, second.cloth.material_override)
