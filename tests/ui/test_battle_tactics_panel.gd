extends "res://tests/ui/battle_window_test.gd"
## The choice of tactics in the stand-off, by the mouse: the panel opens on the commanders' picks,
## what is clicked is what each regiment fights by, one click on "To battle" is enough, and a
## tactic that cannot be taken says why.


## The parley passed over, up to the choice of tactics.
func _to_tactics() -> BattleTacticsPanel:
	var root: GameRoot = await _to_parley(1)
	var panel := root.get_node("BattleTacticsPanel") as BattleTacticsPanel
	var event: Node = root.battles.panel
	for i: int in 12:
		if panel.visible:
			break
		var waiting: Dictionary = session.kernel.query(&"pending_decision")
		if not waiting.is_empty() and String(waiting["kind"]) == "parley":
			session.run(&"resolve_battle_decision", [String(waiting["token"]), "pass" if "pass" in session.kernel.query(&"pending_decision")["choices"] else "refuse"])
			_parley(root).hide()
			session.clock.set_speed(1)
		root._process(8.0)
		await wait_process_frames(1)
	assert_true(panel.visible, "the choice of tactics opens once the parley is over")
	assert_false((event as Control).visible)
	await wait_process_frames(3)
	return panel


func _click(button: Control) -> void:
	for down: bool in [true, false]:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = down
		press.position = button.get_global_transform_with_canvas() * (button.size / 2.0)
		press.global_position = press.position
		button.get_viewport().push_input(press, true)


func _button(panel: BattleTacticsPanel, unit: DecisionView.TacticUnit, tactic: String) -> Button:
	return panel.find_child("unit_" + unit.code.validate_node_name(), true, false).find_child(tactic, true, false)


func _asked() -> DecisionView.Tactics:
	return _pending() as DecisionView.Tactics


func _tactics() -> Dictionary:
	var chosen: Variant = session.kernel.state.battles[0].conduct.tactics
	return chosen if chosen != null else {}


func test_to_battle_alone_takes_every_commanders_pick() -> void:
	var panel: BattleTacticsPanel = await _to_tactics()
	var units := _asked().units
	assert_false(units.is_empty())
	_click(panel.find_child("ToBattle", true, false))
	await wait_until(func() -> bool: return not panel.visible, 3.0)
	assert_false(panel.visible, "one click begins the battle")
	for unit in units:
		assert_eq(_tactics()[unit.code], unit.pick)


func test_the_tactic_clicked_is_the_one_fought_by() -> void:
	var panel: BattleTacticsPanel = await _to_tactics()
	var unit := _asked().units[0]
	var other := ""
	for option in unit.options:
		if option.tactic != unit.pick and Msg.is_ok(option.reason):
			other = option.tactic
	assert_ne(other, "", "the fixture's first regiment has a second tactic to take")
	_click(_button(panel, unit, other))
	_click(panel.find_child("ToBattle", true, false))
	await wait_until(func() -> bool: return not panel.visible, 3.0)
	assert_eq(_tactics()[unit.code], other)


func test_a_refused_tactic_cannot_be_clicked_and_says_why() -> void:
	var panel: BattleTacticsPanel = await _to_tactics()
	var view := _asked()
	var refused := view.units[0].options[0]
	refused.reason = Msg.make("battle.tactic.refused.no_open_side")
	view.units[0].pick = refused.tactic
	view.token = "tactics:another"
	panel.show_choice(view)
	var said: Label = panel.find_child("Refused", true, false)
	assert_true(said.visible)
	assert_eq(said.text, Words.text(session.kernel.data, session.kernel.state, refused.reason))
	assert_true(_button(panel, view.units[0], refused.tactic).disabled)
