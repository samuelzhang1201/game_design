extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The Azgaar export's economic, military, political, and social data, imported
## into domain folders under the pack. Nothing here names
## a kingdom: everything hangs off the realm the pack binds player_realm to.

var repo: DataRepository

func before_all() -> void:
	repo = SuiteData.repo()
	assert_not_null(repo, DataRepository.last_error)

func _player() -> String:
	return repo.resolve_realm("player_realm")

func test_every_domain_table_loads() -> void:
	for table: Variant in [repo.routes, repo.rivers, repo.opening_regiments, repo.biomes, repo.markers, repo.zones, repo.cultures, repo.religions, repo.pack_stances,
			repo.goods, repo.market_towns, repo.market_goods, repo.production]:
		assert_gt(table.size(), 0)

func test_economy_rows_reference_real_places() -> void:
	for key in repo.production:
		assert_true(repo.burgs.has(repo.production[key].burg_code), "production burg %s" % key)
		assert_true(repo.goods.has(repo.production[key].good_code), "production good %s" % key)
	for held in repo.market_goods:
		assert_true(repo.market_towns.has(held.market_id), "market %s" % held.market_id)
		assert_true(repo.goods.has(held.good_code), "market good %s" % held.good_code)

func test_the_player_realm_has_a_purse_and_an_army() -> void:
	var realm := repo.kingdoms[_player()]
	assert_not_null(realm.purse, "economy row")
	assert_gt(realm.purse.treasury, 0.0)
	assert_gt(realm.purse.poll_tax, 0.0)
	assert_gt(realm.men["infantry"], 0)

func test_military_totals_equal_the_sum_of_regiments() -> void:
	var units: Array = repo.arms.keys()
	assert_gt(units.size(), 0, "unit types imported")
	for code: String in repo.kingdoms:
		var sums: Dictionary = {}
		for r: OpeningRegiment in repo.opening_regiments.values():
			if r.kingdom_code != code:
				continue
			for u: String in units:
				sums[u] = int(sums.get(u, 0)) + r.men[u]
		for u: String in units:
			assert_eq(repo.kingdoms[code].men[u], int(sums.get(u, 0)), "%s %s" % [code, u])

func test_diplomacy_lists_every_ordered_pair_once() -> void:
	var n := repo.kingdoms.size()
	assert_eq(repo.pack_stances.size(), n * (n - 1), "every ordered pair of kingdoms")
	for key in repo.pack_stances:
		var pair := key.split(">")
		assert_true(repo.kingdoms.has(pair[0]))
		assert_true(repo.kingdoms.has(pair[1]))
		assert_ne(pair[0], pair[1])
		assert_ne(repo.pack_stances[key], "")

func test_burgs_carry_group_and_culture() -> void:
	var realm := repo.kingdoms[_player()]
	var k := repo.burgs[realm.capital_burg]
	assert_eq(k.group, "capital")
	assert_true(repo.cultures.has(k.culture_code))

## house_bindings.csv binds the court's houses to provinces of the player's
## realm: every code must be real and start in the
## player's realm, every house must be a house of the roster.
func test_house_bindings_name_real_land_of_the_realm_and_real_houses() -> void:
	assert_false(repo.house_bindings.is_empty(), "the pack binds houses")
	var houses: Dictionary = {}
	for role in repo.roles:
		houses[role.family_name] = true
	for code: String in repo.house_bindings:
		assert_true(repo.provinces.has(code), "%s is a province" % code)
		assert_eq(repo.provinces[code].kingdom_code, _player(),
			"%s starts in the player's realm" % code)
		assert_true(houses.has(String(repo.house_bindings[code])),
			"%s is a house of the roster" % String(repo.house_bindings[code]))

func test_regiments_stand_in_a_province_of_their_kingdom() -> void:
	for code in repo.opening_regiments:
		var pc := repo.opening_regiments[code].province_code
		assert_true(repo.provinces.has(pc), "%s stands in a province" % code)
		assert_eq(repo.provinces[pc].kingdom_code, repo.opening_regiments[code].kingdom_code,
			"%s stands on its own kingdom's land" % code)

func test_provinces_carry_a_majority_biome() -> void:
	for code: String in repo.provinces:
		var bid := repo.provinces[code].biome_id
		assert_true(repo.biomes.has(bid), "%s has a named biome" % code)
