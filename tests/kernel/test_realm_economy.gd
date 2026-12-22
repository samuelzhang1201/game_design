extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## RealmEconomy: province sums from the columnar cache, the realm
## and the crown over the real pack, exact tie-out, and a cache that
## recomputes only what changed.

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)

func test_a_province_is_the_sum_of_its_manors_lines() -> void:
	var codes: Array = Array(MapOwnership.provinces_of(data, s, data.resolve_realm("player_realm")))
	codes.sort()
	for code: String in codes.slice(0, 3):
		var sum := {"tax": 0, "strategic": 0, "civil": 0}
		for cell: int in MapManors.manors_of_province(data, code):
			var line := ManorEconomy.line_of(data, s, cell, s.tick)
			sum["tax"] += int(line["tax"])
			sum["strategic"] += int(line["strategic"])
			sum["civil"] += int(line["civil"])
			var cached := RealmEconomy.line_of(data, s, cell)
			var units := 0
			for good: String in (line["units"] as Dictionary):
				units += int((line["units"] as Dictionary)[good])
			assert_eq(cached, {"people": line["people"], "tax": line["tax"],
				"strategic": line["strategic"], "civil": line["civil"], "units": units},
				"the cache keeps the line of %d" % cell)
		assert_eq(RealmEconomy.province(data, s, code), sum, "province %s ties out" % code)

func test_the_realm_is_the_sum_of_its_provinces_and_the_crown_of_its_own() -> void:
	var e := RealmEconomy.realm(data, s)
	var realm := {"tax": 0, "strategic": 0, "civil": 0}
	var crown := {"tax": 0, "strategic": 0, "civil": 0}
	var mine := MapManors.controlled_provinces(data, s)
	assert_gt(mine.size(), 0, "the crown controls a province")
	for code: String in e["per_province"]:
		var p: Dictionary = e["per_province"][code]
		for k in ["tax", "strategic", "civil"]:
			realm[k] += int(p[k])
			if code in mine:
				crown[k] += int(p[k])
	assert_eq(e["realm"], realm)
	assert_eq(e["crown"], crown)
	assert_gt(int(realm["tax"]), int(crown["tax"]), "the realm is more than the crown's provinces")
	for k in ["tax", "strategic", "civil"]:
		assert_typeof(e["realm"][k], TYPE_INT, "%s is whole gold" % k)

func test_the_cache_recomputes_only_what_changed() -> void:
	var base := RealmEconomy.compute_count   # a process-wide counter: s's cache starts cold
	RealmEconomy.realm(data, s)
	var n := RealmEconomy.compute_count
	var realm_size: int = Array(MapOwnership.provinces_of(data, s, data.resolve_realm("player_realm"))).size()
	assert_gt(n - base, 0, "every province of the realm was computed once")
	assert_eq(n - base, realm_size, "exactly the realm's provinces were computed")
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.compute_count, n, "a second read is a hit")
	s.day = 7
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.compute_count, n, "a day step is a hit")
	var cell: int = MapManors.manors_of_house(data, s, MapManors.crown(s), data.resolve_realm("player_realm"))[0]
	s.manor_buildings[str(cell)] = ["mill"]
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.compute_count, n + 1, "a building recomputes exactly its province")
	s.tick += 1
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.compute_count, n + 1 + realm_size, "a new month recomputes every province")

func test_the_day_buckets_spread_the_months_work() -> void:
	RealmEconomy.realm(data, s)
	s.tick += 1
	var total := 0
	for d in range(1, Calendar.DAYS_PER_TICK + 1):
		s.day = d
		total += RealmEconomy.step_day(data, s)
	var lay := RealmEconomy.layout(data, s)
	assert_eq(total, lay.province_codes.size(), "thirty buckets covered every province once")
	var n := RealmEconomy.compute_count
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.compute_count, n, "the month's end had nothing left to do")
	# The buckets are balanced by manor count, so no day of the
	# month carries much more work than the mean (`index mod 30` would put 196
	# manors on one day against a 117 mean).
	var day_load: Array[int] = []
	day_load.resize(Calendar.DAYS_PER_TICK)
	day_load.fill(0)
	var manors := 0
	for pi in lay.province_codes.size():
		var r: Array = lay.province_range[lay.province_codes[pi]]
		var count := int(r[1]) - int(r[0])
		manors += count
		day_load[lay.bucket_of[pi]] += count
	var mean := float(manors) / float(Calendar.DAYS_PER_TICK)
	var worst := 0
	for v: int in day_load:
		worst = maxi(worst, v)
	assert_lte(float(worst), 1.5 * mean,
		"the heaviest day carries at most 1.5x the mean (%d manors against %.1f)" % [worst, mean])

