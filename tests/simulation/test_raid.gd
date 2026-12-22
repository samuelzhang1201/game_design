extends SessionTest
## Explicit opt-in: the foray of the prologue's first summer (beria, seed 44)
## played through the session as the game plays it, against the houses' men
## (docs/design/ECONOMY_SYSTEM.md §5.2-5.3, PROLOGUE_ACTS.md §3.5). The king's
## own regiments stand far from the western march, and a house's men are his
## only once summoned. Left alone, the march's houses meet the foray
## themselves; the border rumour's SUMMON brings the march's house's men to the
## king's hand in time to beat it.

const Play := preload("res://tests/invasion_play.gd")
const SEED := 44
const LAST_DAY := 160
## How many days ahead of the foray's lead column, along its last day's march,
## the summoned men are sent: where a player who watches it go would meet it.
const LEAD_DAYS := 2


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


## The border rumour's SUMMON pressed the day after it is filed (the first the
## player can), through the order its button gives; once the house's men have
## come, each is sent LEAD_DAYS ahead of the foray every day. The foray loses
## a field in a battle they fought.
func test_the_rumours_summons_beats_the_foray_with_the_houses_men() -> void:
	var run := {"house": "", "prev": Vector2i(-1, -1)}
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
		var live := EnemyAi.live_regiments(data, _state(), _foray())
		if live.is_empty():
			return
		var e: Dictionary = _state().foes[live[0]]
		var now := Vector2i(int(e["x_m"]), int(e["y_m"]))
		var prev: Vector2i = run["prev"] if run["prev"] != Vector2i(-1, -1) else now
		run["prev"] = now
		var at := ArmyRoute.metres_to_pack(data, now + (now - prev) * LEAD_DAYS)
		for code: String in HouseLevies.serving(data, _state(), String(run["house"])):
			if HouseLevies.is_kings(data, _state(), code) and not HouseLevies.engaged(data, _state(), code):
				session.run(&"try_execute", [ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": at.x, "y": at.y})]))
	var data := session.kernel.data
	var house := String(run["house"])
	assert_ne(house, "", "the rumour offered a summons")
	assert_true(EnemyAi.beaten(data, _state(), EnemyAi.ROLE_RAIDER), "the foray is beaten")
	var summoned := HouseLevies.regiments_of(data, _state(), house).filter(
		func(c: String) -> bool: return (_state().regiments[c] as Dictionary).has("service"))
	var codes: Array = _lost_to(seen).keys()
	assert_true(codes.any(func(c: String) -> bool: return c in summoned),
		"a field was lost to House %s's summoned men: %s" % [house, codes])
