extends GutTest
## Revolts: a faction takes up arms (COUNCIL_SYSTEM.md, "Open revolt"): which houses, land, regiments and
## people go over, who comes home before the end, and what the end leaves.

const RunDir := preload("res://tests/run_dir.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const StateRules := preload("res://tools/state_rules.gd")

const PARTY := "half_brother"
const DUKE := "char_duke_tomas"
const CORINA := "char_lady_corina"
const EDGAR := "char_lord_edgar"
const QUEEN := "char_queen"
const NORA := "char_princess"
const AYMER := "char_aymer"
const HALE := "char_captain_hale"
const ASHVALE := "Ashvale"
const HARROW := "Harrow"

var data: DataRepository
var s: GameState
var ours := ""
var theirs := ""


func before_all() -> void:
	data = SuiteData.repo()
	ours = data.resolve_realm("player_realm")
	theirs = data.resolve_realm("rebel_realm")


func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	s.metrics["peasant_contentment"] = 50.0


## The party with `members` at 70 and the Duke, who has no land of his own.
func __party(members: Array = [CORINA, EDGAR]) -> Faction:
	FactionSystem.found(data, s, PARTY, "conspiracy", 70, members)
	return s.factions[PARTY]


func __rise(members: Array = [CORINA, EDGAR]) -> void:
	__party(members)
	assert_true(Revolts.open(data, s, PARTY))
	assert_eq(StateRules.broken(data, s, false), [] as Array[String])


func __lands(family: String) -> Array:
	return HouseContract.provinces_of(data, s, family)


func __men(codes: Array) -> int:
	return codes.reduce(func(sum: int, code: String) -> int: return sum + ArmySystem.living_count(data, s, code), 0)


func __rebels() -> Array:
	return s.foes.keys().filter(func(code: String) -> bool: return s.foes[code].host == theirs)


func __day() -> void:
	s.day += 1
	Revolts.step_day(data, s)


func test_a_house_with_an_open_member_goes_over_with_its_land() -> void:
	var lands := {ASHVALE: __lands(ASHVALE), HARROW: __lands(HARROW)}
	__rise()
	assert_eq(s.revolt.houses, [ASHVALE, HARROW] as Array[String], "as committed as each other, so by name")
	for family: String in lands:
		assert_false(lands[family].is_empty())
		for province: String in lands[family]:
			assert_eq(MapOwnership.owner_of(data, s, province), theirs, province)
			assert_eq(ChangeLog.last(s.territory_log, province).reason, Msg.make("territory.reason.rose", {"house": family}))
	assert_eq(HouseContract.houses(data, s).filter(func(h: String) -> bool: return h in [ASHVALE, HARROW]), [])
	assert_eq(s.revolt.seat, data.provinces[lands[ASHVALE][0]].capital_burg)
	assert_eq(s.revolt.day, s.absolute_day())
	assert_eq(s.factions[PARTY].stage, "open_revolt")


func test_the_most_committed_house_has_the_seat() -> void:
	__party()
	FactionSystem.commit(s, PARTY, EDGAR, 10, "sure of it")
	Revolts.open(data, s, PARTY)
	assert_eq(s.revolt.houses, [HARROW, ASHVALE] as Array[String])
	assert_eq(data.burgs[s.revolt.seat].province_code, HouseContract.provinces_of(data, SuiteData.campaign(data, 7), HARROW)[0])
	FactionSystem.leave(data, s, PARTY, EDGAR, "he had enough")
	__day()
	assert_eq(data.burgs[s.revolt.seat].province_code, HouseContract.provinces_of(data, SuiteData.campaign(data, 7), ASHVALE)[0], "the next house's town")


func test_a_party_without_land_cannot_rise() -> void:
	var before := s.fingerprints()
	assert_false(Revolts.open(data, s, PARTY), "no party")
	assert_eq(s.fingerprints(), before)
	__party(["char_chancellor"])
	before = s.fingerprints()
	assert_false(Revolts.open(data, s, PARTY), "the Duke is of the crown's own house, and the Chancellor has no land")
	assert_eq(s.fingerprints(), before)
	assert_null(s.revolt)


func test_one_revolt_at_a_time() -> void:
	__rise()
	assert_false(Revolts.open(data, s, PARTY))


func test_a_hidden_member_comes_into_the_open_only_when_sure() -> void:
	__party([CORINA, "?" + QUEEN, "?" + EDGAR])
	FactionSystem.commit(s, PARTY, QUEEN, -15, "in two minds")
	Revolts.open(data, s, PARTY)
	var f := s.factions[PARTY]
	assert_false(f.members[EDGAR].hidden)
	assert_true(f.members[QUEEN].hidden, "at 55 she keeps still")
	assert_eq(s.revolt.houses, [ASHVALE, HARROW] as Array[String], "not Weighhouse")
	assert_true(FactionSystem.at_court(s, QUEEN))


## A share of the house's men, each regiment whole: within half a regiment of it.
func test_a_share_of_the_men_goes() -> void:
	var codes := HouseMen.regiments_of(data, s, ASHVALE)
	var all := __men(codes)
	__rise([CORINA])
	var went := codes.filter(func(code: String) -> bool: return s.foes.has(code))
	var biggest := codes.map(func(code: String) -> int: return ArmySystem.living_count(data, s, code)).max() as int
	assert_almost_eq(__men(went), all * 7 / 10, biggest / 2 + 1)
	assert_true(went.all(func(code: String) -> bool: return code in __rebels()), "all under the rebels' host")
	for code: String in went:
		assert_eq(Units.realm_of(data, code, s), theirs)
		assert_eq(s.foes[code].house_service.house, ASHVALE, "it knows whose it is")
		assert_eq(s.foes[code].order, ArmySystem.ORDER_STANDBY)
	for code: String in codes:
		if not code in went:
			assert_true(HouseMen.is_kings(data, s, code), "who stays obeys the king: " + code)


func test_what_moves_the_share() -> void:
	var code: String = HouseMen.regiments_of(data, s, ASHVALE)[0]
	var plain := Revolts.share_permille(data, s, code, 60)
	assert_eq(plain, 600)
	s.metrics["peasant_contentment"] = 0.0
	assert_eq(Revolts.share_permille(data, s, code, 60), 900)
	assert_eq(Revolts.share_permille(data, s, code, 90), 1000, "never more than all")
	s.metrics["peasant_contentment"] = 65.0
	assert_eq(Revolts.share_permille(data, s, code, 60), 510)
	s.metrics["peasant_contentment"] = 50.0
	for law: Array in [["obey_command", "on", -150], ["no_feuds", "on", -75], ["desertion_penalty", "hanging", -75],
			["desertion_penalty", "lenient", 75]]:
		var one := s.copy()
		LawsHeld.follow(one, LawsHeld.UNIT_PREFIX + code, law[0], LawVersion.new(law[1]))
		assert_eq(Revolts.share_permille(data, one, code, 60), 600 + int(law[2]), "%s %s" % [law[0], law[1]])


## Those at home go before those that serve the king; one he rides with never does.
func test_who_goes_first() -> void:
	var codes := HouseMen.regiments_of(data, s, ASHVALE)
	for code: String in codes.slice(0, 2):
		Regiment.edit_of(s, code).house_service.service = Regiment.Service.new(1)
	King.edit_of(s).follow_code = codes[2]
	s.metrics["peasant_contentment"] = 100.0   # 700 less 300
	__rise([CORINA])
	assert_false(s.foes.has(codes[2]), "the king is with it")
	var home := codes.slice(3)
	assert_true(home.any(func(code: String) -> bool: return s.foes.has(code)))
	if codes.slice(0, 2).any(func(code: String) -> bool: return s.foes.has(code)):
		assert_true(home.all(func(code: String) -> bool: return s.foes.has(code)), "all at home went before one that serves")


## Whoever asked who holds ground before they rose has the new sides after it, as a loaded game has.
func test_the_ground_knows_the_new_sides() -> void:
	var codes := HouseMen.regiments_of(data, s, ASHVALE)
	assert_eq(MarchGround.of(data, s).unit(codes[0]).realm, ours)
	s.metrics["peasant_contentment"] = 0.0
	__rise([CORINA])
	var ground := MarchGround.of(data, s)
	assert_eq(ground.unit(codes[0]).realm, theirs)
	assert_true(ground.enemies(codes[0], HouseMen.regiments_of(data, s, HARROW)[0]))


## Nothing of the crown's holds a regiment that went.
func test_it_lets_go_of_what_bound_it_to_the_crown() -> void:
	var codes := HouseMen.regiments_of(data, s, ASHVALE).slice(0, 3)
	for code: String in codes:
		var entry := Regiment.edit_of(s, code)
		entry.house_service.service = Regiment.Service.new(1)
		entry.order_id = 3
		entry.follow_foe = "nobody"
	ArmyRoute.set_march(data, s, codes[0], Units.row(data, codes[1], s).at_px())
	ArmyGroups.form(data, s, codes, "a test")
	s.metrics["peasant_contentment"] = 0.0
	__rise([CORINA])
	for code: String in codes:
		assert_true(s.foes.has(code) and not s.regiments.has(code), code)
		var entry := s.foes[code]
		assert_eq([entry.order_id, entry.follow_foe, entry.order, entry.camp_town], [-1, "", ArmySystem.ORDER_STANDBY, ""])
		assert_null(entry.house_service.service)
		assert_eq(entry.march.route_m, [])
		assert_eq(ArmyGroups.group_of(s, code), "")
		assert_false(s.supply_lines.has(code) or code in s.town_seat.values())


func test_the_rebels_leave_the_court_and_their_seats() -> void:
	__rise([CORINA, "char_chancellor"])
	for who: String in [DUKE, CORINA, "char_chancellor", AYMER]:
		assert_has(s.characters[who].flags, Character.WENT_OVER, who)
	assert_false("char_chancellor" in s.council.values())
	assert_true(s.factions[PARTY].members.has(CORINA))
	assert_false(s.factions[PARTY].members.has(AYMER), "he goes with his father and stands in nothing")


func test_the_dukes_son_stays_when_the_king_has_him() -> void:
	for how: String in ["hold:%s:his father's sake" % AYMER, "flag:aymer_kings"]:
		s = SuiteData.campaign(data, 7)
		EventEffects.apply(how, s, data)
		__rise()
		assert_true(FactionSystem.at_court(s, AYMER), how)


## An officer the story knows goes home from a regiment that rises without him; a rebel keeps his command.
func test_the_officers() -> void:
	var codes := HouseMen.regiments_of(data, s, ASHVALE)
	__rise([CORINA])
	for code: String in codes.filter(func(c: String) -> bool: return s.foes.has(c)):
		for id: String in UnitRoster.cohort_ids_of(s, code):
			var place := s.military_cohorts[id]
			if data.commissions.has(place.person_id) and data.commissions[place.person_id].story_cast and place.held() > 0:
				assert_true(s.factions[PARTY].members.has(place.person_id), place.person_id)
	for code in __rebels():
		var leader := UnitRoster.commander_of(s, code)
		if leader != "":
			assert_true(MilitaryCommanders.eligible_for_unit(data, s, code, leader), "%s leads %s" % [leader, code])


## The king gave Nora the west: its regiments go as far as she does, their provinces stay his.
func test_the_western_command_follows_nora() -> void:
	var west: Array = data.commands["western"]
	var beyond: Array = west.filter(func(p: String) -> bool: return not p in __lands(HARROW))
	assert_eq(beyond.size(), 1)
	var raised := func(state: GameState) -> Array: return state.army_roster.keys().filter(func(code: String) -> bool:
		return Units.province_of(data, code, state) == beyond[0] and state.foes.has(code) and state.foes[code].host == theirs)
	for hers: bool in [false, true]:
		s = SuiteData.campaign(data, 7)
		if hers:
			EventState.edit_of(s).flags.append("nora_west")
		__rise([CORINA, NORA])
		assert_eq(raised.call(s).is_empty(), not hers)
		assert_eq(MapOwnership.owner_of(data, s, beyond[0]), ours)


func test_a_nora_without_the_west_brings_the_regiment_she_led() -> void:
	var led: Array = s.regiments.keys().filter(func(code: String) -> bool: return UnitRoster.commander_of(s, code) == NORA)
	assert_eq(led.size(), 1)
	EventEffects.apply("faction_found:half_brother:conspiracy:70:%s" % CORINA, s, data)
	EventEffects.apply("go_over:%s:half_brother:70:she rode to the duke" % NORA, s, data)
	assert_true(Revolts.open(data, s, PARTY))
	assert_eq(s.foes.has(led[0]), not HouseMen.is_pinned(data, s, led[0]))
	var others := __rebels().filter(func(code: String) -> bool: return s.foes[code].house_service.house != ASHVALE)
	assert_true(others.all(func(code: String) -> bool: return code == led[0]))


## No month moves the stage of a party in arms, or draws anybody in, and it takes no offers.
func test_the_party_stands_while_the_war_lasts() -> void:
	__rise()
	var who := s.factions[PARTY].member_ids()
	s.factions[PARTY].heard["petition"] = 1
	for i in 3:
		s.tick += 1
		FactionCourse.settle_month(data, s)
	assert_eq(s.factions[PARTY].stage, "open_revolt")
	assert_eq(s.factions[PARTY].member_ids(), who)
	var label := data.factions[PARTY].label
	assert_eq(FactionOrders.negotiate_refusal(data, s, {"faction": label, "terms": "all"})["key"], "order.refused.faction_in_arms")
	assert_eq(FactionOrders.split_refusal(data, s, {"faction": label, "character": CORINA})["key"], "order.refused.faction_in_arms")


## A house whose last member leaves the party goes home with its land and what is left of its men.
func test_a_house_comes_home() -> void:
	var lands := __lands(HARROW)
	__rise()
	var his := __rebels().filter(func(code: String) -> bool: return s.foes[code].house_service.house == HARROW)
	assert_false(his.is_empty())
	FactionSystem.leave(data, s, PARTY, EDGAR, "he had enough")
	__day()
	assert_eq(s.revolt.houses, [ASHVALE] as Array[String])
	assert_true(s.revolt.is_open())
	for province: String in lands:
		assert_eq(MapOwnership.owner_of(data, s, province), ours)
		assert_eq(ChangeLog.last(s.territory_log, province).reason["key"], "territory.reason.came_home")
	for code: String in his:
		assert_true(s.regiments.has(code) and not s.foes.has(code), code)
		assert_eq(Units.realm_of(data, code, s), ours)
		assert_eq(HouseMen.house_of(data, s, code), HARROW)
	assert_true(FactionSystem.at_court(s, EDGAR))
	assert_eq(StateRules.broken(data, s, false), [] as Array[String])
	HouseLevies.settle_owners(data, s)
	assert_true(HouseMen.regiments_of(data, s, HARROW).size() > his.size(), "and those that stayed loyal are his again")


func test_the_last_house_home_ends_it() -> void:
	__rise([CORINA])
	FactionSystem.leave(data, s, PARTY, CORINA, "she had enough")
	__day()
	assert_eq([s.revolt.verdict, s.revolt.reason["key"]], [Revolt.WON, "revolt.reason.nobody_left"])
	assert_eq(__rebels(), [])
	assert_eq(StateRules.broken(data, s, false), [] as Array[String])


func test_what_each_end_leaves() -> void:
	for verdict: String in [Revolt.WON, Revolt.LOST, Revolt.TERMS]:
		s = SuiteData.campaign(data, 7)
		__rise()
		var count := __rebels().size()
		Revolts.end(data, s, verdict, "a test")
		__day()
		var kept := verdict == Revolt.LOST
		assert_eq(__rebels().size(), count if kept else 0, verdict)
		assert_eq(data.provinces.keys().any(func(p: String) -> bool: return MapOwnership.owner_of(data, s, p) == theirs), kept)
		assert_eq(StateRules.broken(data, s, false), [] as Array[String])


func test_a_dead_leader_ends_it() -> void:
	__rise()
	FactionSystem.end(data, s, PARTY, "nobody leads it")
	__day()
	assert_eq(s.revolt.reason["key"], "revolt.reason.leaderless")
	assert_eq(__rebels(), [])


## The save has the key only once there is a revolt, and reads back what it wrote. The kernel opens it.
func test_the_save() -> void:
	assert_false(s.to_dict().has("revolt"))
	assert_null(s.copy().revolt)
	__rise()
	var saved := s.to_dict()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	assert_eq(back.to_dict(), saved)
	assert_eq(back.revolt.houses, s.revolt.houses)
	var one := s.copy()
	assert_eq(one.fingerprints(), s.fingerprints())
	Revolts.end(data, one, Revolt.WON, "elsewhere")
	assert_true(s.revolt.is_open(), "a copy is its own")
	assert_ne(one.fingerprints()["revolt"], s.fingerprints()["revolt"])
	__opens(s)
	Revolts.end(data, s, Revolt.WON, "a test")
	__day()
	__opens(s)


## The kernel opens a save of `state`: its officers may lead what they lead.
func __opens(state: GameState) -> void:
	var path := RunDir.dir("revolts").path_join("reign.json")
	assert_true(SaveLoad.save_game(state, path))
	var kernel := Kernel.new(data)
	kernel.post(&"load_campaign", [path])
	kernel.step()
	assert_not_null(kernel.state, kernel.last_error_detail)
	if kernel.state != null:
		assert_eq(kernel.state.to_dict()["foes"], state.to_dict()["foes"])
	DirAccess.remove_absolute(path)


## The days and the month's end run on with a revolt in the land. Those of one camp who part ways fight there.
func test_a_month_with_a_revolt_in_it() -> void:
	__rise([CORINA, EDGAR, NORA])
	var engine := TickEngine.new(data)
	var month := s.tick
	for i in 32:
		var out := Play.day(engine, s, true)
		while out.status == "blocked" and out.decision["kind"] == "battle_event":   # as the commander would have it
			var token: String = out.decision["token"]
			engine.resolve_decision(s, token, BattleEvents.commander_choice(data, s, s.battle_events[token]))
			out = Play.day(engine, s, true)
		assert_eq(out.status, Progress.COMPLETE, "%s" % [out.decision])
		assert_eq(StateRules.broken(data, s), [] as Array[String], "day %d" % i)
	assert_eq(s.tick, month + 1)
	assert_true(s.revolt.is_open())
