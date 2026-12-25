class_name CarryLoad
extends WordedRow
## A load a regiment's train can be packed with: a row of data/army/army_carry_loads.csv.

var days := 0   ## of supply
var pace_permille := 1000
var label := ""


static func of(line: CsvLine) -> CarryLoad:
	var out := CarryLoad.new()
	out.days = line.whole("days")
	out.pace_permille = line.whole("pace_permille")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
