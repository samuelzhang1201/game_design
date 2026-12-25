extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
var repo: DataRepository
var state: GameState
var request: RecruitmentProject.Request
var town: String
var province: String
var officer: String

func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	SuiteData.open_country(repo)
	var realm := repo.resolve_realm("player_realm")
	var towns := repo.burgs.keys()
	towns.sort()
	for code: String in towns:
		if repo.burgs[code].kingdom_code == realm:
			town = code
			break
	province = repo.burgs[town].province_code
	state.army_roster.clear()
	state.regiments.clear()
	state.foes.clear()
	state.town_seat.clear()
	state.military_rosters.clear()
	state.military_cohorts.clear()
	state.military_events.clear()
	state.military_migration = null
	state.recruitment_projects.clear()
	state.battles.clear()
	var ids := repo.commissions.keys()
	ids.sort()
	for id: String in ids:
		if (state.characters[id] as Character).kingdom == realm \
				and Msg.is_ok(MilitaryCommanders.candidate_error(repo, state, id)) \
				and "infantry" in repo.commissions[id].arms:
			officer = id
			break
	state.metrics["treasury"] = 2000
	repo.balance["recruitment_eligible_permille"] = 1000
	state.world[MilitaryPopulation.path(province, "rural_population")] = 1000
	repo.arm_rules["infantry"].hire = SuiteData.filled(ArmRule.Hire.new(), {"commoner_gold": 2, "noble_gold": 10, "build_days": 2})
	request = RecruitmentProject.Request.of({"request_id": "test-paid-600", "mode": "new", "arm": "infantry", "total": 600,
		"source_province": province, "source_population_field": "rural_population", "assembly_town": town,
		"noble_permille": 50, "commander_id": officer})

func test_quote_and_paid_reservation_include_commander_without_free_supplies() -> void:
	var before := SaveLoad.state_hash(state)
	var quote := RecruitmentSystem.quote(repo, state, request)
	assert_eq(quote.error, Msg.ok())
	assert_eq(quote.gold, 1440)
	assert_eq(quote.composition.to_dict(), {"commoners": 570, "noble_troops": 29, "commander": 1})
	assert_eq(quote.quality["power_permille"], 1050)
	assert_eq(quote.quality["discipline_permille"], 1050)
	assert_gt(quote.food_per_month, 0)
	assert_eq(SaveLoad.state_hash(state), before, "a preview reserves nothing")
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(int(state.metrics["treasury"]), 560)
	assert_eq(Words.text(repo, state, state.world_log.back().reason), "paid personnel and equipment for a new regiment mustering at %s"
		% repo.burgs[request.assembly_town].label, "it has no name yet")
	assert_eq(MilitaryPopulation.available(repo, state, province, "rural_population"), 400)
	assert_eq(int(WorldLedger.value_of(repo, state, MilitaryPopulation.path(province, "rural_population"))), 1000)
	assert_eq(state.army_roster.size(), 0, "assembling people cannot be commanded or drawn as ready")
	assert_eq(MilitaryRoster.fit(state, quote.unit_code), 0)
	assert_eq(state.recruitment_projects.size(), 1)

