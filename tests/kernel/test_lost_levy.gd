extends GutTest
## A levy whose regiment is lost for good ends by itself (RecruitmentSystem,
## GAME_RULES.md "Recruitment"): the men go home, the gear goes into the stores,
## the gold paid is gone and the marshal writes. A levy that can still be
## finished waits.

const SuiteData := preload("res://tests/suite_data.gd")
const MEN := 100
## What the fixture asks for an element's gear, gold.
const GEAR := 3

var repo: DataRepository
var state: GameState
var realm: String
var raider: String
var town: String
var province: String
var officer: String
var spare: String


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	SuiteData.open_country(repo)
	realm = repo.resolve_realm("player_realm")
	raider = repo.resolve_realm("raider_realm")
	town = TownStores.realm_towns(repo, state)[0]
	province = String(repo.burgs[town]["province_code"])
	state.army_roster.clear()
	state.regiments.clear()
	state.foes.clear()
	state.town_seat.clear()
	state.military_rosters.clear()
	state.military_cohorts.clear()
	state.military_events.clear()
	state.military_migration.clear()
	state.recruitment_projects.clear()
	state.battles.clear()
	state.missives.clear()
	state.metrics["treasury"] = 5000
	repo.balance["recruitment_eligible_permille"] = 1000
	repo.balance["recruit_house_min_regard"] = -100
	state.world[MilitaryPopulation.path(province, "rural_population")] = 1000
	repo.recruitment["infantry"] = {"arm": "infantry", "commoner_gold": "2", "noble_gold": "10",
		"commander_gold": "0", "equipment_gold_per_element": str(GEAR), "build_days": "2", "requires_port": "0"}
	var officers := RecruitmentSystem.available_commanders(repo, state, "infantry")
	officer = officers[0]
	spare = officers[1]


func _order(id: String, mode: String, code: String, commander: String) -> Dictionary:
	return {"request_id": id, "mode": mode, "arm": "infantry", "unit_code": code, "total": 400 if mode == "new" else MEN,
		"source_province": province, "source_population_field": "rural_population", "assembly_town": town,
		"noble_permille": 50, "commander_id": commander}


func _days(n: int) -> void:
	for i: int in n:
		state.day += 1
		RecruitmentSystem.step_day(repo, state)


## A regiment of 400 in its town, with a levy of MEN mustering for it.
func _regiment_with_levy() -> String:
	var code := _regiment()
	var paid := RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, officer))
	assert_false(paid.has("error"), str(paid))
	return code


func _regiment() -> String:
	var paid := RecruitmentSystem.recruit(repo, state, _order("raise", "new", "", officer))
	assert_false(paid.has("error"), str(paid))
	_days(2)
	assert_eq(MilitaryRoster.living(state, String(paid["unit_code"])), 400)
	return String(paid["unit_code"])


func _levy() -> Dictionary:
	return state.recruitment_projects["levy"]


func _why() -> String:
	return Msg.key_of(_levy()["pause_reason"])


## Everyone of the regiment itself falls; its recruits are not with it.
func _wipe_out(code: String) -> void:
	var changes: Array[MenMove.OfCohort] = []
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage == "active" and cohort.fit > 0:
			changes.append(MenMove.OfCohort.new(id, "fit", "dead", cohort.fit))
	assert_false(MilitaryRoster.transition(repo, state, "wiped-out", changes, "fixture last stand").has("error"))
	assert_eq(MilitaryRoster.living(state, code), 0)


## What a levy moves: the men the province can give, those under arms from it,
## the crown's gold, and its strategic goods, in the metric and in the towns.
func _books() -> Dictionary:
	return {"free": MilitaryPopulation.available(repo, state, province, "rural_population"),
		"people": int(WorldLedger.value_of(repo, state, MilitaryPopulation.path(province, "rural_population"))),
		"gold": int(state.metrics["treasury"]), "strategic": int(state.metrics["strategic"]),
		"in_town": int(TownStores.stock_of(state, town)["crown"]),
		"in_towns": TownStores.total(state, "crown")}


