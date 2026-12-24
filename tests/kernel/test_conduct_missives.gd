extends GutTest
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const H := preload("res://tests/kernel/conduct_helpers.gd")
## The marshal's report: the
## conduct events of a day as ONE supply-kind letter, filed by the kernel.

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 11)
	for t in range(0, 12):
		state.tick = t
		if Forage.season_permille(repo, state) == 1000:
			break
	state.day = 1
	state.forage_stripped.clear()
	state.conduct_marks.clear()
	state.hazards.clear()


func _reports() -> Array:
	return state.missives.filter(func(m: Dictionary) -> bool: return Words.text(repo, state, m["title"]) == "Marshal's report")


func _place(c: String, province: String) -> void:
	var cells: Array = MapManors.manors_of_province(repo, province, state)
	var m := ArmyRoute.pack_to_metres(repo, MapTerrain.cell_center(repo, repo.cells[int(cells[0])]))
	Regiment.edit_of(state, c).x_m = m.x
	Regiment.edit_of(state, c).y_m = m.y


## Stand `c` in the province, camped by no town (a town would feed it).
func _place_in_field(c: String, province: String) -> void:
	_place(c, province)
	Regiment.edit_of(state, c).camp_town = ""
	assert_eq(ArmyGround.camped_by(repo, state, c), "")


func _fed(c: String) -> void:
	var use := ArmyStores.supply_use(repo, Units.row(repo, c, state), state)
	Regiment.edit_of(state, c).supplies = ArmyStores.max_units(repo, use)
	Regiment.edit_of(state, c).morale = 90
	Regiment.edit_of(state, c).training = 90


func test_letter_for_each_event_type() -> void:
	var c := H.land_unit(repo, state)
	var prov := H.foreign_province(repo, state)
	var kingdom := MapOwnership.owner_of(repo, state, prov)
	var events: Array = [
		{"type": "forage_unlawful", "regiment": c, "province": prov, "kingdom": kingdom},
		{"type": "forage_incident", "regiment": c, "province": prov, "kingdom": kingdom},
		{"type": "forage_havoc", "regiment": c, "province": prov},
		{"type": "stripped_bare", "regiment": c, "province": prov},
		{"type": "deserting", "regiment": c, "lost": 3},
		{"type": "deserting_big", "regiment": c}]
	var m := MissiveWriter.conduct_dispatch(repo, state, events)
	assert_eq(String(m["kind"]), "supply")
	assert_eq(Words.text(repo, state, m["title"]), "Marshal's report")
	assert_eq(String(m["subject"]["code"]), c)
	assert_eq((m["facts"] as Array).size(), 6)
	assert_eq(m["facts"][0]["text"], Msg.make("conduct.forage_unlawful", {"regiment": c, "province": prov}))
	assert_eq(m["facts"][1]["text"], Msg.make("conduct.forage_incident", {"regiment": c, "province": prov, "kingdom": kingdom}))
	assert_eq(m["facts"][2]["text"], Msg.make("conduct.forage_havoc", {"province": prov}))
	assert_eq(m["facts"][3]["text"], Msg.make("conduct.stripped_bare", {"province": prov}))
	assert_eq(m["facts"][4]["text"], Msg.make("conduct.deserting", {"regiment": c}))
	assert_eq(m["facts"][5]["text"], Msg.make("conduct.deserting_big", {"regiment": c}), "no number in the message")


## The crown's name falls once a month for plunder: the letter says so, by how much and for whom.
func test_the_letter_says_why_the_crowns_name_fell() -> void:
	var units := H.land_units(repo, state).filter(func(c: String) -> bool: return HouseLevies.is_kings(repo, state, c)).slice(0, 2)
	var prov := H.foreign_province(repo, state)
	var was := float(state.metrics["legitimacy"])
	var events: Array = []
	for c: String in units:
		Regiment.edit_of(state, c).supplies = 0
		events.append_array(ArmyConduct.switch(repo, state, c, prov, Forage.GREY)
			.filter(func(e: Dictionary) -> bool: return e["type"] == "forage_incident"))
	assert_eq(events.size(), 2, "both plunder")
	var said: Array = MissiveWriter.conduct_dispatch(repo, state, events)["facts"].filter(
		func(f: Dictionary) -> bool: return f["text"]["key"] == "conduct.crown_answers")
	assert_eq(said.map(func(f: Dictionary) -> Dictionary: return f["text"]["params"]),
		[{"regiment": units[0], "legitimacy": int(was - float(state.metrics["legitimacy"]))}])


