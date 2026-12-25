class_name WorkshopRate
extends WordedRow
## A rate a war workshop can be set to: a row of data/economy/workshop_rates.csv.

var rate_permille := 0
var word := ""   ## how a card says it runs


static func of(line: CsvLine) -> WorkshopRate:
	var out := WorkshopRate.new()
	out.rate_permille = line.whole("rate_permille")
	out.word = line.text("word")
	return out


func named() -> Variant:
	return said("word", word)
