extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Where a regiment stands: IN a town within its group's reach, the town's
## works defending the side that holds it, a garrison only inside a held
## town, and a march paced by the road or the ground under it each day.

var repo: DataRepository

func before_all() -> void:
	# its marches are short hops between the capital and its towns, which the
	# pack's bay and scarps would bend: walked straight
	repo = SuiteData.open_country(SuiteData.repo())

func _xy(code: String) -> Vector2:
	var b: Dictionary = repo.burgs[code]
	return Vector2(float(b["x"]), float(b["y"]))

## A regiment dict of `kingdom` standing at a pack point (no state: the pack's
## own position).
func _reg_at(at: Vector2, kingdom: String) -> Dictionary:
	return {"regiment_code": "t", "kingdom_code": kingdom, "x": str(at.x), "y": str(at.y),
		"is_naval": "0", "infantry": "100", "cavalry": "100"}

## `town`'s seat given, in campaign `s`, to a stand-in unit of `kingdom` on
## the town's point (the works
## are the seat's). Returns the stand-in's row.
func _seat_at(s: GameState, town: String, kingdom: String) -> Dictionary:
	var reg := _reg_at(_xy(town), kingdom)
	reg["regiment_code"] = "t_" + kingdom
	s.army_roster[String(reg["regiment_code"])] = reg
	s.town_seat[town] = String(reg["regiment_code"])
	return reg

func _works(code: String) -> String:
	var feats := String(repo.burgs[code].get("features", "")).split("|")
	return "citadel" if "citadel" in feats else ("walls" if "walls" in feats else "town")

## A town with no other burg within three of its reaches, by code.
func _lonely_town(pred: Callable) -> String:
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		if not pred.call(code):
			continue
		var reach := ArmyTerrain.town_reach_px(repo, repo.burgs[code])
		if reach <= 0.0:
			continue
		var alone := true
		for other: String in codes:
			if other != code and _xy(other).distance_to(_xy(code)) < reach * 3.0:
				alone = false
				break
		if alone:
			return code
	return ""

func _land_at(at: Vector2) -> bool:
	return MapEconomy.cell_at(repo, at) >= 0

# --- the town a regiment is in ------------------------------------------------

func test_a_regiment_is_in_a_town_within_its_reach() -> void:
	var town := _lonely_town(func(c: String) -> bool: return String(repo.burgs[c]["group"]) == "town")
	assert_ne(town, "", "the pack has a town standing alone")
	var reach := ArmyTerrain.town_reach_px(repo, repo.burgs[town])
	var km := float(repo.army_town_reach["town"])
	assert_almost_eq(reach * float(ArmyRoute.metres_per_pack_px(repo)), km * 1000.0, 0.01,
		"the reach is the table's km on the pack's measure")
	var k := String(repo.burgs[town]["kingdom_code"])
	assert_eq(ArmyTerrain.town_of(repo, _reg_at(_xy(town), k)), town, "at its point")
	assert_eq(ArmyTerrain.town_of(repo, _reg_at(_xy(town) + Vector2(reach * 0.9, 0.0), k)), town, "just inside")
	assert_eq(ArmyTerrain.town_of(repo, _reg_at(_xy(town) + Vector2(reach * 1.1, 0.0), k)), "", "just outside")

func test_a_capital_reaches_further_than_a_village() -> void:
	assert_gt(float(repo.army_town_reach["capital"]), float(repo.army_town_reach["village"]))

func test_the_nearer_town_wins_where_two_reaches_meet() -> void:
	# the pack's towns stand apart, so a copy gets a second town beside one
	var other := SuiteData.repo()
	var town := _lonely_town(func(c: String) -> bool: return String(repo.burgs[c]["group"]) == "town")
	var reach := ArmyTerrain.town_reach_px(other, other.burgs[town])
	var near := (other.burgs[town] as Dictionary).duplicate()
	near["x"] = str(_xy(town).x + reach)
	other.burgs["zz_test_town"] = near
	var at := _xy(town) + Vector2(reach * 0.4, 0.0)
	assert_eq(ArmyTerrain.town_at(other, at), town, "0.4 of a reach from it, 0.6 from the other")
	assert_eq(ArmyTerrain.town_at(other, at + Vector2(reach * 0.2, 0.0)), "zz_test_town", "and now the other is nearer")

func test_a_fleet_is_in_no_town() -> void:
	var town: String = repo.burgs.keys()[0]
	var reg := _reg_at(_xy(town), String(repo.burgs[town]["kingdom_code"]))
	reg["is_naval"] = "1"
	assert_eq(ArmyTerrain.town_of(repo, reg), "")

