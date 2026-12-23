class_name KingSystem
extends RefCounted
## The king's physical location, separate from the royal regiment and the
## player's selected screen location.

static func initial_state(repo: DataRepository) -> Dictionary:
	var realm := repo.resolve_realm("player_realm")
	var kingdom: Dictionary = repo.kingdoms.get(realm, {})
	var capital := String(kingdom.get("capital_burg", ""))
	if not repo.burgs.has(capital):
		return {}
	var burg: Dictionary = repo.burgs[capital]
	var metres := ArmyRoute.pack_to_metres(repo,
		Vector2(float(burg.get("x", 0.0)), float(burg.get("y", 0.0))))
	return {
		"x_m": metres.x,
		"y_m": metres.y,
		"route": [],
		"follow_code": "",
		"travel_state": "stationary",
		"last_advanced_day": 0,
	}


static func position(state: GameState) -> Vector2i:
	var king: Dictionary = state.king_state
	return Vector2i(int(king.get("x_m", 0)), int(king.get("y_m", 0)))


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
static func set_route(repo: DataRepository, state: GameState, route: Array, reason: Variant) -> Dictionary:
	if Msg.is_blank(reason):
		return {"status": "error", "error": Msg.make("order.refused.king_no_reason")}
	if route.is_empty():
		return {"status": "error", "error": Msg.make("order.refused.king_no_destination")}
	ensure(repo, state)
	var points: Array = []
	for p: Variant in route:
		if not p is Vector2i:
			return {"status": "error", "error": Msg.make("order.refused.king_route_not_whole")}
		points.append(p)
	var here := position(state)
	var path := ArmyRoute.route_m_of(repo, here, points.slice(0, -1), points.back())
	var king: Dictionary = state.king_state
	king["route"] = MarchRoute.to_pairs(path)
	king["follow_code"] = ""
	king["travel_state"] = "travelling" if not path.is_empty() else "stationary"
	king["reason"] = reason
	return {"status": "ok", "route": king["route"].duplicate(true)}


## Travel to a field regiment, then follow its actual position each day.
static func follow(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code) or not state.army_roster.has(code):
		return {"status": "error", "error": Msg.make("order.refused.king_follow_not_friendly")}
	var entry: Dictionary = state.regiments.get(code, {})
	if String(entry.get("camp_town", reg.get("camp_town", ""))) != "":
		return {"status": "error", "error": Msg.make("order.refused.king_follow_not_in_field")}
	var target := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, reg))
	var king := state.king_state
	var points := ArmyRoute.route_m_of(repo, position(state), [], target)
	king["route"] = MarchRoute.to_pairs(points)
	king["follow_code"] = code
	king["travel_state"] = "rendezvous" if position(state) != Vector2i(roundi(target.x), roundi(target.y)) else "following"
	king["reason"] = Msg.make("outcome.king.rides_to_join", {"regiment": code})
	return {"status": "ok", "travel_state": king["travel_state"]}


## Sends the king to his army: to the regiment under his orders that stands nearest
## the invasion's first live column (nearest himself while none is over the border),
## to ride with it, or to the town it is quartered in. A king who already rides
## with a regiment stays with it. Returns the reason his journey now has, "" when
## the crown has no regiment to ride to.
static func ride_to_army(repo: DataRepository, state: GameState) -> Variant:
	ensure(repo, state)
	var with := String(state.king_state.get("follow_code", ""))
	if with != "" and state.army_roster.has(with):
		return state.king_state["reason"]
	var near := position(state)
	for h: String in EnemyAi.hosts_in(repo, state, EnemyAi.INVASION):
		var live := EnemyAi.live_regiments(repo, state, h)
		if String((state.ai_hosts[h] as Dictionary)["mode"]) != EnemyAi.MODE_ASSEMBLE and not live.is_empty():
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
	if follow(repo, state, best).get("status") != "ok":
		set_route(repo, state, [Units.at_m(repo, state, best)], Msg.make("outcome.king.rides_to_join", {"regiment": best}))
	return state.king_state["reason"]


## Advance at the royal travel pace once at the end of each absolute day.
static func step_day(repo: DataRepository, state: GameState) -> void:
	ensure(repo, state)
	var king: Dictionary = state.king_state
	var today := state.absolute_day()
	if int(king.get("last_advanced_day", 0)) == today:
		return
	king["last_advanced_day"] = today
	_advance(repo, state, daily_budget(repo, state))


static func daily_budget(repo: DataRepository, state: GameState) -> int:
	var path := MarchRoute.from_pairs(state.king_state.get("route", []))
	var left := MarchRoute.length_from(position(state), path)
	var pace := maxi(1, int(repo.bal("king_travel_km_per_day")) * 1000)
	var days := maxi(1, int(ceil(left / float(pace))))
	return int(ceil(left / float(days)))


## Freeze one royal budget per day; following synchronizes at every contact boundary.
static func step_substep(repo: DataRepository, state: GameState, tx: Dictionary) -> void:
	ensure(repo, state)
	if not tx.has("king_budget"):
		tx["king_budget"] = 0 if int(state.king_state.get("last_advanced_day", 0)) == state.absolute_day() else daily_budget(repo, state)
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
		state.king_state["last_advanced_day"] = state.absolute_day()
	(tx["journal"] as Dictionary)["king_state"] = state.king_state.duplicate(true)


