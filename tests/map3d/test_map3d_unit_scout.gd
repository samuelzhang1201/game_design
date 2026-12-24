extends SessionTest
## The scouting fan on the 3D map: a marching crown land unit with men draws a faint sector on the
## ground ahead of its piece (Map3DUnitScout), at the radius the kernel sweeps
## (30 km cavalry, 15 km infantry, at 50 m a pack px over 1000 m a pack px),
## across the arc of +-60 degrees about its heading. Never a standing unit's,
## a foe's, a ghost's. Hand-computed: 30000 x 50 / 1000 = 1500, 15000 -> 750.

const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_unit_scout").path_join("test_map3d_unit_scout_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	Map3DView.world_override = _fixture


func before_each() -> void:
	session.run(&"start_campaign", [42])


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func _crown() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and ArmySystem.headcount(session.kernel.data, r) > 0:
			out.append(String(r["regiment_code"]))
	return out


func test_world_radius_is_the_engines_metres_over_the_packs_scale() -> void:
	var repo := SuiteData.repo()
	assert_eq(ArmyRoute.metres_per_pack_px(repo), 1000, "the pack's measure")
	assert_almost_eq(Map3DUnitScout.world_radius(repo, WORLD, 30000), 1500.0, 0.001, "cavalry")
	assert_almost_eq(Map3DUnitScout.world_radius(repo, WORLD, 15000), 750.0, 0.001, "infantry")
	assert_eq(int((repo.army_scouting["cavalry"] as Dictionary)["scout_km"]), 30)
	assert_eq(int((repo.army_scouting["infantry"] as Dictionary)["scout_km"]), 15)


## The shader reads a point's share of the arc and of the radius off its UV.
func test_every_fan_is_one_lattice_of_arc_and_radius_shares() -> void:
	var arrays := Map3DUnitScout.lattice(6, 24).surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert_eq(uvs.size(), 7 * 25, "(rings+1)(spokes+1) vertices")
	assert_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 6 * 24 * 6)
	assert_almost_eq(uvs[0], Vector2(-1.0, 0.0), Vector2.ONE * 0.0001, "from one side at the apex")
	assert_almost_eq(uvs[6 * 25 + 12], Vector2(0.0, 1.0), Vector2.ONE * 0.0001, "the heading, on the rim")
	assert_almost_eq(uvs[6 * 25 + 24], Vector2(1.0, 1.0), Vector2.ONE * 0.0001, "to the other side")


func test_only_a_marching_crown_unit_gets_a_fan() -> void:
	var v := _view()
	v.set_military(true)
	var units := v._units as Map3DLayerUnits
	var codes := _crown()
	assert_gt(codes.size(), 1)
	var code: String = codes[0]
	var r := Units.row(session.kernel.data, code, session.kernel.state)
	v.look_at_pack(Vector2(float(r["x"]), float(r["y"])), Map3DGeometry.distance_for_bar(session.kernel.data, v._ctx.meta, session.kernel.data.bal("map3d_unit_symbol_leave_scale") * 0.5, v._ctx.cam.view_size.y))
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).order = ArmySystem.ORDER_STANDBY)
	units.step(0.0)
	assert_eq(units.scout_codes(), [], "a standing crown unit sweeps nothing")
	var here := ArmyRoute.pack_to_metres(session.kernel.data, Vector2(float(r["x"]), float(r["y"])))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march_m(session.kernel.data, st, code, here + Vector2i(40000, 0)))
	units.step(0.0)
	assert_eq(units.scout_codes(), [code], "a marching one has its fan, and only it")
	var fan := units.get_node_or_null(Map3DUnitScout.PREFIX + code.replace(":", "_")) as MeshInstance3D
	assert_not_null(fan, "a sibling of the pieces under the Units node")
	var look := fan.material_override as ShaderMaterial
	assert_same(look.shader, Map3DUnitScout.MATERIAL.shader)
	assert_eq(look.get_shader_parameter("colour"), Map3DUnitScout.MATERIAL.get_shader_parameter("colour"), "its look is the .tres")
	assert_eq(look.get_shader_parameter("sea_y"), 5.0, "laid on this map's ground")
	assert_almost_eq(float(fan.get_instance_shader_parameter("radius")), Map3DUnitScout.world_radius(session.kernel.data,
		WORLD, int(Sighting.scout_shape(session.kernel.data, session.kernel.state, code)["r_m"])), 0.001)
	assert_null(fan.owner, "never saved")
	assert_almost_eq(float(fan.get_instance_shader_parameter("half_arc")), deg_to_rad(60.0), 0.0001)
	assert_eq(float(fan.get_instance_shader_parameter("phase")), Map3DUnitScout.phase_of(code), "phase hashed from the code")
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).order = ArmySystem.ORDER_STANDBY)
	units.step(0.0)
	assert_eq(units.scout_codes(), [], "it stops, the fan goes")
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march_m(session.kernel.data, st, code, here + Vector2i(40000, 0)))
	units.step(0.0)
	units.set_shown(false)
	assert_eq(units.scout_codes(), [], "a put-away view stands no fan")


func test_a_seen_foe_gets_no_fan() -> void:
	var v := _view()
	v.set_military(true)
	var units := v._units as Map3DLayerUnits
	var crown := _crown()
	var r := Units.row(session.kernel.data, crown[0], session.kernel.state)
	v.look_at_pack(Vector2(float(r["x"]), float(r["y"])), 2500.0)
	session.fixture(func(st: GameState) -> void:
		for code: Variant in st.foes:
			Regiment.edit_of(st, code).order = ArmySystem.ORDER_MARCH)
	units.step(0.0)
	for code: String in units.scout_codes():
		assert_false(session.kernel.state.foes.has(code), "%s is a foe" % code)
	assert_eq(Sighting.scout_shape(session.kernel.data, session.kernel.state, String(session.kernel.state.foes.keys()[0]) if not session.kernel.state.foes.is_empty() else "x"), {})


func test_a_fan_goes_with_its_piece_and_keeps_its_mesh() -> void:
	var repo := SuiteData.repo()
	var host := Node3D.new()
	add_child_autofree(host)
	var s := Map3DUnitScout.new()
	var want: Dictionary[String, Map3DUnitScout.Fan] = {}
	for code: String in ["A", "B"]:
		want[code] = Map3DUnitScout.Fan.new()
		want[code].r_m = 15000 if code == "A" else 30000
		want[code].arc_deg = 120
	s.sync(host, repo, WORLD, want, 6, 24)
	var node := s.fan_node("A")
	var mesh := node.mesh
	assert_same(s.fan_node("B").mesh, mesh, "one lattice for all")
	want["A"].at = Vector2(3, 4)
	want["A"].yaw = 0.5
	s.sync(host, repo, WORLD, want, 6, 24)
	assert_eq(node.position, Vector3(3, 0, 4))
	assert_almost_eq(node.rotation.y, 0.5, 0.0001)
	assert_same(node.mesh, mesh, "the shader lays it on the ground: nothing is built again")
	s.sync(host, repo, WORLD, {} as Dictionary[String, Map3DUnitScout.Fan], 6, 24)
	assert_eq(s.codes(), [], "a unit no longer wanted loses its fan")
