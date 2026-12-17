extends GutTest
## MapManors (MANOR_SYSTEM.md): manors as units — held by a house, their
## people a share of their province's, buildings, rent and a price — with
## hand-computed values over a tiny fixture pack.
##
## Two land squares in province "p" (bound to House Valorin, seat Shole):
## cell 1 is 10x10 on rich land (value 0.8, weight 80), cell 2 is 20x10 on
## poor land (value 0.4, weight 80) and holds the burg Shole (1 000 people).
## Cell 3 is sea. Cell 4 is a manor in province "q", which is unbound, so
## its house is named after q's seat, the burg Wick.

func _repo() -> DataRepository:
	var r := DataRepository.new()
	r.seats = {"steward": {}}
	r.roles = [{"id": "steward"}, {"id": "cousin"}]
	r.balance = {"manor_tax_per_1000": 20.0, "tax_rate_base": 5.0,
		"tariff_per_sales_tax": 2.0, "manor_price_per_1000": 40.0,
		"manor_price_per_unit": 2.0, "manor_price_building_ratio": 0.5,
		"manor_price_land_swing": 0.6, "manor_markup_max": 0.5, "manor_sell_ratio": 0.7,
		"manor_defence_base": 10.0,
		# LEDGER M5: no urban population is seeded on this fixture's state, so
		# these three never move the artisans' bonus off 0 — they only keep
		# work_speed_permille's repo.bal() calls from asserting.
		"artisan_per_step": 2000.0, "artisan_step_permille": 50.0, "artisan_speed_cap_permille": 500.0}
	r.biomes = {1: {"habitability": "80"}, 2: {"habitability": "40"}}
	r.vertices = {0: Vector2(0, 0), 1: Vector2(10, 0), 2: Vector2(10, 10), 3: Vector2(0, 10),
		4: Vector2(30, 0), 5: Vector2(30, 10), 6: Vector2(0, 20), 7: Vector2(10, 20),
		8: Vector2(50, 0), 9: Vector2(60, 0), 10: Vector2(60, 10), 11: Vector2(50, 10)}
	r.cells = {
		1: {"vertex_ids": PackedInt32Array([0, 1, 2, 3]), "height": 30.0, "biome_id": 1,
			"water": "", "neighbor_ids": PackedInt32Array([2, 3])},
		2: {"vertex_ids": PackedInt32Array([1, 4, 5, 2]), "height": 30.0, "biome_id": 2,
			"water": "", "neighbor_ids": PackedInt32Array([1])},
		3: {"vertex_ids": PackedInt32Array([3, 2, 7, 6]), "height": 5.0, "biome_id": 0,
			"water": "ocean", "neighbor_ids": PackedInt32Array([1])},
		4: {"vertex_ids": PackedInt32Array([8, 9, 10, 11]), "height": 30.0, "biome_id": 1,
			"water": "", "neighbor_ids": PackedInt32Array()},
	}
	r.manors = {
		1: {"cell_id": 1, "manor_code": "ashcombe", "label": "Ashcombe", "province_code": "p",
			"burg_code": "", "culture_code": "c"},
		2: {"cell_id": 2, "manor_code": "shole_manor", "label": "Shole Manor", "province_code": "p",
			"burg_code": "shole", "culture_code": "c"},
		4: {"cell_id": 4, "manor_code": "farholt", "label": "Farholt", "province_code": "q",
			"burg_code": "", "culture_code": "c"},
	}
	for id: int in r.manors:
		r.manor_by_code[String(r.manors[id]["manor_code"])] = id
		r.manor_by_label[String(r.manors[id]["label"]).to_lower()] = id
	r.provinces = {
		"p": {"province_code": "p", "label": "Prov", "kingdom_code": "k", "capital_burg": "shole"},
		"q": {"province_code": "q", "label": "Quay", "kingdom_code": "k2", "capital_burg": "wick"},
	}
	r.burgs = {
		"shole": {"burg_code": "shole", "label": "Shole", "province_code": "p", "population": "1000"},
		"wick": {"burg_code": "wick", "label": "Wick", "province_code": "q", "population": "500"},
	}
	r.house_bindings = {"p": "Valorin"}
	r.realm_bindings = {"player_realm": "k"}  # p is the realm's: the crown controls only its own (siege step 3b)
	r.manor_buildings = {
		"mill": {"building_code": "mill", "label": "Mill", "cost_gold": "40", "civil_cost": "30",
			"tax_bonus": "0.05", "output_bonus": "0.15", "defence_bonus": "0", "church_bonus": "0"},
		"palisade": {"building_code": "palisade", "label": "Palisade", "cost_gold": "45",
			"civil_cost": "20", "tax_bonus": "0", "output_bonus": "0", "defence_bonus": "10",
			"church_bonus": "0"},
	}
	r.world_schema = [
		{"path": "economy.provinces.*.rural_population", "type": "int", "min": "0",
			"max": "100000000", "enum_values": "", "good_direction": "1", "llm_cap": "2000",
			"alias_to": "", "alias_scale_key": ""},
		{"path": "economy.provinces.*.urban_population", "type": "int", "min": "0",
			"max": "100000000", "enum_values": "", "good_direction": "1", "llm_cap": "1000",
			"alias_to": "", "alias_scale_key": ""},
	]
	r._register_table("economy", "provinces", {
		"p": {"province_code": "p", "rural_population": "3000", "urban_population": "1000"},
		"q": {"province_code": "q", "rural_population": "800", "urban_population": "0"},
	})
	r._register_table("economy", "production", {})
	MapManors.invalidate()
	MapEconomy.forget()
	return r

