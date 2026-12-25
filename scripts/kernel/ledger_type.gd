class_name LedgerType
extends WordedRow
## A kind of thing the LEDGER draws a star for: a row of data/ledger/ledger_object_types.csv.

var type_id := ""
var layer := ""                  ## one of Ledger.LAYERS
var lenses: Array[String] = []   ## the lenses that show it
var label := ""                  ## the kind, "Manors"
var label_one := ""              ## one of it, "Manor"
var short_name := ""             ## a rule for a star's short name, or ""
var instances := ""              ## the list LedgerResolvers reads its stars from; "" for a pool, one star
var status := ""                 ## one of Ledger.STATUSES
var milestone := ""              ## when a planned one comes
var cluster := ""
var fold_to := ""                ## the type its stars fold into from afar, or ""
var star := ""                   ## "pool" or "instance"
var hub := false
var notes := ""                  ## what a planned one will be, for its card


static func of(line: CsvLine) -> LedgerType:
	var out := LedgerType.new()
	out.type_id = line.text("type_id")
	out.layer = line.text("layer")
	out.lenses = line.parts("lenses")
	out.label = line.text("label")
	out.label_one = line.text("label_one")
	out.short_name = line.text("short_name")
	out.instances = line.text("instances")
	out.status = line.text("status")
	out.milestone = line.text("milestone")
	out.cluster = line.text("cluster")
	out.fold_to = line.text("fold_to")
	out.star = line.text("star")
	out.hub = line.flag("hub")
	out.notes = line.text("notes")
	return out


func named() -> Variant:
	return said("label", label)
