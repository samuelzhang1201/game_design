class_name TownTake
extends StateRecord
## A town the crown took (SiegeSystem.occupation_gains): GameState.town_takes holds one per
## occupation, and the same town and occupation day is the key that makes a capture pay the
## crown once. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4), made once and never
## written.

const ALWAYS: Array[String] = ["town", "day"]

var town := ""
## Absolute day, the occupation's.
var day := 0


func _always() -> Array[String]:
	return ALWAYS


static func make(town_code: String, on_day: int) -> TownTake:
	var t := TownTake.new()
	t.town = town_code
	t.day = on_day
	return t


func is_of(town_code: String, on_day: int) -> bool:
	return town == town_code and day == on_day


static func from_dict(d: Dictionary) -> TownTake:
	var t := TownTake.new()
	t.read(d)
	return t


func clone() -> TownTake:
	return super() as TownTake
