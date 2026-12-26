extends GutTest
## What a raider host does when a column of it is attacked (EnemyAnswer): its commander calls the
## columns that can get there in time or draws off, the town he besieges or holds keeps its own,
## the called ones go back afterwards, and only a loss of a third of his men sends him home.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const APART_M := 4000

var repo: DataRepository
var s: GameState
var main: String
var columns: Array
var camp: Vector2i
var battle: Battle


func before_each() -> void:
	repo = SuiteData.with_standoff(SuiteData.open_country(Play.open_on_invasion(SuiteData.repo())))
	main = Play.host(repo, RaidHost.ROLE_MAIN)
	repo.ai_doctrines["main"].engage_odds_permille = 1
	repo.ai_doctrines["main"].garrison_permille = 250
	s = SuiteData.summoned(repo, SuiteData.campaign(repo, 7))
	s.tick = 1
	s.day = 5
	camp = HostMind.home_m(repo, s, main)
	Play.park_army(repo, s, camp)
	columns = ArmySystem.live_regiments(repo, s, main)
	for code: String in s.foes:
		Regiment.edit_of(s, code).supplies = 400000
		Regiment.edit_of(s, code).morale = 90


## The host at its camp; its first column `away_m` east of it, met there by one unit of the crown's.
func _attacked(away_m := 9000) -> void:
	for i: int in columns.size():
		Play.place(repo, s, columns[i], camp + Vector2i(i * 100, 0), ArmySystem.ORDER_STANDBY)
	var field := camp + Vector2i(away_m, 0)
	Play.place(repo, s, columns[0], field, ArmySystem.ORDER_STANDBY)
	var mine: String = Play.land_regiments(repo, 400)[0]
	Play.place(repo, s, mine, field + Vector2i(APART_M, 0), ArmySystem.ORDER_MARCH)
	Regiment.edit_of(s, mine).morale = 90
	assert_true(BattleContacts.start_battle(repo, s, mine, columns[0], "", []))
	battle = s.battles[0]


func _on_the_way() -> Array:
	return columns.filter(func(c: String) -> bool: return EnemyAnswer.on_its_way(s, c))


func _foes_side() -> String:
	return Battle.side_of(battle, columns[0])


func _besieging(mode: String) -> String:
	var town := String(TownStores.realm_towns(repo, s)[0])
	camp = Play.town_m(repo, town)
	s.ai_hosts[main].mode = mode
	s.ai_hosts[main].aim(HostMind.KIND_TOWN, town)
	return town


# --- the call ---

func test_the_columns_within_two_days_come_as_many_as_there_is_room_for() -> void:
	_attacked()
	var far: String = columns.back()
	Play.place(repo, s, far, camp - Vector2i(200000, 0), ArmySystem.ORDER_STANDBY)
	EnemyAi.step_day(repo, s)
	assert_eq(_on_the_way().size(), int(repo.bal("battle_max_units")) - 1, "one stands there already")
	assert_false(far in _on_the_way(), "too far off to come in time")
	assert_eq(s.ai_hosts[main].mode, HostMind.MODE_ASSEMBLE, "the host keeps its mode")


func test_nobody_far_off_is_counted_on() -> void:
	_attacked()
	for c: String in columns.slice(1):
		Play.place(repo, s, c, camp - Vector2i(200000, 0), ArmySystem.ORDER_STANDBY)
	EnemyAi.step_day(repo, s)
	assert_eq(_on_the_way(), [])
	var alone := BattleRounds.side_power(repo, s, [columns[0]], func(c: String) -> String: return BattleSystem.stance_of(s, c), true, battle.side("def" if _foes_side() == "att" else "att").units)
	assert_gt(alone, 0)
	assert_true(EnemyAnswer.takes_fight(repo, s, battle, _foes_side()), "the one column alone is weighed")


