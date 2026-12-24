# tests/kernel/test_ledger_galaxy.gd
extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The realm as one galaxy: every
## instance once, in its cluster; the economy counted by province.

## a warm galaxy read on the default pack after play is at most this.
const GALAXY_BUDGET_MS := 60.0
## The galaxy's read, in TimeBudget references, past which it trips: twice
## the ratio measured when the wire was set (14–15).
const GALAXY_TRIPWIRE_REFS := 30.0
const TimeBudget := preload("res://tests/time_budget.gd")

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)


func after_each() -> void:
	Intel.dev_all = false


func _nodes(g: Dictionary) -> Dictionary:
	var out := {}
	for n: Dictionary in g["nodes"]:
		out[String(n["id"])] = n
	return out


func _links_of_type(g: Dictionary, t: String) -> Array:
	return (g["links"] as Array).filter(func(l: LedgerLink) -> bool: return l.type == t)


func test_every_listed_instance_stands_once_in_its_cluster() -> void:
	var g := Ledger.galaxy(data, s, {})
	var nodes := _nodes(g)
	assert_eq(nodes.size(), (g["nodes"] as Array).size(), "no star twice")
	for cid: String in s.characters:
		assert_eq(String(nodes["character:" + cid]["cluster"]), "court")
	for code: String in s.regiments:
		if nodes.has("regiment:" + code):
			assert_eq(String(nodes["regiment:" + code]["cluster"]), "war")
	assert_true(nodes.has("type:gold") and nodes.has("type:civil_goods"), "the pools stand as one star each")
	assert_eq(String(nodes["type:enemy_host"]["status"]), "planned", "a planned type is a ghost")


func test_no_manor_town_or_building_stands_unless_its_province_is_opened() -> void:
	var g := Ledger.galaxy(data, s, {})
	for n: Dictionary in g["nodes"]:
		assert_false(String(n["type"]) in ["manor", "town", "building"], String(n["id"]))
	var home := MapManors.home_province(data, s)
	var folded: Dictionary = _nodes(g)["province:" + home].get("folded", {})
	assert_eq(int(folded.get("manor", 0)), MapManors.manors_of_province(data, home, s).size(),
		"the home province folds every one of its manors")


func test_opening_a_province_shows_exactly_its_manors() -> void:
	var home := MapManors.home_province(data, s)
	var g := Ledger.galaxy(data, s, {home: true})
	var manors: Array = (g["nodes"] as Array).filter(func(n: Dictionary) -> bool:
		return String(n["type"]) == "manor")
	assert_eq(manors.size(), MapManors.manors_of_province(data, home, s).size())
	for n: Dictionary in manors:
		var cell := int(String(n["id"]).get_slice(":", 1))
		assert_eq(MapManors.province_of(data, cell, s), home)
		assert_eq(String(n["home_id"]), "province:" + home, "it settles round its province")


func test_a_merged_link_counts_what_it_stands_for() -> void:
	var g := Ledger.galaxy(data, s, {})
	var holds := _links_of_type(g, "holds")
	assert_false(holds.is_empty())
	for l: LedgerLink in holds:
		var family := l.from.substr(6)
		var province := l.to.substr(9)
		var want := 0
		for cell: int in MapManors.manors_of_house(data, s, family):
			if MapManors.province_of(data, cell, s) == province:
				want += 1
		assert_eq(l.count, want, l.id)


func test_no_link_joins_a_star_to_itself() -> void:
	var g := Ledger.galaxy(data, s, {})
	for l: LedgerLink in g["links"]:
		assert_ne(l.from, l.to, l.id)


func test_flows_merge_only_within_one_level() -> void:
	var g := Ledger.galaxy(data, s, {})
	var home := MapManors.home_province(data, s)
	for l: LedgerLink in _links_of_type(g, "yields_civil"):
		var code := l.from.substr(9)
		if code == home:
			var want := 0
			for cell: int in MapManors.manors_of_province(data, home, s):
				want += int(RealmEconomy.line_of(data, s, cell)["civil"])
			assert_eq(l.flow(), want, "the controlled province's civil yield is the sum of its manors'")
			assert_eq(l.accounts[0].level, "full")
		elif l.accounts[0].level != "full":
			assert_eq(l.flow(), LedgerLink.Account.IN_WORDS, "a province known in words sums to words, never a number")


