extends GutTest
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## Hazards as state.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func test_every_zone_lists_its_cells() -> void:
	var rows: Dictionary = repo.world_table("society", "zones")
	assert_gt(rows.size(), 0)
	for code: String in rows:
		var ids := String(rows[code]["cells"]).split("|", false)
		assert_gt(ids.size(), 1, "%s lists cells, not a count" % code)
		var seen: Dictionary = {}
		var last := -1
		for s: String in ids:
			assert_true(s.is_valid_int(), code)
			var id := int(s)
			assert_true(repo.cells.has(id), "%s: cell %d" % [code, id])
			assert_false(seen.has(id), "%s repeats %d" % [code, id])
			assert_gt(id, last, "%s ascending" % code)
			seen[id] = true
			last = id


func test_every_zone_type_has_a_kind() -> void:
	for code: String in repo.world_table("society", "zones"):
		var kind := String(repo.world_table("society", "zones")[code]["type"])
		assert_true(repo.hazard_kinds.has(kind), "kind %s" % kind)
	for kind: String in repo.hazard_kinds:
		var k: Dictionary = repo.hazard_kinds[kind]
		assert_true(["plague", "unrest", "water", "rock", "none"].has(String(k["ink"])), kind)
		assert_gte(int(k["months"]), 0, kind)


func test_a_new_reign_seeds_every_zone_with_its_end() -> void:
	var state := SuiteData.campaign(repo, 42)
	assert_true(state.hazards_seeded)
	for code: String in repo.world_table("society", "zones"):
		var row: Dictionary = repo.world_table("society", "zones")[code]
		var k := Hazards.kind_of(repo, String(row["type"]))
		assert_true(state.hazards.has(code), code)
		var h := state.hazards[code]
		assert_eq(h.start, 0)
		assert_eq(h.end, int(k["months"]) if int(k["months"]) > 0 else -1, code)
		assert_eq(h.cells.size(), String(row["cells"]).split("|", false).size())


func test_the_hazards_survive_the_save() -> void:
	var state := SuiteData.campaign(repo, 42)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(StateRecord.save_table(back.hazards), StateRecord.save_table(state.hazards))
	assert_true(back.hazards_seeded)


func test_an_old_save_is_seeded_once_at_its_own_tick() -> void:
	var state := SuiteData.campaign(repo, 42)
	var d := state.to_dict()
	d.erase("hazards")
	d.erase("hazards_seeded")
	var old := GameState.from_dict(JSON.parse_string(JSON.stringify(d)))
	assert_false(old.hazards_seeded)
	assert_true(old.hazards.is_empty())
	old.tick = 7
	Hazards.ensure(repo, old)
	assert_true(old.hazards_seeded)
	for id: String in old.hazards:
		assert_eq(old.hazards[id].start, 7)
	# all ended and the save re-loaded: never seeded again
	for id: String in old.hazards.keys():
		old.hazards.erase(id)
	Hazards.ensure(repo, old)
	assert_true(old.hazards.is_empty())


func test_a_hazard_is_active_until_its_end_and_its_ending_is_news_once() -> void:
	var state := SuiteData.campaign(repo, 42)
	Hazards.add(state, "t", "Flood", "Test Flood", [repo.cells.keys()[0]], state.tick, state.tick + 2, "test")
	assert_true(Hazards.is_active(state, "t"))
	assert_eq(state.hazards["t"].months_left(state), 2)
	state.tick += 1
	assert_eq(Array(Words.each(repo, state, Hazards.settle_month(repo, state))).filter(func(n: String) -> bool: return n.contains("Test Flood")), [])
	state.tick += 1
	assert_false(Hazards.is_active(state, "t"))
	var news := Array(Words.each(repo, state, Hazards.settle_month(repo, state))).filter(func(n: String) -> bool: return n.contains("Test Flood"))
	assert_eq(news.size(), 1)
	state.tick += 1
	assert_eq(Array(Words.each(repo, state, Hazards.settle_month(repo, state))).filter(func(n: String) -> bool: return n.contains("Test Flood")), [])


func test_at_cell_finds_only_the_active() -> void:
	var state := SuiteData.campaign(repo, 42)
	var cell: int = repo.cells.keys()[3]
	Hazards.add(state, "a", "Flood", "A", [cell], state.tick, -1, "test")
	Hazards.add(state, "b", "Flood", "B", [cell], state.tick, state.tick, "test")   # already over
	assert_true(Hazards.at_cell(state, cell).has("a"))
	assert_false(Hazards.at_cell(state, cell).has("b"))


