extends SessionTest
const SuiteData = preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")

func _panel() -> Control:
	var path := "res://scenes/panels/prisoner_panel.tscn"
	assert_true(ResourceLoader.exists(path), "Custody needs an editor-authored panel")
	if not ResourceLoader.exists(path): return null
	var panel: Control = load(path).instantiate()
	add_child_autofree(panel)
	return panel

func _view() -> PrisonerView:
	return Rows.fill(PrisonerView.new(), {"player_realm":"home", "next_proposal_id":"ui:1", "current_count":60, "historical_captured":100,
		"batches":[_batch({"id":"batch", "holder_code":"actual", "holder_label":"The actual captor", "holder_realm":"home", "origin_realm":"away", "count":60, "wounded_count":20, "named":[], "observed_day":8, "current_verified":true}),
			_batch({"id":"reciprocal", "holder_label":"Their host", "holder_realm":"away", "origin_realm":"home", "count":10, "wounded_count":2, "named":[]})]})

static func _batch(row: Dictionary) -> KingReport.CustodyReading:
	var out := KingReport.CustodyReading.new()
	out.read(row)
	return out

static func _result(told: Dictionary) -> BattlePresentation.Result:
	var out := BattlePresentation.Result.new()
	out.told = KingReport.Told.new()
	out.told.read(told)
	return out

func test_custody_history_and_actual_holder_are_separate() -> void:
	var panel := _panel()
	if panel == null: return
	panel.show_view(_view())
	assert_string_contains(panel.get_node("%Summary").text, "60")
	assert_string_contains(panel.get_node("%Summary").text, "100")
	assert_string_contains(panel.get_node("%Summary").text, "historical")
	assert_string_contains(panel.get_node("%BatchDetails").text, "The actual captor")
	watch_signals(panel)
	panel.get_node("%Count").value = 10
	panel.get_node("%Wounded").value = 2
	panel.get_node("%Money").value = 100
	panel.get_node("%Reason").text = "Agreed ransom"
	panel.get_node("%Propose").pressed.emit()
	var request: Array = get_signal_parameters(panel, "action_requested")
	assert_eq(request[0], "PRISONER_PROPOSE")
	assert_eq(request[1].money, 100)
	assert_eq(request[1].batches, [{"batch_id":"batch", "count":10, "wounded_count":2, "named_ids":[]}])
	assert_eq(request[1].parties, {"proposer":"home", "payer":"away"})

func test_exchange_selects_both_sides_and_named_link_is_identity() -> void:
	var panel := _panel()
	if panel == null: return
	var view := _view()
	var captive := BattleRecord.Named.new()
	captive.id = "person-original"
	captive.name = "The captive"
	view.batches[0].named.append(captive)
	panel.show_view(view)
	watch_signals(panel)
	panel.get_node("%People").meta_clicked.emit("person-original")
	assert_signal_emitted_with_parameters(panel, "character_selected", ["person-original"])
	panel.get_node("%Kind").select(1)
	panel.get_node("%Kind").item_selected.emit(1)
	panel.get_node("%Reason").text = "Reciprocal exchange"
	panel.get_node("%Propose").pressed.emit()
	var request: Array = get_signal_parameters(panel, "action_requested")
	assert_eq(request[1].kind, "exchange")
	assert_eq(request[1].batches.size(), 2)
	assert_eq(request[1].batches[0].named_ids, ["person-original"])
	assert_eq(request[1].batches[1].batch_id, "reciprocal")

