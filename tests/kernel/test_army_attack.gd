extends GutTest
## A march after a foe (ArmyAttack): it follows him while the crown's men can tell the regiment
## where he is, never a step beyond that, and says in a word why it ends.
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

## Everybody the test does not place stands here, out of the way.
const FAR := Vector2i(1000, 1000)

var repo: DataRepository
var s: GameState
var engine: TickEngine
var code: String
var comrade: String
var foe: String
## Where the regiment sets out: a town's ground with dry land wherever the test sends anybody.
var home: Vector2i


func before_each() -> void:
	repo = SuiteData.flat_ground(SuiteData.repo())
	repo.balance["army_clearance_on"] = 0.0
	s = SuiteData.summoned(repo, SuiteData.campaign(repo, 61042))
	s.tick = 1
	s.day = 10
	s.battles.clear()
	s.ai_hosts.clear()
	var land := Play.land_regiments(repo)
	code = String(land[0])
	comrade = String(land[1])
	foe = String(s.foes.keys()[0])
	s.foes = {foe: s.foes[foe]}
	for unit: String in s.regiments:
		_put(Regiment.edit_of(s, unit), FAR)
	home = _dry_ground()
	_put(Regiment.edit_of(s, code), home)
	_put(Regiment.edit_of(s, foe), home + Vector2i(11000, 0))
	engine = TickEngine.new(repo)


func _dry_ground() -> Vector2i:
	for burg: Dictionary in repo.burgs.values():
		var at := ArmyRoute.pack_to_metres(repo, Vector2(float(burg["x"]), float(burg["y"])))
		var dry := func(by: Vector2i) -> bool: 
			return Msg.is_ok(ActionValidators.place_refusal(repo, Units.row(repo, code, s),
				ArmyRoute.metres_to_pack(repo, at + by), "off_map", "sea"))
		if [Vector2i.ZERO, Vector2i(11000, 0), Vector2i(8000, 8000), Vector2i(0, 20000), Vector2i(0, 40000)].all(dry):
			return at
	return Vector2i.ZERO


func after_each() -> void:
	MarchPath.forget()


func _put(e: Regiment, at: Vector2i) -> void:
	e.x_m = at.x
	e.y_m = at.y
	e.dest_x_m = at.x
	e.dest_y_m = at.y
	e.order = ArmySystem.ORDER_GARRISON
	for key: String in ["departure", "route_m", "waypoints_m"]:
		e.march_part().unset(key)
	e.unset("camp_town")
	e.camp_state = Regiment.from_dict({"camp_state": {"phase": CampSystem.NONE}}).camp_state


func _attack() -> void:
	var at := Units.at_m(repo, s, code)
	s.king_state["x_m"] = at.x   # the king beside it: no courier's ride
	s.king_state["y_m"] = at.y
	var out := engine.actions.execute(ActionRequest.make("ARMY_MARCH", {"regiment": code, "foe": foe}), s)
	assert_true(out.ok, str(out.to_dict()))
	assert_eq(ArmyAttack.foe_of(s, code), foe, "the regiment is after him")


## The news of the attack's end in one day's play, [] while it goes on.
func _day() -> Array:
	var out := engine.resolve_day(s)
	assert_eq(String(out["status"]), "complete", str(out.get("error", "")))
	return (out["journal"]["reports"] as Array).filter(func(r: Dictionary) -> bool:
		return String(r["kind"]) == TickEngine.ATTACK_ENDED).map(func(r: Dictionary) -> String: return String(r["said"]["key"]))


func _dest() -> Vector2i:
	return Vector2i(s.regiments[code].dest_x_m, s.regiments[code].dest_y_m)


func test_it_follows_the_foe_it_sees() -> void:
	_attack()
	var moved := home + Vector2i(8000, 8000)
	_put(Regiment.edit_of(s, foe), moved)
	assert_eq(ArmyAttack.follow_day(repo, s), [])
	assert_eq(_dest(), moved)
	assert_eq(ArmyAttack.foe_of(s, code), foe)


func test_out_of_sight_it_goes_to_the_last_place_he_was_seen_and_stops() -> void:
	_attack()
	var seen := Units.at_m(repo, s, foe)
	_put(Regiment.edit_of(s, foe), home + Vector2i(300000, 0))
	var said: Array = []
	for i in 8:
		said = _day()
		assert_eq(_dest(), seen, "it never learns where the hidden foe is")
		if not said.is_empty():
			break
	assert_eq(said, ["news.army.attack_lost"])
	assert_eq(Units.at_m(repo, s, code), seen)
	assert_eq(ArmyAttack.foe_of(s, code), "")
	assert_eq(ArmyRoute.order_of(repo, s, code), ArmySystem.ORDER_GARRISON)


