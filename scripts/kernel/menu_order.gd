class_name MenuOrder
extends WordedRow
## An entry of the menu a regiment opens on the map: a row of data/army/army_orders.csv.

var action_code := ""
var label := ""
var hint := ""


static func of(line: CsvLine) -> MenuOrder:
	var out := MenuOrder.new()
	out.action_code = line.text("action_code")
	out.label = line.text("label")
	out.hint = line.text("hint")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("hint", hint)
