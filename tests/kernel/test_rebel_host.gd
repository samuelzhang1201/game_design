extends GutTest
## The rebels' host (GameState.revolt, EnemyMuster; COUNCIL_SYSTEM.md, "Open revolt"): it gathers at its
## seat, makes war with the raiders' own rules, comes home, takes heart and comes again; and what it is
## spared of a raider's.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const StateRules := preload("res://tools/state_rules.gd")

const PARTY := "half_brother"

var repo: DataRepository
var s: GameState
var host := ""
var doctrine: AiDoctrine


func before_each() -> void:
	repo = SuiteData.repo()
	host = repo.resolve_realm("rebel_realm")
	doctrine = repo.ai_doctrines[RaidHost.ROLE_REBEL]
	s = SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 1
	s.metrics["peasant_contentment"] = 30.0
	FactionSystem.found(repo, s, PARTY, "conspiracy", 70, ["char_lady_corina", "char_lord_edgar"])
	assert_true(Revolts.open(repo, s, PARTY))


func __pass(days: int) -> void:
	s.day += days
	while s.day > Calendar.DAYS_PER_TICK:
		s.day -= Calendar.DAYS_PER_TICK
		s.tick += 1


func __mode() -> String:
	return s.ai_hosts[host].mode


func __place_all(at: Vector2i, order: String) -> void:
	for code in HostMind.columns_of(s, host):
		Play.place(repo, s, code, at, order)


func __set_heart(morale: int) -> void:
	for code in HostMind.columns_of(s, host):
		Regiment.edit_of(s, code).morale = morale


## The crown's regiments far from the rebels, so no battle holds them.
func __clear_the_field() -> void:
	for code: String in s.regiments.keys():
		Play.place(repo, s, code, Play.town_m(repo, TownStores.depot(repo, s)), ArmySystem.ORDER_STANDBY)


