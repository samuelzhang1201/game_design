extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## The area-task preview is free,
## pure, and reads only what the crown knows. Towns it lists are the realm's own
## or ones a filed report covers (Intel); a hidden foe or an unknown town never
## changes a preview.

var repo: DataRepository
var s: GameState
var unit: String
var realm: String


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 61)
	realm = repo.resolve_realm("player_realm")
	unit = String(Play.land_regiments(repo)[0])
	DevMode.on = false


func _task(kind: String, at: Vector2i, radius: int, extra: Dictionary = {}) -> Dictionary:
	var t := {"kind": kind, "unit_codes": [unit], "center_x_m": at.x, "center_y_m": at.y,
		"radius_m": radius, "known_target_id": "", "encounter_policy": ""}
	t.merge(extra, true)
	return t


func _unit_m() -> Vector2i:
	return Vector2i(s.regiments[unit].x_m, s.regiments[unit].y_m)


func _town_m(t: String) -> Vector2i:
	return MapManors.town_point_m(repo, t)


## Two realm towns and a circle (centre, radius) that holds both; the radius cap
## is lifted so the pack's spacing never decides.
func _two_towns() -> Dictionary:
	repo.balance["task_max_radius_m"] = 400000.0
	var towns: Array = TownStores.realm_towns(repo, s)
	assert_gt(towns.size(), 1, "the realm has two towns")
	var a: String = towns[0]
	var b: String = towns[1]
	var at := _town_m(a)
	return {"a": a, "b": b, "at": at, "r": int(Vector2(at).distance_to(Vector2(_town_m(b)))) + 1}


func _unknown_town() -> String:
	var codes: Array = repo.burgs.keys()
	codes.sort()
	for c: String in codes:
		var subj := MapTargets.on_map(repo, MapTarget.burg(c))
		if Intel.level(repo, s, subj) == "basic" and Intel.estimate(repo, s, subj, "town_people").is_empty():
			return c
	return ""


func test_refusals_name_their_keys() -> void:
	var at := _unit_m()
	var cases := [
		[{"unit_codes": []}, "no_units"],
		[{"unit_codes": ["no_such_unit"]}, "bad_unit"],
		[{"kind": "pillage"}, "bad_kind"],
		[{"radius_m": 0}, "bad_radius"],
		[{"radius_m": int(repo.bal("task_max_radius_m")) + 1}, "bad_radius"],
		[{"center_x_m": -1}, "off_map"],
		# the map is half-open: x = width × metres-per-px is already off it
		[{"center_x_m": int(float(repo.map_info.get("width", "0"))) * MapCoords.metres_per_pack_px(repo)}, "off_map"],
		[{"center_y_m": int(float(repo.map_info.get("height", "0"))) * MapCoords.metres_per_pack_px(repo)}, "off_map"],
		[{"kind": "raid", "encounter_policy": "keep_distance"}, "bad_policy"],
		[{"kind": "destroy"}, "destroy_no_kind"],
	]
	for c: Array in cases:
		var p := ArmyTasks.preview(repo, s, realm, _task("search", at, 3000, c[0]))
		assert_false(p.is_ok(), str(c[1]))
		assert_eq(p.error, Msg.make("order.refused.task_" + String(c[1])), str(c[1]))
	assert_ne(String(TranslationServer.translate("order.refused.task_bad_radius")), "order.refused.task_bad_radius")


func test_a_fleet_is_not_a_land_unit() -> void:
	var fleet := ""
	for reg: Unit in Units.regiments_of(repo, realm, s):
		if reg.is_naval and s.regiments.has(reg.regiment_code):
			fleet = reg.regiment_code
	if fleet == "":
		pending("no fleet in this pack")
		return
	var p := ArmyTasks.preview(repo, s, realm, _task("search", _unit_m(), 3000, {"unit_codes": [fleet]}))
	assert_eq(p.error, Msg.make("order.refused.task_bad_unit"))


