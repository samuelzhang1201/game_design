extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## The council's resolutions (spec 2026-10-02-war-room-v2 §3.3): the scroll
## lists the drafts with their costs, the seal sends them once.

var scroll: WarDeployScroll
var codes: Array = []


func before_each() -> void:
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	codes.clear()
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and ArmyRoute.base_pace_km(session.kernel.data, r) > 0:
			codes.append(String(r["regiment_code"]))
	codes.sort()
	var host := Control.new()
	host.size = Vector2(1000, 600)
	add_child_autofree(host)
	scroll = load("res://scenes/war_room/war_deploy_scroll.tscn").instantiate()
	host.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await wait_process_frames(1)


func _draft(i: int) -> void:
	session.run(&"plant_draft", [codes[i], "march", ArmyRoute.position_of(session.kernel.data, session.kernel.state,
		Units.row(session.kernel.data, codes[i], session.kernel.state)) + Vector2(12, 0)])


func test_the_button_is_grey_without_drafts() -> void:
	scroll.refresh()
	assert_true(scroll.button().disabled)
	_draft(0)
	scroll.refresh()
	assert_false(scroll.button().disabled)


func test_the_button_stands_in_the_bottom_right_corner() -> void:
	var r := scroll.button().get_global_rect()
	var host := scroll.get_global_rect()
	assert_gt(r.position.x, host.get_center().x)
	assert_gt(r.position.y, host.get_center().y)


func test_unrolled_it_lists_each_draft_and_the_total() -> void:
	_draft(0)
	_draft(1)
	scroll.button().pressed.emit()
	await wait_process_frames(1)
	assert_true(scroll.review_open())
	assert_eq(scroll.line_labels().size(), 2)
	assert_string_contains(scroll.total_text(), WarRoom.group(int(session.kernel.query(&"review_drafts")["total"])))


func test_a_line_the_chest_cannot_pay_reads_its_reason() -> void:
	_draft(0)
	_draft(1)
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = float(session.kernel.query(&"review_drafts")["lines"][0]["gold"]))
	scroll.unroll()
	var last := scroll.line_labels()[1] as Label
	var refusal: Dictionary = session.kernel.query(&"review_drafts")["lines"][1]["refusal"]
	assert_ne(refusal, Msg.ok())
	var why := Words.text(session.kernel.data, session.kernel.state, refusal)
	assert_ne(why, "")
	assert_string_contains(last.text, why, "the line reads the reason it would be refused")
	assert_false(last.text.contains(" 0 gold"), "and no price for an order that cannot run")
	assert_eq(last.get_theme_color("font_color"), UiPalette.ink("bad"))


func test_the_seal_sends_once_however_often_it_is_pressed() -> void:
	_draft(0)
	scroll.unroll()
	watch_signals(scroll)
	var riders := session.kernel.state.couriers.size()
	scroll.seal()
	scroll.seal()   # pressed again while the wax is still warm
	assert_true(scroll.sealing())
	scroll.unroll()   # and no unroll mid-seal
	await wait_for_signal(scroll.sealed, 8.0)
	await wait_process_frames(2)
	assert_signal_emit_count(scroll, "sealed", 1)
	assert_eq(session.kernel.state.couriers.size(), riders + 1)
	assert_false(WarDrafts.any(session.kernel.state))
	assert_false(scroll.sealing())
	assert_true(scroll.button().disabled, "nothing left to seal")


func test_not_yet_rolls_it_away_and_keeps_the_drafts() -> void:
	_draft(0)
	scroll.unroll()
	watch_signals(scroll)
	scroll.withdraw()
	assert_false(scroll.review_open())
	assert_signal_emitted(scroll, "withdrawn")
	assert_true(WarDrafts.any(session.kernel.state))


func test_deploy_works_on_a_running_clock() -> void:
	_draft(0)
	session.clock.set_speed(1)
	scroll.refresh()
	assert_false(scroll.button().disabled)
	scroll.unroll()
	assert_true(scroll.review_open())
	session.clock.set_speed(0)


