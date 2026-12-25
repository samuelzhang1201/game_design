class_name LedgerOrder
extends WordedRow
## An order a star or a thread of the LEDGER offers: a row of data/ledger/ledger_actions.csv.

var target := ""        ## a type or a link type
var action_code := ""
var label := ""
var params := ""        ## "name=value" joined by |, Ledger.params_of's words
var needs_map := false  ## its place is picked on the map
var hint := ""


static func of(line: CsvLine) -> LedgerOrder:
	var out := LedgerOrder.new()
	out.target = line.text("target")
	out.action_code = line.text("action_code")
	out.label = line.text("label")
	out.params = line.text("params")
	out.needs_map = line.flag("needs_map")
	out.hint = line.text("hint")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("hint", hint)
