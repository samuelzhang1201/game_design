extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const CrownSiege := preload("res://tests/crown_siege.gd")
## The blockade (SiegeBlockade): a besieged town's entries
## close by men in descending share, its stores move by what the open entries
## let in, its defenders starve at none, and a starving garrison yields under
## the laws. A crown town's inflows (TownStores.deposit_month) and its
## garrison's supply lines (SupplyLines.siege_cut) are gated by the entries.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


## --- helpers ----------------------------------------------------------------

## The town's routes are replaced by three made ones (pack px, straight): a
## road east, a trail drawn INTO the town from the south (its near end last),
## and a sea route west. Raw shares 400 / 200 / 300 and the countryside's 300
## (siege_entries.csv) over 1200: 333.3, 166.7, 250, 250 → 333, 167, 250, 250.
func _made_routes(town: String) -> void:
	var b := repo.burgs[town]
	var tp := b.at
	# the trail comes in over dry land (a closing unit camps at its entry,
	# never on the water: MapEconomy.is_dry), from the south unless that is sea
	var entry_px := float(repo.bal("siege_entry_km")) * 1000.0 / float(MapCoords.metres_per_pack_px(repo))
	var trail := Vector2(0, 400) if MapEconomy.is_dry(repo, tp + Vector2(0, entry_px)) else Vector2(0, -400)
	repo.routes.clear()
	for row: Array in [["zz_road", "roads", PackedVector2Array([tp, tp + Vector2(400, 0)])],
			["zz_trail", "trails", PackedVector2Array([tp + trail, tp])],
			["zz_sea", "searoutes", PackedVector2Array([tp, tp + Vector2(-400, 0)])]]:
		repo.routes[row[0]] = {"route_code": row[0], "group": row[1], "from_burg": town, "to_burg": "",
			"polyline": row[2]}