func test_the_crowns_arms_are_read_when_sealing_not_when_built() -> void:
	scroll._seal_tex = null   # built before any reign existed, as GameRoot builds it
	_draft(0)
	scroll.unroll()
	scroll.seal()
	assert_not_null(scroll.seal_texture(), "the arms of the reign being played")


func test_a_seal_in_flight_never_sends_another_reigns_drafts() -> void:
	_draft(0)
	scroll.unroll()
	watch_signals(scroll)
	scroll.seal()
	session.run(&"start_campaign", [45])   # a load or restart under the flying envelope
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	var other := String(codes[0])
	session.run(&"plant_draft", [other, "garrison", Vector2.ZERO])
	var riders := session.kernel.state.couriers.size()
	await wait_seconds(session.kernel.data.bal("war_deploy_wax_s") + session.kernel.data.bal("war_deploy_press_s")
		+ session.kernel.data.bal("war_deploy_roll_s") + session.kernel.data.bal("missive_seal_s") + session.kernel.data.bal("missive_fly_s") + 0.6)
	assert_signal_not_emitted(scroll, "sealed")
	assert_eq(session.kernel.state.couriers.size(), riders, "nothing rode for the new reign")
	assert_true(WarDrafts.any(session.kernel.state), "its drafts untouched")
	assert_false(scroll.sealing())


func test_cancelling_a_seal_puts_it_away_and_sends_nothing() -> void:
	_draft(0)
	scroll.unroll()
	watch_signals(scroll)
	scroll.seal()
	scroll.cancel()
	assert_false(scroll.sealing())
	assert_false(scroll.review_open())
	await wait_seconds(session.kernel.data.bal("war_deploy_wax_s") + session.kernel.data.bal("war_deploy_press_s")
		+ session.kernel.data.bal("war_deploy_roll_s") + session.kernel.data.bal("missive_seal_s") + session.kernel.data.bal("missive_fly_s") + 0.6)
	assert_signal_not_emitted(scroll, "sealed")
	assert_true(WarDrafts.any(session.kernel.state))


## A march drafted with a supply town (spec 2026-10-08-war-room-draw-orders
## ruling 15): the line names the town and counts the supply courier's gold,
## and the seal runs the supply point, then the march — ONE courier to the
## column carrying both.
func test_a_draft_with_a_supply_town_counts_its_courier_and_sends_it_first() -> void:
	var code := String(codes[0])
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var town := ""
	var ok := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, code, here + Vector2(12, 0))
	var towns: Array = ok.keys()
	towns.sort()
	for t: String in towns:
		if Msg.is_ok(ok[t]):
			town = t
			break
	assert_ne(town, "", "some town supplies a march next door")
	_draft(0)
	var plain := int(session.kernel.query(&"review_drafts")["lines"][0]["gold"])
	session.run(&"plant_draft", [code, "march", here + Vector2(12, 0), [], -1, town, 1000])
	var line: Dictionary = session.kernel.query(&"review_drafts")["lines"][0]
	assert_eq(String(line["supply_town"]), town)
	assert_string_contains(WarDeployScroll.line_words(session.kernel.data, session.kernel.state, line), String(session.kernel.data.burgs[town]["label"]))
	assert_gt(int(line["gold"]), plain, "the supply point's own order is counted")
	var couriers := session.kernel.state.couriers.size()
	session.run(&"deploy_drafts")
	assert_eq(session.kernel.state.couriers.size(), couriers + 1, "one courier to the column carries both")
	assert_eq(CourierSystem.orders_of(session.kernel.state.couriers.back()).map(
		func(o: Dictionary) -> String: return String(o["action_code"])), ["SUPPLY_POINT_SET", "ARMY_MARCH"])
	assert_eq(String(SupplyLines.line(session.kernel.state, code).get("town", "")), town, "the line waits ORDERED for its town")
	scroll.refresh()
