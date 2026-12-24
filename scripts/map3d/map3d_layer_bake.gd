class_name Map3DLayerBake
extends RefCounted
## The build's baked static layers: rivers, roads,
## trails and bridges never move, so tools/map3d/bake_layers.gd saves their
## meshes beside the world (an ArrayMesh a layer, the bridges a MeshLibrary), one set per distinct step set of
## data/screens/ui/graphics_quality.csv, with layers/manifest.json naming the
## key each was baked under. The runtime uses a set only when it is complete
## and its key matches every input today; otherwise it builds as before.

## Versions the baked OUTPUT of the geometry scripts: the runtime key cannot see
## code (an exported build need not ship the .gd sources), so a change that can
## move the baked vertices bumps this and re-runs tools/map3d/bake_layers.gd.
## Those scripts: the layers' arrays_for / plan_for / bridge_meshes
## (map3d_layer_rivers.gd, map3d_layer_roads.gd), the river, bridge and ribbon
## builders (map3d_rivers.gd, map3d_bridges.gd, map3d_borders.gd), the pack ->
## world maths and the route smoothing (map3d_geometry.gd,
## scripts/kernel/map_geometry.gd), the context's heights (map3d_context.gd)
## and the tier's steps (map3d_quality_view.gd).
const FORMAT := 7
const LAYERS := ["rivers", "roads", "trails", "bridges"]
const KEYS := ["map3d_road_step_m", "map3d_river_mesh_step_m", "map3d_river_split_rise_m",
	"map3d_river_terrain_clear_m", "map3d_river_end_fade_m", "map3d_river_mouth_extend_w",
	"map3d_road_width_m", "map3d_trail_width_m", "map_route_smoothing_steps", "map3d_bridge_abut_m",
	"map3d_bridge_clear_m", "map3d_bridge_clear_per_width", "map3d_bridge_hump_m",
	"map3d_bridge_min_sin", "map3d_bridge_merge_m", "map3d_bridge_deck_step_m",
	"map3d_bridge_deck_m", "map3d_bridge_extra_w_m", "map3d_bridge_parapet_h_m",
	"map3d_bridge_parapet_w_m", "map3d_bridge_arch_max_m", "map3d_bridge_pier_m",
	"map3d_bridge_tile_m", "map3d_bridge_end_over_water_m", "map3d_bridge_max_drop_m",
	"map3d_bridge_cell_m"]



## The baked meshes of one step set.
class Meshes:
	var rivers: ArrayMesh
	var roads: ArrayMesh
	var trails: ArrayMesh
	var bridges: MeshLibrary

	## Each by its layer's name (LAYERS).
	func by_layer() -> Dictionary[String, Resource]:
		return {"rivers": rivers, "roads": roads, "trails": trails, "bridges": bridges}


## The meshes of `ctx`'s world at the steps of `qual`; `scene_dir` holds its rivers.json.
static func made(ctx: Map3DContext, scene_dir: String, qual: Map3DQualityView) -> Meshes:
	var rivers := Map3DLayerRivers.arrays_for(ctx, scene_dir, qual.river_step())
	var plan := Map3DLayerRoads.plan_for(ctx, rivers["courses"], qual.road_step())
	var out := Meshes.new()
	out.rivers = mesh_of(rivers["arrays"])
	out.roads = mesh_of(plan.roads)
	out.trails = mesh_of(plan.trails)
	out.bridges = Map3DLayerRoads.bridge_meshes(ctx, plan.bridges)
	return out


static func step_set(row: Dictionary) -> String:
	return "r%d_v%d" % [roundi(Map3DQuality.num(row, "road_step_mul") * 100.0),
		roundi(Map3DQuality.num(row, "river_step_mul") * 100.0)]


static func key(repo: DataRepository, scene_dir: String, row: Dictionary) -> String:
	var parts: Array = [FORMAT, step_set(row)]
	for k: String in KEYS:
		parts.append(repo.bal(k))
	parts.append(FileAccess.get_md5(scene_dir.path_join("rivers.json")))
	var data_dir := String((repo.maps.get(repo.map_id, {}) as Dictionary).get("data_dir", ""))
	parts.append(FileAccess.get_md5(data_dir.path_join("geography/routes.csv")))
	var built := ""
	var man := scene_dir.path_join("manifest.json")
	if FileAccess.file_exists(man):
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(man))
		if m is Dictionary:
			built = String((m as Dictionary).get("built_at", ""))
	parts.append(built)
	return var_to_str(parts).md5_text()


static func file(scene_dir: String, layer: String, row: Dictionary) -> String:
	return scene_dir.path_join("layers/%s_%s.res" % [layer, step_set(row)])


static func _manifest(scene_dir: String) -> Dictionary:
	var path := scene_dir.path_join("layers/manifest.json")
	if not FileAccess.file_exists(path):
		return {}
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return m if m is Dictionary else {}


static func complete(scene_dir: String, row: Dictionary, bake_key: String) -> bool:
	if String(_manifest(scene_dir).get(step_set(row), "")) != bake_key:
		return false
	for layer: String in LAYERS:
		if not ResourceLoader.exists(file(scene_dir, layer, row)):
			return false
	return true


static func load_all(scene_dir: String, row: Dictionary) -> Meshes:
	var out := Meshes.new()
	out.rivers = load(file(scene_dir, "rivers", row))
	out.roads = load(file(scene_dir, "roads", row))
	out.trails = load(file(scene_dir, "trails", row))
	out.bridges = load(file(scene_dir, "bridges", row))
	return out


static func save(scene_dir: String, row: Dictionary, bake_key: String, meshes: Meshes) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(scene_dir.path_join("layers")))
	var by_layer := meshes.by_layer()
	for layer in by_layer:
		var err := ResourceSaver.save(by_layer[layer], file(scene_dir, layer, row))
		if err != OK:
			return err
	var m := _manifest(scene_dir)
	m[step_set(row)] = bake_key
	var f := FileAccess.open(scene_dir.path_join("layers/manifest.json"), FileAccess.WRITE)
	if f == null:
		return ERR_CANT_OPEN
	f.store_string(JSON.stringify(m, "  "))
	f.close()
	return OK


static func mesh_of(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not arrays.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The view's rivers, roads, trails and bridges: the build's bake when it is
## complete and its key matches every input today, else built now.
## True when the bake was used. The roads must be bound to their lines.
static func build_layers(ctx: Map3DContext, cam: Map3DCameraView, qual: Map3DQualityView, scene_path: String, rivers: Map3DLayerRivers,
		roads: Map3DLayerRoads) -> bool:
	var dir := Map3DWorldLoader.data_dir(scene_path)
	var row := qual.q()
	if complete(dir, row, key(ctx.repo, dir, row)):
		var m := load_all(dir, row)
		rivers.build_baked(ctx, cam, m.rivers)
		roads.build_baked(m)
		return true
	if FileAccess.file_exists(dir.path_join("layers/manifest.json")):
		Map3DWorldLoader.warn_once("layers:" + dir,
			"Map3DLayerBake: %s/layers is stale for step set %s — built at load instead; run tools/map3d/bake_layers.gd"
			% [dir, step_set(row)])
	rivers.build(ctx, cam, scene_path, qual)
	roads.build(rivers.courses())
	return false
