class_name Map3DAssetCache
extends RefCounted
## What every 3D view loads and none of them changes, kept between views,
## as Map3DWorldCache keeps the world: a screen switch frees its
## view, and the next one would load it all again — the regiments' and couriers'
## .glb models (~0.5 s), the house meshes (~1.1 s),
## the bake's houses.csv (~0.26 s) and the woods' clumps (Map3DLayerTrees,
## ~0.5 s; kept there, by its own inputs) — ~2.4 s a swap, measured.
##
## Only what is read-only is kept: a view still makes its OWN nodes and its
## own materials (the house tints, the weather's uniforms on them), so two
## views never share a material the other one writes.

static var _scenes: Dictionary = {}   # path -> PackedScene, null when missing
static var _models: Dictionary[String, HouseModel] = {}   # by path, null when missing
static var _houses_key := ""
static var _houses_ground := ""  # the ground the kept rows are seated on (__ground_of)
static var _houses: Dictionary = {}
static var _farms: Dictionary = {}
static var _streets_key := ""
static var _streets: Dictionary[String, Array] = {}
static var _quays_key := ""
static var _quays: Dictionary[String, Array] = {}


## The PackedScene at `path`, loaded once; null when there is none.
static func scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
	return _scenes[path]


## What is drawn of a house type's scene: its first MeshInstance3D's mesh, and the material each
## surface wears there (its override, edited in the scene, else the mesh's own).
class HouseModel:
	var mesh: Mesh
	var materials: Array[Material] = []

	func _init(shown: MeshInstance3D) -> void:
		mesh = shown.mesh
		for i in mesh.get_surface_count():
			materials.append(shown.get_active_material(i))


## The model of a house type's scene at `path` (its <type>.tscn, which inherits the .glb), loaded
## once; null when there is none.
static func house_model(path: String) -> HouseModel:
	if not _models.has(path):
		var packed := scene(path)
		var out: HouseModel
		if packed != null:
			var node := packed.instantiate()
			var shown := Map3DHouses.first_mesh_instance(node)
			if shown != null:
				out = HouseModel.new(shown)
			node.free()
		_models[path] = out
	return _models[path]


## The settlements' houses at `csv_path` (Map3DHouses.load_csv), parsed once per
## file version and ground. The rows carry each house's seat on `world`'s ground
## (Map3DLayerHouses.refresh writes `_seat` into them), so another ground gets
## a parse of its own: a seat sampled on one world's terrain is never read on
## another's. The same scene opened again is the same ground. One ground is kept,
## like Map3DWorldCache's one world, and no untouched copy beside it: the rows are
## some 40 MB, a parse a quarter of a second, and another world is far slower to
## open than that.
static func houses(csv_path: String, world: Node3D) -> Dictionary:
	var key := "%s@%d" % [csv_path, FileAccess.get_modified_time(csv_path)]
	var ground := __ground_of(world)
	if key != _houses_key or ground != _houses_ground:
		_houses_key = key
		_houses_ground = ground
		var all := Map3DHouses.load_csv(csv_path)
		_houses = Map3DHouses.only(all, false)
		_farms = Map3DHouses.only(all, true)
	return _houses


## Whose ground `world` is: its scene's, so every copy opened from one scene shares it; its own
## when it was not opened from a scene.
static func __ground_of(world: Node3D) -> String:
	if world == null:
		return ""
	return world.scene_file_path if world.scene_file_path != "" else str(world.get_instance_id())


## The farmsteads and mills of the same file (Map3DHouses.LONE), kept with its settlements.
static func farms(csv_path: String, world: Node3D) -> Dictionary:
	houses(csv_path, world)
	return _farms


## The bake's streets at `csv_path` (Map3DStreets.load_csv), parsed once per file version.
static func streets(csv_path: String, place: Callable) -> Dictionary[String, Array]:
	var key := "%s@%d" % [csv_path, FileAccess.get_modified_time(csv_path)]
	if key != _streets_key:
		_streets_key = key
		_streets = Map3DStreets.load_csv(csv_path, place)
	return _streets


## The bake's quays at `csv_path` (Map3DQuays.load_csv), parsed once per file version.
static func quays(csv_path: String, place: Callable) -> Dictionary[String, Array]:
	var key := "%s@%d" % [csv_path, FileAccess.get_modified_time(csv_path)]
	if key != _quays_key:
		_quays_key = key
		_quays = Map3DQuays.load_csv(csv_path, place)
	return _quays


## Forget everything (a test that rebuilds an asset in place).
static func clear() -> void:
	_scenes.clear()
	_models.clear()
	_houses_key = ""
	_houses_ground = ""
	_houses = {}
	_farms = {}
	_streets_key = ""
	_streets = {}
	_quays_key = ""
	_quays = {}
