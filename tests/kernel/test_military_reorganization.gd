extends "res://tests/kernel/military_reorganization_fixture.gd"

func test_v1_complete_splits_living_not_equipment_and_anchors_history() -> void:
	state.military_cohorts.common.civilian_promises = [{"count": 12, "until_day": 99, "reason": "saved release"}]
	var history := StateRecord.save_table(state.military_events)
	var world := state.world.duplicate(true)
	var metrics := state.metrics.duplicate(true)
	var rng_state := state.rng.to_dict()
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children, [original, original + ":living:v2:1"])
	if children.size() != 2: return
	assert_eq(state.military_migration.living_cap_version, 2)
	assert_eq(state.military_migration.unit_mapping, {"historical": [original]})
	assert_eq(Roster.living(state, children[0]), 501)
	assert_eq(Roster.living(state, children[1]), 500)
	assert_eq(Roster.fit(state, children[0]), 1)
	assert_eq(Roster.fit(state, children[1]), 0)
	assert_eq(state.military_cohorts.officer.unit_code, original)
	assert_eq(state.military_rosters[children[1]].commander_id, "")
	assert_eq(state.military_cohorts.common.captured_current, 77)
	assert_eq(state.military_cohorts.common.dead, 31)
	assert_eq(state.military_cohorts.common.released, 12)
	assert_eq(state.military_cohorts.common.civilian_promises.size(), 1)
	var initial := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		initial += int(cohort.initial)
		if cohort.id != "common":
			assert_eq(int(cohort.captured_current) + int(cohort.dead) + int(cohort.released), 0)
	assert_eq(initial, 1121)
	for i: int in children.size():
		assert_eq(state.regiments[children[i]].supplies, 51 if i == 0 else 50)
		assert_eq(state.unit_prize_gold[children[i]], 51 if i == 0 else 50)
	assert_eq(StateRecord.save_table(state.military_events), history)
	assert_eq(state.world, world)
	assert_eq(state.metrics, metrics)
	assert_eq(state.rng.to_dict(), rng_state)
	var hash_before := SaveLoad.state_hash(state)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(SaveLoad.state_hash(state), hash_before)
	assert_true(MilitaryBootstrap.migrate(repo, state).is_ok())
	assert_eq(SaveLoad.state_hash(state), hash_before)

func test_the_parts_of_a_split_regiment_are_numbered() -> void:
	state.military_cohorts.common.wounded = 2499
	state.military_cohorts.common.initial = 2499 + 120
	var name := String(state.army_roster[original].label)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children.map(func(code: String) -> String: return state.army_roster[code].label),
		[name + " I", name + " II", name + " III", name + " IV"])
	var hash_before := SaveLoad.state_hash(state)
	MilitaryReorganization.ensure_part_labels(state)
	assert_eq(SaveLoad.state_hash(state), hash_before, "a load numbers nothing twice")
	# a save from before the numbers, in which one part has been lost since
	for code: String in children: state.army_roster[code].label = name
	state.army_roster.erase(children[1])
	MilitaryReorganization.ensure_part_labels(state)
	assert_eq([0, 2, 3].map(func(i: int) -> String: return state.army_roster[children[i]].label),
		[name + " I", name + " III", name + " IV"])

func test_a_new_campaign_has_no_two_regiments_of_one_name_in_a_realm() -> void:
	var campaign := SuiteData.campaign(repo, 42)
	var seen := {}
	for row: Dictionary in campaign.army_roster.values():
		var name := "%s|%s" % [row.kingdom_code, row.label]
		assert_false(seen.has(name), name)
		seen[name] = true

func test_captives_do_not_consume_living_cap() -> void:
	state.military_cohorts.common.wounded = 999
	state.military_cohorts.common.initial -= 1
	var cohorts := StateRecord.save_table(state.military_cohorts)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.army_roster.size(), 1)
	assert_eq(StateRecord.save_table(state.military_cohorts), cohorts)

func test_recursive_2500_and_2001_have_binary_path_ids() -> void:
	for example: Array in [[2500, [625, 625, 625, 625], ["", "01", "10", "11"]], [2001, [501, 500, 1000], ["", "01", "1"]]]:
		before_each()
		state.military_cohorts.common.wounded = example[0] - 1
		state.military_cohorts.common.initial = example[0] - 1 + 120
		assert_eq(_reconcile().status, Progress.COMPLETE)
		var children := _children()
		assert_eq(children.size(), example[1].size())
		for i: int in children.size():
			assert_eq(Roster.living(state, children[i]), example[1][i])
			assert_eq(children[i], original if i == 0 else original + ":living:v2:" + example[2][i])

