extends GutTest
## The envoys before a field battle (docs/design/BATTLE_PARLEY.md §5.1), played through the day: the
## day stops on them first, and each agreement does to the two armies, the treasury and the court
## what the window told the king it would.
const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

const PRICE := 200


## A field battle of the crown against one unit of the `role` host, its lines formed, the king by.
func _field(role: String, king := true) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	repo.balance["king_battle_reach_m"] = 10000
	var s := Scenario.contact(repo, 10)
	var foe := String(s.foes.keys()[0])
	var own := String(Play.land_regiments(repo, 400)[0])
	var host := Play.host(repo, role)
	s.foes[foe]["host"] = host
	s.ai_hosts[host] = {"mode": EnemyAi.MODE_ADVANCE, "target_kind": "", "target_id": "", "think_day": 0, "plunder": 0}
	repo.balance["envoys_price_permille"] = 0   # whatever its target yields, it asks the least
	repo.balance["envoys_price_min"] = PRICE
	s.metrics["treasury"] = 1000.0
	var at := Units.at_m(repo, s, own) if king else Units.at_m(repo, s, own) + Vector2i(200000, 0)
	s.king_state["x_m"] = at.x
	s.king_state["y_m"] = at.y
	return {"repo": repo, "state": s, "engine": TickEngine.new(repo), "own": own, "foe": foe, "host": host}


## Every threshold the enemy's answers turn on, moved so that he opens with `opening` and takes
## (`takes`) or refuses whatever the king offers.
func _mind(f: Dictionary, opening: String, takes: bool) -> void:
	var b: Dictionary = f.repo.balance
	b["envoys_open_truce"] = -9999 if opening == "truce" else 9999
	b["envoys_open_defiance"] = 9999 if opening == "defiance" else -9999
	b["envoys_open_leave"] = 9999 if opening == "leave" else -9999
	for key: String in ["envoys_take_truce", "envoys_take_leave", "envoys_take_gold"]:
		b[key] = -9999 if takes else 9999


## Plays on until a day stops on a parley's step; that reply, or the last one within 8 days.
func _to_parley(f: Dictionary) -> Dictionary:
	var engine: TickEngine = f.engine
	var out := {}
	for i: int in 8:
		out = engine.resolve_day(f.state)
		while out["status"] == "blocked" and out["decision"]["kind"] == "encounter":
			engine.resolve_decision(f.state, String(out["decision"]["token"]), "continue")
			out = engine.resolve_day(f.state)
		if out["status"] == "blocked":
			return out
	return out


## Plays to the envoys and gives them `choice`: {decision, reply}.
func _answer(f: Dictionary, choice: String) -> Dictionary:
	var out := _to_parley(f)
	assert_eq(out["status"], "blocked", "the day stops on the envoys")
	if out["status"] != "blocked":
		return {}
	var decision: Dictionary = out["decision"]
	assert_eq(decision["step"], "envoys", "the envoys come first")
	assert_has(decision["choices"], choice)
	return {"decision": decision, "reply": (f.engine as TickEngine).resolve_decision(f.state, String(decision["token"]), choice)}


func _seat(f: Dictionary, seat: String, boldness: int) -> Character:
	var c: Character = f.state.characters[String(f.state.council[seat])]
	c.attributes["boldness"] = boldness
	return c


func test_no_terms_bring_the_champions_the_same_day_across_a_save() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "pay", false)
	var out := _to_parley(f)
	assert_eq(String(out["decision"]["called"]), "pay:%d" % PRICE)
	f.state = Scenario.roundtrip(f.state)
	var day: int = f.state.absolute_day()
	var reply: Dictionary = (f.engine as TickEngine).resolve_decision(f.state, String(out["decision"]["token"]), "offer:truce")
	assert_eq(reply["status"], "accepted")
	assert_eq(reply["talk"]["agreed"], "", "he will not have it")
	assert_eq(float(f.state.metrics["treasury"]), 1000.0, "an offer refused costs nothing")
	f.state = Scenario.roundtrip(f.state)
	var next: Dictionary = (f.engine as TickEngine).resolve_day(f.state)
	assert_eq(next["status"], "blocked", "the day stops again")
	assert_eq(next["decision"]["step"], "duel", "on the champions")
	assert_eq(f.state.absolute_day(), day, "the same day")
	assert_eq(f.state.battles.size(), 1, "and the battle stands")