func test_a_column_that_breaks_is_replaced_the_next_day() -> void:
	_attacked()
	for c: String in columns.slice(1, 6):
		assert_true(BattleContacts.join(repo, s, battle.id, c, _foes_side()))
	EnemyAi.step_day(repo, s)
	assert_eq(_on_the_way(), [], "the side is full")
	Regiment.edit_of(s, columns[1]).tie.battle_retreat = true
	EnemyAi.step_day(repo, s)
	assert_eq(_on_the_way().size(), 1)


func test_the_called_join_the_fight() -> void:
	_attacked()
	var engine := TickEngine.new(repo)
	var most := 1
	for i: int in 6:
		Play.day(engine, s, true)
		for held: Battle in s.battles:
			most = maxi(most, (held.att.units + held.def.units).filter(func(c: String) -> bool: return c in columns).size())
	assert_gt(most, 2, "they came")


# --- drawing off ---

func test_he_draws_off_from_a_fight_he_would_not_take() -> void:
	repo.ai_doctrines["main"].engage_odds_permille = 1001
	_attacked()
	assert_eq(battle.side(_foes_side()).order.kind, "hold", "he does not attack at the contact")
	EnemyAi.step_day(repo, s)
	assert_eq(_on_the_way(), [], "he calls nobody")
	assert_eq(battle.side(_foes_side()).order.kind, "hold", "the envoys come first")
	battle.ground.joined_day = s.absolute_day()
	EnemyAi.step_day(repo, s)
	battle = s.battles[0]
	assert_eq(battle.side(_foes_side()).order.kind, "retreat")
	assert_eq(Msg.key_of(battle.side(_foes_side()).order.reason), "battle.reason.host_draws_off")


func test_he_attacks_once_the_odds_are_his() -> void:
	repo.ai_doctrines["main"].engage_odds_permille = 1001
	_attacked()
	repo.ai_doctrines["main"].engage_odds_permille = 1
	EnemyAi.step_day(repo, s)
	assert_eq(s.battles[0].side(_foes_side()).order.kind, "attack")


func test_a_storm_a_truce_and_the_way_home_are_not_asked_about() -> void:
	_attacked()
	for mode: String in [HostMind.MODE_TRUCE, HostMind.MODE_RETREAT, HostMind.MODE_WITHDRAW]:
		s.ai_hosts[main].mode = mode
		assert_true(EnemyAnswer.called(repo, s, main).is_empty(), mode)
	s.ai_hosts[main].mode = HostMind.MODE_SIEGE
	battle.town = String(TownStores.realm_towns(repo, s)[0])
	assert_true(EnemyAnswer.called(repo, s, main).is_empty(), "a storm")


func test_a_storm_is_weighed_with_the_whole_host() -> void:
	_attacked()
	for c: String in columns.slice(1):
		Play.place(repo, s, c, camp - Vector2i(200000, 0), ArmySystem.ORDER_STANDBY)
	var foes: Array = battle.side("def" if _foes_side() == "att" else "att").units
	var stance := func(c: String) -> String: return BattleSystem.stance_of(s, c)
	var odds := func(codes: Array) -> int: return BattleRounds.odds_permille(
		BattleRounds.side_power(repo, s, codes, stance, true, foes), BattleRounds.side_power(repo, s, foes, stance, false, codes))
	assert_gt(odds.call(columns), odds.call([columns[0]]))
	repo.ai_doctrines["main"].engage_odds_permille = odds.call(columns)
	assert_false(EnemyAnswer.takes_fight(repo, s, battle, _foes_side()), "in the open the one column is too few")
	battle.town = String(TownStores.realm_towns(repo, s)[0])
	assert_true(EnemyAnswer.takes_fight(repo, s, battle, _foes_side()))


# --- the town ---

