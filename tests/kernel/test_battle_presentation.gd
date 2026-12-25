extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
var repo: DataRepository
var state: GameState
var presentation: GDScript

func before_each() -> void:
	repo = SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo()))
	state = SuiteData.summoned(repo, Scenario.contact(repo, 10))
	BattleContacts.detect_contacts(repo, state)
	presentation = load("res://scripts/kernel/battle_presentation.gd") if ResourceLoader.exists("res://scripts/kernel/battle_presentation.gd") else null

func _view() -> Dictionary:
	assert_not_null(presentation, "The informed projection must exist")
	return {} if presentation == null else presentation.snapshot(repo, state, repo.resolve_realm("player_realm"))

func test_hidden_enemy_changes_leave_projection_identical() -> void:
	var code := String(state.battles[0].att.units[0])
	state.sightings[code] = Sighting.from_dict({"kind": "unit", "code": code, "x_m": 100, "y_m": 200, "day": 8, "source": "spy", "men": 500})
	var before := _view()
	Regiment.edit_of(state, code).x_m = 900000
	Regiment.edit_of(state, code).morale = 1
	Regiment.edit_of(state, code).dead = 999999
	Regiment.edit_of(state, code).order = "secret"
	state.battles[0].pending_round = PendingRound.from_dict({"roll": 53, "secret": "hidden"})
	assert_eq(_view(), before)
	state.foes.erase(code)
	assert_eq(_view(), before, "A hidden disappearance must not erase received knowledge")

func test_projection_has_estimates_and_no_engine_dictionaries() -> void:
	state.sightings["enemy"] = Sighting.from_dict({"kind": "unit", "code": "enemy", "x_m": 100, "y_m": 200, "day": 8, "source": "spy", "men": 500, "secret": 123})
	var view := _view()
	if view.is_empty(): return
	assert_eq(view["enemies"][0]["estimate"], 500)
	assert_eq(view["enemies"][0]["observed_day"], 8)
	assert_false(view["enemies"][0].has("secret"))
	for row: Dictionary in view["battles"]:
		for key: String in ["att", "def", "pending_round", "received_laws", "rng", "evidence"]:
			assert_false(row.has(key))

func test_projection_is_detached_and_does_not_mutate_state_or_rng() -> void:
	var hash := SaveLoad.state_hash(state)
	var view := _view()
	if view.is_empty(): return
	view["battles"].clear()
	assert_eq(SaveLoad.state_hash(state), hash)
	assert_eq(_view()["battles"].size(), 1)

func test_other_realm_receives_no_crown_commands() -> void:
	if _view().is_empty(): return
	assert_eq(presentation.snapshot(repo, state, repo.resolve_realm("raider_realm")), {"battles": [], "decision": {}, "enemies": [], "reports": [], "detailed_reports": [], "prisoners": {}})

func test_orders_explain_reservation_cooldown_and_law() -> void:
	var battle: Battle = state.battles[0]
	battle.def.inspire_cooldown = state.absolute_day() + 3
	var view := _view()
	if view.is_empty(): return
	var orders: Array = view["battles"][0]["orders"]
	assert_eq(orders.size(), 5)
	var inspire: Dictionary = orders.filter(func(o: Dictionary) -> bool: return o["id"] == "inspire")[0]
	assert_eq(inspire["reason"], Msg.make("order.refused.warrant_inspire_cooldown"))
	assert_eq(inspire["cooldown_days"], 3)
	assert_true(inspire.has("courier_gold"))
	assert_true(inspire.has("effects_text"))

func test_reports_only_become_visible_on_receipt_and_never_expose_payload_state() -> void:
	state.battle_events["private"] = BattleEvent.from_dict({"token":"private", "event_id":"ev_31", "battle_id":1, "day":8, "selected":"rally", "received_day":-1, "authority":"commander", "secret":999, "receipt":{"reason":"The line rallied."}})
	var view := _view()
	if view.is_empty(): return
	assert_eq(view["reports"], [])
	state.king_state.battle_reports = [KingReport.from_dict({"battle_id":1,"day":8,"received_day":10,"title":"A report", "secret":55,
		"facts":[Missive.Said.new("round", "Result", "Our line held.").to_dict()]})]
	view = _view()
	assert_eq(view["reports"].size(), 1)
	assert_string_contains("\n".join(Words.each(repo, state, view["reports"][0]["lines"])), "Our line held")
	assert_false(view["reports"][0].has("secret"))