func test_the_riders_are_shown_to_the_crown_and_to_no_other_realm() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "pay", false)
	_to_parley(f)
	var shown := func(realm: String) -> int:
		return (BattlePresentation.map_snapshot(f.repo, f.state, f.repo.resolve_realm(realm))["envoy_shows"] as Array).size()
	assert_eq(shown.call("player_realm"), 1, "the king sees them ride out")
	assert_eq(shown.call("raider_realm"), 0, "and the snapshot of another realm has nothing of it")


func test_a_foray_paid_goes_home_loaded_and_the_court_remembers() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "pay", false)
	var bold := _seat(f, "marshal", 90)
	var mild := _seat(f, "chancellor", 50)
	var before := [bold.opinion, mild.opinion, float(f.state.metrics["legitimacy"])]
	var done := _answer(f, "accept")
	assert_eq(done["reply"]["talk"]["agreed"], "paid_home")
	assert_eq(float(f.state.metrics["treasury"]), 1000.0 - PRICE)
	assert_eq(int(f.state.ai_hosts[f.host]["plunder"]), PRICE, "the gold goes home with him")
	assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_WITHDRAW)
	assert_eq(f.state.battles, [], "there is no battle")
	assert_eq(bold.opinion, int(before[0]) - 2)
	assert_eq(mild.opinion, int(before[1]))
	assert_almost_eq(float(f.state.metrics["legitimacy"]), float(before[2]) - 2.0, 0.001)
	var end: Dictionary = (f.engine as TickEngine).resolve_day(f.state)
	assert_eq(end["status"], "complete", "the day goes on")
	var kinds: Array = (end["journal"]["battles"] as Array).map(func(e: Dictionary) -> String: return String(e["kind"]))
	assert_has(kinds, "envoys")
	assert_has(kinds, "end")
	assert_does_not_have(kinds, "round", "nobody fought")
	assert_false((f.state.ai_hosts[f.host] as Dictionary).has("field_lost_day"), "terms are no lost field")
	assert_eq(JSON.stringify(Scenario.roundtrip(f.state).battle_records), JSON.stringify(f.state.battle_records),
		"the record reads back from a save as it was written")


func test_a_truce_holds_its_days_across_a_save_then_the_host_marches_again() -> void:
	var f := _field(EnemyAi.ROLE_MAIN)
	_mind(f, "defiance", true)
	var done := _answer(f, "offer:truce")
	assert_eq(done["reply"]["talk"]["agreed"], "truce")
	assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_TRUCE)
	var camp := Units.at_m(f.repo, f.state, f.foe)
	var saved := false
	var last: int = f.state.absolute_day() + int(f.repo.bal("parley_truce_days"))
	var middle: int = last - int(f.repo.bal("parley_truce_days")) / 2
	assert_eq(Play.day(f.engine, f.state, true)["status"], "complete")
	while f.state.absolute_day() <= last:
		assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_TRUCE, "day %d" % f.state.absolute_day())
		assert_eq(f.state.battles, [], "the crown beside it meets nobody")
		assert_eq(Units.at_m(f.repo, f.state, f.foe), camp, "it stays where it camped")
		if f.state.absolute_day() == middle:
			f.state = Scenario.roundtrip(f.state)
			f.engine = TickEngine.new(f.repo)
			saved = true
		assert_eq(Play.day(f.engine, f.state, true)["status"], "complete")
	Play.day(f.engine, f.state, true)
	assert_ne(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_TRUCE, "and then it is over")
	assert_true(saved, "the reign was saved and loaded in the middle of the truce")
	for i: int in 5:
		if Units.at_m(f.repo, f.state, f.foe) != camp:
			break
		Play.day(f.engine, f.state, true)
	assert_ne(Units.at_m(f.repo, f.state, f.foe), camp, "the host has set out again")


func test_a_main_host_paid_keeps_a_truce_and_does_not_go_home() -> void:
	var f := _field(EnemyAi.ROLE_MAIN)
	_mind(f, "pay", false)
	var done := _answer(f, "accept")
	assert_eq(done["reply"]["talk"]["agreed"], "paid_truce")
	assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_TRUCE)
	assert_eq(int(f.state.ai_hosts[f.host]["plunder"]), PRICE)
	assert_does_not_have(done["decision"]["choices"], "offer:leave", "no king can bid it go home")


