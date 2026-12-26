extends GutTest
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Bootstrap := preload("res://scripts/kernel/military_bootstrap.gd")
const Roster := preload("res://scripts/kernel/military_roster.gd")
var repo: DataRepository
var state: GameState
var province: String
var second: String

func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	state.military_cohorts.clear()
	state.military_rosters.clear()
	state.military_events.clear()
	state.military_migration = null
	state.army_roster.clear()
	state.regiments.clear()
	state.foes.clear()
	repo.balance["recruitment_eligible_permille"] = 1000
	repo.balance["army_noble_start_permille"] = 50
	repo.balance["army_noble_cap_permille"] = 100
	var provinces := MapOwnership.provinces_of(repo, state, repo.resolve_realm("player_realm"))
	province = provinces[0]
	second = provinces[1]
	for p: String in [province, second]:
		state.world[_path(p, "rural_population")] = 1000
		state.world[_path(p, "urban_population")] = 500
	repo.commissions = {"char_captain_hale": repo.commissions["char_captain_hale"]}

func _path(p: String, field: String) -> String:
	return "economy.provinces.%s.%s" % [p, field]

func _unit(code: String, arm: String, count: int) -> Dictionary:
	return {"regiment_code": code, "kingdom_code": repo.resolve_realm("player_realm"),
		"province_code": province, "arm": arm, arm: str(count), "is_naval": "0",
		"source_parts": [{"regiment_code": "old_source", "province_code": province,
			"arm": arm, "equipment_count": count,
			"crew_per_element": repo.arms[arm].crew}]}

## The same as a regiment of the pack.
func _opening(row: Dictionary) -> OpeningRegiment:
	var arms: Dictionary[String, int] = {}
	for arm: String in repo.arms:
		arms[arm] = int(row.get(arm, "0"))
	return SuiteData.filled(OpeningRegiment.new(), {"regiment_code": row["regiment_code"], "kingdom_code": row["kingdom_code"],
		"province_code": row["province_code"], "men": arms})

func _legacy() -> void:
	state.army_roster["old_unit"] = Unit.from_row(_unit("old_unit", "cavalry", 200))
	state.regiments["old_unit"] = Regiment.from_dict({"dead": 10, "wounded": 20, "deserted": 5,
		"x_m": 123, "y_m": 456, "supplies": 237, "order": "march", "dest_x_m": 999,
		"route_m": [[123, 456], [999, 456]], "loot": {"grain": 17}})

func _migrate() -> Answer:
	return Bootstrap.migrate(repo, state)

func _count(status: String, field := "", value := "") -> int:
	var total := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if field == "" or cohort.get(field) == value: total += int(cohort[status])
	return total

func test_saved_cavalry_losses_are_people_not_equipment_crews() -> void:
	_legacy()
	var units := StateRecord.save_table(state.army_roster)
	var live := StateRecord.save_table(state.regiments)
	var world := state.world.duplicate(true)
	assert_true(_migrate().is_ok())
	assert_eq(_count("initial"), 400)
	assert_eq(_count("fit"), 365)
	assert_eq(_count("wounded"), 20)
	assert_eq(_count("dead"), 10)
	assert_eq(_count("released"), 5)
	assert_eq(StateRecord.save_table(state.army_roster), units)
	assert_eq(StateRecord.save_table(state.regiments), live)
	assert_eq(state.world, world, "historical deaths never get charged to population again")
	assert_eq(_count("initial", "person_id", "char_captain_hale"), 1)
	assert_eq(_count("fit", "person_id", "char_captain_hale"), 1)
	assert_true(state.military_migration.organization_pending)

func test_no_fit_survivor_means_no_invented_living_commander() -> void:
	_legacy()
	var entry := Regiment.edit_of(state, "old_unit")
	entry.dead = 380
	entry.wounded = 15
	entry.extra["deserted"] = 5
	assert_true(_migrate().is_ok())
	assert_eq(_count("fit"), 0)
	assert_eq(_count("dead"), 380)
	assert_eq(_count("initial"), 400)
	assert_eq(UnitRoster.commander_of(state, "old_unit"), "")
	for cohort: MilitaryCohort in state.military_cohorts.values(): assert_false(cohort.has_person())

func test_pending_transaction_and_legacy_ids_are_untouched() -> void:
	_legacy()
	state.day_resolution = DayResolution.of_saved({"day": 9, "phase": "battles", "cursor": 2,
		"participants": ["old_unit"], "decision": {"acknowledged": false}})
	var journal := state.day_resolution.to_dict()
	var day := state.day
	var tick := state.tick
	assert_true(_migrate().is_ok())
	assert_eq(state.day_resolution.to_dict(), journal)
	assert_eq(state.day, day)
	assert_eq(state.tick, tick)
	assert_eq(state.army_roster.keys(), ["old_unit"])
	assert_true(state.military_migration.organization_pending)