## The manor's chief-good yield, whole units a month.
func _focus_units(r: DataRepository, s: GameState, cell: int) -> Dictionary:
	return ManorEconomy.focus_units(r, s, cell, MapManors.people_of(r, s, cell), s.tick)

func _state() -> GameState:
	var s := GameState.new()
	s.rng = Rng.new(1)
	s.tick = 3
	s.metrics = {"tax_rate": 5.0, "tariff_rate": 3.0}
	s.player_setup = {"first_name": "Anne", "family_name": "Rex", "flag": ""}
	var steward := Character.new()
	steward.id = "steward"
	steward.family_name = "Valorin"
	steward.opinion = 40
	s.characters["steward"] = steward
	s.council = {"steward": "steward"}
	var cousin := Character.new()
	cousin.id = "cousin"
	cousin.family_name = "Valorin"
	cousin.opinion = -80
	s.characters["cousin"] = cousin
	return s

func test_a_manor_is_named_and_placed_by_the_pack() -> void:
	var r := _repo()
	assert_true(MapManors.is_manor(r, 1))
	assert_false(MapManors.is_manor(r, 3), "the sea is no manor")
	assert_eq(MapManors.label_of(r, 1), "Ashcombe")
	assert_eq(MapManors.code_of(r, 2), "shole_manor")
	assert_eq(MapManors.province_of(r, 2), "p")
	assert_eq(MapManors.burg_of(r, 2), "shole")
	assert_eq(MapManors.manors_of_province(r, "p"), [1, 2])
	assert_eq(MapManors.manors_of_province(r, "none"), [])

func test_find_takes_a_code_a_label_or_a_number() -> void:
	var r := _repo()
	assert_eq(MapManors.find(r, "ashcombe"), 1, "code")
	assert_eq(MapManors.find(r, "Ashcombe"), 1, "label")
	assert_eq(MapManors.find(r, " ASHCOMBE manor "), 1, "any case, with the word")
	assert_eq(MapManors.find(r, "Shole"), 2, "a burg manor by its town's name")
	assert_eq(MapManors.find(r, "shole manor"), 2)
	assert_eq(MapManors.find(r, "2"), 2, "a cell id")
	assert_eq(MapManors.find(r, "Nowhere"), -1)
	assert_eq(MapManors.find(r, ""), -1)

func test_an_unmoved_manor_belongs_to_its_provinces_house() -> void:
	var r := _repo()
	var s := _state()
	assert_eq(MapManors.owner_of(r, s, 1), "Valorin", "the bound house")
	assert_eq(MapManors.owner_of(r, s, 4), "Wick", "an unbound province: the house of its seat")
	assert_eq(MapManors.crown(s), "Rex")
	assert_false(MapManors.is_crowns(r, s, 1))
	assert_eq(MapManors.holdings_of_province(r, s, "p"), {"Valorin": 2})

func test_a_houses_voice_is_its_councillor_then_any_member_then_nobody() -> void:
	var r := _repo()
	var s := _state()
	assert_eq(MapManors.house_voice(r, s, "Valorin"), "steward", "the councillor first")
	s.council.clear()
	assert_eq(MapManors.house_voice(r, s, "Valorin"), "steward", "then the first member of the roles table")
	assert_eq(MapManors.house_opinion(r, s, "Valorin"), 40)
	s.characters.erase("steward")
	assert_eq(MapManors.house_opinion(r, s, "Valorin"), -80, "then the next member of the table")
	r.roles = []
	assert_eq(MapManors.house_voice(r, s, "Valorin"), "cousin", "then the first by id")
	s.characters.erase("cousin")
	assert_eq(MapManors.house_voice(r, s, "Valorin"), "")
	assert_eq(MapManors.house_opinion(r, s, "Valorin"), 0, "no voice: neutral")

func test_set_owner_needs_a_manor_a_known_house_a_change_and_a_reason() -> void:
	var r := _repo()
	var s := _state()
	assert_false(MapManors.set_owner(r, s, 3, "Rex", "bought"), "the sea")
	assert_false(MapManors.set_owner(r, s, 1, "Nobody", "bought"), "an unknown house")
	assert_false(MapManors.set_owner(r, s, 1, "Valorin", "bought"), "already theirs")
	assert_false(MapManors.set_owner(r, s, 1, "Rex", "   "), "no reason")
	assert_true(s.manor_owner.is_empty(), "nothing moved")
	assert_true(MapManors.set_owner(r, s, 1, "Rex", "bought from House Valorin for 81 gold"))
	assert_eq(MapManors.owner_of(r, s, 1), "Rex")
	assert_true(MapManors.is_crowns(r, s, 1))
	assert_eq(s.manor_owner, {"1": "Rex"}, "sparse: only the moved manor")
	assert_eq(s.manor_log.size(), 1)
	assert_eq(s.manor_log[0], {"tick": 3, "cell": 1, "from": "Valorin", "to": "Rex",
		"reason": "bought from House Valorin for 81 gold"})
	assert_eq(MapManors.holdings_of_province(r, s, "p"), {"Valorin": 1, "Rex": 1})
	assert_eq(MapManors.manors_of_house(r, s, "Rex"), [1])
	assert_eq(MapManors.manors_of_house(r, s, "Rex", "k2"), [], "none in the other realm")
	assert_true(MapManors.set_owner(r, s, 1, "Wick", "sold on"), "a seat's house is known")
	assert_true(MapManors.is_known_house(r, s, "Valorin"))
	assert_false(MapManors.is_known_house(r, s, ""))

