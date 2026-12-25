class_name IntelFact
extends WordedRow
## Something the crown can learn of a place or a foe: a row of data/intel/intel_facts.csv.

var key := ""
var label := ""
var round_to := 1                ## an estimate is given in whole steps of this
var tiers: Array[String] = []    ## codes, low to high, for a fact told in words


static func of(line: CsvLine) -> IntelFact:
	var out := IntelFact.new()
	out.key = line.text("key")
	out.label = line.text("label")
	out.round_to = maxi(1, line.whole("round_to"))
	out.tiers = line.parts("tiers")
	return out


func named() -> Variant:
	return said("label", label)
