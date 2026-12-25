class_name LedgerLens
extends WordedRow
## A way to look at the LEDGER: a row of data/screens/ledger/ledger_lenses.csv.

var lens := ""
var label := ""


static func of(line: CsvLine) -> LedgerLens:
	var out := LedgerLens.new()
	out.lens = line.text("lens")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
