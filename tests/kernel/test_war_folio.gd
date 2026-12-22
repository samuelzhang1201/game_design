# tests/kernel/test_war_folio.gd
extends GutTest
const People := preload("res://tests/fixtures/military_people.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## The folio's right page and its drill tabs.

var repo: DataRepository
var state: GameState
var code := ""


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	WarSheets.forget()
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if String(r.get("is_naval", "0")) != "1" and ArmyRoute.base_pace_km(repo, r) > 0 \
				and int(float(r.get("infantry", 0))) > 0:
			code = String(r["regiment_code"])
			break


func _rows(key: String) -> Dictionary:
	for s: Dictionary in WarFolio.sections(repo, state, code):
		if String(s["key"]) == key:
			var out := {}
			for row: Dictionary in s["rows"]:
				out[_said(row["label"])] = _said(row["text"])
			return out
	return {}


func test_every_section_in_the_table_has_a_builder() -> void:
	for row: Dictionary in repo.war_folio_sections:
		assert_true(WarFolio.has_builder(String(row["key"])), String(row["key"]))


func test_the_page_carries_the_six_sections_in_order() -> void:
	var keys: Array = WarFolio.sections(repo, state, code).map(func(s: Dictionary) -> String: return String(s["key"]))
	assert_eq(keys, ["composition", "arms", "morale", "supply", "ground", "march"])


func test_composition_counts_each_arm_and_the_figures() -> void:
	var reg := Units.row(repo, code)
	var rows := _rows("composition")
	assert_eq(rows["Under arms"], WarRoom.group(ArmySystem.headcount(repo, reg)))
	assert_eq(rows["Wounded"], "0", "a new campaign has none")
	assert_eq(rows["Fit"], WarRoom.group(ArmySystem.headcount(repo, reg)), "fit = headcount less the wounded")
	assert_eq(rows["Formation"], "9 figures — full strength")
	var infantry := int(float(reg.get("infantry", 0)))
	assert_gt(infantry, 0, "the fixture regiment has infantry")
	assert_eq(rows["Infantry"], WarRoom.group(infantry))


func test_morale_names_its_mark_and_the_months_drift() -> void:
	var st := Units.record_or_start(repo, state, code)
	var reg := Units.row(repo, code)
	var score := ArmyStores.supply_score(repo, int(st["supplies"]), ArmyStores.supply_use(repo, reg, state))
	# the seat's unit heads for the garrison's mark
	var mark := ArmyStores.morale_mark(repo, score, ArmyGround.seated_in(repo, state, code) != "")
	var rows := _rows("morale")
	assert_eq(rows["Morale"], "%d / 100" % int(st["morale"]))
	assert_eq(rows["Heading for (by today's stores)"], _said(Msg.make("army.folio.heading_for", {"mark": mark, "band": ArmyStores.morale_band(repo, score)})))
	assert_eq(rows["Drift"], "%d a month" % int(repo.bal("army_morale_drift_per_month")))


func test_ground_gives_the_grid_reference() -> void:
	var at := WarRoom.believed_position(repo, state, Units.row(repo, code))
	var sheet: Dictionary = WarSheets.series(repo)[WarSheets.sheet_of(repo, at)]
	assert_eq(_rows("ground")["Place"], WarSheets.grid_ref(repo, sheet, at))


func test_a_foreign_regiment_gets_only_its_headcount_word() -> void:
	var foreign := _foreign()
	var secs := WarFolio.sections(repo, state, foreign)
	assert_eq(secs.size(), 1)
	assert_eq(String(secs[0]["key"]), "composition")
	assert_eq(_said(secs[0]["rows"][0]["text"]),
		Words.text(repo, state, Intel.magnitude(repo, ArmySystem.headcount(repo, Units.row(repo, foreign)))))


func test_drills_are_only_the_clips_the_model_has() -> void:
	var clips := PackedStringArray(["Armature|MARCH", "Armature|GARRISON"])
	var drills := WarFolio.drills_for(repo, "infantry", clips)
	var keys: Array = drills.map(func(d: Dictionary) -> String: return String(d["key"]))
	assert_eq(keys, ["march", "garrison"], "no STANDBY or ATTACK clip, no tab")
	assert_eq(String(drills[0]["clip_name"]), "Armature|MARCH")
	assert_eq(WarFolio.current_drill(drills, ArmySystem.ORDER_GARRISON), 1)
	assert_eq(WarFolio.current_drill(drills, ArmySystem.ORDER_STANDBY), 0, "no STANDBY tab: the first")


func test_a_defend_clip_gets_its_own_tab() -> void:
	var clips := PackedStringArray(["Armature|MARCH", "Armature|DEFEND"])
	var drills := WarFolio.drills_for(repo, "archers", clips)
	var keys: Array = drills.map(func(d: Dictionary) -> String: return String(d["key"]))
	assert_eq(keys, ["march", "defend"])
	assert_eq(String(drills[1]["clip_name"]), "Armature|DEFEND")


func test_figures_follow_the_strength_tiers() -> void:
	assert_eq(WarFolio.figures(repo, state, code), 9)
	ArmySystem.ensure(repo, state)
	var heads := ArmySystem.headcount(repo, Units.row(repo, code))
	@warning_ignore("integer_division")
	assert_false(People.move(repo, state, code, "fit", "wounded", heads / 2, "half_wounded").has("error"))   # 500 fit per mille -> depleted
	assert_eq(WarFolio.figures(repo, state, code), 6)
	@warning_ignore("integer_division")
	assert_false(People.move(repo, state, code, "fit", "wounded", heads - heads / 10 - People.count(state, code, "wounded"), "remnant_wounded").has("error"))   # ~100 -> remnants
	assert_eq(WarFolio.figures(repo, state, code), 3)


func _foreign() -> String:
	var army := ArmySystem.roster(repo, state)
	var codes := army.keys()
	codes.sort()
	for c: String in codes:
		if String(army[c]["kingdom_code"]) != repo.resolve_realm("player_realm"):
			return c
	return ""


func test_dev_mode_foreign_regiment_gets_all_six_sections() -> void:
	var was := Intel.dev_all
	Intel.dev_all = true
	var secs := WarFolio.sections(repo, state, _foreign())
	Intel.dev_all = was
	var keys: Array = secs.map(func(s: Dictionary) -> String: return String(s["key"]))
	assert_eq(keys, ["composition", "arms", "morale", "supply", "ground", "march"])


func test_supply_gives_stores_and_line() -> void:
	var rows := _rows("supply")
	assert_true(rows.has("In hand"))
	assert_true(rows.has("Line"), "a regiment with state has a supply line row")
	assert_true(rows.has("Governed by"))


func test_march_under_orders_names_destination_and_arrival() -> void:
	var reg := Units.row(repo, code)
	var from := ArmyRoute.position_of(repo, state, reg)
	ArmyRoute.set_march(repo, state, code, from + Vector2(30, 0))
	var rows := _rows("march")
	var dest := ArmyRoute.destination_of(repo, state, code)
	var sheet: Dictionary = WarSheets.series(repo)[WarSheets.sheet_of(repo, dest)]
	assert_eq(rows["Bound for"], WarSheets.grid_ref(repo, sheet, dest))
	assert_true(rows.has("Arrives"))
	assert_true(rows.has("Readiness weights"))
	assert_eq(rows["Readiness weights"], "arm %d, supplies %d, morale %d, training %d" % [int(repo.bal("army_speed_w_arm")),
		int(repo.bal("army_speed_w_supply")), int(repo.bal("army_speed_w_morale")), int(repo.bal("army_speed_w_training"))])
	assert_eq(rows["Ground pace"], _said(ArmyTerrain.ground_word(repo, state, reg)))
	assert_eq(rows["Order"], _said(Msg.make("army.order.march")), "a word, never the raw id")


func test_garrison_adds_its_morale_row() -> void:
	var held := ""   # the unit holding the seat of a town the crown holds
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var c := String(r["regiment_code"])
		if ArmyGround.seated_in(repo, state, c) != "":
			held = c
			break
	assert_ne(held, "", "the pack has a land unit on a crown town's seat")
	var morale := {}
	var supply := {}
	for sec: Dictionary in WarFolio.sections(repo, state, held):
		var out := {}
		for row: Dictionary in sec["rows"]:
			out[_said(row["label"])] = _said(row["text"])
		if String(sec["key"]) == "morale":
			morale = out
		elif String(sec["key"]) == "supply":
			supply = out
	assert_true(morale.has("In garrison"))
	assert_eq(morale["In garrison"], "+%d" % int(repo.bal("army_morale_garrison_bonus")))
	assert_true(String(supply["Line"]).contains(" tops it up"), supply["Line"])


## A unit camped round its realm town (not on the seat) is
## topped up by it, and the folio says so.
func test_a_standing_regiment_reads_the_town_that_tops_it_up() -> void:
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var c := String(r["regiment_code"])
		var held := SupplyLines.home_town(repo, state, c)
		if held == "" or ArmyGround.seated_in(repo, state, c) != "":
			continue
		for sec: Dictionary in WarFolio.sections(repo, state, c):
			if String(sec["key"]) != "supply":
				continue
			for row: Dictionary in sec["rows"]:
				if _said(row["label"]) == "Line":
					assert_string_contains(_said(row["text"]), "%s tops it up" % String(repo.burgs[held]["label"]))
					return
	fail_test("no standing regiment in a realm town, or no Line row")


## The Order row: only the unit
## on a town's seat is its garrison; a unit camped round the town reads as
## camped by it, one halted in the open as encamped in the field.
func test_the_order_row_tells_the_seat_from_the_camp_and_the_field() -> void:
	var seated := ""
	var camped := ""
	ArmySystem.ensure(repo, state)
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var c := String(r["regiment_code"])
		if String(r.get("is_naval", "0")) == "1":
			continue
		state.regiments[c]["order"] = ArmySystem.ORDER_GARRISON   # as an arrival leaves it
		if seated == "" and ArmyGround.seated_in(repo, state, c) != "":
			seated = c
		elif camped == "" and ArmyGround.seated_in(repo, state, c) == "" and ArmyGround.camped_by(repo, state, c) != "":
			camped = c
	assert_ne(seated, "", "premise: a unit on a seat")
	assert_ne(camped, "", "premise: a unit camped off the seat")
	code = seated
	assert_eq(_rows("march")["Order"], "In garrison")
	code = camped
	assert_eq(_rows("march")["Order"], "Camped by the town")
	state.regiments[camped]["camp_town"] = ""   # settled in the open
	assert_eq(_rows("march")["Order"], "Encamped in the field")


func test_matchups_are_named_per_arm() -> void:
	var rows := _rows("arms")
	assert_true(rows.has("Matchups — Infantry"))


func test_a_piece_of_kit_two_arms_share_is_shown_once() -> void:
	var seen := {}
	for s: Dictionary in WarFolio.sections(repo, state, code):
		if String(s["key"]) != "arms":
			continue
		for row: Dictionary in s["rows"]:
			var label := _said(row["label"])
			assert_false(seen.has(label), "%s listed twice" % label)
			seen[label] = true


func test_the_readiness_row_gives_its_four_parts_and_hides_training() -> void:
	var st := Units.record_or_start(repo, state, code)
	var reg := Units.row(repo, code)
	var score := ArmyStores.supply_score(repo, int(st["supplies"]), ArmyStores.supply_use(repo, reg, state))
	var rows := _rows("march")
	@warning_ignore("integer_division")
	var pct := score / 10
	assert_eq(rows["Readiness parts"], "arm 100%%, supplies %d%%, morale %d%%, training %s" % [
		pct, int(st["morale"]), _said(ArmySystem.training_grade(repo, int(st["training"])))])
	assert_eq(rows["Supplies score"], "%d%%" % pct, "a percentage, not per mille")
	assert_false(rows["Readiness parts"].contains(str(int(st["training"])) + "%"), "training stays a word")


func test_every_order_has_a_word() -> void:
	for order: String in [ArmySystem.ORDER_MARCH, ArmySystem.ORDER_GARRISON, ArmySystem.ORDER_STANDBY, "camp", "camped"]:
		var key := "army.order." + order
		assert_ne(String(TranslationServer.translate(key)), key, "the table words " + key)
	assert_eq(WarFolio.order_word(ArmySystem.ORDER_GARRISON), Msg.make("army.order.garrison"))


func test_the_line_row_names_its_supply_point() -> void:
	state.supply_lines.erase(code)
	var none := String(_rows("supply")["Line"])
	var refill := Words.text(repo, state, SupplyLines.refill_words(repo, state, code))
	assert_eq(none, "no supply point" + ("" if refill == "" else "; " + refill))
	var town: String = TownStores.realm_towns(repo, state)[0]
	state.supply_lines[code] = SupplyLines.new_record(town, 1500, 1)
	state.supply_lines[code]["state"] = SupplyLines.FLOWING
	var line := String(_rows("supply")["Line"])
	assert_true(line.begins_with("flowing from %s, 1.5×" % String(repo.burgs[town]["label"])), line)
	assert_true(line.contains(" km, "), line)


func test_in_hand_reads_days_of_the_carry() -> void:
	var st := Units.record_or_start(repo, state, code)
	var text := String(_rows("supply")["In hand"])
	assert_true(text.ends_with(" days of %d)" % ArmyStores.carry_of(repo, st)), text)


func test_the_archers_kit_is_not_hidden_by_the_infantrys_names() -> void:
	var inf: Array = WarFolio.kit_of(repo, "infantry").map(func(r: Dictionary) -> String: return String(r["label"]))
	for r: Dictionary in WarFolio.kit_of(repo, "archers"):
		assert_false(String(r["label"]) in inf, "archers' %s shares the infantry's name" % r["part"])


func test_the_supply_row_names_a_brigand_on_the_road() -> void:
	# a flowing line from the first eligible realm town with a road to the column
	var e := SupplyLines.eligibility(repo, state, code)
	var towns: Array = e.keys()
	towns.sort()
	for t: String in towns:
		if Msg.is_ok(e[t]) and SupplyLines.road_px(repo, state, code, t).size() >= 2:
			state.supply_lines[code] = SupplyLines.new_record(t, 1000, 1)
			state.supply_lines[code]["state"] = SupplyLines.FLOWING
			break
	var route := SupplySystem.route_px(repo, state, code)
	if route.size() < 2:
		pass_test("no realm town in reach of this regiment")
		return
	@warning_ignore("integer_division")
	var mid := route[route.size() / 2]
	var codes: Array = repo.markers.keys()
	codes.sort()
	for c: String in codes:
		if String(repo.markers[c]["type"]) == "brigands":
			repo.markers[c]["x"] = str(mid.x)
			repo.markers[c]["y"] = str(mid.y)
			assert_string_contains(_rows("supply")["Line"], "to the %s" % repo.markers[c]["label"])
			return
	pass_test("no brigands on this pack")


## The battle stance (data/battle/battle_stances.csv, the regiment's `stance`) is on
## the folio's march page for the crown's own regiments, by its table label,
## with one a courier has landed for tomorrow beside it; never for a foe.
func test_the_battle_stance_is_on_the_march_page() -> void:
	state.regiments[code]["stance"] = "hold"
	assert_eq(_rows("march").get("Battle stance", ""), String(repo.battle_stances["hold"]["label"]))
	state.regiments[code]["stance_next"] = "evade"
	assert_eq(_rows("march").get("Battle stance", ""), "%s, %s from tomorrow" % [
		String(repo.battle_stances["hold"]["label"]), String(repo.battle_stances["evade"]["label"])])
	var foe: String = (state.foes.keys() as Array)[0]
	Intel.dev_all = true
	var rows := {}
	for s: Dictionary in WarFolio.sections(repo, state, foe):
		for row: Dictionary in s["rows"]:
			rows[_said(row["label"])] = _said(row["text"])
	Intel.dev_all = false
	assert_false(rows.has("Battle stance"), "not a foe's, even in dev mode")


func _brief_rows(c: String) -> Dictionary:
	var out := {}
	for row: Dictionary in WarFolio.brief(repo, state, c)["rows"]:
		out[_said(row["label"])] = _said(row["text"])
	return out


## The docked book's page: the regiment's name and the rows
## read at a glance, in order.
func test_the_brief_names_the_regiment_and_carries_its_glance_rows_in_order() -> void:
	var reg := Units.row(repo, code)
	var b := WarFolio.brief(repo, state, code)
	assert_eq(String(b["title"]), String(reg["label"]))
	var labels: Array = (b["rows"] as Array).map(func(r: Dictionary) -> String: return _said(r["label"]))
	assert_eq(labels, ["Under arms", "Arms", "Morale", "Supplies", "Line", "Ground", "Order", "Pace"])


func test_the_brief_counts_heads_by_arm_and_the_fit() -> void:
	var reg := Units.row(repo, code)
	var heads := ArmySystem.headcount(repo, reg)
	var rows := _brief_rows(code)
	assert_eq(rows["Under arms"], WarRoom.group(heads), "no wounded: the bare figure")
	for a: Dictionary in WarFolio.arms_of(repo, state, code):
		var label := String((repo.resource_icons.get(String(a["arm"]), {}) as Dictionary).get("label", ""))
		assert_true(rows["Arms"].contains("%s %s" % [label, WarRoom.group(int(a["heads"]))]), String(a["arm"]))
	ArmySystem.ensure(repo, state)
	assert_false(People.move(repo, state, code, "fit", "wounded", 100, "brief_wounded").has("error"))
	assert_eq(_brief_rows(code)["Under arms"], "%s · %s fit" % [WarRoom.group(heads), WarRoom.group(heads - 100)])


func test_the_brief_gives_morale_and_the_stores_days() -> void:
	ArmySystem.ensure(repo, state)
	var reg := Units.row(repo, code, state)
	var use := ArmyStores.supply_use(repo, reg, state)
	assert_gt(use, 0)
	# a unit of the split army eats little: stores for about two months keep
	# the days under the brief's 999 cap
	var supplies := use * 2 + 7
	state.regiments[code]["supplies"] = supplies
	state.regiments[code]["morale"] = 61
	var days := ArmyStores.days_in_hand(supplies, use)
	assert_lt(days, 999)
	var rows := _brief_rows(code)
	assert_eq(rows["Supplies"], "%s (≈ %d day%s)" % [WarRoom.group(supplies), days, "" if days == 1 else "s"])
	assert_eq(rows["Morale"], _said(Msg.make("army.folio.morale", {"morale": 61, "band": ArmyStores.morale_band(repo,
		ArmyStores.supply_score(repo, supplies, use))})))


func test_the_briefs_order_names_a_march_with_its_end_and_days() -> void:
	var reg := Units.row(repo, code)
	assert_eq(_brief_rows(code)["Order"], _said(WarFolio.order_word(ArmyRoute.order_of(repo, state, code))))
	ArmyRoute.set_march(repo, state, code, ArmyRoute.position_of(repo, state, reg) + Vector2(30, 0))
	var dest := ArmyRoute.destination_of(repo, state, code)
	var sheet: Dictionary = WarSheets.series(repo)[WarSheets.sheet_of(repo, dest)]
	var days := CourierSystem.days_to_arrival(repo, state, code)
	assert_eq(_brief_rows(code)["Order"], _said(Msg.make("army.folio.march_to", {"order": Msg.make("army.order.march"),
		"n": days, "grid": WarSheets.grid_ref(repo, sheet, dest)})))


func test_a_foreign_regiments_brief_is_only_its_headcount_word() -> void:
	var foreign := _foreign()
	var b := WarFolio.brief(repo, state, foreign)
	assert_eq((b["rows"] as Array).size(), 1)
	assert_eq(_said(b["rows"][0]["text"]),
		Words.text(repo, state, Intel.magnitude(repo, ArmySystem.headcount(repo, Units.row(repo, foreign)))))


## A row's label or text as the folio shows it (a sentence or a message).
func _said(x: Variant) -> String:
	return Words.text(repo, state, x)