func test_insufficient_gold_or_population_changes_nothing() -> void:
	state.metrics["treasury"] = 1439
	var before := SaveLoad.state_hash(state)
	var unaffordable := RecruitmentSystem.quote(repo, state, request)
	assert_false(Msg.is_ok(unaffordable.error))
	assert_eq(unaffordable.gold, 1440, "an unaffordable preview still explains the complete price")
	assert_eq(unaffordable.composition.commoners, 570)
	assert_false(RecruitmentSystem.recruit(repo, state, request).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)
	state.metrics["treasury"] = 2000
	state.world[MilitaryPopulation.path(province, "rural_population")] = 599
	before = SaveLoad.state_hash(state)
	assert_false(RecruitmentSystem.recruit(repo, state, request).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_replay_survives_json_and_changed_world_but_conflicting_payload_refuses() -> void:
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	state.metrics["treasury"] = 0
	var before := SaveLoad.state_hash(state)
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(SaveLoad.state_hash(state), before)
	request.total = 500
	assert_false(RecruitmentSystem.recruit(repo, state, request).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_two_effective_day_ends_pause_and_resume_without_catching_up() -> void:
	var code := _recruit(request)
	RecruitmentSystem.step_day(repo, state)
	assert_eq(MilitaryRoster.fit(state, code), 0)
	assert_eq(state.recruitment_projects[request.request_id].worked_days, 1)
	var before := SaveLoad.state_hash(state)
	RecruitmentSystem.step_day(repo, state)
	assert_eq(SaveLoad.state_hash(state), before)
	state.day += 1
	MapOwnership.set_owner(repo, state, province, repo.resolve_realm("raider_realm"), "fixture town lost")
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects[request.request_id].status, "paused")
	assert_eq(MilitaryRoster.fit(state, code), 0)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	MapOwnership.set_owner(repo, state, province, repo.resolve_realm("player_realm"), "fixture town regained")
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(MilitaryRoster.fit(state, code), 600)
	assert_eq(state.military_rosters[code]["commander_id"], officer)
	assert_eq(state.regiments[code].supplies, 0, "equipment purchase creates no grain")
	assert_eq(int(state.army_roster[code].infantry), 600)
	assert_eq(int(state.metrics["treasury"]), 560)
	before = SaveLoad.state_hash(state)
	RecruitmentSystem.step_day(repo, state)
	assert_eq(SaveLoad.state_hash(state), before)

func test_invalid_counts_commander_and_unfinished_journal_refuse_atomically() -> void:
	for patch: Dictionary in [{"total": 600.5}, {"noble_permille": 101}, {"commander_id": "you"},
		{"source_province": "unknown"}, {"assembly_town": "unknown"}, {"total": 1001}]:
		var bad := RecruitmentProject.Request.of(request.to_dict().merged(patch, true))
		var before := SaveLoad.state_hash(state)
		assert_false(RecruitmentSystem.recruit(repo, state, bad).is_ok(), str(patch))
		assert_eq(SaveLoad.state_hash(state), before)
	state.day_resolution = DayResolution.of_saved({"phase": "battles"})
	var before := SaveLoad.state_hash(state)
	assert_false(RecruitmentSystem.recruit(repo, state, request).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_reserved_officer_cannot_enlist_twice() -> void:
	RecruitmentSystem.recruit(repo, state, request)
	state.metrics["treasury"] = 2000
	var second: RecruitmentProject.Request = request.clone()
	second.request_id = "second"
	second.total = 100
	var before := SaveLoad.state_hash(state)
	assert_false(RecruitmentSystem.recruit(repo, state, second).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_action_order_replay_has_no_second_cost_drift_or_history() -> void:
	var actions := ActionSystem.new(repo)
	var req := ActionRequest.make("ARMY_RECRUIT", request.to_dict())
	assert_eq(actions.validate(req, state), Msg.ok())
	if not Msg.is_ok(actions.validate(req, state)): return
	var result := actions.execute(req, state)
	assert_true(result.ok, str(result.to_dict()))
	assert_eq(int(state.metrics["treasury"]), 560)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var before := SaveLoad.state_hash(state)
	assert_eq(actions.execute(req, state).to_dict(), result.to_dict())
	assert_eq(SaveLoad.state_hash(state), before)

func test_completed_calendar_days_finish_assembly_once_through_day_transaction() -> void:
	var code := _recruit(request)
	state.ai_hosts.clear()
	var engine := TickEngine.new(repo)
	var first := engine.resolve_day(state)
	assert_eq(first.status, "complete")
	assert_eq(MilitaryRoster.fit(state, code), 0)
	var second := engine.resolve_day(state)
	assert_eq(second.status, "complete")
	assert_eq(MilitaryRoster.fit(state, code), 600)
	assert_eq(int(state.metrics["treasury"]), 560)

## Pays for the levy; answers the regiment its people join.
func _recruit(form: RecruitmentProject.Request) -> String:
	assert_eq(RecruitmentSystem.recruit(repo, state, form).error, Msg.ok())
	return state.recruitment_projects[form.request_id].quote.unit_code

func _ready_unit(total := 400) -> String:
	request.total = total
	var code := _recruit(request)
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	return code

func _reinforcement(code: String, total := 100, share := 50) -> RecruitmentProject.Request:
	var req: RecruitmentProject.Request = request.clone()
	req.request_id = "reinforce"
	req.mode = "reinforce"
	req.unit_code = code
	req.total = total
	req.noble_permille = share
	return req

func test_reinforcements_fill_vacant_crews_then_purchase_only_needed_equipment() -> void:
	var code := _ready_unit()
	var commoners := "recruit:" + request.request_id + ":commoners"
	assert_true(MilitaryRoster.transition(repo, state, "loss-40", [MenMove.OfCohort.new(commoners, "fit", "dead", 40)], "fixture losses").is_ok())
	var req := _reinforcement(code)
	var offer := RecruitmentSystem.quote(repo, state, req)
	assert_eq(offer.error, Msg.ok())
	assert_eq(offer.equipment, 60, "40 vacant places need no replacement weapon")
	assert_eq(offer.gold, 224, "97 commoners plus 3 nobles; existing commander stays counted")
	assert_eq(RecruitmentSystem.recruit(repo, state, req).error, Msg.ok())
	var duplicate: RecruitmentProject.Request = req.clone()
	duplicate.request_id = "concurrent"
	var before := SaveLoad.state_hash(state)
	assert_false(RecruitmentSystem.recruit(repo, state, duplicate).is_ok())
	assert_eq(SaveLoad.state_hash(state), before)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(MilitaryRoster.living(state, code), 460)
	assert_eq(int(state.army_roster[code].infantry), 460)
	assert_eq(state.military_rosters[code]["commander_id"], officer)

func test_reinforcements_end_when_the_regiment_has_surrendered() -> void:
	var code := _ready_unit()
	assert_eq(RecruitmentSystem.recruit(repo, state, _reinforcement(code)).error, Msg.ok())
	Regiment.edit_of(state, code).tie.captured = true
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects["reinforce"].status, "ended")
	assert_eq(Msg.key_of(state.recruitment_projects["reinforce"].pause_reason), "order.refused.regiment_surrendered")

func test_reinforcements_pause_while_the_target_is_away_and_go_on_without_its_commander() -> void:
	var code := _ready_unit()
	var req := _reinforcement(code)
	assert_eq(RecruitmentSystem.recruit(repo, state, req).error, Msg.ok())
	Regiment.edit_of(state, code).order = ArmySystem.ORDER_MARCH
	Regiment.edit_of(state, code).camp_town = ""
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects["reinforce"].worked_days, 0)
	assert_eq(state.recruitment_projects["reinforce"].status, "paused")
	Regiment.edit_of(state, code).order = ArmySystem.ORDER_GARRISON
	Regiment.edit_of(state, code).camp_town = town
	var commander_cohort := String(state.military_rosters[code]["commander_cohort_id"])
	assert_true(MilitaryRoster.transition(repo, state, "officer-wound", [MenMove.OfCohort.new(commander_cohort, "fit", "wounded", 1)], "fixture commander wounded").is_ok())
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects["reinforce"].worked_days, 1, "the recruits muster on without the officer")
	assert_eq(state.recruitment_projects["reinforce"].status, "assembling")

