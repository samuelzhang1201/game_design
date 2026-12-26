class_name LawsHeld
extends StateRecord
## The laws one place or unit follows: a row of GameState.law_in_force by its scope key
## ("province:<code>", "town:<code>", "unit:<code>"). A law it does not name is followed at its
## default (LawSystem.value). A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4); its row in
## the save is the laws themselves, by code.

## What a scope key begins with; the code of the place or unit follows.
const PROVINCE_PREFIX := "province:"
const TOWN_PREFIX := "town:"
const UNIT_PREFIX := "unit:"

const ALWAYS: Array[String] = ["laws"]

var laws: Dictionary[String, LawVersion] = {}


func _init(p_laws: Dictionary[String, LawVersion] = {}) -> void:
	laws = p_laws


func _always() -> Array[String]:
	return ALWAYS


func to_dict() -> Dictionary:
	return StateRecord.save_table(laws)


func read(d: Dictionary) -> void:
	StateRecord.load_table(d, laws)


## The version of `law` followed at `key`; null for none.
static func at(state: GameState, key: String, law: String) -> LawVersion:
	return state.law_in_force[key].laws.get(law) if state.law_in_force.has(key) else null


## From now on `key` follows `version` of `law`.
static func follow(state: GameState, key: String, law: String, version: LawVersion) -> void:
	if not state.law_in_force.has(key):
		state.law_in_force[key] = LawsHeld.new()
	var held := StateRecord.edit(state.law_in_force, key) as LawsHeld
	held.touch()
	held.laws[law] = version
