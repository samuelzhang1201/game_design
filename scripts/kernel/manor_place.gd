class_name ManorPlace
extends RefCounted
## The manor of a land cell: a row of a map pack's political/manors.csv (MapManors).

var cell_id := 0
var manor_code := ""
var label := ""           ## the pack's manor_name_overrides.csv may give it another while the pack loads
var province_code := ""   ## "" on unclaimed land
var burg_code := ""       ## the town in the cell, "" for none


static func of(line: CsvLine) -> ManorPlace:
	var out := ManorPlace.new()
	out.cell_id = line.whole("cell_id")
	out.manor_code = line.text("manor_code")
	out.label = line.text("label")
	out.province_code = line.text("province_code")
	out.burg_code = line.text("burg_code")
	return out