func test_fleet_crews_assemble_at_real_water_and_can_receive_port_reinforcements() -> void:
	var ports := repo.burgs.keys()
	ports.sort()
	for burg: String in ports:
		if repo.burgs[burg].is_port \
				and ArmyGround.holds(repo, state, repo.resolve_realm("player_realm"), burg):
			town = burg
			break
	province = repo.burgs[town].province_code
	state.world[MilitaryPopulation.path(province, "urban_population")] = 1000
	repo.arm_rules["fleet"].hire = SuiteData.filled(ArmRule.Hire.new(), {"commoner_gold": 1, "noble_gold": 2, "equipment_gold": 3, "build_days": 2, "requires_port": true})
	var officers: Array = RecruitmentSystem.available_commanders(repo, state, "fleet")
	assert_false(officers.is_empty(), "authored reserves include naval commanders")
	if officers.is_empty(): return
	officer = String(officers[0])
	request.arm = "fleet"
	request.total = 200
	request.source_province = province
	request.assembly_town = town
	request.source_population_field = "urban_population"
	request.commander_id = officer
	var code := _recruit(request)
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(MilitaryRoster.fit(state, code), 200)
	assert_eq(int(state.army_roster[code].fleet), 2, "200 people are two ships, not 200 ships")
	var here := ArmyRoute.position_of(repo, state, state.army_roster[code])
	var afloat := false
	for cell: Dictionary in repo.cells.values():
		if MapTerrain.is_sea(cell) and Geometry2D.is_point_in_polygon(here, MapEconomy.cell_polygon(repo, cell)):
			afloat = true
			break
	assert_true(afloat, "new fleets must occupy an actual sea polygon, not the economic nearest-land fallback")
	var move := ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": here.x + 2.0, "y": here.y})
	assert_eq(ActionSystem.new(repo).validate_place(move, state), Msg.ok(), "a fleet can sail in the water beside its port")
	var reinforcement := _reinforcement(code, 100)
	assert_eq(RecruitmentSystem.recruit(repo, state, reinforcement).error, Msg.ok())
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(MilitaryRoster.fit(state, code), 300)
	assert_eq(int(state.army_roster[code].fleet), 3)