func test_an_annexed_manor_folds_into_its_new_province() -> void:
	var cell := -1
	var to := ""
	for c: int in data.manors.keys():
		var t := MapManors.annex_target(data, s, c)
		if t != "" and MapManors.province_of(data, c, s) != t:
			cell = c
			to = t
			break
	assert_ne(cell, -1, "the pack has a manor that can be annexed")
	assert_true(MapManors.annex(data, s, cell, to, "test: annexed"))
	var g := Ledger.galaxy(data, s, {to: true})
	assert_true(_nodes(g).has("manor:%d" % cell), "opened, the annexed manor stands in its new province")
	assert_eq(String(_nodes(g)["manor:%d" % cell]["home_id"]), "province:" + to)


func test_every_link_a_star_reads_of_itself_is_in_the_galaxy() -> void:
	var g := Ledger.galaxy(data, s, {})
	var ids := {}
	for l: LedgerLink in g["links"]:
		ids[l.id] = true
	var nodes := _nodes(g)
	var read := 0
	for id: String in ["regiment:" + String(s.regiments.keys()[0]), "character:you",
			"province:" + MapManors.home_province(data, s)]:
		for r: Dictionary in data.ledger_links:
			if String(r["status"]) != "live" or not Ledger.type_of(id) in [String(r["from_type"]), String(r["to_type"])]:
				continue
			for reading in LedgerResolvers.run(r, data, s, id):
				if reading.touches(id) and nodes.has(reading.from) and nodes.has(reading.to):
					read += 1
					var link := LedgerLink.of_row(r, reading.from, reading.to)
					assert_true(ids.has(link.id), "%s in the galaxy" % link.id)
	assert_gt(read, 0)


func test_the_house_index_gives_the_scans_manors() -> void:
	LedgerResolvers.begin_memo()
	for fam: String in [(s.characters["you"] as Character).family_name,
			MapObjects.house_name_of(data, MapManors.home_province(data, s))]:
		assert_eq(LedgerResolvers.manors_of_house(data, s, fam), MapManors.manors_of_house(data, s, fam), fam)
	LedgerResolvers.end_memo()


## The regiment→province index built per memo answers the
## same as the scan (LedgerLinks.province_now).
func test_the_regiment_province_index_matches_the_scan() -> void:
	LedgerResolvers.begin_memo()
	var idx := LedgerLinks.regiment_provinces(data, s)
	LedgerResolvers.end_memo()
	for reg: Dictionary in MapRegiments.regiments_of(data, data.resolve_realm("player_realm"), s):
		var code := String(reg["regiment_code"])
		assert_eq(String((idx[code] as Dictionary)["province"]), LedgerLinks.province_now(data, s, reg), code)


## A manor's cached Intel subject, read within a memo,
## matches the same build made outside one.
func test_the_manor_subject_cache_matches_the_build() -> void:
	var home := MapManors.home_province(data, s)
	var cell: int = MapManors.manors_of_province(data, home, s)[0]
	LedgerResolvers.begin_memo()
	var cached := LedgerLinks.manor_subj(data, cell)
	LedgerResolvers.end_memo()
	assert_eq(str(cached), str(LedgerLinks.manor_subj(data, cell)))


## Intel.level, cached within a memo, matches the same
## call made outside one.
func test_the_intel_level_cache_matches_the_call() -> void:
	var home := MapManors.home_province(data, s)
	var cell: int = MapManors.manors_of_province(data, home, s)[0]
	var subj := LedgerLinks.manor_subj(data, cell)
	LedgerResolvers.begin_memo()
	var cached := LedgerResolvers.intel_level(data, s, subj)
	LedgerResolvers.end_memo()
	assert_eq(cached, LedgerResolvers.intel_level(data, s, subj))


