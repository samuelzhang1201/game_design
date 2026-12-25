class_name MilitiaRule
extends RefCounted
## The men of one arm a besieged town raises by its works: a row of data/battle/town_militia.csv.

var works := ""
var arm := ""
var men_permille := 0   ## of the town's people
var men_cap := 0


static func of(line: CsvLine) -> MilitiaRule:
	var out := MilitiaRule.new()
	out.works = line.text("works")
	out.arm = line.text("arm")
	out.men_permille = line.whole("men_permille")
	out.men_cap = line.whole("men_cap")
	return out
