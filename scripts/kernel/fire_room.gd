class_name FireRoom
extends RefCounted
## How far a town's open fire keeps from a building of one type: a row of
## data/screens/map3d/map3d_fire_room.csv.

var type := ""   ## a HouseKind's, or `default` for every type with no row of its own
var clear_m := 0.0
var great_clear_m := 0.0   ## a great fire


static func of(line: CsvLine) -> FireRoom:
	var out := FireRoom.new()
	out.type = line.text("type")
	out.clear_m = line.number("clear_m")
	out.great_clear_m = line.number("great_clear_m")
	return out
