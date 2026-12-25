class_name LedgerCluster
extends WordedRow
## A galaxy of the LEDGER, where its types' stars stand: a row of data/ledger/ledger_clusters.csv.

var cluster := ""
var label := ""
var colour := ""       ## a key of ledger_palette.csv
var lens := ""         ## the lens that looks at it
var at := Vector3.ZERO


static func of(line: CsvLine) -> LedgerCluster:
	var out := LedgerCluster.new()
	out.cluster = line.text("cluster")
	out.label = line.text("label")
	out.colour = line.text("colour")
	out.lens = line.text("lens")
	out.at = Vector3(line.number("x"), line.number("y"), line.number("z"))
	return out


func named() -> Variant:
	return said("label", label)
