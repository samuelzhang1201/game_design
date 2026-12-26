extends GutTest
## The king's rite before a field battle (docs/design/BATTLE_PARLEY.md §5.3): when it is offered, what
## each does to the men, the court and the first round, and what it costs.
const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

const HOST := "host_test"


## Two units of the crown ("def") drawn up against one of HOST ("att"), the king by.
## Nobody calls a champion, and the men are plain: no traits, prestige 50.
func _field(king := true) -> Dictionary:
	var f := Scenario.formed(true)
	var s: GameState = f.state
	for code: String in f.battle.att.units:
		Regiment.edit_of(s, code).host = HOST
	s.ai_hosts[HOST] = HostMind.from_dict({})
	f["men"] = BattleParley.champions(f.repo, s, f.battle, "def")
	for id: String in f.men + BattleParley.champions(f.repo, s, f.battle, "att"):
		var c: Character = s.characters[id]
		c.traits = []
		c.attributes.merge({"boldness": 0, "temper": 0, "prestige": 50}, true)
	for code: String in f.battle.att.units + f.battle.def.units:
		Regiment.edit_of(s, code).morale = 60
	var at := Units.at_m(f.repo, s, String(f.battle.def.units[0])) + (Vector2i.ZERO if king else Vector2i(200000, 0))
	s.king_state.x_m = at.x
	s.king_state.y_m = at.y
	return f


## Passes the champions' step over and returns the rite's, {} when none waits.
func _to_rite(f: Dictionary) -> Dictionary:
	var asked := BattleParley.offer(f.repo, f.state, f.battle.id)
	if asked.status == "blocked" and asked.decision["step"] == "duel":
		assert_eq(BattleParley.choose(f.repo, f.state, String(asked.decision["token"]), "pass").status, "accepted")
		asked = BattleParley.offer(f.repo, f.state, f.battle.id)
	return asked.decision if asked.status == "blocked" else {}


func _do(f: Dictionary, choice: String) -> BattleParley.Reply:
	var asked := _to_rite(f)
	assert_has(asked.get("choices", []), choice)
	return BattleParley.choose(f.repo, f.state, String(asked.get("token", "")), choice)


func _told(line: Dictionary) -> Array:
	return (line["effects"] as Array).map(func(e: Dictionary) -> String: return "%s %s %d" % [e.kind, e.who, int(e.delta)])


func _morale(f: Dictionary, code: String) -> int:
	return Units.record(f.state, code).morale


func _permille(f: Dictionary, code: String) -> Array:
	return BattleEvents.factors(f.state, f.battle, code).map(func(row: Dictionary) -> int: return int(row["permille"]))


func test_the_step_follows_the_champions_and_waits_across_a_save() -> void:
	var f := _field()
	var asked := _to_rite(f)
	assert_eq(asked["step"], "rite")
	assert_eq(asked["kind"], "parley")
	assert_eq(asked["choices"], ["raise:" + String(f.men[0]), "raise:" + String(f.men[1]), "pray", "banner", "strike", "pass"])
	var loaded := Scenario.roundtrip(f.state)
	assert_eq(BattleParley.offer(f.repo, loaded, f.battle.id).decision, asked, "a load waits on the same choice")
	for s: GameState in [f.state, loaded]:
		assert_eq(BattleParley.choose(f.repo, s, String(asked["token"]), "nonsense").status, "invalid")
		assert_eq(BattleParley.choose(f.repo, s, String(asked["token"]), "pray").status, "accepted")
		assert_eq(BattleParley.offer(f.repo, s, f.battle.id).status, "complete", "one rite a battle")
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(f.state), "the answer after a load")


func test_nobody_is_asked_while_the_king_is_away() -> void:
	assert_eq(_to_rite(_field(false)), {}, "a king's commander does no rite")


func test_it_stands_alone_where_neither_side_has_a_man_to_send() -> void:
	var f := _field()
	for code: String in f.battle.att.units + f.battle.def.units:
		UnitRoster.edit_of(f.state, code).commander_id = ""
	var asked := BattleParley.offer(f.repo, f.state, f.battle.id)
	assert_eq([asked.status, asked.decision.get("step"), asked.decision.get("choices")], ["blocked", "rite", ["pray", "banner", "strike", "pass"]])
	assert_eq(BattleParley.choose(f.repo, f.state, String(asked.decision["token"]), "pass").status, "accepted")
	assert_eq(BattleParley.offer(f.repo, f.state, f.battle.id).status, "none")
	assert_eq(int(f.state.ai_hosts[HOST].parley_after_day), -1, "nobody talked with the host")