## Neighbouring provinces get different shade levels:
## cells 1 (p) and 4 (q) do not touch, so p and q may share a level; make
## them touch and they must not. shade() moves a colour by level.
func test_provinces_that_touch_take_different_shades() -> void:
	var r := _repo()
	assert_eq(MapManors.province_neighbours(r), {}, "p and q do not touch")
	var apart := MapManors.province_shades(r, 5)
	assert_eq(int(apart["p"]), 0)
	assert_eq(int(apart["q"]), 0, "apart, both take the first level")
	MapManors.invalidate()
	r.cells[2]["neighbor_ids"] = PackedInt32Array([1, 4])
	r.cells[4]["neighbor_ids"] = PackedInt32Array([2])
	var touching := MapManors.province_neighbours(r)
	assert_eq(touching["p"], ["q"])
	assert_eq(touching["q"], ["p"])
	var shades := MapManors.province_shades(r, 5)
	assert_ne(int(shades["p"]), int(shades["q"]), "touching, they differ")
	var base := Color(0.5, 0.5, 0.5, 0.8)
	assert_eq(ManorPalette.shade(base, 0, 0.1), base)
	assert_almost_eq(ManorPalette.shade(base, 1, 0.1).r, 0.55, 0.001, "1: a step lighter")
	assert_almost_eq(ManorPalette.shade(base, 2, 0.1).r, 0.45, 0.001, "2: a step darker")
	assert_almost_eq(ManorPalette.shade(base, 3, 0.1).r, 0.6, 0.001, "3: two steps lighter")
	assert_almost_eq(ManorPalette.shade(base, 2, 0.1).a, 0.8, 0.001, "alpha kept")

## Character creation renames the royal house; the pack still binds the
## demesne to the old name, so those manors are the crown's under the new.
## Perf 2026-10-02: manors_of_house is kept between asks (it walked every
## manor twice a month), so it must follow every change it depends on.
func test_a_houses_manors_follow_every_change_they_depend_on() -> void:
	var r := _repo()
	var s := _state()
	assert_eq(MapManors.manors_of_house(r, s, "Valorin"), [1, 2])
	assert_eq(MapManors.manors_of_house(r, s, "Valorin"), [1, 2], "asked again")
	s.manor_owner["2"] = "Rex"  # a manor sold
	assert_eq(MapManors.manors_of_house(r, s, "Valorin"), [1])
	assert_eq(MapManors.manors_of_house(r, s, "Rex"), [2])
	s.manor_province["4"] = "p"  # annexed: now it is Valorin's province's
	assert_eq(MapManors.manors_of_house(r, s, "Valorin"), [1, 4])
	assert_eq(MapManors.manors_of_house(r, s, "Valorin", "k"), [1, 4])
	s.province_owner["p"] = "k2"  # conquered
	assert_eq(MapManors.manors_of_house(r, s, "Valorin", "k"), [])
	s.player_setup["house_was"] = "Valorin"  # the crown was Valorin
	assert_eq(MapManors.manors_of_house(r, s, "Rex"), [1, 2, 4])
	var you := Character.new()
	you.id = "you"
	you.family_name = "Regis"
	s.characters["you"] = you  # the player character's live name
	assert_eq(MapManors.manors_of_house(r, s, "Regis"), [1, 4])
	var got := MapManors.manors_of_house(r, s, "Regis")
	got.append(99)
	assert_eq(MapManors.manors_of_house(r, s, "Regis"), [1, 4], "a caller's copy, never the kept one")

func test_a_renamed_royal_house_keeps_its_manors() -> void:
	var r := _repo()
	var s := _state()
	s.player_setup["house_was"] = "Valorin"
	assert_eq(MapManors.owner_of(r, s, 1), "Rex", "bound to Valorin, which the crown was")
	assert_true(MapManors.is_crowns(r, s, 1))
	assert_eq(MapManors.owner_of(r, s, 4), "Wick", "another house is untouched")
	var you := Character.new()
	you.id = "you"
	you.family_name = "Regis"
	s.characters["you"] = you
	assert_eq(MapManors.crown(s), "Regis", "the player character's live name wins")

