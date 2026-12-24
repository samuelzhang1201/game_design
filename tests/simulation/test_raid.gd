extends SessionTest
## Explicit opt-in: the foray of the prologue's first summer (beria, seed 48)
## played through the session as the game plays it, against the houses' men
## (docs/design/ECONOMY_SYSTEM.md §5.2-5.3, PROLOGUE_ACTS.md §3.5). The king's
## own regiments stand far from the western march, and a house's men are his
## only once summoned. Left alone, the march's houses meet the foray
## themselves; the border rumour's SUMMON brings the march's house's men to the
## king's hand in time to beat it.

const Play := preload("res://tests/invasion_play.gd")
const SEED := 48
const LAST_DAY := 160


func _state() -> GameState:
	return session.kernel.state


func _foray() -> String:
	for row: Dictionary in session.kernel.data.raid_hosts:
		if String(row["role"]) == EnemyAi.ROLE_RAIDER:
			return String(row["host_code"])
	return ""


## One day through the session: a parley and a battle's decision answered as the commander
## would, a face-off's notice acknowledged, every council beat answered with
## its first choice. Noted in `seen`: the foray's beat (DefeatSystem.BEAT_PREFIX),
## and each battle the foray fights, by id, as {codes: the player's regiments
## in it and their houses, last_day: the last day it stood}; and `lost_days`, each day it lost a field.
func _day(seen: Dictionary) -> void:
	var data := session.kernel.data
	var out: Dictionary = session.run(&"advance_day")
	while String(out["status"]) == "blocked":
		var d: Dictionary = out["decision"]
		var token := String(d["token"])
		var choice := Play.unattended_choice(data, _state(), d)
		if choice == "":
			choice = BattleEvents.commander_choice(data, _state(), _state().battle_events[token])
		session.run(&"resolve_battle_decision", [token, choice])
		out = session.run(&"advance_day")
	assert_eq(String(out["status"]), "complete", "day %d" % _state().absolute_day())
	for c: String in EnemyAi.regiments_of(_state(), _foray()):
		var b := BattleSystem.battle_of(_state(), c)
		if b.is_empty():
			continue
		var entry: Dictionary = (seen["battles"] as Dictionary).get(int(b["id"]), {"codes": {}})
		for code: String in (b["def"] if c in (b["att"] as Array) else b["att"]):
			entry["codes"][code] = HouseLevies.house_of(data, _state(), code)
		entry["last_day"] = _state().absolute_day()
		seen["battles"][int(b["id"])] = entry
	var lost := int((_state().ai_hosts[_foray()] as Dictionary).get("field_lost_day", -1))
	if lost >= 0 and not lost in (seen["lost_days"] as Array):
		(seen["lost_days"] as Array).append(lost)
	while not _state().pending_event.is_empty():
		var id := String(_state().pending_event["event_id"])
		if id.begins_with(DefeatSystem.BEAT_PREFIX):
			seen["beat"] = id
		session.run(&"apply_event_choice", [String(_state().pending_event["choices"][0]["choice_id"])])


## A run from the campaign's start until the foray's beat opens, `each_day`
## called before every day.
func _played(each_day: Callable) -> Dictionary:
	session.run(&"start_campaign", [SEED])
	var seen := {"battles": {}, "beat": "", "lost_days": []}
	while _state().absolute_day() < LAST_DAY and String(seen["beat"]) == "":
		each_day.call(seen)
		_day(seen)
	gut.p("day %d: beat %s, battles %s, fields lost on days %s" % [_state().absolute_day(), seen["beat"], seen["battles"],
		seen["lost_days"]])
	return seen


## The player's regiments of every battle the foray lost its field in (WarBeats
## marks the day each ended), code -> house; {} for none.
func _lost_to(seen: Dictionary) -> Dictionary:
	var out := {}
	for id: int in seen["battles"]:
		var entry: Dictionary = seen["battles"][id]
		var last := int(entry["last_day"])
		if (seen["lost_days"] as Array).any(func(day: int) -> bool: return day >= last and day <= last + 1):
			out.merge(entry["codes"])
	return out