func test_a_comrade_near_by_reports_him_and_a_distant_one_does_not() -> void:
	_attack()
	var there := home + Vector2i(0, 20000)
	_put(Regiment.edit_of(s, foe), there)
	_put(Regiment.edit_of(s, comrade), home + Vector2i(0, 10000))
	ArmyAttack.follow_day(repo, s)
	assert_eq(_dest(), there)
	var further := home + Vector2i(0, 40000)
	_put(Regiment.edit_of(s, foe), further)
	_put(Regiment.edit_of(s, comrade), home + Vector2i(0, 32000))
	ArmyAttack.follow_day(repo, s)
	assert_eq(_dest(), there, "the crown sees him, but nobody near enough tells this regiment")


func test_it_ends_with_the_foe() -> void:
	_attack()
	s.foes.erase(foe)
	assert_eq(_day(), ["news.army.attack_destroyed"])
	assert_eq(ArmyAttack.foe_of(s, code), "")
	assert_eq(ArmyRoute.order_of(repo, s, code), ArmySystem.ORDER_GARRISON)


## The home of a garrison driven out of a town is that of the host that left it.
func test_it_ends_when_he_is_home() -> void:
	var host := String(repo.raid_hosts[0]["host_code"])
	var garrison := EnemyGarrison.key_of(host, "castleton")
	s.ai_hosts[host] = HostMind.from_dict({"mode": EnemyAi.MODE_RETREAT})
	s.ai_hosts[garrison] = HostMind.from_dict({"parent": host, "mode": EnemyAi.MODE_RETREAT})
	var there := Units.at_m(repo, s, foe)
	for of: String in [host, garrison]:
		_put(Regiment.edit_of(s, foe), there)
		_attack()
		Regiment.edit_of(s, foe).host = of
		assert_eq(ArmyAttack.follow_day(repo, s), [], "a foe on his way home is still followed: " + of)
		_put(Regiment.edit_of(s, foe), EnemyAi.home_m(repo, s, host) + Vector2i(8800, 0))   # an outer place of its camp
		Regiment.edit_of(s, foe).order = ArmySystem.ORDER_MARCH
		assert_eq(ArmyAttack.follow_day(repo, s), [], "nor is he home while he marches through it: " + of)
		Regiment.edit_of(s, foe).order = ArmySystem.ORDER_GARRISON
		assert_eq(ArmyAttack.follow_day(repo, s).map(func(m: Dictionary) -> String: return String(m["key"])), ["news.army.attack_foe_home"], of)


func test_any_other_order_ends_it() -> void:
	var aside := ArmyRoute.metres_to_pack(repo, home + Vector2i(0, 20000))
	for order: Dictionary in [{"action": "ARMY_GARRISON", "params": {}}, {"action": "ARMY_MARCH", "params": {"x": aside.x, "y": aside.y}}]:
		_attack()
		var params: Dictionary = (order["params"] as Dictionary).merged({"regiment": code})
		assert_true(bool(engine.actions.execute(ActionRequest.make(String(order["action"]), params), s).ok))
		assert_eq(ArmyAttack.foe_of(s, code), "", String(order["action"]))


func test_reaching_him_it_fights_and_is_after_nobody() -> void:
	_attack()
	for i in 5:
		if String(engine.resolve_day(s)["status"]) == "blocked":
			break   # the day waits on the king: the hosts have met
	assert_ne(BattleRules.side_of(BattleSystem.battle_of(s, code), foe), "", "it met him")
	ArmyAttack.follow_day(repo, s)
	assert_eq(ArmyAttack.foe_of(s, code), "")


func test_a_foe_nobody_sees_cannot_be_attacked() -> void:
	_put(Regiment.edit_of(s, foe), home + Vector2i(300000, 0))
	var why := engine.actions.validate(ActionRequest.make("ARMY_MARCH", {"regiment": code, "foe": foe}), s)
	assert_eq(String(why.get("key", "")), "order.refused.attack_unseen")


func test_the_save_keeps_whom_it_is_after() -> void:
	_attack()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(ArmyAttack.foe_of(back, code), foe)


func test_a_halt_behind_a_comrade_is_no_news_while_it_follows_the_foe() -> void:
	_attack()
	Regiment.edit_of(s, code).march_part().halted_by = comrade
	assert_eq(ArmyMarch.arrival_headline(repo, s, code), "")
	Regiment.edit_of(s, code).unset("follow_foe")
	assert_eq(ArmyMarch.arrival_headline(repo, s, code)["key"], "news.army.halt_short")