func test_map_projection_obeys_our_delivered_law_and_omits_hidden_armies() -> void:
	if _view().is_empty(): return
	var battle: Battle = state.battles[0]
	var code := String(battle.def.units[0])
	var enemy := String(battle.att.units[0])
	var map_view: Dictionary = presentation.map_snapshot(repo, state, repo.resolve_realm("player_realm"))
	assert_true(map_view["map_units"].has(code))
	assert_false(map_view["map_units"].has(enemy))
	assert_eq(map_view["battle_signals"].filter(func(s: Dictionary) -> bool: return s["kind"] == "refusal"), [])
	battle.talk.parley["agreed"].erase("surrender")
	LawSystem.impose(repo, state, "quarter", "refuse")
	map_view = presentation.map_snapshot(repo, state, repo.resolve_realm("player_realm"))
	assert_eq(map_view["battle_signals"].filter(func(s: Dictionary) -> bool: return s["kind"] == "refusal").size(), 1)
	var before := map_view.duplicate(true)
	Regiment.edit_of(state, enemy).order = "secret"
	Regiment.edit_of(state, enemy).morale = 1
	assert_eq(presentation.map_snapshot(repo, state, repo.resolve_realm("player_realm")), before)

## One row a battle of the crown's: where it is, and the units in it the crown sees.
func test_the_map_is_told_each_battle_of_the_crowns_once() -> void:
	var battle: Battle = state.battles[0]
	var realm := repo.resolve_realm("player_realm")
	var fields: Array = presentation.map_snapshot(repo, state, realm)["fields"]
	assert_eq(fields.size(), 1)
	assert_eq(int(fields[0]["id"]), battle.id)
	assert_true(String(battle.def.units[0]) in fields[0]["units"])
	var seen: Array = Sighting.seen_foes(repo, state)
	for code: String in fields[0]["units"]:
		assert_true(not ArmySystem.is_foe(state, code) or code in seen, "a foe out of sight is not told")
	battle.def.units.assign([])
	assert_eq(presentation.map_snapshot(repo, state, realm)["fields"], [], "a battle with no unit of the crown's is not its battle")

func test_a_seen_foe_in_a_fought_battle_fights_without_telling_its_order() -> void:
	var battle: Battle = state.battles[0]
	var enemy := String(battle.att.units[0])
	battle.rounds = 1
	var realm := repo.resolve_realm("player_realm")
	assert_true(enemy in Sighting.seen_foes(repo, state), "the fixture's foe stands in sight")
	var map_view: Dictionary = presentation.map_snapshot(repo, state, realm)
	assert_eq(map_view["map_units"].get(enemy, {}), {"action": "ATTACK"})
	var before := map_view.duplicate(true)
	Regiment.edit_of(state, enemy).order = "secret"
	battle.att.order = Battle.Order.new("attack")
	assert_eq(presentation.map_snapshot(repo, state, realm), before, "its clip never tells its order")
	Regiment.edit_of(state, enemy).x_m = 90000000
	assert_false(presentation.map_snapshot(repo, state, realm)["map_units"].has(enemy), "an unseen foe gets nothing")

func test_remote_missing_reading_is_unknown_and_received_reading_is_frozen() -> void:
	state.king_state = King.from_dict({"x_m": 10000000, "y_m": 10000000})
	var code := String(state.battles[0].def.units[0])
	var unit: Dictionary = _view().battles[0].units[0]
	assert_false(unit.get("known", true))
	assert_false(unit.has("fit"), "Unknown is not a fabricated zero")
	state.king_state.battle_reports = [KingReport.from_dict({"unit_readings": {code: {"fit": 321, "wounded": 12, "morale": 70, "supplies": 89, "day": 8}}})]
	unit = _view().battles[0].units[0]
	assert_true(unit.get("known", false))
	assert_eq(unit.fit, 321)
	assert_eq(unit.observed_day, 8)