func test_json_repeat_validates_without_reimporting_or_reappointing() -> void:
	_legacy()
	assert_true(_migrate().is_ok())
	var before := SaveLoad.state_hash(state)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_true(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_partial_or_invalid_saved_ledger_refuses_atomically() -> void:
	_legacy()
	state.military_rosters["partial"] = UnitRoster.from_dict({"cohort_ids": []})
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)
	state.military_rosters.clear()
	Regiment.edit_of(state, "old_unit").dead = 401
	before = SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_late_invalid_source_does_not_publish_earlier_cohorts_or_people() -> void:
	_legacy()
	state.characters.erase("char_captain_hale")
	var bad := _unit("zz_invalid", "infantry", 100)
	bad["source_parts"][0]["province_code"] = "unknown_province"
	state.army_roster["zz_invalid"] = Unit.from_row(bad)
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_missing_source_uses_known_parent_not_current_station() -> void:
	_legacy()
	_without_parts(state, "old_unit")
	Unit.edit_of(state, "old_unit").parent_code = "saved_parent"
	var original := _unit("saved_parent", "cavalry", 400)
	original["province_code"] = second
	repo.opening_regiments["saved_parent"] = _opening(original)
	assert_true(_migrate().is_ok())
	assert_eq(_count("initial", "source_province", second), 400)
	assert_eq(_count("initial", "source_province", province), 0)
	assert_eq(int(state.army_roster["old_unit"].cavalry), 200)
	assert_eq(state.army_roster["old_unit"].province_code, province)

func test_pooled_saved_guns_reconstruct_proportions_without_adding_pack_guns() -> void:
	var originals := repo.opening_regiments
	originals.clear()
	var a := _unit("source_a", "artillery", 2)
	var b := _unit("source_b", "artillery", 3)
	b["province_code"] = second
	originals["source_a"] = _opening(a)
	originals["source_b"] = _opening(b)
	var train_code := ""
	train_code = repo.resolve_realm("player_realm") + "_" + repo.arm_rules[ArmySplit.pooled_arm(repo)].split.code_word
	var train := _unit(train_code, "artillery", 3)
	train.erase("source_parts")
	train["is_royal"] = "0"
	state.army_roster[train_code] = Unit.from_row(train)
	assert_true(_migrate().is_ok())
	assert_eq(_count("initial"), 24)
	assert_eq(_count("initial", "source_province", province), 8)
	assert_eq(_count("initial", "source_province", second), 16)
	assert_eq(int(state.army_roster[train_code].artillery), 3)

func test_unknown_source_refuses_instead_of_claiming_current_station() -> void:
	_legacy()
	_without_parts(state, "old_unit")
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_population_conflict_keeps_soldiers_and_uses_documented_pack_weights() -> void:
	state.army_roster["old_unit"] = Unit.from_row(_unit("old_unit", "cavalry", 90))
	state.world[_path(province, "rural_population")] = 0
	state.world[_path(province, "urban_population")] = 0
	repo.provinces[province].rural_population = 1000
	repo.provinces[province].urban_population = 500
	assert_true(_migrate().is_ok())
	assert_eq(_count("initial"), 180)
	assert_eq(_count("initial", "source_population_field", "rural_population"), 160)
	assert_eq(_count("initial", "source_population_field", "urban_population"), 20)
	assert_true(state.military_migration.recruitment_blocked)
	assert_gt(state.military_migration.conflicts.size(), 0)
	assert_eq(int(WorldLedger.value_of(repo, state, _path(province, "rural_population"))), 0)

func test_missing_pool_people_are_added_without_resetting_existing_characters() -> void:
	_legacy()
	state.characters.erase("char_captain_hale")
	state.characters["char_princess"].opinion = -73
	var princess: Dictionary = state.characters["char_princess"].to_dict()
	assert_true(_migrate().is_ok())
	assert_true(state.characters.has("char_captain_hale"))
	assert_eq(state.characters["char_princess"].to_dict(), princess)

func test_current_version_marker_does_not_hide_broken_personnel_conservation() -> void:
	_legacy()
	assert_true(_migrate().is_ok())
	if state.military_cohorts.is_empty(): return
	var id: String = state.military_cohorts.keys()[0]
	state.military_cohorts[id]["initial"] += 1
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_zero_eligible_urban_origin_uses_pack_weights_even_with_rural_residents() -> void:
	state.army_roster["old_unit"] = Unit.from_row(_unit("old_unit", "artillery", 5))
	state.world[_path(province, "urban_population")] = 0
	assert_true(_migrate().is_ok())
	assert_eq(_count("initial", "source_population_field", "urban_population"), 40)
	assert_eq(_count("initial", "source_population_field", "rural_population"), 0)
	assert_true(state.military_migration.recruitment_blocked)

