class_name CouncilPhase
extends RefCounted
## How much the council helps (COUNCIL_SYSTEM.md, "Scaffolding decay"): a row of
## data/council/council_phases.csv, the phases in the order they come. Which one it is now is worked
## out on each read, from the month and from the one the king keeps (GameState.council_phase_kept).

const GUIDED := "guided"

var phase := ""
var from_tick := 0       ## its first month
var proposes := false    ## the ministers propose orders; else they only say what is wrong


static func of_line(line: CsvLine) -> CouncilPhase:
	var out := CouncilPhase.new()
	out.phase = line.text("phase")
	out.from_tick = line.whole("from_tick")
	out.proposes = line.flag("proposes")
	return out


## The phase the council is in now: the one the king keeps, else the last whose month has come.
static func of(data: DataRepository, state: GameState) -> CouncilPhase:
	var kept := __row(data, state.council_phase_kept)
	if kept != null:
		return kept
	var now := data.council_phases[0]
	for row in data.council_phases:
		if row.from_tick <= state.tick:
			now = row
	return now


## Whether the council stopped proposing orders with this month.
static func begins_to_remind(data: DataRepository, state: GameState) -> bool:
	var now := of(data, state)
	return not now.proposes and now.from_tick == state.tick


## The king keeps `phase` whatever the month is, or with "" lets it follow the months. Whether
## anything changed; a phase the table does not have changes nothing.
static func keep(data: DataRepository, state: GameState, kept: String) -> bool:
	if kept == state.council_phase_kept or (kept != "" and __row(data, kept) == null):
		return false
	state.council_phase_kept = kept
	return true


static func __row(data: DataRepository, code: String) -> CouncilPhase:
	for row in data.council_phases:
		if row.phase == code:
			return row
	return null
