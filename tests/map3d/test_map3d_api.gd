extends SessionTest
## Map3DView's outward contract: the signals the screens connect to, and how
## its entry points behave on a bare fixture world. Its methods are not pinned
## here: a name that moves to a layer leaves no forwarder behind, every caller
## is rewritten, and a typed caller fails to compile when it is missed.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_api").path_join("test_map3d_api_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}

const SIGNALS := {"object_selected": 1, "province_selected": 1, "country_hovered": 1,
	"army_menu_requested": 2, "king_menu_requested": 1, "ground_clicked": 2,
	"ground_menu_requested": 2}


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	v.refresh_borders()
	return v


func test_the_signals_are_kept() -> void:
	var v := map_view(_fixture)
	add_child_autofree(v)
	for key: String in SIGNALS:
		assert_true(v.has_signal(key), key)
		for s: Dictionary in v.get_signal_list():
			if String(s["name"]) == key:
				assert_eq((s["args"] as Array).size(), int(SIGNALS[key]), key + " arguments")


func test_an_empty_line_has_no_mesh() -> void:
	var v := _view()
	assert_null(v._lines.line_mesh("Selection"), "nothing selected: no mesh, not an empty one")
	assert_null(v._lines.line_mesh("Hover"), "nothing hovered: no mesh")
	assert_null(v._lines.line_mesh("NoSuchLine"))
	assert_not_null(v._lines.line_mesh("Kingdoms"))


func test_create_takes_a_fixture_path() -> void:
	var v := _view()
	assert_true(v.is_loaded(), "a bare Node3D with map3d_world meta is a world")
	assert_eq(Map3DView.scene_path_for("no_such_pack"), "res://scenes/map3d/worlds/no_such_pack.tscn")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()