func test_completed_marker_checks_origin_and_commander_integrity() -> void:
	_legacy()
	assert_true(_migrate().is_ok())
	if state.military_cohorts.is_empty(): return
	var saved := state.to_dict()
	var id: String = state.military_cohorts.keys()[0]
	state.military_cohorts[id]["source_province"] = "unknown_province"
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)
	state = GameState.from_dict(saved)
	state.military_rosters["old_unit"]["commander_id"] = "you"
	before = SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_source_equipment_totals_cannot_hide_a_changed_arm_or_crew() -> void:
	_legacy()
	Unit.edit_of(state, "old_unit").source_parts[0].crew_per_element = 1
	var before := SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)
	Unit.edit_of(state, "old_unit").source_parts[0].crew_per_element = 2
	Unit.edit_of(state, "old_unit").source_parts[0].equipment_count = 199
	before = SaveLoad.state_hash(state)
	assert_false(_migrate().is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_actual_legacy_equipment_roster_migrates_all_realms_without_reorganizing() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	state.military_rosters.clear()
	state.military_cohorts.clear()
	state.military_events.clear()
	state.military_migration = null
	state.regiments.clear()
	state.foes.clear()
	# Old saves split cavalry equipment at the same cap as infantry.
	var cavalry := repo.arms["cavalry"]
	var crew := cavalry.crew
	cavalry.crew = 1
	repo.derived_cache.drop(&"army_split")
	state.army_roster = ArmySplit.split(repo).roster
	cavalry.crew = crew
	repo.derived_cache.drop(&"army_split")
	var saved_ids := state.army_roster.keys()
	for code: String in state.army_roster.keys(): _without_parts(state, code)
	var saved_equipment := StateRecord.save_table(state.army_roster)
	var migrated := _migrate()
	assert_true(migrated.is_ok(), str(migrated.error))
	if not migrated.is_ok(): return
	assert_eq(state.army_roster.keys(), saved_ids)
	var assigned: Dictionary = {}
	for code: String in saved_ids:
		assert_eq(Roster.fit(state, code), Roster.unit_capacity(repo, Unit.from_row(saved_equipment[code])))
		var person := UnitRoster.commander_of(state, code)
		assert_ne(person, "", code)
		assert_false(assigned.has(person), "one officer per saved unit")
		assigned[person] = true
		var after: Dictionary = state.army_roster[code].to_dict()
		after.erase("source_parts")
		var was: Dictionary = saved_equipment[code].duplicate()
		was.erase("source_parts")
		assert_eq(after, was, "only reconstructed provenance may be added")
	assert_true(state.military_migration.organization_pending)


# Main-save acceptance uses the canonical import and reorganization boundaries.
func _compat_ensure(data: DataRepository, saved: GameState) -> Answer:
	var result := Bootstrap.migrate(data, saved)
	if not result.is_ok():
		return result
	return MilitaryReorganization.reconcile(data, saved)

func _compat_fixture(elements: int = 200, crew: int = 2) -> Dictionary:
	var repo := SuiteData.repo()
	var state := GameState.new()
	state.rng = Rng.new(7)
	state.metrics = GameState.from_dict(state.to_dict()).metrics
	var provinces := repo.provinces.keys()
	provinces.sort()
	var province: String = provinces[0]
	state.world["economy.provinces.%s.rural_population" % province] = 1000
	state.world["economy.provinces.%s.urban_population" % province] = 500
	state.army_roster = {"saved": Unit.from_row({"regiment_code": "saved", "kingdom_code": repo.resolve_realm("player_realm"),
		"province_code": province, "parent_code": "ancestor", "is_naval": "0", "is_royal": "0",
		"cavalry": str(elements), "x": "0", "y": "0", "camp_town": "", "label": "Saved"})}
	var land: Array = ArmySplit.roster_of(repo).values().filter(func(r: Unit) -> bool: return not r.is_naval)
	var saved := Unit.edit_of(state, "saved")
	saved.x = land[0].x
	saved.y = land[0].y
	saved.camp_town = land[0].camp_town
	repo.arms["cavalry"].crew = crew
	saved.set_parts([{"regiment_code": "ancestor", "province_code": province, "arm": "cavalry", "equipment_count": elements, "crew_per_element": crew}])
	state.characters = CharacterFactory.build_roster(repo)
	repo.balance["recruitment_eligible_permille"] = 1000
	state.regiments.clear()
	state.regiments["saved"] = _placed(repo, state, "saved", {"dead": 10, "wounded": 20, "deserted": 5, "supplies": 101})
	return {"repo": repo, "state": state, "province": province}

## A saved regiment as the game makes one: at its roster home, then the fields the test names.
func _placed(repo: DataRepository, state: GameState, code: String, fields: Dictionary) -> Regiment:
	var reg: Unit = state.army_roster[code]
	var home := MapCoords.pack_to_metres(repo, Vector2(float(reg.x), float(reg.y)))
	var row := {"x_m": home.x, "y_m": home.y, "dest_x_m": home.x, "dest_y_m": home.y}
	row.merge(fields, true)
	return Regiment.from_dict(row)

func test_main_crew_and_old_losses_are_personnel_once() -> void:
	var f := _compat_fixture()
	var s: GameState = f.state
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(MilitaryRoster.fit(s, "saved"), 365)
	assert_eq(Personnel.count(s, "saved", "wounded"), 20)
	assert_eq(Personnel.count(s, "saved", "dead"), 10)
	assert_eq(Personnel.count(s, "saved", "released"), 5)
	assert_eq(s.army_roster.saved.cavalry, 200)
	assert_eq(s.world["economy.provinces.%s.rural_population" % f.province], 1000)
	var snapshot := s.to_dict()
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(s.to_dict(), snapshot)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(snapshot)))
	assert_true(_compat_ensure(f.repo, restored).is_ok())
	var after := restored.to_dict()
	for key: String in snapshot:
		assert_eq(after[key], snapshot[key], key)

