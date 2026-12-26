extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
const Play := preload("res://tests/invasion_play.gd")
## The king besieges a town by an area task (ArmySieges): his regiments march to camps before it and
## the siege opens with the first of them; a recall or a newer order takes them out of it; a town
## nobody defends is entered, taken and held.

var siege: CrownSiege
var repo: DataRepository
var town := ""
var near := ""
var far := ""


func before_each() -> void:
	siege = CrownSiege.new()
	repo = siege.repo
	town = siege.town
	near = siege.near
	far = siege.far


func _phase(task: ArmyTask, code: String) -> String:
	return siege.state.army_tasks[task.id].units[code].phase


func test_only_a_known_town_of_a_realm_at_war_can_be_besieged() -> void:
	var actions := ActionSystem.new(repo)
	var own: String = TownStores.realm_towns(repo, siege.state)[0]
	assert_eq(actions.validate(siege.order(own, [near]), siege.state), Msg.make("order.refused.task_siege_no_enemy", {"town": own}))
	var peaceful := ""
	var player := repo.resolve_realm("player_realm")
	var unknown := ""
	for code: String in repo.burgs:
		var holder := MapOwnership.town_holder(repo, siege.state, code)
		if peaceful == "" and holder != player and holder != "" and not RealmFeuds.new(repo).at_war(player, holder):
			peaceful = code
		if unknown == "" and holder == repo.resolve_realm("raider_realm") and not ArmyTasks.known_town(repo, siege.state, code):
			unknown = code
	siege.report(peaceful)
	assert_eq(actions.validate(siege.order(peaceful, [near]), siege.state), Msg.make("order.refused.task_siege_no_enemy", {"town": peaceful}))
	assert_eq(actions.validate(siege.order(unknown, [near]), siege.state), Msg.make("order.refused.task_siege_no_town"))


func test_the_order_is_paid_and_the_regiments_camp_before_the_town() -> void:
	var before := float(siege.state.metrics["treasury"])
	var task := siege.besiege([near, far])
	assert_almost_eq(float(siege.state.metrics["treasury"]), before - OrderCost.gold_of(repo, "ARMY_TASK"), 0.01)
	siege.day()
	assert_eq(siege.state.regiments[near].order, ArmySystem.ORDER_MARCH)
	assert_eq(_phase(task, near), ArmyTask.Member.TRAVELLING)
	siege.until_open()
	var rec := siege.record()
	assert_eq([rec.attacker, rec.defender, rec.task_id], [repo.resolve_realm("player_realm"), repo.resolve_realm("raider_realm"), task.id])
	assert_eq(rec.units, [near, far] if near < far else [far, near], "the one on the road is of the siege as well")
	assert_true(SiegeGround.deployed_at(repo, siege.state, near, town))
	assert_false(CampSlots.in_reach(repo, town, siege.state.regiments[near].at()), "outside its walls")
	assert_false(ArmyGround.defenders_of(repo, siege.state, town).is_empty(), "its militia has risen")
	siege.day()
	assert_eq(_phase(task, near), ArmyTask.Member.BESIEGING)
	for _i: int in 6:
		siege.day()
	assert_eq(_phase(task, far), ArmyTask.Member.BESIEGING)
	assert_eq(SiegeGround.stationed(repo, siege.state, Siege.of_town(siege.state, town)).size(), 2)
	assert_gt(siege.record().days, 1, "its days are counted with no host in the field")
	assert_true(siege.state.battles.is_empty(), "nobody storms without an order")


