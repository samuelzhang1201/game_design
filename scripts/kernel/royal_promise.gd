class_name RoyalPromise
extends StateRecord
## An order the king has promised somebody he would give: an entry of GameState.promises, in the
## order they were made. ActionSystem keeps it as he gives the order, the month (TickEngine) breaks
## it once it is overdue. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const OPEN := "open"
const KEPT := "kept"
const BROKEN := "broken"

const ALWAYS: Array[String] = ["character_id", "promise_code", "made_tick", "tick_due", "status"]

var character_id := ""
var promise_code := ""  ## the order's code
var made_tick := 0
var tick_due := 0  ## the last month it can be kept in
var status := OPEN


func _init(p_character_id := "", p_promise_code := "", p_made_tick := 0, p_tick_due := 0) -> void:
	character_id = p_character_id
	promise_code = p_promise_code
	made_tick = p_made_tick
	tick_due = p_tick_due


func _always() -> Array[String]:
	return ALWAYS


## The promise at `at` in the state is settled, kept or broken.
static func settle(state: GameState, at: int, how: String) -> RoyalPromise:
	var promise := StateRecord.edit_at(state.promises, at) as RoyalPromise
	promise.touch()
	promise.status = how
	return promise