func test_main_weighted_sources_are_160_rural_20_urban() -> void:
	var f := _compat_fixture(90, 2)
	var s: GameState = f.state
	s.regiments["saved"] = _placed(f.repo, s, "saved", {})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(MilitaryPopulation.occupied(s, f.province, "rural_population"), 160)
	assert_eq(MilitaryPopulation.occupied(s, f.province, "urban_population"), 20)

func test_main_split_preserves_first_id_inventory_and_typed_references() -> void:
	var f := _compat_fixture(601, 2)
	var s: GameState = f.state
	s.battles.assign([Battle.from_dict({"att": ["saved"], "def": [], "id": 7, "ended": true})])
	s.war_drafts = {"saved": WarDraft.halt()}
	s.law_in_force = {"unit:saved": LawsHeld.new({"camp": LawVersion.new("on")})}
	var line := SupplyLine.new()
	line.fee_milli = 13
	line.m_bought = {"house": 7}
	s.supply_lines.clear()
	s.supply_lines["saved"] = line
	s.couriers = [Courier.from_dict({"id": 2, "target": "saved", "orders": [{"action_code": "ARMY_HALT", "regiment": "saved"}], "kind": "ordinary"})]
	Regiment.edit_of(s, "saved").order_id = 9
	Regiment.edit_of(s, "saved").extra["inventory"] = {"swords": 11}
	Regiment.edit_of(s, "saved").extra["inventories"] = {"grain": 13}
	Regiment.edit_of(s, "saved").extra["reserve_milli"] = 17
	s.metrics.treasury = 87
	s.ai_hosts = {"host": HostMind.from_dict({"unit_codes": ["saved"], "target_id": "town"})}
	assert_true(_compat_ensure(f.repo, s).is_ok())
	var ids: Array = s.military_migration.living_unit_mapping.get("saved", ["saved"])
	assert_eq(ids.size(), 2)
	assert_eq(ids[0], "saved")
	assert_eq(int(s.army_roster[ids[0]].cavalry), 301)
	assert_eq(int(s.army_roster[ids[1]].cavalry), 300)
	assert_eq(s.battles[0].att.units, ["saved"], "ended battle is immutable history")
	assert_eq(s.ai_hosts.host.extra.unit_codes, ids)
	assert_eq(s.ai_hosts.host.target_id, "town")
	assert_eq(s.war_drafts.size(), 1)
	assert_true(LawsHeld.at(s, "unit:" + ids[1], "camp").same_as(LawsHeld.at(s, "unit:" + ids[0], "camp")), "split inherits saved laws")
	LawsHeld.follow(s, "unit:" + ids[1], "camp", LawVersion.new("off"))
	assert_eq(LawsHeld.at(s, "unit:" + ids[0], "camp").value, "on", "each descendant keeps independent law history")
	assert_eq(s.supply_lines[ids[0]].fee_milli + s.supply_lines[ids[1]].fee_milli, 13)
	assert_eq(s.regiments[ids[0]].supplies + s.regiments[ids[1]].supplies, 101)
	assert_eq(s.regiments[ids[0]].extra.inventory.swords, 6, "594:593 living people split eleven swords6:5")
	assert_eq(s.regiments[ids[1]].extra.inventory.swords, 5)
	assert_eq(s.regiments[ids[0]].extra.inventories.grain + s.regiments[ids[1]].extra.inventories.grain, 13)
	assert_eq(s.regiments[ids[0]].extra.reserve_milli + s.regiments[ids[1]].extra.reserve_milli, 17)
	assert_eq(s.couriers.size(), 1, "the original paid rider remains singular")
	assert_eq(s.couriers[0].target, "saved")
	assert_false(s.regiments[ids[1]].holds("order_id"))
	assert_eq(s.metrics.treasury, 87)
	assert_eq(MilitaryRoster.fit(s, ids[0]) + MilitaryRoster.fit(s, ids[1]), 1167)

func test_main_transaction_preserves_cursor_then_reorganizes_once() -> void:
	var f := _compat_fixture(301, 2)
	var s: GameState = f.state
	s.day_resolution = DayResolution.of_saved({"phase": "battles", "cursor": 1, "participants": ["saved"]})
	var transaction := s.day_resolution.to_dict()
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(s.army_roster.keys(), ["saved"])
	assert_eq(s.day_resolution.to_dict(), transaction)
	assert_true(s.military_migration.organization_pending)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_true(_compat_ensure(f.repo, restored).is_ok())
	assert_eq(restored.day_resolution.to_dict(), transaction)
	s.day_resolution = null
	restored.day_resolution = null
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_true(_compat_ensure(f.repo, restored).is_ok())
	var kept := s.to_dict()
	var after := restored.to_dict()
	for key: String in kept:
		assert_eq(after[key], kept[key], key)
	assert_eq(s.military_migration.organization_version, 1)
	assert_false(s.military_migration.organization_pending)