## Province p: 3 000 country folk split by weight (both 80 -> 1 500 each),
## 1 000 townsfolk to the one burg cell. The manors sum EXACTLY to the
## province, whole people by largest remainder.
func test_people_are_the_provinces_shared_by_land_and_town() -> void:
	var r := _repo()
	var s := _state()
	assert_almost_eq(MapManors.area_of(r, 1), 100.0, 0.001)
	assert_almost_eq(MapManors.area_of(r, 2), 200.0, 0.001)
	assert_almost_eq(MapManors.weight_of(r, 1), 80.0, 0.001)
	assert_almost_eq(MapManors.weight_of(r, 2), 80.0, 0.001)
	assert_eq(MapManors.people_table(r, s, "p"), {1: 1500, 2: 2500})
	assert_eq(MapManors.people_of(r, s, 1), 1500)
	assert_eq(MapManors.people_of(r, s, 2), 2500, "the burg's cell holds the town too")
	assert_eq(MapManors.people_of(r, s, 1) + MapManors.people_of(r, s, 2), 4000,
		"the province entire")
	assert_eq(MapManors.people_of(r, s, 4), 800)
	assert_almost_eq(ManorFocus.rent_of(r, s, 2), float(RealmEconomy.line_of(r, s, 2)["tax"]), 0.0001,
		"the card's rent is the cached line's tax")
	# A ledger move on the province reaches its manors with nothing stored.
	WorldLedger.apply(r, s, "economy.provinces.p.rural_population", -1000.0, "plague", "test")
	assert_eq(MapManors.people_of(r, s, 1), 1000)
	WorldLedger.apply(r, s, "economy.provinces.p.rural_population", 1, "test: one more", "test")
	assert_eq(MapManors.people_table(r, s, "p"), {1: 1001, 2: 2000},
		"an odd one goes to the lower id; the cache keys on the figure")

## The card's "rent" IS the manor's month of tax (spec 2026-09-14 §4.2):
## 2 500 people x 20 gold per 1 000 at tax level 5 = 50 whole gold, and a
## mill's 0.05 tax_bonus raises it. Defence: 10 base, 20 with a palisade.
func test_buildings_rent_and_defence() -> void:
	var r := _repo()
	var s := _state()
	var plain := ManorFocus.rent_of(r, s, 2)
	assert_almost_eq(plain, float(ManorEconomy.line_of(r, s, 2, s.tick)["tax"]), 0.0001,
		"the card reads ManorEconomy's line")
	assert_almost_eq(plain, 50.0, 0.0001)
	assert_false(ManorBuildings.build(r, s, 2, "castle", "raised"), "no such building")
	assert_false(ManorBuildings.build(r, s, 2, "mill", ""), "no reason")
	assert_true(ManorBuildings.build(r, s, 2, "mill", "raised a mill"))
	assert_false(ManorBuildings.build(r, s, 2, "mill", "raised a mill"), "one mill per manor")
	assert_eq(ManorBuildings.buildings_of(s, 2), ["mill"])
	assert_almost_eq(ManorFocus.rent_of(r, s, 2), float(ManorEconomy.line_of(r, s, 2, s.tick)["tax"]), 0.0001)
	assert_gt(ManorFocus.rent_of(r, s, 2), plain, "a mill's tax bonus raises the month's tax")
	assert_almost_eq(ManorBuildings.building_cost(r, s, 2), 30.0, 0.0001,
		"the mill's CIVIL cost, not its gold one")
	assert_almost_eq(ManorFocus.defence_of(r, s, 2), 10.0, 0.0001)
	assert_true(ManorBuildings.build(r, s, 2, "palisade", "dug in"))
	assert_almost_eq(ManorFocus.defence_of(r, s, 2), 20.0, 0.0001)
	assert_eq(s.manor_buildings, {"2": ["mill", "palisade"]})
	assert_eq(s.manor_log.size(), 2)
	assert_eq(String(s.manor_log[0]["building"]), "mill")

## Ashcombe: 1 500 people -> 60; no output, no buildings; land 0.8 ->
## x 1.18 = 70.8. House Valorin's steward sits on the council with opinion
## 40 (the cousin's -80 does not count while a councillor speaks for the
## house): coolness (100 - 40) / 200 = 0.3, markup 1.15 -> 81.42 -> 81.
## Selling back: 70.8 x 0.7 = 49.56 -> 50.
func test_the_price_is_the_value_marked_up_by_the_houses_coolness() -> void:
	var r := _repo()
	var s := _state()
	assert_eq(MapManors.house_opinion(r, s, "Valorin"), 40, "the councillor speaks for the house")
	assert_eq(MapManors.house_opinion(r, s, "Wick"), 0, "a house with no voice is neutral")
	assert_almost_eq(MapManors.base_value_of(r, s, 1), 70.8, 0.001)
	assert_almost_eq(MapManors.price_of(r, s, 1), 81.0, 0.001)
	assert_almost_eq(MapManors.sell_price_of(r, s, 1), 50.0, 0.001)
	# A hostile house asks the full markup: opinion -100 -> coolness 1 -> x 1.5.
	(s.characters["steward"] as Character).opinion = -100
	assert_almost_eq(MapManors.price_of(r, s, 1), 106.0, 0.001, "70.8 x 1.5 = 106.2")
	# Buildings raise the value by half what they cost to raise — the CIVIL
	# cost: a mill (30) adds 15 to the base before the land factor.
	assert_true(ManorBuildings.build(r, s, 1, "mill", "raised"))
	assert_almost_eq(MapManors.base_value_of(r, s, 1), (60.0 + 15.0) * 1.18, 0.001)

