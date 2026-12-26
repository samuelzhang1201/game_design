class_name EventState
extends StateRecord
## What the story remembers of itself: the beats that wait for their month, the facts it has set
## down, and what keeps an event from coming back. GameState.event_state, one record. A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["cooldowns", "once", "pity", "scheduled", "flags", "last_action_tick"]
const SOMETIMES: Array[String] = ["reckoning"]
const NEVER := -99999  ## the month of an order that was never given


## A beat that opens in its month, or in the first after it that is free.
class Beat:
	extends StateRecord

	const ALWAYS: Array[String] = ["event_id", "due_tick"]
	const SOMETIMES: Array[String] = ["note"]

	var event_id := ""
	var due_tick := 0
	var note := {}  ## the message said before its scene; {} for none

	func _init(p_event_id := "", p_due_tick := 0, p_note := {}) -> void:
		event_id = p_event_id
		due_tick = p_due_tick
		note = p_note

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The month (a tick) the council reads the figures of, answered in time or not
## (bond_month, data/story/balance.csv).
class Reckoning extends StateRecord:
	const ALWAYS: Array[String] = ["tick", "figures"]
	var tick := 0
	## metric -> the realm's figure when that month opened.
	var figures: Dictionary[String, float] = {}

	func _always() -> Array[String]:
		return ALWAYS


var cooldowns: Dictionary[String, int] = {}  ## event -> the month until which it stays away
var once: Array[String] = []  ## the events that come once and have come
var pity := 0  ## the months since the last event
var scheduled: Array[Beat] = []  ## in the order they were laid
var flags: Array[String] = []  ## the facts the story has set down
var last_action_tick: Dictionary[String, int] = {}  ## order (or law) -> the month it was last given
var reckoning: Reckoning = null  ## null until its month has opened


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Reckoning.new()


func last_action(code: String) -> int:
	return last_action_tick.get(code, NEVER)


func schedule(event_id: String, due_tick: int, note := {}) -> void:
	touch()
	scheduled.append(Beat.new(event_id, due_tick, note))


func raise_flag(flag: String) -> void:
	touch()
	if not flag in flags:
		flags.append(flag)


func drop_flag(flag: String) -> void:
	touch()
	flags.erase(flag)


func note_action(code: String, tick: int) -> void:
	touch()
	last_action_tick[code] = tick


## The record to write.
static func edit_of(state: GameState) -> EventState:
	state.event_state = state.event_state.to_write() as EventState
	state.event_state.touch()
	return state.event_state