func test_main_handcomputed_large_split_preserves_capacity_and_nobles() -> void:
	var f := _compat_fixture(1268, 2)
	var s: GameState = f.state
	s.regiments["saved"] = _placed(f.repo, s, "saved", {})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	var ids: Array = s.military_migration.living_unit_mapping.get("saved", ["saved"])
	var elements: Array = []
	var people: Array = []
	for id: String in ids:
		elements.append(int(s.army_roster[id].cavalry))
		people.append(MilitaryRoster.fit(s, id))
		var nobles := 0
		for cohort_id: String in s.military_rosters[id].cohort_ids:
			var cohort: MilitaryCohort = s.military_cohorts[cohort_id]
			if cohort.person_id != "": nobles += int(cohort.fit)
		assert_eq(nobles, 1, id + " has its one named officer, among its 634")
	assert_eq(elements, [317, 317, 317, 317])
	assert_eq(people, [634, 634, 634, 634])

func test_main_invalid_crew_and_small_remnant_do_not_drop_equipment() -> void:
	var f := _compat_fixture(1, 0)
	var s: GameState = f.state
	assert_false(_compat_ensure(f.repo, s).is_ok())
	assert_eq(s.army_roster.saved.cavalry, 1)
	assert_true(s.military_cohorts.is_empty())
	f = _compat_fixture(1, 2)
	s = f.state
	s.regiments["saved"] = _placed(f.repo, s, "saved", {"wounded": 1})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(MilitaryRoster.fit(s, "saved"), 1)
	assert_eq(Personnel.count(s, "saved", "wounded"), 1)
	assert_eq(s.army_roster.saved.cavalry, 1)

func test_main_legacy_train_estimates_saved_garrison_once_and_records_it() -> void:
	for pending: bool in [false, true]:
		var f := _compat_fixture()
		var s: GameState = f.state
		f.repo.arms["artillery"].crew = 8
		var train: Unit = s.army_roster.saved.clone()
		train.regiment_code = "old_train"
		train.cavalry = 0
		train.artillery = 2
		s.army_roster.old_train = train
		_without_parts(s, "old_train")
		s.regiments["old_train"] = Regiment.from_dict({"dead": 2, "wounded": 3, "deserted": 1, "captured_current": 1, "supplies": 17})
		s.metrics.treasury = 87
		var world := s.world.duplicate(true)
		if pending: s.day_resolution = DayResolution.of_saved({"phase": "battles", "cursor": 1})
		var under_way := s.day_resolution.to_dict() if pending else {}
		var result := _compat_ensure(f.repo, s)
		assert_true(result.is_ok(), str(result.error))
		if not result.is_ok(): return
		if pending: assert_eq(s.day_resolution.to_dict(), under_way)
		assert_eq(MilitaryRoster.fit(s, "old_train"), 9)
		for pair: Array in [["dead", 2], ["wounded", 3], ["released", 1], ["captured_current", 1]]:
			assert_eq(Personnel.count(s, "old_train", pair[0]), pair[1])
		var event: PersonnelReceipt = s.military_events[s.military_migration.event_id]
		var estimates: Array = event.reason["params"]["estimates"]
		assert_eq(estimates, [Msg.diag("army_split.origin_estimated_from_garrison", {"province": f.province})])
		var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
		assert_true(_compat_ensure(f.repo, restored).is_ok())
		if pending:
			s.day_resolution = null
			restored.day_resolution = null
			assert_true(_compat_ensure(f.repo, s).is_ok())
			assert_true(_compat_ensure(f.repo, restored).is_ok())
		var part: Unit.Part = s.army_roster.old_train.source_parts[0]
		assert_eq(part.province_code, f.province)
		assert_eq(part.origin_basis, "estimated_saved_garrison")
		assert_eq(part.origin_reason, Msg.diag("army_split.origin_estimated_from_garrison", {"province": f.province}))
		assert_eq(s.military_migration.origin_estimates, [part.origin_reason])
		assert_eq(part.equipment_count, 2)
		assert_eq(part.crew_per_element, 8)
		assert_eq(s.army_roster.old_train.artillery, 2)
		assert_eq(s.regiments.old_train.supplies, 17)
		assert_eq(s.metrics.treasury, 87)
		assert_eq(s.world, world, "saved deaths and estimated service do not debit population again")
		assert_eq(s.military_events[s.military_migration.event_id], event)
		var snapshot := s.to_dict()
		var after := restored.to_dict()
		for key: String in snapshot: assert_eq(after[key], snapshot[key], key)
		assert_true(_compat_ensure(f.repo, s).is_ok())
		assert_eq(s.to_dict(), snapshot)

func test_main_legacy_train_without_valid_saved_garrison_remains_a_conflict() -> void:
	var f := _compat_fixture()
	var s: GameState = f.state
	Unit.edit_of(s, "saved").cavalry = 0
	Unit.edit_of(s, "saved").artillery = 2
	Unit.edit_of(s, "saved").province_code = ""
	Unit.edit_of(s, "saved").camp_town = ""
	_without_parts(s, "saved")
	var before := StateRecord.save_table(s.army_roster)
	assert_false(_compat_ensure(f.repo, s).is_ok())
	assert_null(s.military_migration, "failed import publishes no markers")
	assert_eq(StateRecord.save_table(s.army_roster), before)
	assert_true(s.military_cohorts.is_empty())

