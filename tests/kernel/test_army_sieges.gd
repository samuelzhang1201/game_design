extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The king besieges a town by an area task (ArmySieges): his regiments march to camps before it and
## the siege opens with the first of them; a recall or a newer order takes them out of it; a town
## nobody defends is entered, taken and held.

var repo: DataRepository
var s: GameState
var engine: TickEngine
var town := ""
var near := ""   ## of the king's two regiments the one that starts nearer
var far := ""


func before_each() -> void:
	repo = SuiteData.open_country(SuiteData.repo())
	s = SuiteData.campaign(repo, 7)
	s.ai_hosts.clear()
	s.foes.clear()
	s.battles.clear()
	engine = TickEngine.new(repo)
	town = _enemy_town()
	var kings := Play.land_regiments(repo, 200).filter(func(c: String) -> bool: return HouseMen.is_kings(repo, s, c))
	near = kings[0]
	far = kings[1]
	var at := Play.town_m(repo, town)
	Play.park_army(repo, s, at)
	Play.place(repo, s, near, at + Vector2i(26000, 0), ArmySystem.ORDER_GARRISON)
	Play.place(repo, s, far, at + Vector2i(60000, 0), ArmySystem.ORDER_GARRISON)
	s.king_state.x_m = at.x + 40000
	s.king_state.y_m = at.y
	repo.balance["king_command_radius_m"] = 100000.0
	s.metrics["treasury"] = 1000


## An open town of the raider's with people and no regiment, that the crown has a report of.
func _enemy_town() -> String:
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		if MapOwnership.town_holder(repo, s, code) == repo.resolve_realm("raider_realm") and repo.burgs[code].works() == "town" \
				and TownMilitia.standing_at(repo, s, code, repo.resolve_realm("raider_realm")).is_empty() \
				and not SiegeSystem.taken_cells(repo, s, code).is_empty():
			_report(code)
			return code
	return ""


func _report(code: String) -> void:
	var facts: Array[Missive.Fact] = [Missive.Span.new("town_people", Msg.make("letter.label.siege"), 5000, 9000)]
	MissiveLog.add(repo, s, Missive.new("spy", "credible", s.absolute_day(), MapTargets.on_map(repo, MapTarget.burg(code)),
		Msg.make("letter.title.king_report"), facts))
	assert_true(ArmyTasks.known_town(repo, s, code), "the crown knows of " + code)


func _order(target: String, codes: Array) -> ActionRequest:
	var at := Play.town_m(repo, target)
	return ActionRequest.make("ARMY_TASK", {"request_id": "r%d" % s.army_tasks.size(), "kind": "siege", "unit_codes": codes,
		"center_x_m": at.x, "center_y_m": at.y, "radius_m": 1000, "known_target_id": target, "encounter_policy": ""})


func _besiege(codes: Array) -> ArmyTask:
	var actions := ActionSystem.new(repo)
	var order := _order(town, codes)
	assert_eq(actions.validate(order, s), Msg.ok())
	actions.execute(order, s)
	return s.army_tasks[s.army_tasks.keys().back()]


func _day() -> void:
	assert_eq(Play.day(engine, s, true).status, "complete")


func _record() -> Siege:
	return Siege.at_town(s, town)


## Days until the town's siege has opened.
func _until_open() -> void:
	for _i: int in 10:
		if _record() != null:
			return
		_day()
	assert_not_null(_record(), "the siege opened")


func _phase(task: ArmyTask, code: String) -> String:
	return s.army_tasks[task.id].units[code].phase


func test_only_a_known_town_of_a_realm_at_war_can_be_besieged() -> void:
	var actions := ActionSystem.new(repo)
	var own: String = TownStores.realm_towns(repo, s)[0]
	assert_eq(actions.validate(_order(own, [near]), s), Msg.make("order.refused.task_siege_no_enemy", {"town": own}))
	var peaceful := ""
	var player := repo.resolve_realm("player_realm")
	var unknown := ""
	for code: String in repo.burgs:
		var holder := MapOwnership.town_holder(repo, s, code)
		if peaceful == "" and holder != player and holder != "" and not RealmFeuds.new(repo).at_war(player, holder):
			peaceful = code
		if unknown == "" and holder == repo.resolve_realm("raider_realm") and not ArmyTasks.known_town(repo, s, code):
			unknown = code
	_report(peaceful)
	assert_eq(actions.validate(_order(peaceful, [near]), s), Msg.make("order.refused.task_siege_no_enemy", {"town": peaceful}))
	assert_eq(actions.validate(_order(unknown, [near]), s), Msg.make("order.refused.task_siege_no_town"))