func test_proposal_requires_real_consent_before_fulfillment() -> void:
	var panel := _panel()
	if panel == null: return
	var view := _view()
	var terms := PrisonerProposal.Terms.new()
	terms.read({"kind":"ransom", "money":100, "reason":"Terms"})
	var proposal: PrisonerView.Proposal = Rows.fill(PrisonerView.Proposal.new(), {"id":"p", "status":"proposed",
		"required_parties":["home","away"], "consents":{"away":true}, "request":terms})
	view.proposals.append(proposal)
	panel.show_view(view)
	assert_true(panel.get_node("%Settle").disabled)
	watch_signals(panel)
	panel.get_node("%Accept").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "action_requested", ["PRISONER_RESPOND", {"proposal_id":"p", "accepted":true}])
	view.proposals[0].status = "accepted"
	view.proposals[0].consents.home = true
	panel.show_view(view)
	assert_false(panel.get_node("%Settle").disabled)
	assert_true(panel.get_node("%Accept").disabled)
	view.proposals[0].status = "fulfilled"
	var paid := PrisonerProposal.Settlement.new()
	paid.read({"released":10,"reason":"Paid once"})
	view.proposals[0].result = paid
	panel.show_view(view)
	assert_true(panel.get_node("%Settle").disabled)
	assert_string_contains(panel.get_node("%ProposalDetails").text, "Paid once")
	view.proposals[0].status = "unconfirmed"
	view.proposals[0].reason = "No reply; negotiate a new agreement."
	view.proposals[0].result = null
	panel.show_view(view)
	assert_true(panel.get_node("%Settle").disabled)
	assert_string_contains(panel.get_node("%ProposalDetails").text, "No reply")

func test_report_panel_only_renders_delivered_rows() -> void:
	var path := "res://scenes/panels/battle_report_panel.tscn"
	assert_true(ResourceLoader.exists(path))
	if not ResourceLoader.exists(path): return
	var panel: Control = load(path).instantiate()
	add_child_autofree(panel)
	panel.show_view(BattleView.new())
	assert_string_contains(panel.get_node("%Summary").text, "No report of a battle has reached you")
	panel.show_view(Rows.fill(BattleView.new(), {"detailed_reports":[_result({"battle_id":7,"place":"The ford", "duration_days":3,
		"personnel":{"own":{"participants":600,"fit":430,"wounded":70,"dead":40,"captured":60,"released":0},"enemy":{"dead":{"lo":20,"hi":40}}},
		"participants":[],"reinforcements":[],"formations":{"att":{"current":"wedge"}},"orders":[],"events":[],"prisoners":[],"equipment":[],"supplies":[],"family_changes":[{"reason":"Rescued the heir"}],"outcome":{"why":"routed"}})]}))
	assert_eq(panel.get_node("%OwnBrought").text, "600")
	assert_eq(panel.get_node("%FoeDead").text, "≈ 20–40")
	assert_eq(panel.get_node("%FoeFled").text, "not reported", "what a record does not hold is said to be missing")
	assert_string_contains(panel.get_node("%Summary").text, "Rescued the heir")
	assert_string_contains(panel.get_node("%Summary").text, "COMMAND")
	assert_false("ormation" in panel.get_node("%Summary").text.to_lower(), "formations are retired: the report prints none")
	assert_false("wedge" in panel.get_node("%Summary").text.to_lower(), "nor the saved record's name")

func test_read_only_dossier_keeps_character_identity_and_game_state() -> void:
	var old_state: GameState = session.kernel.state
	var old_data: DataRepository = session.kernel.data
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 91)])
	var id: String = session.kernel.state.characters.keys()[0]
	var original: Character = session.kernel.state.characters[id]
	var before := JSON.stringify(session.kernel.state.to_dict())
	var panel: Control = load("res://scenes/panels/character_dossier.tscn").instantiate()
	add_child_autofree(panel)
	panel.show_character(id)
	assert_eq(panel.inspected_id, id)
	assert_eq(panel.get_node("%MinisterName").text, original.display_name)
	assert_same(session.kernel.state.characters[id], original)
	assert_eq(JSON.stringify(session.kernel.state.to_dict()), before, "Reading a captive's dossier cannot travel, speak or mutate the campaign")
	assert_false(panel.get_node("%TalkRow").visible)
	session.run(&"adopt_state", [old_state])
	session.use_data(old_data)

func test_host_exposes_both_editor_authored_entry_buttons() -> void:
	var panel := MilitaryPanel.create()
	add_child_autofree(panel)
	watch_signals(panel)
	panel.get_node("%Prisoners").pressed.emit()
	panel.get_node("%BattleReports").pressed.emit()
	assert_signal_emitted(panel, "prisoners_requested")
	assert_signal_emitted(panel, "battle_reports_requested")

