class_name KingMapBridge
extends RefCounted
## Presentation copies; predicting the day never advances the live simulation.

var revision := 0
var _key: Array = []
var _snapshot := Map3DSnapshot.new()
var sight := Map3DSight.new()  ## the map's own once it has loaded (ShellDay.refresh_king_map)
var _revised: Array = []  ## the [state, kernel revision, dev] the snapshot was last checked at

## The one made last.
func snapshot() -> Map3DSnapshot:
	return _snapshot


## Whether `make` would look at the state again. That takes milliseconds, so who can wait asks first.
func is_stale(state: GameState, dev: bool, kernel_revision: int) -> bool:
	return kernel_revision < 0 or _revised != [state, kernel_revision, dev]


## The king's map snapshot; with the kernel's revision, checked only when it moved (KERNEL_INTERFACE §6.3).
func make(repo: DataRepository, state: GameState, dev: bool = false, kernel_revision := -1) -> Map3DSnapshot:
	if not is_stale(state, dev, kernel_revision):
		return _snapshot
	_revised = [state, kernel_revision, dev]
	var today := state.day_resolution
	var phase := today.phase if today != null else ""
	var committed := today != null and today.king_has_gone()
	var key := [state.get_instance_id(), state.absolute_day(), state.king_state.get_instance_id(), state.king_state.revision,
		StateRecord.revision_of(state.regiments), StateRecord.revision_of(state.foes), StateRecord.revision_of_list(state.battles),
		state.province_owner.hash(), state.manor_owner.hash(), phase, committed, dev]
	if key == _key:
		return _snapshot
	_key = key
	revision += 1
	var king := state.king_state.clone()
	var path: Array = [KingSystem.position(state)]
	if not committed and king.last_advanced_day != state.absolute_day():
		var preview := GameState.new()
		preview.tick = state.tick
		preview.day = state.day
		preview.king_state = king.clone()
		preview.army_roster = state.army_roster
		preview.regiments = state.regiments.duplicate()
		preview.foes = state.foes.duplicate()
		# no kernel holds the preview: its records are its own, the live ones are never written
		for code: String in preview.regiments:
			preview.regiments[code] = preview.regiments[code].clone() as Regiment
		for code: String in preview.foes:
			preview.foes[code] = preview.foes[code].clone() as Regiment
		var follow := king.follow_code
		var follow_path: Array = []
		if follow != "" and state.regiments.has(follow):
			follow_path = CourierSystem.day_path_of(repo, state, follow, MarchGround.of(repo, state))
			if not follow_path.is_empty():
				preview.regiments[follow].x_m = Vector2i(follow_path.back()).x
				preview.regiments[follow].y_m = Vector2i(follow_path.back()).y
		KingSystem.step_day(repo, preview)
		var end := KingSystem.position(preview)
		path = []
		if king.travel_state == King.FOLLOWING and not follow_path.is_empty():
			path = follow_path.duplicate()
		else:
			var old := king.road()
			path = old.slice(0, maxi(old.size() - preview.king_state.route.size(), 0))
			if path.is_empty() or Vector2i(path.back()) != end:
				path.append(end)
	_snapshot = Map3DSnapshot.new(king, path, state.absolute_day())
	_snapshot.day_committed = committed
	for reg: Unit in sight.regiments(repo, state, dev):
		var code := reg.regiment_code
		var held := Regiment.of(state, code)
		if held != null and held.camp_state != null:
			_snapshot.camps[code] = Map3DSnapshot.Camp.new(held.camp_state.clone() as Regiment.Camp, BattleSystem.battle_of(state, code) != null)
	return _snapshot