func test_frozen_day_or_round_is_byte_unchanged_then_completes() -> void:
	for day: bool in [true, false]:
		before_each()
		state.military_migration.organization_pending = true
		if day: state.day_resolution = DayResolution.of_saved({"phase": "battles", "battle_index": 1})
		else: state.battles = [Battle.from_dict({"id": 1, "att": [original], "def": [], "pending_round": {"att": [original], "roll": 99}})]
		var before := SaveLoad.state_hash(state)
		assert_eq(_reconcile().status, Progress.RUNNING)
		assert_eq(SaveLoad.state_hash(state), before)
		state.day_resolution = null
		state.battles.clear()
		assert_eq(_reconcile().status, Progress.COMPLETE)

func test_id_and_cohort_collision_and_bad_origin_are_atomic() -> void:
	for kind: String in ["unit", "cohort", "origin", "camp", "cap"]:
		before_each()
		match kind:
			"unit": state.army_roster[original + ":living:v2:1"] = state.army_roster[original].duplicate(true)
			"cohort": state.military_cohorts["common:living:v2:1"] = state.military_cohorts.common.clone()
			"origin": state.military_cohorts.common.source_province = "unknown"
			"camp": repo.balance.army_slot_max_rings = 0
			"cap": repo.balance.army_living_cap_men = 0
		var before := SaveLoad.state_hash(state)
		assert_eq(_reconcile().status, Progress.FAILED, kind)
		assert_eq(SaveLoad.state_hash(state), before, kind)

func test_live_intent_and_sighting_stay_on_original_laws_and_host_expand() -> void:
	state.scout_log = {original: {"contact": 7}}
	state.sightings = {"old": Sighting.from_dict({"unit": original, "x_m": 99})}
	state.war_drafts = {original: WarDraft.march(repo, Vector2.ZERO)}
	Regiment.edit_of(state, original).tie.charge = Regiment.Charge.new()
	Regiment.edit_of(state, original).carry_order_id = 88
	Regiment.edit_of(state, original).dest_x_m = 123
	Regiment.edit_of(state, original).dest_y_m = 456
	state.ai_hosts = {"host": HostMind.from_dict({"unit_codes": [original]})}
	state.law_in_force = {"unit:" + original: LawsHeld.new({"test": LawVersion.new("on", 4)})}
	var courier := {"id": 99, "target": original, "orders": [{"action_code": "ARMY_MARCH", "regiment": original}], "recipient_queue": []}
	state.couriers = [courier.duplicate(true)]
	var sightings := StateRecord.save_table(state.sightings)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	var child: String = children[1]
	assert_eq(state.ai_hosts.host.extra.unit_codes, children)
	assert_true(LawsHeld.at(state, "unit:" + child, "test").same_as(LawsHeld.at(state, "unit:" + original, "test")))
	assert_false(state.scout_log.has(child))
	assert_false(state.war_drafts.has(child))
	assert_false(state.regiments[child].tie.charge != null)
	assert_eq(state.regiments[original].carry_order_id, 88)
	assert_false(state.regiments[child].holds("carry_order_id"), "a received supply-load receipt stays singular")
	assert_false(state.regiments[child].holds("dest_x_m"))
	assert_eq(state.couriers, [courier])
	assert_eq(StateRecord.save_table(state.sightings), sightings)

func test_two_small_units_are_not_consolidated_and_wounded_only_is_valid() -> void:
	state.military_cohorts.common.wounded = 399
	state.military_cohorts.common.initial -= 601
	var unit: Dictionary = state.army_roster[original].duplicate(true)
	unit.regiment_code = "second"
	state.army_roster.second = unit
	state.military_rosters.second = UnitRoster.from_dict({"commander_id": "", "cohort_ids": ["second"]})
	var cohort := state.military_cohorts.common.clone()
	cohort.id = "second"
	cohort.unit_code = "second"
	cohort.initial = 400
	cohort.wounded = 400
	cohort.captured_current = 0
	cohort.dead = 0
	cohort.released = 0
	state.military_cohorts.second = cohort
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.army_roster.size(), 2)
	assert_eq(Roster.living(state, original), 400)
	assert_eq(Roster.living(state, "second"), 400)
	assert_eq(Roster.fit(state, "second"), 0)

