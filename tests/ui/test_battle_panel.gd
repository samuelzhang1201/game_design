extends SessionTest
const Rows := preload("res://tests/view_rows.gd")

func _view(options: Array, more := {}) -> BattleView:
	var event: DecisionView.Event = Rows.fill(DecisionView.Event.new(), {"token": "terminal", "kind": "battle_event",
		"options": options.map(func(row: Dictionary) -> DecisionView.Option: return Rows.fill(DecisionView.Option.new(), row))}.merged(more, true))
	var view := BattleView.new()
	view.decision = event
	return view

func test_event_choices_keep_costs_and_refusal_visible() -> void:
	var path := "res://scenes/panels/battle_panel.tscn"
	assert_true(ResourceLoader.exists(path), "Battle decisions need an editor-authored panel")
	if not ResourceLoader.exists(path): return
	var panel: BattlePanel = load(path).instantiate()
	add_child_autofree(panel)
	panel.show_view(_view([{"id": "encourage", "label": "Promise a reward", "gold": 7, "effects_text": "+8 morale", "reason": "Insufficient available gold", "legal": false},
		{"id": "hold", "label": "Keep the current order", "effects_text": "Preserve the treasury"}],
		{"title": "The wavering flank", "scene": "The right wing gives ground.", "art_key": "flank"}))
	assert_true(panel.visible)
	assert_true(panel.get_node("%Choice1").disabled)
	assert_string_contains(panel.get_node("%Choice1").text, "7 gold")
	assert_string_contains(panel.get_node("%ChoiceDetails1").text, "Insufficient")
	assert_false(panel.get_node("%Choice2").disabled)

func test_fourth_authored_choice_is_reachable() -> void:
	var panel: BattlePanel = load("res://scenes/panels/battle_panel.tscn").instantiate()
	add_child_autofree(panel)
	var options: Array = []
	for i: int in 4:
		options.append({"id":str(i), "label":"Choice " + str(i), "legal":i == 3, "reason":"Unavailable" if i < 3 else ""})
	panel.show_view(_view(options))
	var buttons := panel.get_node("%Choices").get_children()
	assert_gte(buttons.size(), 4, "All authored choices must have an editor-authored slot")
	if buttons.size() < 4: return
	var fourth: Button = panel.get_node("%Choice4")
	assert_true(fourth.is_visible_in_tree())
	assert_false(fourth.disabled)
	watch_signals(panel)
	fourth.pressed.emit()
	assert_signal_emitted_with_parameters(panel, "decision_selected", ["terminal", "3"])
