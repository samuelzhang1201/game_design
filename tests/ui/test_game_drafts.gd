extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## The session's drafts: planted, reviewed, sealed —
## each draft runs as the real order, in code order; what the chest cannot pay
## stays a draft with its reason.

var codes: Array = []


func before_each() -> void:
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	codes.clear()
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and ArmyRoute.base_pace_km(session.kernel.data, r) > 0:
			codes.append(String(r["regiment_code"]))
	codes.sort()
	assert_gte(codes.size(), 2, "draft tests need two march-capable land regiments")


func _near(code: String) -> Vector2:
	return ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code)) + Vector2(15, 0)


func test_review_lists_each_draft_with_its_cost_and_the_total() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"plant_draft", [codes[1], WarDraft.halt()])
	var r: Dictionary = session.kernel.query(&"review_drafts")
	assert_eq((r["lines"] as Array).size(), 2)
	assert_eq(String(r["lines"][0]["code"]), codes[0], "in code order")
	assert_gt(int(r["lines"][0]["days"]), 0, "a march reads its days")
	var want := 0
	for l: Dictionary in r["lines"]:
		assert_gt(int(l["gold"]), 0)
		assert_eq(l["refusal"], Msg.ok())
		want += int(l["gold"])
	assert_eq(int(r["total"]), want)


func test_the_review_spends_nothing() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	var chest: float = session.kernel.state.metrics["treasury"]
	var riders := session.kernel.state.couriers.size()
	session.kernel.query(&"review_drafts")
	assert_eq(session.kernel.state.metrics["treasury"], chest)
	assert_eq(session.kernel.state.couriers.size(), riders)


func test_deploy_runs_every_draft_once_as_its_real_order() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"plant_draft", [codes[1], WarDraft.halt()])
	var total := int(session.kernel.query(&"review_drafts")["total"])
	var chest: float = session.kernel.state.metrics["treasury"]
	var riders := session.kernel.state.couriers.size()
	var out: Dictionary = session.run(&"deploy_drafts")
	assert_eq(out["sent"], [codes[0], codes[1]])
	assert_eq(session.kernel.state.couriers.size(), riders + 2, "a courier each")
	assert_almost_eq(chest - float(session.kernel.state.metrics["treasury"]), float(total), 0.5, "the seal costs what the review said")
	assert_false(WarDrafts.any(session.kernel.state))
	assert_eq(session.run(&"deploy_drafts")["sent"], [], "nothing runs twice")


func test_a_deployed_draft_does_not_say_it_was_set_aside() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	var heard: Array = []
	var listen := func(m: Dictionary) -> void: heard.append(Words.text(session.kernel.data, session.kernel.state, m))
	session.news_published.connect(listen)
	session.run(&"deploy_drafts")
	session.news_published.disconnect(listen)
	var effects: Array = session.kernel.state.recent_outcomes.back()["effects"]
	assert_true(effects.all(func(e: Dictionary) -> bool: return String(e.get("metric", "")) != "war_draft"))


func test_what_the_chest_cannot_pay_stays_a_draft_with_its_reason() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"plant_draft", [codes[1], WarDraft.march(session.kernel.data, _near(codes[1]))])
	var one := int(session.kernel.query(&"review_drafts")["lines"][0]["gold"])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = float(one))   # enough for the first only
	var r: Dictionary = session.kernel.query(&"review_drafts")
	assert_eq(r["lines"][0]["refusal"], Msg.ok())
	assert_ne(r["lines"][1]["refusal"], Msg.ok(), "the review says so before the seal")
	assert_eq(int(r["total"]), one, "a refused line spends nothing")
	var out: Dictionary = session.run(&"deploy_drafts")
	assert_eq(out["sent"], [codes[0]])
	assert_true((out["refused"] as Dictionary).has(codes[1]))
	assert_eq(WarDrafts.codes(session.kernel.state), [codes[1]])
	assert_ne(WarDrafts.of(session.kernel.state, codes[1]).refused, Msg.ok())


func test_discard_and_strike() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"plant_draft", [codes[1], WarDraft.halt()])
	session.run(&"strike_draft", [codes[0]])
	assert_eq(WarDrafts.codes(session.kernel.state), [codes[1]])
	session.run(&"discard_drafts")
	assert_false(WarDrafts.any(session.kernel.state))


func test_every_writer_tells_the_screens() -> void:
	var tally := EventTally.new(session).watch(&"revision", false)
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"strike_draft", [codes[0]])
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"discard_drafts")
	assert_eq(tally.count(&"revision"), 4)


func test_a_seal_of_many_drafts_tells_the_screens_once() -> void:
	session.run(&"plant_draft", [codes[0], WarDraft.march(session.kernel.data, _near(codes[0]))])
	session.run(&"plant_draft", [codes[1], WarDraft.halt()])
	var tally := EventTally.new(session).watch(&"revision", false)
	var sealed: Dictionary = session.run(&"deploy_drafts")
	assert_eq((sealed["sent"] as Array).size(), 2)
	assert_eq(tally.count(&"revision"), 1, "one seal, one change")


## A march draft's new load rides as its own order before the march when
## sealed, and the line counts both.
func test_a_draft_with_a_new_load_seals_the_load_then_the_march() -> void:
	var code := String(codes[0])
	var carry := ArmyStores.carry_of(session.kernel.data, session.kernel.state.regiments[code])
	var other := 30 if carry != 30 else 10
	session.run(&"plant_draft", [code, WarDraft.march(session.kernel.data, _near(code))])
	var plain := int(session.kernel.query(&"review_drafts")["lines"][0]["gold"])
	var wp := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code)) + Vector2(8, 4)
	if MapEconomy.cell_at(session.kernel.data, wp) < 0:
		wp = _near(code)
	var loaded := WarDraft.march(session.kernel.data, _near(code), [wp])
	loaded.carry(other)
	session.run(&"plant_draft", [code, loaded])
	var line: Dictionary = session.kernel.query(&"review_drafts")["lines"][0]
	assert_eq(line["refusal"], Msg.ok())
	assert_gt(int(line["gold"]), plain, "the load's own order is counted too")
	var riders := session.kernel.state.couriers.size()
	var out: Dictionary = session.run(&"deploy_drafts")
	assert_eq(out["sent"], [code])
	assert_eq(session.kernel.state.couriers.size(), riders + 1, "one courier carries the load and the march (2026-10-10)")
	var kinds: Array = CourierSystem.orders_of(session.kernel.state.couriers.back()).map(
		func(o: Dictionary) -> String: return String(o["action_code"]))
	assert_eq(kinds, ["SUPPLY_CARRY_SET", "ARMY_MARCH"], "the load first")
	assert_eq((CourierSystem.march_order(session.kernel.state.couriers.back())["waypoints_m"] as Array).size(), 1,
		"the march keeps its route")