func test_one_ship_larger_than_cap_keeps_water_point_and_empty_fleet_child() -> void:
	state.army_roster[original].cavalry = "0"
	state.army_roster[original].fleet = "1"
	state.army_roster[original].is_naval = "1"
	state.army_roster[original].source_parts[0].arm = "fleet"
	state.army_roster[original].source_parts[0].equipment_count = 1
	state.army_roster[original].source_parts[0].crew_per_element = int(repo.world_row("military", "unit_types", "fleet").crew)
	var at := Vector2i.ZERO
	for cell: Dictionary in repo.cells.values():
		if MapTerrain.is_sea(cell):
			at = ArmyRoute.pack_to_metres(repo, MapTerrain.cell_center(repo, cell))
			break
	Regiment.edit_of(state, original).x_m = at.x
	Regiment.edit_of(state, original).y_m = at.y
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	var child: String = children[1]
	assert_eq(int(state.army_roster[original].fleet), 1)
	assert_eq(int(state.army_roster[child].fleet), 0)
	assert_eq(MapRegiments.regiment_arm(repo, state.army_roster[child]), "fleet")
	assert_eq(state.army_roster[child].source_parts, [])
	assert_eq(state.regiments[child].x_m, at.x)
	assert_eq(state.regiments[child].y_m, at.y)
	assert_eq(Roster.personnel_capacity(repo, state.army_roster[child]), 0)
	assert_eq(ArmyPower.power_of_arms(repo, state.army_roster[child], 500, 100, 100, "steady", "plains", ""), 0)
	assert_true(ArmySplit.saved_sources(repo, state.army_roster[child]).is_ok())

func test_completed_frozen_day_migrates_at_its_first_empty_boundary() -> void:
	state.prisoner_batches.clear()
	state.military_cohorts.common.captured_current = 0
	state.military_cohorts.common.initial -= 77
	state.day_resolution = DayResolution.begin(state.day, false, state.absolute_day())
	state.day_resolution.phase_cursor = DayResolution.PHASES.size() - 1
	state.day_resolution.phase = "COMPLETE"
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var rng_before := state.rng.to_dict()
	for candidate: GameState in [state, restored]:
		assert_eq(MilitaryReorganization.reconcile(repo, candidate).status, Progress.RUNNING)
		assert_eq(TickEngine.new(repo).resolve_day(candidate).status, "complete")
		assert_null(candidate.day_resolution)
		assert_eq(int(candidate.military_migration.get("living_cap_version", 0)), 2, "Do not wait for another day call")
	assert_eq(SaveLoad.state_hash(state), SaveLoad.state_hash(restored))
	assert_eq(state.rng.to_dict(), rng_before)

func test_custody_proposal_and_release_still_resolve_original_cohort() -> void:
	var realm: String = state.army_roster[original].kingdom_code
	var batch := PrisonerBatch.taken("before", state.military_cohorts["common"], realm, original, 77, 0, 0, "taken")
	state.prisoner_batches = {batch.id: batch}
	state.prisoner_proposals["old"] = PrisonerProposal.new()
	state.prisoner_proposals["old"].frozen.batches[batch.id] = batch.clone()
	var batches := StateRecord.save_table(state.prisoner_batches)
	var proposals := StateRecord.save_table(state.prisoner_proposals)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(StateRecord.save_table(state.prisoner_batches), batches)
	assert_eq(StateRecord.save_table(state.prisoner_proposals), proposals)
	var all := PrisonerBatch.Selection.new()
	all.batch_id = batch.id
	all.count = 77
	var release := PrisonerSystem.release(repo, state, "release", [all], "Saved captives released")
	assert_true(release.is_ok(), str(release.error))
	assert_eq(state.military_cohorts.common.captured_current, 0)
	assert_eq(state.military_cohorts.common.released, 89)
	var before := SaveLoad.state_hash(state)
	assert_true(PrisonerSystem.release(repo, state, "release", [all], "Saved captives released").is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_paid_legacy_assembly_completes_once_after_json_and_split() -> void:
	var row: Dictionary = state.army_roster[original]
	var realm: String = row.kingdom_code
	var town: String = repo.kingdoms[realm].capital_burg
	var origin: String = repo.burgs[town].province_code
	var at := ArmyGround.town_point_m(repo, town)
	repo.world_table("military", "unit_types").cavalry.crew = "2"
	row.cavalry = "599"
	row.source_parts = [{"regiment_code": "saved_source", "province_code": origin, "arm": "cavalry", "equipment_count": 599, "crew_per_element": 2}]
	ArmySplit.put(repo, row, at)
	row.camp_town = town
	Regiment.edit_of(state, original).x_m = at.x
	Regiment.edit_of(state, original).y_m = at.y
	Regiment.edit_of(state, original).camp_town = town
	Regiment.edit_of(state, original).order = ArmySystem.ORDER_GARRISON
	state.military_cohorts.common.fit = 1197
	state.military_cohorts.common.wounded = 0
	state.military_cohorts.common.captured_current = 0
	state.military_cohorts.common.dead = 0
	state.military_cohorts.common.released = 0
	state.military_cohorts.common.initial = 1197
	for cohort: MilitaryCohort in state.military_cohorts.values(): cohort.source_province = origin
	state.metrics.treasury = 1_000_000
	state.world[MilitaryPopulation.path(origin, "rural_population")] = 100_000
	repo.balance.army_living_cap_men = 1800
	repo.balance.recruitment_eligible_permille = 1000
	repo.recruitment.cavalry = {"commoner_gold": "2", "noble_gold": "10", "commander_gold": "0", "equipment_gold_per_element": "3", "build_days": "2", "requires_port": "0"}
	var request := RecruitmentProject.Request.of({"request_id": "legacy-paid", "mode": "reinforce", "unit_code": original, "total": 2,
		"noble_permille": 0, "source_province": origin, "source_population_field": "rural_population",
		"assembly_town": town, "commander_id": state.military_rosters[original].commander_id})
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	var gold := state.recruitment_projects["legacy-paid"].quote.gold
	repo.balance.army_living_cap_men = 1000
	state.military_migration.organization_pending = true
	var chest: float = state.metrics.treasury
	var residents := state.world.duplicate(true)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children.size(), 2)
	if children.size() != 2: return
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects["legacy-paid"].status, "complete", str(state.recruitment_projects["legacy-paid"].pause_reason))
	assert_eq(state.recruitment_projects["legacy-paid"].payment.delta, float(-gold))
	assert_eq(Roster.living(state, children[0]), 600)
	assert_eq(Roster.living(state, children[1]), 600)
	assert_eq(int(state.army_roster[children[0]].cavalry) + int(state.army_roster[children[1]].cavalry), 600)
	assert_eq(state.metrics.treasury, chest)
	assert_eq(state.world, residents)
	var before := SaveLoad.state_hash(state)
	RecruitmentSystem.step_day(repo, state)
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(SaveLoad.state_hash(state), before)
	assert_true(MilitaryBootstrap.migrate(repo, state).is_ok())