## The rebels hold `town`, taken by the siege's own rule.
func __take_a_town() -> String:
	__clear_the_field()
	var town := ""
	for code: String in repo.burgs:
		if SiegeSystem.target_held(repo, s, HostMind.KIND_TOWN, code) and code != TownStores.depot(repo, s) \
				and SiegeSystem.garrison_fit(repo, s, code) == 0:
			town = code
			break
	__place_all(Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	s.ai_hosts[host].mode = HostMind.MODE_SIEGE
	s.ai_hosts[host].aim(HostMind.KIND_TOWN, town)
	EnemyHostMarch.ensure_deployments(repo, s)
	SiegeOpening.ensure_for(repo, s, host)
	HostSieges.settle_day(repo, s, Play.storm_won(repo, s, town))
	assert_eq(__mode(), HostMind.MODE_HOLD, "the town is taken")
	return town


func test_it_gathers_at_its_seat_and_sets_out() -> void:
	__clear_the_field()
	var row := HostMind.row_of(repo, s, host)
	assert_eq([row.role, row.appear_day], [RaidHost.ROLE_REBEL, s.absolute_day()])
	assert_eq(HostMind.home_m(repo, s, host), Play.town_m(repo, s.revolt.seat))
	__pass(doctrine.muster_days - 1)
	EnemyAi.step_day(repo, s)
	assert_eq(__mode(), HostMind.MODE_ASSEMBLE)
	for code in HostMind.columns_of(s, host):
		var column := s.foes[code]
		assert_true(column.order == ArmySystem.ORDER_MARCH or MapCoords.within_m(column.at(), HostMind.home_m(repo, s, host),
			int(repo.bal("army_spread_reach_m"))), "%s is there or on its way" % code)
	__pass(1)
	assert_eq(EnemyAi.step_day(repo, s).filter(func(e: Dictionary) -> bool: return e["type"] == "host_advance").size(), 1)
	assert_eq(__mode(), HostMind.MODE_ADVANCE)
	EnemyAi.think_day(repo, s)
	assert_eq(s.ai_hosts[host].target_kind, HostMind.KIND_TOWN)
	assert_true(SiegeSystem.target_held(repo, s, HostMind.KIND_TOWN, s.ai_hosts[host].target_id), "a town of the crown's")


## Beaten, it goes home, stays there until it has heart, and comes again with full stores and a clean slate.
func test_a_beaten_host_comes_again() -> void:
	__clear_the_field()
	s.ai_hosts[host].enter(HostMind.MODE_ADVANCE, true)
	s.ai_hosts[host].lost_field(s.absolute_day())
	__set_heart(doctrine.muster_morale - 20)
	for code in HostMind.columns_of(s, host):
		Regiment.edit_of(s, code).supplies = 0
	EnemyAi.step_day(repo, s)
	assert_eq(__mode(), HostMind.MODE_RETREAT)
	EnemyAi.step_day(repo, s)
	assert_eq(__mode(), HostMind.MODE_RETREAT, "still on its way")
	__place_all(HostMind.home_m(repo, s, host), ArmySystem.ORDER_STANDBY)
	EnemyAi.step_day(repo, s)
	assert_eq(__mode(), HostMind.MODE_ASSEMBLE)
	assert_gt(ArmyStores.least_days(repo, s, host), int(repo.bal("ai_retreat_supply_days")), "its own land fills its stores")
	for i in 60:
		__pass(1)
		EnemyAi.step_day(repo, s)
		if __mode() != HostMind.MODE_ASSEMBLE:
			assert_eq(i + 1, 20 / int(repo.bal("muster_morale_day")), "longer than its muster, for want of heart")
			break
	assert_eq(__mode(), HostMind.MODE_ADVANCE)
	assert_eq(s.ai_hosts[host].field_lost_day, -1)
	EnemyAi.step_day(repo, s)
	assert_eq(__mode(), HostMind.MODE_ADVANCE, "the old defeat does not turn it home")


func test_its_own_land_feeds_it_and_no_other() -> void:
	__clear_the_field()
	var code := HostMind.columns_of(s, host)[0]
	assert_true(EnemyMuster.fed_by_the_land(repo, s, host, code) == (MapOwnership.owner_of(repo, s,
		ArmyTerrain.province_of(repo, s, Units.row(repo, code, s))) == host))
	for at: Array in [[HostMind.home_m(repo, s, host), true], [Play.town_m(repo, TownStores.depot(repo, s)), false]]:
		Play.place(repo, s, code, at[0], ArmySystem.ORDER_STANDBY)
		var before := s.foes[code].supplies
		s.day = 30
		HostMind.edit_of(s, host).owe_meal(s.absolute_day())
		HostMind.edit_of(s, host).ate(-1)
		EnemyHostMarch.eat_day(repo, s)
		assert_eq(s.foes[code].supplies == before, at[1])


## A town it takes is its first house's; the garrison it leaves is its own, and is part of it again at home.
func test_a_town_and_its_garrison() -> void:
	var town := __take_a_town()
	assert_eq([s.occupations[town].occupier, s.occupations[town].house], [host, s.revolt.houses[0]])
	assert_eq(s.town_losses.size(), 1)
	assert_false(s.event_state.scheduled.any(func(b: Variant) -> bool: return b.event_id == DefeatSystem.EVENT_ID),
		"no scene about the raider realm")
	var all := HostMind.columns_of(s, host)
	repo.balance["ai_target_reach_km"] = 1000.0
	__pass(doctrine.hold_days)
	EnemyAi.think_day(repo, s)
	var garrison := EnemyGarrison.key_of(host, town)
	assert_true(s.ai_hosts.has(garrison), "it goes on and leaves a garrison")
	assert_eq(HostMind.columns_of(s, host), all)
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])
	HostMind.edit_of(s, garrison).enter(HostMind.MODE_RETREAT, true)
	for code: String in HostMind.regiments_of(s, garrison):
		Play.place(repo, s, code, HostMind.home_m(repo, s, host), ArmySystem.ORDER_STANDBY)
	EnemyAi.step_day(repo, s)
	assert_false(s.ai_hosts.has(garrison))
	assert_eq(HostMind.regiments_of(s, host), all as Array)