func test_reinforcement_equipment_capacity_does_not_replace_living_cap() -> void:
	repo.arms["infantry"].crew = 7
	var code := _ready_unit(399)
	var req := _reinforcement(code, 199)
	var before := SaveLoad.state_hash(state)
	var offer := RecruitmentSystem.quote(repo, state, req)
	assert_eq(offer.error, Msg.ok())
	assert_eq(offer.equipment, 29, "598 people use 602 equipment places; spare places are not people")
	assert_eq(SaveLoad.state_hash(state), before)

func test_paid_reinforcement_keeps_its_people_after_later_casualties_and_reports_actual_share() -> void:
	var code := _ready_unit(300)
	var req := _reinforcement(code, 300, 100)
	_recruit(req)
	assert_eq(state.recruitment_projects["reinforce"].quote.composition.to_dict(),
		{"commoners": 255, "noble_troops": 45, "commander": 0})
	var treasury := int(state.metrics["treasury"])
	var commoners := "recruit:" + request.request_id + ":commoners"
	assert_true(MilitaryRoster.transition(repo, state, "later-loss-270", [
		MenMove.OfCohort.new(commoners, "fit", "dead", 270)], "losses after the paid contract").is_ok())
	for day: int in 2:
		state.day += 1
		RecruitmentSystem.step_day(repo, state)
	var project := state.recruitment_projects["reinforce"]
	assert_eq(project.status, "complete", "later casualty drift cannot strand a valid paid contract")
	assert_eq(MilitaryRoster.living(state, code), 330)
	assert_eq(project.completion_composition[code].to_dict(),
		{"commoners": 270, "noble_troops": 59, "commander": 1}, "the completion records actual survivors, not its stale target")
	assert_false(Msg.is_blank(project.completion_reason))
	assert_eq(int(state.metrics["treasury"]), treasury)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var before := SaveLoad.state_hash(state)
	assert_eq(RecruitmentSystem.recruit(repo, state, req).error, Msg.ok())
	RecruitmentSystem.step_day(repo, state)
	assert_eq(SaveLoad.state_hash(state), before, "completion, money and surviving composition are idempotent")
	state.metrics["treasury"] = 1000
	var next := _reinforcement(code, 270, 100)
	next.request_id = "restore-share"
	var quote := RecruitmentSystem.quote(repo, state, next)
	assert_eq(quote.error, Msg.ok())
	assert_eq(quote.composition.to_dict(), {"commoners": 270, "noble_troops": 0, "commander": 0}, "next independent contract rechecks the actual survivors")
	assert_eq(quote.equipment, 0, "the empty places already have equipment")

func test_released_commander_is_civilian_and_reenlists_only_after_promise_and_new_payment() -> void:
	var realm := repo.resolve_realm("player_realm")
	var enemy := repo.resolve_realm("raider_realm")
	for code: String in ["captured_unit", "captor"]:
		state.army_roster[code] = Unit.from_row({"regiment_code": code, "kingdom_code": realm if code == "captured_unit" else enemy, "is_naval": "0"})
		state.regiments[code] = Regiment.new()
	var person: Character = state.characters[officer]
	var enlisted := MilitaryRoster.mobilize(repo, state, "old_service", [
		MilitaryCohort.of("old_officer", "captured_unit", province, "rural_population",
				"noble", 1, "active", person.family_name, officer),
		MilitaryCohort.of("old_troops", "captured_unit", province, "rural_population", "commoner", 59),
		MilitaryCohort.of("guards", "captor", province, "rural_population", "commoner", 10)], "Previous paid service")
	assert_true(enlisted.is_ok(), str(enlisted.error))
	state.military_rosters.captured_unit.commander_id = officer
	state.military_rosters.captured_unit.commander_cohort_id = "old_officer"
	var captured := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new("named", 0, {"captor": 1}, [
			MenMove.OfCohort.new("old_officer", "fit", "captured_current", 1),
			MenMove.OfCohort.new("old_troops", "fit", "captured_current", 59)], "Accepted surrender"))
	assert_true(captured.is_ok(), str(captured.error))
	var selections: Array = []
	for id: String in captured.batch_ids:
		var batch: PrisonerBatch = state.prisoner_batches[id]
		selections.append({"batch_id": id, "count": batch.held(), "named_ids": batch.named_ids})
	var proposal := {"id": "named_release", "kind": "release", "money": 0,
		"batches": selections, "parties": {"proposer": enemy, "payer": ""},
		"terms": {"no_fighting_until_day": state.absolute_day()}, "reason": "Released on a noncombat undertaking"}
	assert_true(PrisonerDisposition.propose(repo, state, proposal).is_ok())
	assert_true(PrisonerDisposition.respond(state, proposal.id, realm, true).is_ok())
	var old_opinion := person.opinion
	var settled := PrisonerDisposition.settle(repo, state, proposal.id)
	assert_true(settled.is_ok(), str(settled.error))
	assert_eq(state.prisoner_proposals["named_release"].result.released, 60)
	assert_eq(person.opinion, old_opinion, "Enemy release must not credit the player ruler")
	var enemy_ruler := DevelopmentSystem.ruler_of(repo, state, enemy)
	assert_not_null(enemy_ruler)
	assert_eq(int(RelationshipGraph.feeling(state, officer, enemy_ruler.id)), 2)
	assert_eq(state.military_rosters.captured_unit.commander_id, "")
	assert_eq(state.military_cohorts.old_officer.released, 1)
	assert_eq(MilitaryRoster.living(state, "captured_unit"), 0)
	assert_eq(MilitaryPopulation.restricted(state, province, "rural_population"), 60)
	assert_false(Msg.is_ok(RecruitmentSystem.quote(repo, state, request).error))
	var before := state.to_dict()
	assert_true(PrisonerDisposition.settle(repo, state, proposal.id).is_ok())
	assert_eq(state.to_dict(), before)
	state.day += 1
	assert_eq(MilitaryPopulation.restricted(state, province, "rural_population"), 0)
	var quote := RecruitmentSystem.quote(repo, state, request)
	assert_eq(quote.error, Msg.ok())
	var gold := int(state.metrics.treasury)
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(int(state.metrics.treasury), gold - quote.gold)
	assert_eq(state.military_cohorts.old_officer.released, 1)
	assert_eq(MilitaryRoster.living(state, "captured_unit"), 0)
	assert_eq(person.family_name, (state.characters[officer] as Character).family_name)

