extends GutTest
## How a revolt ends (Revolts, data/council/revolt_ends.csv; COUNCIL_SYSTEM.md, "Open revolt"): the lines
## that decide it, what the story may ask of it and do to it, and what the end closes behind it.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const StateRules := preload("res://tools/state_rules.gd")

const PARTY := "half_brother"
const CORINA := "char_lady_corina"

var repo: DataRepository
var s: GameState
var ours := ""
var theirs := ""


func before_each() -> void:
	repo = SuiteData.repo()
	ours = repo.resolve_realm("player_realm")
	theirs = repo.resolve_realm("rebel_realm")
	s = SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 1
	s.metrics["peasant_contentment"] = 30.0
	FactionSystem.found(repo, s, PARTY, "conspiracy", 70, [CORINA, "char_lord_edgar"])
	assert_true(Revolts.open(repo, s, PARTY))


func __pass(days: int) -> void:
	s.day += days
	while s.day > Calendar.DAYS_PER_TICK:
		s.day -= Calendar.DAYS_PER_TICK
		s.tick += 1


## Held since today by the other side.
func __hold(town: String, by: String) -> void:
	s.occupations[town] = Occupation.make(town, by, ours if by == theirs else theirs, "", s.revolt.host if by == theirs else "",
		"a test", s.absolute_day(), {})


func __towns(realm: String) -> Array:
	var out := repo.burgs.keys().filter(func(town: String) -> bool:
		return repo.province_of_burg(town) != "" and MapOwnership.owner_of(repo, s, repo.province_of_burg(town)) == realm)
	out.sort()
	return out


func __chief_towns() -> Array:
	return repo.provinces.keys().filter(func(p: String) -> bool: return MapOwnership.owner_of(repo, s, p) == theirs) \
		.map(func(p: String) -> String: return repo.provinces[p].capital_burg)


## How it stands after the day: [verdict, the reason's key].
func __judged() -> Array:
	Revolts.step_day(repo, s)
	return [s.revolt.verdict, Msg.key_of(s.revolt.reason)]


func test_every_line_can_be_asked() -> void:
	assert_eq(repo.revolt_ends.size(), 7)
	for line in repo.revolt_ends:
		assert_true(line.verdict in [Revolt.WON, Revolt.LOST], line.end_code)
		assert_false(TriggerDsl.evaluate(line.requires, s, repo), "%s does not hold on the first day" % line.end_code)
		for locale: String in ["en", "zh"]:
			var table: Translation = load("res://locale/%s.po" % locale)
			assert_ne(String(table.get_message("revolt.reason." + line.end_code)), "", line.end_code)
	assert_eq(__judged(), ["", ""], "the war goes on")


func test_lost_with_the_capital() -> void:
	__hold(repo.capital_of(ours).code, theirs)
	assert_eq(__judged(), [Revolt.LOST, "revolt.reason.capital_lost"])


func test_lost_with_eight_towns_for_a_month() -> void:
	var capital := repo.capital_of(ours).code
	var towns := __towns(ours).filter(func(town: String) -> bool: return town != capital)
	for i in 7:
		__hold(towns[i], theirs)
	__pass(30)
	assert_eq(__judged()[0], "", "seven are not enough")
	__hold(towns[7], theirs)
	__pass(29)
	assert_eq(__judged()[0], "", "the eighth has not been theirs for a month")
	__pass(1)
	assert_eq(__judged(), [Revolt.LOST, "revolt.reason.towns_lost"])


## A town the invader took is nobody's in this war.
func test_the_invaders_towns_are_not_counted() -> void:
	var raider := repo.resolve_realm("raider_realm")
	for town: String in __towns(ours):
		s.occupations[town] = Occupation.make(town, raider, ours, "", "", "a test", s.absolute_day(), {})
	__pass(60)
	assert_eq(__judged()[0], "")
	for town: String in __chief_towns():
		s.occupations[town] = Occupation.make(town, raider, theirs, "", "", "a test", s.absolute_day(), {})
	__pass(60)
	assert_eq(__judged()[0], "", "nor are those of the rebels' land, when he holds them all")