func test_main_authored_multi_source_train_never_moves_all_crew_to_capital() -> void:
	var f := _compat_fixture(0, 2)
	var s: GameState = f.state
	var provinces: Array = f.repo.provinces.keys()
	provinces.sort()
	var other: String = provinces[1]
	s.world["economy.provinces.%s.rural_population" % other] = 1000
	s.world["economy.provinces.%s.urban_population" % other] = 500
	var row := Unit.edit_of(s, "saved")
	row.artillery = 2
	f.repo.arms["artillery"].crew = 8
	row.set_parts([{"regiment_code": "a", "province_code": f.province, "arm": "artillery", "equipment_count": 1, "crew_per_element": 8},
		{"regiment_code": "b", "province_code": other, "arm": "artillery", "equipment_count": 1, "crew_per_element": 8}])
	s.regiments["saved"] = _placed(f.repo, s, "saved", {})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(MilitaryRoster.fit(s, "saved"), 16)
	assert_eq(MilitaryPopulation.occupied(s, f.province), 8)
	assert_eq(MilitaryPopulation.occupied(s, other), 8)
	assert_eq(s.army_roster.saved.artillery, 2)
	assert_eq(s.military_events[s.military_migration.event_id].reason["params"]["estimates"], [])
	for part: Unit.Part in s.army_roster.saved.source_parts:
		assert_false(part.holds("origin_basis"), "recorded source provenance stays recorded")

func test_main_new_campaign_gives_every_unit_a_unique_commander_among_its_own_people() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 42)
	assert_eq(state.military_migration.organization_version, 1)
	var named: Dictionary = {}
	var checked := 0
	for code: String in state.army_roster:
		var row: Unit = state.army_roster[code]
		if row.kingdom_code not in [repo.resolve_realm("player_realm"), repo.resolve_realm("raider_realm")]: continue
		checked += 1
		var commander := UnitRoster.commander_of(state, code)
		assert_ne(commander, "", code)
		assert_false(named.has(commander), code)
		named[commander] = true
		var matches := 0
		for id: String in UnitRoster.cohort_ids_of(state, code):
			var cohort: MilitaryCohort = state.military_cohorts[id]
			if commander != "" and cohort.person_id == commander:
				matches += 1
				assert_eq(cohort.identity, "noble")
				assert_eq(cohort.initial, 1)
		assert_eq(matches, 1, code)
	assert_gt(checked, 0)

func test_main_living_halves_are_independent_of_equipment_crews() -> void:
	var f := _compat_fixture(7, 8)
	var s: GameState = f.state
	f.repo.balance["army_living_cap_men"] = 25
	s.regiments["saved"] = _placed(f.repo, s, "saved", {})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	var elements: Array = []
	var people: Array = []
	for id: String in s.military_migration.living_unit_mapping.get("saved", ["saved"]):
		elements.append(int(s.army_roster[id].cavalry))
		people.append(MilitaryRoster.fit(s, id))
	assert_eq(elements, [2, 2, 2, 1])
	assert_eq(people, [14, 14, 14, 14])

func test_main_one_ship_crew_hundred_preserves_one_ship_and_personnel() -> void:
	var f := _compat_fixture(0, 2)
	var s: GameState = f.state
	f.repo.arms["fleet"] = SuiteData.filled(Arm.new(), {"unit_code": "fleet", "crew": 100, "rural_rate": 0.12, "urban_rate": 0.03})
	Unit.edit_of(s, "saved").is_naval = true
	Unit.edit_of(s, "saved").fleet = 1
	Unit.edit_of(s, "saved").set_parts([{"regiment_code": "ancestor", "province_code": f.province, "arm": "fleet", "equipment_count": 1, "crew_per_element": 100}])
	s.regiments["saved"] = _placed(f.repo, s, "saved", {})
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(s.army_roster.saved.fleet, 1)
	assert_eq(MilitaryRoster.fit(s, "saved"), 100)
	var snapshot := s.to_dict()
	assert_true(_compat_ensure(f.repo, s).is_ok())
	assert_eq(s.to_dict(), snapshot)


func test_main_pending_supply_metadata_and_desertion_remainder_are_conserved() -> void:
	var f := _compat_fixture(601, 2)
	var state: GameState = f.state
	var line := SupplyLine.new()
	line.pending = SupplyLine.Point.new("depot", 750, 7)
	state.supply_lines.clear()
	state.supply_lines["saved"] = line
	Regiment.edit_of(state, "saved").desertion.desert_rem = 13
	state.couriers = [Courier.from_dict({"id": 7, "target": "saved", "orders": [{"action_code": "SUPPLY_POINT_SET"}]})]
	assert_true(_compat_ensure(f.repo, state).is_ok())
	var remainder := 0
	for code: String in state.military_migration.living_unit_mapping.get("saved", ["saved"]):
		remainder += int(state.regiments[code].desertion.desert_rem)
		assert_eq(state.couriers.size(), 1)
		if code == "saved":
			assert_eq(state.supply_lines[code].pending.to_dict(), {"town": "depot", "rate": 750, "order_id": 7})
		else:
			assert_null(state.supply_lines[code].pending)
		assert_eq(state.couriers[0].target, "saved")
	assert_eq(remainder, 13)