func test_later_received_settlements_and_fulfilled_receipts_join_by_battle_without_rewriting_details() -> void:
	var realm := repo.resolve_realm("player_realm")
	var frozen := {"battle_id": 7, "personnel": {"own": {"captured": 60, "released": 0}}, "prisoners": [{"id": "batch"}]}
	var spoils := {"battle_id": 7, "kind": "spoils", "strategic": 20, "reason": "Stores arrived"}
	for row: Dictionary in [{"battle_id": 7, "details": frozen, "received_day": 8},
			{"battle_id": 7, "settlements": [spoils], "received_day": 9},
			{"battle_id": 7, "settlements": [spoils], "received_day": 9}]:
		state.king_state.battle_reports.append(KingReport.from_dict(row))
	StateRecord.load_table({
		"paid": {"status": "fulfilled", "request": {"id": "paid", "kind": "ransom", "reason": "Agreed ransom"}, "frozen": {"required_parties": [realm]},
			"result": {"id": "paid", "released": 10, "reason": "Ransom paid", "civilians": [{"batch_id": "batch", "count": 10}]}},
		"waiting": {"status": "accepted", "request": {"id": "waiting", "kind": "ransom", "reason": "Pending ransom"}, "frozen": {"required_parties": [realm]}}},
		state.prisoner_proposals)
	var before := SaveLoad.state_hash(state)
	var reports: Array[BattlePresentation.Result] = _view().detailed_reports
	assert_eq(reports.size(), 1)
	assert_eq(reports[0].settlements.size(), 2)
	assert_eq([reports[0].told.personnel.own.captured, reports[0].told.personnel.own.released], [60, 0])
	assert_eq(reports[0].settlements[0].to_dict(), spoils)
	assert_eq(reports[0].settlements[1].released, 10)
	reports[0].settlements[0].strategic = 0
	assert_eq(SaveLoad.state_hash(state), before)


## A formed contact battle with named commanders and the king on the field, for the parley's views.
func _parley_battle() -> Battle:
	repo = SuiteData.with_standoff(SuiteData.loaded())
	state = Scenario.contact(repo, 10)
	BattleContacts.detect_contacts(repo, state)
	var b: Battle = state.battles[0]
	var formed := {}
	for side: String in ["att", "def"]:
		for code: String in b.side(side).units:
			formed[code] = state.absolute_day()
	b.ground.formed_day = formed
	var at := Units.at_m(repo, state, String(b.def.units[0]))
	state.king_state.x_m = at.x
	state.king_state.y_m = at.y
	return b


func test_parley_decision_view_names_men_odds_and_worst() -> void:
	var b := _parley_battle()
	var pending: Dictionary = BattleParley.offer(repo, state, b.id).decision
	var view := BattlePresentation.decision(repo, state, pending)
	assert_eq(view.kind, "parley")
	assert_eq(view.step, "duel")
	assert_eq(view.enemy, {}, "no call: no enemy man")
	assert_eq(view.place_pack, ArmyRoute.metres_to_pack(repo, Vector2i(int(b.spot.place_x_m), int(b.spot.place_y_m))))
	var man: Dictionary = view.options[0].man
	var id := String(pending.choices[0]).trim_prefix("champion:")
	assert_eq(man.id, id)
	assert_eq(man.name, Msg.person(id))
	assert_eq(man.house, state.characters[id].family_name)
	assert_true(man.has("portrait_id") and man.has("martial") and man.has("boldness"))
	assert_true(Msg.key_of(view.options[0].odds_word) in ["battle.duel.odds.better", "battle.duel.odds.even", "battle.duel.odds.worse"])
	assert_true(Msg.is_message(view.options[0].worst))
	assert_eq(view.options.back().choice, "pass")
	assert_eq(view.options.back().price, [])
	# a called offer names the enemy and prices the refusal
	var called := BattleParley.champions(repo, state, b, "att")[0]
	pending["called"] = called
	pending["choices"] = ["champion:" + id, "refuse"]
	view = BattlePresentation.decision(repo, state, pending)
	assert_eq(view.enemy.id, called)
	assert_eq(view.options.back().choice, "refuse")
	assert_eq(view.options.back().price, BattleParley.refusal_price(repo, state, b, called))
	assert_eq(view.options.back().price.size(), 3)
	assert_eq(view.options[0].price, BattleParley.champion_price(repo, state, b, called, id), "each man carries his price")


func test_story_cast_worst_is_wounded() -> void:
	var b := _parley_battle()
	var pending: Dictionary = BattleParley.offer(repo, state, b.id).decision
	var id := String(pending.choices[0]).trim_prefix("champion:")
	repo.commanders[id]["story_cast"] = "1"
	assert_eq(Msg.key_of(BattlePresentation.decision(repo, state, pending).options[0].worst), "battle.duel.worst.wounded")
	repo.commanders[id]["story_cast"] = "0"
	assert_eq(Msg.key_of(BattlePresentation.decision(repo, state, pending).options[0].worst), "battle.duel.worst.killed")