func test_a_siege_goes_on_with_those_who_stay() -> void:
	var town := _besieging(HostMind.MODE_SIEGE)
	_attacked()
	for c: String in columns.slice(1):
		Regiment.edit_of(s, c).order = ArmySystem.ORDER_GARRISON
	repo.balance["battle_max_units"] = 99
	EnemyHostMarch.ensure_deployments(repo, s)
	EnemyAi.step_day(repo, s)
	var gone := _on_the_way()
	var men := func(codes: Array) -> int: return codes.reduce(func(n: int, c: String) -> int: return n + MilitaryRoster.fit(s, c), 0)
	var stay: Array = columns.slice(1).filter(func(c: String) -> bool: return not c in gone)
	assert_gt(gone.size(), 0)
	assert_true(men.call(stay) * 1000 >= men.call(columns) * 250, "the garrison's share stays")
	assert_eq(s.ai_hosts[main].mode, HostMind.MODE_SIEGE)
	EnemyAi.arrival_substep(repo, s)
	assert_eq(_on_the_way(), gone, "nobody called is halted at the town he leaves")
	for c: String in stay:
		assert_true(SiegeGround.deployed_at(repo, s, c, town), c)


# --- afterwards ---

func test_the_called_go_back_to_their_camp_or_town() -> void:
	for mode: String in [HostMind.MODE_ASSEMBLE, HostMind.MODE_HOLD]:
		before_each()
		if mode == HostMind.MODE_HOLD:
			_besieging(mode)
		_attacked()
		EnemyAi.step_day(repo, s)
		var gone := _on_the_way()
		assert_gt(gone.size(), 0, mode)
		Play.place(repo, s, gone[0], camp + Vector2i(40000, 0), ArmySystem.ORDER_GARRISON)
		s.battles.clear()
		EnemyAi.step_day(repo, s)
		for c: String in gone:
			assert_eq(Vector2i(s.foes[c].dest_x_m, s.foes[c].dest_y_m), camp, "%s: %s" % [mode, c])
		var stayed: String = columns.slice(1).filter(func(c: String) -> bool: return not c in gone)[0]
		assert_eq(s.foes[stayed].order, ArmySystem.ORDER_STANDBY, "one that never left stays put")


# --- beaten or not ---

func _lost(count: int) -> void:
	_attacked()
	for c: String in columns.slice(1, count):
		assert_true(BattleContacts.join(repo, s, battle.id, c, _foes_side()))
	battle.flight.routed_side = _foes_side()


func test_a_small_loss_does_not_send_the_host_home() -> void:
	_lost(1)
	assert_eq(EnemyAi.should_retreat(repo, s, main), "")
	EnemyAi.step_day(repo, s)
	assert_eq(s.ai_hosts[main].mode, HostMind.MODE_ASSEMBLE)


## A host that does not come again: the main one gathers there anew (test_host_comes_again.gd).
func test_a_third_of_its_men_beaten_sends_it_home_from_its_camp_at_once() -> void:
	repo.ai_doctrines[RaidHost.ROLE_MAIN].muster_days = 0
	repo.balance["battle_max_units"] = 99
	@warning_ignore("integer_division")
	_lost(columns.size() / 2 + 1)
	assert_eq(EnemyAi.should_retreat(repo, s, main), EnemyAi.BEATEN)
	var events := EnemyAi.step_day(repo, s)
	assert_eq(s.ai_hosts[main].mode, HostMind.MODE_RETREAT)
	assert_eq(events.filter(func(e: Dictionary) -> bool: return e.get("host", "") == main)[0]["why"], EnemyAi.BEATEN)


## They count as they came: men lost in the fight do not make the loss smaller.
func test_the_beaten_are_counted_as_they_came() -> void:
	_lost(1)
	var came := MilitaryRoster.fit(s, columns[0])
	var others := columns.slice(1).reduce(func(n: int, c: String) -> int: return n + MilitaryRoster.fit(s, c), 0) as int
	@warning_ignore("integer_division")
	repo.balance["host_beaten_permille"] = came * 1000 / (came + others)
	for id: String in UnitRoster.cohort_ids_of(s, columns[0]):
		s.military_cohorts[id].fit = 0
	assert_true(EnemyAnswer.beaten_by(repo, s, main, battle.id))