func test_passing_it_over_changes_nothing() -> void:
	var f := _field()
	_to_rite(f)
	var before := Scenario.roundtrip(f.state)
	(before.battles[0] as Battle).talk.rites.pending = null
	var reply := _do(f, "pass")
	assert_eq([reply.status, reply.rite, reply.events], ["accepted", {}, []])
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(before), "as though it had never been asked")


func test_a_banneret_is_raised_once_in_his_life() -> void:
	var f := _field()
	var man := String(f.men[0])
	var other := String(f.men[1])
	var c: Character = f.state.characters[man]
	var envious: Character = f.state.characters[other]
	var kinsman: Character = f.state.characters["char_marshal"]
	kinsman.family_name = c.family_name
	envious.family_name = "Elsewhere"
	var before := [c.opinion, kinsman.opinion, envious.opinion]
	var own := BattleParley.unit_of(f.state, f.battle, "def", man)
	var line := _do(f, "raise:" + man).rite
	assert_true(c.is_banneret())
	assert_eq([c.opinion, kinsman.opinion, envious.opinion], [before[0] + 12, before[1] + 4, before[2] - 3])
	assert_eq(int(c.attributes["prestige"]), 60)
	assert_eq(_morale(f, own), 70)
	assert_eq(_morale(f, BattleParley.unit_of(f.state, f.battle, "def", other)), 60, "his unit alone")
	assert_eq([line["rite"], line["man"]], ["raise", man])
	assert_has(_told(line), "opinion %s -3" % other)
	assert_has(f.battle.book.report_events, line)
	assert_false(man in BattleKingsRite.may_be_raised(f.repo, f.state, f.battle), "once in his life")
	assert_true(Scenario.roundtrip(f.state).characters[man].is_banneret(), "for good")


func test_a_man_of_less_prestige_does_not_mind() -> void:
	var f := _field()
	(f.state.characters[f.men[1]] as Character).attributes["prestige"] = 49
	(f.state.characters[f.men[1]] as Character).family_name = "Elsewhere"
	assert_eq(BattleKingsRite.slighted(f.repo, f.state, f.battle, f.men[0]), [])
	assert_eq(BattleKingsRite.slighted(f.repo, f.state, f.battle, f.men[1]), [f.men[0]])


func test_a_prayer_lifts_the_men_and_gives_the_enemy_the_first_blow() -> void:
	for church: float in [40.0, 60.0]:
		var f := _field()
		f.state.metrics["church_opinion"] = church
		var line := _do(f, "pray").rite
		for code: String in f.battle.def.units:
			assert_eq(_morale(f, code), 68 if church >= 60.0 else 65, "church %d" % church)
			assert_eq(_permille(f, code), [])
		assert_eq(float(f.state.metrics["church_opinion"]), church + 2.0)
		var foe := String(f.battle.att.units[0])
		assert_eq(_morale(f, foe), 60)
		assert_eq(_permille(f, foe), [1100])
		f.state.day += 1
		assert_eq(_permille(f, foe), [1100], "the day the lines close")
		f.state.day += 1
		assert_eq(_permille(f, foe), [], "the first round only")
		assert_has(_told(line), "church %s 2" % f.repo.resolve_realm("player_realm"))


## Ends the battle as a rout of `beaten`, whose units are gone from the field; the day's events of it.
func _routed(f: Dictionary, beaten: String) -> Array:
	var events: Array = []
	f.battle.side(beaten).units.clear()
	BattleSystem.close(f.repo, f.state, f.battle, "rout_attacker" if beaten == "att" else "rout_defender", events)
	return events