# --- the town's works -------------------------------------------------------

func test_the_works_are_the_best_the_town_has() -> void:
	var s := SuiteData.campaign(repo, 7)
	var seen := {}
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		var w := _works(code)
		if seen.has(w):
			continue
		var reg := _seat_at(s, code, String(repo.burgs[code]["kingdom_code"]))
		if ArmyTerrain.town_of(repo, reg) != code:
			continue   # another burg's point sits nearer
		assert_eq(ArmyTerrain.works_of(repo, reg, s), w, code)
		seen[w] = true
	assert_eq(seen.size(), 3, "the pack has towns of every works")

func test_only_the_side_that_holds_the_town_gets_its_works() -> void:
	var town := _lonely_town(func(c: String) -> bool: return _works(c) == "walls")
	assert_ne(town, "")
	var mine := String(repo.burgs[town]["kingdom_code"])
	var theirs := ""
	for k: String in repo.kingdoms:
		if k != mine:
			theirs = k
			break
	var s := SuiteData.campaign(repo, 7)
	var foe := _seat_at(s, town, theirs)
	assert_eq(ArmyTerrain.town_of(repo, foe), town, "the foe stands in it")
	assert_eq(ArmyTerrain.held_town_of(repo, foe), "", "but does not hold it")
	assert_eq(ArmyTerrain.works_of(repo, foe, s), "", "so even on its seat it fights in the field")
	assert_eq(ArmyTerrain.terrain_label(repo, foe, s), ArmyTerrain.word(ArmyTerrain.terrain_of(repo, foe, s)))
	var own := _seat_at(s, town, mine)
	assert_eq(ArmyTerrain.works_of(repo, own, s), "walls")
	assert_eq(Words.text(repo, s, ArmyTerrain.terrain_label(repo, own, s)), "%s — behind the walls of %s" % [
		ArmyTerrain.terrain_of(repo, own, s).capitalize(), String(repo.burgs[town]["label"])])

func test_a_town_follows_its_province_when_it_changes_hands() -> void:
	var town := _lonely_town(func(c: String) -> bool: return _works(c) == "walls")
	var mine := String(repo.burgs[town]["kingdom_code"])
	var theirs := ""
	for k: String in repo.kingdoms:
		if k != mine:
			theirs = k
			break
	var s := SuiteData.campaign(repo, 7)
	MapOwnership.set_owner(repo, s, String(repo.burgs[town]["province_code"]), theirs, "test: taken")
	assert_eq(ArmyTerrain.works_of(repo, _seat_at(s, town, theirs), s), "walls", "the new holder's")
	assert_eq(ArmyTerrain.works_of(repo, _seat_at(s, town, mine), s), "", "no longer the old one's")

func test_town_defence_by_works_and_arm() -> void:
	var d := func(works: String, arm: String) -> int:
		return ArmyTerrain.terrain_factor(repo, "plains", arm, "defend", works)
	assert_eq(d.call("", "infantry"), 1000, "the open plain")
	assert_gt(d.call("town", "infantry"), 1000, "a town without walls still helps foot")
	assert_lt(d.call("town", "cavalry"), 1000, "horse is worse in streets")
	assert_gt(d.call("walls", "infantry"), d.call("town", "infantry"))
	assert_gt(d.call("citadel", "infantry"), d.call("walls", "infantry"))
	for works: String in ["town", "walls", "citadel"]:
		assert_eq(ArmyTerrain.terrain_factor(repo, "plains", "infantry", "attack", works), 1000,
			"%s only helps the defender" % works)

## The works follow a unit from a walled town's seat to an unwalled one's.
func test_the_works_follow_the_regiment() -> void:
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(repo, realm):
		if String(r.get("is_naval", "0")) != "1":
			code = String(r["regiment_code"])
			break
	var reg := Units.row(repo, code, s)
	var put := func(at: Vector2) -> void:
		# march in and arrive on the town's point: the seat is emptied first,
		# so the arrival takes it
		ArmyRoute.set_march(repo, s, code, at)
		s.town_seat.erase(ArmyTerrain.town_at(repo, at))
		var m := ArmyRoute.pack_to_metres(repo, at)
		s.regiments[code]["x_m"] = m.x
		s.regiments[code]["y_m"] = m.y
		ArmyMarch.march_day(repo, s)
	var walled := ""
	var open := ""
	for b: String in repo.burgs:
		if String(repo.burgs[b]["kingdom_code"]) != realm or ArmyTerrain.town_at(repo, _xy(b)) != b:
			continue
		if walled == "" and _works(b) == "walls":
			walled = b
		if open == "" and _works(b) == "town":
			open = b
	put.call(_xy(walled))
	assert_eq(ArmyTerrain.works_of(repo, reg, s), "walls")
	put.call(_xy(open))
	assert_eq(ArmyTerrain.works_of(repo, reg, s), "town")
	assert_string_contains(Words.text(repo, s, ArmyTerrain.terrain_label(repo, reg, s)), " — in " + String(repo.burgs[open]["label"]))

