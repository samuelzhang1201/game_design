class_name UnitAction
extends StateRecord
## What a unit does in its battle today: its side's action, or what its task asks
## (BattleRounds.unit_action). A planned round keeps one per unit, so that a retry applies the
## same actions. A StateRecord.

const ALWAYS: Array[String] = ["kind", "reason", "task_id"]
const SOMETIMES: Array[String] = ["living_hold", "standoff", "close_defence"]
const FLAT: Array[String] = ["pursuit"]

var kind := ""               ## hold, attack or retreat
var reason: Variant = ""     ## why, a message
var task_id := ""            ## the task it carries out, "" for its side's action
var living_hold := false     ## left behind to hold the living
var standoff := false        ## the lines stand off: nobody strikes yet
var close_defence := false   ## a shooter that defends itself instead of attacking
var pursuit: Pursuit = null  ## its chase, null when it chases nobody


## Whom a unit is ordered to run down and where.
class Pursuit:
	extends StateRecord
	const ALWAYS: Array[String] = ["pursuit_target", "pursuit_region"]
	var pursuit_target := ""   ## the foe the order names, "" for any who leaves
	var pursuit_region := ""   ## the provinces it keeps to, "" for no bound

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _flat() -> Array[String]:
	return FLAT


func _new_part(_field: String) -> StateRecord:
	return Pursuit.new()


static func make(of_kind: String, why: Variant, task := "") -> UnitAction:
	var a := UnitAction.new()
	a.kind = of_kind
	a.reason = why
	a.task_id = task
	return a


static func from_dict(d: Dictionary) -> UnitAction:
	var a := UnitAction.new()
	a.read(d)
	return a


## Stands where it is, for `why`.
func stand(why: Variant) -> void:
	touch()
	kind = "hold"
	reason = why


## The foe its chase names, "" for none or no chase.
func named_quarry() -> String:
	return pursuit.pursuit_target if pursuit != null else ""
