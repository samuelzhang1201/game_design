class_name Map3DCampGround
extends RefCounted
## What a camp's facilities (Map3DUnitCamps) and a town's fires (Map3DLayerFires) keep off: the houses, the roads, trails and streets, the
## rivers, the woods and the sea of a built world. Worked out once, in the background (`of` reads
## only what never changes in a session), and kept in a grid, so a facility is compared with what
## stands near it. View-only.

## Finds the ground of a context's world in the background (FrameJob), once for everyone who asks
## (Map3DContext.clear_ground).
class Seeker:
	var __ground: Map3DCampGround
	var __job: FrameJob


	## The ground, null until it is found; asked for the first time, a thread sets out.
	func find(ctx: Map3DContext, road_step: float) -> Map3DCampGround:
		if __ground == null and (__job == null or not __job.pending):
			__job = FrameJob.new(FrameWork.For.NOW, __Survey.new(ctx, road_step), __take, "map3d camp ground")
			FrameShare.soon(ctx.share, __job)
		return __ground


	## Has it now, if it was asked for.
	func finish() -> void:
		if __job != null:
			__job.finish()


	func __take(ground: Map3DCampGround) -> void: __ground = ground


class __Survey extends FrameLabour:
	var __repo: DataRepository
	var __meta: Dictionary
	var __houses: Dictionary
	var __streets: Dictionary[String, Array]
	var __sea: Callable  ## holds the sea's picture and the world's measures (Map3DLayerRoads.sea_test)
	var __road_step: float

	func _init(ctx: Map3DContext, road_step: float) -> void:
		__repo = ctx.repo
		__meta = ctx.meta
		__houses = ctx.houses().merged(ctx.farms())  # parsed here: the context keeps them
		__streets = ctx.streets()
		__sea = Map3DLayerRoads.sea_test(ctx)
		__road_step = road_step

	func work() -> Map3DCampGround:
		return Map3DCampGround.of(__repo, __meta, __houses, __sea, __road_step, __streets)


const CELL_M := 64.0  ## the grid's cell, world metres

var at_sea := func(_p: Vector2) -> bool: return false  ## whether a world XZ lies out at sea (Map3DLayerRoads.sea_test)
var woods: Image  ## the build's canopy map, red where trees stand; null without one
var _boxes: Array[Rect2] = []
var _polygons: Array[PackedVector2Array] = []
var _cells: Dictionary = {}  ## Vector2i -> Array of the obstacles that reach into it, by index


## The ground of `repo`'s built world (`meta`), its `houses` (Map3DContext.houses and farms) and its routes
## sampled every `road_step` metres, and its settlements' `streets` (Map3DContext.streets).
static func of(repo: DataRepository, meta: Dictionary, houses: Dictionary, sea: Callable, road_step: float,
		streets: Dictionary[String, Array] = {}) -> Map3DCampGround:
	var out := Map3DCampGround.new()
	out.at_sea = sea
	var woods_path := repo.map3d_dir().path_join("bake/woods.png")
	out.woods = Image.load_from_file(woods_path) if FileAccess.file_exists(woods_path) else null
	for list: Array in houses.values():
		for h: Map3DHouse in list:
			var kind := repo.house_kind(h.type)
			var w := kind.width_m
			var d := kind.depth_m
			out.keep_off(Map3DHouseApron.corners(h, AABB(Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w, 1, d)), 0.0))
	for list: Array in streets.values():
		for street: Map3DStreets.Street in list:
			if street.rank == Map3DStreets.Rank.MARKET:
				out.keep_off(Map3DStreets.ring(street))
				continue
			for i in range(1, street.points.size()):
				out._keep_off_stretch(street.points[i - 1], street.points[i], street.half)
	for group: String in ["roads", "trails"]:
		var half := repo.bal("map3d_road_width_m" if group == "roads" else "map3d_trail_width_m") * 0.5
		for line: PackedVector2Array in Map3DBorders.route_lines(repo, meta, group, road_step):
			for i: int in range(1, line.size()):
				out._keep_off_stretch(line[i - 1], line[i], half)
	var path := repo.map3d_dir().path_join("rivers.json")
	if FileAccess.file_exists(path):
		for river in Map3DRivers.parse(FileAccess.get_file_as_string(path), repo.bal("map3d_river_split_rise_m")):
			var points := river.pos
			var widths := river.width
			for i: int in range(1, points.size()):
				out._keep_off_stretch(Vector2(points[i - 1].x, points[i - 1].z), Vector2(points[i].x, points[i].z),
					maxf(widths[i - 1], widths[i]) * 0.5)
	return out


## Nothing may be pitched over `polygon` (world XZ).
func keep_off(polygon: PackedVector2Array) -> void:
	var box := MapGeometry.bounds(polygon)
	for cell: Vector2i in _cells_of(box):
		if not _cells.has(cell):
			_cells[cell] = []
		(_cells[cell] as Array).append(_boxes.size())
	_boxes.append(box)
	_polygons.append(polygon)


func _keep_off_stretch(a: Vector2, b: Vector2, half: float) -> void:
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x) * half
	keep_off(PackedVector2Array([a - n - d * half, b - n + d * half, b + n + d * half, a + n - d * half]))


## Whether `polygon` lies over no obstacle.
func clear(polygon: PackedVector2Array) -> bool:
	var box := MapGeometry.bounds(polygon)
	for cell: Vector2i in _cells_of(box):
		for i: int in _cells.get(cell, []):
			if box.intersects(_boxes[i]) and not Geometry2D.intersect_polygons(polygon, _polygons[i]).is_empty():
				return false
	return true


## Whether trees stand at world XZ `p` of a world whose pack begins at `origin`.
func wooded(p: Vector2, origin: Vector2) -> bool:
	if woods == null or woods.is_empty():
		return false
	var pixel := Vector2i(((p - origin) / Map3DLayerThemes.FIELD_MAP_M_PER_TEXEL).floor())
	return Rect2i(Vector2i.ZERO, woods.get_size()).has_point(pixel) and woods.get_pixelv(pixel).r > 0.0


static func _cells_of(box: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var lo := Vector2i((box.position / CELL_M).floor())
	var hi := Vector2i((box.end / CELL_M).floor())
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			out.append(Vector2i(x, z))
	return out
