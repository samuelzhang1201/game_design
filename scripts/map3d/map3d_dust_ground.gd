class_name Map3DDustGround
extends Resource
## What dust the ground gives a march (Map3DLayerDust): how much rises and how white, by what
## the column treads — a road, the ground's own texture, water — and by the weather lying
## on it. Edited on the world's Dust node. Presentation only: read from the map's drawn ground,
## never from the rules.

## How much a road or a trail gives, 0..1; it wins over the ground it crosses.
@export_range(0.0, 1.0) var road := 1.0
## How much each ground texture gives, IN THE ORDER of its Terrain3D id (tools/map3d/
## build_terrain.gd TEXTURES; Terrain3D frees its own list of names once it draws): bare earth
## whole, stubble and corn less, grass and the woods' floor about half.
@export var by_texture: Dictionary[String, float] = {
	"p3_rock_face": 0.6, "g2_meadow_a": 0.55, "dry_decay_leaves": 0.55, "dirt_floor": 1.0,
	"aerial_upland": 0.65, "excavated_soil_wall": 1.0, "sand_03": 0.9, "aerial_canopy": 0.55,
	"p2_snow": 0.7, "g2_crop_a": 0.85, "g2_meadow_b": 0.55, "g2_meadow_c": 0.55,
	"g2_upturf_a": 0.55, "g2_upturf_b": 0.55, "g2_crop_b": 0.85, "p2_scree": 0.7, "p2_ridge": 0.65}
## The share of it left on ground wet through or deep in mud.
@export_range(0.0, 1.0) var wet_share := 0.04
## How much lying snow gives, whatever is under it.
@export_range(0.0, 1.0) var snow := 0.7

## The texture that is snow the year round.
const SNOW_TEXTURE := "p2_snow"
## A ground with no terrain to read (a map not built): grass.
const PLAIN := 0.55

var _ctx: Map3DContext
var _weather: Map3DLayerWeather
## The pack's pixels a road or trail crosses (and their neighbours: a column is wider than its
## road), and those a river runs through.
var _roads: BitMap
var _water: BitMap
## `by_texture` by id: (share, 1 for snow).
var _of_id := PackedVector2Array()


func bind(ctx: Map3DContext, weather: Map3DLayerWeather) -> void:
	_ctx = ctx
	_weather = weather
	_of_id.clear()
	for key: String in by_texture:
		_of_id.append(Vector2(by_texture[key], 1.0 if key == SNOW_TEXTURE else 0.0))
	var land := ctx.repo.routes.values().filter(func(r: Dictionary) -> bool: return String(r["group"]) in ["roads", "trails"])
	_roads = _crossed(land)
	_roads.grow_mask(1, Rect2i(Vector2i.ZERO, _roads.get_size()))
	_water = _crossed(ctx.repo.rivers.values())


## What rises at a world XZ: (how much, 0 none .. 1 whole; how white, 0 earth .. 1 snow's powder).
func at(xz: Vector2) -> Vector2:
	if _on(_water, xz) or _ctx.height_at(xz) <= float(_ctx.meta.get("sea_y", 0.0)):
		return Vector2.ZERO
	var got := _texture_at(xz)
	var share := road if _on(_roads, xz) else got.x
	var look := _weather.look_at(xz) if _weather != null else Color(0, 0, 0, 0)
	var white := maxf(look.b, got.y)
	share = lerpf(share * lerpf(1.0, wet_share, maxf(look.r, look.g)), snow, white)
	return Vector2(share, white)


## The ground texture's (share, how much of it is snow) at a world XZ.
func _texture_at(xz: Vector2) -> Vector2:
	if _ctx.terrain == null or _ctx.terrain.get("data") == null:
		return Vector2(PLAIN, 0.0)
	var id: Vector3 = _ctx.terrain.data.get_texture_id(Vector3(xz.x, 0.0, xz.y))  # (base, overlay, the overlay's share)
	if is_nan(id.x):
		return Vector2(PLAIN, 0.0)
	return _row(int(id.x)).lerp(_row(int(id.y)), id.z)


func _row(id: int) -> Vector2:
	return _of_id[id] if id >= 0 and id < _of_id.size() else Vector2(PLAIN, 0.0)


func _on(mask: BitMap, xz: Vector2) -> bool:
	var px := Vector2i(_ctx.to_pack(xz))
	return Rect2i(Vector2i.ZERO, mask.get_size()).has_point(px) and mask.get_bitv(px)


## The pack pixels the `lines` (rows with a pack-px `polyline`) run through.
func _crossed(lines: Array) -> BitMap:
	var mask := BitMap.new()
	var pack: Array = _ctx.meta.get("pack_px", [1, 1])
	mask.create(Vector2i(int(pack[0]), int(pack[1])))
	var box := Rect2i(Vector2i.ZERO, mask.get_size())
	for row: Dictionary in lines:
		var line: PackedVector2Array = row["polyline"]
		for i in range(1, line.size()):
			for px: Vector2i in Geometry2D.bresenham_line(Vector2i(line[i - 1]), Vector2i(line[i])):
				if box.has_point(px):
					mask.set_bitv(px, true)
	return mask
