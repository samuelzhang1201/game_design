extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The WAR ROOM's drafts: pencilled orders,
## saved, one per regiment, set aside by a real order.

var repo: DataRepository
var state: GameState
var code := ""


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.summoned(repo, SuiteData.campaign(repo, 42))
	code = ""
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if String(r.get("is_naval", "0")) != "1" and ArmyRoute.base_pace_km(repo, r) > 0:
			code = String(r["regiment_code"])
			break


func _somewhere() -> Vector2:
	return ArmyRoute.position_of(repo, state, Units.row(repo, code, state)) + Vector2(20, 0)


func test_a_draft_is_planted_in_whole_metres_and_replaces_the_last() -> void:
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var d := WarDrafts.of(state, code)
	assert_true(d.is_march())
	assert_almost_eq(d.dest_px(repo).distance_to(_somewhere()), 0.0, 0.01)
	WarDrafts.plant(state, code, WarDraft.halt())
	assert_false(WarDrafts.of(state, code).is_march())
	assert_eq(WarDrafts.codes(state), [code], "one draft a regiment")


func test_strike_and_any() -> void:
	assert_false(WarDrafts.any(state))
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	assert_true(WarDrafts.any(state))
	assert_true(WarDrafts.strike(state, code))
	assert_false(WarDrafts.strike(state, code), "nothing left to strike")
	assert_false(WarDrafts.any(state))


func test_a_draft_stands_for_its_real_order() -> void:
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var req := WarDrafts.of(state, code).orders(repo, state, code)[0]
	assert_eq(req.action_code, "ARMY_MARCH")
	assert_eq(String(req.params["regiment"]), code)
	assert_almost_eq(Vector2(float(req.params["x"]), float(req.params["y"])).distance_to(_somewhere()), 0.0, 0.01)
	WarDrafts.plant(state, code, WarDraft.halt())
	assert_eq(WarDrafts.of(state, code).orders(repo, state, code)[0].action_code, "ARMY_GARRISON")


func test_drafts_survive_a_save_and_a_load() -> void:
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(WarDrafts.codes(back), [code])
	assert_true(WarDraft.same(WarDrafts.of(back, code), WarDrafts.of(state, code)))
	assert_eq(var_to_str(back.to_dict()["war_drafts"]), var_to_str(state.to_dict()["war_drafts"]), "saved again, the same")


func test_an_older_saves_draft_keeps_its_refusal_as_written() -> void:
	var d := state.to_dict()
	d["war_drafts"] = {code: {"order": "garrison", "dest_x_m": 0, "dest_y_m": 0, "tick": 1, "day": 1, "refused": "No road."}}
	var back := GameState.from_dict(d)
	assert_eq(WarDrafts.of(back, code).refused, "No road.")


func test_an_old_save_has_no_drafts() -> void:
	var d := state.to_dict()
	d.erase("war_drafts")
	assert_true(GameState.from_dict(d).war_drafts.is_empty())


func test_a_real_order_sets_the_draft_aside_and_says_so() -> void:
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var actions := ActionSystem.new(repo)
	var req := ActionRequest.make("ARMY_GARRISON", {"regiment": code})
	assert_eq(actions.validate(req, state), Msg.ok())
	var out := actions.execute(req, state)
	assert_false(WarDrafts.any(state))
	var said := (out["effects"] as Array).filter(func(e: Dictionary) -> bool: return String(e.get("metric", "")) == "war_draft")
	assert_eq(said.size(), 1)


func test_an_order_with_no_draft_says_nothing_of_drafts() -> void:
	var out := ActionSystem.new(repo).execute(ActionRequest.make("ARMY_GARRISON", {"regiment": code}), state)
	assert_true((out["effects"] as Array).all(func(e: Dictionary) -> bool: return String(e.get("metric", "")) != "war_draft"))


func test_a_pencilled_halt_is_struck_when_its_column_arrives() -> void:
	ArmyRoute.set_march(repo, state, code, _somewhere())
	WarDrafts.plant(state, code, WarDraft.halt())
	for i: int in 400:
		if not ArmyMarch.march_day(repo, state).is_empty():
			break
	assert_eq(ArmyRoute.order_of(repo, state, code), ArmySystem.ORDER_GARRISON, "it arrived")
	assert_false(WarDrafts.any(state), "a halt with nothing left to halt is gone")


func test_a_march_draft_survives_its_column_arriving() -> void:
	ArmyRoute.set_march(repo, state, code, _somewhere())
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere() + Vector2(10, 0)))
	for i: int in 400:
		if not ArmyMarch.march_day(repo, state).is_empty():
			break
	assert_true(WarDrafts.any(state), "a new route still stands")


