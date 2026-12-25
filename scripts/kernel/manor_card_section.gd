class_name ManorCardSection
extends WordedRow
## A heading of the manor's card and the facts under it: a row of
## data/screens/ui/manor_card_sections.csv.

var section := ""
var label := ""
var keys: Array[String] = []           ## the codes of its facts, one ending in "_" for all that begin so
var rates := false                     ## what the manor makes stands under it
var per_month := false                 ## the heading says it is a month's, so its rows do not
var drop_if_rates: Array[String] = []  ## the facts the made goods already tell


static func of(line: CsvLine) -> ManorCardSection:
	var out := ManorCardSection.new()
	out.section = line.text("section")
	out.label = line.text("label")
	out.keys = line.parts("keys")
	out.rates = line.flag("rates")
	out.per_month = line.flag("per_month")
	out.drop_if_rates = line.parts("drop_if_rates")
	return out


func named() -> Variant:
	return said("label", label)
