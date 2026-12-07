extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var _old_data: DataRepository
var _old_maker: Callable

func before_each() -> void:
	_old_data = Game.data
	_old_maker = Game.campaign_maker

func after_each() -> void:
	Game.campaign_maker = _old_maker
	Game.run(&"restart")
	Game.use_data(_old_data)

func test_rejected_campaign_preserves_the_existing_reign() -> void:
	Game.run(&"restart")
	Game.use_data(SuiteData.repo())
	Game.run(&"adopt_state", [SuiteData.campaign(Game.data, 42)])
	var previous: GameState = Game.state
	Game.campaign_maker = CampaignFactory.new_campaign
	Game.data.balance["army_living_cap_men"] = 0
	ArmySplit.forget()
	assert_eq(Game.run(&"start_campaign", [44]), Kernel.Result.CAMPAIGN_INVALID)
	assert_same(Game.state, previous, "an invalid army configuration must not replace the current campaign")
	assert_false(Game.last_error_detail.is_empty(), "player can see why creation failed")

func test_loading_legacy_siege_checks_actual_deployment_without_replaying_day() -> void:
	Game.run(&"restart")
	Game.use_data(SuiteData.repo())
	var state := SuiteData.campaign(Game.data, 42)
	var host := Play.host(Game.data, "main")
	var town := TownStores.depot(Game.data, state)
	var at := Play.town_m(Game.data, town)
	var units := EnemyAi.live_regiments(Game.data, state, host)
	for i: int in units.size():
		Play.place(Game.data, state, units[i], at + Vector2i(100000 + i * 5000, 0), ArmySystem.ORDER_STANDBY)
	var mind: Dictionary = state.ai_hosts[host]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	mind["siege_progress"] = 250
	mind["siege_days"] = 4
	mind["assault"] = 1
	mind.erase("deployment")
	state.day_resolution = DayResolution.begin(state.day, false)
	state.day_resolution.erase("protocol_version")
	state.day_resolution.erase("substep_protocol_version")
	state.day_resolution["phase"] = "battles"
	state.day_resolution["journal"]["battles"] = [{"kind": "round", "battle_id": 99}]
	var journal := state.day_resolution.duplicate(true)
	var before_foes := state.foes.duplicate(true)
	var path := "user://battle_deployment_load_test.json"
	assert_true(SaveLoad.save_game(state, path))
	var loaded: Kernel.Result = Game.run(&"load_campaign", [path])
	assert_eq(loaded, Kernel.Result.OK, Game.last_error_detail)
	if loaded != Kernel.Result.OK:
		return
	assert_eq(Game.state.ai_hosts[host]["mode"], "DEPLOYING")
	assert_eq(int(SiegeSystem.record_of(Game.state, host).get("progress", 0)), 250)
	assert_eq(int(SiegeSystem.record_of(Game.state, host).get("days", 0)), 4)
	assert_eq(int(SiegeSystem.record_of(Game.state, host).get("assault", 0)), 0)
	assert_eq(int(SiegeSystem.record_of(Game.state, host).get("assault_due", 0)), 1)
	assert_eq(Game.state.foes, before_foes, "loading does not move or feed columns")
	assert_eq(Game.state.day_resolution, journal, "completed daily work is not replayed")
	assert_eq(Game.state.day, state.day)
	assert_true(Game.run(&"save_campaign", [path, Game.clock.resume_speed]))
	var normalized := SaveLoad.state_hash(Game.state)
	assert_eq(Game.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_eq(SaveLoad.state_hash(Game.state), normalized, "migration applies once")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_unknown_day_protocol_refuses_before_ui_journal_write() -> void:
	Game.run(&"restart")
	Game.use_data(SuiteData.repo())
	Game.run(&"adopt_state", [SuiteData.campaign(Game.data, 42)])
	Game.run(&"adopt_state", [Game.state])
	Game.fixture(func(s: GameState) -> void: s.day_resolution = DayResolution.begin(Game.state.day, false))
	Game.fixture(func(s: GameState) -> void: s.day_resolution["protocol_version"] = 999)
	Game.clock.set_speed(4)
	var before := SaveLoad.state_hash(Game.state)
	var result: Dictionary = Game.run(&"advance_day")
	assert_eq(result.get("status", ""), "error")
	assert_eq(Game.clock.speed, 0)
	assert_eq(SaveLoad.state_hash(Game.state), before, "the UI cannot annotate an unsupported transaction")

func test_failed_personnel_round_pauses_clock_and_preserves_transaction() -> void:
	Game.run(&"restart")
	Game.use_data(SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo())))
	# One front piece per side, admitted before the frozen personnel-write retry.
	Game.data.balance["battle_group_size"] = 10000
	for row: Dictionary in Game.data.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	Game.run(&"adopt_state", [Scenario.contact(Game.data, 10)])
	Game.run(&"adopt_state", [Game.state])
	Game.data.battle_events.clear()
	var player := String(preload("res://tests/invasion_play.gd").land_regiments(Game.data, 400)[0])
	var at := Units.at_m(Game.data, Game.state, player)
	Game.fixture(func(st: GameState) -> void:
		for code: String in st.foes:
			preload("res://tests/invasion_play.gd").place(Game.data, st, code, at + Vector2i(140, 0), ArmySystem.ORDER_STANDBY))
	Game.fixture(func(st: GameState) -> void: BattleSystem.detect_contacts(Game.data, st))
	Game.fixture(func(st: GameState) -> void:
		st.battles[0]["actions"] = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
		for entry: Dictionary in st.regiments.values() + st.foes.values():
			entry["morale"] = 80
			entry["supplies"] = 10000)
	var battle: Dictionary = Game.state.battles[0]
	var defender := String(battle["def"][0])
	var cohort := String(Game.state.military_rosters[defender]["cohort_ids"][0])
	Game.fixture(func(s: GameState) -> void: s.military_cohorts[cohort]["source_population_field"] = "invalid")
	var attacker := String(battle["att"][0])
	# This injected write failure needs melee damage, independent of ranged reach.
	var fit := ArmySystem.fit_count(Game.data, Game.state, attacker)
	for arm: String in Game.data.world_table("military", "unit_types"):
		Game.fixture(func(s: GameState) -> void: s.army_roster[attacker][arm] = "0")
	Game.fixture(func(s: GameState) -> void: s.army_roster[attacker]["infantry"] = str(fit))
	assert_true(Game.fixture(func(st: GameState) -> Variant: return BattleGroups.refresh(Game.data, st, battle)))
	Game.fixture(func(st: GameState) -> void: BattleGroups.deploy_day(Game.data, st, battle))
	var food := int(Units.record(Game.state, attacker)["supplies"])
	Game.fixture(func(s: GameState) -> void: s.day_resolution = DayResolution.begin(Game.state.absolute_day(), false))
	Game.fixture(func(s: GameState) -> void: s.day_resolution["phase"] = "FIXED_TACTICAL_SUBSTEPS")
	Game.fixture(func(s: GameState) -> void: s.day_resolution["phase_cursor"] = DayResolution.PHASES.find("FIXED_TACTICAL_SUBSTEPS"))
	Game.fixture(func(s: GameState) -> void: s.day_resolution["battle_step"] = "fighting")
	Game.fixture(func(s: GameState) -> void: s.day_resolution["battle_ids"] = [int(battle["id"])])
	Game.fixture(func(s: GameState) -> void: s.day_resolution["acknowledged_encounters"] = [int(battle["id"])])
	assert_true(DayResolution.incompatibility_reason(Game.state.day_resolution).is_empty(), "the fixture must reach personnel validation")
	Game.clock.set_speed(4)
	var day := Game.state.absolute_day()
	var out: Dictionary = Game.run(&"advance_day")
	assert_eq(out.get("status", ""), "error")
	assert_eq(Game.clock.speed, 0)
	assert_eq(Game.state.absolute_day(), day)
	assert_eq(int(Game.state.day_resolution.get("battle_index", -1)), 0)
	assert_eq(int(battle["rounds"]), 0)
	assert_eq(int(Units.record(Game.state, attacker)["supplies"]), food)
	assert_false(String(out.get("error", "")).is_empty())

func test_failed_legacy_personnel_import_does_not_replace_current_reign() -> void:
	Game.run(&"restart")
	Game.use_data(SuiteData.repo())
	Game.run(&"adopt_state", [SuiteData.campaign(Game.data, 42)])
	var previous: GameState = Game.state
	var old_save := SuiteData.campaign(Game.data, 43)
	old_save.military_rosters.clear()
	old_save.military_cohorts.clear()
	old_save.military_events.clear()
	old_save.military_migration.clear()
	var code := old_save.army_roster.keys()[0] as String
	old_save.army_roster[code]["source_parts"] = [{"province_code": "missing-origin", "arm": "infantry", "equipment_count": 1, "crew_per_element": 1}]
	var path := "user://invalid_personnel_import.json"
	assert_true(SaveLoad.save_game(old_save, path))
	assert_ne(Game.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_same(Game.state, previous)
	assert_false(Game.last_error_detail.is_empty())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