func test_the_full_recompute_agrees_with_the_cache() -> void:
	RealmEconomy.realm(data, s)
	var cell: int = MapManors.manors_of_house(data, s, MapManors.crown(s), data.resolve_realm("player_realm"))[0]
	s.manor_buildings[str(cell)] = ["mill", "market"]
	WorldLedger.apply(data, s, "economy.provinces.%s.rural_population" % MapManors.province_of(data, cell), 500, "test", "test")
	RealmEconomy.realm(data, s)
	assert_eq(RealmEconomy.check_full(data, s), [], "no province differs")

func test_a_conquest_moves_a_province_into_the_realms_sum() -> void:
	var realm_code := data.resolve_realm("player_realm")
	var before := RealmEconomy.realm(data, s)
	var codes: Array = data.provinces.keys()
	codes.sort()
	var target := ""
	for code: String in codes:
		if MapOwnership.owner_of(data, s, code) != realm_code \
				and not MapManors.manors_of_province(data, code).is_empty():
			target = code
			break
	assert_ne(target, "", "a foreign province with manors exists")
	assert_false(before["per_province"].has(target), "not yet the realm's")
	var n := RealmEconomy.compute_count
	assert_true(MapOwnership.set_owner(data, s, target, realm_code, "test: conquest"))
	var after := RealmEconomy.realm(data, s)
	assert_true(after["per_province"].has(target), "the conquest is in the realm's sum")
	var added := RealmEconomy.province(data, s, target)
	for k in ["tax", "strategic", "civil"]:
		assert_eq(int(after["realm"][k]), int(before["realm"][k]) + int(added[k]),
			"%s grew by exactly the conquered province's" % k)
	assert_eq(RealmEconomy.compute_count, n + 1, "only the new province was computed")

## The Manor Master reads a whole table at a time: one key check per
## province, then the columnar arrays — not a line_of per row.
func test_a_provinces_lines_come_out_together() -> void:
	var code: String = MapManors.controlled_provinces(data, s)[0]
	var lines := RealmEconomy.lines_of_province(data, s, code)
	var cells: Array = MapManors.manors_of_province(data, code)
	assert_eq(lines.size(), cells.size(), "one line per manor of %s" % code)
	for cell: int in cells:
		assert_eq(lines[cell], RealmEconomy.line_of(data, s, cell),
			"the bulk read agrees with the single read on %d" % cell)
	assert_eq(RealmEconomy.lines_of_province(data, s, "no_such_province"), {})

func test_the_tax_table_groups_its_cells_by_province() -> void:
	var cells: Array = []
	for code: String in MapManors.controlled_provinces(data, s):
		cells.append_array(MapManors.manors_of_province(data, code))
	cells.append(-1)  # a cell that is no manor
	var table := RealmEconomy.tax_table(data, s, cells)
	assert_eq(table.size(), cells.size() - 1, "the non-manor is left out")
	RealmEconomy.realm(data, s)
	var n := RealmEconomy.compute_count
	for cell: int in table:
		assert_eq(int(table[cell]), int(RealmEconomy.line_of(data, s, cell)["tax"]))
	assert_eq(RealmEconomy.compute_count, n, "the table left the cache warm")
	assert_eq(RealmEconomy.tax_table(data, s, []), {})

func test_every_manor_works_what_its_own_land_allows() -> void:
	for cell: int in data.manors:
		var allowed: Array = data.manor_focus.keys().filter(
			func(code: String) -> bool: return ManorFocus.focus_allowed(data, cell, code))
		if ManorFocus.focuses_for(data, cell) != allowed:
			fail_test("manor %d: %s, its land allows %s" % [cell, ManorFocus.focuses_for(data, cell), allowed])
			return
		var works := ManorFocus.default_focus(data, cell)
		if not (works in allowed or works == "" and allowed.is_empty()):
			fail_test("manor %d works %s, which its land does not allow" % [cell, works])
			return
	pass_test("%d manors" % data.manors.size())