# --- the garrison -------------------------------------------------------------

func _player_land(_s: GameState) -> String:
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1":
			return String(r["regiment_code"])
	return ""

## A land point of the realm with no town within reach, by cell.
func _field_of(s: GameState, realm: String) -> Vector2:
	var ids := repo.cells.keys()
	ids.sort()
	for id: int in ids:
		var cell: Dictionary = repo.cells[id]
		if MapTerrain.is_water(cell) or (cell["vertex_ids"] as PackedInt32Array).size() < 3:
			continue
		var at := MapTerrain.cell_center(repo, cell)
		if MapEconomy.cell_at(repo, at) != id or ArmyTerrain.town_at(repo, at) != "":
			continue
		var prov := MapManors.province_of(repo, id, s)
		if prov != "" and MapOwnership.owner_of(repo, s, prov) == realm \
				and MapManors.crown_controls(repo, s, prov):
			return at
	return Vector2(-1, -1)

## A unit arriving in a held town whose seat is empty garrisons THAT town.
func test_a_garrison_is_the_held_town_it_stands_in() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := _player_land(s)
	var town := ""
	for b: String in repo.burgs:
		if String(repo.burgs[b]["kingdom_code"]) == repo.resolve_realm("player_realm") \
				and ArmyTerrain.town_at(repo, _xy(b)) == b:
			town = b
			break
	ArmyRoute.set_march(repo, s, code, _xy(town))
	s.town_seat.erase(town)
	var m := ArmyRoute.pack_to_metres(repo, _xy(town))
	s.regiments[code]["x_m"] = m.x
	s.regiments[code]["y_m"] = m.y
	assert_eq(ArmyMarch.march_day(repo, s), [code], "it arrives")
	assert_eq(ArmyGround.seated_in(repo, s, code), town, "it garrisons THAT town")

func test_a_halt_in_the_open_is_a_field_camp() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := _player_land(s)
	var field := _field_of(s, repo.resolve_realm("player_realm"))
	assert_true(field.x >= 0.0, "the crown's province has open country")
	# marched out of its town and halted on the road in the open
	ArmyRoute.set_march(repo, s, code, field)
	var m := ArmyRoute.pack_to_metres(repo, field)
	s.regiments[code]["x_m"] = m.x
	s.regiments[code]["y_m"] = m.y
	ArmyRoute.set_garrison(repo, s, code)
	assert_eq(ArmyGround.seated_in(repo, s, code), "", "no garrison in the open")
	assert_eq(ArmyGround.camped_by(repo, s, code), "", "nor a camp by a town")
	assert_false(bool(SupplySystem.line_of(repo, s, code)["garrison"]))
	var rows: Array = []
	for sec: Dictionary in WarFolio.sections(repo, s, code):
		rows.append_array(sec.get("rows", []))
	var order: Variant = ""
	for row in rows:
		if Words.text(repo, s, (row as Dictionary).get("label", "")) == "Order":
			order = (row as Dictionary).get("text", "")
	assert_eq(order, WarFolio.order_word("camp"), "the folio says it is encamped")
	# the morale mark: no garrison bonus in a field camp
	var reg := Units.row(repo, code)
	var use := ArmyStores.supply_use(repo, reg, s)
	var score := ArmyStores.supply_score(repo, int(s.regiments[code]["supplies"]), use)
	assert_eq(ArmyStores.morale_mark(repo, score, ArmyGround.seated_in(repo, s, code) != ""),
		ArmyStores.morale_mark(repo, score, false))

# --- the ground's pace ------------------------------------------------------

func _a_road_point() -> Vector2:
	var codes := repo.routes.keys()
	codes.sort()
	for code in codes:
		var r: Dictionary = repo.routes[code]
		if String(r.get("group", "")) != "roads":
			continue
		for p: Vector2 in r["polyline"]:
			if _land_at(p) and ArmyTerrain.town_at(repo, p) == "":
				return p
	return Vector2(-1, -1)

