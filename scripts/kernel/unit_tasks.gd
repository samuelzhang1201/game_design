class_name UnitTasks
extends StateRecord
## What one unit was told to do in its battles, in GameState.unit_tasks under its code: every task by
## its request's id, and which of them it acts on. Tasks arrive by courier, so each has the number it
## was given under, and one that comes after a newer one is set aside.

const ALWAYS: Array[String] = ["current_id", "issued_sequence", "received_sequence", "player_received_sequence", "orders"]

var current_id := ""   ## "" when it has none
var issued_sequence := 0
var received_sequence := 0
var player_received_sequence := 0   ## the newest of the crown's own it received
var orders: Dictionary[String, UnitTask] = {}


func _always() -> Array[String]:
	return ALWAYS


## The tasks of `unit`, for the one who writes them.
static func edit_of(state: GameState, unit: String) -> UnitTasks:
	var tasks := edit(state.unit_tasks, unit) as UnitTasks
	tasks.touch()
	return tasks


## The task it acts on; null for none.
func current() -> UnitTask:
	return orders.get(current_id)


## A new task, on its way.
func give(request: UnitTask.Request, why: Variant, day: int) -> UnitTask:
	touch()
	issued_sequence += 1
	var task := UnitTask.new(request, issued_sequence)
	task.turn(UnitTask.PENDING, why, day)
	orders[request.id] = task
	return task
