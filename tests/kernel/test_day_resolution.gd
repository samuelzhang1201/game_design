extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var repo: DataRepository

func before_each() -> void:
	repo = SuiteData.open_country(SuiteData.repo()) # Cursor/decision fixtures require legal open formation ground.

func _resolve(engine: TickEngine, state: GameState) -> Dictionary:
	return engine.call("resolve_day", state)

func _ready_engine(engine: TickEngine) -> bool:
	assert_true(engine.has_method("resolve_day"), "day resolution must expose blocked/complete")
	return engine.has_method("resolve_day")

func test_encounter_blocks_before_any_round_and_retries_do_nothing() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	if not _ready_engine(engine):
		return
	var out := _resolve(engine, s)
	assert_eq(out["status"], "blocked")
	assert_eq(s.day, 10)
	assert_eq(s.battles.size(), 1)
	assert_eq(int(s.battles[0]["rounds"]), 0)
	for e: Regiment in s.foes.values():
		assert_eq(int(e.dead), 0)
	var held := SaveLoad.state_hash(s)
	_resolve(engine, s)
	_resolve(engine, s)
	assert_eq(SaveLoad.state_hash(s), held, "retry must not repeat march, food, scouts or RNG")

func test_acknowledge_resumes_same_day_once() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	if not _ready_engine(engine):
		return
	var blocked := _resolve(engine, s)
	var token := String(blocked["decision"]["token"])
	var invalid: Dictionary = engine.call("resolve_decision", s, token, "bad")
	assert_eq(invalid["status"], "invalid")
	assert_eq(_resolve(engine, s)["status"], "blocked")
	var accepted: Dictionary = engine.call("resolve_decision", s, token, "continue")
	assert_eq(accepted["status"], "accepted")
	var duplicate: Dictionary = engine.call("resolve_decision", s, token, "continue")
	assert_eq(duplicate["status"], "duplicate")
	var out := _resolve(engine, s)
	assert_eq(out["status"], "complete")
	assert_eq(s.day, 11)
	assert_eq(int(s.battles[0]["rounds"]), 1)
	assert_eq(out["journal"]["battles"].filter(func(e: Dictionary) -> bool: return e["kind"] == "start").size(), 1)
	assert_eq(s.get("day_resolution"), {})

func test_blocked_roundtrip_preserves_journal_and_rng() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	if not _ready_engine(engine):
		return
	var blocked := _resolve(engine, s)
	var loaded := Scenario.roundtrip(s)
	var resumed := TickEngine.new(repo)
	assert_eq(_resolve(resumed, loaded)["decision"], blocked["decision"])
	var token := String(blocked["decision"]["token"])
	engine.call("resolve_decision", s, token, "continue")
	resumed.call("resolve_decision", loaded, token, "continue")
	var uninterrupted := _resolve(engine, s)
	var restored := _resolve(resumed, loaded)
	assert_eq(restored["journal"], uninterrupted["journal"])
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))

func test_month_end_blocks_before_settlement() -> void:
	var s := Scenario.contact(repo, 30)
	var engine := TickEngine.new(repo)
	if not _ready_engine(engine):
		return
	var treasury: float = s.metrics["treasury"]
	var blocked := _resolve(engine, s)
	assert_eq(blocked["status"], "blocked")
	assert_eq(s.tick, 1)
	assert_eq(s.day, 30)
	assert_eq(s.metrics["treasury"], treasury)
	engine.call("resolve_decision", s, String(blocked["decision"]["token"]), "continue")
	var out := _resolve(engine, s)
	assert_eq(out["status"], "complete")
	assert_eq(s.tick, 2)
	assert_eq(s.day, 1)
	var report: TickReport = out["report"]
	assert_eq(report.metric_deltas.filter(func(d: Change.OfMetric) -> bool: return Words.text(repo, null, d.reason) == "ministers' salaries").size(), 1)

func test_completed_work_is_never_replayed_across_encounter_save() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	repo.balance["artisan_speed_cap_permille"] = 0
	var cells := MapManors.manors_of_house(repo, s, MapManors.crown(s), repo.resolve_realm("player_realm"))
	var cell := int(cells[0])
	assert_true(ManorBuildings.start_work(repo, s, cell, "palisade", "test construction"))
	var blocked := _resolve(engine, s)
	assert_eq(int(s.manor_works[str(cell)][0]["done"]), 1000)
	s = Scenario.roundtrip(s)
	engine = TickEngine.new(repo)
	engine.advance_day(s)
	assert_null(engine.advance(s), "a different adapter cannot bypass the same decision")
	assert_eq(int(s.manor_works[str(cell)][0]["done"]), 1000)
	engine.resolve_decision(s, String(blocked["decision"]["token"]), "continue")
	_resolve(engine, s)
	assert_eq(int(s.manor_works[str(cell)][0]["done"]), 1000)
	assert_eq(s.day, 11)
	assert_eq(s.tick, 1, "the blocked ordinary day cannot be upgraded to a month settlement")

func test_acknowledged_save_does_not_ask_again() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	var blocked := _resolve(engine, s)
	engine.resolve_decision(s, String(blocked["decision"]["token"]), "continue")
	var loaded := Scenario.roundtrip(s)
	assert_eq(_resolve(TickEngine.new(repo), loaded)["status"], "complete")
	assert_eq(loaded.day, 11)
	assert_eq(int(loaded.battles[0]["rounds"]), 1)