func _main_v7_save() -> Dictionary:
	_legacy()
	assert_true(_migrate().is_ok())
	var saved := state.to_dict()
	saved.version = 7
	saved.erase("military_migration")
	saved.military_organization_version = 1
	saved.military_migration_pending = false
	saved.military_unit_aliases = {"ancestor": ["old_unit"]}
	saved.military_conflicts = []
	for roster: Dictionary in saved.military_rosters.values():
		roster.erase("commander_cohort_id")
	for field: String in ["military_rosters", "military_cohorts", "military_events"]:
		saved[field] = GameState.encode_values(saved[field])
	return saved

func test_main_v7_conflicts_block_recruitment_and_keep_whole_counts() -> void:
	var saved := _main_v7_save()
	var conflict := {"source": "old_province.rural_population", "occupied": 5, "eligible": 4}
	saved.military_conflicts = [conflict]
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	assert_true(_migrate().is_ok())
	assert_true(MilitaryMigration.blocks_recruitment(state))
	var row: Dictionary = state.to_dict()["military_migration"]
	# as text, since 5 and 5.0 are equal and are not the same save
	assert_eq(JSON.stringify(row.conflicts), JSON.stringify([conflict]))
	assert_eq(JSON.stringify(row.import_evidence.conflicts), JSON.stringify([conflict]))

func test_main_v7_import_preserves_identity_receipts_and_completed_organization() -> void:
	var saved := _main_v7_save()
	var cohort_id := ""
	for id: String in saved.military_cohorts:
		if int(GameState.decode_values(saved.military_cohorts[id].fit)) >= 10 and not saved.military_cohorts[id].has("person_id"):
			cohort_id = id
			break
	assert_ne(cohort_id, "")
	var changes: Array[MenMove.OfCohort] = [MenMove.OfCohort.new(cohort_id, "fit", "dead", 10)]
	var receipt := {"kind": "transition", "payload": StateRecord.save_list(changes), "reason": "recorded battle loss", "tick": 1}
	saved.military_events["saved-loss"] = GameState.encode_values(receipt)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var equipment := StateRecord.save_table(state.army_roster)
	var cohorts := StateRecord.save_table(state.military_cohorts)
	var treasury: float = state.metrics.treasury
	var result := _migrate()
	assert_true(result.is_ok(), str(result.error))
	if not result.is_ok(): return
	assert_eq(StateRecord.save_table(state.army_roster), equipment)
	assert_eq(StateRecord.save_table(state.military_cohorts), cohorts, "derive appointment reference without enlisting another officer")
	assert_false(state.military_migration.organization_pending)
	assert_eq(state.military_migration.unit_mapping, {"ancestor": ["old_unit"]})
	assert_eq(state.metrics.treasury, treasury)
	var before := state.to_dict()
	assert_true(Roster.transition(repo, state, "saved-loss", changes, "recorded battle loss").is_ok())
	assert_eq(state.to_dict(), before)
	changes[0].count = 11
	assert_false(Roster.transition(repo, state, "saved-loss", changes, "recorded battle loss").is_ok())
	assert_eq(state.to_dict(), before)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_true(_migrate().is_ok())
	var after := state.to_dict()
	for key: String in before:
		assert_eq(after[key], before[key], key)

func test_main_v7_malformed_import_does_not_publish_partial_conversion() -> void:
	var saved := _main_v7_save()
	saved.military_cohorts.values()[0].initial = "i999999"
	state = GameState.from_dict(saved)
	var before := state.to_dict()
	assert_false(_migrate().is_ok())
	assert_eq(state.to_dict(), before)

