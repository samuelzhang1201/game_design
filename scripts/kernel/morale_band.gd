class_name MoraleBand
extends RefCounted
## How the ranks eat: a row of data/army/army_morale_bands.csv. Its words are the locale's
## army.morale.<band>.

var band := ""
var min_score := 0   ## the least supply score of it, per mille


static func of(line: CsvLine) -> MoraleBand:
	var out := MoraleBand.new()
	out.band = line.text("band")
	out.min_score = line.whole("min_score")
	return out