func test_a_regiment_halted_behind_a_camp_on_the_road_camps_with_the_others() -> void:
	siege.besiege([near, far])
	siege.until_open()
	siege.day()
	# from the north: to the south the next town's regiment is quartered
	var outside := Play.town_m(repo, town) - Vector2i(0, int(repo.bal("army_spread_reach_m")) + 1500)
	Play.place(repo, siege.state, far, outside, ArmySystem.ORDER_GARRISON)
	siege.day()
	assert_ne(siege.state.regiments[far].order, ArmySystem.ORDER_GARRISON, "nobody of the siege stands in its way: it marches")
	Play.place(repo, siege.state, far, outside, ArmySystem.ORDER_GARRISON)
	Regiment.edit_of(siege.state, far).march.halted_by = near
	siege.day()
	assert_true(SiegeGround.deployed_at(repo, siege.state, far, town), "before the town")
	assert_eq(SiegeGround.stationed(repo, siege.state, Siege.of_town(siege.state, town)).size(), 2, "and its men count")
	var at := siege.state.regiments[far].at()
	assert_true(CampSlots.is_clear(repo, ArmyGround.held_taken(repo, siege.state, far), at,
		CampSlots.unit_radius(repo, Units.row(repo, far, siege.state))), "clear of everybody")
	siege.day()
	assert_eq(_phase(siege.state.army_tasks.values().back(), far), ArmyTask.Member.BESIEGING)


func test_a_save_in_the_middle_plays_on_alike() -> void:
	siege.besiege([near, far])
	for cut: int in 3:
		siege.day()
		var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(siege.state.to_dict())))
		var kept := siege.state
		for _i: int in 2:
			siege.day()
		var straight := SaveLoad.state_hash(siege.state)
		siege.state = saved
		for _i: int in 2:
			siege.day()
		assert_eq(SaveLoad.state_hash(siege.state), straight, "saved on day %d" % (cut + 1))
		siege.state = kept


func test_a_recall_lifts_the_siege() -> void:
	var task := siege.besiege([near])
	siege.until_open()
	assert_eq(siege.give(ActionRequest.make("ARMY_TASK_CANCEL", {"request_id": "home", "task_id": task.id})), Msg.ok())
	siege.day()
	assert_null(siege.record(), "nobody besieges the town")
	assert_true(ArmyGround.defenders_of(repo, siege.state, town).is_empty(), "its militia went home")
	assert_eq(_lifted(), ["recalled"])


func _lifted() -> Array:
	return siege.engine.day_siege.filter(func(e: Dictionary) -> bool: return e["kind"] == "siege_ours_lifted").map(
		func(e: Dictionary) -> String: return e["why"])


func test_a_newer_order_takes_a_regiment_out_of_the_siege() -> void:
	var task := siege.besiege([near, far])
	siege.until_open()
	var away := Play.town_m(repo, town) + Vector2i(90000, 0)
	var on_map := MapCoords.metres_to_pack(repo, away)
	assert_eq(siege.give(ActionRequest.make("ARMY_MARCH", {"regiment": near, "x": on_map.x, "y": on_map.y})), Msg.ok())
	siege.day()
	assert_eq(siege.record().units, [far])
	assert_eq(siege.state.army_tasks[task.id].units[near].status, ArmyTask.Member.CANCELLED)
	for _i: int in 3:
		siege.day()
	assert_eq(Vector2i(siege.state.regiments[near].dest_x_m, siege.state.regiments[near].dest_y_m), away, "and it is not called back")


## The couriers of a march and of a siege can overtake each other: the later given stands.
func test_an_older_order_that_comes_late_is_set_aside() -> void:
	var task := siege.besiege([near])
	var late := Courier.new(siege.state.regiments[near].order_id - 1, "", near)
	var away := Play.town_m(repo, town) + Vector2i(90000, 0)
	assert_eq(CourierArrivals.deliver_one(repo, siege.state, late, CourierOrder.March.new(away)).type, Delivery.STALE)
	assert_eq(ArmyTasks.besieging(siege.state, near), town)
	Regiment.edit_of(siege.state, near).order_id += 10
	ArmyTasks.issue(repo, siege.state, siege.order(town, [near]).params.merged({"id": task.id}))
	late = Courier.new(siege.state.regiments[near].order_id - 1, "", near)
	assert_eq(CourierArrivals.deliver_one(repo, siege.state, late, CourierOrder.AreaWarrant.new(task.id, 2)).type, Delivery.STALE)
	assert_eq(ArmyTasks.besieging(siege.state, near), "", "the march it obeys was given after the siege")


