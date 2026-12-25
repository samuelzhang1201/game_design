class_name Culture
extends RefCounted
## A people of the world: a row of a map pack's society/cultures.csv.

var culture_code := ""
var label := ""


static func of(line: CsvLine) -> Culture:
	var out := Culture.new()
	out.culture_code = line.text("culture_code")
	out.label = line.text("label")
	return out
