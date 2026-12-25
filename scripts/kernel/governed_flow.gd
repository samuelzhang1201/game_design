class_name GovernedFlow
extends WordedRow
## A flow of the realm that a seat of the council runs, and how well a minister runs it by his
## skill: a row of data/ledger/ledger_governance.csv. Governance does the reckoning.

var flow_type := ""
var seat := ""
var skill := ""
var base_permille := 0         ## what comes through at `skill_mid`
var skill_mid := 0
var skill_step_permille := 0   ## more or less for each point of skill away from it
var min_permille := 0
var max_permille := 0
var label := ""
var books := false             ## its holder keeps books on it, which can be audited
var ledger_type := ""          ## the LEDGER's type its stars are


static func of(line: CsvLine) -> GovernedFlow:
	var out := GovernedFlow.new()
	out.flow_type = line.text("flow_type")
	out.seat = line.text("seat")
	out.skill = line.text("skill")
	out.base_permille = line.whole("base_permille")
	out.skill_mid = line.whole("skill_mid")
	out.skill_step_permille = line.whole("skill_step_permille")
	out.min_permille = line.whole("min_permille")
	out.max_permille = line.whole("max_permille")
	out.label = line.text("label")
	out.books = line.flag("books")
	out.ledger_type = line.text("ledger_type") if line.text("ledger_type") != "" else out.flow_type
	return out


func named() -> Variant:
	return said("label", label)