func test_the_order_is_paid_and_the_regiments_camp_before_the_town() -> void:
	var before := float(s.metrics["treasury"])
	var task := _besiege([near, far])
	assert_almost_eq(float(s.metrics["treasury"]), before - OrderCost.gold_of(repo, "ARMY_TASK"), 0.01)
	_day()
	assert_eq(s.regiments[near].order, ArmySystem.ORDER_MARCH)
	assert_eq(_phase(task, near), ArmyTask.Member.TRAVELLING)
	_until_open()
	var rec := _record()
	assert_eq([rec.attacker, rec.defender, rec.task_id], [repo.resolve_realm("player_realm"), repo.resolve_realm("raider_realm"), task.id])
	assert_eq(rec.units, [near, far] if near < far else [far, near], "the one on the road is of the siege as well")
	assert_true(SiegeGround.deployed_at(repo, s, near, town))
	assert_false(CampSlots.in_reach(repo, town, s.regiments[near].at()), "outside its walls")
	assert_false(ArmyGround.defenders_of(repo, s, town).is_empty(), "its militia has risen")
	_day()
	assert_eq(_phase(task, near), ArmyTask.Member.BESIEGING)
	for _i: int in 6:
		_day()
	assert_eq(_phase(task, far), ArmyTask.Member.BESIEGING)
	assert_eq(SiegeGround.stationed(repo, s, Siege.of_town(s, town)).size(), 2)
	assert_gt(_record().days, 1, "its days are counted with no host in the field")
	assert_true(s.battles.is_empty(), "nobody storms without an order")


func test_a_save_in_the_middle_plays_on_alike() -> void:
	_besiege([near, far])
	for cut: int in 3:
		_day()
		var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
		var kept := s
		for _i: int in 2:
			_day()
		var straight := SaveLoad.state_hash(s)
		s = saved
		for _i: int in 2:
			_day()
		assert_eq(SaveLoad.state_hash(s), straight, "saved on day %d" % (cut + 1))
		s = kept


func test_a_recall_lifts_the_siege() -> void:
	var task := _besiege([near])
	_until_open()
	var actions := ActionSystem.new(repo)
	actions.execute(ActionRequest.make("ARMY_TASK_CANCEL", {"request_id": "home", "task_id": task.id}), s)
	_day()
	assert_null(_record(), "nobody besieges the town")
	assert_true(ArmyGround.defenders_of(repo, s, town).is_empty(), "its militia went home")
	assert_eq(_lifted(), ["recalled"])


func _lifted() -> Array:
	return engine.day_siege.filter(func(e: Dictionary) -> bool: return e["kind"] == "siege_ours_lifted").map(
		func(e: Dictionary) -> String: return e["why"])


func test_a_newer_order_takes_a_regiment_out_of_the_siege() -> void:
	var task := _besiege([near, far])
	_until_open()
	var away := Play.town_m(repo, town) + Vector2i(90000, 0)
	var actions := ActionSystem.new(repo)
	var march := ActionRequest.make("ARMY_MARCH", {"regiment": near, "x_m": away.x, "y_m": away.y})
	assert_eq(actions.validate(march, s), Msg.ok())
	actions.execute(march, s)
	_day()
	assert_eq(_record().units, [far])
	assert_eq(s.army_tasks[task.id].units[near].status, ArmyTask.Member.CANCELLED)
	for _i: int in 3:
		_day()
	assert_eq(Vector2i(s.regiments[near].dest_x_m, s.regiments[near].dest_y_m), away, "and it is not called back")


## The couriers of a march and of a siege can overtake each other: the later given stands.
func test_an_older_order_that_comes_late_is_set_aside() -> void:
	var task := _besiege([near])
	var late := Courier.new(s.regiments[near].order_id - 1, "", near)
	var away := Play.town_m(repo, town) + Vector2i(90000, 0)
	assert_eq(CourierArrivals.deliver_one(repo, s, late, CourierOrder.March.new(away)).type, Delivery.STALE)
	assert_eq(ArmyTasks.besieging(s, near), town)
	Regiment.edit_of(s, near).order_id += 10
	ArmyTasks.issue(repo, s, _order(town, [near]).params.merged({"id": task.id}))
	late = Courier.new(s.regiments[near].order_id - 1, "", near)
	assert_eq(CourierArrivals.deliver_one(repo, s, late, CourierOrder.AreaWarrant.new(task.id, 2)).type, Delivery.STALE)
	assert_eq(ArmyTasks.besieging(s, near), "", "the march it obeys was given after the siege")


func test_a_town_nobody_defends_is_entered_and_held() -> void:
	repo.town_militia.clear()
	var task := _besiege([near, far])
	for _i: int in 12:
		if s.occupations.has(town):
			break
		_day()
	var player := repo.resolve_realm("player_realm")
	assert_eq(MapOwnership.town_holder(repo, s, town), player, "taken")
	assert_null(_record())
	for _i: int in 8:
		_day()
	assert_eq(MapOwnership.town_holder(repo, s, town), player, "and held")
	assert_eq([_phase(task, near), _phase(task, far)], [ArmyTask.Member.DONE, ArmyTask.Member.DONE])
	assert_true(near in ArmyGround.garrison_of(repo, s, town), "its garrison now")