func test_the_banner_lifts_the_men_to_the_end_of_the_battle() -> void:
	var f := _field()
	var line := _do(f, "banner").rite
	for code: String in f.battle.def.units:
		assert_eq(_morale(f, code), 60 + int(f.repo.bal("rite_banner_morale")))
	assert_eq(_morale(f, String(f.battle.att.units[0])), 60, "the enemy's men see nothing in it")
	var king: BattleRite.KingsRite = f.battle.talk.rites.king
	assert_eq([king.kind, king.man, king.effects], ["banner", "", line["effects"]])
	assert_true(BattleKingsRite.banner_flies(Scenario.roundtrip(f.state).battles[0]), "a save keeps it")
	f.state.day += 20
	assert_eq(BattleKingsRite.morale_decay_permille(f.repo, f.state, f.battle, f.battle.def.units[0]),
		int(f.repo.bal("rite_banner_decay_permille")), "to the end of the battle")
	assert_eq(BattleKingsRite.morale_decay_permille(f.repo, f.state, f.battle, f.battle.att.units[0]), 1000)


func test_a_field_lost_under_the_banner_costs_the_king_and_no_other_does() -> void:
	for case: Array in [["banner", "def", true], ["banner", "att", false], ["pray", "def", false]]:
		var f := _field()
		_do(f, case[0])
		var seated: Array = f.state.council.values().filter(func(id: String) -> bool: return f.state.characters.get(id) is Character)
		var before := seated.map(func(id: String) -> int: return (f.state.characters[id] as Character).opinion)
		var legitimacy := float(f.state.metrics["legitimacy"])
		var events := _routed(f, case[1])
		var paid := 1 if case[2] else 0
		assert_eq(float(f.state.metrics["legitimacy"]), legitimacy - 6.0 * paid, str(case))
		assert_eq(seated.map(func(id: String) -> int: return (f.state.characters[id] as Character).opinion),
			before.map(func(was: int) -> int: return was - 3 * paid), str(case))
		var told := events.filter(func(e: Dictionary) -> bool: return e["kind"] == "rite")
		assert_eq(told.size(), paid, str(case))
		if paid == 1:
			assert_eq([told[0]["rite"], told[0]["crown_side"]], ["banner_lost", "def"])
			assert_false(Words.text(f.repo, f.state, BattleRiteView.letter(told[0], "the ford")).contains("letter."))


func test_a_merged_line_keeps_the_banner() -> void:
	var f := _field()
	_do(f, "banner")
	var gone: Battle = f.battle
	var survivor := Battle.from_dict({"id": 99, "att": gone.def.codes(), "def": gone.att.codes(), "rounds": 0, "start_day": 5,
		"town": "", "place_x_m": 0, "place_y_m": 0, "actions": {}})
	for of_its_own: String in ["", "pray"]:
		survivor.talk.rites = BattleRite.new()
		if of_its_own != "":
			survivor.talk.rites.king = BattleRite.KingsRite.new()
			survivor.talk.rites.king.kind = of_its_own
		BattleKingsRite.fold(survivor, gone)
		assert_true(BattleKingsRite.banner_flies(survivor), "it flies over the whole line")


func test_a_strike_finds_the_enemy_unready_and_costs_the_kings_honour() -> void:
	var f := _field()
	var seats: Dictionary = f.state.council
	for seat: String in seats:
		(f.state.characters[seats[seat]] as Character).attributes.merge({"piety": 0, "integrity": 0}, true)
	var pious: Character = f.state.characters[seats["chaplain"]]
	var honest: Character = f.state.characters[seats["marshal"]]
	pious.attributes["piety"] = 60
	honest.attributes["integrity"] = 60
	var before := [pious.opinion, honest.opinion, float(f.state.metrics["legitimacy"])]
	var realm := String(f.repo.resolve_realm("player_realm"))
	DevelopmentSystem.seed(f.repo, f.state)
	var chivalry := DevelopmentSystem.score(f.state, realm, "chivalry")
	var line := _do(f, "strike").rite
	assert_eq([pious.opinion, honest.opinion, float(f.state.metrics["legitimacy"])], [before[0] - 4, before[1] - 4, before[2] - 2.0])
	assert_eq((line["effects"] as Array).filter(func(e: Dictionary) -> bool: return e.kind == "opinion").size(), 2, "nobody else at court minds")
	assert_eq(DevelopmentSystem.score(f.state, realm, "chivalry"), chivalry - 20)
	assert_eq(_permille(f, String(f.battle.att.units[0])), [800])
	assert_eq(BattleOrders.kind(f.battle, "def"), "attack")
	assert_true(BattleKingsRite.struck(f.state, f.battle))
	f.state.ai_hosts[HOST].hold_talks_until(f.state.absolute_day() + 10)
	f.state.day += 20
	assert_true(BattleParley.in_cooldown(f.state, f.battle, "att"), "that host never talks again")
	assert_false(BattleKingsRite.struck(f.state, f.battle))
	for e: Dictionary in line["effects"]:
		assert_true(Msg.is_message(e.reason), "every effect carries its reason")