func test_a_foray_bidden_goes_home_with_nothing() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "truce", true)
	var done := _answer(f, "offer:leave")
	assert_eq(done["reply"]["talk"]["agreed"], "foe_leaves")
	assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_WITHDRAW)
	assert_eq(int(f.state.ai_hosts[f.host]["plunder"]), 0)
	assert_eq(float(f.state.metrics["treasury"]), 1000.0)


func test_the_crown_leaves_with_honour_whole_and_unpursued() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "leave", false)
	var bold := _seat(f, "marshal", 90)
	var cautious := _seat(f, "chancellor", 20)
	var before := [bold.opinion, cautious.opinion]
	var out := _to_parley(f)
	var unit: Dictionary = f.state.regiments[f.own]
	var kept := [unit["morale"], unit["supplies"]]
	(f.engine as TickEngine).resolve_decision(f.state, String(out["decision"]["token"]), "accept")
	assert_eq([unit["morale"], unit["supplies"]], kept, "with nothing lost")
	assert_eq(String(unit["order"]), ArmySystem.ORDER_MARCH, "they march off")
	assert_eq(bold.opinion, int(before[0]) - 5)
	assert_eq(cautious.opinion, int(before[1]) + 2)
	assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_ADVANCE, "the enemy goes on")
	assert_eq(Play.day(f.engine, f.state, true)["status"], "complete")
	assert_eq(f.state.battles, [], "and does not fall on them")


func test_a_poor_king_is_not_offered_what_he_cannot_pay() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "pay", true)
	f.state.metrics["treasury"] = PRICE / 2.0
	var out := _to_parley(f)
	assert_does_not_have(out["decision"]["choices"], "accept")
	assert_has(out["decision"]["choices"], "offer:pay:%d" % int(PRICE / 2.0), "the half he has, he may offer")


func test_an_absent_kings_commander_grants_nothing_and_the_letter_says_what_was_asked() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER, false)
	_mind(f, "pay", true)
	for i: int in 8:
		var out := Play.day(f.engine, f.state, true)
		assert_eq(out["status"], "complete")
		var told: Array = (out["journal"]["battles"] as Array).filter(func(e: Dictionary) -> bool: return e["kind"] == "envoys")
		if told.is_empty():
			continue
		assert_eq(float(f.state.metrics["treasury"]), 1000.0)
		assert_eq(String(f.state.ai_hosts[f.host]["mode"]), EnemyAi.MODE_ADVANCE)
		var letter := MissiveWriter.battle_report(f.repo, f.state, told)
		var said := Words.text(f.repo, f.state, letter["facts"][0]["text"])
		assert_string_contains(said, str(PRICE))
		assert_string_contains(said, "may grant no terms")
		return
	fail_test("no envoys within the days")


## The enemy's mind, on the shipped numbers: hunger and weakness make him ask, strength and
## boldness make him defiant.
func test_a_starving_weak_enemy_asks_a_truce_and_a_strong_bold_one_offers_nothing() -> void:
	var f := _field(EnemyAi.ROLE_MAIN)
	_to_parley(f)
	var battle: Dictionary = f.state.battles[0]
	var chief: Character = f.state.characters[BattleEnvoys.speaker(f.repo, f.state, battle, BattleParley.other_side(BattleParley.crown_side(f.state, battle)))]
	battle.erase("rites")
	var theirs: Dictionary = f.state.foes[f.foe]
	theirs["supplies"] = 0
	theirs["morale"] = 30
	chief.attributes["boldness"] = 20
	assert_eq(BattleEnvoys.opening(f.repo, f.state, battle), "truce")
	theirs["morale"] = 100
	f.state.regiments[f.own]["morale"] = 5
	theirs["supplies"] = ArmyStores.supply_use(f.repo, Units.row(f.repo, f.foe, f.state), f.state) * 30
	chief.attributes["boldness"] = 100
	chief.attributes["temper"] = 100
	assert_eq(BattleEnvoys.opening(f.repo, f.state, battle), "defiance")


## The letters about battles the king has had.
func _battle_letters(s: GameState) -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "battle")