func test_a_road_is_found_within_its_reach_and_not_beyond() -> void:
	var p := _a_road_point()
	assert_true(p.x >= 0.0, "the pack has roads")
	assert_eq(ArmyTerrain.road_at(repo, p), "road")
	var reach := repo.bal("army_road_reach_m") / float(ArmyRoute.metres_per_pack_px(repo))
	# straight off the road, far past the reach, until no route is near
	var far := Vector2(-1, -1)
	for i in range(1, 200):
		var q := p + Vector2(reach * float(i), 0.0)
		if _land_at(q) and ArmyTerrain.road_at(repo, q) == "":
			far = q
			break
	assert_true(far.x >= 0.0, "open country beside the road")

func test_the_ground_sets_the_pace() -> void:
	var reg := {"regiment_code": "t", "kingdom_code": "t", "is_naval": "0"}
	var p := _a_road_point()
	var id := MapEconomy.cell_at(repo, p)
	var tier := String(Elevation.tier_of(repo, float(repo.cells[id]["height"]))["tier"])
	@warning_ignore("integer_division")
	assert_eq(ArmyTerrain.ground_permille(repo, reg, p),
		int(repo.army_ground_speed["road"]) * int(repo.army_ground_speed["tier_" + tier]) / 1000,
		"on a road: the road's row times its height tier's")
	# off every road: the terrain's row
	var ids := repo.cells.keys()
	ids.sort()
	var checked := {}
	for cid: int in ids:
		var cell: Dictionary = repo.cells[cid]
		if MapTerrain.is_water(cell) or (cell["vertex_ids"] as PackedInt32Array).size() < 3:
			continue
		var at := MapTerrain.cell_center(repo, cell)
		if MapEconomy.cell_at(repo, at) != cid or ArmyTerrain.road_at(repo, at) != "":
			continue
		var t := ArmyTerrain.terrain_at(repo, at)
		if checked.has(t):
			continue
		checked[t] = true
		assert_eq(ArmyTerrain.ground_permille(repo, reg, at), int(repo.army_ground_speed.get(t, 1000)), t)
	assert_true(checked.has("plains") or checked.size() > 1, "several grounds checked: %s" % [checked.keys()])
	assert_gt(int(repo.army_ground_speed["road"]), int(repo.army_ground_speed["plains"]), "a road is faster")
	assert_lt(int(repo.army_ground_speed["forest"]), int(repo.army_ground_speed["plains"]), "a forest is slower")
	assert_lt(int(repo.army_ground_speed["mountains"]), int(repo.army_ground_speed["hills"]))

## The card's and the folio's line for that pace names a road, a trail or the
## terrain with the table's own word, its figure a whole share of the base pace.
func test_the_grounds_pace_is_said_in_a_message() -> void:
	var s := SuiteData.campaign(repo, 7)
	var words := {"road": Msg.make("war.ground.road"), "trail": Msg.make("war.ground.trail")}
	var checked := {}
	for code: String in repo.routes:
		for p: Vector2 in repo.routes[code]["polyline"]:
			for at: Vector2 in [p, p + Vector2(40, 0)]:
				if not _land_at(at):
					continue
				var road := ArmyTerrain.road_at(repo, at)
				if checked.has(road):
					continue
				checked[road] = true
				var reg := _reg_at(at, "t")
				@warning_ignore("integer_division")  # a whole share
				var pct := ArmyTerrain.ground_permille(repo, reg, at, s) / 10
				assert_eq(ArmyTerrain.ground_word(repo, s, reg), Msg.make("army.ground.pace", {
					"what": words.get(road, ArmyTerrain.word(ArmyTerrain.terrain_at(repo, at))), "pct": pct}), "'%s'" % road)
	assert_true(checked.has_all(["road", "trail", ""]), "a road, a trail and open country: %s" % [checked.keys()])

func test_a_column_on_a_road_marches_faster_than_one_off_it() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := _player_land(s)
	var step := ArmyRoute.day_step_m(repo, s, code)
	var p := _a_road_point()
	var day := s.absolute_day()
	var on := ArmyRoute.day_march_at(repo, s, code, p, day)
	var wx := Weather.speed_permille(repo, Weather.at(repo, s, p, day))
	@warning_ignore("integer_division")
	assert_eq(on, maxi(1, step * wx / 1000 * ArmyTerrain.ground_permille(repo, Units.row(repo, code), p) / 1000),
		"the day's metres: base x weather x ground")