func test_all_arms_reserve_living_headroom_before_payment() -> void:
	for arm: String in ["infantry", "artillery", "fleet"]:
		before_each()
		state.metrics["treasury"] = 100000
		state.world[MilitaryPopulation.path(province, "rural_population")] = 10000
		repo.arms[arm].crew = 1
		repo.arm_rules[arm].hire = repo.arm_rules["infantry"].hire
		var choices := RecruitmentSystem.available_commanders(repo, state, arm)
		assert_false(choices.is_empty())
		if choices.is_empty(): continue
		if arm == "fleet":
			for burg: String in repo.burgs:
				if repo.burgs[burg].is_port and ArmyGround.holds(repo, state, repo.resolve_realm("player_realm"), burg):
					town = burg
					break
			province = repo.burgs[town].province_code
			state.world[MilitaryPopulation.path(province, "rural_population")] = 10000
		request.arm = arm
		request.commander_id = choices[0]
		request.source_province = province
		request.assembly_town = town
		# A stationary fixture permits the same contract test for naval crews.
		var code := _ready_unit(900)
		assert_false(code.is_empty())
		if code.is_empty(): continue
		var req := _reinforcement(code, 101)
		var before := SaveLoad.state_hash(state)
		var refused: Dictionary = RecruitmentSystem.recruit(repo, state, req).error
		assert_eq(Msg.key_of(refused), "order.refused.army_capacity_full", arm)
		assert_eq(int(refused["params"]["cap"]), 1000, arm)
		assert_eq(SaveLoad.state_hash(state), before)
		req.total = 100
		var gold := int(state.metrics.treasury)
		_recruit(req)
		assert_eq(state.recruitment_projects[req.request_id].quote.gold, 240, "95 commoners at2 +5 nobles at10; serving officer has no new fee")
		assert_eq(int(state.metrics.treasury), gold - 240)
		before = SaveLoad.state_hash(state)
		assert_eq(RecruitmentSystem.recruit(repo, state, req).error, Msg.ok())
		assert_eq(SaveLoad.state_hash(state), before)
		var extra: RecruitmentProject.Request = req.clone()
		extra.request_id = "extra"
		extra.total = 1
		assert_false(RecruitmentSystem.recruit(repo, state, extra).is_ok())
		assert_eq(SaveLoad.state_hash(state), before)

func test_new_overcap_request_refuses_with_limit_before_debit() -> void:
	for total: int in [1001, 2500]:
		request.total = total
		var before := SaveLoad.state_hash(state)
		var refused: Dictionary = RecruitmentSystem.recruit(repo, state, request).error
		assert_eq(Msg.key_of(refused), "order.refused.army_capacity_full")
		assert_eq(int(refused["params"]["cap"]), 1000)
		assert_eq(SaveLoad.state_hash(state), before)