func test_known_abroad_only_if_public() -> void:
	var state := SuiteData.campaign(repo, 42)
	var mine := repo.resolve_realm("player_realm")
	var foreign_cell := -1
	var home_cell := -1
	var ids: Array = repo.cells.keys()
	ids.sort()
	for c: int in ids:
		var prov := MapManors.province_of(repo, c, state)
		if prov == "":
			continue
		var holder := MapOwnership.owner_of(repo, state, prov)
		if holder == mine and home_cell < 0:
			home_cell = c
		elif holder != mine and holder != "" and foreign_cell < 0:
			foreign_cell = c
	Hazards.add(state, "r_abroad", "Rebels", "Far rebels", [foreign_cell], state.tick, -1, "test")
	Hazards.add(state, "p_abroad", "Disease", "Far plague", [foreign_cell], state.tick, -1, "test")
	Hazards.add(state, "r_home", "Rebels", "Home rebels", [home_cell], state.tick, -1, "test")
	assert_false(Hazards.known(repo, state, "r_abroad"))
	assert_true(Hazards.known(repo, state, "p_abroad"))
	assert_true(Hazards.known(repo, state, "r_home"))


func _crown_land_code(state: GameState) -> String:
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		if not Units.is_naval(repo, code, state):
			return code
	return ""


## The news of `code`'s own toll: a unit shares its cell with its camp-mates,
## who take their own.
func _toll_of(state: GameState, code: String, news: Array) -> Array:
	var nm := Units.label_of(repo, code, state)
	return news.filter(func(n: String) -> bool: return n.begins_with("The %s loses " % nm) and n.contains("Test Plague"))


func _cell_of(state: GameState, code: String) -> int:
	return MapEconomy.cell_at(repo, ArmyRoute.position_of(repo, state, Units.row(repo, code)))


func test_a_plague_wounds_a_regiment_standing_in_it_and_says_so() -> void:
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)   # a clean field
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	Hazards.add(state, "p", "Disease", "Test Plague", [_cell_of(state, code)], state.tick, -1, "test")
	var before := ArmySystem.wounded_count(repo, state, code)
	var fit := ArmySystem.fit_count(repo, state, code)
	@warning_ignore("integer_division")
	var lost := fit * int(Hazards.kind_of(repo, "Disease")["wounds_permille"]) / 1000
	var news := Array(Words.each(repo, state, Hazards.settle_regiments(repo, state)))
	assert_eq(ArmySystem.wounded_count(repo, state, code), before + lost)
	assert_true(news.any(func(n: String) -> bool: return n.contains("Test Plague") and n.contains(str(lost))))


func test_two_hazards_both_take_their_toll_once() -> void:
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	var cell := _cell_of(state, code)
	Hazards.add(state, "p", "Disease", "Test Plague", [cell], state.tick, -1, "test")
	Hazards.add(state, "r", "Rebels", "Test Rebels", [cell], state.tick, -1, "test")
	var morale := int(state.regiments[code].morale)
	var news := Array(Words.each(repo, state, Hazards.settle_regiments(repo, state)))
	assert_eq(_toll_of(state, code, news).size(), 1)
	assert_eq(int(state.regiments[code].morale), clampi(morale + int(Hazards.kind_of(repo, "Rebels")["morale"]), 0, 100))


func test_no_fit_men_no_toll_and_no_news() -> void:
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	assert_true(Personnel.move(repo, state, code, "fit", "wounded", ArmySystem.fit_count(repo, state, code)).is_ok())
	Hazards.add(state, "p", "Disease", "Test Plague", [_cell_of(state, code)], state.tick, -1, "test")
	var news := Array(Words.each(repo, state, Hazards.settle_regiments(repo, state)))
	assert_eq(ArmySystem.wounded_count(repo, state, code), ArmySystem.headcount(repo, Units.row(repo, code)))
	assert_eq(_toll_of(state, code, news), [])