func test_the_place_check_ignores_the_purse() -> void:
	var actions := ActionSystem.new(repo)
	state.metrics["treasury"] = 0.0
	var ok := ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": _somewhere().x, "y": _somewhere().y})
	assert_ne(actions.validate(ok, state), Msg.ok(), "the chest is empty")
	assert_eq(actions.validate_place(ok, state), Msg.ok(), "but the place is fine")
	var sea := Vector2(-1, -1)
	for x: int in range(0, 2560, 7):
		if MapEconomy.cell_at(repo, Vector2(x, 5)) < 0:
			sea = Vector2(x, 5)
			break
	var wet := ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": sea.x, "y": sea.y})
	assert_eq(Msg.key_of(actions.validate_place(wet, state)), "order.refused.march_into_sea")


func test_a_quiet_copy_leaves_the_live_border_caches_alone() -> void:
	var realm := repo.resolve_realm("player_realm")
	MapOwnership.outline_of(repo, state, realm)
	var live: Dictionary = state.cache.bucket(&"map_ownership")
	assert_true((live["outline"] as Dictionary).has(realm), "the live cache is warm")
	var copy := GameState.from_dict(state.to_dict())
	MapOwnership.outline_of(repo, copy, realm)
	assert_false(is_same(copy.cache, state.cache), "a copy keeps its own cache")
	assert_true(is_same(state.cache.bucket(&"map_ownership"), live), "the live one is untouched")
	assert_true((live["outline"] as Dictionary).has(realm))
	assert_eq(copy.tick, state.tick)


# --- the supply town on a march draft

func test_a_march_draft_carries_its_supply_town_and_runs_it_first() -> void:
	var town: String = TownStores.realm_towns(repo, state)[0]
	var own := ArmyStores.carry_of(repo, Units.record_or_start(repo, state, code))
	var carry := 10 if own != 10 else 15
	var given := WarDraft.march(repo, _somewhere())
	given.carry(carry)
	given.supply_from(town, 1200)
	WarDrafts.plant(state, code, given)
	var d := WarDrafts.of(state, code)
	assert_eq([d.supply_town, d.supply_rate], [town, 1200])
	var reqs := d.orders(repo, state, code)
	assert_eq(reqs.map(func(r: ActionRequest) -> String: return r.action_code),
		["SUPPLY_POINT_SET", "SUPPLY_CARRY_SET", "ARMY_MARCH"], "supply point, then load, then march")
	assert_eq([String(reqs[0].params["town"]), int(reqs[0].params["rate"]), String(reqs[0].params["regiment"])],
		[town, 1200, code])


func test_the_line_it_has_already_is_no_new_order() -> void:
	var town: String = TownStores.realm_towns(repo, state)[0]
	SupplyLines.order_set(state, code, town, 1000, 1)
	var given := WarDraft.march(repo, _somewhere())
	given.supply_from(town, 1000)
	WarDrafts.plant(state, code, given)
	assert_eq(WarDrafts.of(state, code).orders(repo, state, code).map(
		func(r: ActionRequest) -> String: return r.action_code), ["ARMY_MARCH"])
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	assert_eq(WarDrafts.of(state, code).supply_town, "", "no town named, none kept")


func test_restore_puts_back_and_erases() -> void:
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var given := WarDraft.halt()
	WarDrafts.restore(state, {code: null, "other": given})
	assert_null(WarDrafts.of(state, code), "no draft before: none after")
	assert_true(WarDraft.same(WarDrafts.of(state, "other"), given))
	given.take_post(90, "s1")
	assert_null(WarDrafts.of(state, "other").hold, "it is a copy")


## WarDrafts.review / deploy run headless on the kernel alone (no session).
func test_review_is_raw_and_spends_nothing_then_deploy_sends_it() -> void:
	var actions := TickEngine.new(repo).actions
	WarDrafts.plant(state, code, WarDraft.march(repo, _somewhere()))
	var chest: float = state.metrics["treasury"]
	var r := WarDrafts.review(repo, state, actions)
	var line: Dictionary = r["lines"][0]
	assert_eq(String(line["code"]), code)
	assert_eq(line["refusal"], Msg.ok())
	assert_gt(int(line["gold"]), 0)
	assert_eq(int(r["total"]), int(line["gold"]))
	assert_almost_eq((line["dest_px"] as Vector2).distance_to(_somewhere()), 0.0, 1.0)
	assert_eq(int(line["hold_facing"]), -1, "no front, no hold")
	assert_eq(String(line["supply_town"]), "")
	assert_eq(float(state.metrics["treasury"]), chest, "the review spends nothing")
	var out := WarDrafts.deploy(repo, state, actions)
	assert_eq(out["sent"], [code])
	assert_false(WarDrafts.any(state), "a sent draft is struck")
	assert_almost_eq(chest - float(state.metrics["treasury"]), float(line["gold"]), 1.0,
		"the seal spends what the review measured")