func test_foreign_custody_is_discoverable_but_cannot_propose_for_its_holder() -> void:
	var panel := _panel()
	if panel == null: return
	panel.show_view(_view())
	assert_eq(panel.get_node("%Batch").item_count, 2)
	panel.get_node("%Batch").select(1)
	panel.get_node("%Batch").item_selected.emit(1)
	assert_string_contains(panel.get_node("%BatchDetails").text, "Their host")
	assert_string_contains(panel.get_node("%BatchDetails").text, "Only the holding realm")
	assert_true(panel.get_node("%Propose").disabled)
	watch_signals(panel)
	panel.get_node("%Propose").pressed.emit()
	assert_signal_not_emitted(panel, "action_requested")

func test_live_refresh_preserves_explicit_partial_selection() -> void:
	var panel := _panel()
	if panel == null: return
	panel.show_view(_view())
	panel.get_node("%Count").value = 10
	panel.get_node("%Wounded").value = 2
	panel.show_view(_view())
	assert_eq(int(panel.get_node("%Count").value), 10)
	assert_eq(int(panel.get_node("%Wounded").value), 2)

## What a chart tells the player: each row's name, figure and length.
func _shown(chart: BarChart) -> Array:
	return chart.rows.map(func(row: BarChart.Row) -> Array: return [row.label, row.text, row.value])


func test_host_bars_and_summary_use_only_received_remote_readings() -> void:
	var old_data: DataRepository = session.kernel.data
	var old_state: GameState = session.kernel.state
	session.use_data(SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo())))
	session.run(&"adopt_state", [preload("res://tests/fixtures/battle_scenario.gd").contact(session.kernel.data, 10)])
	session.fixture(func(st: GameState) -> void: BattleContacts.detect_contacts(session.kernel.data, st))
	session.fixture(func(s: GameState) -> void: s.king_state = King.from_dict({"x_m": 10000000, "y_m": 10000000}))
	var code := String(session.kernel.state.battles[0].def.units[0])
	var strength_path := "military.kingdoms.%s.strength" % session.kernel.data.resolve_realm("player_realm")
	session.kernel.data.world_schema.append(SuiteData.filled(WorldField.new(), {"path": strength_path, "type": "int"}))
	session.kernel.data.derived_cache.drop(&"world_ledger")
	session.fixture(func(s: GameState) -> void: s.world[strength_path] = 777)
	var panel := MilitaryPanel.create()
	add_child_autofree(panel)
	panel.refresh()
	assert_string_contains(panel.get_node("Scroll/Body/Summary").text.to_lower(), "unknown")
	var unknown: Array = panel.regiments_chart().rows.filter(func(row: BarChart.Row) -> bool: return row.text.to_lower().contains("unknown"))
	assert_eq(unknown.size(), 1)
	session.fixture(func(s: GameState) -> void: s.king_state.battle_reports = [KingReport.from_dict({"unit_readings": {code: {"fit": 321, "wounded": 12, "morale": 70, "supplies": 89, "day": 8}}})])
	panel.refresh()
	var arms := _shown(panel.arms_chart())
	var regs := _shown(panel.regiments_chart())
	var summary: String = panel.get_node("Scroll/Body/Summary").text
	for cohort_id: String in session.kernel.state.military_rosters[code].cohort_ids:
		session.fixture(func(s: GameState) -> void: s.military_cohorts[cohort_id].fit = 1)
		session.fixture(func(s: GameState) -> void: s.military_cohorts[cohort_id].wounded = 0)
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).supplies = 1)
	panel.refresh()
	assert_eq(_shown(panel.arms_chart()), arms)
	assert_eq(_shown(panel.regiments_chart()), regs)
	assert_eq(panel.get_node("Scroll/Body/Summary").text, summary)
	assert_string_contains(summary, "strength awaiting a report")
	session.fixture(func(s: GameState) -> void: s.battles.clear())
	panel.refresh()
	assert_string_contains(panel.get_node("Scroll/Body/Summary").text, "; strength ")
	assert_false(panel.get_node("Scroll/Body/Summary").text.contains("awaiting a report"))
	session.use_data(old_data)
	session.run(&"adopt_state", [old_state])
