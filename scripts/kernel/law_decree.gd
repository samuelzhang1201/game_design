class_name LawDecree
extends LawVersion
## What the crown has decreed about a law: a row of GameState.law_decree by the law's code
## (LawSystem.decree and impose write it). A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const DECREED: Array[String] = ["day"]
const SENT: Array[String] = ["sent"]

var day := 0  ## the day it was decreed
## Every place a courier of it set out for, by scope key, sorted (LawSystem.PROVINCE_PREFIX …), so
## a place it is missing in is told apart: its courier was lost, or none was sent. An event's
## decree rides with nobody.
var sent: Array[String] = []


func _init(p_value := "", p_decree_id := 0, p_day := 0) -> void:
	super(p_value, p_decree_id)
	day = p_day


func _always() -> Array[String]:
	return super() + DECREED


func _sometimes() -> Array[String]:
	return SENT


## The crown's decree about `law`; null for a law nobody has decreed.
static func of(state: GameState, law: String) -> LawDecree:
	return state.law_decree.get(law)


## The number of the decree about `law` that stands; 0 for none since the reign began.
static func id_of(state: GameState, law: String) -> int:
	return state.law_decree[law].decree_id if state.law_decree.has(law) else 0


## Couriers set out for `places`.
static func send(state: GameState, law: String, places: Array[String]) -> void:
	var decree := StateRecord.edit(state.law_decree, law) as LawDecree
	decree.touch()
	for place in places:
		if not place in decree.sent:
			decree.sent.append(place)
	decree.sent.sort()
