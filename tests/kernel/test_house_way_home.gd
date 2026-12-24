extends GutTest
## HouseWayHome (ECONOMY_SYSTEM.md §5.2): a house's regiment that an enemy stops on its way home.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

var data: DataRepository
var s: GameState
var engine: TickEngine
var code := ""      # a regiment of Harrow's, sent home
var home := Vector2i.ZERO
var barrier := ""   # a Corwyn regiment, standing in its road
var keeper := ""    # another, at its home town: no way leads round it


func before_each() -> void:
	data = SuiteData.flat_ground(SuiteData.repo())
	for arm: String in data.army_speed:
		data.army_speed[arm] = 100
	s = SuiteData.campaign(data, 44)
	engine = TickEngine.new(data)
	HouseLevies.ensure(data, s)
	for c: String in HouseLevies.regiments_of(data, s, "Harrow"):
		if ArmyGround.seated_in(data, s, c) == "":
			code = c
			break
	home = HouseWayHome.home_m(data, s, code)
	var two: Array = []
	for c: String in s.army_roster.keys():
		var row: Dictionary = s.army_roster[c]
		if String(row["kingdom_code"]) != data.resolve_realm("raider_realm") or s.foes.has(c):
			continue
		if two.size() < 2 and String(row.get("is_naval", "0")) != "1" and ArmySystem.living_count(data, s, c) > 0:
			two.append(c)
		else:
			s.army_roster.erase(c)
	barrier = two[0]
	keeper = two[1]
	__put(keeper, home + Vector2i(1000, 0))
	var capital := Play.town_m(data, String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"]))
	var start := home + Vector2i(Vector2(capital - home).normalized() * 90000.0)
	__put(barrier, start + Vector2i(Vector2(home - start).normalized() * 9000.0))
	Play.place(data, s, code, start, ArmySystem.ORDER_STANDBY)
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	HouseLevies.send_home(data, s, "Harrow", [code], false)


## Stands a regiment no campaign moves at `at`: its row's place.
func __put(c: String, at: Vector2i) -> void:
	var px := ArmyRoute.metres_to_pack(data, at)
	var row: Dictionary = (s.army_roster[c] as Dictionary).duplicate()
	row["x"] = str(px.x)
	row["y"] = str(px.y)
	s.army_roster = s.army_roster.duplicate()   # what is worked out from the roster is kept by the roster
	s.army_roster[c] = row


func __gone(c: String) -> void:
	s.army_roster = s.army_roster.duplicate()
	s.army_roster.erase(c)


func _letters() -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "cut_off")


func _days(n: int) -> void:
	for i in n:
		Play.day(engine, s, true)


func _dest() -> Vector2i:
	return Vector2i(int(s.regiments[code].dest_x_m), int(s.regiments[code].dest_y_m))


func _days_until(done: Callable, most: int) -> void:
	for i in most:
		if done.call():
			return
		_days(1)


func test_the_king_gets_one_letter_the_day_the_way_home_is_shut() -> void:
	_days_until(func() -> bool: return (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 5)
	assert_eq(String(s.regiments[code].march_read().halted_by), barrier)
	assert_eq(_letters().size(), 1)
	var letter: Dictionary = _letters()[0]
	assert_eq(int(letter["day"]), int(s.regiments[code].service_read().cut_off), "the same day")
	assert_eq(String(letter["title"]["params"]["house"]), "Harrow")
	assert_eq(MissiveLog.subject_of(letter).code, code, "the letter shows the regiment on the map")
	var said: Dictionary = letter["facts"][0]["text"]["params"]
	assert_eq(String(said["regiment"]), code)
	assert_eq(said["foe"], ArmyAttack.name_of(data, s, barrier))
	assert_ne(str(said["place"]), "")
	_days(8)
	assert_eq(_letters().size(), 1, "one letter, however long it waits")


func test_with_an_enemy_at_its_home_it_waits_at_a_town_of_ours_until_he_is_gone() -> void:
	_days_until(func() -> bool: return (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 5)
	_days_until(func() -> bool: return ArmyGround.camped_by(data, s, code) != "", 30)
	var town := ArmyGround.camped_by(data, s, code)
	assert_true(ArmyGround.holds(data, s, data.resolve_realm("player_realm"), town), "it waits at a town of ours: " + town)
	assert_ne(town, HouseLevies.home_town(data, s, code))
	assert_eq(String(_letters()[0]["facts"][0]["text"]["params"]["town"]), town, "the one the letter named")
	_days(3)
	assert_eq(ArmyGround.camped_by(data, s, code), town, "he still stands at its home: it stays")
	__gone(keeper)
	_days(1)
	assert_eq(String(s.regiments[code].order), ArmySystem.ORDER_MARCH, "he is gone from its home: it sets out")
	assert_eq(_dest(), home)
	_days_until(func() -> bool: return not (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 30)
	assert_eq(ArmyGround.camped_by(data, s, code), HouseLevies.home_town(data, s, code), "it is home")
	assert_eq(_letters().size(), 1)


func test_a_regiment_cut_off_goes_round_the_enemy_in_its_road_and_gets_home() -> void:
	__gone(keeper)
	_days_until(func() -> bool: return (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 5)
	assert_eq(String(s.regiments[code].march_read().halted_by), barrier)
	assert_eq(Msg.key_of(_letters()[0]["facts"][0]["text"]), "letter.cut_off.goes_round")
	var stood := Units.at_m(data, s, barrier)
	_days_until(func() -> bool: return not (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 30)
	assert_eq(ArmyGround.camped_by(data, s, code), HouseLevies.home_town(data, s, code), "it is home")
	assert_eq(Units.at_m(data, s, barrier), stood, "and he has not moved")


func test_with_no_town_in_reach_it_stands_where_it_was_stopped() -> void:
	for town: String in TownStores.realm_towns(data, s):
		if town != HouseLevies.home_town(data, s, code):
			s.occupations[town] = Occupation.from_dict({"town": town, "occupier": data.resolve_realm("raider_realm"), "cells": {}, "host": ""})
	_days_until(func() -> bool: return (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 5)
	assert_eq(Msg.key_of(_letters()[0]["facts"][0]["text"]), "letter.cut_off.waits_here")
	var here := Units.at_m(data, s, code)
	_days(3)
	assert_eq(Units.at_m(data, s, code), here)
	assert_ne(String(s.regiments[code].order), ArmySystem.ORDER_MARCH)


func test_a_regiment_that_fell_back_into_another_town_does_not_stay_as_its_garrison() -> void:
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	Play.place(data, s, code, Play.town_m(data, capital), ArmySystem.ORDER_GARRISON)
	Regiment.edit_of(s, code).camp_town = capital
	s.town_seat[capital] = code
	for mark: String in ["service", "going_home"]:
		Regiment.edit_of(s, code).service_part().unset(mark)
	assert_eq(ArmyGround.seated_in(data, s, code), capital)
	HouseLevies.defend_day(data, s)
	assert_eq(String(s.regiments[code].order), ArmySystem.ORDER_MARCH)
	assert_eq(_dest(), home)


func test_summoned_again_it_goes_on_home_until_an_order_of_the_kings_reaches_it() -> void:
	_days_until(func() -> bool: return (s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), 5)
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	for mark: String in HouseLevies.PLACE_MARKS:   # as a summons does (HouseSummons)
		Regiment.edit_of(s, code).unset(mark)
	_days(1)
	assert_true((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), "no order yet: it goes round the enemy still")
	Regiment.edit_of(s, code).order_id = s.next_courier_id
	_days(1)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("cut_off")), "the king leads it: it halts before an enemy again")
