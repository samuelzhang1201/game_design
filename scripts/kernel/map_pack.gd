class_name MapPack
extends RefCounted
## A world a campaign can open on: a row of data/world/maps.csv. Its tables lie in `data_dir`
## (MapPackLoader); a texture's path is "" for one the pack lacks.

const TABLE := "res://data/world/maps.csv"

var map_id := ""
var index_texture := ""
var province_texture := ""
var biome_texture := ""
var sea_texture := ""
var cell_texture := ""
var biome_weights := ""   ## of the four weight pictures, without "_0.png"
var relief_texture := ""
var data_dir := ""
var is_default := false   ## a fresh campaign opens on it
var map3d_dir := ""       ## where its 3D build lies (DataRepository.map3d_dir)


static func of(line: CsvLine) -> MapPack:
	var out := MapPack.new()
	out.map_id = line.text("map_id")
	out.index_texture = line.text("index_texture")
	out.province_texture = line.text("province_texture")
	out.biome_texture = line.text("biome_texture")
	out.sea_texture = line.text("sea_texture")
	out.cell_texture = line.text("cell_texture")
	out.biome_weights = line.text("biome_weights")
	out.relief_texture = line.text("relief_texture")
	out.data_dir = line.text("data_dir")
	out.is_default = line.text("is_default") == "1"
	var built := line.text("map3d_dir")
	out.map3d_dir = built if built != "" else built_in(out.map_id)
	return out


## The packs of the table by id, in its order, for tools that run before any repository loads.
static func all(table: String = TABLE) -> Dictionary[String, MapPack]:
	var out: Dictionary[String, MapPack] = {}
	DataCsv.read_lines(table, func(line: CsvLine) -> void:
		var pack := MapPack.of(line)
		out[pack.map_id] = pack)
	return out


## The id of the pack a fresh campaign opens on: the default one, else the table's first; "" for none.
static func first_of(packs: Dictionary[String, MapPack]) -> String:
	for id: String in packs:
		if packs[id].is_default:
			return id
	return packs.keys()[0] if not packs.is_empty() else ""


## Where the 3D build of a pack lies that names no other place.
static func built_in(id: String) -> String:
	return "res://assets/3D/terrain/%s" % id
