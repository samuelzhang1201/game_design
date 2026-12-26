extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## When a town can be stormed, and when a host storms it (SiegeStorm.possible, wanted): the men at
## the ladders make them (SiegeTactics.make_ladders), walls are stormed by ladders or a breach and
## an open town at any time, a storm thrown back loses the ladders, and a host waits for its days of
## rest and its odds, but not before a starving town.

const OPEN: Array[String] = []
const WALLS: Array[String] = ["walls"]

var repo: DataRepository
var s: GameState
var host := ""
var guard := ""
var town := ""


func before_each() -> void:
	repo = Play.open_on_invasion(SuiteData.repo())


## The main host sits before a crown town of `features` that one regiment holds, fed; its columns
## stand at the town. Returns the siege's id.
func _besiege(features: Array[String]) -> String:
	s = SuiteData.campaign(repo, 7)
	repo = SuiteData.open_country(repo)
	host = Play.host(repo, "main")
	var depot := TownStores.depot(repo, s)
	for c: String in Play.land_regiments(repo):
		town = ArmySeats.seated_in(repo, s, c)
		guard = c
		if town != "" and town != depot:
			break
	repo.burgs[town].features.assign(features)
	for c: String in s.regiments.keys():
		if c != guard:
			Play.place(repo, s, c, Play.town_m(repo, depot), ArmySystem.ORDER_STANDBY)
	Play.place(repo, s, guard, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	Regiment.edit_of(s, guard).stance = "hold"
	for c: String in HostMind.regiments_of(s, host):
		Play.place(repo, s, c, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	var mind: HostMind = s.ai_hosts[host]
	mind.mode = HostMind.MODE_SIEGE
	mind.target_kind = HostMind.KIND_TOWN
	mind.target_id = town
	EnemyHostMarch.ensure_deployments(repo, s)
	TownStores.add(s, town, "crown", 100000)
	TownStores.sync_metrics(repo, s)
	SiegeOpening.ensure_for(repo, s, host)
	return Siege.of_town(s, town)


## Every doctrine puts its men to `shares` alone, storms at odds `odds` and waits `rest` days.
func _doctrine(shares: Dictionary, odds: int, rest: int) -> void:
	for role: String in repo.ai_doctrines:
		for tactic: String in AiDoctrine.SIEGE_TACTICS:
			repo.ai_doctrines[role].siege_shares[tactic] = int(shares.get(tactic, 0))
		repo.ai_doctrines[role].storm_odds_permille = odds
	Play.storm_rest(repo, rest)


func _kinds(id: String) -> Array:
	return s.sieges[id].history.map(func(line: Siege.Line) -> String: return line.kind)


func test_the_work_is_data() -> void:
	assert_eq(repo.siege_tactics["town"].ladder_man_days, 0, "an open town needs no ladders")
	assert_gt(repo.siege_tactics["walls"].ladder_man_days, 0)
	assert_gt(repo.siege_tactics["citadel"].ladder_man_days, repo.siege_tactics["walls"].ladder_man_days, "a citadel's take longer")


func test_the_men_at_the_ladders_make_them() -> void:
	_doctrine({"ladders": 1000}, 1001, 0)
	var id := _besiege(WALLS)
	SiegeTactics.day(repo, s, id)
	var men := SiegeTactics.men_for(repo, s, id, "ladders")
	assert_gt(men, 0)
	repo.siege_tactics["walls"].ladder_man_days = 2 * men + 1   # the third day finishes them
	for day: int in 2:
		SiegeTactics.make_ladders(repo, s, id)
		assert_eq(s.sieges[id].ladders, men * (day + 1), "a day's work a man")
		assert_false(SiegeStorm.possible(repo, s, s.sieges[id]), "not on day %d" % (day + 1))
	SiegeTactics.make_ladders(repo, s, id)
	assert_eq(s.sieges[id].ladders, 2 * men + 1, "and no more than they take")
	assert_true(SiegeStorm.possible(repo, s, s.sieges[id]))
	SiegeTactics.make_ladders(repo, s, id)
	assert_eq(_kinds(id), ["ladders_ready"], "told once")


func test_what_can_be_stormed() -> void:
	var id := _besiege(WALLS)
	assert_false(SiegeStorm.possible(repo, s, s.sieges[id]), "whole walls and no ladders")
	Siege.edit_of(s, id).bombarded(0, 0, 0, 100, true)
	assert_true(SiegeStorm.possible(repo, s, s.sieges[id]), "a breach")
	assert_true(SiegeStorm.possible(repo, s, s.sieges[_besiege(OPEN)]), "an open town at any time")


func test_a_host_without_ladders_never_storms_walls() -> void:
	_doctrine({"blockade": 1000}, 0, 1)
	var id := _besiege(WALLS)
	for _day: int in 4:
		HostSieges.settle_day(repo, s, [])
		assert_false(s.sieges[id].assault, "it waits before the walls")


func test_a_host_waits_for_its_odds_and_its_rest() -> void:
	_doctrine({"blockade": 1000}, 0, 2)
	var id := _besiege(OPEN)
	var odds := SiegeStorm.odds(repo, s, id)
	assert_between(odds, 1, 1000)
	assert_false(SiegeStorm.wanted(repo, s, id), "it has only sat down")
	var rec := Siege.edit_of(s, id)
	rec.count_day()
	rec.count_day()
	var doctrine := HostMind.doctrine_of(repo, s, host)
	doctrine.storm_odds_permille = odds
	assert_true(SiegeStorm.wanted(repo, s, id), "rested, at just its odds")
	doctrine.storm_odds_permille = odds + 1
	assert_false(SiegeStorm.wanted(repo, s, id), "not below them")


func test_a_starving_town_is_stormed_at_any_odds() -> void:
	_doctrine({"blockade": 1000}, 1001, 99)
	var id := _besiege(OPEN)
	assert_false(SiegeStorm.wanted(repo, s, id))
	s.town_stock.erase(town)
	Regiment.edit_of(s, guard).supplies = 0
	assert_true(SiegeSystem.starving(repo, s, town))
	assert_true(SiegeStorm.wanted(repo, s, id))


func test_the_odds_count_the_works_as_they_stand() -> void:
	var id := _besiege(WALLS)
	var whole := SiegeStorm.odds(repo, s, id)
	Siege.edit_of(s, id).bombarded(0, 0, 0, 500, false)
	var worn := SiegeStorm.odds(repo, s, id)
	Siege.edit_of(s, id).bombarded(0, 0, 0, 100, true)
	assert_gt(worn, whole, "battered walls are worth less")
	assert_gt(SiegeStorm.odds(repo, s, id), worn, "a breach leaves none")


func test_a_storm_thrown_back_loses_the_ladders() -> void:
	SuiteData.only_tier(repo, "attacker_routed")
	_doctrine({"blockade": 1000}, 1001, 99)
	var id := _besiege(WALLS)
	Siege.edit_of(s, id).set_ladders(repo.siege_tactics["walls"].ladder_man_days)
	Siege.edit_of(s, id).bombarded(1, 0, 0, 600, false)
	Siege.edit_of(s, id).arm_assault(true)
	for _day: int in 10:
		if s.sieges[id].ladders == 0:
			break
		HostSieges.settle_day(repo, s, BattleDay.settle_day(repo, s))
		s.day += 1
	var rec: Siege = s.sieges[id]
	assert_eq(rec.ladders, 0, "thrown down")
	assert_true("ladders_lost" in _kinds(id))
	assert_lte(rec.quiet_days, 1, "and the host rests anew")
	assert_eq([rec.engines_built, rec.breach], [1, false], "the engines stay")
	assert_gte(rec.integrity, 600, "and what they broke")


func test_a_save_keeps_the_ladders() -> void:
	var id := _besiege(WALLS)
	Siege.edit_of(s, id).set_ladders(321)
	Siege.edit_of(s, id).count_day()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq([back.sieges[id].ladders, back.sieges[id].quiet_days], [321, 1])
	assert_eq(back.to_dict(), s.to_dict())
	var old: Dictionary = s.sieges[id].to_dict()
	old.erase("ladders")
	old.erase("quiet_days")
	assert_eq([Siege.from_dict(old).ladders, Siege.from_dict(old).quiet_days], [0, 0], "an older save has neither")
	assert_eq(Siege.from_dict(old).to_dict(), old, "and is saved as it came")
