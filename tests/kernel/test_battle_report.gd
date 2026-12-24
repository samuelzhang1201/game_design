extends GutTest
const People := preload("res://tests/fixtures/military_people.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The battle report and the day hook: each local battlefield files its own
## letter after the round; remote reports ride separately and publish only at
## arrival. Numbers are the kernel's and words are locale/en.po `letter.battle.*`; a
## calm day files nothing.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.open_country(Play.open_on_invasion(SuiteData.repo()))
	Weather.forget()


## The player's land units of 400 men or more, in code order.
func _mine() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1" and ArmySystem.headcount(repo, r) >= 400:
			out.append(String(r["regiment_code"]))
	out.sort()
	return out


## The raider hosts' units (EnemyAi.host_units) of 400 men or more, in code order.
func _theirs() -> Array:
	var out: Array = []
	for h: Dictionary in repo.raid_hosts:
		for c: String in EnemyAi.host_units(repo, null, h):
			var reg := Units.row(repo, c)
			if String(reg.get("is_naval", "0")) != "1" and ArmySystem.headcount(repo, reg) >= 400:
				out.append(c)
	out.sort()
	return out


## A unit's opening ground, in metres (where the tests meet the enemy).
func _spot(_s: GameState, code: String) -> Vector2i:
	var r := Units.row(repo, code)
	return ArmyRoute.pack_to_metres(repo, Vector2(float(r["x"]), float(r["y"])))


## A suite campaign with the player's army parked out of the way
## (Play.park_army): a camp round the tests' ground would join their battles.
func _campaign(seed_value: int) -> GameState:
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, seed_value))
	Play.park_army(repo, s, _spot(s, _mine()[0]))
	return s


func _place(s: GameState, code: String, at: Vector2i) -> void:
	var e: Dictionary = s.regiments[code]
	e["x_m"] = at.x
	e["y_m"] = at.y
	e["dest_x_m"] = at.x
	e["dest_y_m"] = at.y
	e["order"] = ArmySystem.ORDER_STANDBY


func _foe(s: GameState, code: String, at: Vector2i) -> void:
	var st := ArmySystem.starting_state(repo, Units.row(repo, code))
	st["x_m"] = at.x
	st["y_m"] = at.y
	st["dest_x_m"] = at.x
	st["dest_y_m"] = at.y
	st["battle_plan"] = "attack"
	s.foes[code] = st


## One outcome row for every eff, so a round's result is known by hand.
func _one_tier(att_loss: int, def_loss: int, share: int, att_morale: int, def_morale: int,
		rout := "none") -> void:
	repo.battle_outcomes.clear()
	repo.battle_outcomes.append({"tier": "hand_made", "eff_min": 0, "eff_max": 1000,
		"attacker_loss_permille": att_loss, "defender_loss_permille": def_loss,
		"wounded_share_permille": share, "attacker_morale": att_morale,
		"defender_morale": def_morale, "rout": rout})
	repo.balance["battle_variance_permille"] = 0.0
	for k: String in repo.battle_stances:
		repo.battle_stances[k]["retreat_odds_permille"] = 0


## A campaign with one foe on top of one of the player's columns: the foe attacks.
func _meeting(seed_value := 7) -> Array:
	var s := _campaign(seed_value)
	var p: String = _mine()[0]
	var f: String = _theirs()[0]
	var at := _spot(s, p)
	_place(s, p, at)
	_foe(s, f, at + Vector2i(1000, 0))
	# These number/prose assertions observe the battle beside the king.
	s.king_state["x_m"] = at.x
	s.king_state["y_m"] = at.y
	return [s, p, f]


## This report trial explicitly answers local decisions from their current legal options.
func _day(engine: TickEngine, s: GameState) -> Dictionary:
	var out := Play.day(engine, s, true)
	while out["status"] == "blocked":
		var decision: Dictionary = out["decision"]
		assert_eq(String(decision["kind"]), "battle_event")
		var event: Dictionary = s.battle_events.get(String(decision["token"]), {})
		var choice := BattleEvents.commander_choice(repo, s, event)
		assert_ne(choice, "", "a lawful affordable choice is available")
		if choice == "":
			return out
		var result := engine.resolve_decision(s, String(decision["token"]), choice)
		assert_eq(String(result["status"]), "accepted")
		if result["status"] != "accepted":
			return out
		out = Play.day(engine, s, true)
	return out