func test_a_town_nobody_defends_is_entered_and_held() -> void:
	repo.town_militia.clear()
	var task := siege.besiege([near, far])
	for _i: int in 12:
		if siege.state.occupations.has(town):
			break
		siege.day()
	var player := repo.resolve_realm("player_realm")
	assert_eq(MapOwnership.town_holder(repo, siege.state, town), player, "taken")
	assert_null(siege.record())
	for _i: int in 8:
		siege.day()
	assert_eq(MapOwnership.town_holder(repo, siege.state, town), player, "and held")
	assert_eq([_phase(task, near), _phase(task, far)], [ArmyTask.Member.DONE, ArmyTask.Member.DONE])
	assert_true(near in ArmyGround.garrison_of(repo, siege.state, town), "its garrison now")


func test_a_siege_pencilled_on_the_table_is_sealed_as_the_order() -> void:
	for code: String in [near, far]:
		var draft := WarDraft.siege(repo, town)
		draft.carry(20)
		WarDrafts.plant(siege.state, code, draft)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(siege.state.to_dict())))
	assert_true(WarDraft.same(WarDraft.of(back, near), WarDraft.of(siege.state, near)), "a save keeps it")
	var actions := ActionSystem.new(repo)
	var review := WarDrafts.review(repo, siege.state, actions)
	assert_eq(review.lines.map(func(l: WarDrafts.Line) -> Dictionary: return l.refusal), [Msg.ok(), Msg.ok()])
	var chest := float(siege.state.metrics["treasury"])
	var sealed := WarDrafts.deploy(repo, siege.state, actions)
	assert_eq(sealed.refused, {} as Dictionary[String, Dictionary])
	assert_almost_eq(chest - float(siege.state.metrics["treasury"]), float(review.total), 0.5, "at the price reviewed")
	assert_eq([ArmyTasks.besieging(siege.state, near), ArmyTasks.besieging(siege.state, far)], [town, town])
	siege.until_open()
	assert_eq(siege.record().units.size(), 2, "both orders are one siege")


func test_an_order_to_besiege_sets_a_pencilled_march_aside() -> void:
	WarDrafts.plant(siege.state, near, WarDraft.halt())
	siege.besiege([near])
	assert_null(WarDraft.of(siege.state, near))


## A rebel town comes back to the crown when its revolt ends; the siege of it ends with it.
func test_a_town_that_becomes_the_crowns_is_besieged_no_more() -> void:
	var task := siege.besiege([near])
	siege.until_open()
	MapOwnership.set_owner(repo, siege.state, repo.burgs[town].province_code, repo.resolve_realm("player_realm"), "test: given back")
	siege.day()
	assert_null(siege.record())
	assert_eq(_lifted(), ["lost"], "nobody called them away")
	assert_true(ArmyGround.defenders_of(repo, siege.state, town).filter(func(c: String) -> bool: return Units.is_foe(siege.state, c)).is_empty())
	siege.day()
	assert_eq(_phase(task, near), ArmyTask.Member.DONE)


## The enemy standing by his town neither stops them on the road to their camps nor meets them there.
func test_a_town_with_a_garrison_is_shut_in_without_a_battle() -> void:
	siege.at_a_garrisoned_town()
	var garrison := TownMilitia.standing_at(repo, siege.state, siege.town, repo.resolve_realm("raider_realm"))
	siege.besiege([near, far])
	for _i: int in 10:
		if siege.record() != null:
			break
		siege.day()
		assert_eq(siege.state.battles, [], "the garrison has seen them and is in the field: they pass it by")
	var rec := siege.record()
	assert_not_null(rec, "the first of them reached a camp")
	if rec == null:
		return
	assert_eq(rec.woken, garrison)
	for _i: int in 5:
		siege.day()
	assert_eq(SiegeGround.stationed(repo, siege.state, Siege.of_town(siege.state, siege.town)).size(), 2)
	assert_eq(siege.state.battles, [])


