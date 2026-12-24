class_name CaughtSkim
extends StateRecord
## Once that an audit caught a man skimming: an entry of GameState.caught (ActionSystem files it).
## One man's stand in the order he was caught; across men their order means nothing, for the save
## keeps them by man. Made once and never written. A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4); the save keeps them by man.

const ALWAYS: Array[String] = ["who", "flow", "day", "amount"]

var who := ""
var flow := ""  ## the flow whose books were read (Governance)
var day := 0
var amount := 0  ## whole gold


func _init(p_who := "", p_flow := "", p_day := 0, p_amount := 0) -> void:
	who = p_who
	flow = p_flow
	day = p_day
	amount = p_amount


func _always() -> Array[String]:
	return ALWAYS


## As the save keeps them: man -> [{flow, day, amount}].
static func save(list: Array[CaughtSkim]) -> Dictionary:
	var out := {}
	for once in list:
		var row := once.to_dict()
		row.erase("who")
		(out.get_or_add(once.who, []) as Array).append(row)
	return out


static func load_saved(saved: Dictionary, list: Array[CaughtSkim]) -> void:
	for man: String in saved:
		for row: Dictionary in saved[man]:
			var once := CaughtSkim.new(man)
			once.read(row)
			list.append(once)