static func _advance(repo: DataRepository, state: GameState, step: int) -> void:
	var king := state.king_state
	var follow_code := String(king.get("follow_code", ""))
	var follow_reg := Units.row(repo, follow_code, state) if follow_code != "" else {}
	if follow_code != "" and not follow_reg.is_empty() and state.army_roster.has(follow_code):
		var target := ArmyRoute.pack_to_metres(repo,
			ArmyRoute.position_of(repo, state, follow_reg))
		if String(king.get("travel_state", "")) == "following":
			king["x_m"] = target.x
			king["y_m"] = target.y
			return
		if position(state) == Vector2i(roundi(target.x), roundi(target.y)):
			king["travel_state"] = "following"
			king["route"] = []
			return
		if MarchRoute.from_pairs(king.get("route", [])).is_empty():
			king["route"] = MarchRoute.to_pairs(ArmyRoute.route_m_of(repo, position(state), [], target))
	else:
		king["follow_code"] = ""
		if String(king.get("travel_state", "")) == "following":
			king["travel_state"] = "stationary"
			return
	var path := MarchRoute.from_pairs(king.get("route", []))
	if path.is_empty():
		king["travel_state"] = "stationary"
		return
	var here := position(state)
	var left := MarchRoute.length_from(here, path)
	if left <= step:
		king["x_m"] = int(path.back().x)
		king["y_m"] = int(path.back().y)
		king["route"] = []
		king["travel_state"] = "stationary"
		return
	var walked := MarchRoute.walk(here, path, step)
	king["x_m"] = (walked["at"] as Vector2i).x
	king["y_m"] = (walked["at"] as Vector2i).y
	king["route"] = MarchRoute.to_pairs(walked["path"])
	king["travel_state"] = "rendezvous" if follow_code != "" else "travelling"


## Whether the king is at the battle `battle_id`; false for one that is over.
static func present(repo: DataRepository, state: GameState, battle_id: int) -> bool:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	return not battle.is_empty() and attends(repo, state, battle)


## Whether the king is at `battle`, a battle or an event of one: within `king_battle_reach_m` of
## its place or of a unit of the crown's in it, as the lines stand well off the place between them.
## A unit that left it in the event counts. At its end so does whoever holds the field: from there
## the king sees who does, however far his own men have run.
static func attends(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	return __within(repo, state, battle, int(repo.bal("king_battle_reach_m")))


## Whether the king is at the battle his unit `code` fights in; false for one in none and for a foe.
static func attends_battle_of(repo: DataRepository, state: GameState, code: String) -> bool:
	if not state.regiments.has(code):
		return false
	var battle := BattleSystem.battle_of(state, code)
	return not battle.is_empty() and attends(repo, state, battle)


static func __within(repo: DataRepository, state: GameState, battle: Dictionary, radius: int) -> bool:
	var codes: Array = battle.get("att", []) + battle.get("def", []) \
		+ battle.get("left", []).map(func(departure: Dictionary) -> String: return departure["code"])
	var over := String(battle.get("kind", "")) == "end"
	return Units.within(position(state), Vector2i(int(battle.get("place_x_m", 0)), int(battle.get("place_y_m", 0))), radius) \
		or codes.any(func(code: String) -> bool:
			return (state.regiments.has(code) or over and state.foes.has(code)) and Units.within(position(state), Units.at_m(repo, state, code), radius))


## A battle's passive royal morale support: the king close to it, within `king_command_radius_m`.
## Derived on read, never stored.
static func morale_support(repo: DataRepository, state: GameState, code: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code):
		return 0
	var battle := BattleSystem.battle_of(state, code)
	if battle.is_empty() or not __within(repo, state, battle, int(repo.bal("king_command_radius_m"))):
		return 0
	return int(repo.bal("king_battle_morale_support"))


## The king withdraws safely without changing the battle or its regiments.
static func safe_departure(repo: DataRepository, state: GameState, battle_id: int) -> Dictionary:
	if not present(repo, state, battle_id):
		return {"status": "error", "error": Msg.make("order.refused.king_not_at_battle")}
	var candidates: Array = []
	var march_grid := MarchPath.of_pack(repo)
	var realm := repo.resolve_realm("player_realm")
	var burgs: Array = repo.burgs.keys()
	burgs.sort()
	for code: String in burgs:
		var burg: Dictionary = repo.burgs[code]
		if MapOwnership.owner_of(repo, state, String(burg.get("province_code", ""))) != realm:
			continue
		var px := Vector2(float(burg.get("x", 0.0)), float(burg.get("y", 0.0)))
		var metres := ArmyRoute.pack_to_metres(repo, px)
		var route := ArmyRoute.route_m_of(repo, position(state), [], metres)
		var length := MarchRoute.length_from(position(state), route)
		if length > 0.0 and not route.is_empty() \
				and Vector2i(route.back()) == metres \
				and ArmyRoute.leg_clear(march_grid, position(state), route):
			candidates.append({"distance": int(ceil(length)), "code": code, "route": route})
	var king: Dictionary = state.king_state
	if candidates.is_empty():
		return {"status": "error", "error": Msg.make("order.refused.king_no_refuge")}
	king["follow_code"] = ""
	king["route"] = []
	king["travel_state"] = "safe_departure"
	king["reason"] = Msg.make("outcome.king.withdraws_from_battle")
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["distance"]) != int(b["distance"]):
			return int(a["distance"]) < int(b["distance"])
		return String(a["code"]) < String(b["code"]))
	king["route"] = MarchRoute.to_pairs(candidates[0]["route"])
	king["travel_state"] = "safe_departure"
	king["safe_battle_id"] = battle_id
	king["safe_destination"] = String(candidates[0]["code"])
	king["safe_origin_m"] = [position(state).x, position(state).y]
	return {"status": "ok"}


## Fill the only safe legacy default: the capital bound to this campaign's
## saved world. Old location prose and map selection are not coordinates.
static func ensure(repo: DataRepository, state: GameState) -> void:
	if state.king_state.is_empty():
		state.king_state = initial_state(repo)
