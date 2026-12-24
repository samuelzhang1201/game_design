extends GutTest
## tools/state_rules.gd, what random reigns are held to: the opening state breaks no rule, and a state
## with one thing wrong is told of it.
const SuiteData := preload("res://tests/suite_data.gd")
const StateRules := preload("res://tools/state_rules.gd")

var repo: DataRepository
var s: GameState
var unit: String    ## a regiment of the crown's with a commander
var foe: String


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 7)
	var codes: Array = s.regiments.keys()
	codes.sort()
	unit = codes.filter(func(c: String) -> bool: return UnitRoster.commander_of(s, c) != "")[0]
	foe = s.army_roster.keys().filter(func(c: String) -> bool:
		return ArmySystem.realm_of(repo, c, s) == repo.resolve_realm("raider_realm") and MilitaryRoster.fit(s, c) > 100)[0]


func test_the_opening_state_breaks_no_rule() -> void:
	assert_eq(StateRules.broken(repo, s), [] as Array[String])


func test_a_state_with_one_thing_wrong_is_told_of_it() -> void:
	var cohort := func() -> MilitaryCohort: return s.military_cohorts[UnitRoster.cohort_ids_of(s, unit)[0]]
	var wrongs := {
		"does_not_conserve": func() -> void: cohort.call().fit += 1,
		"in the rosters of": func() -> void: UnitRoster.edit_of(s, foe).add_cohort(cohort.call().id),
		"serves in two cohorts": func() -> void: __twin(),
		"commands": func() -> void: UnitRoster.edit_of(s, foe).appoint(1, UnitRoster.commander_of(s, unit), "", "wrong"),
		"are captive": func() -> void: __move(cohort.call(), "captured_current"),
		"was moved by": func() -> void: s.world["economy.provinces.%s.rural_population" % cohort.call().source_province] = 9000000.0,
		"has supplies": func() -> void: Regiment.edit_of(s, unit).supplies = -1,
		"is the crown's and a foe": func() -> void: s.foes[unit] = s.regiments[unit].clone(),
		"and has no record": func() -> void: s.battles = [__battle([unit], ["nobody"])],
		"fights in battles": func() -> void: s.battles = [__battle([unit], [foe]), __battle([unit], [foe], 2)],
		"has nobody on the side": func() -> void: s.battles = [__battle([unit], [])],
		"for a battle that is over": func() -> void: s.battle_orders["w"] = {"status": "pending", "reserved_gold": 0, "request": {"battle_id": 9}},
		"has the seats of": func() -> void: s.town_seat[s.town_seat.keys()[1]] = s.town_seat.values()[0],
		"units of the": func() -> void: TownStock.edit_of(s, s.town_stock.keys()[0]).crown = -5,
		"no regiment of the crown's": func() -> void: s.supply_lines["nobody"] = SupplyLine.new(repo.burgs.keys()[0]),
		"rides to": func() -> void: __rider("nobody"),
		"gold and": func() -> void: s.houses.values()[0]["purse"] = -1,
		"is no manor": func() -> void: s.manor_buildings["-7"] = ["chapel"],
		"nobody known": func() -> void: s.council["marshal"] = "nobody",
		"outside": func() -> void: s.metrics["unrest"] = 101.0,
	}
	for words: String in wrongs:
		before_each()
		s.day = 1
		(wrongs[words] as Callable).call()
		var said := StateRules.broken(repo, s)
		assert_true(said.any(func(line: String) -> bool: return words in line), "%s: %s" % [words, said])


func test_people_who_go_without_a_word_are_told_of() -> void:
	var before := StateRules.people(s)
	assert_eq(StateRules.moved(before, s), [] as Array[String])
	s.military_cohorts.erase(UnitRoster.cohort_ids_of(s, unit)[0])
	assert_eq(StateRules.moved(before, s).size(), 1)


func __move(c: MilitaryCohort, to: String) -> void:
	c.fit -= 1
	c.set_count(to, c.count_of(to) + 1)


func __twin() -> void:
	var c := s.military_cohorts[s.military_rosters[unit].commander_cohort_id].clone()
	c.id = "twin"
	s.military_cohorts["twin"] = c
	UnitRoster.edit_of(s, unit).add_cohort("twin")


func __battle(att: Array, def: Array, id := 1) -> Battle:
	s.foe_next_id = maxi(s.foe_next_id, id)
	return Battle.from_dict({"id": id, "att": att, "def": def, "town": ""})


func __rider(target: String) -> void:
	s.next_courier_id += 1
	s.couriers.append({"id": s.next_courier_id, "kind": "ordinary", "target": target})