func _letters() -> Array:
	return state.missives.filter(func(m: Dictionary) -> bool: return m["kind"] == "levy")


func test_a_surrendered_regiments_levy_ends_and_the_books_balance() -> void:
	var code := _regiment()
	var before := _books()
	var paid := RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, officer))
	var mustering := _books()
	assert_eq(int(mustering["free"]), int(before["free"]) - MEN)
	Regiment.edit_of(state, code).tie_part().captured = true
	_days(1)
	var after := _books()
	assert_eq(_levy()["status"], "ended")
	assert_eq(_why(), "order.refused.regiment_surrendered")
	assert_eq(int(after["free"]), int(before["free"]), "every man is back in his province")
	assert_eq(int(after["people"]), int(before["people"]))
	assert_eq(int(after["gold"]), int(before["gold"]) - int(paid["gold"]), "the gold paid is gone")
	assert_eq(int(after["strategic"]), int(before["strategic"]) + MEN * GEAR, "the gear at its price")
	assert_eq(int(after["in_town"]), int(before["in_town"]) + MEN * GEAR * TownStores.units_per_gold(repo))
	assert_eq(state.world_log.back()["path"], "metrics.strategic")
	assert_false(Msg.is_blank(state.world_log.back()["reason"]))
	TownStores.reconcile(repo, state)
	assert_eq(_books(), after, "the towns and the metric agree")


func test_an_ended_levy_stays_ended_and_blocks_nothing() -> void:
	var code := _regiment_with_levy()
	Regiment.edit_of(state, code).tie_part().captured = true
	_days(1)
	var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(SaveLoad.state_hash(saved), SaveLoad.state_hash(state))
	var books := _books()
	_days(3)
	assert_eq(_books(), books)
	assert_eq(_letters().size(), 1)
	assert_eq(MilitaryReorganization.reconcile(repo, state)["status"], "complete")
	var again := RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, officer))
	assert_eq(again["status"], "assembling", "the same order again only repeats its receipt")
	assert_eq(_books(), books)


func test_the_officer_of_an_ended_levy_may_serve_again() -> void:
	var code := _regiment()
	_wipe_out(code)
	assert_false(RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, spare)).has("error"))
	assert_false(spare in RecruitmentSystem.available_commanders(repo, state, "infantry"))
	Regiment.edit_of(state, code).tie_part().captured = true
	_days(1)
	assert_eq(_levy()["status"], "ended")
	assert_true(spare in RecruitmentSystem.available_commanders(repo, state, "infantry"))
	assert_false(RecruitmentSystem.quote(repo, state, _order("next", "new", "", spare)).has("error"))


func test_a_destroyed_regiments_levy_ends() -> void:
	var code := _regiment_with_levy()
	_wipe_out(code)
	_days(1)
	assert_eq(_levy()["status"], "ended")
	assert_eq(_why(), "army.assembly.regiment_destroyed")


## A regiment with nobody left may be raised anew where it stands; away from
## the town there is nobody to bring it there.
func test_a_destroyed_regiment_is_raised_anew_only_in_its_own_town() -> void:
	var code := _regiment()
	_wipe_out(code)
	var order := _order("levy", "reinforce", code, spare)
	assert_false(RecruitmentSystem.recruit(repo, state, order).has("error"))
	_days(2)
	assert_eq(_levy()["status"], "complete")
	assert_eq(MilitaryRoster.living(state, code), MEN)
	before_each()
	code = _regiment()
	_wipe_out(code)
	order["unit_code"] = code
	Regiment.edit_of(state, code).camp_town = ""
	Regiment.edit_of(state, code).order = ArmySystem.ORDER_MARCH
	assert_eq(Msg.key_of(RecruitmentSystem.quote(repo, state, order)["error"]), "order.refused.recruit_unit_absent",
		"no gold is taken for a levy that could never be finished")