func test_won_when_they_have_no_regiment_left() -> void:
	for code in HostMind.columns_of(s, s.revolt.host):
		s.foes.erase(code)
	assert_eq(__judged(), [Revolt.WON, "revolt.reason.no_army"])


func test_won_with_a_field_and_their_seat() -> void:
	__hold(s.revolt.seat, ours)
	assert_eq(__judged()[0], "", "the seat alone is not the war")
	HostMind.edit_of(s, s.revolt.host).lost_field(s.absolute_day())
	assert_eq(__judged(), [Revolt.WON, "revolt.reason.seat_taken"])


func test_won_with_their_seat_held() -> void:
	__hold(s.revolt.seat, ours)
	__pass(19)
	assert_eq(__judged()[0], "")
	__pass(1)
	assert_eq(__judged(), [Revolt.WON, "revolt.reason.seat_held"])


func test_won_with_all_their_chief_towns() -> void:
	var towns := __chief_towns()
	assert_gt(towns.size(), 1)
	towns.erase(s.revolt.seat)   # the seat last, so that it is not held for its own twenty days
	towns.push_front(s.revolt.seat)
	for town: String in towns.slice(1):
		__hold(town, ours)
	__pass(10)
	assert_eq(__judged()[0], "", "one is still theirs")
	__hold(towns[0], ours)
	__pass(9)
	assert_eq(__judged()[0], "")
	__pass(1)
	assert_eq(__judged(), [Revolt.WON, "revolt.reason.land_taken"])


func __letters(key: String) -> int:
	return s.missives.filter(func(m: Missive) -> bool: return Msg.key_of(m.title) == key).size()


## The realm waits half a year for a king who gets nowhere, and he is told twice.
func test_lost_when_the_realm_waits_no_longer() -> void:
	var told := "letter.title.revolt_drags_on"
	for step: Array in [[89, 0], [1, 1], [1, 1], [58, 1], [1, 2], [29, 2]]:
		__pass(step[0])
		assert_eq([__judged()[0], __letters(told)], ["", step[1]], "day %d" % (s.absolute_day() - s.revolt.day))
	__pass(1)
	assert_eq(__judged(), [Revolt.LOST, "revolt.reason.out_of_patience"])


## A chief town he holds gives him as long again from the day he took it, and only while he holds it.
func test_a_town_taken_buys_time() -> void:
	var town: String = __chief_towns().filter(func(t: String) -> bool: return t != s.revolt.seat)[0]
	__pass(100)
	__hold(town, ours)
	assert_eq(RevoltClock.days_left(repo, s), 180)
	__pass(100)
	assert_eq(__judged()[0], "")
	assert_eq(RevoltClock.days_left(repo, s), 80)
	s.occupations.erase(town)
	assert_eq(__judged(), [Revolt.LOST, "revolt.reason.out_of_patience"])


func test_a_house_that_comes_home_buys_time() -> void:
	__pass(100)
	var family: String = s.revolt.houses[-1]
	for who in s.factions[PARTY].member_ids():
		if (s.characters[who] as Character).family_name == family:
			s.factions[PARTY].members.erase(who)
	assert_eq(__judged()[0], "")
	assert_false(family in s.revolt.houses)
	assert_eq(RevoltClock.days_left(repo, s), 180)
	__pass(100)
	assert_eq(__judged()[0], "", "two hundred days after they rose")


