extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A unit in a battle holds its cell's block: its blocker radius is the larger of its arm radius
## (infantry 1140 m) and half of battle_cell_m (3000 m), so a column outside the battle keeps clear
## of the ground it fights on. Hand-computed.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.flat_ground(SuiteData.repo())
	for key in repo.weather_odds:
		repo.weather_odds[key] = {"clear": 1, "rain": 0, "mud": 0, "snow": 0, "blizzard": 0}
	for g in repo.army_town_reach:
		repo.army_town_reach[g] = 0.0
	Weather.forget()


func _mine() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1" and MapRegiments.regiment_arm(repo, r) == "infantry" \
				and ArmySystem.headcount(repo, r) >= 400:
			out.append(String(r["regiment_code"]))
	out.sort()
	return out


func _alone(keep: Array) -> GameState:
	var s := SuiteData.campaign(repo, 7)
	for c: String in s.army_roster.keys():
		if not c in keep:
			s.army_roster.erase(c)
			s.regiments.erase(c)
			s.foes.erase(c)
	for t: String in s.town_seat.keys():
		if not String(s.town_seat[t]) in keep:
			s.town_seat.erase(t)
	return s


func _stand(s: GameState, code: String, at: Vector2i) -> void:
	var e := Regiment.edit_of(s, code)
	e.x_m = at.x
	e.y_m = at.y
	e.dest_x_m = at.x
	e.dest_y_m = at.y
	e.order = ArmySystem.ORDER_STANDBY
	e.camp_town = ""
	e.march_part().unset("route_m")


func _in_battle(s: GameState, code: String) -> void:
	s.battles = [{"id": 1, "att": [code], "def": [], "rounds": 0, "town": "", "actions": {}}]


func _radius(s: GameState, code: String) -> int:
	return MarchGround.of(repo, s).unit(code).radius


func _lone() -> GameState:
	var s := _alone([_mine()[0]])
	_stand(s, _mine()[0], Vector2i.ZERO)
	return s


func test_a_unit_in_a_battle_holds_half_a_cell() -> void:
	var s := _lone()
	_in_battle(s, _mine()[0])
	assert_eq(_radius(s, _mine()[0]), 1500, "half of 3000, more than its arm's 1140")


func test_a_wider_arm_keeps_its_own_radius_in_a_battle() -> void:
	for arm: String in repo.army_clearance:
		repo.army_clearance[arm] = 2200
	var s := _lone()
	_in_battle(s, _mine()[0])
	assert_eq(_radius(s, _mine()[0]), 2200)


func test_no_battle_keeps_the_arm_radius() -> void:
	assert_eq(_radius(_lone(), _mine()[0]), 1140)


func test_the_block_ends_with_the_battle_or_the_retreat() -> void:
	var q := String(_mine()[0])
	var s := _lone()
	_in_battle(s, q)
	Regiment.edit_of(s, q).tie_part().battle_retreat = true
	assert_eq(_radius(s, q), 1140, "a unit on its way out leaves its block")
	Regiment.edit_of(s, q).tie_part().unset("battle_retreat")
	assert_eq(_radius(s, q), 1500)
	s.battles.clear()
	assert_eq(_radius(s, q), 1140)


func _passer_detours(fighting: bool) -> bool:
	var ids := _mine()
	var q: String = ids[0]
	var r: String = ids[1]
	var s := _alone([q, r])
	for arm: String in repo.army_speed:
		repo.army_speed[arm] = 3
	var reg := Units.row(repo, r)
	var o := ArmyRoute.pack_to_metres(repo, Vector2(float(reg["x"]), float(reg["y"])))
	_stand(s, q, o + Vector2i(10000, 2500))
	_stand(s, r, o)
	if fighting:
		_in_battle(s, q)
	ArmyRoute.set_march_m(repo, s, r, o + Vector2i(20000, 0))
	for day: int in 6:                       # the disc comes into the day's walk after a few days
		ArmyMarch.march_day(repo, s)
		s.day = mini(s.day + 1, Calendar.DAYS_PER_TICK)
		if not (s.regiments[r].march_read().route_m as Array).is_empty():
			return true
	return false


func test_a_passer_by_goes_round_a_battle_and_straight_past_a_lone_unit() -> void:
	assert_false(_passer_detours(false), "2500 m off a unit of 1140 + 1140: straight")
	assert_true(_passer_detours(true), "its block reaches 1500, so 1140 + 1500 > 2500: round")
