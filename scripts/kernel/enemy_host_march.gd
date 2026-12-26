class_name EnemyHostMarch
extends RefCounted
## A raider host on the ground: its meals, stationing at a town and the
## column that occupies it, a halted column, and its deployments before a
## battle. EnemyAi decides
## where it marches.

## Deduct after all battles, from the current custody holders, once per day.
static func eat_day(repo: DataRepository, state: GameState) -> void:
	for code: String in HostMind.host_codes(state):
		var mind := HostMind.of(state, code)
		if mind.meal_due_day != state.absolute_day() or mind.meal_eaten_day == state.absolute_day():
			continue
		_eat(repo, state, code)
		HostMind.edit_of(state, code).ate(state.absolute_day())

## A day's meal for every foe of the host (ArmyStores.eat_one).
static func _eat(repo: DataRepository, state: GameState, host_code: String) -> void:
	for c: String in HostMind.regiments_of(state, host_code):
		var reg := Units.row(repo, c, state)
		if reg != null and not EnemyMuster.fed_by_the_land(repo, state, host_code, c):
			ArmyStores.eat_one(repo, state, reg, Regiment.edit_of(state, c))

## Each of the host's columns has at least the supplies it would start a campaign with.
static func fill_stores(repo: DataRepository, state: GameState, host: String) -> void:
	for code: String in ArmySystem.live_regiments(repo, state, host):
		var full := ArmySystem.starting_state(repo, Units.row(repo, code, state), state)
		var entry := Regiment.edit_of(state, code)
		entry.supplies = maxi(entry.supplies, full.supplies)


## Stop only arrived columns; distant frozen routes keep their daily budget.
static func station_at_town(repo: DataRepository, state: GameState, code: String,
		town: String, occupation: String) -> bool:
	if Battle.of(state, code) != null or state.foes[code].tie.disengaging != 0:
		return false
	if code == occupation and BattleContacts.town_contact(repo, state, town, code) == "":
		return false
	if not SiegeGround.at_town(repo, state, code, town):
		return false
	var entry := Regiment.edit_of(state, code)
	entry.order = ArmySystem.ORDER_GARRISON
	entry.dest_x_m = entry.x_m
	entry.dest_y_m = entry.y_m
	entry.march.unset("route_m")
	entry.march.unset("waypoints_m")
	return true


## One nearest available column takes possession of an abandoned siege target.
## Other camps hold; equal distances use stable code order.
static func occupation_column(repo: DataRepository, state: GameState, host: String, to: Vector2i) -> String:
	var chosen := ""
	var best := 0
	for c: String in ArmySystem.live_regiments(repo, state, host):
		var e: Regiment = state.foes[c]
		if e.tie.disengaging != 0 or Battle.of(state, c) != null:
			continue
		var dx := e.x_m - to.x
		var dy := e.y_m - to.y
		var distance := dx * dx + dy * dy
		if chosen == "" or distance < best or (distance == best and c < chosen):
			chosen = c
			best = distance
	return chosen


## Normalize legacy siege minds without advancing time or touching a day cursor,
## then convert an old save's siege figures (SiegeOpening.migrate).
## Called after a repository-backed load and before the day's battles.
static func ensure_deployments(repo: DataRepository, state: GameState, events: Array = []) -> void:
	for h: String in HostMind.host_codes(state):
		var found := HostMind.of(state, h)
		if found.mode not in [HostMind.MODE_DEPLOYING, HostMind.MODE_SIEGE]:
			continue
		if found.deployment == null:
			start_deployment(repo, state, h)
			var mind := HostMind.edit_of(state, h)
			mind.owe_old_assault()
			if mind.mode == HostMind.MODE_SIEGE:
				HostMind.set_mode(state, h, HostMind.MODE_DEPLOYING, "restoring deployment from actual column positions", events)
			update_deployment(repo, state, h, events)
	# an old save's siege figures move from the minds to GameState.sieges, once
	SiegeOpening.migrate(repo, state)


static func start_deployment(_repo: DataRepository, state: GameState, host: String) -> void:
	HostMind.edit_of(state, host).start_deployment(state.absolute_day())


## Establishing a siege is a physical deployment, not a roll call of every
## original column. Late columns keep marching and contribute only on arrival.
static func update_deployment(repo: DataRepository, state: GameState, host: String, events: Array) -> void:
	var town := HostMind.of(state, host).deployment.town
	for c: String in ArmySystem.live_regiments(repo, state, host):
		if not SiegeGround.deployed_at(repo, state, c, town):
			continue
		HostMind.edit_of(state, host).complete_deployment(state.absolute_day())
		HostMind.set_mode(state, host, HostMind.MODE_SIEGE, "leading columns deployed at the town", events)
		return
