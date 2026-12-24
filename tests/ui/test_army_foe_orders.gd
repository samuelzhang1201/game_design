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
		Regiment.edit_of(s, _foe).x_m = at.x + metres
		Regiment.edit_of(s, _foe).y_m = at.y)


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


## Selecting a unit opens its own menu: the right click on the foe is the map's all the same.
func test_a_right_click_past_the_open_menu_reaches_the_map() -> void:
	var ground := Control.new()
	ground.size = Vector2(800, 600)
	add_child_autofree(ground)
	var got: Array = []
	ground.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton: got.append(e.position))
	_map.army_menu_requested.emit(_mine[0], Vector2(10, 10))
	assert_true(_menu.visible, "the unit's own menu")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	press.position = Vector2(500, 400) - Vector2(_menu.position)
	_menu.window_input.emit(press)
	assert_false(_menu.visible)
	assert_eq(got, [Vector2(500, 400)])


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
		s.battles = [Battle.from_dict({"id": 944, "att": [_mine[0]], "def": [_foe], "rounds": 0, "town": "",
			"place_x_m": s.foes[_foe].x_m, "place_y_m": s.foes[_foe].y_m})])


## The player learns why an attack ended, in the news and in the regiment's letter, by the units' names.
func test_the_news_and_a_letter_say_why_an_attack_ended() -> void:
	var data := session.kernel.data
	var code := String(_mine[0])
	session.fixture(func(s: GameState) -> void:
		for unit: String in s.foes: Regiment.edit_of(s, unit).x_m = 1
		s.ai_hosts.clear()
		Regiment.edit_of(s, code).order = ArmySystem.ORDER_GARRISON
		Regiment.edit_of(s, code).follow_foe = _foe)
	var out: DayReply = session.run(&"advance_day")
	assert_eq(String(out.status), "complete")
	var why := "%s has lost sight of %s and stops near" % [Units.row(data, code, session.kernel.state)["label"],
		Units.row(data, _foe, session.kernel.state)["label"]]
	var news := DayNews.lines(data, session.kernel.state, out).map(func(m: Dictionary) -> String: return Words.text(data, session.kernel.state, m))
	assert_true(news.any(func(line: String) -> bool: return line.contains(why)), str(news))
	var letters := session.kernel.state.missives.filter(func(m: Dictionary) -> bool: return Msg.key_of(m["title"]) == "letter.title.attack_ended")
	assert_eq(letters.size(), 1)
	assert_string_contains(Words.text(data, session.kernel.state, letters[0]["facts"][0]["text"]), why)


## A town's militia leaves the roster when it is gone: what is written of it never shows its code.
func test_a_foe_off_the_roster_is_never_named_by_its_code() -> void:
	var name: Variant = ArmyAttack.name_of(session.kernel.data, session.kernel.state, "gone_militia")
	var said := Words.text(session.kernel.data, session.kernel.state, Msg.make("news.army.attack_destroyed", {"regiment": _mine[0], "foe": name, "place": "X"}))
	assert_string_starts_with(said, "The enemy is no longer in the field.")