func test_manor_state_survives_a_save() -> void:
	var r := _repo()
	var s := _state()
	assert_true(MapManors.set_owner(r, s, 1, "Rex", "bought"))
	assert_true(ManorBuildings.build(r, s, 1, "mill", "raised"))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.manor_owner, {"1": "Rex"})
	assert_eq(back.manor_buildings, {"1": ["mill"]})
	assert_eq(back.manor_log.size(), 2)
	assert_eq(int(back.manor_log[0]["cell"]), 1)
	assert_eq(MapManors.owner_of(r, back, 1), "Rex")
	var before := s.to_dict()
	before.erase("manor_owner")
	before.erase("manor_buildings")
	before.erase("manor_log")
	var old := GameState.from_dict(JSON.parse_string(JSON.stringify(before)))
	assert_true(old.manor_owner.is_empty(), "a save without manors loads as nothing moved")
	assert_true(old.manor_log.is_empty())

## Control: the house with the most manors in a province
## controls it; a tie goes to the province's own house. Buying one manor of
## two ties; buying both takes the province.
func test_the_house_with_most_manors_controls_the_province() -> void:
	var r := _repo()
	var s := _state()
	assert_eq(MapManors.controller_of(r, s, "p"), "Valorin")
	assert_eq(MapManors.controller_of(r, s, "q"), "Wick")
	assert_false(MapManors.crown_controls(r, s, "p"))
	assert_eq(MapManors.controlled_provinces(r, s), [])
	assert_true(MapManors.set_owner(r, s, 1, "Rex", "bought"))
	assert_eq(MapManors.controller_of(r, s, "p"), "Valorin", "one each: the province's own house keeps it")
	assert_true(MapManors.set_owner(r, s, 2, "Rex", "bought"))
	assert_eq(MapManors.controller_of(r, s, "p"), "Rex")
	assert_true(MapManors.crown_controls(r, s, "p"))
	assert_eq(MapManors.controlled_provinces(r, s), ["p"])
	assert_true(MapManors.set_owner(r, s, 1, "Wick", "sold"))
	assert_eq(MapManors.controller_of(r, s, "p"), "Rex",
		"a tie between strangers: the first by name")
	assert_true(MapManors.set_owner(r, s, 2, "Wick", "sold"))
	assert_eq(MapManors.controller_of(r, s, "p"), "Wick")
	assert_eq(MapManors.controlled_provinces(r, s), [], "and the crown lost it")

## The chief good. Focus rows are added here so the
## hand-computed prices and rents above stay as they were. Cell 1 (biome 1,
## touching the sea cell 3, 1 500 people, land 0.8) may work grain or fish;
## cell 2 (biome 2, inland) grain or ore; the default is the first allowed.
## Grain: 1.5 x 10 x 0.8 = 12 units a month. Switched to fish at tick 3 with
## two ticks to settle: 0 at tick 3, half of 1.5 x 8 x 0.8 = 9.6 -> 5 at tick
## 4, all of it -> 10 at tick 5 (the yield is WHOLE units, rounded once, spec
## §4.2). The chief good no longer touches the month's TAX — it
## pays in goods — so the card's rent stays what ManorEconomy's line says.
func test_a_manor_works_a_chief_good_its_land_allows() -> void:
	var r := _repo()
	r.manor_focus = {
		"grain": {"focus_code": "grain", "label": "Grain fields", "good_code": "grain", "biomes": "1|2",
			"coast": "0", "yield_per_1000": "10", "switch_cost_gold": "20",
			"transition_ticks": "2"},
		"fish": {"focus_code": "fish", "label": "Fisheries", "good_code": "fish", "biomes": "any",
			"coast": "1", "yield_per_1000": "8", "switch_cost_gold": "15",
			"transition_ticks": "2"},
		"ore": {"focus_code": "ore", "label": "Iron workings", "good_code": "iron", "biomes": "2",
			"coast": "0", "yield_per_1000": "2", "switch_cost_gold": "60",
			"transition_ticks": "0"},
	}
	var s := _state()
	assert_true(ManorFocus.is_coastal(r, 1))
	assert_false(ManorFocus.is_coastal(r, 2))
	assert_eq(ManorFocus.focuses_for(r, 1), ["grain", "fish"])
	assert_eq(ManorFocus.focuses_for(r, 2), ["grain", "ore"])
	assert_eq(ManorFocus.focuses_for(r, 3), [], "the sea works nothing")
	assert_eq(ManorFocus.default_focus(r, 1), "grain")
	assert_eq(ManorFocus.focus_of(r, s, 1), "grain")
	var grain := ManorEconomy.focus_units(r, s, 1, MapManors.people_of(r, s, 1), s.tick)
	assert_eq(String(grain["good"]), "grain")
	assert_eq(int(grain["units"]), 12)
	assert_almost_eq(ManorFocus.rent_of(r, s, 2), float(ManorEconomy.line_of(r, s, 2, s.tick)["tax"]), 0.0001,
		"the chief good pays in goods, not in tax")
	assert_almost_eq(MapManors.base_value_of(r, s, 1), (60.0 + 12.0 * 2.0) * 1.18, 0.001,
		"the yield counts in the value like town trade does")
	assert_false(ManorFocus.set_focus(r, s, 2, "fish", "turned"), "no sea at cell 2")
	assert_false(ManorFocus.set_focus(r, s, 1, "grain", "turned"), "already works it")
	assert_false(ManorFocus.set_focus(r, s, 1, "fish", ""), "no reason")
	assert_true(ManorFocus.set_focus(r, s, 1, "fish", "turned to the sea"))
	assert_eq(s.manor_focus, {"1": {"focus": "fish", "since": 3}})
	assert_eq(String(s.manor_log[0]["focus"]), "fish")
	assert_almost_eq(ManorFocus.focus_ramp(r, s, 1), 0.0, 0.001, "nothing on the tick it turns")
	assert_eq(int(_focus_units(r, s, 1)["units"]), 0)
	s.tick = 4
	assert_eq(int(_focus_units(r, s, 1)["units"]), 5, "half settled: 4.8 rounds to 5")
	s.tick = 5
	assert_eq(int(_focus_units(r, s, 1)["units"]), 10, "9.6 rounds to 10")
	assert_eq(String(_focus_units(r, s, 1)["good"]), "fish")
	assert_true(ManorFocus.set_focus(r, s, 2, "ore", "dug"))
	assert_almost_eq(ManorFocus.focus_ramp(r, s, 2), 1.0, 0.001, "no transition: at once")
	assert_almost_eq(ManorFocus.rent_of(r, s, 2), float(ManorEconomy.line_of(r, s, 2, s.tick)["tax"]), 0.0001)
	# The crown's column: cell 1's fish and cell 2's ore, no town trade in
	# this fixture.
	var column := MapEconomy.output_of_provinces(r, ["p"], s)
	assert_eq(column.size(), 2)
	assert_eq(String(column[0]["good"]), "fish")
	assert_almost_eq(float(column[1]["units"]), 2.5 * 2.0 * 0.4, 0.001, "ore: 2 500 people, poor land")
	assert_eq(MapEconomy.output_of_provinces(r, ["p"]).size(), 0, "without a state, town trade only")
	# It survives a save.
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(String(back.manor_focus["1"]["focus"]), "fish")
	assert_eq(int(back.manor_focus["1"]["since"]), 3)
	assert_eq(ManorFocus.focus_of(r, back, 1), "fish")

