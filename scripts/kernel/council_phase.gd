class_name CouncilPhase
extends RefCounted
## How much the council helps (COUNCIL_SYSTEM.md, "Scaffolding decay"). Which phase it is now is
## worked out on each read, from the month and from the one the king keeps
## (GameState.council_phase_kept).

const GUIDED := "guided"


## The phase the council is in now: the one the king keeps, else the last whose month has come.
static func of(data: DataRepository, state: GameState) -> PhaseRule:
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
static func keep(data: DataRepository, state: GameState, phase: String) -> bool:
	if phase == state.council_phase_kept or (phase != "" and __row(data, phase) == null):
		return false
	state.council_phase_kept = phase
	return true


static func __row(data: DataRepository, code: String) -> PhaseRule:
	for row in data.council_phases:
		if row.phase == code:
			return row
	return null
