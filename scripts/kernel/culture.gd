class_name Culture
extends RefCounted
## A people of the world: a row of a map pack's society/cultures.csv.

var culture_code := ""
var culture_id := 0   ## the export's number (tools/bake_manors.gd)
var label := ""


static func of(line: CsvLine) -> Culture:
	var out := Culture.new()
	out.culture_code = line.text("culture_code")
	out.culture_id = line.whole("culture_id")
	out.label = line.text("label")
	return out