func test_an_honour_bound_realm_does_not_strike() -> void:
	var f := _field()
	DevelopmentSystem.move(f.repo, f.state, f.repo.resolve_realm("player_realm"), "chivalry", 1000, Msg.make("test"))
	assert_eq(BattleKingsRite.strike_refusal(f.repo, f.state, f.battle).key, "battle.rite.refused.honour_bound")
	assert_false("strike" in _to_rite(f)["choices"])


## A host that would not take the fight draws off on the morning after the talks; one struck at once
## has no such morning.
func test_a_struck_host_fights_the_first_round() -> void:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	repo.balance.merge({"king_battle_reach_m": 10000}, true)
	for doctrine in repo.ai_doctrines.values():
		doctrine.engage_odds_permille = 1001   # it never likes the odds
	for choice: String in ["pass", "strike"]:
		var s := Scenario.contact(repo, 10)
		var foe := String(s.foes.keys()[0])
		var host := Play.host(repo, RaidHost.ROLE_RAIDER)
		Regiment.edit_of(s, foe).host = host
		s.ai_hosts[host] = HostMind.from_dict({"mode": HostMind.MODE_ADVANCE, "target_kind": "", "target_id": "", "think_day": 0, "plunder": 0})
		var at := Units.at_m(repo, s, String(Play.land_regiments(repo, 400)[0]))
		s.king_state.x_m = at.x
		s.king_state.y_m = at.y
		var engine := TickEngine.new(repo)
		var told: Array = []
		var asked := false
		var leaving := []   # the foe's order in the first round
		for i: int in 8:
			var out := engine.resolve_day(s)
			while out.status == "blocked":
				var step := String(out.decision.get("step", ""))
				var answer := Play.unattended_choice(repo, s, out.decision)
				if step == "rite":
					asked = true
					answer = choice
				elif step != "":
					answer = "refuse" if "refuse" in out.decision["choices"] else "pass"
				elif answer == "":
					answer = String(out.decision["choices"][0])
				engine.resolve_decision(s, String(out.decision["token"]), answer)
				out = engine.resolve_day(s)
			told.append_array(out.journal.battles)
			if leaving.is_empty() and not s.battles.is_empty() and s.battles[0].rounds > 0:
				leaving = [s.battles[0].side(Battle.side_of(s.battles[0], foe)).order.kind == "retreat"]
		assert_true(asked, "the day stopped on the rite")
		assert_eq(leaving, [choice == "pass"], choice)
		assert_eq(told.filter(func(e: Dictionary) -> bool: return e["kind"] == "rite").size(), 0 if choice == "pass" else 1,
			"the day tells a rite once, and nothing of none")


func test_the_map_is_told_of_the_rite_on_its_day_only() -> void:
	var f := _field()
	var s: GameState = f.state
	var realm: String = f.repo.resolve_realm("player_realm")
	var shows := func(state: GameState) -> Array[BattleMapView.RiteShow]:
		return BattlePresentation.map_snapshot(f.repo, state, realm).rite_shows
	_to_rite(f)
	assert_eq(shows.call(s).size(), 0, "nothing while he chooses")
	_do(f, "raise:" + String(f.men[1]))
	for state: GameState in [s, Scenario.roundtrip(s)]:
		assert_eq(shows.call(state).size(), 1)
		var show: BattleMapView.RiteShow = shows.call(state)[0]
		assert_eq([show.key, show.kind, show.realm], ["rite:%d" % f.battle.id, "raise", realm])
		assert_eq(show.man_code, BattleParley.unit_of(s, f.battle, "def", f.men[1]))
		assert_has(show.line_codes, show.king_code)
		assert_eq(show.line_codes.size(), f.battle.def.units.size())
	s.king_state.follow_code = String(f.battle.def.units[1])
	assert_eq(shows.call(s)[0].king_code, String(f.battle.def.units[1]), "he stands before the men he rides with")
	f.battle["rounds"] = 1
	assert_eq(shows.call(s).size(), 0, "not once they fight")
	f.battle["rounds"] = 0
	s.day += 1
	assert_eq(shows.call(s).size(), 0, "nor the day after")