## A crown unit besieges a raider town with the made routes: {s, town, id, unit}.
## The town raises its militia (or wakes its garrison) as the record opens.
func _foreign() -> Dictionary:
	var s := SuiteData.campaign(repo, 7)
	repo = SuiteData.no_clearance(repo)
	var raider := repo.resolve_realm("raider_realm")
	var towns: Array = repo.burgs.keys()
	towns.sort()
	var town := ""
	for t: String in towns:
		if MapOwnership.town_holder(repo, s, t) == raider:
			town = t
			break
	assert_ne(town, "", "a raider town")
	_made_routes(town)
	var unit := String(Play.land_regiments(repo)[0])
	Play.place(repo, s, unit, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	var id := SiegeOpening.open_units(repo, s, town, repo.resolve_realm("player_realm"), [unit], "task_test")
	return {"s": s, "town": town, "id": id, "unit": unit}


## --- the stores ---------------------------------------------

func test_stores_fall_by_the_closed_share() -> void:
	# stores 100, need 10, open inflow 4 (an open share of 400): 100 − 10 + 4 = 94
	var st := 100
	var days: Array = []
	for d in 10:
		st = SiegeBlockade.stores_day(st, 10, 400)
		days.append(st)
	assert_eq(days[0], 94, "day 1")
	assert_eq(days[2], 82, "day 3: 100 − 3 × 6")
	assert_eq(days[9], 40, "day 10: 100 − 10 × 6")
	st = 100
	for d in 10:
		st = SiegeBlockade.stores_day(st, 10, 0)
	assert_eq(st, 0, "fully closed: 0 on day 10")
	assert_eq(SiegeBlockade.stores_day(st, 10, 0), 0, "never below 0")
	assert_eq(SiegeBlockade.stores_day(100, 10, 1000), 100, "every entry open: nothing lost")


## --- the entries ----------------------------------------------------------------

func test_entries_by_route_and_share() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := String(repo.burgs.keys()[0])
	_made_routes(town)
	var entries := SiegeBlockade.entries_of(repo, town)
	assert_eq(entries.keys().size(), 4, "three routes and the countryside")
	var shares := {}
	for e: String in entries:
		shares[e] = entries[e].inflow_share
		assert_eq(entries[e].closed_by, "", "all open")
	assert_eq(shares, {"zz_road": 333, "zz_trail": 167, "zz_sea": 250, Siege.COUNTRYSIDE: 250})
	var b := repo.burgs[town]
	var tp := b.at
	var px := float(repo.bal("siege_entry_km")) * 1000.0 / float(MapCoords.metres_per_pack_px(repo))
	var road := MapCoords.pack_to_metres(repo, tp + Vector2(px, 0))
	assert_eq([entries["zz_road"].x_m, entries["zz_road"].y_m], [road.x, road.y],
		"siege_entry_km along the road from the town")
	var trail := MapCoords.pack_to_metres(repo, tp + Vector2(0, px))
	assert_eq([entries["zz_trail"].x_m, entries["zz_trail"].y_m], [trail.x, trail.y],
		"measured from the trail's end at the town, though it is drawn into it")
	var home := MapManors.town_point_m(repo, town)
	assert_eq([entries[Siege.COUNTRYSIDE].x_m, entries[Siege.COUNTRYSIDE].y_m],
		[home.x, home.y], "the countryside at the town")
	repo.routes.clear()
	var alone := SiegeBlockade.entries_of(repo, town)
	assert_eq(alone.keys(), [Siege.COUNTRYSIDE], "no route: the countryside alone")
	assert_eq(alone[Siege.COUNTRYSIDE].inflow_share, 1000)
	assert_not_null(s)


## --- closing ---------------------------------------------------------------------

func test_too_few_men_close_no_entry() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var fit := ArmySystem.fit_count(repo, s, f["unit"])
	assert_gt(fit, 0)
	# the unit's men are short of one entry's need: the town keeps every share
	repo.balance["siege_blockade_men_per_entry"] = fit + 1
	SiegeBlockade.close(repo, s, f["id"])
	var rec: Siege = s.sieges[f["id"]]
	assert_eq(rec.open_share(), 1000, "nothing closed")
	# just enough for one: the largest entry (the road, 333) closes, no more
	repo.balance["siege_blockade_men_per_entry"] = fit
	SiegeBlockade.close(repo, s, f["id"])
	var entries := rec.entries
	assert_eq(entries["zz_road"].closed_by, String(f["unit"]), "the road, by its unit")
	for e: String in ["zz_trail", "zz_sea", Siege.COUNTRYSIDE]:
		assert_eq(entries[e].closed_by, "", e + " open")
	assert_eq(rec.open_share(), 667, "1000 − 333")
	var at := Units.at_m(repo, s, f["unit"])
	var reach := int(repo.bal("siege_entry_reach_m"))
	assert_true(MapCoords.dist2(at, Vector2i(entries["zz_road"].x_m, entries["zz_road"].y_m)) \
		<= reach * reach, "the unit camps at its entry")
	assert_true(SiegeGround.deployed_at(repo, s, f["unit"], f["town"]), "and still besieges the town")


## The clearance keeps a besieger off a garrison farther than a road entry lies from the town.
func test_a_way_into_a_garrisoned_town_is_shut_beside_it() -> void:
	var siege := CrownSiege.new("walls")
	siege.besiege([siege.near, siege.far])
	siege.until_open()
	# on the side away from the next town, whose regiment would meet it on the road
	Play.place(siege.repo, siege.state, siege.far, Play.town_m(siege.repo, siege.town) + Vector2i(-8800, 0), ArmySystem.ORDER_GARRISON)
	siege.day()
	var rec := siege.record()
	var seated := ArmySeats.seat_of(siege.repo, siege.state, siege.town)
	assert_true(CampSlots.clearance_on(siege.repo))
	assert_ne(seated, "", "its militia holds the town's seat")
	var roads := rec.entries.values().filter(func(entry: Siege.Entry) -> bool: return entry.closed_by != "" and entry.group != Siege.COUNTRYSIDE)
	assert_eq([rec.closed_ways(), roads.size()], [2, 1], "a regiment on a road, the other in the open country")
	if roads.is_empty():
		return
	var way: Siege.Entry = roads[0]
	var at := siege.state.regiments[way.closed_by].at()
	assert_true(MapCoords.within_m(at, Vector2i(way.x_m, way.y_m), int(siege.repo.bal("siege_entry_reach_m"))), "within reach of the way")
	assert_true(SiegeGround.deployed_at(siege.repo, siege.state, way.closed_by, siege.town), "and still before the town")
	var arm := Units.arm_of(siege.repo, Units.row(siege.repo, way.closed_by, siege.state))
	assert_true(CampSlots.is_clear(siege.repo, ArmyGround.held_taken(siege.repo, siege.state, way.closed_by), at,
		CampSlots.arm_radius(siege.repo, arm)), "clear of everybody")


func test_a_held_entry_stays_with_its_unit() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var town: String = f["town"]
	# the record's unit is the later code; an arrival sorting before it comes next
	var units: Array = Play.land_regiments(repo).slice(0, 4)
	units.sort()
	var held := String(f["unit"])
	var early := String(units[0]) if String(units[0]) != held else String(units[1])
	if early > held:
		var swap := held
		held = early
		early = swap
		var staged := Siege.edit_of(s, f["id"])
		staged.touch()
		staged.units.assign([held])
		Play.place(repo, s, held, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
		Play.place(repo, s, f["unit"], Play.town_m(repo, town) + Vector2i(0, 400000), ArmySystem.ORDER_STANDBY)
	repo.balance["siege_blockade_men_per_entry"] = mini(ArmySystem.fit_count(repo, s, held), ArmySystem.fit_count(repo, s, early))
	SiegeBlockade.close(repo, s, f["id"])
	var entries: Dictionary[String, Siege.Entry] = s.sieges[f["id"]].entries
	assert_eq(entries["zz_road"].closed_by, held, "the road, by the first unit there")
	Play.place(repo, s, early, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	SiegeOpening.open_units(repo, s, town, repo.resolve_realm("player_realm"), [early], "task_test")
	SiegeBlockade.close(repo, s, f["id"])
	assert_eq(entries["zz_road"].closed_by, held, "the arrival sorting first does not take it over")
	assert_eq(entries[Siege.COUNTRYSIDE].closed_by, early, "the arrival closes the next entry")


func test_a_sea_entry_never_closes() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	repo.balance["siege_blockade_men_per_entry"] = 1
	var units: Array = Play.land_regiments(repo).slice(0, 4)
	for c: String in units:
		Play.place(repo, s, c, Play.town_m(repo, f["town"]), ArmySystem.ORDER_GARRISON)
	SiegeOpening.open_units(repo, s, f["town"], repo.resolve_realm("player_realm"), units, "task_test")
	SiegeBlockade.close(repo, s, f["id"])
	var rec: Siege = s.sieges[f["id"]]
	assert_eq(rec.entries["zz_sea"].closed_by, "", "the sea stays open")
	assert_eq(rec.open_share(), 250, "the port keeps its sea share")


func test_relief_requires_an_open_route() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	repo.balance["siege_blockade_men_per_entry"] = ArmySystem.fit_count(repo, s, f["unit"])
	SiegeBlockade.close(repo, s, f["id"])
	var rec: Siege = s.sieges[f["id"]]
	assert_eq(rec.open_share(), 667)
	# a relief column of the town's kingdom comes up beside the entry: flags on
	# the horizon reopen nothing
	var relief := String(ArmySystem.live_regiments(repo, s, Play.host(repo, "main"))[0])
	var road := Vector2i(rec.entries["zz_road"].x_m, rec.entries["zz_road"].y_m)
	Play.place(repo, s, relief, road + Vector2i(1000, 0), ArmySystem.ORDER_GARRISON)
	SiegeBlockade.close(repo, s, f["id"])
	assert_eq(rec.entries["zz_road"].closed_by, String(f["unit"]), "still closed")
	assert_eq(rec.open_share(), 667)
	# only when the closing unit is driven off (it falls back) does the road open
	Regiment.edit_of(s, f["unit"]).tie.disengaging = 1
	SiegeBlockade.close(repo, s, f["id"])
	assert_eq(rec.entries["zz_road"].closed_by, "", "reopened")
	assert_eq(rec.open_share(), 1000)


## --- a foreign town's food and hunger ---------------------------------------------

func test_a_foreign_town_opens_with_its_stores_and_starves() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var town: String = f["town"]
	var rec: Siege = s.sieges[f["id"]]
	var defs := ArmyGround.defenders_of(repo, s, town)
	assert_false(defs.is_empty(), "the town has defenders")
	var ration := 0
	for c: String in defs:
		ration += ArmyStores.day_bite(ArmyStores.supply_use(repo, Units.row(repo, c, s), s), s.day)
	@warning_ignore("integer_division")
	var civil := repo.burgs[town].population * int(repo.bal("siege_civil_need_permille")) / 1000
	var need := ration + civil
	assert_eq(SiegeBlockade.need(repo, s, town), need, "the defenders' ration and the people's")
	var days := repo.siege_tactics[TownWalls.works_of(repo, s, town)].stores_days
	assert_eq(rec.stores, need * days, "need × stores_days by works at open")
	repo.balance["siege_blockade_men_per_entry"] = ArmySystem.fit_count(repo, s, f["unit"])
	var before := rec.stores
	SiegeBlockade.day(repo, s, f["id"])
	@warning_ignore("integer_division")
	rec = s.sieges[f["id"]]
	assert_eq(rec.stores, maxi(0, before - need + need * 667 / 1000), "the day: the road closed")
	assert_false(SiegeSystem.starving(repo, s, town))
	Siege.edit_of(s, f["id"]).set_stores(0)
	var morale := {}
	for c: String in defs:
		morale[c] = int(s.foes[c].morale)
	SiegeBlockade.day(repo, s, f["id"])
	assert_true(SiegeSystem.starving(repo, s, town), "no stores, defenders standing")
	for c: String in defs:
		assert_eq(int(s.foes[c].morale), maxi(0, int(morale[c]) - int(repo.bal("army_morale_starving_day"))),
			c + " goes hungry")


func test_a_starving_town_yields_under_quarter() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var town: String = f["town"]
	var defs := ArmyGround.defenders_of(repo, s, town)
	var men := 0
	for c: String in defs:
		men += ArmySystem.living_count(repo, s, c)
		Regiment.edit_of(s, c).morale = 10
	Siege.edit_of(s, f["id"]).set_stores(0)
	var events := HostSieges.settle_day(repo, s)
	var taken := events.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "siege_ours_taken")
	assert_eq(taken.size(), 1, "the town is handed over")
	assert_eq(int(taken[0].get("yielded", 0)), 1, "by hunger")
	assert_eq(s.occupations[town].occupier, repo.resolve_realm("player_realm"))
	var held := 0
	for batch: PrisonerBatch in s.prisoner_batches.values():
		if batch.holder_code == f["unit"]:
			held += batch.commoners + batch.nobles
	assert_gt(held, 0)
	assert_eq(held, men, "the garrison, fit and wounded, are the besieger's captives")


func test_no_yield_under_refused_quarter() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var town: String = f["town"]
	for c: String in ArmyGround.defenders_of(repo, s, town):
		Regiment.edit_of(s, c).morale = 10
	Siege.edit_of(s, f["id"]).set_stores(0)
	s.law_in_force["unit:" + String(f["unit"])] = LawsHeld.new({"quarter": LawVersion.new("refuse", 1)})
	assert_eq(CampLaws.value(repo, s, "quarter", f["unit"]), "refuse")
	HostSieges.settle_day(repo, s)
	assert_false(s.occupations.has(town), "no yield is accepted")
	assert_true(s.sieges.has(f["id"]), "the siege goes on")
	assert_true(SiegeSystem.starving(repo, s, town), "the town holds on, starving")


## --- a crown town's inflows ----------------------------------------------------------

## The main host besieges the depot, its first column at the town; `guard`
## garrisons it. {s, town, host, first, guard, id}.
func _crown_besieged() -> Dictionary:
	repo = SuiteData.flat_ground(repo)
	repo.balance["ai_retreat_supply_days"] = 0
	Play.storm_rest(repo, 99)
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 10
	var host := Play.host(repo, "main")
	var units := ArmySystem.live_regiments(repo, s, host)
	var first := String(units[0])
	var guard := String(Play.land_regiments(repo)[0])
	var town := TownStores.depot(repo, s)
	var at := Play.town_m(repo, town)
	Play.park_army(repo, s, at + Vector2i(500000, 0))
	for c: String in s.foes.keys():
		if c != first:
			s.foes.erase(c)
	for h: String in s.ai_hosts.keys():
		if h != host:
			s.ai_hosts.erase(h)
	Play.place(repo, s, guard, at, ArmySystem.ORDER_GARRISON)
	Play.place(repo, s, first, at + Vector2i(3000, 0), ArmySystem.ORDER_STANDBY)
	Regiment.edit_of(s, first).supplies = 100000
	Regiment.edit_of(s, first).morale = 100
	s.ai_hosts[host].mode = "ADVANCE"
	s.ai_hosts[host].target_kind = "town"
	s.ai_hosts[host].target_id = town
	EnemyAi.step_day(repo, s)
	s.day += 1
	EnemyAi.step_day(repo, s)
	assert_true(SiegeGround.besieged(repo, s, town), "the depot is besieged")
	var id := Siege.of_town(s, town)
	SiegeBlockade.ensure(repo, s, id)
	return {"s": s, "town": town, "host": host, "first": first, "guard": guard, "id": id}


func test_a_crown_towns_month_comes_in_by_its_open_share() -> void:
	var c := _crown_besieged()
	var s: GameState = c["s"]
	var town: String = c["town"]
	var rec: Siege = s.sieges[c["id"]]
	Siege.edit_of(s, c["id"]).close_entries({Siege.COUNTRYSIDE: c["first"]})
	rec = s.sieges[c["id"]]
	var share := 1000 - rec.entries[Siege.COUNTRYSIDE].inflow_share
	assert_eq(rec.open_share(), share)
	var outside := TownStores.nearest_unbesieged(repo, s, town)
	assert_ne(outside, town, "another realm town takes what is kept out")
	var inflow := TownStores.month_inflow(repo, s)
	var row: TownStock = inflow.get(town, TownStock.new())
	var other: TownStock = inflow.get(outside, TownStock.new())
	assert_gt(row.lord + row.crown, 0, "the town has a month")
	var upg := TownStores.units_per_gold(repo)
	var was := TownStores.stock_of(s, town).clone() as TownStock
	var was_out := TownStores.stock_of(s, outside).clone() as TownStock
	TownStores.deposit_month(repo, s)
	for pool: String in ["lord", "crown"]:
		@warning_ignore("integer_division")
		var got := row.held(pool) * share / 1000
		assert_eq(TownStores.stock_of(s, town).held(pool) - was.held(pool), got * upg, pool + " at the open share")
		assert_eq(TownStores.stock_of(s, outside).held(pool) - was_out.held(pool),
			(other.held(pool) + row.held(pool) - got) * upg, pool + ": the rest lands outside")


func test_a_line_is_cut_only_through_a_closed_entry() -> void:
	var c := _crown_besieged()
	var s: GameState = c["s"]
	var town: String = c["town"]
	var rec: Siege = s.sieges[c["id"]]
	var home := MapManors.town_point_m(repo, town)
	var point := home + Vector2i(3000, 0)
	var ways: Dictionary[String, Siege.Entry] = {"zz_road": Siege.Entry.make("roads", point, 700),
		Siege.COUNTRYSIDE: Siege.Entry.make(Siege.COUNTRYSIDE, home, 300)}
	var staged := Siege.edit_of(s, c["id"])
	staged.set_blockade(ways, staged.stores)
	staged.close_entries({Siege.COUNTRYSIDE: c["first"]})
	var p := MapCoords.metres_to_pack(repo, point)
	var through := PackedVector2Array([p + Vector2(0, -1), p + Vector2(0, 1), MapCoords.metres_to_pack(repo, home)])
	assert_eq(ArmyGround.garrison_town(repo, s, c["guard"]), town, "the guard garrisons it")
	assert_true(SupplyLines.siege_cut(repo, s, c["guard"], through).is_empty(),
		"a closed countryside cuts no road, an open road lets the line through")
	Siege.edit_of(s, c["id"]).close_entries({"zz_road": c["first"], Siege.COUNTRYSIDE: c["first"]})
	var cut := SupplyLines.siege_cut(repo, s, c["guard"], through)
	assert_false(cut.is_empty(), "the road's closed entry cuts it")
	assert_eq(cut["at"], p, "at the entry")
	var away := PackedVector2Array([p + Vector2(0, -400), p + Vector2(0, -300)])
	assert_true(SupplyLines.siege_cut(repo, s, c["guard"], away).is_empty(), "a road that passes no closed entry flows")


func test_a_record_round_trips_its_blockade() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	repo.balance["siege_blockade_men_per_entry"] = ArmySystem.fit_count(repo, s, f["unit"])
	SiegeBlockade.day(repo, s, f["id"])
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	var rec: Siege = back.sieges[f["id"]]
	assert_eq(rec.open_share(), 667)
	assert_eq(rec.stores, s.sieges[f["id"]].stores)
	var floats: Array = []
	Play.floats_in(GameState.decode_values(s.to_dict()["sieges"]), "sieges", floats)
	assert_eq(floats, [], "whole numbers")


## --- the besiegers' own food --------------------------------------------

## The road by which the besieger of `_foreign` is fed: the made road, from its far end to the town.
func _road_in(town: String) -> PackedVector2Array:
	return PackedVector2Array([repo.burgs[town].at + Vector2(400, 0), repo.burgs[town].at])


func test_a_garrison_shut_in_reaches_a_road_only_by_a_way_out() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var town := String(f["town"])
	var raider := repo.resolve_realm("raider_realm")
	repo.pack_stances["%s>%s" % [repo.resolve_realm("player_realm"), raider]] = "Enemy"
	ForeignRealm.edit_of(s, raider).band = "Enemy"
	for code: String in s.foes.keys():
		if not code in ArmyGround.defenders_of(repo, s, town):
			s.foes.erase(code)
	var guards := ArmyGround.defenders_of(repo, s, town)
	assert_gt(guards.size(), 0, "the town has raised its men")
	assert_eq(ArmyGround.shut_in(repo, s).keys(), guards)
	assert_eq(SupplyLines.cut_point(repo, s, _road_in(town)).get("by"), raider, "the way beside the road is open")
	Siege.edit_of(s, f["id"]).close_entries({"zz_road": f["unit"]})
	assert_eq(SupplyLines.cut_point(repo, s, _road_in(town)), {}, "the way is shut: they reach no road")
	var relief := HostMind.new()
	relief.aim(HostMind.KIND_RELIEF, town)
	s.ai_hosts["relief"] = relief
	var come := Regiment.edit_of(s, guards[0])
	come.garrison_of = ""
	come.host = "relief"
	assert_eq(SupplyLines.cut_point(repo, s, _road_in(town)).get("by"), raider, "a host come to its relief stands in the open")
	come.host = ""
	come.garrison_of = town
	Regiment.edit_of(s, f["unit"]).order = ArmySystem.ORDER_MARCH
	assert_eq(SupplyLines.cut_point(repo, s, _road_in(town)).get("by"), raider, "with nobody before the town they come out")


## A month of the besieger's meals and wagons, past a garrison whose ways out are shut; then one is opened.
func test_a_siege_with_a_supply_line_keeps_its_food() -> void:
	var f := _foreign()
	var s: GameState = f["s"]
	var unit := String(f["unit"])
	repo.balance["supply_point_max_days"] = 1000.0
	var raider := repo.resolve_realm("raider_realm")
	repo.pack_stances["%s>%s" % [repo.resolve_realm("player_realm"), raider]] = "Enemy"
	ForeignRealm.edit_of(s, raider).band = "Enemy"
	var guards := ArmyGround.defenders_of(repo, s, f["town"])
	assert_gt(guards.size(), 0)
	for code: String in s.foes.keys():
		if not code in guards:
			s.foes.erase(code)
	var towns := SupplyLines.mark_ahead(repo, s, unit, SupplyLines.eligibility(repo, s, unit))
	var from := String(SupplyLines.rear_order(repo, s, unit, towns)[0])
	assert_eq(towns[from], Msg.ok())
	TownStores.add(s, from, "crown", 100000)
	s.supply_lines[unit] = SupplyLines.new_record(from, 1000, 1)
	SupplyLine.edit_of(s, unit).state = SupplyLines.FLOWING
	var reg := Units.row(repo, unit, s)
	@warning_ignore("integer_division")
	Regiment.edit_of(s, unit).supplies = ArmyStores.supply_use(repo, reg, s) / 2
	Siege.edit_of(s, f["id"]).close_entries({"zz_road": unit, "zz_trail": unit})
	for _i: int in 30:
		SupplyLines.day_step(repo, s)
		ArmyStores.eat_day(repo, s)
	assert_eq(SupplyLines.state_of(s, unit), SupplyLines.FLOWING)
	assert_gt(s.regiments[unit].supplies, 0, "half a month's food has lasted the month")
	Siege.edit_of(s, f["id"]).close_entries({})
	SupplyLines.day_step(repo, s)
	assert_eq(SupplyLines.state_of(s, unit), SupplyLines.CUT, "by the way out")
