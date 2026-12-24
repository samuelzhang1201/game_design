class_name RoyalPromise
extends Obligation
## An order the king has promised somebody he would give: an entry of GameState.promises, in the
## order they were made. ActionSystem keeps it as he gives the order, the month (TickEngine) breaks
## it once its last month has passed. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["order"]
## An older save's names for its fields.
const OLD_NAMES: Dictionary[String, String] = {"character_id": "to", "promise_code": "order",
	"made_tick": "from_tick", "tick_due": "due_tick"}

var order := ""  ## the order's code


func _init(p_to := "", p_order := "", p_from_tick := 0, p_due_tick := 0) -> void:
	to = p_to
	order = p_order
	from_tick = p_from_tick
	due_tick = p_due_tick


func _always() -> Array[String]:
	return super() + ALWAYS


func read(d: Dictionary) -> void:
	var named := {}
	for key: String in d:
		named[OLD_NAMES.get(key, key)] = d[key]
	super(named)


## The promise at `at` in the state is settled, kept or broken.
static func settle(state: GameState, at: int, how: String) -> RoyalPromise:
	var promise := StateRecord.edit_at(state.promises, at) as RoyalPromise
	promise.touch()
	promise.status = how
	return promise
