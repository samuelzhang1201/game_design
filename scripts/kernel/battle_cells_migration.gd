class_name BattleCellsMigration
extends RefCounted
## A battle under way in a save from before the cells: laid out anew, block against block, with its
## rounds, losses, orders and reports as they stand.

## What an older save kept of the rows of a hundred men and of the lines they formed.
const OLD_KEYS: Array[String] = ["groups", "group_facing", "group_anchor_m", "group_size_version", "group_size_men",
	"group_size_reason", "group_size_regroup_pending", "geometry_version", "geometry_reason", "geometry_deferred_reason", "line_slot_m"]


## `{status}`: "complete", or "deferred" while a day is being resolved or the battle's round is
## still being written, since that round belongs to the old layout.
static func lay_out_old(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	if battle.has("cells_version"):
		return {"status": "complete"}
	if not state.day_resolution.is_empty() or not (battle.get("pending_round", {}) as Dictionary).is_empty():
		return {"status": "deferred"}
	for key: String in OLD_KEYS:
		battle.erase(key)
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			BattleBreak.bring(battle, side, code)
			var entry := Units.record(state, code)
			if entry != null and (entry.extra.has("group_next_slot") or entry.tie_read().holds("charge")):
				entry = Regiment.edit_of(state, code)
				entry.extra.erase("group_next_slot")
				if entry.tie != null:
					entry.tie.clear("charge")
			if entry != null and entry.tie_read().withdrawal_cause == "rout":
				battle.get_or_add("broken", {})[code] = state.absolute_day()
	var formed: Dictionary = battle.get("formed_day", {}).duplicate()
	BattleDeployment.choose_ground(repo, state, battle)
	if int(battle["rounds"]) > 0 and String(battle["town"]) == "":   # it already fights: its lines have closed
		battle["joined_day"] = state.absolute_day()
	elif not formed.is_empty():
		battle["formed_day"] = formed
	return {"status": "complete"}
