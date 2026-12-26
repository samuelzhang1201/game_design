class_name LedgerLinkType
extends WordedRow
## A kind of thread between two types of the LEDGER: a row of data/ledger/ledger_link_types.csv.

var link_id := ""
var from_type := ""
var to_type := ""
var verb := ""                   ## what the one does, said without the other: "feeds"
var verb_other := ""             ## the same with the other in its place: "feeds {other}"
var lenses: Array[String] = []   ## the lenses that show it
var status := ""                 ## one of Ledger.STATUSES
var resolver := ""               ## the reader of LedgerResolvers that finds its threads
var governor_seat := ""          ## the seat of the council that runs it, or ""
var governor_kind := ""          ## "", "seat" or "faction"
var milestone := ""              ## the developers' code of the step that builds a planned one; no screen shows it
var planned_note := ""
var look := ""                   ## "flow", "tie", "kin" or "structure"


static func of(line: CsvLine) -> LedgerLinkType:
	var out := LedgerLinkType.new()
	out.link_id = line.text("link_id")
	out.from_type = line.text("from_type")
	out.to_type = line.text("to_type")
	out.verb = line.text("verb")
	out.verb_other = line.text("verb_other")
	out.lenses = line.parts("lenses")
	out.status = line.text("status")
	out.resolver = line.text("resolver")
	out.governor_seat = line.text("governor_seat")
	out.governor_kind = line.text("governor_kind")
	out.milestone = line.text("milestone")
	out.planned_note = line.text("planned_note")
	out.look = line.text("look")
	return out


## Whether its threads are drawn; one that is not live is planned.
func live() -> bool:
	return status == "live"


## What it does, after the name of the one that does it: "feeds".
func does() -> Variant:
	return said("verb", verb)


## What it does to `other`, a name: "feeds Walborough's peasants". Where the name
## stands is each language's own.
func does_to(other: Variant) -> Variant:
	return said("verb_other", verb_other, {"other": other})


## What a planned one waits for.
func waits_for() -> Variant:
	return said("planned_note", planned_note)
