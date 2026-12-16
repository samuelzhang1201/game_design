class_name Map3DDustGround
extends Resource
## What dust the ground gives a march (Map3DLayerDust): how much rises and in what colour, by
## what the column treads — a road, the ground's own texture, water — and by the weather lying
## on it. Edited on the world's Dust node. Presentation only: read from the map's drawn ground,
## never from the rules.

## How much a road or a trail gives, 0..1; it wins over the ground it crosses.
@export_range(0.0, 1.0) var road := 1.0
## How much each ground texture gives (Terrain3DTextureAsset names, tools/map3d/build_terrain.gd
## TEXTURES): bare earth whole, stubble and corn less, grass and the woods' floor half.
@export var by_texture: Dictionary[String, float] = {
	"dirt_floor": 1.0, "excavated_soil_wall": 1.0, "sand_03": 0.9, "p2_scree": 0.7,
	"aerial_upland": 0.65, "p2_ridge": 0.65, "p3_rock_face": 0.6,
	"g2_crop_a": 0.75, "g2_crop_b": 0.75,
	"g2_meadow_a": 0.5, "g2_meadow_b": 0.5, "g2_meadow_c": 0.5, "g2_upturf_a": 0.5, "g2_upturf_b": 0.5,
	"dry_decay_leaves": 0.5, "aerial_canopy": 0.5, "p2_snow": 0.7}
## The share of it left on ground wet through or deep in mud.
@export_range(0.0, 1.0) var wet_share := 0.04
## How much lying snow gives, whatever is under it.
@export_range(0.0, 1.0) var snow := 0.7
## The lit side of the dust, off earth and off snow.
@export var earth_color := Color("B8A383")
@export var snow_color := Color("E3E9EF")

## The texture that is snow the year round.
const SNOW_TEXTURE := "p2_snow"
## A ground with no terrain to read (a map not built): grass.
const PLAIN := 0.5

var _ctx: Map3DContext
var _weather: Map3DLayerWeather
## The pack's pixels a road or trail crosses (and their neighbours: a column is wider than its
## road), and those a river runs through.
var _roads: BitMap
var _water: BitMap


func bind(ctx: Map3DContext, weather: Map3DLayerWeather) -> void:
	_ctx = ctx
	_weather = weather
	var land := ctx.repo.routes.values().filter(func(r: Dictionary) -> bool: return String(r["group"]) in ["roads", "trails"])
	_roads = _crossed(land)
	_roads.grow_mask(1, Rect2i(Vector2i.ZERO, _roads.get_size()))
	_water = _crossed(ctx.repo.rivers.values())


## What rises at a world XZ: rgb the dust's colour, a how much of it (0 none .. 1 whole).
func at(xz: Vector2) -> Color:
	if _on(_water, xz) or _ctx.height_at(xz) <= float(_ctx.meta.get("sea_y", 0.0)):
		return Color(earth_color, 0.0)
	var got := _texture_at(xz)
	var share := road if _on(_roads, xz) else got.x
	var look := _weather.look_at(xz) if _weather != null else Color(0, 0, 0, 0)
	var white := maxf(look.b, got.y)
	share = lerpf(share * lerpf(1.0, wet_share, maxf(look.r, look.g)), snow, white)
	return Color(earth_color.lerp(snow_color, white), share)


## The ground texture's (share, how much of it is snow) at a world XZ.
func _texture_at(xz: Vector2) -> Vector2:
	if _ctx.terrain == null or _ctx.terrain.get("data") == null or _ctx.terrain.get("assets") == null:
		return Vector2(PLAIN, 0.0)
	var id: Vector3 = _ctx.terrain.data.get_texture_id(Vector3(xz.x, 0.0, xz.y))  # (base, overlay, the overlay's share)
	if is_nan(id.x):
		return Vector2(PLAIN, 0.0)
	return _of_id(int(id.x)).lerp(_of_id(int(id.y)), id.z)


func _of_id(id: int) -> Vector2:
	var list: Array = _ctx.terrain.assets.texture_list
	var key := String(list[id].name) if id >= 0 and id < list.size() else ""
	return Vector2(by_texture.get(key, PLAIN), 1.0 if key == SNOW_TEXTURE else 0.0)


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
