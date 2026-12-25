class_name ManorEstate
extends WordedRow
## What a manor without a town is called, by the good it works and its people: a row of
## data/economy/manor_estates.csv.

var focus_code := ""
var tier := 0
var min_people := 0
var label := ""


static func of(line: CsvLine) -> ManorEstate:
	var out := ManorEstate.new()
	out.focus_code = line.text("focus_code")
	out.tier = line.whole("tier")
	out.min_people = line.whole("min_people")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)


## The name its painting goes by.
func key() -> String:
	return "%s_%d" % [focus_code, tier]
