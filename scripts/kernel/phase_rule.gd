class_name PhaseRule
extends RefCounted
## A phase of the council's help: a row of data/council/council_phases.csv, the phases in the order
## they come (CouncilPhase).

var phase := ""
var from_tick := 0       ## its first month
var proposes := false    ## the ministers propose orders; else they only say what is wrong


static func of(line: CsvLine) -> PhaseRule:
	var out := PhaseRule.new()
	out.phase = line.text("phase")
	out.from_tick = line.whole("from_tick")
	out.proposes = line.flag("proposes")
	return out