func _battle_letters(s: GameState) -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "battle")


func _text_of(m: Dictionary) -> String:
	var parts: Array = []
	for f: Dictionary in m["facts"]:
		parts.append(Words.text(repo, null, f.get("text", "")))
	return "\n".join(parts)


func _round_events(events: Array) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return String(e["kind"]) == "round")


## Report tests choose auto-confirm explicitly so the complete day's output can
## be inspected without the encounter UI.
func _advance_day_auto(engine: TickEngine, state: GameState) -> void:
	var result := engine.resolve_day(state)
	while String(result["status"]) == "blocked":
		DayResolution.acknowledge(state.day_resolution, String(result["decision"]["token"]), "continue")
		result = engine.resolve_day(state)


## --- the hook ---------------------------------------------------------------

func test_battle_day_writes_one_missive() -> void:
	_one_tier(100, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	assert_false(engine.day_battles.is_empty(), "the day's battle events are kept")
	var letters := _battle_letters(s)
	assert_eq(letters.size(), 1, "one letter")
	assert_eq(String(letters[0]["column"]), "credible", "a battle report carries estimates of the foe: never ground truth")
	assert_eq(String(letters[0]["subject"]["kind"]), "regiment")
	assert_eq(String(letters[0]["subject"]["code"]), String(m[1]))
	# the next day the battle goes on and nobody breaks: the king there has the
	# day's report in his battle panel, and no letter
	_day(engine, s)
	assert_eq(_battle_letters(s).size(), 1, "no letter on a day like the last")
	assert_eq((s.king_state["battle_reports"] as Array).size(), 2, "the panel has each day's report")


## A battle's letters tell each day once: the rounds since the last one summed, on the day a unit
## breaks or the battle ends.
func test_the_next_letter_tells_the_days_between() -> void:
	_one_tier(100, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var between := {"dead": 0, "wounded": 0}
	for i: int in 2:
		_day(engine, s)
		for figure: String in between:
			between[figure] += int(_round_events(engine.day_battles)[0]["results"][m[1]][figure])
	assert_gt(int(between["dead"]), 0, "the days between cost men")
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	var battle: Dictionary = s.battles[0]
	BattleLetters.route(repo, s, [{"kind": "break", "battle_id": int(battle["id"]), "codes": [m[1]]}])
	var letters := _battle_letters(s)
	assert_eq(letters.size(), 2)
	var text := _text_of(letters.filter(func(l: Dictionary) -> bool: return "breaks and flees" in _text_of(l))[0])
	var label := String(Units.row(repo, m[1], s)["label"])
	assert_string_contains(text, "Days 2 to 3 at")
	assert_string_contains(text, "%s: %d dead, %d wounded" % [label, int(between["dead"]), int(between["wounded"])])
	assert_true((s.king_state["battle_untold"] as Dictionary).is_empty(), "nothing is told again")


## A militia that goes home as the battle at its town ends brings no letter of its own.
func test_a_militia_gone_home_is_told_in_the_letter_of_the_battle_that_ended() -> void:
	var m := _meeting()
	var s: GameState = m[0]
	_day(TickEngine.new(repo), s)
	var had := _battle_letters(s).size()
	var b: Dictionary = s.battles[0]
	BattleLetters.route(repo, s, [
		{"kind": "end", "battle_id": int(b["id"]), "why": "routed", "winner": "def", "att": [], "def": b["def"], "rounds": 2,
			"town": "altnesbury", "place_x_m": int(b["place_x_m"]), "place_y_m": int(b["place_y_m"]), "left": []},
		{"kind": MissiveWriter.MILITIA_HOME, "town": "altnesbury", "prisoners": 0, "to": "", "ours": true}])
	assert_eq(_battle_letters(s).size(), had + 1)
	assert_string_contains(_text_of(_battle_letters(s).filter(func(l: Dictionary) -> bool: return "is over" in _text_of(l))[0]), "gone home")


func test_a_king_who_was_away_a_day_is_told_of_it_when_he_is_back() -> void:
	_one_tier(100, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var at := KingSystem.position(s)
	s.king_state.merge({"x_m": 0, "y_m": 0}, true)
	_day(engine, s)
	var before: int = s.king_state["battle_reports"].size()
	s.king_state.merge({"x_m": at.x, "y_m": at.y}, true)
	_day(engine, s)
	assert_eq(s.king_state["battle_reports"].size(), before + 1, "he had none while he was away")
	assert_string_contains(_text_of(s.king_state["battle_reports"].back()), "Days 2 to 3 at")
	_day(engine, s)
	assert_string_contains(_text_of(s.king_state["battle_reports"].back()), "Day 4 at", "and only once")


func test_two_remote_battles_send_separate_letters_on_actual_arrival() -> void:
	_one_tier(100, 100, 500, -10, -10)
	var mine := _mine()
	var theirs := _theirs()
	if mine.size() < 2 or theirs.size() < 2:
		pending("the pack has fewer than two land regiments a side")
		return
	var s := _campaign(7)
	var far := Vector2i(200_000, 0)
	var at := _spot(s, mine[0])
	_place(s, mine[0], at)
	_place(s, mine[1], at + far)
	_foe(s, theirs[0], at + Vector2i(1000, 0))
	_foe(s, theirs[1], at + far + Vector2i(1000, 0))
	s.king_state["x_m"] = at.x - far.x
	s.king_state["y_m"] = at.y
	var engine := TickEngine.new(repo)
	assert_eq(String(_day(engine, s)["status"]), "complete")
	assert_eq(s.battles.size(), 2, "two battles")
	assert_eq(_round_events(engine.day_battles).size(), 2)
	assert_eq(_battle_letters(s).size(), 0, "remote facts are not published immediately")
	var couriers: Array = s.couriers.filter(func(c: Dictionary) -> bool: return c.kind == CourierSystem.KING_REPORT)
	assert_eq(couriers.size(), 2, "one physical report courier per battlefield")
	for courier: Dictionary in couriers:
		var place := Words.text(repo, s, BattleSystem.place_label(repo, s, BattleSystem.battle_by_id(s, int(CourierSystem.first_order(courier)["battle_id"]))))
		assert_ne(place, "")
		assert_eq(Words.text(repo, s, CourierSystem.headline(repo, CourierSystem.event_of("delivered", courier))),
			"The battle report from %s has come." % place, "the news names the battle's place")
	var expected: Array = []
	for courier: Dictionary in couriers:
		expected.append(int(CourierSystem.first_order(courier)["battle_id"]))
		assert_eq(int(CourierSystem.first_order(courier)["report"]["battle_id"]), expected.back())
	for day: int in int(repo.bal("courier_max_days")):
		if s.couriers.is_empty():
			break
		if s.day == Calendar.DAYS_PER_TICK:
			s.tick += 1
			s.day = 1
		else:
			s.day += 1
		CourierSystem.ride_day(repo, s)
	assert_true(s.couriers.is_empty(), "the actual report rides arrived")
	var letters := Play.letters(s, "king_report")
	assert_eq(letters.size(), 2, "two separate delivered battlefield reports")
	var received: Array = s.king_state.get("battle_reports", []).map(func(report: Dictionary) -> int: return int(report["battle_id"]))
	expected.sort()
	received.sort()
	assert_eq(received, expected, "neither battlefield borrows the other's report route")


func test_calm_day_writes_nothing() -> void:
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	var engine := TickEngine.new(repo)
	var before := s.missives.size()
	_day(engine, s)
	assert_true(engine.day_battles.is_empty())
	assert_eq(_battle_letters(s).size(), 0)
	var added: Array = s.missives.slice(before).map(func(x: Dictionary) -> String: return String(x["kind"]))
	assert_false("battle" in added, "a calm day files no battle letter (other kinds are not ours): %s" % str(added))


func test_a_delivered_stance_takes_hold_the_day_the_courier_lands() -> void:
	# settle_day runs AFTER ride_day inside the one day: the day he lands the
	# battles still run on the old stance, but stance_next is the stance by
	# the day's end
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	var code: String = _mine()[0]
	var actions := ActionSystem.new(repo)
	actions.execute(ActionRequest.make("ARMY_STANCE", {"regiment": code, "stance": "hold"}), s)
	assert_eq(s.couriers.size(), 1)
	var engine := TickEngine.new(repo)
	for day in int(repo.bal("courier_max_days")):
		_day(engine, s)
		if s.couriers.is_empty():
			break
	assert_true(s.couriers.is_empty(), "delivered")
	assert_eq(String(s.regiments[code]["stance"]), "hold", "settled in the day's own end")
	assert_false(s.regiments[code].has("stance_next"))


## --- the numbers -------------------------------------------------------------

func test_report_numbers_come_from_the_engine() -> void:
	_one_tier(100, 200, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var round_ev: Dictionary = _round_events(engine.day_battles)[0]
	var results: Dictionary = round_ev["results"]
	assert_eq(results.size(), 2)
	var text := _text_of(_battle_letters(s)[0])
	var p := String(m[1])
	var f := String(m[2])
	for code: String in results:
		var r: Dictionary = results[code]
		assert_gt(int(r["dead"]) + int(r["wounded"]), 0, "the hand-made tier costs men")
	# our own regiment's losses exactly, the kernel's own numbers
	var pr: Dictionary = results[p]
	var p_label := String(Units.row(repo, p, s)["label"])
	assert_string_contains(text, "%s: %d dead, %d wounded" % [p_label, int(pr["dead"]), int(pr["wounded"])])
	# the enemy's as our men's count: the fog's estimate of its dead and wounded
	var fr: Dictionary = results[f]
	var span := SpySystem.estimate(repo, int(fr["dead"]) + int(fr["wounded"]),
		int(repo.bal("battle_foe_estimate_quality")), 0, int(repo.intel_facts["foe_losses"]["round_to"]))
	assert_string_contains(text, "%d–%d" % [int(span[0]), int(span[1])], "the enemy's losses as a span")
	# and the state agrees with what the letter says (the dead are the state's dead)
	for code: String in results:
		assert_eq(People.count(s, code, "dead"), int(results[code]["dead"]))


func test_every_morale_change_carries_a_reason_the_letter_leaves_out() -> void:
	_one_tier(100, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var round_ev: Dictionary = _round_events(engine.day_battles)[0]
	var text := _text_of(_battle_letters(s)[0])
	var changed := 0
	for code: String in round_ev["results"]:
		var r: Dictionary = round_ev["results"][code]
		if int(r["morale"]) == 0 or ArmySystem.is_foe(s, code):
			continue
		changed += 1
		assert_ne(Words.text(repo, s, r["reason"]), "", "the engine gave a reason")
		var label := String(Units.row(repo, code, s)["label"])
		assert_string_contains(text, "%s: %d dead, %d wounded, morale %s." % [label,
			int(r["dead"]), int(r["wounded"]), ("%+d" % int(r["morale"])).replace("-", "−")])
	assert_eq(changed, 1, "our side lost heart, and the letter says how much")


func test_a_regiment_that_leaves_is_named_with_why() -> void:
	_one_tier(1000, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var ends: Array = engine.day_battles.filter(func(e: Dictionary) -> bool: return String(e["kind"]) == "end")
	assert_eq(ends.size(), 1, "a side with no fit personnel ends the battle")
	var text := _text_of(_battle_letters(s)[0])
	var round_ev: Dictionary = _round_events(engine.day_battles)[0]
	assert_false((round_ev["left"] as Array).is_empty())
	for l: Dictionary in round_ev["left"]:
		assert_string_contains(text, String(Units.row(repo, String(l["code"]), s)["label"]))
		assert_eq(String(l["why"]), "broken")
		assert_string_contains(text, Words.text(repo, null, MissiveWriter.letter_words("battle_left_broken",
			{"unit": String(Units.row(repo, String(l["code"]), s)["label"])})))
	assert_false(text.contains("[missing template"), text)


## --- the fog (the enemy's figures are estimates) --------------------------

## A battle letter tells our own regiments' dead, wounded and morale exactly,
## with the kernel's reasons; of the enemy it gives ONE estimated span of its
## dead and wounded — never a foe regiment's exact dead, wounded or morale, its
## morale reason, nor either side's exact strength or the odds that would give
## the enemy's strength away.
func test_the_letter_gives_no_exact_foe_figure() -> void:
	_one_tier(100, 200, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var f := String(m[2])
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var round_ev: Dictionary = _round_events(engine.day_battles)[0]
	var fr: Dictionary = round_ev["results"][f]
	var text := _text_of(_battle_letters(s)[0])
	var f_label := String(Units.row(repo, f, s)["label"])
	assert_false(text.contains("%s: %d dead" % [f_label, int(fr["dead"])]), "no foe regiment's exact dead")
	var fr_why := Words.text(repo, s, fr["reason"])
	assert_false(text.contains(fr_why) and fr_why != Words.text(repo, s, round_ev["results"][m[1]]["reason"]),
		"no foe morale reason")
	assert_false(text.contains("morale " + ("%+d" % int(fr["morale"])).replace("-", "−")) and int(fr["morale"]) != int(round_ev["results"][m[1]]["morale"]),
		"no foe morale")
	for k: String in ["att_power", "def_power"]:
		assert_false(text.contains(str(int(round_ev[k]))), "no exact strength (%s %d)" % [k, int(round_ev[k])])
	assert_false(text.contains("%d in a thousand" % int(round_ev["odds"])), "no odds")
	var facts: Array = (_battle_letters(s)[0]["facts"] as Array).filter(func(x: Dictionary) -> bool:
		return String(x["key"]).begins_with("loss@"))
	assert_eq(facts.size(), 1, "one loss line: ours")
	# the siege's words give no besieger strength
	var lines := _battle_lines()
	for key: String in lines:
		var line := String(lines[key])
		if key.begins_with("siege_") or key.begins_with("battle_"):
			assert_false(line.contains("{attack}") or line.contains("{att_power}") or line.contains("{def_power}")
				or line.contains("{odds}"), "no enemy strength in: " + line)


## --- the words -----------------------------------------------------------------

func test_report_text_uses_templates_and_no_realm_names() -> void:
	for key: String in ["battle_start", "battle_join_att", "battle_join_def", "battle_round", "battle_loss", "battle_title",
			"battle_end_won", "battle_end_lost", "battle_end_draw", "battle_end_none", "battle_end_withdrawn",
			"battle_left_ordered", "battle_left_broken", "battle_left_rout", "battle_left_evade",
			"battle_left_retreat"]:
		assert_true(_battle_lines().has(key), key)
	# the authored cells never spell a kingdom: they say {player_realm} etc.
	var names: Array = []
	for k: String in repo.kingdoms:
		names.append(String(repo.kingdoms[k].get("label", k)))
	var lines := _battle_lines()
	for key: String in lines:
		if not key.begins_with("battle_"):
			continue
		for n: String in names:
			assert_false(n != "" and String(lines[key]).contains(n), "%s names %s" % [key, n])
	# the letter is the templates' words, filled
	_one_tier(100, 100, 500, -10, -10)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	var letter: Dictionary = _battle_letters(s)[0]
	var text := _text_of(letter)
	assert_false(text.contains("{") or text.contains("[missing") or text.contains("%"), text)
	var start: Dictionary = engine.day_battles.filter(func(e: Dictionary) -> bool: return String(e["kind"]) == "start")[0]
	var place := Words.text(repo, s, BattleSystem.place_label(repo, s, start))
	assert_string_contains(text, place)
	assert_string_contains(Words.text(repo, null, letter["title"]), place)
	var p_label := String(Units.row(repo, String(m[1]), s)["label"])
	var f_label := String(Units.row(repo, String(m[2]), s)["label"])
	assert_string_contains(Words.text(repo, null, ((letter["facts"] as Array)[0] as Dictionary)["text"]), f_label)
	assert_string_contains(Words.text(repo, null, ((letter["facts"] as Array)[0] as Dictionary)["text"]), p_label)


## Finish the route by placing the real routed unit beyond contact with every opponent.
func _separate_routed_side(s: GameState, engine: TickEngine, meeting: Array, rout: String) -> void:
	assert_eq(s.battles.size(), 1, "rout starts withdrawal; the battle persists while in contact")
	var code := String(meeting[2] if rout == "attacker" else meeting[1])
	var entry := Units.record_or_start(repo, s, code)
	var reach := int(repo.bal("battle_contact_km")) * 1000
	var battle: Dictionary = s.battles[0]
	var from := Units.at_m(repo, s, code)
	var away := Vector2.ZERO
	var side := BattleRules.side_of(battle, code)
	for enemy: String in battle["def" if side == "att" else "att"]:
		away += Vector2(from - Units.at_m(repo, s, enemy))
	Play.shift(s, code, Vector2i((away.normalized() * reach * 3).round()))
	entry["dest_x_m"] = entry["x_m"]
	entry["dest_y_m"] = entry["y_m"]
	entry["order"] = ArmySystem.ORDER_STANDBY
	_day(engine, s)


func _ending_text(rout: String) -> Array:
	_one_tier(100, 100, 500, -10, -10, rout)
	var m := _meeting()
	var s: GameState = m[0]
	var engine := TickEngine.new(repo)
	_day(engine, s)
	_separate_routed_side(s, engine, m, rout)
	var end: Dictionary = engine.day_battles.filter(func(e: Dictionary) -> bool: return String(e["kind"]) == "end")[0]
	var place := Words.text(repo, s, BattleSystem.place_label(repo, s, end))
	return [_text_of(_battle_letters(s).back()), place, int(end["rounds"])]


func test_the_ending_is_told_from_the_players_side() -> void:
	# the attacker (the foe) routs: we hold the field
	var won := _ending_text("attacker")
	var want_won := Words.text(repo, null, MissiveWriter.letter_words("battle_end_won", {"place": won[1], "rounds": won[2]}))
	assert_string_contains(String(won[0]), want_won)
	assert_false(String(won[0]).contains(Words.text(repo, null, MissiveWriter.letter_words("battle_end_lost",
		{"place": won[1], "rounds": won[2]}))))
	# the defender (us) routs: the foe holds the field
	var lost := _ending_text("defender")
	var want_lost := Words.text(repo, null, MissiveWriter.letter_words("battle_end_lost", {"place": lost[1], "rounds": lost[2]}))
	assert_string_contains(String(lost[0]), want_lost)
	assert_ne(want_won, want_lost, "told differently")
	assert_false(want_won.contains("{") or want_lost.contains("{"))


## --- the cap -------------------------------------------------------------------

func test_battle_letters_are_capped_apart() -> void:
	repo.balance["missive_keep_battle"] = 3.0
	repo.balance["missive_keep_per_column"] = 2.0
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	s.missives.clear()
	var first := MissiveLog.add(repo, s, MissiveLog.make("receipt", "credible", 1, MapTarget.point(Vector2.ZERO), "r", []))
	for i in 5:
		MissiveLog.add(repo, s, MissiveLog.make("battle", "credible", 1, MapTarget.point(Vector2.ZERO), "b%d" % i, []))
	var kinds: Array = s.missives.map(func(x: Dictionary) -> String: return String(x["kind"]))
	assert_eq(kinds.count("battle"), 3, "missive_keep_battle caps the battle letters")
	assert_eq(kinds.count("receipt"), 1, "a battle letter never pushes a receipt off")
	assert_true(MissiveLog.find(s, first).has("id"))
	# the newest three stay
	var titles: Array = s.missives.filter(func(x: Dictionary) -> bool: return String(x["kind"]) == "battle") \
		.map(func(x: Dictionary) -> String: return Words.text(repo, null, x["title"]))
	titles.sort()
	assert_eq(titles, ["b2", "b3", "b4"])
	# and the other kinds still run on their own cap
	for i in 4:
		MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", 1, MapTarget.point(Vector2.ZERO), "p%d" % i, []))
	kinds = s.missives.map(func(x: Dictionary) -> String: return String(x["kind"]))
	assert_eq(kinds.count("spy"), 2)
	assert_eq(kinds.count("battle"), 3)


func test_the_cap_key_exists() -> void:
	assert_true(repo.balance.has("missive_keep_battle"))
	assert_gt(int(repo.bal("missive_keep_battle")), 0)


## --- Under arms --------------------------------------------------

func test_under_arms_does_not_count_the_dead() -> void:
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	var code: String = _mine()[0]
	var heads := MilitaryRoster.living(s, code)
	assert_false(People.move(repo, s, code, "fit", "dead", 123, "reported_dead").has("error"))
	assert_false(People.move(repo, s, code, "fit", "wounded", 45, "reported_wounded").has("error"))
	var card: Dictionary = Words.worded(repo, s, MapRegiments.army_card(repo, code, s))
	var under := ""
	for st: Dictionary in card["stats"]:
		if String(st["key"]) == "army":
			under = String(st["text"])
	assert_eq(under, "%d (45 wounded)" % (heads - 123))
	assert_has(card["fields"], ["under_arms", str(heads - 123)])
	var rows: Dictionary = {}
	for sec: Dictionary in WarFolio.sections(repo, s, code):
		if String(sec["key"]) == "composition":
			for r: Dictionary in sec["rows"]:
				rows[Words.text(repo, s, r["label"])] = Words.text(repo, s, r["text"])
	assert_eq(rows["Under arms"], WarRoom.group(heads - 123))
	assert_eq(rows["Fit"], WarRoom.group(heads - 123 - 45))

func test_delivered_battle_reports_share_battle_cap_and_preserve_general_letters() -> void:
	repo.balance["missive_keep_battle"] = 3
	repo.balance["missive_keep_per_column"] = 2
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	s.missives.clear()
	s.couriers.clear()
	var spy := MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", s.absolute_day(), MapTarget.point(Vector2.ZERO), "Spy report", []))
	var general := MissiveLog.add(repo, s, MissiveLog.make("council", "credible", s.absolute_day(), MapTarget.point(Vector2.ZERO), "Council note", []))
	MissiveLog.add(repo, s, MissiveLog.make("battle", "credible", s.absolute_day(), MapTarget.point(Vector2.ZERO), "Local battle", []))
	var at := KingSystem.position(s)
	for i: int in 4:
		var payload := {"battle_id": 700 + i, "day": s.absolute_day(), "event_tokens": [],
			"title": "Remote battle %d" % i, "facts": [MissiveLog.words("report", "Report", "The commander's battlefield report.")]}
		CourierSystem.dispatch_king_report(repo, s, 700 + i, {"place_x_m": at.x, "place_y_m": at.y, "report": payload})
		CourierSystem.ride_day(repo, s)
	assert_true(s.couriers.is_empty(), "Reports were physically delivered beside the king")
	assert_false(MissiveLog.find(s, spy).is_empty(), "Remote battle reports cannot evict spy intelligence")
	assert_false(MissiveLog.find(s, general).is_empty(), "Remote battle reports cannot evict general correspondence")
	var battles: Array = s.missives.filter(func(letter: Dictionary) -> bool: return letter.kind in ["battle", "king_report"])
	assert_eq(battles.size(), 3, "Local and delivered reports share missive_keep_battle")
	assert_eq(battles.map(func(letter: Dictionary) -> String: return String(letter.title)), ["Remote battle 1", "Remote battle 2", "Remote battle 3"])
	for i: int in 4:
		MissiveLog.add(repo, s, MissiveLog.make("spy", "credible", s.absolute_day(), MapTarget.point(Vector2.ZERO), "Spy %d" % i, []))
	assert_eq(Play.letters(s, "spy").size(), 2, "General column cap still applies to spy letters")
	assert_eq(Play.letters(s, "king_report").size(), 3, "General letters cannot evict delivered battle reports")
	MissiveLog.add(repo, s, MissiveLog.make("battle", "credible", s.absolute_day(), MapTarget.point(Vector2.ZERO), "Newest local battle", []))
	battles = s.missives.filter(func(letter: Dictionary) -> bool: return letter.kind in ["battle", "king_report"])
	assert_eq(battles.map(func(letter: Dictionary) -> String: return String(letter.title)), ["Remote battle 2", "Remote battle 3", "Newest local battle"])

## The English table's letter.battle.* lines: {key without the prefix: text}.
static func _battle_lines() -> Dictionary:
	var table: Translation = load("res://locale/en.po")
	var out := {}
	for k: StringName in table.get_message_list():
		if String(k).begins_with("letter.battle."):
			out[String(k).trim_prefix("letter.battle.")] = String(table.get_message(k))
	return out


## The words of a quiet battle's end ("withdrawn"): who drew off.
func _withdrawn_key(left: Array) -> String:
	var s := SuiteData.campaign(repo, 7)
	var mine := String(_mine()[0])
	var foe := String(_theirs()[0])
	s.foes[foe] = ArmySystem.starting_state(repo, Units.row(repo, foe, s))
	var departures: Array = []
	for code: String in left:
		var c := mine if code == "mine" else foe
		departures.append({"code": c, "side": "att" if code == "mine" else "def", "why": "withdrawn"})
	var letter := MissiveWriter.battle_report(repo, s, [{"kind": "end", "battle_id": 77, "why": "withdrawn",
		"winner": "", "att": [mine], "def": [foe], "rounds": 3, "town": "", "place_x_m": 1000, "place_y_m": 1000,
		"left": departures}])
	for f: Dictionary in letter["facts"]:
		if String(f["key"]) == "end@77":
			return Msg.key_of(f["text"])
	return ""

func test_a_quiet_end_says_which_side_drew_off() -> void:
	assert_eq(_withdrawn_key(["foe"]), "letter.battle.battle_end_withdrawn", "the enemy drew off")
	assert_eq(_withdrawn_key(["mine"]), "letter.battle.battle_end_withdrawn_ours", "the king's men drew off")
	assert_eq(_withdrawn_key(["mine", "foe"]), "letter.battle.battle_end_draw", "both drew off")
