class_name LedgerLoop
extends WordedRow
## A circle of links that feeds itself: a row of data/ledger/ledger_loops.csv.

var loop_id := ""
var links: Array[String] = []   ## link types, in the circle's order
var kind := ""                  ## "virtuous" or "vicious"
var running := ""               ## TriggerDsl; it turns while this holds
var label := ""


static func of(line: CsvLine) -> LedgerLoop:
	var out := LedgerLoop.new()
	out.loop_id = line.text("loop_id")
	out.links = line.parts("links")
	out.kind = line.text("kind")
	out.running = line.text("running")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
