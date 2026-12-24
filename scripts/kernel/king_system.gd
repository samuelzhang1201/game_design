class_name KingSystem
extends RefCounted
## The king's physical location, separate from the royal regiment and the
## player's selected screen location.

## The king as a campaign begins: in his capital, not yet placed when the map has none.
static func initial_state(repo: DataRepository) -> King:
	var realm := repo.resolve_realm("player_realm")
	var kingdom: Dictionary = repo.kingdoms.get(realm, {})
	var capital := String(kingdom.get("capital_burg", ""))
	var king := King.new()
	if not repo.burgs.has(capital):
		return king
	var burg: Dictionary = repo.burgs[capital]
	king.stand(ArmyRoute.pack_to_metres(repo, Vector2(float(burg.get("x", 0.0)), float(burg.get("y", 0.0)))))
	return king


static func position(state: GameState) -> Vector2i:
	return state.king_state.at()


## Whether an order of the king's reaches his unit `code` with no courier: he is by it, or at the
## battle it fights in.
static func can_command(repo: DataRepository, state: GameState, code: String) -> bool:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code) or not state.regiments.has(code):
		return false
	var target := ArmyRoute.pack_to_metres(repo,
		ArmyRoute.position_of(repo, state, reg))
	return Vector2(position(state)).distance_to(Vector2(target)) <= int(repo.bal("king_command_radius_m")) \
		or attends_battle_of(repo, state, code)


## Set a route in whole metres. The final point is the destination; all prior
## points are walked in order. A reason is stored with the state transition.
static func set_route(repo: DataRepository, state: GameState, route: Array, reason: Variant) -> Answer:
	if Msg.is_blank(reason):
		return Answer.refused(Msg.make("order.refused.king_no_reason"))
	if route.is_empty():
		return Answer.refused(Msg.make("order.refused.king_no_destination"))
	ensure(repo, state)
	var points: Array = []
	for p: Variant in route:
		if not p is Vector2i:
			return Answer.refused(Msg.make("order.refused.king_route_not_whole"))
		points.append(p)
	var here := position(state)
	var path := ArmyRoute.route_m_of(repo, here, points.slice(0, -1), points.back())
	King.edit_of(state).set_out(path, King.TRAVELLING if not path.is_empty() else King.STATIONARY, "", reason)
	return Answer.new()


## Travel to a field regiment, then follow its actual position each day.
static func follow(repo: DataRepository, state: GameState, code: String) -> Answer:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code) or not state.army_roster.has(code):
		return Answer.refused(Msg.make("order.refused.king_follow_not_friendly"))
	var entry: Regiment = state.regiments.get(code)
	if (entry.camp_town if entry != null else String(reg.get("camp_town", ""))) != "":
		return Answer.refused(Msg.make("order.refused.king_follow_not_in_field"))
	var target := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, reg))
	King.edit_of(state).set_out(ArmyRoute.route_m_of(repo, position(state), [], target),
		King.RENDEZVOUS if position(state) != target else King.FOLLOWING, code,
		Msg.make("outcome.king.rides_to_join", {"regiment": code}))
	return Answer.new()


## Sends the king to his army: to the regiment under his orders that stands nearest
## the invasion's first live column (nearest himself while none is over the border),
## to ride with it, or to the town it is quartered in. A king who already rides
## with a regiment stays with it. Returns the reason his journey now has, "" when
## the crown has no regiment to ride to.
static func ride_to_army(repo: DataRepository, state: GameState) -> Variant:
	ensure(repo, state)
	var with := state.king_state.follow_code
	if with != "" and state.army_roster.has(with):
		return state.king_state.reason
	var near := position(state)
	for h: String in EnemyAi.hosts_in(repo, state, EnemyAi.INVASION):
		var live := EnemyAi.live_regiments(repo, state, h)
		if state.ai_hosts[h].mode != EnemyAi.MODE_ASSEMBLE and not live.is_empty():
			near = Units.at_m(repo, state, String(live[0]))
			break
	var codes: Array = state.regiments.keys()
	codes.sort()
	var best := ""
	var best_d := INF
	for code: String in codes:
		if not Units.can_fight(repo, state, code) or not HouseLevies.is_kings(repo, state, code):
			continue
		var d := Vector2(Units.at_m(repo, state, code)).distance_to(Vector2(near))
		if d < best_d:
			best = code
			best_d = d
	if best == "":
		return ""
	if not follow(repo, state, best).is_ok():
		set_route(repo, state, [Units.at_m(repo, state, best)], Msg.make("outcome.king.rides_to_join", {"regiment": best}))
	return state.king_state.reason


## Advance at the royal travel pace once at the end of each absolute day.
static func step_day(repo: DataRepository, state: GameState) -> void:
	ensure(repo, state)
	var today := state.absolute_day()
	if state.king_state.last_advanced_day == today:
		return
	King.edit_of(state).last_advanced_day = today
	_advance(repo, state, daily_budget(repo, state))


static func daily_budget(repo: DataRepository, state: GameState) -> int:
	var left := MarchRoute.length_from(position(state), state.king_state.road())
	var pace := maxi(1, int(repo.bal("king_travel_km_per_day")) * 1000)
	var days := maxi(1, int(ceil(left / float(pace))))
	return int(ceil(left / float(days)))


## Freeze one royal budget per day; following synchronizes at every contact boundary.
static func step_substep(repo: DataRepository, state: GameState, tx: Dictionary) -> void:
	ensure(repo, state)
	if not tx.has("king_budget"):
		tx["king_budget"] = 0 if state.king_state.last_advanced_day == state.absolute_day() else daily_budget(repo, state)
		tx["king_substep_index"] = -1
	var index := int(tx["substep_index"])
	if index <= int(tx.get("king_substep_index", -1)):
		return
	var count := maxi(1, int(tx["substep_count"]))
	var budget := int(tx["king_budget"])
	@warning_ignore("integer_division")
	var step := budget / count + (1 if index < budget % count else 0)
	_advance(repo, state, step)
	tx["king_substep_index"] = index
	if index == count - 1:
		King.edit_of(state).last_advanced_day = state.absolute_day()


