extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")

func _holder(state: GameState) -> String:
	var codes := state.regiments.keys()
	codes.sort()
	var holder := String(codes[0])
	state.law_in_force["unit:" + holder] = LawsHeld.new()
	return holder

func test_terms_load_with_integer_opinion_and_reasons() -> void:
	var repo := SuiteData.repo()
	assert_true("prisoner_terms" in repo, "repository loads disposition terms")
	if not "prisoner_terms" in repo:
		return
	var terms: Dictionary = repo.get("prisoner_terms")
	assert_eq(terms.keys(), ["ransom", "exchange", "release"])
	for kind: String in terms:
		assert_typeof(terms[kind].family_opinion, TYPE_INT)
		assert_eq(terms[kind].family_opinion, 2 if kind == "release" else 1)
		assert_ne(String(terms[kind].reason), "")
		assert_ne(String(terms[kind].label), "")

func test_share_reads_received_default_then_delivery_not_decree() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 521)
	var holder := _holder(state)
	state.law_decree["ransom_captor_share"] = LawDecree.new("900", 12)
	assert_eq(PrisonerDisposition.prisoner_share(repo, state, holder).permille, 300)
	LawsHeld.follow(state, "unit:" + holder, "ransom_captor_share", LawVersion.new("400", 13))
	assert_eq(PrisonerDisposition.prisoner_share(repo, state, holder).permille, 400)

func test_foreign_share_uses_foreign_received_law() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 522)
	var holder := String(state.foes.keys()[0])
	Regiment.edit_of(state, holder).received_laws["ransom_captor_share"] = LawVersion.new("600", 3)
	assert_eq(PrisonerDisposition.prisoner_share(repo, state, holder).permille, 600)

func test_invalid_share_row_and_received_value_refuse() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 523)
	var holder := _holder(state)
	for value: String in ["-1", "1001", "abc", "30.5"]:
		LawsHeld.follow(state, "unit:" + holder, "ransom_captor_share", LawVersion.new(value, 99))
		assert_false(PrisonerDisposition.prisoner_share(repo, state, holder).is_ok())
	repo.laws["ransom_captor_share"].kind = LawRule.CHOICE
	assert_false(PrisonerDisposition.prisoner_share(repo, state, holder).is_ok())
	repo.laws.erase("ransom_captor_share")
	assert_false(PrisonerDisposition.prisoner_share(repo, state, holder).is_ok())

func _nobles(holder: String, count: int, battle_id := -1) -> PrisonerBatch:
	var batch := PrisonerBatch.new()
	batch.holder_code = holder
	batch.nobles = count
	batch.battle_id = battle_id
	return batch

func test_ransom_requires_nobles_and_received_permission() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 524)
	var holder := _holder(state)
	var batch := _nobles(holder, 10, 525)
	state.law_decree["ransom"] = LawDecree.new("execute", 8)
	assert_eq(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom"), Msg.ok())
	LawsHeld.follow(state, "unit:" + holder, "ransom", LawVersion.new("execute", 9))
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom")))
	for kind: String in ["release", "exchange"]:
		assert_eq(PrisonerDisposition.prisoner_refusal(repo, state, batch, kind), Msg.ok())
	batch.commoners = 1
	LawsHeld.follow(state, "unit:" + holder, "ransom", LawVersion.new("ransom", 9))
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom")))
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "execute")))

func test_agreed_ransom_survives_policy_change_and_respects_deadline() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 525)
	var holder := _holder(state)
	var source := String(state.foes.keys()[0])
	var cohort := String(state.military_rosters[source].cohort_ids[0])
	var batch := _nobles(holder, 10, 525)
	batch.source_cohort = cohort
	LawsHeld.follow(state, "unit:" + holder, "ransom", LawVersion.new("execute", 9))
	var term := {"policy": "allow", "scope": "noble_prisoners", "until_day": state.absolute_day(), "conditions": {}}
	state.battles.append(Battle.from_dict({"id": 525, "att": [holder], "def": [source], "parley": {"agreed": {"noble_ransom": term}}}))
	assert_eq(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom"), Msg.ok())
	state.day += 1
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom")))

func test_captured_ransom_protection_survives_battle_removal() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 526)
	var holder := _holder(state)
	LawsHeld.follow(state, "unit:" + holder, "ransom", LawVersion.new("execute", 9))
	var batch := _nobles(holder, 10, 526)
	batch.ransom_protected = true
	assert_eq(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom"), Msg.ok())
	batch.commoners = 1
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom")))

func test_foreign_received_ransom_policy_is_independent() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 527)
	var holder := String(state.foes.keys()[0])
	var batch := _nobles(holder, 1)
	Regiment.edit_of(state, holder).received_laws["ransom"] = LawVersion.new("execute", 2)
	assert_false(Msg.is_ok(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom")))
	Regiment.edit_of(state, holder).received_laws["ransom"] = LawVersion.new("ransom", 3)
	assert_eq(PrisonerDisposition.prisoner_refusal(repo, state, batch, "ransom"), Msg.ok())