func test_pending_new_unit_survives_real_save_load_and_migration() -> void:
	state = SuiteData.campaign(repo, 42)
	state.metrics.treasury = 1000000
	state.world[MilitaryPopulation.path(province, "rural_population")] = 100000
	request.commander_id = RecruitmentSystem.available_commanders(repo, state, "infantry")[0]
	var code := _recruit(request)
	var path := "user://pending_new_living_cap.json"
	assert_true(SaveLoad.save_game(state, path))
	state = SaveLoad.load_game(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var before := SaveLoad.state_hash(state)
	var migrated := MilitaryBootstrap.migrate(repo, state)
	assert_true(migrated.is_ok(), str(migrated.error))
	if not migrated.is_ok(): return
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(SaveLoad.state_hash(state), before, "loading never re-enlists, pays or activates the pending new unit")
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	assert_eq(state.recruitment_projects[request.request_id].status, "complete")
	assert_eq(MilitaryRoster.fit(state, code), 600)

func test_legacy_paid_new_fleet_is_partitioned_and_completes_once() -> void:
	state = SuiteData.campaign(repo, 42)
	state.metrics.treasury = 1000000
	for burg: String in repo.burgs:
		if repo.burgs[burg].is_port and ArmyGround.holds(repo, state, repo.resolve_realm("player_realm"), burg):
			town = burg
			break
	province = String(repo.burgs[town].province_code)
	state.world[MilitaryPopulation.path(province, "urban_population")] = 100000
	repo.arm_rules["fleet"].hire = SuiteData.filled(ArmRule.Hire.new(), {"commoner_gold": 1, "noble_gold": 2, "commander_gold": 11, "equipment_gold": 3, "build_days": 2, "requires_port": true})
	request.request_id = "legacy-new-fleet"
	request.arm = "fleet"
	request.total = 2500
	request.source_province = province
	request.source_population_field = "urban_population"
	request.assembly_town = town
	request.commander_id = RecruitmentSystem.available_commanders(repo, state, "fleet")[0]
	# Reproduce an already-paid historical fleet contract, then restore today's cap.
	repo.balance.army_living_cap_men = 3000
	var unit := _recruit(request)
	repo.balance.army_living_cap_men = 1000
	assert_eq(state.recruitment_projects[request.request_id].quote.gold, 2711, "2375 commoners +125 nobles×2 +25 ships×3 +11 officer fee")
	var gold := int(state.metrics.treasury)
	var residents := state.world.duplicate(true)
	MilitaryMigration.edit_of(state).living_cap_version = 0
	MilitaryMigration.edit_of(state).organization_pending = true
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	state.day_resolution = DayResolution.begin(state.day, false, state.absolute_day(), int(repo.bal("battle_substeps")))
	var frozen := SaveLoad.state_hash(state)
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.RUNNING)
	assert_eq(SaveLoad.state_hash(state), frozen, "a frozen day never partitions its future units early")
	state.day_resolution = null
	var conflict := GameState.from_dict(state.to_dict())
	conflict.military_rosters[unit + ":living:v2:01"] = UnitRoster.from_dict({"commander_id": "", "cohort_ids": []})
	var conflict_hash := SaveLoad.state_hash(conflict)
	var refused := MilitaryReorganization.reconcile(repo, conflict)
	assert_eq(refused.status, Progress.FAILED)
	assert_true(Msg.key_of(refused.error).ends_with("already_exists"))
	assert_eq(SaveLoad.state_hash(conflict), conflict_hash, "failed future-unit allocation publishes no reservations or payment changes")
	var migrated := MilitaryBootstrap.migrate(repo, state)
	assert_true(migrated.is_ok(), str(migrated.error))
	if not migrated.is_ok(): return
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	var project := state.recruitment_projects[request.request_id]
	var codes := project.units()
	assert_eq(codes.size(), 4)
	for code: String in codes:
		assert_eq(MilitaryRoster.assigned_living(state, code), 625)
		assert_false(state.army_roster.has(code), "reserved new detachments are not deployed before completion")
	var reserved := SaveLoad.state_hash(state)
	var saved := state.to_dict()
	saved["recruitment_projects"][request.request_id].erase("equipment_by_unit")
	var missing_gear := GameState.from_dict(saved)
	var missing_hash := SaveLoad.state_hash(missing_gear)
	assert_false(MilitaryBootstrap.migrate(repo, missing_gear).is_ok(), "split paid reservations must not load without their equipment allocation")
	assert_eq(SaveLoad.state_hash(missing_gear), missing_hash, "missing gear cannot publish a partial migration")
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_true(MilitaryBootstrap.migrate(repo, state).is_ok())
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	assert_eq(SaveLoad.state_hash(state), reserved, "allocated future-unit reservations reload without a second split")
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	project = state.recruitment_projects[request.request_id]
	assert_eq(project.status, "complete", str(project.pause_reason))
	var parts: Array = codes.map(func(code: String) -> String: return state.army_roster[code].label)
	assert_eq(parts.map(func(name: String) -> String: return name.get_slice(" ", name.get_slice_count(" ") - 1)),
		["I", "II", "III", "IV"], "the parts of one levy are told apart: %s" % [parts])
	var people := 0
	var ships := 0
	var officers := 0
	var equipment: Array = []
	var source_parts := 0
	for code: String in codes:
		people += MilitaryRoster.fit(state, code)
		ships += (state.army_roster[code].fleet if state.army_roster.has(code) else 0)
		equipment.append((state.army_roster[code].fleet if state.army_roster.has(code) else 0))
		for part: Unit.Part in (state.army_roster[code].source_parts if state.army_roster.has(code) else []):
			assert_eq(part.regiment_code, "recruit:" + request.request_id)
			source_parts += int(part.equipment_count)
		assert_eq(int(state.regiments[code].supplies if state.regiments.has(code) else -1), 0)
		assert_false(MapEconomy.contains_land(repo, ArmyRoute.position_of(repo, state, state.army_roster[code])))
		if state.military_rosters[code].commander_id != "": officers += 1
	assert_eq(people, 2500)
	assert_eq(ships, 25)
	assert_eq(equipment, [7, 6, 6, 6], "whole ships use larger-remainder priority; no fractional or invented vessel")
	assert_eq(source_parts, 25)
	assert_eq(officers, 1)
	assert_eq(int(state.metrics.treasury), gold)
	assert_eq(state.world, residents)
	assert_eq(project.payment.delta, -2711.0)
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var before := SaveLoad.state_hash(state)
	RecruitmentSystem.step_day(repo, state)
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	assert_eq(SaveLoad.state_hash(state), before)

