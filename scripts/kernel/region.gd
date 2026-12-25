class_name Region
extends WordedRow
## A part of the realm whose places are a free walk apart: a row of data/story/regions.csv.

var region_code := ""
var label := ""


static func of(line: CsvLine) -> Region:
	var out := Region.new()
	out.region_code = line.text("region_code")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