func test_main_v7_active_battle_import_resumes_engagement_without_replaying_round() -> void:
	repo = SuiteData.open_country(SuiteData.repo())
	state = Scenario.contact(repo, 10)
	state.town_seat.clear() # This saved field encounter has no seated garrison.
	# Preserve the saved archer equipment and commander; start in clear firing range.
	var player := String(preload("res://tests/invasion_play.gd").land_regiments(repo, 400)[0])
	var origin := Units.at_m(repo, state, player)
	for code: String in state.foes:
		var distance := BattleCells.cell_m(repo)
		preload("res://tests/invasion_play.gd").place(repo, state, code, origin + Vector2i(distance, 0), ArmySystem.ORDER_STANDBY)
	BattleContacts.prepare_day(repo, state)
	var battle: Battle = state.battles[0]
	battle.rounds = 2
	battle.last_resolved_day = 9
	battle.att.order = null
	battle.def.order = null
	battle.talk.parley = null
	battle.att.formation = null
	battle.def.formation = null
	var battle_id := battle.id
	var saved := state.to_dict()
	saved.erase("military_migration")
	saved.military_organization_version = 1
	saved.military_migration_pending = false
	saved.military_unit_aliases = {}
	saved.military_conflicts = []
	for roster: Dictionary in saved.military_rosters.values():
		roster.erase("commander_cohort_id")
	for field: String in ["military_rosters", "military_cohorts", "military_events"]:
		saved[field] = GameState.encode_values(saved[field])
	var tx := DayResolution.begin(10, false, 10)
	tx.protocol_version = 3
	tx.substep_protocol_version = 3
	tx.substep_order.assign(DayResolution.LEGACY_SUBSTEP_ORDER)
	tx.phase = "FIXED_TACTICAL_SUBSTEPS"
	tx.phase_cursor = DayResolution.PHASES.find(tx.phase)
	tx.substep_index = 6
	tx.processed_battle_ids = [battle_id]
	saved.day_resolution = GameState.encode_values(tx.to_dict())
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var live := StateRecord.save_table(state.regiments)
	var foes := StateRecord.save_table(state.foes)
	var cursor := state.day_resolution.to_dict()
	var rng := state.rng.to_dict()
	var result := _migrate()
	assert_true(result.is_ok(), str(result.error))
	if not result.is_ok(): return
	var imported: Battle = state.battles[0]
	assert_eq(BattleOrders.kind(imported, "att"), "attack", "saved main engagement retains its active fighting default")
	assert_eq(BattleOrders.kind(imported, "def"), "hold")
	assert_false(Msg.is_blank(imported.att.order.reason))
	assert_false(Msg.is_blank(imported.def.order.reason))
	assert_not_null(imported.talk.parley)
	assert_not_null(imported.att.formation)
	var row := imported.to_dict()
	var drawn := battle.to_dict()
	for side: String in BattleSystem.SIDES:
		# The import gives each side its order and formation; the rest of the side is as drawn.
		for given: String in ["order", "formation"]:
			(row[side] as Dictionary).erase(given)
			(drawn[side] as Dictionary).erase(given)
	for key: String in drawn:
		assert_eq(row[key], drawn[key], key)
	assert_eq(StateRecord.save_table(state.regiments), live, "import spends no carried supply or movement")
	assert_eq(StateRecord.save_table(state.foes), foes, "foreign carried supply and movement are also preserved")
	assert_eq(state.day_resolution.to_dict(), cursor, "processed battle and substep cursors remain authoritative")
	assert_eq(state.rng.to_dict(), rng)
	var canonical := state.to_dict()
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(canonical)))
	assert_true(_migrate().is_ok())
	assert_eq(state.to_dict(), canonical)
	var engine := TickEngine.new(repo)
	var foe: String = state.battles[0].att.units[0]
	var food_before := int(state.foes[foe].supplies)
	assert_eq(engine.resolve_day(state).status, "complete")
	assert_eq(int(state.foes[foe].supplies), food_before, "host-less contact fixture spends no enemy meal or replayed prior attack supply cost")
	assert_eq(state.battles[0].rounds, 2, "the already processed saved round never replays")
	assert_eq(state.day, 11)
	var before_next: Dictionary = StateRecord.save_table(state.military_cohorts)
	var next_day := engine.resolve_day(state)
	assert_eq(next_day.status, "complete")
	assert_eq(state.battles[0].rounds, 3, "the next legal day actually engages")
	assert_ne(StateRecord.save_table(state.military_cohorts), before_next, "engagement applies its actual personnel losses")

## A side may be empty in a sound save, its units gone until the battle closes; a row with no list
## for a side is damaged.
func test_main_v7_battle_is_refused_only_without_a_side_list() -> void:
	var saved := _main_v7_save()
	saved.battles = [{"id": 1, "att": [], "def": [], "start_day": 1, "rounds": 0, "town": ""}]
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var result := _migrate()
	assert_true(result.is_ok(), str(result.error))
	for damage: Variant in [null, "nobody"]:
		saved.battles = [{"id": 1, "att": [], "def": damage, "start_day": 1, "rounds": 0, "town": ""}]
		if damage == null:
			saved.battles[0].erase("def")
		state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
		var before := state.to_dict()
		assert_false(_migrate().is_ok())
		assert_eq(state.to_dict(), before)

## A receipt says that its event happened: a damaged result does not keep the reign from loading,
## and the loss is not taken a second time.
func test_main_v7_receipt_with_a_damaged_result_still_stands_for_its_event() -> void:
	var saved := _main_v7_save()
	var cohort_id := ""
	for id: String in saved.military_cohorts:
		if int(GameState.decode_values(saved.military_cohorts[id].fit)) > 0:
			cohort_id = id
			break
	assert_ne(cohort_id, "")
	var changes: Array[MenMove.OfCohort] = [MenMove.OfCohort.new(cohort_id, "fit", "dead", 1)]
	var request := {"kind": "transition", "changes": StateRecord.save_list(changes), "reason": "saved loss"}
	saved.military_events.damaged = GameState.encode_values({"request": request, "result": 42})
	saved.military_events.empty = GameState.encode_values({"request": [], "result": 42})
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	assert_true(_migrate().is_ok())
	var before := state.to_dict()
	assert_true(Roster.transition(repo, state, "damaged", changes, "saved loss").is_ok())
	assert_eq(state.to_dict(), before)
	assert_false(Roster.transition(repo, state, "empty", changes, "saved loss").is_ok())
	assert_eq(state.to_dict(), before)


## The unit `code` as a save from before source parts were kept: no source_parts key.
func _without_parts(s: GameState, code: String) -> void:
	var d := s.army_roster[code].to_dict()
	d.erase("source_parts")
	s.army_roster[code] = Unit.from_row(d)