func test_pending_new_save_requires_the_original_paid_contract_and_unique_cohorts() -> void:
	state = SuiteData.campaign(repo, 42)
	state.metrics.treasury = 1000000
	state.world[MilitaryPopulation.path(province, "rural_population")] = 100000
	request.commander_id = RecruitmentSystem.available_commanders(repo, state, "infantry")[0]
	assert_eq(RecruitmentSystem.recruit(repo, state, request).error, Msg.ok())
	var original := state.to_dict()
	var code := state.recruitment_projects[request.request_id].quote.unit_code
	for patch: Dictionary in [{"quote": {}}, {"request": {}}, {"cohort_ids": ["missing"]}, {"worked_days": -1},
		{"equipment_by_unit": {code: {"infantry": 601}}}, {"equipment_by_unit": {}}]:
		var saved := original.duplicate(true)
		saved["recruitment_projects"][request.request_id].merge(patch, true)
		state = GameState.from_dict(saved)
		var before := SaveLoad.state_hash(state)
		assert_false(MilitaryBootstrap.migrate(repo, state).is_ok(), str(patch))
		assert_eq(SaveLoad.state_hash(state), before)

func test_a_regiment_the_crown_recruits_is_the_kings_for_good() -> void:
	var code := _ready_unit()
	assert_ne(code, "")
	var entry: Regiment = state.regiments[code]
	assert_eq(String(entry.house_service.house), MapManors.crown(state))
	assert_true(bool(entry.house_service.crown_raised))
	assert_true(HouseLevies.is_kings(repo, state, code))
	HouseLevies.settle_owners(repo, state)
	assert_eq(HouseLevies.house_of(repo, state, code), MapManors.crown(state))

func test_a_regiment_the_crown_recruits_in_a_houses_province_is_the_kings() -> void:
	var realm := repo.resolve_realm("player_realm")
	var harrow := HouseContract.provinces_of(repo, state, "Harrow")
	var towns := repo.burgs.keys()
	towns.sort()
	town = ""
	for code: String in towns:
		if repo.burgs[code].kingdom_code == realm and repo.burgs[code].province_code in harrow:
			town = code
			break
	assert_ne(town, "")
	province = repo.burgs[town].province_code
	assert_eq(MapManors.controller_of(repo, state, province), "Harrow")
	state.world[MilitaryPopulation.path(province, "rural_population")] = 1000
	request.source_province = province
	request.assembly_town = town
	var code := _ready_unit()
	assert_ne(code, "")
	assert_eq(HouseLevies.house_of(repo, state, code), MapManors.crown(state))
	HouseLevies.settle_owners(repo, state)
	assert_eq(HouseLevies.house_of(repo, state, code), MapManors.crown(state))
	assert_true(HouseLevies.is_kings(repo, state, code))