## Building takes time and room: a manor has
## manor_slots_base slots (one more with a town), a work takes build_days
## from the day it begins, and a building or a work can be pulled down for
## manor_demolish_refund of its cost. Cell 2 holds Shole, so 3 slots; cell 1
## has 2. The fixture's tick 3 is absolute day 31..45.
func test_works_take_days_and_slots_and_can_be_pulled_down() -> void:
	var r := _repo()
	r.balance["manor_slots_base"] = 2.0
	r.balance["manor_slots_burg_bonus"] = 1.0
	r.balance["manor_demolish_refund"] = 0.5
	r.manor_buildings["mill"]["build_days"] = "4"
	r.manor_buildings["palisade"]["build_days"] = "0"
	r.manor_buildings["chapel"] = {"building_code": "chapel", "label": "Chapel", "cost_gold": "30",
		"civil_cost": "10", "build_days": "10", "tax_bonus": "0", "output_bonus": "0",
		"defence_bonus": "0", "church_bonus": "0.3"}
	var s := _state()
	s.day = 1
	assert_eq(ManorBuildings.slots_of(r, 1), 2)
	assert_eq(ManorBuildings.slots_of(r, 2), 3, "a town adds a slot")
	assert_eq(s.absolute_day(), 61)
	assert_false(ManorBuildings.start_work(r, s, 1, "castle", "no such"), "no such building")
	assert_false(ManorBuildings.start_work(r, s, 1, "mill", ""), "no reason")
	assert_true(ManorBuildings.start_work(r, s, 1, "mill", "begun"))
	assert_false(ManorBuildings.start_work(r, s, 1, "mill", "begun"), "one mill, begun or standing")
	assert_true(ManorBuildings.is_building(s, 1, "mill"))
	assert_eq(ManorBuildings.buildings_of(s, 1), [], "not standing yet")
	assert_eq(ManorBuildings.free_slots(r, s, 1), 1)
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "mill"), 4)
	assert_almost_eq(ManorBuildings.work_progress(s, 1, "mill"), 0.0, 0.001)
	assert_true(ManorBuildings.start_work(r, s, 1, "chapel", "begun"))
	assert_eq(ManorBuildings.free_slots(r, s, 1), 0)
	assert_false(ManorBuildings.start_work(r, s, 1, "palisade", "begun"), "no room")
	assert_eq(int(s.manor_log[0]["begun"]), 4)
	# Two days on: half a mill.
	s.day = 3
	assert_eq(ManorBuildings.advance_works(r, s), [], "nothing done yet")
	assert_almost_eq(ManorBuildings.work_progress(s, 1, "mill"), 0.5, 0.001)
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "mill"), 2)
	# advance_works is a once-a-day step (spec 2026-09-30-ledger-industry-
	# trade-design, M5: its "done" permille-days only accrue one day's speed
	# a call), so day 4 must be stepped through too, not skipped.
	s.day = 4
	assert_eq(ManorBuildings.advance_works(r, s), [], "still not, one day short")
	s.day = 5
	assert_eq(ManorBuildings.advance_works(r, s), [{"cell": 1, "building": "mill"}])
	assert_eq(ManorBuildings.buildings_of(s, 1), ["mill"])
	assert_false(ManorBuildings.is_building(s, 1, "mill"))
	assert_true(ManorBuildings.is_building(s, 1, "chapel"), "the chapel still rises")
	assert_eq(s.manor_log[2]["reason"], Msg.make("manor.reason.finished", {"days": 4}))
	# A work with no days stands the day it is begun.
	assert_true(ManorBuildings.start_work(r, s, 2, "palisade", "dug"))
	assert_eq(ManorBuildings.advance_works(r, s), [{"cell": 2, "building": "palisade"}])
	# Pull the mill down: half its 30 civil goods back; stop the chapel: half
	# its 10, rounded.
	assert_almost_eq(ManorBuildings.demolish(r, s, 1, "castle", "x"), -1.0, 0.001, "no such building")
	assert_almost_eq(ManorBuildings.demolish(r, s, 1, "palisade", "x"), -1.0, 0.001, "nothing there")
	assert_almost_eq(ManorBuildings.demolish(r, s, 1, "mill", "pulled down"), 15.0, 0.001)
	assert_eq(ManorBuildings.buildings_of(s, 1), [])
	assert_almost_eq(ManorBuildings.demolish(r, s, 1, "chapel", "stopped"), 5.0, 0.001)
	assert_eq(ManorBuildings.works_of(s, 1), [])
	assert_eq(ManorBuildings.free_slots(r, s, 1), 2)
	assert_almost_eq(float(s.manor_log[-1]["demolished"]), 5.0, 0.001)
	# It all survives a save.
	assert_true(ManorBuildings.start_work(r, s, 1, "chapel", "begun again"))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.day, 5)
	assert_eq(back.manor_works.keys(), ["1"])
	assert_eq(String(back.manor_works["1"][0]["building"]), "chapel")
	assert_eq(int(back.manor_works["1"][0]["start"]), 65)
	assert_eq(ManorBuildings.work_days_left(r, back, 1, "chapel"), 10)

