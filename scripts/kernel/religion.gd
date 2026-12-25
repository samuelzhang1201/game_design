class_name Religion
extends RefCounted
## A faith of the world: a row of a map pack's society/religions.csv.

var religion_code := ""
var label := ""
var urban_population := 0
var rural_population := 0


static func of(line: CsvLine) -> Religion:
	var out := Religion.new()
	out.religion_code = line.text("religion_code")
	out.label = line.text("label")
	out.urban_population = line.whole("urban_population")
	out.rural_population = line.whole("rural_population")
	return out


## The value the world ledger's paths call `field`, as PackPlace.figure.
func figure(field: String) -> Variant:
	match field:
		"urban_population":
			return urban_population
		"rural_population":
			return rural_population
	return null
