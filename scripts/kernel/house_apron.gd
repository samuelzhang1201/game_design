class_name HouseApron
extends RefCounted
## The skirt of one kind round a house's foot on the 3D map: a row of
## data/screens/map3d/map3d_aprons.csv.

var kind := ""   ## dirt or brick
var margin_m := 0.0   ## beyond the walls on every side
var lift_px := 0.0   ## over the ground, design px
var grid_n := 0   ## its grid is so many cells a side


static func of(line: CsvLine) -> HouseApron:
	var out := HouseApron.new()
	out.kind = line.text("kind")
	out.margin_m = line.number("margin_m")
	out.lift_px = line.number("lift_px")
	out.grid_n = line.whole("grid_n")
	return out