# ---- recruiting in a house's province (ECONOMY_SYSTEM.md §5.1) ----

## Points the request at a province of the realm that a house controls, with
## the assembly town the crown holds there; returns the house, "" when none.
func _house_province() -> String:
	var realm := repo.resolve_realm("player_realm")
	for code: String in repo.burgs:
		var holder := MapManors.controller_of(repo, state, repo.burgs[code].province_code)
		if repo.burgs[code].kingdom_code == realm and holder != "" and holder != MapManors.crown(state) \
				and state.houses.has(holder) and ArmyGround.holds(repo, state, realm, code):
			province = repo.burgs[code].province_code
			town = code
			request.source_province = province
			request.assembly_town = town
			state.world[MilitaryPopulation.path(province, "rural_population")] = 1000
			return holder
	return ""

func _regard_to(family: String, regard: int) -> void:
	HouseBook.edit_of(state, family).memory = 0
	HouseBook.edit_of(state, family).memory = regard - HouseContract.regard(repo, state, family)

func test_recruiting_in_a_houses_province_needs_its_regard_at_0() -> void:
	var family := _house_province()
	assert_ne(family, "", "a house province with a town the crown holds")
	_regard_to(family, -1)
	var refused := RecruitmentSystem.quote(repo, state, request)
	assert_eq(Msg.key_of(refused.error), "order.refused.recruit_house_regard")
	_regard_to(family, 0)
	assert_eq(RecruitmentSystem.quote(repo, state, request).error, Msg.ok())

func test_recruiting_in_a_crown_province_is_as_before() -> void:
	assert_ne(MapManors.controller_of(repo, state, province), "", "a controlled province")
	var held := MapManors.controller_of(repo, state, province)
	for cell: int in MapManors.manors_of_province(repo, province, state):
		MapManors.set_owner(repo, state, cell, MapManors.crown(state), Msg.make("manor.reason.test"))
	assert_eq(MapManors.controller_of(repo, state, province), MapManors.crown(state), held)
	assert_eq(RecruitmentSystem.quote(repo, state, request).error, Msg.ok())

## The name a new levy of `total` from the same town takes, under an officer of its own.
func _named(id: String, total: int) -> String:
	var form: RecruitmentProject.Request = request.clone()
	form.request_id = id
	form.total = total
	var busy: Array = state.recruitment_projects.values().map(func(p: RecruitmentProject) -> String: return p.request.commander_id)
	var ids := repo.commissions.keys()
	ids.sort()
	for other: String in ids:
		if not other in busy and (state.characters[other] as Character).kingdom == repo.resolve_realm("player_realm") \
				and Msg.is_ok(MilitaryCommanders.candidate_error(repo, state, other)) and "infantry" in repo.commissions[other].arms:
			form.commander_id = other
			break
	var code := _recruit(form)
	RecruitmentSystem.step_day(repo, state)
	state.day += 1
	RecruitmentSystem.step_day(repo, state)
	return state.army_roster[code].label

func test_regiments_raised_in_one_town_have_names_of_their_own() -> void:
	state.metrics["treasury"] = 20000
	var name := repo.burgs[town].label + " " + repo.arms["infantry"].label
	assert_eq(_named("first", 100), name)
	assert_eq(_named("second", 100), "2nd " + name)
	assert_eq(_named("third", 100), "3rd " + name)

## A levy too large for one regiment is numbered in parts, which hold the name for the next levy;
## a name nobody bears is free again.
func test_a_name_borne_by_the_parts_of_a_regiment_is_taken() -> void:
	var roster: Dictionary[String, Unit] = {}
	for label: String in ["Ash Horse I", "Ash Horse II", "2nd Ash Horse", "Ash Horse Guard", "2nd Elm Foot"]:
		roster[label] = Unit.from_row({"regiment_code": label, "label": label})
	assert_eq(ArmySplit.free_label(roster, "Ash Horse"), "3rd Ash Horse")
	assert_eq(ArmySplit.free_label(roster, "Elm Foot"), "Elm Foot", "the first of them is gone")
	assert_eq([2, 3, 4, 11, 12, 13, 21, 22].map(ArmySplit.ordinal),
		["2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd"])
