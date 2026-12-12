class_name EnemyHostMarch
extends RefCounted
## A raider host on the ground: its meals, stationing at a town and the
## column that occupies it, a halted column, and its deployments before a
## battle (spec 2026-10-07-enemy-ai-and-battle-design §2-3). EnemyAi decides
## where it marches.

## Deduct after all battles, from the current custody holders, once per day.
static func eat_day(repo: DataRepository, state: GameState) -> void:
	for code: String in EnemyAi.host_codes(state):
		var mind: Dictionary = state.ai_hosts[code]
		if int(mind.get("meal_due_day", -1)) != state.absolute_day() \
				or int(mind.get("meal_eaten_day", -1)) == state.absolute_day():
			continue
		_eat(repo, state, code)
		mind["meal_eaten_day"] = state.absolute_day()

## A day's meal for every foe of the host (ArmyStores.eat_one).
static func _eat(repo: DataRepository, state: GameState, host_code: String) -> void:
	for c: String in EnemyAi.regiments_of(state, host_code):
		var reg := Units.row(repo, c, state)
		if not reg.is_empty():
			ArmyStores.eat_one(repo, state, reg, state.foes[c])

## Stop only arrived columns; distant frozen routes keep their daily budget.
static func station_at_town(repo: DataRepository, state: GameState, code: String,
		town: String, occupation: String) -> bool:
	var entry: Dictionary = state.foes[code]
	if not BattleSystem.battle_of(state, code).is_empty() or int(entry.get("disengaging", 0)) != 0:
		return false
	if code == occupation and BattleContacts.town_contact(repo, state, town, code) == "":
		return false
	if not SiegeSystem.at_town(repo, state, code, town):
		return false
	entry["order"] = ArmySystem.ORDER_GARRISON
	entry["dest_x_m"] = int(entry["x_m"])
	entry["dest_y_m"] = int(entry["y_m"])
	entry.erase("route_m")
	entry.erase("waypoints_m")
	return true


static func aim_with_camp_gate(repo: DataRepository, state: GameState, code: String,
		entry: Dictionary, to: Vector2i) -> void:
	CampSystem.ensure_legacy(repo, state, code)
	CampSystem.request_departure(state, code, state.absolute_day(), true)
	ArmyRoute.aim_entry(repo, entry, to, ArmyRoute.is_naval(repo, state, code))


## One nearest available column takes possession of an abandoned siege target.
## Other camps hold; equal distances use stable code order.
static func occupation_column(repo: DataRepository, state: GameState, host: String, to: Vector2i) -> String:
	var chosen := ""
	var best := 0
	for c: String in EnemyAi.live_regiments(repo, state, host):
		var e: Dictionary = state.foes[c]
		if int(e.get("disengaging", 0)) != 0 or not BattleSystem.battle_of(state, c).is_empty():
			continue
		var dx := int(e["x_m"]) - to.x
		var dy := int(e["y_m"]) - to.y
		var distance := dx * dx + dy * dy
		if chosen == "" or distance < best or (distance == best and c < chosen):
			chosen = c
			best = distance
	return chosen


## Whether a column halted before a unit (ArmyMarch.halt_before) is still in
## its standoff: bound for the same `to` it was, its enemy still obstructing
## the onward road, or its friendly blocker beside the target camp.
## Such a column is not re-aimed (a new aim_entry would wipe
## its halt and facing); a changed target, or a blocker gone, releases it.
static func stands_halted(repo: DataRepository, state: GameState, code: String, e: Dictionary, to: Vector2i) -> bool:
	if not e.has("halted_by") or not e.has("halt_aim_m"):
		return false
	var aim: Array = e["halt_aim_m"]
	if int(aim[0]) != to.x or int(aim[1]) != to.y:
		return false
	var b := String(e["halted_by"])
	var be: Dictionary = state.foes.get(b, state.regiments.get(b, {}))
	if be.is_empty() or ArmySystem.living_count(repo, state, b) <= 0:
		return false
	var reach := int(repo.bal("army_spread_reach_m"))
	var here := Vector2i(int(e["x_m"]), int(e["y_m"]))
	if not EnemyAi.within_m(here, Vector2i(int(be["x_m"]), int(be["y_m"])), reach):
		return false
	# A displaced enemy releases the march; friendly camps hold their target slot.
	var theirs := String(Units.row(repo, b, state).get("kingdom_code", ""))
	if theirs != repo.resolve_realm("raider_realm"):
		var radius := ArmyGround.unit_radius(repo, Units.row(repo, code, state)) \
			+ ArmyGround.unit_radius(repo, Units.row(repo, b, state))
		return not MarchClearance.first_entry(here, [to],
			[Vector2i(int(be["x_m"]), int(be["y_m"]))], [radius]).is_empty()
	return EnemyAi.within_m(here, Vector2i(aim[0], aim[1]), reach)


## Normalize legacy siege minds without advancing time or touching a day cursor,
## then convert an old save's siege figures (SiegeRecord.migrate).
## Called after a repository-backed load and before the day's battles.
static func ensure_deployments(repo: DataRepository, state: GameState, events: Array = []) -> void:
	for h: String in EnemyAi.host_codes(state):
		var mind: Dictionary = state.ai_hosts[h]
		if String(mind.get("mode", "")) not in [EnemyAi.MODE_DEPLOYING, EnemyAi.MODE_SIEGE]:
			continue
		if not mind.has("deployment"):
			start_deployment(repo, state, h)
			if int(mind.get("assault", 0)) == 1:
				mind["assault_due"] = 1
			mind["assault"] = 0
			if String(mind["mode"]) == EnemyAi.MODE_SIEGE:
				EnemyAi.set_mode(state, h, EnemyAi.MODE_DEPLOYING, "restoring deployment from actual column positions", events)
			update_deployment(repo, state, h, events)
	# an old save's siege figures move from the minds to GameState.sieges, once
	SiegeRecord.migrate(repo, state)


static func start_deployment(_repo: DataRepository, state: GameState, host: String) -> void:
	var mind: Dictionary = state.ai_hosts[host]
	mind["deployment"] = {"town": String(mind["target_id"]), "started_day": state.absolute_day(),
		"complete": false}


## Establishing a siege is a physical deployment, not a roll call of every
## original column. Late columns keep marching and contribute only on arrival.
static func update_deployment(repo: DataRepository, state: GameState, host: String, events: Array) -> void:
	var mind: Dictionary = state.ai_hosts[host]
	var deployment: Dictionary = mind["deployment"]
	var town := String(deployment["town"])
	for c: String in EnemyAi.live_regiments(repo, state, host):
		if not SiegeSystem.deployed_at(repo, state, c, town):
			continue
		deployment["complete"] = true
		deployment["completed_day"] = state.absolute_day()
		EnemyAi.set_mode(state, host, EnemyAi.MODE_SIEGE, "leading columns deployed at the town", events)
		return
