class_name ArmyGroup
extends StateRecord
## An army of the crown's, a selection group (ArmyGroups): in `state.army_groups` under its id.

const ALWAYS: Array[String] = ["name", "members", "formed_tick", "formed_day"]

var name := ""
## The regiments' codes, in the order they were given.
var members: Array[String] = []
var formed_tick := 0
var formed_day := 0


func _always() -> Array[String]:
	return ALWAYS


static func edit_of(state: GameState, id: String) -> ArmyGroup:
	return StateRecord.edit(state.army_groups, id)


func lose(code: String) -> void:
	touch()
	members.erase(code)
