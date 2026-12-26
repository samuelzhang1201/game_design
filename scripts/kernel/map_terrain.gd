class_name MapTerrain
extends RefCounted
## The pack's Voronoi cells as ground: which cells are water, a cell's hub and
## reach. Pure geometry over the repository. How the land is PAINTED (biome
## tints, relief shade, the vertex-coloured mesh) is TerrainPaint, in
## scripts/common/ — the kernel reads no colour.

## Azgaar's convention: cells below this height are water.
const SEA_LEVEL := 20.0
## The groups of the pack's routes that are roads on land -> what each is as ground.
const ROAD_GROUPS := {"roads": "road", "trails": "trail"}

static func is_water(cell: Dictionary) -> bool:
	return String(cell.get("water", "")) != ""

## Open water — the sea, not a lake.
static func is_sea(cell: Dictionary) -> bool:
	var kind := String(cell.get("water", ""))
	return kind != "" and kind != "lake"

## The fan's hub: the mean of the cell's vertices (Voronoi cells are convex,
## so it lies inside).
static func cell_center(repo: DataRepository, cell: Dictionary) -> Vector2:
	var ids: PackedInt32Array = cell["vertex_ids"]
	if ids.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for id in ids:
		sum += repo.vertices[id] as Vector2
	return sum / float(ids.size())

## How far the cell reaches from its hub, on average: the mean distance from
## the centre to its own vertices. MapEconomy.land_grid takes its bucket reach from it.
static func cell_radius(repo: DataRepository, cell: Dictionary) -> float:
	var ids: PackedInt32Array = cell["vertex_ids"]
	if ids.is_empty():
		return 0.0
	var here := cell_center(repo, cell)
	var sum := 0.0
	for id in ids:
		sum += here.distance_to(repo.vertices[id] as Vector2)
	return sum / float(ids.size())