## No order given: the foray is turned back by the march's houses defending
## their own land, and its beat says so (W-02T).
func test_left_alone_the_houses_turn_the_foray_back() -> void:
	var seen := _played(func(_seen: Dictionary) -> void: pass)
	var data := session.kernel.data
	assert_eq(String(seen["beat"]), "war_02t", "turned back")
	assert_true(EnemyAi.beaten(data, _state(), EnemyAi.ROLE_RAIDER))
	var codes := _lost_to(seen)
	assert_false(codes.is_empty(), "the foray lost a field")
	for code: String in codes:
		assert_true(String(codes[code]) in HouseContract.houses(data, _state()), "%s is a house's" % code)
	for family: String in _state().houses:
		assert_false((_state().houses[family] as Dictionary).has("summons"), "nobody was summoned")


## The riders of the foray the crown sees now, those already turning for home left out.
func _riders_seen() -> Array:
	return Sighting.seen_foes(session.kernel.data, _state()).filter(func(c: String) -> bool:
		return String((_state().foes[c] as Dictionary).get("host", "")) == _foray() \
			and not BattleRetreat.homeward(_state(), c))


## Whether `code` waits for the king's next word: it fights nobody, follows
## no foe, does not fall back, and no courier rides to it.
func _idle(code: String) -> bool:
	var entry: Dictionary = _state().regiments[code]
	return not HouseLevies.engaged(session.kernel.data, _state(), code) and ArmyAttack.foe_of(_state(), code) == "" \
		and not bool(entry.get("battle_retreat", false)) \
		and not _state().couriers.any(func(r: Dictionary) -> bool: return String(r.get("target", "")) == code)


## The border rumour's SUMMON pressed the day after it is filed (the first the
## player can), through the order its button gives. The house's men, once come,
## gather at the town the letter names as threatened; once riders are seen,
## each idle regiment is ordered to attack the nearest. The foray loses a field
## in a battle they fought.
func test_the_rumours_summons_beats_the_foray_with_the_houses_men() -> void:
	var run := {"house": "", "gathering": {}}
	var seen := _played(func(_seen: Dictionary) -> void:
		var data := session.kernel.data
		if String(run["house"]) == "":
			for m: Dictionary in _state().missives:
				if String(m["kind"]) != "rumour":
					continue
				for a: Dictionary in MissiveLog.actions_of(data, _state(), m):
					var out: Dictionary = session.run(&"try_execute",
						[ActionRequest.make(String(a["action_code"]), (a["params"] as Dictionary).duplicate(true))])
					assert_true(bool(out["ok"]), str(out["error"]))
					run["house"] = String(a["params"]["house"])
					gut.p("day %d: summoned House %s" % [_state().absolute_day(), run["house"]])
			return
		var riders := _riders_seen()
		for code: String in HouseLevies.serving(data, _state(), String(run["house"])):
			if not HouseLevies.is_kings(data, _state(), code) or not _idle(code):
				continue
			var order := {"regiment": code}
			var to := Vector2i.ZERO
			if not riders.is_empty():
				var here := Units.at_m(data, _state(), code)
				riders.sort_custom(func(a: String, b: String) -> bool:
					return (Units.at_m(data, _state(), a) - here).length_squared() \
						< (Units.at_m(data, _state(), b) - here).length_squared())
				order["foe"] = riders[0]
				to = Units.at_m(data, _state(), riders[0])
			elif not (run["gathering"] as Dictionary).has(code):
				run["gathering"][code] = true
				to = Play.town_m(data, TownStores.nearest(data, ArmyRoute.metres_to_pack(data,
					EnemyAi.home_m(data, _state(), _foray())), TownStores.realm_towns(data, _state())))
			else:
				continue
			var at := ArmyRoute.metres_to_pack(data, to)
			order.merge({"x": at.x, "y": at.y})
			session.run(&"try_execute", [ActionRequest.make("ARMY_MARCH", order)]))
	var data := session.kernel.data
	var house := String(run["house"])
	assert_ne(house, "", "the rumour offered a summons")
	assert_true(EnemyAi.beaten(data, _state(), EnemyAi.ROLE_RAIDER), "the foray is beaten")
	var summoned := HouseLevies.regiments_of(data, _state(), house).filter(
		func(c: String) -> bool: return (_state().regiments[c] as Dictionary).has("service"))
	var codes: Array = _lost_to(seen).keys()
	assert_true(codes.any(func(c: String) -> bool: return c in summoned),
		"a field was lost to House %s's summoned men: %s" % [house, codes])