## What buildings do each tick: the *_per_tick columns
## summed over the crown's finished buildings, works not counting.
func test_finished_buildings_add_to_the_crowns_metrics_each_tick() -> void:
	var r := _repo()
	r.manor_buildings["market"] = {"building_code": "market", "label": "Market", "cost_gold": "50",
		"build_days": "0", "tax_bonus": "0.15", "output_bonus": "0", "defence_bonus": "0",
		"church_bonus": "0", "gold_per_tick": "3", "grain_per_tick": "0", "contentment_per_tick": "0",
		"unrest_per_tick": "0", "produce_good": "cloth", "produce_units": "1"}
	r.manor_buildings["mill"]["grain_per_tick"] = "2"
	r.manor_buildings["mill"]["build_days"] = "9"
	r.balance["manor_slots_base"] = 3.0
	r.balance["manor_slots_burg_bonus"] = 1.0
	var s := _state()
	assert_true(MapManors.set_owner(r, s, 1, "Rex", "bought"))
	assert_true(ManorBuildings.build(r, s, 1, "market", "raised"))
	assert_true(ManorBuildings.start_work(r, s, 1, "mill", "begun"))
	var fx := ManorBuildings.building_effects(r, s, [1, 2])
	assert_almost_eq(float(fx["treasury"]), 3.0, 0.001, "the market's tolls")
	assert_almost_eq(float(fx["grain"]), 0.0, 0.001, "the mill is not built yet")
	assert_eq(ManorBuildings.building_output_of(r, s, 1), {"cloth": 1.0})
	assert_eq(ManorBuildings.building_output_of(r, s, 2), {})
	s.day = 10
	ManorBuildings.advance_works(r, s)
	assert_almost_eq(float(ManorBuildings.building_effects(r, s, [1])["grain"]), 2.0, 0.001, "and now it is")
	# Only the crown's: cell 2 is Valorin's, so its palisade counts for nothing.
	assert_true(ManorBuildings.build(r, s, 2, "palisade", "dug"))
	r.manor_buildings["palisade"]["unrest_per_tick"] = "-0.1"
	r.provinces["p"]["kingdom_code"] = "k"
	r.realm_bindings = {"player_realm": "k"}
	var crown := ManorBuildings.crown_building_effects(r, s)
	assert_almost_eq(float(crown["treasury"]), 3.0, 0.001)
	assert_almost_eq(float(crown["unrest"]), 0.0, 0.001, "another house's wall")

## The default focus follows the terrain: default_on
## rows claim cells — coast, high, peak, biomes — in file order, provided
## the land allows the focus; an unclaimed cell works the first it allows.
## Fixture rows: grain (biomes 1|2, no claim), fish (any, coast, claims
## coast), ore (biome 2, claims high). Cell 1: biome 1, coastal -> fish.
## Cell 2: biome 2, inland, height 30 -> nothing claims it -> grain; raise
## it to 60 -> ore claims high ground.
func test_the_default_focus_follows_the_terrain() -> void:
	var r := _repo()
	r.balance["manor_focus_high_height"] = 52.0
	r.balance["manor_focus_peak_height"] = 63.0
	r.manor_focus = {
		"grain": {"focus_code": "grain", "label": "Grain fields", "good_code": "grain", "biomes": "1|2|3",
			"coast": "0", "yield_per_1000": "10", "switch_cost_gold": "20",
			"transition_ticks": "2", "default_on": ""},
		"fish": {"focus_code": "fish", "label": "Fisheries", "good_code": "fish", "biomes": "any",
			"coast": "1", "yield_per_1000": "8", "switch_cost_gold": "15",
			"transition_ticks": "2", "default_on": "coast"},
		"ore": {"focus_code": "ore", "label": "Iron workings", "good_code": "iron", "biomes": "2",
			"coast": "0", "yield_per_1000": "2", "switch_cost_gold": "60",
			"transition_ticks": "0", "default_on": "high|3"},
	}
	assert_eq(ManorFocus.default_focus(r, 1), "fish", "a coastal manor fishes")
	assert_eq(ManorFocus.default_focus(r, 2), "grain", "inland lowland: the first allowed")
	MapManors.invalidate()
	r.cells[2]["height"] = 60.0
	assert_eq(ManorFocus.default_focus(r, 2), "ore", "high ground: the claim wins")
	MapManors.invalidate()
	r.cells[2]["height"] = 30.0
	r.cells[2]["biome_id"] = 3
	assert_eq(ManorFocus.default_focus(r, 2), "grain", "biome 3 is claimed by ore but ore is not allowed there")