## The arrival the ruler and the card promise is the day the column arrives,
## over a road and the open country and every day's weather on the way (a
## march short enough that its stores, which also set its pace, stay full).
func test_the_days_out_are_the_days_it_takes() -> void:
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	# the forecast is "if the road is clear" (guide/regiments.md, Clearance): no unit stands in the way
	var clearance: Variant = repo.balance["army_clearance_on"]
	SuiteData.no_clearance(repo)
	var engine := TickEngine.new(repo)
	var code := _player_land(s)
	var reg := Units.row(repo, code)
	var home := ArmyRoute.position_of(repo, s, reg)
	# a full train, so the stores stay above the low mark however the use moves with the ground
	s.regiments[code]["supplies"] = ArmyStores.max_units(repo, ArmyStores.supply_use(repo, reg, s))
	# a town of the realm some five days' clear march away
	var want := 5.0 * float(ArmyRoute.day_step_m(repo, s, code)) / float(ArmyRoute.metres_per_pack_px(repo))
	var dest := home
	for b: String in repo.burgs:
		if String(repo.burgs[b]["kingdom_code"]) == String(reg["kingdom_code"]) \
				and absf(_xy(b).distance_to(home) - want) < absf(dest.distance_to(home) - want):
			dest = _xy(b)
	ArmyRoute.set_march(repo, s, code, dest)
	var n := ArmyRoute.days_out(repo, s, code)
	assert_gt(n, 3, "a march of days")
	assert_eq(n, ArmyRoute.march_days_between(repo, s, code, home, dest), "one figure")
	for day in n:
		engine.advance_day(s)
		if day < n - 1:
			assert_eq(engine.day_arrivals, [], "still on the road at the end of day %d" % (day + 1))
			assert_eq(ArmyRoute.days_out(repo, s, code), n - day - 1, "one day fewer each day")
	assert_eq(engine.day_arrivals, [code], "it arrives as day %d ends" % n)
	repo.balance["army_clearance_on"] = clearance

# --- the pack's quarters ------------------------------------------------------

## Every land regiment opens the game
## inside a town its kingdom holds, on land in its own province.
func test_every_land_regiment_starts_in_a_town_its_kingdom_holds() -> void:
	var rows: Dictionary = repo.world_table("military", "regiments")
	var codes := rows.keys()
	codes.sort()
	for code: String in codes:
		var reg: Dictionary = rows[code]
		if String(reg.get("is_naval", "0")) == "1":
			continue
		var town := ArmyTerrain.held_town_of(repo, reg)
		assert_ne(town, "", code + " stands in a town of its own")
		assert_true(_land_at(ArmyRoute.position_of(repo, null, reg)), code + " stands on land")
		assert_eq(ArmyTerrain.province_of(repo, null, reg), String(reg["province_code"]), code + " in its province")

## The LIVE units the split made of them: every land unit whose regiment stood
## in a held town camps by that town (a royal train by its capital), and every
## unit with a camp_town is camped by a town its kingdom holds — so every one
## of them is fed.
func test_every_live_land_unit_starts_camped_by_a_town_its_kingdom_holds() -> void:
	var s := SuiteData.campaign(repo, 7)
	var parents: Dictionary = repo.world_table("military", "regiments")
	var roster := ArmySystem.roster(repo, s)
	var codes := roster.keys()
	codes.sort()
	var land := 0
	for code: String in codes:
		var unit: Dictionary = roster[code]
		if String(unit.get("is_naval", "0")) == "1":
			continue
		land += 1
		var parent := String(unit.get("parent_code", ""))
		var want := ""
		if parent != "":
			want = ArmyTerrain.held_town_of(repo, parents[parent])
		else:
			want = String(repo.kingdoms[String(unit["kingdom_code"])]["capital_burg"])
		assert_ne(want, "", code + ": its regiment stood in a held town")
		assert_eq(String(unit.get("camp_town", "")), want, code + " was placed by that town")
		var camp := String(unit.get("camp_town", ""))
		if camp != "" and ArmySystem.is_foe(s, code):
			# a raid host raised it: it left its camp (EnemyAi.spawn)
			assert_eq(ArmyGround.camped_by(repo, s, code), "", code + " raised: camps by no town")
		elif camp != "":
			assert_eq(ArmyGround.camped_by(repo, s, code), camp, code + " camps by it")
			assert_true(ArmyGround.holds(repo, s, String(unit["kingdom_code"]), camp), code + ": its kingdom holds it")
	assert_gt(land, 0)

## The crown's banner flies over the roster's household (`is_royal`), one unit
## of the regiment that stood nearest the capital, and that unit camps by the
## capital.
func test_the_household_camps_by_the_capital() -> void:
	var realm := repo.resolve_realm("player_realm")
	var capital := String(repo.kingdoms[realm]["capital_burg"])
	var crowned: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, realm):
		if String(r.get("is_royal", "0")) == "1":
			crowned.append(r)
	assert_eq(crowned.size(), 1, "one household a crown")
	assert_eq(String(crowned[0]["camp_town"]), capital)
