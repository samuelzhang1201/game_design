class_name ArcEnding
extends WordedRow
## One way a story of the chapter can end: a row of data/story/chapter_arcs.csv.

var arc_id := ""
var order := 0
var outcome := ""
var requires := ""    ## TriggerDsl
var from_tick := 0    ## the first month it can end so
var run_months := 0   ## how many months in a row `requires` must have held
var reason := ""


static func of(line: CsvLine) -> ArcEnding:
	var out := ArcEnding.new()
	out.arc_id = line.text("arc_id")
	out.order = line.whole("order")
	out.outcome = line.text("outcome")
	out.requires = line.text("requires")
	out.from_tick = line.whole("from_tick")
	out.run_months = line.whole("run_months")
	out.reason = line.text("reason")
	return out


func explained() -> Variant:
	return said("reason", reason)
