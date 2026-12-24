class_name KingMapBridge
extends RefCounted
## Presentation copies; predicting the day never advances the live simulation.

var revision := 0
var _key: Array = []
var _snapshot: Dictionary = {}
var sight := Map3DSight.new()  ## the map's own once it has loaded (ShellDay.refresh_king_map)
var _revised: Array = []  ## the [state, kernel revision, dev] the snapshot was last checked at

## The king's map snapshot; with the kernel's revision, checked only when it moved (KERNEL_INTERFACE §6.3).
func make(repo: DataRepository, state: GameState, dev: bool = false, kernel_revision := -1) -> Dictionary:
	var revised := [state, kernel_revision, dev]
	if kernel_revision >= 0 and revised == _revised:
		return _snapshot
	_revised = revised
	var journal: Dictionary = state.day_resolution.get("journal", {})
	var phase := String(state.day_resolution.get("phase", ""))
	var committed := bool(journal.get("king_advanced", false)) or phase in ["encounters", "battles", "finish"] \
		or int(state.day_resolution.get("king_substep_index", -1)) >= 0
	var key := [state.get_instance_id(), state.absolute_day(), state.king_state.hash(),
		StateRecord.revision_of(state.regiments), StateRecord.revision_of(state.foes), StateRecord.revision_of_list(state.battles),
		state.province_owner.hash(), state.manor_owner.hash(), phase, committed, dev]
	if key == _key:
		return _snapshot
	_key = key
	revision += 1
	var king: Dictionary = state.king_state.duplicate(true)
	var path: Array = [KingSystem.position(state)]
	if not committed and int(king.get("last_advanced_day", 0)) != state.absolute_day():
		var preview := GameState.new()
		preview.tick = state.tick
		preview.day = state.day
		preview.king_state = king.duplicate(true)
		preview.army_roster = state.army_roster
		preview.regiments = state.regiments.duplicate()
		preview.foes = state.foes.duplicate()
		# no kernel holds the preview: its records are its own, the live ones are never written
		for code: String in preview.regiments:
			preview.regiments[code] = preview.regiments[code].clone() as Regiment
		for code: String in preview.foes:
			preview.foes[code] = preview.foes[code].clone() as Regiment
		var follow := String(king.get("follow_code", ""))
		var follow_path: Array = []
		if follow != "" and state.regiments.has(follow):
			follow_path = CourierSystem.day_path_of(repo, state, follow, MarchGround.of(repo, state))
			if not follow_path.is_empty():
				preview.regiments[follow].x_m = Vector2i(follow_path.back()).x
				preview.regiments[follow].y_m = Vector2i(follow_path.back()).y
		KingSystem.step_day(repo, preview)
		var end := KingSystem.position(preview)
		path = []
		if String(king.get("travel_state", "")) == "following" and not follow_path.is_empty():
			path = follow_path.duplicate()
		else:
			var old := MarchRoute.from_pairs(king.get("route", []))
			var remaining := MarchRoute.from_pairs(preview.king_state.get("route", []))
			path = old.slice(0, maxi(old.size() - remaining.size(), 0))
			if path.is_empty() or Vector2i(path.back()) != end:
				path.append(end)
	var camps: Dictionary = {}
	for reg: Dictionary in sight.regiments(repo, state, dev):
		var code := String(reg["regiment_code"])
		var held := Regiment.of(state, code)
		if held == null or held.camp_state == null:
			continue
		var camp: Dictionary = held.camp_state.to_dict()
		camp["under_attack"] = BattleSystem.battle_of(state, code) != null
		camps[code] = camp
	_snapshot = {"king": king, "king_path": path, "camps": camps, "absolute_day": state.absolute_day(), "day_committed": committed}
	return _snapshot