## Each lord who rose goes less far for a field their host lost; the Duke, who has no house in arms, as before.
## A storm that a town threw back is no such field.
func test_a_lost_field_costs_the_lords_heart() -> void:
	var f := s.factions[PARTY]
	var before := {}
	for who in f.member_ids():
		before[who] = f.members[who].commitment
	var rose := before.keys().filter(func(who: String) -> bool:
		return (s.characters[who] as Character).family_name in s.revolt.houses)
	assert_between(rose.size(), 1, before.size() - 1)
	__lose_a_battle(repo.capital_of(ours).code, "att")
	assert_true(Revolts.is_beaten(s))
	assert_eq(__fallen(before), [], "the walls did that, not the king")
	__lose_a_battle("", "att")
	assert_eq(__fallen(before), rose.map(func(who: String) -> Array: return [who, -12]))
	__lose_a_battle(s.revolt.seat, "def")
	assert_eq(__fallen(before), rose.map(func(who: String) -> Array: return [who, -24]), "a town of their own")


## All the rebels' columns rout out of a battle at `town`, in which they were `side`.
func __lose_a_battle(town: String, side: String) -> void:
	var other := "def" if side == "att" else "att"
	var mine: String = s.regiments.keys().filter(func(c: String) -> bool: return Units.can_fight(repo, s, c))[0]
	var left := HostMind.columns_of(s, s.revolt.host).map(func(c: String) -> Dictionary: return {"code": c, "side": side, "why": "rout"})
	WarBeats.settle_day(repo, s, [{"kind": "end", "battle_id": 1, "winner": other, "rounds": 3, "town": town,
		side: [], other: [mine], "place_x_m": 0, "place_y_m": 0, "left": left}])


## Who goes less far than `before`, and by how much.
func __fallen(before: Dictionary) -> Array:
	return before.keys().map(func(who: String) -> Array:
		return [who, s.factions[PARTY].members[who].commitment - int(before[who])]).filter(func(e: Array) -> bool: return e[1] != 0)


func test_a_letter_tells_of_the_end() -> void:
	for verdict: String in [Revolt.WON, Revolt.LOST, Revolt.TERMS]:
		var before := s.missives.size()
		s.revolt.verdict = ""
		Revolts.end(repo, s, verdict, Msg.make("revolt.reason.no_army"))
		assert_eq(s.missives.size(), before + 1, verdict)
		var letter: Missive = s.missives[-1]
		assert_eq([letter.title["key"], letter.facts[0].text["key"]], ["letter.title.revolt_over", "letter.text.revolt_" + verdict])


## The town of a province that is the crown's again is no conquest any longer, though his men still stand in it.
func test_the_crowns_occupation_ends_with_the_war() -> void:
	var town := s.revolt.seat
	var code: String = s.regiments.keys().filter(func(c: String) -> bool: return Units.can_fight(repo, s, c) and not Units.is_naval(repo, c, s))[0]
	Play.place(repo, s, code, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	__hold(town, ours)
	HostSieges.settle_day(repo, s, [])
	assert_true(s.occupations.has(town))
	Revolts.end(repo, s, Revolt.WON, "a test")
	HostSieges.settle_day(repo, s, [])
	assert_false(s.occupations.has(town))
	assert_eq(MapOwnership.town_holder(repo, s, town), ours)


## Whom a regiment that comes home holds of the crown's, and whom the crown holds of it, go free; the war's end does
## not leave a man the prisoner of his own side.
func test_prisoners_of_each_other_go_free() -> void:
	var theirs_one := HostMind.columns_of(s, s.revolt.host)[0]
	var our_one: String = s.regiments.keys().filter(func(c: String) -> bool:
		return Units.can_fight(repo, s, c) and not Units.is_naval(repo, c, s) and ArmySystem.fit_count(repo, s, c) > 100)[0]
	__take(our_one, theirs_one)
	__take(theirs_one, our_one)
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])
	assert_true(PrisonerSystem.held_counts(s, our_one).commoners > 0 and PrisonerSystem.held_counts(s, theirs_one).commoners > 0)
	Revolts.end(repo, s, Revolt.WON, "a test")
	Revolts.step_day(repo, s)
	assert_true(s.regiments.has(theirs_one))
	for code: String in [our_one, theirs_one]:
		assert_eq(PrisonerSystem.held_counts(s, code).commoners, 0, code)
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])


