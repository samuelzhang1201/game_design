class_name UnitAction
extends StateRecord
## What a unit does in its battle today: its side's action, or what its task asks
## (BattleRounds.unit_action). A planned round keeps one per unit, so that a retry applies the
## same actions. A StateRecord.

const ALWAYS: Array[String] = ["kind", "reason", "task_id"]
const SOMETIMES: Array[String] = ["living_hold", "standoff", "close_defence", "pursuit_target",
	"pursuit_region"]

var kind := ""               ## hold, attack or retreat
var reason: Variant = ""     ## why, a message
var task_id := ""            ## the task it carries out, "" for its side's action
var living_hold := false     ## left behind to hold the living
var standoff := false        ## the lines stand off: nobody strikes yet
var close_defence := false   ## a shooter that defends itself instead of attacking
var pursuit_target := ""
var pursuit_region := ""


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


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


## Its chase: `target` in `region`, "" for none named. Both are saved once set.
func chase(target: String, region: String) -> void:
	touch()
	pursuit_target = target
	pursuit_region = region
	_hold("pursuit_target")
	_hold("pursuit_region")
