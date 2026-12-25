class_name PrisonerTerm
extends WordedRow
## A way prisoners can go home: a row of data/battle/prisoner_terms.csv.

var kind := ""
var label := ""
var family_opinion := 0          ## what their kin think of whoever held them
var reason := ""
var base_gold := 0               ## the reference price of one
var wealth_gold_per_point := 0
var unnamed_wealth := 0          ## the wealth of one who is not named


static func of(line: CsvLine) -> PrisonerTerm:
	var out := PrisonerTerm.new()
	out.kind = line.text("kind")
	out.label = line.text("label")
	out.family_opinion = line.whole("family_opinion")
	out.reason = line.text("reason")
	out.base_gold = line.whole("base_gold")
	out.wealth_gold_per_point = line.whole("wealth_gold_per_point")
	out.unnamed_wealth = line.whole("unnamed_wealth")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("reason", reason)