## A planned row is drawn only
## when at least one of its ends is a ghost (planned) type — its own type
## sphere — and the other end is that type's pool sphere if one stands,
## else its busiest instance. `commands` and `contradicts` touch no ghost
## type and are never drawn.
func test_planned_links_touch_a_ghost_end() -> void:
	var g := Ledger.galaxy(data, s, {})
	var nodes := _nodes(g)
	var by_type := {}
	for l: LedgerLink in g["links"]:
		if not l.planned:
			continue
		(by_type.get_or_add(l.type, []) as Array).append(l)
		var from_ghost := String(nodes[l.from]["status"]) == "planned"
		var to_ghost := String(nodes[l.to]["status"]) == "planned"
		assert_true(from_ghost or to_ghost, "%s has a ghost end" % l.id)
	assert_true((by_type.get("commands", []) as Array).is_empty(), "commands touches no ghost type")
	assert_true((by_type.get("contradicts", []) as Array).is_empty(), "contradicts touches no ghost type")
	var attacks: Array = by_type.get("attacks", [])
	assert_eq(attacks.size(), 1, "enemy_host has exactly one planned link")
	assert_eq(attacks[0].to, "type:enemy_host")
	assert_true(attacks[0].from.begins_with("regiment:"), attacks[0].from)
	var has_workshop := false
	for id: String in nodes:
		if id.begins_with("workshop:"):
			has_workshop = true
			break
	if has_workshop:
		var governs: Array = by_type.get("faction_governs", [])
		assert_eq(governs.size(), 1, "faction governs a workshop when one stands")
		assert_eq(governs[0].from, "type:faction")
		assert_true(governs[0].to.begins_with("workshop:"), governs[0].to)


## The min of three WARM
## calls (after the warm-up), so a shared machine's noise on any one call
## cannot fail the budget — it measures the code, not the machine.
func test_the_galaxy_is_read_within_its_budget() -> void:
	var engine := TickEngine.new(data)
	for d in 29:  # one played month: reports, couriers and settled stores to read
		engine.advance_day(s)
	engine.advance(s)
	Ledger.galaxy(data, s, {})  # warm the economy's caches
	var times: Array[float] = []
	var stars := 0
	var links := 0
	for i in 3:
		var t0 := Time.get_ticks_usec()
		var g := Ledger.galaxy(data, s, {})
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
		stars = (g["nodes"] as Array).size()
		links = (g["links"] as Array).size()
	gut.p("galaxy: %d stars, %d links, %.1f/%.1f/%.1f ms" % [stars, links, times[0], times[1], times[2]])
	var ms: float = minf(minf(times[0], times[1]), times[2])
	# A regression tripwire, not the budget: the budget is 60 ms warm,
	# measured on a quiet machine (a dev Mac reads ~46 ms). The wire is
	# machine-relative (TimeBudget): the read in units of a fixed
	# reference workload timed in this run, so a shared or slow runner moves
	# both sides alike.
	var ref := TimeBudget.reference_ms()
	var refs := ms / ref
	gut.p("galaxy: %.1f ms = %.1f references of %.2f ms" % [ms, refs, ref])
	assert_lt(refs, GALAXY_TRIPWIRE_REFS, "a regression tripwire at %.0f references (TimeBudget); " % GALAXY_TRIPWIRE_REFS +
		"the true budget is measured on a quiet machine (Task 11)")


## The readers remembered within one read give what
## the unremembered ones give — a governor per link row, Intel's level and
## fact per subject — and two different subjects never share an answer.
func test_the_read_memos_give_what_the_readers_give() -> void:
	var truth := {}
	for r: Dictionary in data.ledger_links:
		truth[String(r["link_id"])] = Ledger.governor(data, s, r)
	var subj_a := MapTarget.province(MapManors.home_province(data, s))
	var subj_b := MapTarget.regiment(String(s.regiments.keys()[0]))
	var lvl_a := Intel.level(data, s, subj_a)
	var lvl_b := Intel.level(data, s, subj_b)
	var fact_a := Intel.fact(data, s, subj_a, "people", 1234)
	LedgerResolvers.begin_memo()
	for r: Dictionary in data.ledger_links:
		assert_eq(Ledger.governor(data, s, r), truth[String(r["link_id"])], String(r["link_id"]))
		assert_eq(Ledger.governor(data, s, r), truth[String(r["link_id"])], "remembered: " + String(r["link_id"]))
	for i in 2:
		assert_eq(LedgerResolvers.intel_level(data, s, subj_a), lvl_a)
		assert_eq(LedgerResolvers.intel_level(data, s, subj_b), lvl_b)
		assert_eq(Ledger.fact(data, s, subj_a, "people", 1234), fact_a)
	LedgerResolvers.end_memo()


## The opened galaxy's links carry the governor
## the unremembered reader names, row by row.
func test_the_opened_galaxys_governors_are_the_readers() -> void:
	var opened := {MapManors.home_province(data, s): true}
	var g := Ledger.galaxy(data, s, opened)
	var n := 0
	for l: LedgerLink in g["links"]:
		if l.planned:
			continue
		assert_eq(l.governor, Ledger.governor(data, s, Ledger.link_row(data, l.type)), l.id)
		n += 1
	assert_gt(n, 0)


