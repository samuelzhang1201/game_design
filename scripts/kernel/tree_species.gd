class_name TreeSpecies
extends RefCounted
## A species of the 3D map's woods: a row of data/screens/map3d/map3d_tree_species.csv, which the
## bake (tools/map3d/bake_trees.py) reads too.

var kind := 0   ## its number in the bake's trees.bin
var name := ""
var enabled := false
var habit := ""   ## where it grows: wood, bank, garden, hedge, hedgerow or lone
var conifer := false
var cells: PackedInt32Array   ## of the crown atlas
var crowns := 0   ## trees a clump
var spread_m := 0.0   ## how far they stand from its foot
var size := 1.0
var tint_lo := Color.WHITE
var tint_hi := Color.WHITE
var in_row := false   ## its crowns stand in a line, a hedge's
var far_m := 0.0   ## drawn no farther, 0 as the woods
var sway := 0.0   ## in the wind: 0 a stone, 1 a tree


static func of(line: CsvLine) -> TreeSpecies:
	var out := TreeSpecies.new()
	out.kind = line.whole("kind")
	out.name = line.text("name")
	out.enabled = line.flag("enabled")
	out.habit = line.text("habit")
	out.conifer = line.text("form") == "conifer"
	out.cells = __cells(line)
	out.crowns = line.whole("crowns")
	out.spread_m = line.number("spread_m")
	out.size = line.number("size")
	out.tint_lo = Color(line.text("tint_lo"))
	out.tint_hi = Color(line.text("tint_hi"))
	out.in_row = line.flag("row")
	out.far_m = line.number("far_m")
	out.sway = line.number("sway")
	return out


## All that its clumps are drawn by: what a kept wood is known by (Map3DLayerTrees).
func look() -> Array:
	return [kind, enabled, conifer, cells, crowns, spread_m, size, tint_lo, tint_hi, in_row, far_m, sway]


static func __cells(line: CsvLine) -> PackedInt32Array:
	var out := PackedInt32Array()
	for cell in line.parts("cells"):
		if not cell.is_valid_int():
			line.wrong("cells", "\"%s\" is no cell" % cell)
		out.append(cell.to_int())
	return out
