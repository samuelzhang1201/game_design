class_name BattleEvent
extends StateRecord
## A battle's check for an event on one day, in GameState.battle_events under its token
## (BattleEvents): a day that brought none has `event_id` "". One that came says what it is about,
## who answers it, what was chosen and what that did. A StateRecord.

const KIND := "battle_event"

const ALWAYS: Array[String] = ["token", "battle_id", "day", "event_id", "selected", "received_day"]
const SOMETIMES: Array[String] = ["kind", "of_round", "draw", "unit", "side", "food_source",
	"evidence", "phase", "known_context", "authority", "commander_id", "choices", "reason", "receipt"]

var token := ""
var kind := ""              ## KIND, as a waiting decision names it
var battle_id := -1
var day := -1
var of_round := -1          ## the rounds fought when it was drawn, saved as "round"; -1 in an older save
var event_id := ""
var selected := ""          ## the choice, "" while it waits
var received_day := -1      ## the day the king learnt of it, -1 before
var draw := -1              ## the draw that picked it
var unit := ""              ## whom it is about, on `side`
var side := ""
var food_source := ""       ## the abandoned supplies it speaks of
var evidence: Trigger = null
var phase := ""
var known_context: Known = null
var authority := ""         ## "king" or "commander"
var commander_id := ""      ## the unit's commander, "" for none
var choices: Array[String] = []   ## those that could be taken when it came
var reason: Variant = ""    ## why the choice was taken, a message
var receipt: Receipt = null ## what the choice did


## What the event came from: a unit, its side and, for food, the supplies.
class Trigger:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit", "side"]
	const SOMETIMES: Array[String] = ["food_source"]
	var unit := ""
	var side := ""
	var food_source := ""

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What was known when it came: the unit's morale and the crown's sight of the enemy.
class Known:
	extends StateRecord
	const ALWAYS: Array[String] = ["morale", "observations"]
	var morale := 0
	var observations: Dictionary[String, Sighting] = {}

	func _always() -> Array[String]:
		return ALWAYS


## What a choice did.
class Receipt:
	extends StateRecord
	const ALWAYS: Array[String] = ["choice", "reason", "effects", "day"]
	var choice := ""
	var reason: Variant = ""
	var effects: Array[Deed] = []
	var day := -1

	func _always() -> Array[String]:
		return ALWAYS


## One thing a choice did: a number moved, a unit held in reserve or committed, a march put off.
class Deed:
	extends Effect
	const ALWAYS: Array[String] = ["reason"]
	const SOMETIMES: Array[String] = ["unit", "metric", "delta", "cancelled", "reserve",
		"cache_delta", "destroyed", "march_after"]
	var unit := ""              ## "" for the crown's own
	var metric := ""            ## what moved: treasury, morale or supplies
	var delta: Variant = null
	var cancelled := false      ## the king only takes note
	var reserve: Variant = null ## into reserve, or out of it
	var cache_delta: Variant = null   ## what left the abandoned supplies
	var destroyed := -1
	var march_after := -1       ## the day from which the unit may march again

	func _init(of_unit := "", why: Variant = "") -> void:
		unit = of_unit
		reason = why

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"evidence":
			return Trigger.new()
		"known_context":
			return Known.new()
		"receipt":
			return Receipt.new()
	return super._new_part(field)


func to_dict() -> Dictionary:
	var d := super()
	if d.has("of_round"):
		d["round"] = d["of_round"]
		d.erase("of_round")
	return d


func read(d: Dictionary) -> void:
	var row := d.duplicate()
	if row.has("round"):
		row["of_round"] = row["round"]
		row.erase("round")
	super(row)


static func from_dict(d: Dictionary) -> BattleEvent:
	var e := BattleEvent.new()
	e.read(d)
	return e


## The record under `token`, to write.
static func edit_of(state: GameState, of_token: String) -> BattleEvent:
	var e := StateRecord.edit(state.battle_events, of_token) as BattleEvent
	e.touch()
	return e