func test_the_month_is_deterministic() -> void:
	var a := SuiteData.campaign(repo, 9)
	var b := SuiteData.campaign(repo, 9)
	for i in 24:
		Array(Words.each(repo, a, Hazards.settle_regiments(repo, a)))
		Array(Words.each(repo, b, Hazards.settle_regiments(repo, b)))
		a.tick += 1
		b.tick += 1
	assert_eq(StateRecord.save_table(a.regiments), StateRecord.save_table(b.regiments))
	assert_eq(StateRecord.save_table(a.military_cohorts), StateRecord.save_table(b.military_cohorts))


func test_a_flood_slows_the_march_through_it() -> void:
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	var reg := Units.row(repo, code)
	var at := ArmyRoute.position_of(repo, state, reg)
	var dry := ArmyTerrain.ground_permille(repo, reg, at, state)
	Hazards.add(state, "f", "Flood", "Test Flood", [MapEconomy.cell_at(repo, at)], state.tick, -1, "test")
	var pace := int(Hazards.kind_of(repo, "Flood")["pace_permille"])
	@warning_ignore("integer_division")
	assert_eq(ArmyTerrain.ground_permille(repo, reg, at, state), maxi(1, dry * pace / 1000))
	assert_eq(ArmyTerrain.ground_permille(repo, reg, at), dry, "no state, no hazard")


func test_a_morale_toll_is_held_not_announced_every_month() -> void:
	# the drift toward the supply mark restores more than the toll takes, so the
	# regiment sits that much lower; "falls" every month would be untrue
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	Hazards.add(state, "r", "Rebels", "Test Rebels", [_cell_of(state, code)], state.tick, -1, "test")
	var news := Array(Words.each(repo, state, Hazards.settle_regiments(repo, state)))
	assert_eq(news.filter(func(n: String) -> bool: return n.contains("morale")), [])
	assert_string_contains(Words.text(repo, null, WarGround.hazard_words(repo, "Rebels")), "morale held 3 lower")


func test_a_toll_from_a_hazard_we_do_not_know_does_not_name_it() -> void:
	var state := SuiteData.campaign(repo, 42)
	for id: String in state.hazards.keys():
		state.hazards.erase(id)
	state.hazards_rev += 1
	var code := _crown_land_code(state)
	var cell := _cell_of(state, code)
	(repo.hazard_kinds["Disease"] as Dictionary)["public"] = false
	var prov := MapManors.province_of(repo, cell, state)
	var other := ""
	for k: String in repo.kingdoms:
		if k != repo.resolve_realm("player_realm"):
			other = k
			break
	MapOwnership.set_owner(repo, state, prov, other, "test: the ground is foreign")
	Hazards.add(state, "p", "Disease", "Secret Plague", [cell], state.tick, -1, "test")
	assert_false(Hazards.known(repo, state, "p"))
	var news := Array(Words.each(repo, state, Hazards.settle_regiments(repo, state)))
	assert_gt(news.size(), 0, "the loss is still felt")
	assert_eq(news.filter(func(n: String) -> bool: return n.contains("Secret Plague")), [], "but the hazard is not named")


## More hazards on the crown's land than the strip takes: the worst are named and one line
## stands for the rest.
func test_the_opening_news_of_many_hazards_ends_in_one_line_for_the_rest() -> void:
	var state := SuiteData.campaign(repo, 42)
	var most := int(repo.bal("hazard_opening_news_lines"))
	var own: Array = state.hazards["dearth"].cells.slice(0, 3)
	for i in most:
		Hazards.add(state, "flood_%d" % i, "Flood", "Flood %d" % i, own, state.tick, -1, "event")
	Hazards.add(state, "zz_raiders", "Invasion", "Raiders", [own[0]], state.tick, -1, "event")
	var there := Hazards.active_ids(state).filter(func(id: String) -> bool:
		return int(Hazards.kind_of(repo, state.hazards[id].kind)["opening_rank"]) > 0 \
			and state.hazards[id].cells.any(func(c: int) -> bool:
				return MapOwnership.owner_of(repo, state, MapManors.province_of(repo, c, state)) == repo.resolve_realm("player_realm")))
	var news := Hazards.opening_news(repo, state)
	assert_eq(news.size(), most)
	assert_eq(String(news[0]["params"]["hazard"]), "Raiders", "the worst first")
	assert_eq(news[-1]["key"], "hazard.news.more")
	assert_eq(int(news[-1]["params"]["places"]), there.size() - (most - 1))
