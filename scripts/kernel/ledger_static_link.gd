class_name LedgerStaticLink
extends RefCounted
## A thread of the LEDGER that no rule makes: a row of data/ledger/ledger_static_links.csv.

var link_id := ""   ## its link type
var from := ""
var to := ""
var flow := -1      ## how much runs along it, -1 where nothing is counted
var note := ""


static func of(line: CsvLine) -> LedgerStaticLink:
	var out := LedgerStaticLink.new()
	out.link_id = line.text("link_id")
	out.from = line.text("from")
	out.to = line.text("to")
	out.flow = line.whole("flow") if line.text("flow") != "" else -1
	out.note = line.text("note")
	return out
