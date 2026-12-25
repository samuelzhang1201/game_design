class_name HouseKind
extends RefCounted
## A type of building of the 3D map: a row of data/screens/map3d/map3d_houses.csv, which the bake
## (tools/map3d/) reads too. The mesh it is drawn with is GameArt's HOUSE_MODELS.

var type := ""
var role := ""   ## house, landmark, barn, pier, ship or wall
var weight := 0.0   ## how often the bake picks it
var footprint_m := 0.0   ## its longer side
var width_m := 0.0   ## across its front
var depth_m := 0.0
var height_m := 0.0
var roof := ""   ## a colour of terrain_palette.csv
var min_group := ""   ## the least settlement it stands in
var seat := ""   ## what it stands on (Map3DHouses.seat_of)
var apron := false   ## whether it wears a HouseApron


static func of(line: CsvLine) -> HouseKind:
	var out := HouseKind.new()
	out.type = line.text("type")
	out.role = line.text("role")
	out.weight = line.number("weight")
	out.footprint_m = line.number("footprint_m")
	out.width_m = line.number("width_m")
	out.depth_m = line.number("depth_m")
	out.height_m = line.number("height_m")
	out.roof = line.text("roof")
	out.min_group = line.text("min_group")
	out.seat = line.text("seat")
	out.apron = line.flag("apron")
	return out


## Whether its houses are drawn each from its model: not a town's walls, gates and towers, which
## Map3DLayerWalls builds.
func has_model() -> bool:
	return seat != "wall"
