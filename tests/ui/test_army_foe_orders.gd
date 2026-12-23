extends SessionTest
## The map's menu on an enemy (ArmyFoeOrders): Attack for the units selected, and Pursue and
## Retreat for a unit in a battle, each with its cost, or the reason it cannot be given.
const SuiteData := preload("res://tests/suite_data.gd")

const FakeMap := preload("res://tests/ui/fake_order_map.gd")


var _menu: ArmyOrderMenu
var _map: FakeMap
var _mine: Array = []
var _foe := ""


func before_each() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void:
		SuiteData.summoned(session.kernel.data, s)
		s.metrics["treasury"] = 1000)
	session.clock.set_speed(0)
	_menu = ArmyOrderMenu.new()
	add_child_autofree(_menu)
	_map = FakeMap.new()
	add_child_autofree(_map)
	_menu.follow(_map)
	_foe = String(session.kernel.state.foes.keys()[0])
	_mine = Sighting.crown_units(session.kernel.data, session.kernel.state).map(func(u: Dictionary) -> String: return u["code"]).slice(0, 2)
	_foe_beside(8000)


## The foe `metres` from the first unit, on its own spot moved east.
func _foe_beside(metres: int) -> void:
	session.fixture(func(s: GameState) -> void:
		var at := Units.at_m(session.kernel.data, s, _mine[0])
		s.foes[_foe]["x_m"] = at.x + metres
		s.foes[_foe]["y_m"] = at.y)


func _row(id: int) -> int:
	return _menu.get_item_index(id)


func test_attack_sends_every_selected_unit_after_the_foe() -> void:
	_map.selection = _mine
	_map.army_menu_requested.emit(_foe, Vector2(10, 10))
	assert_eq(_menu.item_count, 1, "an enemy's menu holds the attack alone")
	assert_false(_menu.is_item_disabled(0), _menu.get_item_tooltip(0))
	var fee := 0
	for code: String in _mine:
		fee += ActionValidators.fee_for(session.kernel.data, session.kernel.state, code)
	assert_gt(fee, 0)
	assert_string_contains(_menu.get_item_text(0), str(fee))
	_menu.id_pressed.emit(ArmyOrderMenu.FOE_BASE)
	await wait_process_frames(2)
	for code: String in _mine:
		var order := CourierSystem.march_order(CourierSystem.pending_for(session.kernel.state, code))
		assert_eq(String(order.get("foe", "")), _foe, "%s has the order on its way" % code)


func test_a_foe_nobody_sees_or_nobody_selected_opens_nothing() -> void:
	_map.army_menu_requested.emit(_foe, Vector2(10, 10))
	assert_eq(_menu.item_count, 0, "with none of ours selected")
	_map.selection = _mine
	_foe_beside(900000)
	_map.army_menu_requested.emit(_foe, Vector2(10, 10))
	assert_eq(_menu.item_count, 0, "with the foe out of sight")


func test_while_time_runs_the_attack_says_why_it_waits() -> void:
	_map.selection = _mine
	session.clock.set_speed(1)
	_map.army_menu_requested.emit(_foe, Vector2(10, 10))
	assert_true(_menu.is_item_disabled(0))
	assert_eq(_menu.get_item_tooltip(0), Words.text(session.kernel.data, session.kernel.state, ArmyOrderChecks.paused_reason(session)))
	session.clock.set_speed(0)


func test_pursue_and_retreat_are_offered_only_in_a_battle_and_are_sent() -> void:
	var code := String(_mine[0])
	_map.army_menu_requested.emit(code, Vector2(10, 10))
	assert_eq(_row(ArmyOrderMenu.FOE_BASE), -1, "no battle, no such row")
	_battle()
	for i in 2:
		_map.army_menu_requested.emit(code, Vector2(10, 10))
		assert_false(_menu.is_item_disabled(_row(ArmyOrderMenu.FOE_BASE + i)))
		assert_string_contains(_menu.get_item_text(_row(ArmyOrderMenu.FOE_BASE + i)), "gold")
		_menu.id_pressed.emit(ArmyOrderMenu.FOE_BASE + i)
		await wait_process_frames(2)
	var orders: Dictionary = session.kernel.state.unit_tasks[code]["orders"]
	assert_eq(orders.values().map(func(r: Dictionary) -> String: return r["request"]["task"]), ["pursue", "retreat"])


func test_an_empty_chest_greys_them_with_the_reason() -> void:
	_battle()
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0)
	_map.army_menu_requested.emit(_mine[0], Vector2(10, 10))
	var at := _row(ArmyOrderMenu.FOE_BASE)
	assert_true(_menu.is_item_disabled(at))
	assert_string_contains(_menu.get_item_tooltip(at), "Cannot afford")


func _battle() -> void:
	_foe_beside(3000)
	session.fixture(func(s: GameState) -> void:
		s.battles = [{"id": 944, "att": [_mine[0]], "def": [_foe], "rounds": 0, "town": "",
			"place_x_m": int(s.foes[_foe]["x_m"]), "place_y_m": int(s.foes[_foe]["y_m"])}])


## How each attack ends is said in the news with both units' names, never a code.
func test_the_words_name_both_units() -> void:
	for key: String in ["news.army.attack_lost", "news.army.attack_destroyed", "news.army.attack_foe_home", "news.army.attack_broken_off"]:
		var said := Words.text(session.kernel.data, session.kernel.state, Msg.make(key, {"regiment": _mine[0], "regiment_to": _foe, "place": "X"}))
		for code: String in [_mine[0], _foe]:
			assert_string_contains(said, String(Units.row(session.kernel.data, code, session.kernel.state)["label"]))
