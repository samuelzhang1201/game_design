class_name Revolt
extends StateRecord
## The faction that took up arms against the crown, and how its war ended (GameState.revolt, null
## while there has been none, and then not in the save). Revolts opens it, takes a house that goes
## home out of it and closes it; between those it is not written. Which land and which columns are
## the rebels' is not in it: that is the state's own.

## How it ended (verdict); "" while it goes on.
const WON := "won"       ## the crown's
const LOST := "lost"
const TERMS := "terms"

const ALWAYS: Array[String] = ["faction", "realm", "day", "houses", "seat", "host"]
const SOMETIMES: Array[String] = ["ended_day", "verdict", "reason"]

var faction := ""
var realm := ""                  ## the kingdom code their land and their regiments go under
var day := 0                     ## the day they rose, counted from the reign's first
var houses: Array[String] = []   ## the families in arms, the most committed first
var seat := ""                   ## the town they muster at, the chief town of the first house's land; "" with no house left
var host := ""                   ## the host their regiments march with (Regiment.host)
var ended_day := 0
var verdict := ""
var reason: Variant = ""         ## why it ended, a message


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


static func of(p_faction: String, p_realm: String, p_day: int, p_houses: Array[String],
		p_seat: String) -> Revolt:
	var revolt := Revolt.new()
	revolt.faction = p_faction
	revolt.realm = p_realm
	revolt.day = p_day
	revolt.houses = p_houses
	revolt.seat = p_seat
	revolt.host = p_realm
	return revolt


## The revolt of `state`, to be written (StateRecord.to_write).
static func edit_of(state: GameState) -> Revolt:
	state.revolt = state.revolt.to_write() as Revolt
	state.revolt.touch()
	return state.revolt


func is_open() -> bool:
	return verdict == ""


## Whether no month moves the stage of `p_faction`: it is in arms, or it has won.
static func keeps_stage(state: GameState, p_faction: String) -> bool:
	return state.revolt != null and state.revolt.faction == p_faction and state.revolt.verdict in ["", LOST]


## Whether `faction` is in arms against the crown now.
static func is_raised_by(state: GameState, p_faction: String) -> bool:
	return state.revolt != null and state.revolt.is_open() and state.revolt.faction == p_faction
