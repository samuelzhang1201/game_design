class_name Map3DWorldLoader
extends RefCounted
## Opens a pack's BUILT world (tools/map3d) for the view. The build is DATA —
## terrain, meta, rivers, fields; the sun, the sky, the sea and the framing
## shots belong to the view's authored scene (and to tools/map3d/shoot.gd). An
## older build that still carries its own Sun, Environment, Sea and cameras has
## them removed on load, so a world never holds two suns or
## two skies.
##
## The world SCENE lives in scenes/map3d/worlds/<map>.tscn and its DATA in
## the pack's map3d_dir (assets/ holds no scene) — `data_dir`
## is the one place that joins them; a world anywhere else (a test fixture)
## keeps its data beside it.
##
## A build also writes `manifest.json` into its data dir (its
## format version, meta and build time), and
## `status` says honestly why there is no 3D map — missing, stale (built by an
## older pipeline, or the manifest describes another world), bad (damaged) —
## with `notice_text` naming the command that fixes it. A build with no
## manifest (an older build, and every test fixture) is `legacy` and loads.

## The build's format: 2 is data only (build_terrain.gd writes it into the
## `map3d_world` meta); an older build has none and is stripped on load.
const FORMAT_VERSION := 2
## What a build before format 2 put beside the terrain.
const OLD_BUILD_NODES := ["Sun", "Environment", "Sea", "Camera3D", "CameraMid", "CameraNear"]
## What the view says for each state it cannot load, `%s` the map id.
const NOTICES := {
	"missing": "The 3D map has not been built for this map.\nRun tools/map3d/build_pack.sh --map %s (see tools/map3d/README.md).",
	"stale": "This 3D map was built by an older pipeline.\nRebuild it: tools/map3d/build_pack.sh --map %s",
	"bad": "This 3D map's build is damaged.\nRebuild it: tools/map3d/build_pack.sh --map %s",
}
## The warnings already given, so a missing optional input is said once.
static var _warned: Dictionary = {}
## Each world scene a threaded `request` brought in (scene path ->
## PackedScene), held so `status` and `instance` take it without reading the
## file again; Map3DWorldCache.clear lets them go. Main thread only: a worker
## thread only ever runs ResourceLoader's own threaded load.
static var _packed: Dictionary = {}