## Integer people (spec §4.1): largest remainder, ties to the lower id.
func test_apportion_hands_the_remainder_to_the_largest_fractions() -> void:
	var out := MapManors.apportion([1, 2, 3], PackedFloat64Array([1.0, 1.0, 1.0]), 1000)
	assert_eq(out, {1: 334, 2: 333, 3: 333})
	assert_eq(MapManors.apportion([7, 9], PackedFloat64Array([3.0, 1.0]), 10), {7: 8, 9: 2}, "7.5 and 2.5: the tie goes to the lower id")
	assert_eq(MapManors.apportion([], PackedFloat64Array(), 5), {})
	assert_eq(MapManors.apportion([4], PackedFloat64Array([0.0]), 5), {4: 0}, "no weight, no people")


## Rushing (spec §5): gold takes days off a work, never below done.
func test_rushing_cuts_days_off_a_work() -> void:
	var r := _repo()
	r.balance["manor_slots_base"] = 1.0
	r.balance["manor_slots_burg_bonus"] = 0.0
	r.manor_buildings["mill"]["build_days"] = "30"
	var s := _state()
	s.tick = 1
	s.day = 1
	assert_true(ManorBuildings.start_work(r, s, 1, "mill", "test"))
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "mill"), 30)
	assert_eq(ManorBuildings.rush_work(r, s, 1, "mill", 10, "test: gold"), 10)
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "mill"), 20)
	assert_eq(ManorBuildings.rush_work(r, s, 1, "mill", 50, "test: gold"), 20, "only what is left")
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "mill"), 0)
	assert_eq(ManorBuildings.rush_work(r, s, 1, "chapel", 5, "test"), 0, "no such work")

## Final fix wave (I1): once advance_works has stepped a work (its "done"
## permille-days set), work_days_left follows the province's own artisan
## PACE, not the plain elapsed-days count — a brewery (build_days 35) in a
## province whose artisans run at 1300‰ is further along after 12 real days
## than 35-12=23 would say, and MANOR_RUSH's cap and price follow the same
## corrected figure.
func test_work_days_left_follows_the_artisans_pace() -> void:
	var r := _repo()
	r.balance["manor_slots_base"] = 1.0
	r.balance["manor_slots_burg_bonus"] = 0.0
	r.manor_buildings["brewery"] = {"building_code": "brewery", "label": "Brewery",
		"cost_gold": "45", "civil_cost": "140", "build_days": "35", "tax_bonus": "0",
		"output_bonus": "0", "defence_bonus": "0", "church_bonus": "0"}
	# 30 urban / 10 a step * 100‰ a step = 300‰ bonus over the plain 1000‰
	# (no governor seated, so Governance.factors gives the same 1000‰
	# floor): 1300‰ even.
	r.balance["artisan_per_step"] = 10.0
	r.balance["artisan_step_permille"] = 100.0
	r.balance["artisan_speed_cap_permille"] = 1000.0
	# The crown must CONTROL "p" for its artisans to run above the plain
	# 1000‰ (Minor2: an uncontrolled province's artisans are not the
	# LEDGER's) — bind it to the crown's own family, so every manor there
	# defaults to the crown's house, exactly as house_bindings.csv would.
	r.house_bindings["p"] = "Rex"
	r._register_table("economy", "provinces", {
		"p": {"province_code": "p", "rural_population": "3000", "urban_population": "30"},
		"q": {"province_code": "q", "rural_population": "800", "urban_population": "0"},
	})
	var s := _state()
	s.tick = 1
	s.day = 1
	assert_eq(ManorBuildings.work_speed_permille(r, s, "p"), 1300, "the fixture's own speed")
	assert_true(ManorBuildings.start_work(r, s, 1, "brewery", "begun"))
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "brewery"), 35, "no done yet: the plain fallback")
	for i in 12:
		s.day += 1
		ManorBuildings.advance_works(r, s)
	# done = 12 * 1300 = 15,600 permille-days; remaining = 35,000 - 15,600 =
	# 19,400; ceil(19,400 / 1300) = 15 — not the old formula's 35-12=23.
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "brewery"), 15)
	assert_eq(ManorBuildings.rush_work(r, s, 1, "brewery", 100, "test: gold"), 15,
		"capped at the true (artisan-paced) days left, not the old elapsed figure")
	assert_eq(ManorBuildings.work_days_left(r, s, 1, "brewery"), 0)
