class_name TownWall
extends StateRecord
## The wall the crown has paid for round one town: GameState.town_walls[town] (TownWalls begins it,
## works on it a day at a time and says what it is worth). A StateRecord (docs/architecture/
## KERNEL_INTERNALS.md §4): read its fields, write it only through its methods, on the record
## TownWall.edit_of hands out. It stays with the town, whoever holds it.

const ALWAYS: Array[String] = ["begun", "days"]
const SOMETIMES: Array[String] = ["done", "built"]

var begun := 0  ## the absolute day it was ordered
var days := 0  ## the days of work it takes, as they were when it was ordered
var done := 0  ## the days of work done
var built := 0  ## the absolute day it stood; 0 while it is in building


func _init(p_begun := 0, p_days := 0) -> void:
	begun = p_begun
	days = p_days


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## The wall of `town` in the state, to write.
static func edit_of(state: GameState, town: String) -> TownWall:
	return edit(state.town_walls, town) as TownWall


func stands() -> bool:
	return built > 0


func days_left() -> int:
	return maxi(days - done, 0)


## A day's work, on absolute day `today`; true when the wall stands with it.
func work(today: int) -> bool:
	touch()
	done += 1
	if done < days:
		return false
	built = today
	return true