## `holder` takes five commoners of `code`.
func __take(code: String, holder: String) -> void:
	var from: String = UnitRoster.cohort_ids_of(s, code).filter(func(id: String) -> bool:
		return s.military_cohorts[id].fit > 5 and s.military_cohorts[id].identity != "noble")[0]
	assert_true(PrisonerSystem.capture(repo, s, PrisonerSystem.Capture.new("a test:" + code, 0, {holder: 1},
		[MenMove.OfCohort.new(from, "fit", "captured_current", 5)], "a test")).is_ok())


func test_the_king_knows_the_towns_that_were_his() -> void:
	for town: String in __towns(theirs):
		assert_true(ArmyTasks.known_town(repo, s, town), town)


func test_what_the_story_can_ask() -> void:
	var asked := {"revolt=half_brother:open": true, "revolt=half_brother:open:1": false, "revolt=half_brother:won": false,
		"revolt=nobody:open": false, "faction_in=half_brother:" + CORINA: true, "faction_in=half_brother:char_princess": false,
		"at_court=" + CORINA: false, "at_court=char_princess": true, "king_with_army": false}
	for clause: String in asked:
		assert_eq(TriggerDsl.evaluate(clause, s, repo), asked[clause], clause)
	s.factions[PARTY].members[CORINA].hidden = true
	assert_false(TriggerDsl.evaluate("faction_in=half_brother:" + CORINA, s, repo), "nobody has seen her in it")
	King.edit_of(s).halt(King.FOLLOWING)
	assert_true(TriggerDsl.evaluate("king_with_army", s, repo))
	__pass(30)
	assert_true(TriggerDsl.evaluate("revolt=half_brother:open:1", s, repo))
	Revolts.end(repo, s, Revolt.TERMS, "a test")
	assert_true(TriggerDsl.evaluate("revolt=half_brother:terms&!revolt=half_brother:open", s, repo))
	assert_false(TriggerDsl.evaluate("revolt=half_brother:terms:1", s, repo), "counted from its end")


func test_what_the_story_can_do() -> void:
	var day := s.revolt.day
	var muster := s.ai_hosts[s.revolt.host].think_day
	assert_eq(EventEffects.apply("faction_depose:half_brother:he won", s, repo), [] as Array[Effect], "not while it is fought")
	EventEffects.apply("revolt_start:3", s, repo)
	assert_eq([s.revolt.day, s.ai_hosts[s.revolt.host].think_day], [day - 3, muster - 3])
	EventEffects.apply("revolt_end:lost:he signed", s, repo)
	assert_eq([s.revolt.verdict, s.revolt.reason], [Revolt.LOST, "he signed"])
	assert_eq(EventEffects.apply("revolt_end:won:too late", s, repo), [] as Array[Effect])
	FactionCourse.settle_month(repo, s)
	assert_eq(s.factions[PARTY].stage, FactionCourse.OPEN_REVOLT, "it has won, and does not fall back")
	EventEffects.apply("faction_depose:half_brother:he won", s, repo)
	assert_eq(s.factions[PARTY].stage, "deposition")
	assert_true(TriggerDsl.evaluate("faction>=half_brother:deposition", s, repo))
	FactionCourse.settle_month(repo, s)
	assert_eq(s.factions[PARTY].stage, "deposition")
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])


func test_the_story_opens_it() -> void:
	s = SuiteData.campaign(repo, 7)
	assert_eq(EventEffects.apply("revolt_open:half_brother", s, repo), [] as Array[Effect], "nobody is in arms")
	FactionSystem.found(repo, s, PARTY, "conspiracy", 70, [CORINA])
	assert_eq(EventEffects.apply("revolt_open:half_brother", s, repo).size(), 1)
	assert_true(s.revolt.is_open())