func test_anonymous_fit_precedes_wounds_across_sorted_origins() -> void:
	state.military_cohorts.common.wounded = 500
	state.military_cohorts.common.initial -= 500
	_add("later", 500, 0)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	assert_eq(Roster.fit(state, children[0]), 501)
	assert_eq(Roster.fit(state, children[1]), 0)

func test_wounded_named_officer_and_named_captive_keep_single_original_id() -> void:
	state.military_cohorts.officer.fit = 0
	state.military_cohorts.officer.wounded = 1
	state.military_rosters[original].commander_id = ""
	state.military_rosters[original].commander_cohort_id = ""
	var serving: String = state.military_cohorts.officer.person_id
	var people := repo.commanders.keys()
	people.sort()
	for person: String in people:
		if person != serving:
			_add("named-captive", 0, 0, 1, 0, 0, person, state.characters[person].family_name)
			break
	assert_true(state.military_cohorts.has("named-captive"))
	var captive: Dictionary = state.military_cohorts["named-captive"].to_dict()
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.military_cohorts["named-captive"].to_dict(), captive)
	assert_eq(state.military_cohorts.officer.unit_code, original)
	assert_eq(state.military_migration.living_cohort_mapping.officer, ["officer"])
	assert_eq(state.military_migration.living_cohort_mapping["named-captive"], ["named-captive"])
	var unique: Dictionary = {}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.has_person():
			assert_false(unique.has(cohort.person_id))
			unique[cohort.person_id] = true
	assert_eq(unique.size(), 2)

func test_exact_wounded_cap_has_no_split_and_no_fit_models() -> void:
	state.military_cohorts.officer.fit = 0
	state.military_cohorts.officer.wounded = 1
	state.military_rosters[original].commander_id = ""
	state.military_rosters[original].commander_cohort_id = ""
	state.military_cohorts.common.wounded = 999
	state.military_cohorts.common.initial -= 1
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.army_roster.size(), 1)
	assert_eq(Roster.living(state, original), 1000)
	assert_eq(Roster.fit(state, original), 0)

func test_running_supply_debt_is_partitioned_once() -> void:
	Regiment.edit_of(state, original).march.run_supply_rem = 9999
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var debts: Array = []
	for child: String in _children():
		debts.append(state.regiments[child].march.run_supply_rem)
	assert_eq(debts, [5004, 4995], "501:500 living shares conserve the original 9999 debt")

func test_reenlisted_named_person_keeps_released_history() -> void:
	var person: String = state.military_cohorts.officer.person_id
	_add("released-officer", 0, 0, 0, 0, 1, person, state.characters[person].family_name)
	var history: Dictionary = state.military_cohorts["released-officer"].to_dict()
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.military_cohorts["released-officer"].to_dict(), history)
	assert_eq(state.military_cohorts.officer.unit_code, original)
	assert_true(MilitaryBootstrap.migrate(repo, state).is_ok())