## Start reading the world at `scene_path` on a worker thread (the boot asks,
## so the title's live map opens without a stall; without sub-threads, see BootLoads):
## `is_ready` says when it is in; `status` / `instance` take it then, or wait
## for it. False when there is no such file.
static func request(scene_path: String) -> bool:
	if _packed.has(scene_path) or not ResourceLoader.exists(scene_path):
		return _packed.has(scene_path)
	if ResourceLoader.load_threaded_get_status(scene_path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return ResourceLoader.load_threaded_request(scene_path, "PackedScene") == OK
	return true


## Whether the world at `scene_path` can be taken without waiting on a thread.
static func is_ready(scene_path: String) -> bool:
	return ResourceLoader.load_threaded_get_status(scene_path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS


## The PackedScene at `scene_path`: the threaded load's when one was asked
## (waiting for it if it is still running, then kept), else read now; null
## when there is none.
static func packed(scene_path: String) -> PackedScene:
	if _packed.has(scene_path):
		return _packed[scene_path]
	if ResourceLoader.load_threaded_get_status(scene_path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		var ps := ResourceLoader.load_threaded_get(scene_path) as PackedScene
		if ps != null:
			_packed[scene_path] = ps
		return ps
	return load(scene_path) as PackedScene if ResourceLoader.exists(scene_path) else null


## Let go of the world scenes a `request` brought in.
static func forget() -> void:
	_packed.clear()


## Whether the build at `scene_path` can be opened: `{state, why, manifest}`,
## state "ok" | "legacy" (no manifest; loads) | "missing" | "stale" | "bad".
static func status(scene_path: String) -> Dictionary:
	if not ResourceLoader.exists(scene_path):
		return {"state": "missing", "why": scene_path + " is not built", "manifest": {}}
	var mpath := data_dir(scene_path).path_join("manifest.json")
	if not FileAccess.file_exists(mpath):
		warn_once("legacy:" + scene_path,
			"Map3DWorldLoader: %s has no manifest.json (a build from before 2026-09-20)" % scene_path)
		return {"state": "legacy", "why": "", "manifest": {}}
	var json := JSON.new()  # parse() reports through its return, parse_string() prints an error
	if json.parse(FileAccess.get_file_as_string(mpath)) != OK or not (json.data is Dictionary):
		return {"state": "bad", "why": "manifest.json is not a JSON object", "manifest": {}}
	var m: Dictionary = json.data
	var v := int(m.get("format_version", 0))
	if v != FORMAT_VERSION:
		return {"state": "stale", "why": "built by pipeline v%d; the game reads v%d" % [v, FORMAT_VERSION],
			"manifest": m}
	var sm := scene_meta(scene_path)
	if sm.is_empty():
		return {"state": "bad", "why": "the scene's root carries no map3d_world", "manifest": m}
	var mm: Variant = m.get("meta", {})
	if not (mm is Dictionary) or not same_meta(mm, sm):
		return {"state": "stale", "why": "manifest.json describes another world than the scene",
			"manifest": m}
	return {"state": "ok", "why": "", "manifest": m}


## Where the world at `scene_path` keeps its data (manifest, rivers, bake,
## layers, Terrain3D regions): a pack's world in scenes/map3d/worlds/<id>.tscn
## keeps it in that pack's map3d_dir; any other world beside itself.
static func data_dir(scene_path: String) -> String:
	if scene_path.get_base_dir() == DataRepository.MAP3D_WORLDS:
		return DataRepository.map3d_dir_of(scene_path.get_file().get_basename())
	return scene_path.get_base_dir()


## The root's map3d_world meta, read from the packed scene without instancing
## it (the load is kept; instance() reuses it).
static func scene_meta(scene_path: String) -> Dictionary:
	var ps := packed(scene_path)
	if ps == null:
		return {}
	var st := ps.get_state()
	if st.get_node_count() == 0:
		return {}
	for i in st.get_node_property_count(0):
		if st.get_node_property_name(0, i) == &"metadata/map3d_world":
			var value: Variant = st.get_node_property_value(0, i)
			return value if value is Dictionary else {}
	return {}


## The notice for a state the view cannot load (an unknown state reads "bad").
static func notice_text(state: String, map_id: String) -> String:
	return String(NOTICES.get(state, NOTICES["bad"])) % map_id


## Two map3d_world metas describe the same world (JSON turns 2560 into 2560.0).
static func same_meta(a: Dictionary, b: Dictionary) -> bool:
	for key: String in ["m_per_px", "sea_y"]:
		if not is_equal_approx(float(a.get(key, 0.0)), float(b.get(key, 0.0))):
			return false
	for key: String in ["pack_origin", "pack_px"]:
		var x: Variant = a.get(key, [])
		var y: Variant = b.get(key, [])
		if not (x is Array and y is Array) or (x as Array).size() != (y as Array).size():
			return false
		for i in (x as Array).size():
			if not is_equal_approx(float(x[i]), float(y[i])):
				return false
	return true


## push_warning once per `key` (until clear_warnings).
static func warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)


static func clear_warnings() -> void:
	_warned.clear()


## The world at `scene_path`, stripped and with its own terrain material, or
## null when the file is missing or is not a built world (no `map3d_world` meta).
static func instance(scene_path: String) -> Node3D:
	if not ResourceLoader.exists(scene_path):
		return null
	var ps := packed(scene_path)
	var w: Node3D = ps.instantiate() as Node3D if ps != null else null
	if w == null or not w.has_meta("map3d_world"):
		if w != null:
			w.free()
		return null
	strip_old_build(w)
	own_terrain_material(w)
	no_collision(w)
	return w


## Removes an old build's sun, sky, sea and framing cameras (none in format 2).
static func strip_old_build(world: Node3D) -> void:
	for node_name: String in OLD_BUILD_NODES:
		var n := world.get_node_or_null(node_name)
		if n != null:
			world.remove_child(n)
			n.free()


## Each instance gets its OWN terrain material: the loaded one is shared, and
## with it the first view's teardown would leave the second's ground untinted.
static func own_terrain_material(world: Node3D) -> void:
	for t in world.find_children("*", "Terrain3D", true, false):
		var m: Resource = t.get("material")
		if m != null:
			t.set("material", m.duplicate(true))


## Terrain3D collision OFF: nothing raycasts the terrain (a pick meets the
## ground through Map3DGeometry.ground_hit), and Terrain3D 1.0.2 keeps its
## collision body across a tree exit, so a kept world re-parented into a new
## view would free that body after the old view's physics space has died, which
## crashes the engine. Terrain3D 1.0.2 ignores the mode
## off the tree (it reads 1 again), so it is set as each terrain first enters
## one; once off it stays off across every later exit and entry.
static func no_collision(world: Node3D) -> void:
	for t in world.find_children("*", "Terrain3D", true, false):
		if "collision_mode" in t:
			t.tree_entered.connect(_collision_off.bind(t), CONNECT_ONE_SHOT)


static func _collision_off(terrain: Node) -> void:
	terrain.set("collision_mode", 0)


## The ground's colours are read by the shader alone, from the copy Terrain3D makes in video
## memory as the world first enters a tree; the images it was made of stay in main memory
## (0.35 MB a region) and nothing asks for them again: a world that leaves its tree and comes
## back keeps its regions and its textures. So a world that is only LOOKED at lets them go
## once the copy is made. The heights and the controls stay (height_at reads both). Never for
## a world that may be saved (the editor's preview, the bake's tools): the regions would be
## written without their colours.
static func forget_colour_images(world: Node3D) -> void:
	for t in world.find_children("*", "Terrain3D", true, false):
		t.tree_entered.connect(_colour_images_off.bind(t), CONNECT_ONE_SHOT)


static func _colour_images_off(terrain: Node) -> void:
	var data := terrain.get("data") as Object
	if data == null or not (data.call("get_color_maps_rid") as RID).is_valid():
		return
	var blank := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	# the same Image is held by the region and by the list, so its contents go, not the reference
	for image: Image in data.call("get_color_maps"):
		image.copy_from(blank)
