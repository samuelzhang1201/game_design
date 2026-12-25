class_name HeightTier
extends RefCounted
## A band of the ground's height: a row of data/army/army_height_supply.csv. A blank one is the
## plains, where supply costs what it costs.

var tier := "plains"
var min_height := 0           ## the least height of a cell in it, in the pack's units
var supply_permille := 1000   ## of a regiment's monthly use of supply


static func of(line: CsvLine) -> HeightTier:
	var out := HeightTier.new()
	out.tier = line.text("tier")
	out.min_height = line.whole("min_height")
	out.supply_permille = line.whole("supply_permille")
	return out
