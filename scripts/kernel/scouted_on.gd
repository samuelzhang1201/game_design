class_name ScoutedOn
extends StateRecord
## When a foe was last touched and last in the scouts' sight: a row of GameState.scout_log by the
## foe's code (Sighting.scout_day). It tells a foe in view all along, of whom one letter was
## written, from one met again. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const SOMETIMES: Array[String] = ["contact", "scout"]

# Absolute days, -1 for never.
var contact := -1
var scout := -1


func _always() -> Array[String]:
	return []


func _sometimes() -> Array[String]:
	return SOMETIMES


## A foe in contact is scouted too: no scout letter is owed after a contact one.
func touched(day: int) -> void:
	touch()
	contact = day
	scout = day


func sighted(day: int) -> void:
	touch()
	scout = day


## The record of `foe`, to be written; made with the first.
static func edit_of(state: GameState, foe: String) -> ScoutedOn:
	if not state.scout_log.has(foe):
		state.scout_log[foe] = ScoutedOn.new()
	return StateRecord.edit(state.scout_log, foe) as ScoutedOn


## Whether more than `gap` days have gone by since `last`, or it never was.
static func is_long_ago(last: int, today: int, gap: int) -> bool:
	return last < 0 or today - last > gap
