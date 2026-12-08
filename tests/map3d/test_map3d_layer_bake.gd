extends SessionTest
## Static layers baked by the build (spec 2026-09-20 §2): rivers, roads,
## trails and bridges never move, so tools/map3d/bake_layers.gd saves their
## meshes per step set; the view uses them only when every input matches.

const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
## In this run's own directory (tests/run_dir.gd): user:// is shared by every
## checkout, and a suite running at the same time emptied this one.
var _dir := RunDir.dir("bake_fixture")


func before_each() -> void:
	session.run(&"start_campaign", [42])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir + "/layers"))
	var root := Node3D.new()
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _dir + "/world.tscn")
	root.free()
	var f := FileAccess.open(_dir + "/rivers.json", FileAccess.WRITE)
	f.store_string('{"rivers": [{"code": "a", "points": [[0, 0, 10, 6, 0], [500, 0, 9, 40, 1]]}]}')
	f.close()


func after_each() -> void:
	Map3DWorldCache.clear()
	var dir_abs := ProjectSettings.globalize_path(_dir)
	for f: String in DirAccess.get_files_at(dir_abs + "/layers"):
		DirAccess.remove_absolute(dir_abs + "/layers/" + f)
	for f: String in DirAccess.get_files_at(dir_abs):
		DirAccess.remove_absolute(dir_abs + "/" + f)


func _bake() -> void:
	var ctx := Map3DContext.new(session.kernel.data, WORLD)
	var row := Map3DQuality.row(session.kernel.data, "high")
	ctx.quality = row
	var rv := Map3DLayerRivers.arrays_for(ctx, _dir)
	var rd := Map3DLayerRoads.plan_for(ctx, rv["courses"])
	var meshes := {"rivers": Map3DLayerBake.mesh_of(rv["arrays"]),
		"roads": Map3DLayerBake.mesh_of(rd["Roads"]), "trails": Map3DLayerBake.mesh_of(rd["Trails"]),
		"bridges": Map3DLayerRoads.bridge_mesh(ctx, rd["bridges"])}
	assert_eq(Map3DLayerBake.save(_dir, row, Map3DLayerBake.key(session.kernel.data, _dir, row), meshes), OK)


func _view() -> Map3DView:
	var v := Map3DView.create(session.kernel.data, _dir + "/world.tscn")
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


## A step set names a tier's road and river steps (r<road ×100>_v<river ×100>),
## so two tiers share a bake exactly when they share those steps.
func test_the_step_sets() -> void:
	var re := RegEx.create_from_string("^r\\d+_v\\d+$")
	for tier: String in session.kernel.data.graphics_quality:
		var row := Map3DQuality.row(session.kernel.data, tier)
		assert_not_null(re.search(Map3DLayerBake.step_set(row)), tier)
		for other: String in session.kernel.data.graphics_quality:
			var o := Map3DQuality.row(session.kernel.data, other)
			var same := is_equal_approx(Map3DQuality.num(row, "road_step_mul"), Map3DQuality.num(o, "road_step_mul")) \
				and is_equal_approx(Map3DQuality.num(row, "river_step_mul"), Map3DQuality.num(o, "river_step_mul"))
			assert_eq(Map3DLayerBake.step_set(row) == Map3DLayerBake.step_set(o), same, tier + " / " + other)


func test_the_key_follows_its_inputs() -> void:
	var row := Map3DQuality.row(session.kernel.data, "high")
	var k1 := Map3DLayerBake.key(session.kernel.data, _dir, row)
	assert_eq(Map3DLayerBake.key(session.kernel.data, _dir, row), k1, "stable")
	var was: float = session.kernel.data.balance["map3d_bridge_abut_m"]
	session.kernel.data.balance["map3d_bridge_abut_m"] = float(was) + 1.0
	assert_ne(Map3DLayerBake.key(session.kernel.data, _dir, row), k1)
	session.kernel.data.balance["map3d_bridge_abut_m"] = was
	assert_ne(Map3DLayerBake.key(session.kernel.data, _dir, Map3DQuality.row(session.kernel.data, "low")), k1)


func test_a_view_uses_a_matching_bake() -> void:
	_bake()
	var v := _view()
	var rivers := v.world().get_node("Rivers") as MeshInstance3D
	assert_true(rivers.mesh.resource_path.ends_with(".res"), "the baked rivers")
	assert_eq(rivers.material_override, v.river_material())
	assert_true(v.line_mesh("Roads").resource_path.ends_with(".res"), "the baked roads")


func test_a_stale_bake_is_ignored() -> void:
	_bake()
	var was: float = session.kernel.data.balance["map3d_bridge_abut_m"]
	session.kernel.data.balance["map3d_bridge_abut_m"] = float(was) + 1.0
	var v := _view()
	var rivers := v.world().get_node("Rivers") as MeshInstance3D
	assert_eq(rivers.mesh.resource_path, "", "built at runtime")
	session.kernel.data.balance["map3d_bridge_abut_m"] = was


## The runtime key cannot see the geometry code: a change to it must bump FORMAT.
func test_the_geometry_code_is_the_one_the_format_names() -> void:
	var text := ""
	for path: String in Map3DLayerBake.GEOMETRY_SOURCES:
		assert_true(FileAccess.file_exists(path), path)
		text += FileAccess.get_file_as_string(path)
	assert_eq(text.md5_text(), Map3DLayerBake.GEOMETRY_MD5,
		"geometry code changed: update GEOMETRY_MD5, and if the BAKED VERTICES can differ "
		+ "bump Map3DLayerBake.FORMAT too and re-run tools/map3d/bake_layers.gd "
		+ "(an editor-only edit — a @tool line, preview code, a comment — updates the md5 alone)")
