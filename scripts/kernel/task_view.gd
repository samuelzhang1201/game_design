class_name TaskView
extends RefCounted
## One crown unit's task choices and what has come of those given, on its battlefield
## (BattlePresentation.task_view). Foes are named only; their strength stays with intel.

var battle_id := -1
var place: Variant = ""
var tasks: Array[Pick] = []
## The foes a task may name.
var targets: Array[Pick] = []
## The task the unit has, null for none.
var current: Task = null
## Those a courier still carries, in the order given.
var pending: Array[Task] = []
## The last one that lapsed or gave way to another, null for none.
var refused: Task = null


## A task's code or a unit's, with its name.
class Pick:
	extends RefCounted
	var id := ""
	var label: Variant = ""


	func _init(p_id := "", p_label: Variant = "") -> void:
		id = p_id
		label = p_label


class Task:
	extends RefCounted
	var id := ""
	var sequence := 0
	var status := ""
	var reason: Variant = ""
	var task: Variant = ""
	## "" for no foe named.
	var target: Variant = ""
	var formation: Variant = ""


## The exact order and its validation (BattlePresentation.task_quote).
class Quote:
	extends OrderQuote
	## Null off a battlefield.
	var request: ActionRequest = null
