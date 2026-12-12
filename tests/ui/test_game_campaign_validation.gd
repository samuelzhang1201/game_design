extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var _old_data: DataRepository
var _old_maker: Callable

func before_each() -> void:
	_old_data = session.kernel.data
	_old_maker = session.kernel.campaign_maker

func after_each() -> void:
	session.kernel.campaign_maker = _old_maker
	session.run(&"restart")
	session.use_data(_old_data)

func test_rejected_campaign_preserves_the_existing_reign() -> void:
	session.run(&"restart")
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 42)])
	var previous: GameState = session.kernel.state
	session.kernel.campaign_maker = CampaignFactory.new_campaign
	session.kernel.data.balance["army_living_cap_men"] = 0
	ArmySplit.forget()
	assert_eq(session.run(&"start_campaign", [44]), Kernel.Result.CAMPAIGN_INVALID)
	assert_same(session.kernel.state, previous, "an invalid army configuration must not replace the current campaign")
	assert_false(session.kernel.last_error_detail.is_empty(), "player can see why creation failed")

func test_loading_legacy_siege_checks_actual_deployment_without_replaying_day() -> void:
	session.run(&"restart")
	session.use_data(SuiteData.repo())
	var state := SuiteData.campaign(session.kernel.data, 42)
	var host := Play.host(session.kernel.data, "main")
	var town := TownStores.depot(session.kernel.data, state)
	var at := Play.town_m(session.kernel.data, town)
	var units := EnemyAi.live_regiments(session.kernel.data, state, host)
	for i: int in units.size():
		Play.place(session.kernel.data, state, units[i], at + Vector2i(100000 + i * 5000, 0), ArmySystem.ORDER_STANDBY)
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
	var loaded: Kernel.Result = session.run(&"load_campaign", [path])
	assert_eq(loaded, Kernel.Result.OK, session.kernel.last_error_detail)
	if loaded != Kernel.Result.OK:
		return
	assert_eq(session.kernel.state.ai_hosts[host]["mode"], "DEPLOYING")
	assert_eq(int(SiegeSystem.record_of(session.kernel.state, host).get("progress", 0)), 250)
	assert_eq(int(SiegeSystem.record_of(session.kernel.state, host).get("days", 0)), 4)
	assert_eq(int(SiegeSystem.record_of(session.kernel.state, host).get("assault", 0)), 0)
	assert_eq(int(SiegeSystem.record_of(session.kernel.state, host).get("assault_due", 0)), 1)
	assert_eq(session.kernel.state.foes, before_foes, "loading does not move or feed columns")
	assert_eq(session.kernel.state.day_resolution, journal, "completed daily work is not replayed")
	assert_eq(session.kernel.state.day, state.day)
	assert_true(session.run(&"save_campaign", [path, session.clock.resume_speed]))
	var normalized := SaveLoad.state_hash(session.kernel.state)
	assert_eq(session.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_eq(SaveLoad.state_hash(session.kernel.state), normalized, "migration applies once")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_unknown_day_protocol_refuses_before_ui_journal_write() -> void:
	session.run(&"restart")
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 42)])
	session.run(&"adopt_state", [session.kernel.state])
	session.fixture(func(s: GameState) -> void: s.day_resolution = DayResolution.begin(session.kernel.state.day, false))
	session.fixture(func(s: GameState) -> void: s.day_resolution["protocol_version"] = 999)
	session.clock.set_speed(4)
	var before := SaveLoad.state_hash(session.kernel.state)
	var result: Dictionary = session.run(&"advance_day")
	assert_eq(result.get("status", ""), "error")
	assert_eq(session.clock.speed, 0)
	assert_eq(SaveLoad.state_hash(session.kernel.state), before, "the UI cannot annotate an unsupported transaction")