func test_a_levy_ends_when_its_unit_is_no_more() -> void:
	var code := _regiment_with_levy()
	var free := int(_books()["free"])
	for id: String in UnitRoster.cohort_ids_of(state, code).duplicate():   # as TownMilitia.stand_down leaves it
		state.military_cohorts.erase(id)
	state.military_rosters.erase(code)
	state.army_roster.erase(code)
	state.regiments.erase(code)
	_days(1)
	assert_eq(_levy()["status"], "ended")
	assert_eq(_why(), "order.refused.recruit_unit_gone")
	assert_eq(int(_books()["free"]), free + MEN + 400)
	var letter: Dictionary = _letters()[0]
	assert_eq(_fact(letter, "home")["exact"], MEN)


## The regiment's commander is no longer fit: hurt, dead or taken.
func _lose_the_commander(code: String, to: String) -> void:
	var cohort := String(state.military_rosters[code].commander_cohort_id)
	assert_false(MilitaryRoster.transition(repo, state, "officer-lost",
		[MenMove.OfCohort.new(cohort, "fit", to, 1)], "fixture officer lost").has("error"))
	assert_eq(UnitRoster.commander_of(state, code), "")


## The recruits join a living regiment that has lost its commander, and it takes
## a new one with its next levy.
func test_recruits_join_a_regiment_that_lost_its_commander() -> void:
	for fate: String in ["wounded", "dead", "captured_current"]:
		before_each()
		var code := _regiment_with_levy()
		var books := _books()
		_lose_the_commander(code, fate)
		var living := MilitaryRoster.living(state, code)
		_days(2)
		assert_eq(_levy()["status"], "complete", "%s: %s" % [fate, _levy()["pause_reason"]])
		assert_eq(MilitaryRoster.living(state, code), living + MEN, fate)
		assert_eq(UnitRoster.commander_of(state, code), "", "nobody is appointed by it")
		assert_eq(_books()["gold"], books["gold"], "nothing more is paid")
		assert_eq(_letters(), [])
		assert_eq(MilitaryReorganization.reconcile(repo, state)["status"], "complete")
		var next := RecruitmentSystem.recruit(repo, state, _order("next", "reinforce", code, spare))
		assert_false(next.has("error"), str(next))
		_days(2)
		assert_eq(UnitRoster.commander_of(state, code), spare)


## An old save whose levy has waited for its commander, under a reason no longer given, goes on.
func test_an_old_save_waiting_for_a_commander_goes_on() -> void:
	var code := _regiment_with_levy()
	_lose_the_commander(code, "wounded")
	_levy()["status"] = "paused"
	_levy()["pause_reason"] = Msg.make("order.refused.recruit_commander_gone")
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	state.tick += 20
	_days(2)
	assert_eq(_levy()["status"], "complete")
	assert_eq(_levy()["pause_reason"], "")


## A levy that brings the new commander still needs that person.
func test_a_levy_that_brings_a_commander_waits_for_that_person() -> void:
	var code := _regiment()
	_lose_the_commander(code, "wounded")
	assert_false(RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, spare)).has("error"))
	var seat: String = state.council.keys()[0]
	var held: Variant = state.council[seat]
	state.council[seat] = spare
	_days(2)
	assert_eq(_levy()["status"], "paused")
	assert_eq(_why(), "order.refused.commander_conflicting_office")
	state.council[seat] = held
	_days(2)
	assert_eq(_levy()["status"], "complete")
	assert_eq(UnitRoster.commander_of(state, code), spare)


## A town can be taken back, so its levy waits for that.
func test_a_levy_waits_for_its_town_and_goes_on() -> void:
	_regiment_with_levy()
	MapOwnership.set_owner(repo, state, province, raider, "fixture town lost")
	_days(10)
	assert_eq(_levy()["status"], "paused")
	assert_eq(_why(), "order.refused.recruit_town_lost")
	assert_eq(_letters(), [])
	MapOwnership.set_owner(repo, state, province, realm, "fixture town regained")
	_days(2)
	assert_eq(_levy()["status"], "complete", str(_levy()["pause_reason"]))


