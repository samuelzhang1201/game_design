class_name MapCoords
extends RefCounted
## Where a point of the pack lies: in pack px, in whole metres (the pack's own measure, the
## distance_scale and distance_unit of map_info.csv), and on its graticule, Azgaar's
## mapCoordinates — the latitudes and longitudes the map's edges stand at — imported into
## map_info.csv as lat_n / lat_s / lon_w / lon_e. Pack px run east and SOUTH; latitude north. A
## pack imported before the rows existed spans the whole globe (and warns once). Pure.

static var _warned := false


static func bounds(repo: DataRepository) -> Dictionary:
	var info: Dictionary = repo.map_info
	if not info.has("lat_n") and not _warned:
		_warned = true
		push_warning("map_info.csv has no lat_n / lat_s / lon_w / lon_e: the graticule spans the globe (re-import, tools/map_import/NEW_MAP.md)")
	return {"lat_n": float(info.get("lat_n", "90")), "lat_s": float(info.get("lat_s", "-90")),
		"lon_w": float(info.get("lon_w", "-180")), "lon_e": float(info.get("lon_e", "180")),
		"w": float(info.get("width", "1")), "h": float(info.get("height", "1"))}


static func px_per_deg(repo: DataRepository) -> Vector2:
	var b := bounds(repo)
	return Vector2(float(b["w"]) / maxf(float(b["lon_e"]) - float(b["lon_w"]), 0.0001),
		float(b["h"]) / maxf(float(b["lat_n"]) - float(b["lat_s"]), 0.0001))


## (longitude, latitude) of a pack px.
static func lon_lat(repo: DataRepository, px: Vector2) -> Vector2:
	var b := bounds(repo)
	var k := px_per_deg(repo)
	return Vector2(float(b["lon_w"]) + px.x / k.x, float(b["lat_n"]) - px.y / k.y)


static func px_of(repo: DataRepository, lon: float, lat: float) -> Vector2:
	var b := bounds(repo)
	var k := px_per_deg(repo)
	return Vector2((lon - float(b["lon_w"])) * k.x, (float(b["lat_n"]) - lat) * k.y)


## The `deg`-degree cell holding `px`, counted from the map's north-west corner.
static func cell_of(repo: DataRepository, px: Vector2, deg: float) -> Vector2i:
	var s := px_per_deg(repo) * deg
	return Vector2i(floori(px.x / s.x), floori(px.y / s.y))


static func cell_rect(repo: DataRepository, cell: Vector2i, deg: float) -> Rect2:
	var s := px_per_deg(repo) * deg
	return Rect2(Vector2(cell) * s, s)


## Columns and rows of `deg` cells over the map; a part cell at an edge counts.
static func grid_size(repo: DataRepository, deg: float) -> Vector2i:
	var b := bounds(repo)
	var s := px_per_deg(repo) * deg
	return Vector2i(ceili(float(b["w"]) / s.x - 0.0001), ceili(float(b["h"]) / s.y - 0.0001))


## "24°N 51°E": whole degrees, a hemisphere letter each (0 is N and E).
static func format(ll: Vector2) -> String:
	var lat := roundi(ll.y)
	var lon := roundi(ll.x)
	return "%d°%s %d°%s" % [absi(lat), "S" if lat < 0 else "N", absi(lon), "W" if lon < 0 else "E"]


## Metres to one pack pixel, from the pack's own map_info.
static func metres_per_pack_px(repo: DataRepository) -> int:
	var per_unit := 1609 if String(repo.map_info.get("distance_unit", "km")) == "mi" else 1000
	return maxi(1, int(round(float(repo.map_info.get("distance_scale", "1")) * per_unit)))


static func pack_to_metres(repo: DataRepository, p: Vector2) -> Vector2i:
	var k := float(metres_per_pack_px(repo))
	return Vector2i(int(round(p.x * k)), int(round(p.y * k)))


static func metres_to_pack(repo: DataRepository, m: Vector2i) -> Vector2:
	var k := float(metres_per_pack_px(repo))
	return Vector2(float(m.x) / k, float(m.y) / k)


## Pack px per unit of the pack's own measure (map_info distance_scale is
## units per px), so the war_* sizes are in the measure the scale bar reads.
static func px_per_unit(repo: DataRepository) -> float:
	return 1.0 / maxf(float(repo.map_info.get("distance_scale", "1")), 0.0001)


## A column's letters, spreadsheet style: A..Z, then AA..AZ, BA.. (a 10°
## series runs past Z).
static func column_letters(col: int) -> String:
	var out := ""
	var n := col + 1
	while n > 0:
		out = char(65 + (n - 1) % 26) + out
		@warning_ignore("integer_division")  # whole letters
		n = (n - 1) / 26
	return out


## True when two points are no more than `metres` apart (whole numbers).
static func within_m(a: Vector2i, b: Vector2i, metres: int) -> bool:
	var dx := int(b.x) - int(a.x)
	var dy := int(b.y) - int(a.y)
	return dx * dx + dy * dy <= metres * metres


## A direction as a whole degree 0..359 (0 along +x, 90 along +y).
static func facing_deg(normal: Vector2) -> int:
	return posmod(int(round(rad_to_deg(atan2(normal.y, normal.x)))), 360)


## A facing back as a unit direction in the same frame.
static func facing_vector(deg: int) -> Vector2:
	return Vector2.from_angle(deg_to_rad(float(deg)))


## Squared distance in whole numbers.
static func dist2(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return d.x * d.x + d.y * d.y


## A facing in words for the scroll and the receipts: the compass point and
## the bearing, a message: 90 -> "S (180°)".
static func compass_words(deg: int) -> Dictionary:
	var bearing := posmod(deg + 90, 360)
	var points := ["n", "ne", "e", "se", "s", "sw", "w", "nw"]
	var idx := int(round(float(bearing) / 45.0)) % 8
	return Msg.make("army.facing", {"point": Msg.make("army.compass." + String(points[idx])), "bearing": bearing})