## Won: the town is the crown's again, the men are its own, and no host is left.
func test_the_end_takes_the_host_off_the_map() -> void:
	var town := __take_a_town()
	Revolts.end(repo, s, Revolt.WON, "a test")
	HostSieges.settle_day(repo, s, [])
	assert_false(s.occupations.has(town))
	Revolts.step_day(repo, s)
	assert_eq(HostMind.columns_of(s, host), [] as Array[String])
	assert_false(s.ai_hosts.has(host))
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])


## The loyal who camped beside them march out, and nobody fights over a camp both shared that morning.
func test_the_loyal_part_from_them_in_peace() -> void:
	var parted := s.regiments.keys().filter(func(code: String) -> bool: return s.regiments[code].tie.let_go_until >= 0)
	assert_false(parted.is_empty())
	for code: String in parted:
		assert_eq(s.regiments[code].tie.let_go_until, s.absolute_day() + int(repo.bal("revolt_parting_days")))
		assert_eq(s.regiments[code].order, ArmySystem.ORDER_MARCH, code)
	var told: Array = s.missives.filter(func(m: Missive) -> bool: return m.title["key"] == "letter.title.faction")
	var fact: Array = told[-1].facts.filter(func(f: Missive.Fact) -> bool: return f.key == "beside_parted")
	assert_eq(fact.size(), 1, "the news of the rising says who stood beside them")
	var named: Array = fact[0].text["params"]["items"].map(func(m: Dictionary) -> String: return m["params"]["regiment"])
	parted.sort()
	assert_eq(named, parted)
	BattleContacts.detect_contacts(repo, s)
	assert_eq(s.battles.size(), 0)


## A rising in the very week does not hush up the rumour of a wave from over the border, and nobody rides
## out to talk between the lines.
func test_what_is_only_for_raiders() -> void:
	var foray := HostMind.row_of(repo, s, Play.host(repo, RaidHost.ROLE_RAIDER))
	__pass(foray.appear_day - int(repo.bal("raid_rumour_lead_days")) - s.absolute_day())
	Revolt.edit_of(s).day = s.absolute_day()
	assert_eq(Sight.rumoured_host(repo, s), foray.host_code)
	for role: String in repo.ai_doctrines:
		assert_eq(repo.ai_doctrines[role].comes_again < 0, role == RaidHost.ROLE_REBEL, role)
	var battle := Battle.new()
	var theirs := HostMind.columns_of(s, host)[0]
	battle.att.units.assign([s.regiments.keys()[0]])
	battle.def.units.assign([theirs])
	assert_eq(BattleEnvoys.bound_hosts(repo, s, battle), [] as Array[String])


## Every line told of the rebels' host has its words, and none of them names the raider realm.
func test_the_letters_name_the_rebels() -> void:
	assert_eq(SiegeSystem.host_label(repo, s, host)["key"], "siege.host_rebels")
	var ghost := Sighting.new()
	ghost.kind = Sighting.KIND_HOST
	ghost.code = host
	assert_eq(Sight.label_of(repo, s, ghost)["key"], "sighting.host_rebels")
	var events: Array = []
	for mode: String in ["ADVANCE", "DEPLOYING", "SIEGE", "RETREAT", "WITHDRAW"]:
		events.append({"type": "host_advance" if mode == "ADVANCE" else "host_mode", "host": host, "mode": mode})
	var letter := MissiveWriter.host_news(repo, s, events)
	assert_eq(letter.facts.size(), events.size())
	for locale: String in ["en", "zh"]:
		var table: Translation = load("res://locale/%s.po" % locale)
		for fact: Missive.Said in letter.facts:
			assert_string_ends_with(fact.text["key"], "_rebels")
			assert_ne(String(table.get_message(fact.text["key"])), "", fact.text["key"])
		for key: String in table.get_message_list():
			if key.ends_with("_rebels"):
				assert_false("{raider_realm}" in String(table.get_message(key)), key)
				assert_ne(String(table.get_message(key.trim_suffix("_rebels"))), "", key)