func test_stripped_bare_event_names_the_last_taker() -> void:
	var units := H.land_units(repo, state)
	var first := String(units[0])
	var last := String(units[1])
	var prov := H.home_province(repo, state)
	var row: Dictionary = state.army_roster[first]
	for arm: String in repo.world_table("military", "unit_types"):
		if row.has(arm):
			row[arm] = "0"
	row["infantry"] = "1000"
	repo.balance["army_supply_per_head_permille"] = 10000 # 1000 commoners use 10000 a month.
	assert_false(Personnel.replace(repo, state, first, 1000).has("error"))
	Regiment.edit_of(state, first).supplies = 0
	Regiment.edit_of(state, first).carry_days = 30
	Regiment.edit_of(state, first).provisions_part().forage = "desperate"
	_fed(last)   # no need: takes nothing, but is a taker of the day all the same
	H.set_food(repo, prov, 90)
	state.forage_stripped[prov] = 899
	# 90 x 30 x 101 / 1000 = 272, day 1 = 9, 9 x 500 / 2700 = 1 -> 900
	var ev := ArmyConduct.take_day(repo, state, prov, [last, first])
	assert_eq(ev.size(), 1)
	assert_eq(String(ev[0]["regiment"]), last, "the last taker in code order")


func test_engine_files_one_letter_a_day() -> void:
	var units := H.land_units(repo, state)
	var a := String(units[0])
	var prov := H.foreign_province(repo, state)
	H.set_stance(repo, state, MapOwnership.owner_of(repo, state, prov), "Enemy")
	state.day = 1
	for c: String in units:
		_fed(c)
		_place(c, H.home_province(repo, state))
	var engine := TickEngine.new(repo)
	engine.advance_day(state)
	assert_eq(_reports().size(), 0, "a quiet day files none")
	_place_in_field(a, prov)
	var row: Dictionary = state.law_in_force.get(LawSystem.UNIT_PREFIX + a, {})
	row["plunder"] = {"value": "forbid", "decree_id": 1}
	state.law_in_force[LawSystem.UNIT_PREFIX + a] = row
	Regiment.edit_of(state, a).supplies = 0
	Regiment.edit_of(state, a).morale = 50
	Regiment.edit_of(state, a).training = 50
	H.set_food(repo, prov, 9)
	engine.advance_day(state)
	assert_eq(_reports().size(), 1, "one letter for the day")
	assert_eq(String(_reports()[0]["kind"]), "supply")
	assert_eq(String(_reports()[0]["subject"]["code"]), a)
	assert_false(engine.day_conduct.is_empty())


func test_old_save_plays_a_month() -> void:
	# The invasion is not this test's: an empty town's militia fights the hosts in
	# the first months, and its battle waits for the player's acknowledgement.
	state.ai_hosts.clear()
	state.foes.clear()
	var d := state.to_dict()
	for k: String in ["forage_stripped", "grievance", "conduct_marks"]:
		d.erase(k)
	for c: String in (d["regiments"] as Dictionary):
		for k: String in ["forage", "forage_days", "deserted", "desert_rem"]:
			(d["regiments"][c] as Dictionary).erase(k)
	var old := GameState.from_dict(d)
	var engine := TickEngine.new(repo)
	for i in range(Calendar.DAYS_PER_TICK - 1):
		engine.advance_day(old)
	engine.advance(old)
	assert_eq(old.tick, state.tick + 1)
	assert_true(old.forage_stripped is Dictionary)
	for c: String in old.regiments:
		assert_gte(int(old.regiments[c].supplies), 0)