func test_map_snapshot_carries_the_duel_only_on_its_day() -> void:
	var b := _parley_battle()
	var realm := repo.resolve_realm("player_realm")
	assert_eq(BattlePresentation.map_snapshot(repo, state, realm).duel_shows, [])
	b.talk.rites = {"day": state.absolute_day(), "token": "t", "duel": {"called_by": "def", "crown": "a", "enemy": "b",
		"crown_code": String(b.def.units[0]), "enemy_code": String(b.att.units[0]), "refused_by": "", "winner": "def", "fate": "wounded",
		"passes": 2, "lapsed": false, "effects": []}}
	var shows: Array = BattlePresentation.map_snapshot(repo, state, realm).duel_shows
	assert_eq(shows.size(), 1)
	assert_eq(shows[0], {"key": "duel:%d" % b.id, "crown_code": String(b.def.units[0]), "enemy_code": String(b.att.units[0]),
		"crown_side": "def", "winner": "def", "fate": "wounded", "passes": 2})
	b.talk.rites["day"] = state.absolute_day() - 1
	assert_eq(BattlePresentation.map_snapshot(repo, state, realm).duel_shows, [])
	b.talk.rites["day"] = state.absolute_day()
	b["rounds"] = 1
	assert_eq(BattlePresentation.map_snapshot(repo, state, realm).duel_shows, [])


func test_snapshot_battle_carries_the_duel_with_names() -> void:
	var b := _parley_battle()
	assert_eq(BattlePresentation.snapshot(repo, state, repo.resolve_realm("player_realm")).battles[0].duel, {})
	var mine := String(BattleParley.champions(repo, state, b, "def")[0])
	var theirs := String(BattleParley.champions(repo, state, b, "att")[0])
	b.talk.rites = {"day": state.absolute_day(), "token": "t", "duel": {"called_by": "def", "crown": mine, "enemy": theirs,
		"crown_code": "", "enemy_code": "", "refused_by": "", "winner": "def", "fate": "wounded", "passes": 1, "lapsed": false, "effects": []}}
	var duel: Dictionary = BattlePresentation.snapshot(repo, state, repo.resolve_realm("player_realm")).battles[0].duel
	assert_eq(duel.crown.name, Msg.person(mine))
	assert_eq(duel.enemy.name, Msg.person(theirs))
	assert_eq(duel.winner, "def")
	assert_eq(duel.fate, "wounded")


func test_a_duel_reaches_the_kings_report() -> void:
	var b := _parley_battle()
	var mine := String(BattleParley.champions(repo, state, b, "def")[0])
	var theirs := String(BattleParley.champions(repo, state, b, "att")[0])
	var line := {"kind": "duel", "battle_id": b.id, "called_by": "def", "crown": mine, "enemy": theirs, "crown_side": "def",
		"crown_code": String(b.def.units[0]), "enemy_code": String(b.att.units[0]), "refused_by": "", "winner": "def", "fate": "killed",
		"passes": 1, "lapsed": false, "effects": []}
	var keys: Array = []
	for fact in MissiveWriter.king_report_payload(repo, state, [line]).facts:
		keys.append(Msg.key_of(fact.told()))
	assert_has(keys, "letter.battle.duel_fought")
	var missive := ""
	for fact in MissiveWriter.king_report_payload(repo, state, [line]).facts:
		missive += Words.text(repo, state, fact.told())
	assert_string_contains(missive, "slain", "the missive has no ledger beside it, so it states the fate")
	line["refused_by"] = "def"
	keys.clear()
	for fact in MissiveWriter.king_report_payload(repo, state, [line]).facts:
		keys.append(Msg.key_of(fact.told()))
	assert_has(keys, "letter.battle.duel_refused_crown")
	var words := Words.text(repo, state, Msg.make("battle.reason.duel_fate", {"character": mine, "fate": "killed"}))
	assert_string_contains(words, "slain")
	assert_string_contains(words, state.characters[mine].display_name)


func test_the_odds_word_follows_the_odds_against_the_enemys_best_fighter() -> void:
	var b := _parley_battle()
	var pending: Dictionary = BattleParley.offer(repo, state, b.id).decision
	var id := String(pending.choices[0]).trim_prefix("champion:")
	var foe := BattleParley.best_fighter(state, BattleParley.champions(repo, state, b, "att"))
	var me: Character = state.characters[id]
	var them: Character = state.characters[foe]
	for c: Character in [me, them]:
		c.attributes["boldness"] = 50
		c.attributes["health"] = 50
	them.skills["sk_martial"] = 40
	me.skills["sk_martial"] = 80
	assert_eq(Msg.key_of(BattlePresentation.decision(repo, state, pending).options[0].odds_word), "battle.duel.odds.better")
	me.skills["sk_martial"] = 10
	them.skills["sk_martial"] = 70
	assert_eq(Msg.key_of(BattlePresentation.decision(repo, state, pending).options[0].odds_word), "battle.duel.odds.worse")
	me.skills["sk_martial"] = 40
	them.skills["sk_martial"] = 40
	assert_eq(Msg.key_of(BattlePresentation.decision(repo, state, pending).options[0].odds_word), "battle.duel.odds.even")
