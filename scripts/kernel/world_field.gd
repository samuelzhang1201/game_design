class_name WorldField
extends WordedRow
## A field the world ledger can move (WorldLedger): a row of data/realm/world_schema.csv.

var path := ""                        ## "*" for any code (WorldLedger.schema_for)
var type := "float"                   ## "int", "float" or "enum"
var lowest := -INF
var highest := INF
var enum_values: Array[String] = []   ## the words an enum may hold; none given: any
var good_direction := 0               ## for the crown: 1 up, -1 down
var llm_cap := 0.0                    ## how far one answer of the model may move it, 0: not at all
var alias_to := ""                    ## the field that holds its value instead
var alias_scale_key := ""             ## balance.csv's: this much of that one a unit of this
var label := ""


static func of(line: CsvLine) -> WorldField:
	var out := WorldField.new()
	out.path = line.text("path")
	out.type = line.text("type")
	if line.text("min") != "":
		out.lowest = line.number("min")
	if line.text("max") != "":
		out.highest = line.number("max")
	out.enum_values = line.parts("enum_values")
	out.good_direction = line.whole("good_direction")
	out.llm_cap = line.number("llm_cap")
	out.alias_to = line.text("alias_to")
	out.alias_scale_key = line.text("alias_scale_key")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
