extends GutTest
const People := preload("res://tests/fixtures/military_people.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## The fog on the cards.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()
	Intel.dev_all = false


## DEV MODE is a static — never let one test's switch outlive it,
## even when the test aborts before its own last line.
func after_each() -> void:
	Intel.dev_all = false


func _foreign_manor(s: GameState) -> int:
	var realm := repo.resolve_realm("player_realm")
	var ids := repo.manors.keys()
	ids.sort()
	for id: int in ids:
		if MapOwnership.owner_of(repo, s, MapManors.province_of(repo, id, s)) != realm \
				and int(RealmEconomy.line_of(repo, s, id)["people"]) >= 500:
			return id
	return -1


func _foreign_regiment() -> String:
	var realm := repo.resolve_realm("player_realm")
	var army := ArmySystem.roster(repo)
	var codes := army.keys()
	codes.sort()
	for code: String in codes:
		var r: Unit = army[code]
		if r.kingdom_code != realm and int(MapRegiments.regiment_size(repo, r)) >= 100:
			return code
	return ""


## Everything a card says, in words: its head, its facts, its icons and their tooltips, what
## is known of land the crown does not see, and its goods and purses.
func _texts(s: GameState, card: FactCard) -> String:
	var said: Array = [card.title, card.subtitle, card.ask]
	var facts: Array = card.facts.duplicate()
	if card is FactCard.Land:
		var land: FactCard.Land = card
		facts.append_array(land.estimates)
		said.append_array([str(land.wealth), str(land.treasury)])
		said.append_array(land.production.map(func(g: FactCard.Good) -> String: return str(g.units)))
	if card is FactCard.Manor:
		facts.append_array((card as FactCard.Manor).stats)
		said.append_array((card as FactCard.Manor).rates.map(func(g: FactCard.Good) -> String: return str(g.units)))
	if card is FactCard.Army:
		facts.append_array((card as FactCard.Army).stats)
	for f: FactCard.Fact in facts:
		said.append_array([f.label, f.text])
		if f is FactCard.Stat:
			said.append((f as FactCard.Stat).tooltip)
	return " ".join(said.map(func(v: Variant) -> String: return Words.text(repo, s, v)))


## What is known of one thing on a fogged card, by the code of the fact.
func _known(card: FactCard.Land, code: String) -> FactCard.Estimate:
	for e in card.estimates:
		if e.code == code:
			return e
	return null


func _leaks(text: String, n: int) -> bool:
	return n >= 100 and (text.contains(str(n)) or text.contains(Intel.num(n)))


func test_a_foreign_manor_card_shows_no_true_figures() -> void:
	var s := SuiteData.campaign(repo, 7)
	var cell := _foreign_manor(s)
	var line := RealmEconomy.line_of(repo, s, cell)
	var card := MapCards.manor_card(repo, s, cell)
	assert_eq(card.known, "basic")
	assert_false(_leaks(_texts(s, card), int(line["people"])), "people")
	assert_ne(Words.text(repo, s, _known(card, "tax").text), "%d gold a month" % int(line["tax"]), "tax")
	for e in card.estimates:
		assert_false(_leaks(Words.text(repo, s, e.text), int(line["tax"])), "tax")


func test_a_foreign_burg_card_is_fogged() -> void:
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	for code: String in repo.burgs:
		var b: Dictionary = repo.burgs[code]
		if MapOwnership.owner_of(repo, s, String(b["province_code"])) == realm:
			continue
		var card := MapCards.burg_card(repo, s, code)
		assert_ne(card.known, "full")
		assert_false(_leaks(_texts(s, card), int(float(b.get("population", 0)))), "population of " + code)
		assert_eq(card.wealth, 0.0)
		assert_eq(card.treasury, 0.0)
		return


func test_a_foreign_regiments_army_card_carries_no_exact_headcount() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := _foreign_regiment()
	var r: Unit = Units.row(repo, code, s)
	var total := int(MapRegiments.regiment_size(repo, r))
	var card := MapRegiments.army_card(repo, code, s)
	assert_false(_leaks(_texts(s, card), total), "headcount")


func test_a_foes_army_card_shows_words_not_figures() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(EnemyAi.host_units(repo, null, repo.raid_hosts[0])[0])
	var r: Unit = Units.row(repo, code, s)
	var total := int(MapRegiments.regiment_size(repo, r))
	assert_true(s.foes.has(code), "a spawned foe")
	assert_true(People.move(repo, s, code, "fit", "dead", 123, "fog_dead").is_ok())
	assert_true(People.move(repo, s, code, "fit", "wounded", 321, "fog_wounded").is_ok())
	var card := MapRegiments.army_card(repo, code, s)
	for st in card.stats:
		assert_false(st.code in ["army_morale", "army_supply", "army_training", "army_wounded"],
			"a foe's card holds no inner figure: " + st.code)
	assert_eq(Words.text(repo, s, card.stat("army").text), Words.text(repo, s, Intel.magnitude(repo, total)), "the army stat is the magnitude word")
	var text := _texts(s, card)
	assert_false(_leaks(text, total - 123), "no exact men under arms")
	assert_false(_leaks(text, total), "no exact headcount")
	assert_false(text.contains("321"), "no exact wounded")
	assert_false(text.contains("123"), "no exact dead")
	Intel.dev_all = true
	var seen := MapRegiments.army_card(repo, code, s)
	assert_eq(Words.text(repo, s, seen.stat("army").text), "%s (321 wounded)" % MapRegiments.grouped(total - 123), "dev mode still sees it all")


func test_a_report_shows_up_on_the_card_with_its_tag() -> void:
	var s := SuiteData.campaign(repo, 7)
	var cell := _foreign_manor(s)
	var at := MapTerrain.cell_center(repo, repo.cells[cell])
	MissiveLog.add(repo, s, SpySystem.report(repo, s, at, 900, 0))
	var card := MapCards.manor_card(repo, s, cell)
	var people := _known(card, "people")
	assert_string_contains(Words.text(repo, s, people.text), "≈")
	assert_string_contains(Words.text(repo, s, people.tag), "spy")
	assert_eq(people.column, "credible")


func test_our_own_land_is_still_exact() -> void:
	var s := SuiteData.campaign(repo, 7)
	var home := MapManors.home_province(repo, s)
	var cell := int(MapManors.manors_of_province(repo, home)[0])
	assert_eq(MapCards.manor_card(repo, s, cell).known, "full")
	assert_eq(MapCards.province_card(repo, s, home).known, "full")


func test_a_foreign_kingdoms_population_is_a_word() -> void:
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	for k: String in repo.kingdoms:
		if k == realm:
			continue
		var lines := "\n".join(MapObjects.kingdom_lines(repo, repo.kingdoms[k], s))
		var pop := int(float(repo.kingdoms[k].get("population", 0)))
		assert_false(_leaks(lines, pop), k)
		return


## Our own kingdom's exact population is grouped on the hovered country card,
## never a raw run of digits.
func test_our_own_kingdoms_population_is_grouped() -> void:
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	var pop := int(float(repo.kingdoms[realm].get("population", 0)))
	var lines: Array = Words.worded(repo, s, MapObjects.kingdom_lines(repo, repo.kingdoms[realm], s))
	assert_has(lines, "Population: " + Intel.num(pop))


func test_dev_mode_lifts_the_fog() -> void:
	var s := SuiteData.campaign(repo, 7)
	Intel.dev_all = true
	assert_eq(MapCards.manor_card(repo, s, _foreign_manor(s)).known, "full")
	Intel.dev_all = false


## "Send a spy" from a town card must change that card. A
## spy is sent to a foreign town through the real order, rides, files his
## report — which carries the TOWN's own people as its own estimate — and
## the town card reads that, never the manor's people.
func test_a_spy_sent_to_a_town_answers_its_card() -> void:
	RoadGraph.forget()
	var s := SuiteData.campaign(repo, 7)
	var actions := ActionSystem.new(repo)
	var realm := repo.resolve_realm("player_realm")
	var cells := MapEconomy.burg_cells(repo)
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		var b: Dictionary = repo.burgs[code]
		if MapOwnership.owner_of(repo, s, String(b["province_code"])) == realm or not cells.has(code):
			continue
		var at := Vector2(float(b["x"]), float(b["y"]))
		var req := ActionRequest.make("SPY_SEND", {"x": at.x, "y": at.y})
		if not Msg.is_ok(actions.validate(req, s)):
			continue
		var before := MapCards.burg_card(repo, s, code)
		assert_eq(_known(before, "town_people").tag, "", "no report yet: common knowledge only")
		actions.execute(req, s)
		var got: Array = []
		for day in int(repo.bal("courier_max_days")):
			got.append_array(CourierSystem.ride_day(repo, s))
			if s.couriers.is_empty():
				break
		var reports := got.filter(func(e: Dictionary) -> bool: return String(e["type"]) == "spy_report")
		assert_eq(reports.size(), 1, "the spy reached %s and reported" % code)
		if reports.is_empty():
			return
		var m := MissiveLog.find(s, int(reports[0]["missive"]))
		var town_people := m.fact("town_people")
		assert_not_null(town_people, "a report from a town's cell carries the town's people")
		var card := MapCards.burg_card(repo, s, code)
		var row := _known(card, "town_people")
		assert_eq(Words.text(repo, s, row.text), Words.text(repo, s, town_people.told()), "the card reads the town's own estimate")
		assert_string_contains(Words.text(repo, s, row.tag), "spy")
		assert_false(_leaks(_texts(s, card), int(float(b.get("population", 0)))), "still no true figure")
		return
	fail_test("no foreign town a spy can reach on this pack")


## A fogged town card says its population once — the intel row,
## which carries its source — not also as a plain field.
func test_a_fogged_town_card_shows_its_population_once() -> void:
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		if MapOwnership.owner_of(repo, s, String(repo.burgs[code]["province_code"])) == realm:
			continue
		var card := MapCards.burg_card(repo, s, code)
		var n := 0
		for f: FactCard.Fact in (card.facts as Array) + card.estimates:
			if f.code in ["population", "people", "town_people"]:
				n += 1
		assert_eq(n, 1, "population once on " + code)
		return


## A manor of the realm the crown does not control (Intel "general") whose
## month makes a SECOND good beside its chief one, preferring one whose chief
## good and all its goods read as different magnitudes; -1 if none.
func _two_goods_manor(s: GameState) -> int:
	var realm := repo.resolve_realm("player_realm")
	var ids := repo.manors.keys()
	ids.sort()
	var fallback := -1
	for id: int in ids:
		var prov := MapManors.province_of(repo, id, s)
		if MapOwnership.owner_of(repo, s, prov) != realm or prov in MapManors.controlled_provinces(repo, s):
			continue
		var line := ManorEconomy.line_of(repo, s, id, s.tick)
		var units: Dictionary = line["units"]
		if units.size() < 2:
			continue
		var total := 0
		for g: String in units:
			total += int(units[g])
		var chief := int(ManorEconomy.focus_units(repo, s, id, int(line["people"]), s.tick)["units"])
		if chief <= 0 or chief == total:
			continue
		if Words.text(repo, s, Intel.magnitude(repo, chief)) != Words.text(repo, s, Intel.magnitude(repo, total)):
			return id
		if fallback < 0:
			fallback = id
	return fallback


## The fogged card's output row measures what the spy's report
## measures — the CHIEF good's units a month, named — so a report's estimate
## and the card's own words are about one number.
func test_the_cards_output_is_the_chief_good_the_spy_reports() -> void:
	var s := SuiteData.campaign(repo, 7)
	var cell := _two_goods_manor(s)
	assert_gt(cell, -1, "the pack has a realm manor making two goods")
	if cell < 0:
		return
	var line := ManorEconomy.line_of(repo, s, cell, s.tick)
	var chief := ManorEconomy.focus_units(repo, s, cell, int(line["people"]), s.tick)
	var label := "%s a month" % String((repo.world_table("economy", "goods").get(
		String(chief["good"]), {}) as Dictionary).get("label", ""))
	var card := MapCards.manor_card(repo, s, cell)
	assert_eq(card.known, "general")
	var output := _known(card, "output")
	assert_eq(Words.text(repo, s, output.label), label, "the row is named for the chief good")
	assert_eq(Words.text(repo, s, output.text), Words.text(repo, s, Intel.magnitude(repo, int(chief["units"]))),
		"in words, the chief good's own units")
	var at := MapTerrain.cell_center(repo, repo.cells[cell])
	var m := SpySystem.report(repo, s, at, 1000, 0)
	MissiveLog.add(repo, s, m)
	var said := m.fact("output") as Missive.Span
	assert_eq(Words.text(repo, s, said.label), label, "the report names the same good")
	assert_true(said.lo <= int(chief["units"]) and int(chief["units"]) <= said.hi,
		"the estimate brackets the chief good's units")
	output = _known(MapCards.manor_card(repo, s, cell), "output")
	assert_eq(Words.text(repo, s, output.label), label)
	assert_eq(Words.text(repo, s, output.text), Words.text(repo, s, said.told()), "the card shows the report's estimate")