func test_siege_needs_a_known_town_and_a_choice() -> void:
	var w := _two_towns()
	var own := ArmyTasks.preview(repo, s, realm, _task("siege", w["at"], w["r"], {"known_target_id": w["b"]}))
	assert_eq(own.error, Msg.make("order.refused.task_siege_no_enemy", {"town": w["b"]}), "the crown's own")
	for town: String in [w["a"], w["b"]]:
		s.occupations[town] = Occupation.make(town, repo.resolve_realm("raider_realm"), realm, "", "", "", s.absolute_day(), {})
	var none := ArmyTasks.preview(repo, s, realm, _task("siege", w["at"] + Vector2i(0, 90000), 1000))
	assert_eq(none.error, Msg.make("order.refused.task_siege_no_town"))
	var two := ArmyTasks.preview(repo, s, realm, _task("siege", w["at"], w["r"]))
	assert_false(two.is_ok())
	assert_eq(two.error, Msg.make("order.refused.task_siege_choose"), "two known towns, no target named")
	var one := ArmyTasks.preview(repo, s, realm, _task("siege", w["at"], w["r"], {"known_target_id": w["b"]}))
	assert_true(one.is_ok(), str(one.error))
	assert_eq(one.target, w["b"])
	assert_true(w["a"] in one.towns and w["b"] in one.towns)
	var sorted: Array = one.towns.duplicate()
	sorted.sort()
	assert_eq(one.towns, sorted, "sorted")
	var bad := ArmyTasks.preview(repo, s, realm, _task("siege", w["at"], w["r"], {"known_target_id": "nowhere"}))
	assert_eq(bad.error, Msg.make("order.refused.task_siege_bad_target"))


func test_encounter_policy_follows_the_kind() -> void:
	var at := _unit_m()
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("search", at, 3000)).encounter_policy, "keep_distance")
	assert_true(ArmyTasks.preview(repo, s, realm, _task("search", at, 3000, {"encounter_policy": "approach"})).is_ok())
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("raid", at, 3000)).encounter_policy, "approach")
	assert_false(ArmyTasks.preview(repo, s, realm, _task("raid", at, 3000, {"encounter_policy": "keep_distance"})).is_ok())


func test_courier_only_beyond_the_kings_range() -> void:
	var at := _unit_m()
	s.king_state.x_m = at.x
	s.king_state.y_m = at.y
	var near := ArmyTasks.preview(repo, s, realm, _task("search", at, 3000))
	assert_false(near.courier)
	assert_eq(near.gold, int(OrderCost.gold_of(repo, "ARMY_TASK")), "the row's gold, no courier fee")
	assert_gt(near.gold, 0)
	s.king_state.x_m = at.x + int(repo.bal("king_command_radius_m")) + 1
	var far := ArmyTasks.preview(repo, s, realm, _task("search", at, 3000))
	assert_true(far.courier)
	assert_eq(far.gold, near.gold + CourierSystem.fee_gold(repo, CourierKind.ORDINARY))
	assert_eq(far.cells, TaskCoverage.cells_in_circle(repo, at, 3000).size())
	assert_eq(far.units[0].code, unit)


func test_a_forbidding_law_is_listed_for_a_raid_only() -> void:
	var at := _unit_m()
	LawsHeld.follow(s, LawsHeld.UNIT_PREFIX + unit, "plunder", LawVersion.new("forbid", 1))
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("raid", at, 3000)).law_limits, [Msg.make("order.limit.law_plunder")])
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("search", at, 3000)).law_limits, [])
	LawsHeld.follow(s, LawsHeld.UNIT_PREFIX + unit, "plunder", LawVersion.new("allow", 2))
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("raid", at, 3000)).law_limits, [])


func test_task_preview_does_not_reveal_hidden_state() -> void:
	var hidden := _unknown_town()
	assert_ne(hidden, "", "the pack has a town the crown does not know")
	var at := _town_m(hidden)
	var before := s.to_dict().duplicate(true)
	var a := ArmyTasks.preview(repo, s, realm, _task("search", at, 1500))
	assert_true(a.is_ok(), str(a.error))
	assert_false(hidden in a.towns, "an unknown town is not listed")
	assert_eq(ArmyTasks.preview(repo, s, realm, _task("siege", at, 1500)).error, Msg.make("order.refused.task_siege_no_town"))
	assert_eq(s.to_dict(), before, "the preview never mutates the state")
	# the same crown knowledge, a hidden foe now standing inside the circle
	var s2 := SuiteData.campaign(repo, 61)
	var raider := repo.resolve_realm("raider_realm")
	var roster := ArmySystem.roster(repo, s2)
	var codes: Array = roster.keys()
	codes.sort()
	var foe := ""
	for c: String in codes:
		if roster[c].kingdom_code == raider and not roster[c].is_naval:
			foe = c
			break
	assert_ne(foe, "")
	s2.foes[foe] = ArmySystem.starting_state(repo, Units.row(repo, foe))
	Regiment.edit_of(s2, foe).x_m = at.x
	Regiment.edit_of(s2, foe).y_m = at.y
	assert_eq(_shown(ArmyTasks.preview(repo, s2, realm, _task("search", at, 1500))), _shown(a), "a hidden foe changes nothing")


## All a preview tells the player.
func _shown(p: ArmyTasks.Preview) -> Array:
	return [p.error, p.units.map(func(u: ArmyTasks.UnitLine) -> Array: return [u.code, u.commander_id, u.eta_days]),
		p.towns, p.target, p.cells, p.gold, p.courier, p.encounter_policy, p.law_limits]