func test_failed_personnel_round_pauses_clock_and_preserves_transaction() -> void:
	session.run(&"restart")
	session.use_data(SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo())))
	# One front piece per side, admitted before the frozen personnel-write retry.
	session.kernel.data.balance["battle_group_size"] = 10000
	for row: Dictionary in session.kernel.data.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	session.run(&"adopt_state", [Scenario.contact(session.kernel.data, 10)])
	session.run(&"adopt_state", [session.kernel.state])
	session.kernel.data.battle_events.clear()
	var player := String(preload("res://tests/invasion_play.gd").land_regiments(session.kernel.data, 400)[0])
	var at := Units.at_m(session.kernel.data, session.kernel.state, player)
	session.fixture(func(st: GameState) -> void:
		for code: String in st.foes:
			preload("res://tests/invasion_play.gd").place(session.kernel.data, st, code, at + Vector2i(140, 0), ArmySystem.ORDER_STANDBY))
	session.fixture(func(st: GameState) -> void: BattleContacts.detect_contacts(session.kernel.data, st))
	session.fixture(func(st: GameState) -> void:
		st.battles[0]["actions"] = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
		for entry: Dictionary in st.regiments.values() + st.foes.values():
			entry["morale"] = 80
			entry["supplies"] = 10000)
	var battle: Dictionary = session.kernel.state.battles[0]
	var defender := String(battle["def"][0])
	var cohort := String(session.kernel.state.military_rosters[defender]["cohort_ids"][0])
	session.fixture(func(s: GameState) -> void: s.military_cohorts[cohort]["source_population_field"] = "invalid")
	var attacker := String(battle["att"][0])
	# This injected write failure needs melee damage, independent of ranged reach.
	var fit := ArmySystem.fit_count(session.kernel.data, session.kernel.state, attacker)
	for arm: String in session.kernel.data.world_table("military", "unit_types"):
		session.fixture(func(s: GameState) -> void: s.army_roster[attacker][arm] = "0")
	session.fixture(func(s: GameState) -> void: s.army_roster[attacker]["infantry"] = str(fit))
	assert_true(session.fixture(func(st: GameState) -> Variant: return BattleGroups.refresh(session.kernel.data, st, battle)))
	session.fixture(func(st: GameState) -> void: BattleDeployment.deploy_day(session.kernel.data, st, battle))
	var food := int(Units.record(session.kernel.state, attacker)["supplies"])
	session.fixture(func(s: GameState) -> void: s.day_resolution = DayResolution.begin(session.kernel.state.absolute_day(), false))
	session.fixture(func(s: GameState) -> void: s.day_resolution["phase"] = "FIXED_TACTICAL_SUBSTEPS")
	session.fixture(func(s: GameState) -> void: s.day_resolution["phase_cursor"] = DayResolution.PHASES.find("FIXED_TACTICAL_SUBSTEPS"))
	session.fixture(func(s: GameState) -> void: s.day_resolution["battle_step"] = "fighting")
	session.fixture(func(s: GameState) -> void: s.day_resolution["battle_ids"] = [int(battle["id"])])
	session.fixture(func(s: GameState) -> void: s.day_resolution["acknowledged_encounters"] = [int(battle["id"])])
	assert_true(DayResolution.incompatibility_reason(session.kernel.state.day_resolution).is_empty(), "the fixture must reach personnel validation")
	session.clock.set_speed(4)
	var day := session.kernel.state.absolute_day()
	var out: Dictionary = session.run(&"advance_day")
	assert_eq(out.get("status", ""), "error")
	assert_eq(session.clock.speed, 0)
	assert_eq(session.kernel.state.absolute_day(), day)
	assert_eq(int(session.kernel.state.day_resolution.get("battle_index", -1)), 0)
	assert_eq(int(battle["rounds"]), 0)
	assert_eq(int(Units.record(session.kernel.state, attacker)["supplies"]), food)
	assert_false(Msg.is_blank(out.get("error", "")))

func test_failed_legacy_personnel_import_does_not_replace_current_reign() -> void:
	session.run(&"restart")
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 42)])
	var previous: GameState = session.kernel.state
	var old_save := SuiteData.campaign(session.kernel.data, 43)
	old_save.military_rosters.clear()
	old_save.military_cohorts.clear()
	old_save.military_events.clear()
	old_save.military_migration.clear()
	var code := old_save.army_roster.keys()[0] as String
	old_save.army_roster[code]["source_parts"] = [{"province_code": "missing-origin", "arm": "infantry", "equipment_count": 1, "crew_per_element": 1}]
	var path := "user://invalid_personnel_import.json"
	assert_true(SaveLoad.save_game(old_save, path))
	assert_ne(session.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_same(session.kernel.state, previous)
	assert_false(session.kernel.last_error_detail.is_empty())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