func test_gear_in_a_lost_town_does_not_come_back() -> void:
	var code := _regiment_with_levy()
	Regiment.edit_of(state, code).tie_part().captured = true
	MapOwnership.set_owner(repo, state, province, raider, "fixture town lost")
	var strategic := int(state.metrics["strategic"])
	_days(1)
	assert_eq(_levy()["status"], "ended", "it does not wait for the town first")
	assert_eq(int(state.metrics["strategic"]), strategic)
	var letter: Dictionary = _letters()[0]
	assert_eq(_fact(letter, "home")["exact"], MEN)
	assert_eq(Msg.key_of(_fact(letter, "gear")["text"]), "letter.levy.gear_lost")


## A militia that breaks sends its recruits home with it (TownMilitia.disperse):
## the levy that is left has nobody, and they are not counted twice.
func test_a_levy_whose_people_already_went_home_ends() -> void:
	var code := _regiment()
	_wipe_out(code)
	var free := int(_books()["free"])
	assert_false(RecruitmentSystem.recruit(repo, state, _order("levy", "reinforce", code, spare)).has("error"))
	var changes: Array[MenMove.OfCohort] = []
	for id: String in _levy()["cohort_ids"]:
		changes.append(MenMove.OfCohort.new(id, "fit", "released", state.military_cohorts[id].fit))
	assert_false(MilitaryRoster.transition(repo, state, "broke", changes, "fixture broke").has("error"))
	_days(1)
	assert_eq(_levy()["status"], "ended")
	assert_eq(_why(), "order.refused.recruit_personnel_gone")
	assert_eq(int(_books()["free"]), free)
	assert_eq(_fact(_letters()[0], "home")["exact"], MEN)


## A save made while such a levy waited, hundreds of days ago.
func test_an_old_save_with_a_waiting_levy_resolves() -> void:
	var code := _regiment_with_levy()
	Regiment.edit_of(state, code).tie_part().captured = true
	_levy()["status"] = "paused"
	_levy()["pause_reason"] = Msg.make("order.refused.regiment_surrendered")
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	state.tick += 20
	var free := int(_books()["free"])
	_days(1)
	assert_eq(_levy()["status"], "ended")
	assert_eq(int(_books()["free"]), free + MEN)
	assert_eq(_letters().size(), 1)


func test_the_marshals_letter_says_all_of_it_in_both_languages() -> void:
	var code := _regiment_with_levy()
	Regiment.edit_of(state, code).tie_part().captured = true
	_days(1)
	var letter: Dictionary = _letters()[0]
	assert_eq(letter["column"], "truth")
	assert_eq(_fact(letter, "home")["exact"], MEN)
	assert_eq(_fact(letter, "gear")["exact"], MEN * GEAR)
	assert_eq(_fact(letter, "gold")["exact"], int(_levy()["quote"]["gold"]))
	var was := TranslationServer.get_locale()
	var seen: Array[String] = []
	for language: String in ["en", "zh"]:
		TranslationServer.set_locale(language)
		var lines: Array[String] = [Words.text(repo, state, letter["title"])]
		for f: Dictionary in letter["facts"]:
			lines.append(Words.text(repo, state, f["label"]) + Words.text(repo, state, f.get("text", "")))
		var said := "\n".join(lines)
		assert_false("letter." in said or "{" in said or "army.assembly" in said, said)
		assert_string_contains(said, String(repo.burgs[town]["label"]))
		seen.append(said)
	TranslationServer.set_locale(was)
	assert_ne(seen[0], seen[1])


func _fact(letter: Dictionary, key: String) -> Dictionary:
	for f: Dictionary in letter["facts"]:
		if f["key"] == key:
			return f
	return {}
