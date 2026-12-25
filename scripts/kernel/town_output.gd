class_name TownOutput
extends RefCounted
## What a town makes of a good in a month: a row of a map pack's economy/production.csv.

var burg_code := ""
var good_code := ""
var units := 0.0


static func of(line: CsvLine) -> TownOutput:
	var out := TownOutput.new()
	out.burg_code = line.text("burg_code")
	out.good_code = line.text("good_code")
	out.units = line.number("units")
	return out


static func key_of(burg: String, good: String) -> String:
	return "%s:%s" % [burg, good]