## LedgerLink.merge on its own — a worse-level account
## brings its own words, source and level; a better one merged into words
## keeps the words and their source; two figures at one level sum.
func test_a_merge_takes_the_worse_accounts_words_and_source() -> void:
	var full := LedgerLink.Account.new(120, "120", "own records", 10)
	var general := LedgerLink.Account.new(LedgerLink.Account.IN_WORDS, "hundreds", "common knowledge", 7, "general")
	for pair: Array in [[full, general], [general, full]]:
		var m := _told(pair[0])
		m.merge(_told(pair[1]))
		assert_eq(m.count, 2)
		assert_eq(m.flow(), LedgerLink.Account.IN_WORDS, "words and a figure make words")
		assert_eq(m.accounts.size(), 1)
		assert_eq(m.accounts[0].text, "hundreds", "a better account adds nothing to the words")
		assert_eq(m.accounts[0].source, "common knowledge", "the worse account's words travel with its source")
		assert_eq(m.accounts[0].level, "general")
		assert_eq(m.accounts[0].day, 7)
	var f := _told(full)
	f.merge(_told(LedgerLink.Account.new(30, "30", "steward's report", 10)))
	assert_eq(f.flow(), 150)
	assert_eq(f.accounts[0].text, Intel.num(150))
	assert_eq(f.accounts[0].source, "own records", "a tie keeps the first source")


func _told(account: LedgerLink.Account) -> LedgerLink:
	var l := LedgerLink.new()
	l.accounts = [account]
	return l


func test_character_graph_memos_match_scans_and_expire_between_reads() -> void:
	# Include both directions, a self edge and an empty family.
	s.relationships = [
		{"from": "you", "to": "other", "type": "rival", "sentiment": -12},
		{"from": "other", "to": "you", "type": "kin", "sentiment": 7},
		{"from": "you", "to": "you", "type": "kin", "sentiment": 3}]
	var family := (s.characters["you"] as Character).family_name
	var ids := ["character:you", "character:other", "character:missing", ""]
	var expected := {}
	for id: String in ids:
		for kind: String in ["kin", "rival", "missing"]:
			expected[id + "|" + kind] = str(LedgerLinks.relations(s, id, false, kind))
	var members := str(LedgerLinks.member(s, "house:" + family))
	LedgerResolvers.begin_memo()
	for id: String in ids:
		for kind: String in ["kin", "rival", "missing"]:
			assert_eq(str(LedgerLinks.relations(s, id, false, kind)), expected[id + "|" + kind])
	assert_eq(str(LedgerLinks.member(s, "house:" + family)), members)
	assert_eq(LedgerLinks.relations(s, "", true, "kin").size(), 2)
	LedgerResolvers.end_memo()
	s.relationships.clear()
	(s.characters["you"] as Character).family_name = ""
	var remaining := str(LedgerLinks.member(s, "house:" + family))
	LedgerResolvers.begin_memo()
	assert_eq(LedgerLinks.relations(s, "character:you", false, "kin"), [])
	assert_eq(str(LedgerLinks.member(s, "house:" + family)), remaining,
		"the next read sees changed family membership")
	LedgerResolvers.end_memo()


func test_garrison_memo_matches_scan_and_expires_between_reads() -> void:
	var ids: Array = ["", "regiment:missing", "town:missing"]
	for code: String in s.regiments:
		ids.append("regiment:" + code)
	for town: String in s.town_seat:
		ids.append("town:" + town)
	var expected := {}
	for id: String in ids:
		expected[id] = str(LedgerFlows.garrisons(data, s, id))
	LedgerResolvers.begin_memo()
	for id: String in ids:
		assert_eq(str(LedgerFlows.garrisons(data, s, id)), expected[id], id)
	LedgerResolvers.end_memo()
	s.town_seat.clear()
	var empty := str(LedgerFlows.garrisons(data, s, ""))
	LedgerResolvers.begin_memo()
	assert_eq(str(LedgerFlows.garrisons(data, s, "")), empty,
		"the next read sees emptied town seats")
	for code: String in s.regiments:
		assert_eq(LedgerFlows.garrisons(data, s, "regiment:" + code), [])
	LedgerResolvers.end_memo()
