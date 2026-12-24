class_name Progress
extends Answer
## How far something came that may stop short of its end: a day, a battle's step, what a battle's
## day asks (its parley, its tactics, its event).

## Nothing to do.
const NONE := "none"
## It has more to do: parts of a day, regiments that cannot be divided yet.
const RUNNING := "running"
## It waits for the king's answer to `decision`.
const BLOCKED := "blocked"
const COMPLETE := "complete"
## It could not go on; `error` says why.
const FAILED := "error"

var status := COMPLETE
## The question it waits on ({token, kind, battle_id, choices, ...}), {} when none.
var decision := {}


func _init(p_status := COMPLETE, p_decision := {}) -> void:
	status = p_status
	decision = p_decision


static func stopped(why: Variant) -> Progress:
	var progress := Progress.new(FAILED)
	progress.error = why
	return progress
