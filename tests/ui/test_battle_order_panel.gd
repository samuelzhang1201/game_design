extends SessionTest
## The order for the whole side (BattleOrderPanel), on a battle's row as the kernel hands it.
const Rows := preload("res://tests/view_rows.gd")

const SCENE := "res://scenes/panels/battle_order_panel.tscn"


func __order(kind: String, more := {}) -> BattleView.SideOrder:
	return Rows.fill(BattleView.SideOrder.new(), {"id": kind, "label": kind.capitalize(), "regiment": "own", "reason": "",
		"local": true}.merged(more, true))


func __battle(orders: Array, more := {}) -> BattleView.Field:
	return Rows.fill(BattleView.Field.new(), {"id": 1, "place": "the ford", "action": "hold", "orders": orders}.merged(more, true))


## The warrant of an order a courier still carries.
func __riding(kind: String) -> BattleOrder:
	var order := BattleOrder.new()
	order.request.kind = kind
	order.status = BattleOrder.PENDING
	return order


func __panel() -> BattleOrderPanel:
	var panel: BattleOrderPanel = load(SCENE).instantiate()
	add_child_autofree(panel)
	return panel


func __pick(panel: BattleOrderPanel, kind: String) -> void:
	(panel.get_node("%Choices").get_node(kind) as Button).pressed.emit()


func test_an_order_is_chosen_priced_and_given() -> void:
	var panel := __panel()
	panel.show_battle(__battle([__order("hold"), __order("inspire", {"courier_gold": 2, "reserved_gold": 7, "local": false})]))
	watch_signals(panel)
	assert_true(panel.get_node("%Send").disabled, "the men hold already: there is nothing to give")
	__pick(panel, "inspire")
	assert_string_contains(panel.get_node("%Cost").text, "2 gold for the courier")
	assert_string_contains(panel.get_node("%Cost").text, "7 gold in rewards")
	panel.get_node("%Send").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "order_requested", ["own", 1, "inspire"])


func test_a_refused_order_says_why_and_cannot_be_given() -> void:
	var panel := __panel()
	panel.show_battle(__battle([__order("hold"), __order("inspire", {"reason": "Insufficient available gold"})]))
	__pick(panel, "inspire")
	assert_string_contains(panel.get_node("%Refusal").text, "Insufficient")
	assert_true(panel.get_node("%Send").disabled)


func test_the_days_pass_and_the_chosen_order_stays_chosen() -> void:
	var panel := __panel()
	var orders := [__order("hold"), __order("retreat"), __order("attack")]
	panel.show_battle(__battle(orders))
	__pick(panel, "retreat")
	var button: Button = panel.get_node("%Choices").get_node("retreat")
	panel.show_battle(__battle(orders, {"action": "attack"}))
	assert_true(button.button_pressed, "the same button, still pressed")
	watch_signals(panel)
	panel.get_node("%Send").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "order_requested", ["own", 1, "retreat"])


func test_an_order_on_the_road_can_be_called_back() -> void:
	var panel := __panel()
	panel.show_battle(__battle([__order("hold"), __order("retreat")], {"warrants": [__riding("retreat")]}))
	assert_string_contains(panel.get_node("%Riding").text, "courier rides")
	assert_false(panel.get_node("%Send").disabled, "to hold is an order again while another rides")
	__pick(panel, "retreat")
	assert_true(panel.get_node("%Send").disabled, "the order that rides is not sent twice")


func test_an_order_the_battle_does_not_offer_is_neither_shown_nor_given() -> void:
	var panel := __panel()
	panel.show_battle(__battle([__order("hold"), __order("inspire")]))
	panel.show_battle(__battle([__order("inspire"), __order("retreat")], {"id": 2}))
	var shown := panel.get_node("%Choices").get_children().filter(func(b: Button) -> bool: return b.visible)
	assert_eq(shown.map(func(b: Button) -> String: return String(b.name)), ["inspire", "retreat"])
	assert_true((shown[0] as Button).button_pressed, "the order whose effects are told is the one pressed")
	watch_signals(panel)
	panel.get_node("%Send").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "order_requested", ["own", 2, "inspire"])


## Once the regiments have their tactics the kernel offers neither attack nor hold.
func test_where_tactics_rule_the_panel_does_not_say_the_side_attacks() -> void:
	var panel := __panel()
	panel.show_battle(__battle([__order("inspire"), __order("retreat")], {"action": "attack"}))
	assert_string_contains(panel.get_node("%Current").text, "by its tactic")
	panel.show_battle(__battle([__order("hold"), __order("retreat")], {"action": "retreat"}))
	assert_string_contains(panel.get_node("%Current").text, "retreat")