## Finishes the day, every question answered as the crown's men on the spot would.
func _finish_day(f: Dictionary) -> void:
	var out := Play.day(f.engine, f.state, true)
	while out["status"] == "blocked" and out["decision"]["kind"] == "battle_event":
		var token := String(out["decision"]["token"])
		(f.engine as TickEngine).resolve_decision(f.state, token, BattleEvents.commander_choice(f.repo, f.state, f.state.battle_events[token]))
		out = Play.day(f.engine, f.state, true)
	assert_eq(out["status"], "complete", str(out.get("error", "")))


func test_a_talk_that_ends_in_no_terms_waits_for_the_battles_next_letter() -> void:
	var f := _field(EnemyAi.ROLE_MAIN)
	_mind(f, "truce", false)
	assert_false(_to_parley(f).is_empty())
	var had := _battle_letters(f.state).size()
	_answer(f, "refuse")
	_finish_day(f)
	assert_eq(_battle_letters(f.state).size(), had, "the parley window has told the king: no letter for it")
	var told := func(m: Dictionary) -> bool:
		return (m["facts"] as Array).any(func(fact: Dictionary) -> bool: return String(fact["label"].get("key", "")) == "letter.label.envoys")
	for i: int in 25:
		if _battle_letters(f.state).size() > had:
			break
		_finish_day(f)
	assert_eq(_battle_letters(f.state).filter(told).size(), 1, "the next letter tells the talk, once")


func test_an_agreement_writes_one_letter_that_opens_no_result() -> void:
	var f := _field(EnemyAi.ROLE_MAIN)
	_mind(f, "truce", true)
	assert_false(_to_parley(f).is_empty())
	var had := _battle_letters(f.state).size()
	_answer(f, "accept")
	_finish_day(f)
	var letters := _battle_letters(f.state)
	assert_eq(letters.size(), had + 1)
	assert_eq(letters.back()["details"]["outcome"]["why"], "truce", "ShellReports knows by the code that nobody fought")


## A truce ends the battle before anyone has chosen a tactic; when they meet again after it, that is a
## new battle and the king chooses anew.
func test_a_truce_leaves_no_tactic_and_the_next_battle_asks_again() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	var met := [Units.at_m(f.repo, f.state, f.own), Units.at_m(f.repo, f.state, f.foe)]
	_mind(f, "truce", true)
	var done := _answer(f, "accept")
	assert_eq(done["reply"]["talk"]["agreed"], "truce")
	var first := int(done["decision"]["battle_id"])
	var record: Dictionary = f.state.battle_records[str(first)]
	assert_false((record["participants"] as Array).any(func(unit: Dictionary) -> bool: return unit.has("tactic")), "nobody chose one")
	var engine: TickEngine = f.engine
	var until := int(Units.record(f.state, f.foe)["let_go_until"])
	while f.state.absolute_day() <= until:
		assert_ne(String(engine.resolve_day(f.state)["status"]), "blocked", "no question while the truce runs")
	Play.place(f.repo, f.state, f.own, met[0], ArmySystem.ORDER_STANDBY)
	Play.place(f.repo, f.state, f.foe, met[1], ArmySystem.ORDER_STANDBY)
	Units.record(f.state, f.foe)["battle_plan"] = "attack"
	var asked := _through_the_parley(f)
	assert_eq(asked.get("kind", ""), "tactics")
	assert_ne(int(asked.get("battle_id", first)), first, "another battle")


func test_with_no_terms_the_tactics_follow_the_champions_the_same_day() -> void:
	var f := _field(EnemyAi.ROLE_RAIDER)
	_mind(f, "pay", false)
	_answer(f, "refuse")
	var day: int = f.state.absolute_day()
	assert_eq(_through_the_parley(f).get("kind", ""), "tactics")
	assert_eq(f.state.absolute_day(), day)


## Plays on, sending no champion and granting no terms, until the day stops on another question.
func _through_the_parley(f: Dictionary) -> Dictionary:
	var out := _to_parley(f)
	while out["status"] == "blocked" and out["decision"]["kind"] == "parley":
		var choices: Array = out["decision"]["choices"]
		(f.engine as TickEngine).resolve_decision(f.state, String(out["decision"]["token"]), String(choices[-1]))
		out = _to_parley(f)
	return out.get("decision", {})
