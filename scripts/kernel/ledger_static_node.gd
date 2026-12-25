class_name LedgerStaticNode
extends RefCounted
## A thing of the LEDGER that no rule makes: a row of data/ledger/ledger_static_nodes.csv.

var node_id := ""   ## its type and a name, "shrine:old_oak"
var type_id := ""
var label := ""
var note := ""


static func of(line: CsvLine) -> LedgerStaticNode:
	var out := LedgerStaticNode.new()
	out.node_id = line.text("node_id")
	out.type_id = line.text("type_id")
	out.label = line.text("label")
	out.note = line.text("note")
	return out