## The order can find a regiment in a battle or on its way out of one: it goes when that is over, and its
## task says from the first day what it is about.
func test_the_order_finds_a_regiment_that_leaves_a_battle() -> void:
	var task := siege.besiege([near])
	Regiment.edit_of(siege.state, near).tie.disengaging = 1
	ArmyTasks.step_day(repo, siege.state)
	assert_eq(Msg.key_of(siege.state.army_tasks[task.id].units[near].reason), "army.task.siege_travelling")
	assert_ne(siege.state.regiments[near].order, ArmySystem.ORDER_MARCH, "it does not march yet")
	Regiment.edit_of(siege.state, near).tie.unset("disengaging")
	siege.until_open()
	assert_eq(_phase(siege.state.army_tasks[task.id], near), ArmyTask.Member.BESIEGING)
	for line in siege.state.army_tasks[task.id].history:
		assert_false(Msg.is_blank(line.reason), "every line of its history says something: " + line.status)


## The next town's garrison camps within reach of this one, and defends its own alone.
func test_a_garrison_defends_no_town_but_its_own() -> void:
	var raider := repo.resolve_realm("raider_realm")
	var beside := func(code: String) -> bool:
		return siege.state.foes[code].garrison_of != town and SiegeGround.at_town(repo, siege.state, code, town)
	siege.besiege([near])
	siege.day()
	var met := siege.state.foes.keys().filter(beside)
	assert_false(met.is_empty(), "the crown has met some")
	for code: String in met:
		assert_false(code in ArmyGround.defenders_of(repo, siege.state, town))
		assert_has(ArmyGround.defenders_of(repo, siege.state, siege.state.foes[code].garrison_of), code)
		assert_eq(ArmySystem.realm_of(repo, code, siege.state), raider)


## The council judges the king's sieges as his marches: one choice about war a month, however many
## regiments he sends, and none where he wins back a town of the realm.
func test_the_council_judges_a_siege_once_a_month() -> void:
	var state := siege.state
	var moved := func() -> int:
		var lines := 0
		for seat: String in state.council:
			lines += state.characters[state.council[seat]].opinion_log.size()
		return lines
	var before: int = moved.call()
	siege.besiege([near])
	var once: int = moved.call()
	assert_gt(once, before, "a siege abroad is a choice about war")
	siege.besiege([far])
	assert_eq(moved.call(), once, "the second regiment is the same choice")
	var own := repo.resolve_realm("player_realm")
	state.tick += 1
	state.occupations[town] = Occupation.make(town, repo.resolve_realm("raider_realm"), own, "", "", "", state.absolute_day(), {})
	siege.besiege([near])
	assert_eq(moved.call(), once, "his own town won back moves nobody")


## A war is a host on the march, and the stance follows it: the king's siege makes its realm an Enemy,
## as that realm's own host over the border does, and it stays one for a while after.
func test_the_besieged_realm_is_an_enemy() -> void:
	var raider := repo.resolve_realm("raider_realm")
	assert_eq(ForeignCourts.band(siege.state, raider), "Neutral")
	siege.besiege([near])
	siege.until_open()
	siege.day()
	assert_eq(ForeignCourts.band(siege.state, raider), "Enemy")
	assert_eq(ForeignCourts.standing(siege.state, raider), int(repo.bal("standing_host_cross")))
	var told := siege.state.realms[raider].log.filter(func(e: Change.Entry) -> bool:
		return e.reason == Msg.make("realm.reason.town_besieged", {"town": town}))
	assert_eq(told.size(), 1, "told once, however long it lasts")
	siege.state.sieges.clear()
	assert_true(ForeignCourts.locked(repo, siege.state, raider), "not forgotten the day after")


## A regiment told to win back a town of the realm stands on the realm's own ground, and is not idle.
func test_a_besieger_is_not_sent_home_as_idle() -> void:
	var own := repo.resolve_realm("player_realm")
	MapOwnership.set_owner(repo, siege.state, Units.province_of_code(repo, siege.state, near), own, "a test")
	MapOwnership.set_owner(repo, siege.state, repo.province_of_burg(town), own, "a test")
	siege.state.occupations[town] = Occupation.make(town, repo.resolve_realm("raider_realm"), own, "", "", "", siege.state.absolute_day(), {})
	var idle := func() -> Array:
		return IdleRegiments.of(repo, siege.state).map(func(u: ArmyPay.Upkeep) -> String: return u.code)
	assert_has(idle.call(), near)
	siege.besiege([near])
	assert_does_not_have(idle.call(), near)