func test_each_first_contact_is_acknowledged_before_its_losses() -> void:
	var s := Scenario.two_battles(repo, 10)
	# The cursor needs two active rounds, independent of close-contact archer self-defence.
	for code: String in s.foes:
		var fit := ArmySystem.fit_count(repo, s, code)
		for arm: String in repo.world_table("military", "unit_types"):
			s.army_roster[code][arm] = "0"
		s.army_roster[code]["infantry"] = str(fit)
	var engine := TickEngine.new(repo)
	var first := engine.resolve_day(s)
	assert_eq(first["status"], "blocked")
	assert_eq(s.battles.size(), 2)
	engine.resolve_decision(s, String(first["decision"]["token"]), "continue")
	var second := engine.resolve_day(s)
	assert_eq(second["status"], "blocked")
	assert_ne(second["decision"]["token"], first["decision"]["token"])
	assert_eq(int(BattleSystem.battle_by_id(s, int(first["decision"]["battle_id"]))["rounds"]), 1)
	assert_eq(int(BattleSystem.battle_by_id(s, int(second["decision"]["battle_id"]))["rounds"]), 0)
	var loaded := Scenario.roundtrip(s)
	var resumed := TickEngine.new(repo)
	assert_eq(resumed.resolve_day(loaded)["decision"], second["decision"])
	engine.resolve_decision(s, String(second["decision"]["token"]), "continue")
	resumed.resolve_decision(loaded, String(second["decision"]["token"]), "continue")
	var out := engine.resolve_day(s)
	resumed.resolve_day(loaded)
	assert_eq(out["status"], "complete")
	assert_eq(out["journal"]["battles"].filter(func(e: Dictionary) -> bool: return e["kind"] == "round").size(), 2)
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))
	assert_eq(engine.resolve_decision(s, String(first["decision"]["token"]), "continue")["status"], "stale")

func test_month_end_roundtrip_settles_once_with_same_report() -> void:
	var s := Scenario.contact(repo, 30)
	var engine := TickEngine.new(repo)
	var blocked := engine.resolve_day(s)
	var loaded := Scenario.roundtrip(s)
	var resumed := TickEngine.new(repo)
	var token := String(blocked["decision"]["token"])
	engine.resolve_decision(s, token, "continue")
	resumed.resolve_decision(loaded, token, "continue")
	var original := engine.resolve_day(s)
	var restored := resumed.resolve_day(loaded)
	assert_eq(restored["journal"], original["journal"])
	assert_eq(StateRecord.save_list(restored["report"].metric_deltas), StateRecord.save_list(original["report"].metric_deltas))
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))
	assert_eq(loaded.tick, 2)
	assert_eq(loaded.day, 1)

func test_camp_pack_deadline_survives_blocked_json_resume() -> void:
	var repo := SuiteData.flat_ground(SuiteData.repo())
	var state: GameState = Scenario.contact(repo, 10)
	var code := ""
	for candidate: String in state.regiments:
		if BattleSystem.battle_of(state, candidate).is_empty():
			code = candidate
			break
	assert_ne(code, "", "fixture leaves a regiment outside the encounter")
	var entry := Regiment.edit_of(state, code)
	var origin := Vector2i(int(entry.x_m), int(entry.y_m))
	entry.camp_state = _camp({"phase": CampSystem.CAMPED, "idle_days": 2,
		"build_progress": 1000, "pack_start_day": -1, "move_not_before_day": -1,
		"last_updated_day": -1, "site": {"x_m": origin.x, "y_m": origin.y}})
	ArmyRoute.set_march_m(repo, state, code, origin + Vector2i(3000, 0), [], true)
	entry = state.regiments[code]
	var start_day := int(entry.camp_state.pack_start_day)
	var move_day := int(entry.camp_state.move_not_before_day)
	var engine := TickEngine.new(repo)
	assert_eq(engine.resolve_day(state)["status"], "blocked")
	var before_retry := SaveLoad.state_hash(state)
	assert_eq(engine.resolve_day(state)["status"], "blocked")
	assert_eq(SaveLoad.state_hash(state), before_retry, "blocked retry is idempotent")
	var restored: GameState = Scenario.roundtrip(state)
	var tx: Dictionary = restored.day_resolution
	DayResolution.acknowledge(restored.day_resolution,
		String(tx["pending_decision"]["token"]), "continue")
	assert_eq(TickEngine.new(repo).resolve_day(restored)["status"], "complete")
	assert_eq(int(restored.regiments[code].camp_state.pack_start_day), start_day)
	assert_eq(int(restored.regiments[code].camp_state.move_not_before_day), move_day)


## The day's journal keeps where the day began (not a UI note in the
## save): taken once, before anything moves, and kept through a
## pause and a save until the day completes.
func test_the_journal_keeps_where_the_day_began_across_a_pause() -> void:
	var s := Scenario.contact(repo, 10)
	var engine := TickEngine.new(repo)
	var missive := s.next_missive_id
	var out := _resolve(engine, s)
	assert_eq(out["status"], "blocked")
	var start: Dictionary = out["journal"]["start"]
	assert_eq(int(start["day"]), 10)
	assert_eq(int(start["tick"]), s.tick)
	assert_eq(int(start["missive_id"]), missive)
	var reloaded := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(int(reloaded.day_resolution["journal"]["start"]["day"]), 10, "the start rides the save with the day")
	var again := _resolve(engine, s)
	assert_eq(again["journal"]["start"], start, "a resumed day keeps its first start")


## A camp as a save holds it.
func _camp(row: Dictionary) -> Regiment.Camp:
	var camp := Regiment.Camp.new()
	camp.read(row)
	return camp
