extends SessionTest
## The world cache: a screen switch frees the view but
## not its 44 MB world; the next view re-parents it. At most one world, lent
## to one view at a time.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_world_cache").path_join("test_map3d_cache_world.tscn")
var _other := RunDir.dir("map3d_world_cache").path_join("test_map3d_cache_other.tscn")
var _terrain := RunDir.dir("map3d_world_cache").path_join("test_map3d_cache_terrain.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	session.run(&"start_campaign", [42])
	for path: String in [_fixture, _other]:
		var root := Node3D.new()
		root.set_meta("map3d_world", WORLD)
		var packed := PackedScene.new()
		packed.pack(root)
		ResourceSaver.save(packed, path)
		root.free()
	# A world with a real Terrain3D whose collision is on, as a build saves it.
	var world := Node3D.new()
	world.set_meta("map3d_world", WORLD)
	var t: Node3D = ClassDB.instantiate("Terrain3D")
	t.name = "Terrain3D"
	t.set("collision_mode", 1)
	# A build's terrain carries its assets (tools/map3d/build_terrain.gd saves
	# terrain_assets.tres beside the scene). Without them Terrain3D loads its
	# asset list from an empty path as the world re-enters a tree, and the
	# re-parent this file tests prints "Error loading resource: ''".
	t.set("assets", ClassDB.instantiate("Terrain3DAssets"))
	world.add_child(t)
	t.owner = world
	var ps := PackedScene.new()
	ps.pack(world)
	ResourceSaver.save(ps, _terrain)
	world.free()


func after_each() -> void:
	Map3DWorldCache.clear()


func after_all() -> void:
	Map3DWorldCache.clear()


func _view(path: String = _fixture) -> Map3DView:
	var v := map_view(path)
	v.size = Vector2(800, 450)
	add_child(v)
	v.activate()
	return v


func _world_of(v: Map3DView) -> Node:
	return v._world.get_node("WorldSlot").get_child(0)


func test_a_new_view_reuses_the_last_views_world() -> void:
	var v1 := _view()
	var w1 := _world_of(v1)
	v1.free()
	assert_eq(Map3DWorldCache.held(), _fixture)
	assert_false(Map3DWorldCache.lent())
	assert_true(is_instance_valid(w1), "kept, not freed")
	var v2 := _view()
	assert_true(is_same(_world_of(v2), w1), "re-parented, not reloaded")
	assert_true(Map3DWorldCache.lent())
	v2.free()


func test_a_second_live_view_gets_its_own_world() -> void:
	var v1 := _view()
	var v2 := _view()
	assert_false(is_same(_world_of(v1), _world_of(v2)), "never one world in two views")
	var w2 := _world_of(v2)
	v2.free()
	assert_false(is_instance_valid(w2), "the spare copy is dropped")
	assert_true(Map3DWorldCache.lent(), "v1 still holds the cached one")
	v1.free()


func test_another_pack_drops_the_old_world() -> void:
	var v1 := _view()
	var w1 := _world_of(v1)
	v1.free()
	var v2 := _view(_other)
	assert_false(is_instance_valid(w1), "one world at most")
	assert_eq(Map3DWorldCache.held(), _other)
	v2.free()


## GameRoot's swap queue_frees the old screen and builds the new one in the
## same frame: the old view hands its world over first (release_world), or
## the new view would find it still lent and reload.
func test_a_released_view_hands_its_world_to_the_next_in_the_same_frame() -> void:
	var v1 := _view()
	var w1 := _world_of(v1)
	v1.release_world()
	assert_false(v1.is_loaded(), "the old view no longer draws the world")
	var v2 := _view()
	assert_true(is_same(_world_of(v2), w1), "handed over, not reloaded")
	v1.free()
	assert_true(is_instance_valid(w1), "the dying view gives nothing back")
	assert_true(is_same(_world_of(v2), w1))
	assert_true(Map3DWorldCache.lent())
	v2.free()


func _collision(v: Map3DView) -> int:
	return int(_world_of(v).get_node("Terrain3D").get("collision_mode"))


## Terrain3D collision is unused (nothing raycasts the terrain), and its body
## outliving the old view's physics space crashes a re-parent: an opened
## world has it OFF, and it stays off across take -> give_back -> take.
func test_an_opened_world_has_no_terrain_collision() -> void:
	var v1 := _view(_terrain)
	var w1 := _world_of(v1)
	assert_eq(_collision(v1), 0, "off once opened")
	await wait_process_frames(2)
	v1.free()
	assert_eq(int(w1.get_node("Terrain3D").get("collision_mode")), 0, "off while kept")
	var v2 := _view(_terrain)
	assert_true(is_same(_world_of(v2), w1), "re-parented")
	await wait_process_frames(2)
	assert_eq(_collision(v2), 0, "never switched back on")
	v2.free()


## A saved world whose ground is one region, red, 7 m high.
func _red_ground() -> String:
	var dir := RunDir.dir("map3d_world_cache_ground")
	var t: Node3D = ClassDB.instantiate("Terrain3D")
	t.name = "Terrain3D"
	t.set("collision_mode", 0)
	t.set("assets", ClassDB.instantiate("Terrain3DAssets"))
	add_child(t)
	var data := t.get("data") as Object
	data.call("add_region_blankp", Vector3.ZERO)
	var region := data.call("get_regionp", Vector3.ZERO) as Object
	(region.call("get_color_map") as Image).fill(Color.RED)
	(region.call("get_height_map") as Image).fill(Color(7.0, 0.0, 0.0))
	region.set("modified", true)
	data.call("save_directory", dir)
	t.free()
	var world := Node3D.new()
	world.set_meta("map3d_world", WORLD)
	t = ClassDB.instantiate("Terrain3D")
	t.name = "Terrain3D"
	t.set("assets", ClassDB.instantiate("Terrain3DAssets"))
	t.set("data_directory", dir)
	world.add_child(t)
	t.owner = world
	var packed := PackedScene.new()
	packed.pack(world)
	var path := dir.path_join("world.tscn")
	ResourceSaver.save(packed, path)
	world.free()
	return path


## What the shader alone reads is not held in main memory too, and neither the heights nor
## the textures suffer from it, not in the next view either.
func test_a_views_world_lets_its_colour_images_go() -> void:
	var path := _red_ground()
	var v1 := _view(path)
	var w1 := _world_of(v1)
	var data := w1.get_node("Terrain3D").get("data") as Object
	assert_eq((data.call("get_color_maps") as Array).size(), 1)
	assert_eq((data.call("get_color_maps")[0] as Image).get_size(), Vector2i.ONE)
	assert_almost_eq(float(data.call("get_height", Vector3(20, 0, 20))), 7.0, 0.01)
	var colours: RID = data.call("get_color_maps_rid")
	assert_true(colours.is_valid())
	v1.free()
	var v2 := _view(path)
	assert_true(is_same(_world_of(v2), w1), "re-parented")
	assert_eq(data.call("get_color_maps_rid") as RID, colours, "the textures are not made again")
	v2.free()


## The editor's preview and the bake's tools open a world that may be saved.
func test_a_world_opened_by_the_loader_keeps_its_colours() -> void:
	var w := Map3DWorldLoader.instance(_red_ground())
	add_child_autofree(w)
	var maps: Array = (w.get_node("Terrain3D").get("data") as Object).call("get_color_maps")
	assert_eq((maps[0] as Image).get_pixel(5, 5), Color.RED)


## A world let go and opened again (GameRoot lets it go as it leaves the tree) stands on the same ground.
func test_the_same_scene_opened_again_reads_no_houses_again() -> void:
	var csv := session.kernel.data.map3d_dir() + "/bake/houses.csv"
	var once := Map3DWorldLoader.instance(_fixture)
	var first := Map3DAssetCache.houses(csv, once)
	var farms := Map3DAssetCache.farms(csv, once)
	once.free()
	var again: Node3D = autofree(Map3DWorldLoader.instance(_fixture))
	assert_true(is_same(Map3DAssetCache.houses(csv, again), first), "one parse for a scene")
	assert_true(is_same(Map3DAssetCache.farms(csv, again), farms))
	assert_false(is_same(Map3DAssetCache.houses(csv, autofree(Map3DWorldLoader.instance(_other))), first), "another scene, another parse")
	Map3DAssetCache.clear()


func test_another_world_gets_the_houses_without_the_first_ones_seats() -> void:
	var csv := session.kernel.data.map3d_dir() + "/bake/houses.csv"
	var a: Node3D = autofree(Node3D.new())
	var b: Node3D = autofree(Node3D.new())
	var first := Map3DAssetCache.houses(csv, a)
	var code: String = first.keys()[0]
	first[code][0].seat = Vector2(3, 4)
	assert_true(is_same(Map3DAssetCache.houses(csv, a), first), "one parse for a world")
	var second := Map3DAssetCache.houses(csv, b)
	assert_eq(second.size(), first.size())
	assert_false((second[code][0] as Map3DHouse).seat.is_finite(), "a seat is read off its own world's ground")
	Map3DAssetCache.clear()