static func _advance(repo: DataRepository, state: GameState, step: int) -> void:
	var king := King.edit_of(state)
	var follow_reg := Units.row(repo, king.follow_code, state) if king.follow_code != "" else {}
	if not follow_reg.is_empty() and state.army_roster.has(king.follow_code):
		var target := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, follow_reg))
		if king.travel_state == King.FOLLOWING:
			king.stand(target)
			return
		if king.at() == target:
			king.halt(King.FOLLOWING)
			return
		if king.route.is_empty():
			king.route = MarchRoute.to_pairs(ArmyRoute.route_m_of(repo, king.at(), [], target))
	else:
		king.follow_code = ""
		if king.travel_state == King.FOLLOWING:
			king.travel_state = King.STATIONARY
			return
	var path := king.road()
	if path.is_empty():
		king.travel_state = King.STATIONARY
		return
	if MarchRoute.length_from(king.at(), path) <= step:
		king.stand(path.back())
		king.halt()
		return
	var walked := MarchRoute.walk(king.at(), path, step)
	king.stand(walked.at)
	king.route = MarchRoute.to_pairs(walked.ahead)
	king.travel_state = King.RENDEZVOUS if king.follow_code != "" else King.TRAVELLING


## Whether the king is at the battle `battle_id`; false for one that is over.
static func present(repo: DataRepository, state: GameState, battle_id: int) -> bool:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	return battle != null and attends(repo, state, battle)


## Whether the king is at `battle`: within `king_battle_reach_m` of its place or of a unit of
## the crown's in it, as the lines stand well off the place between them.
static func attends(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	return __within(repo, state, battle.att.units + battle.def.units, battle.at(), false, int(repo.bal("king_battle_reach_m")))


## The same of an event of a battle. A unit that left it in the event counts. At its end so does
## whoever holds the field: from there the king sees who does, however far his own men have run.
static func attends_event(repo: DataRepository, state: GameState, event: Dictionary) -> bool:
	var codes: Array = event.get("att", []) + event.get("def", []) \
		+ event.get("left", []).map(func(departure: Dictionary) -> String: return departure["code"])
	return __within(repo, state, codes, Vector2i(int(event.get("place_x_m", 0)), int(event.get("place_y_m", 0))),
		String(event.get("kind", "")) == "end", int(repo.bal("king_battle_reach_m")))


## Whether the king is at the battle his unit `code` fights in; false for one in none and for a foe.
static func attends_battle_of(repo: DataRepository, state: GameState, code: String) -> bool:
	if not state.regiments.has(code):
		return false
	var battle := BattleSystem.battle_of(state, code)
	return battle != null and attends(repo, state, battle)


static func __within(repo: DataRepository, state: GameState, codes: Array, at: Vector2i, over: bool,
		radius: int) -> bool:
	return Units.within(position(state), at, radius) or codes.any(func(code: String) -> bool:
		return (state.regiments.has(code) or over and state.foes.has(code)) and Units.within(position(state), Units.at_m(repo, state, code), radius))


## A battle's passive royal morale support: the king close to it, within `king_command_radius_m`.
## Derived on read, never stored.
static func morale_support(repo: DataRepository, state: GameState, code: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code):
		return 0
	var battle := BattleSystem.battle_of(state, code)
	if battle == null or not __within(repo, state, battle.att.units + battle.def.units, battle.at(), false, int(repo.bal("king_command_radius_m"))):
		return 0
	return int(repo.bal("king_battle_morale_support"))


## The king withdraws safely without changing the battle or its regiments.
static func safe_departure(repo: DataRepository, state: GameState, battle_id: int) -> Answer:
	if not present(repo, state, battle_id):
		return Answer.refused(Msg.make("order.refused.king_not_at_battle"))
	var march_grid := MarchPath.of_pack(repo)
	var realm := repo.resolve_realm("player_realm")
	var burgs: Array = repo.burgs.keys()
	burgs.sort()
	var here := position(state)
	var nearest := INF
	var way: Array = []
	for code: String in burgs:   # in code order: of two as near, the first
		var burg: Dictionary = repo.burgs[code]
		if MapOwnership.owner_of(repo, state, String(burg.get("province_code", ""))) != realm:
			continue
		var metres := ArmyRoute.pack_to_metres(repo, Vector2(float(burg.get("x", 0.0)), float(burg.get("y", 0.0))))
		var route := ArmyRoute.route_m_of(repo, here, [], metres)
		var length := MarchRoute.length_from(here, route)
		if length > 0.0 and ceilf(length) < nearest and not route.is_empty() and Vector2i(route.back()) == metres \
				and ArmyRoute.leg_clear(march_grid, here, route):
			nearest = ceilf(length)
			way = route
	if way.is_empty():
		return Answer.refused(Msg.make("order.refused.king_no_refuge"))
	King.edit_of(state).set_out(way, King.SAFE_DEPARTURE, "", Msg.make("outcome.king.withdraws_from_battle"))
	return Answer.new()


## Puts a king without a place, an older save's, in his capital: the only safe default. Old location
## prose and map selection are not coordinates.
static func ensure(repo: DataRepository, state: GameState) -> void:
	if state.king_state.is_placed():
		return
	var home := initial_state(repo)
	if home.is_placed():
		King.edit_of(state).stand(home.at())
