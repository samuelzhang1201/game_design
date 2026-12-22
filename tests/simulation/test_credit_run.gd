extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Explicit opt-in: the crown's credit and its standing abroad over the
## campaign's first years (beria, seed 44; docs/design/ECONOMY_SYSTEM.md §12,
## stage 3), each day played on a Kernel by its advance_day command. Every
## write goes through the kernel's queue: orders by try_execute, a test's own
## arrangement by the fixture command (docs/architecture/KERNEL_INTERFACE.md
## §2.2, §2.5).

## The months a king who gives no order plays.
const IDLE_MONTHS := 36
## The day by which the foray has crossed: raid_raiders sets out on its
## appear_day 105 and its first men stand in the realm on day 112 (beria,
## seed 44).
const FORAY_BY_DAY := 120
## The month the tribute to the raider starts, its months, and the day by
## which every host of the second wave has set out (raid_reserve's appear_day
## is 598) and the main host has crossed.
const TRIBUTE_FROM := 16
const TRIBUTE_MONTHS := 6
const SECOND_WAVE_BY_DAY := 610
## The most the guilds' loan borrows, against the richest crown town's revenue.
const GUILD_GOLD := 2000
## The gold a house lends the crown against a manor.
const HOUSE_GOLD := 2000
## The purse the test gives that house: well above what it keeps back when it
## lends (house_lend_months).
const HOUSE_PURSE := 100000
## The month both loans are taken, the month the first is repaid, and the
## month the second falls due (loan_term_months after it is taken).
const BORROW_IN := 2
const REPAY_IN := 13
const DUE_IN := 14
## The month whose save the second run starts from, and the run's last month.
const SAVED_AT := 3
const LAST := 12

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.loaded()


func test_a_king_who_does_nothing_borrows_nothing_and_sees_no_plot_before_the_foray() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	var seeds := {}
	for kingdom: String in k.state.realms:
		seeds[kingdom] = Intel.stance_of(repo, null, kingdom)
	var crossed_on := -1
	while k.state.tick < IDLE_MONTHS:
		_day(k)
		var s := k.state
		assert_eq(s.loans, [], "day %d: no loan" % s.absolute_day())
		if crossed_on < 0 and s.realms.values().any(func(r: Dictionary) -> bool: return int(r["host_day"]) >= 0):
			crossed_on = s.absolute_day()
		if crossed_on < 0:
			assert_eq(_plots(s), 0, "day %d: no plot before the first crossing" % s.absolute_day())
	gut.p("first crossing on day %d; plots by month %d: %d" % [crossed_on, IDLE_MONTHS, _plots(k.state)])
	assert_gt(crossed_on, 0, "the foray crosses")
	var order: Array = repo.standing_bands.map(func(row: Dictionary) -> String: return String(row["band"]))
	for kingdom: String in seeds:
		var r: Dictionary = k.state.realms[kingdom]
		var now := String(r["band"])
		var seed := String(seeds[kingdom])
		gut.p("%s: seed %s, now %s at %d" % [kingdom, seed, now, int(r["standing"])])
		if int(r["host_day"]) >= 0:
			continue
		if not seed in order:
			assert_eq(now, seed, "%s: a treaty never moves" % kingdom)
			continue
		assert_between(order.find(seed) - order.find(now), 0, 1, "%s: its seed band or one step up" % kingdom)


func test_the_foray_makes_the_raider_an_enemy() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	var raider := repo.resolve_realm("raider_realm")
	while int(k.state.realms[raider]["host_day"]) < 0 and k.state.absolute_day() < FORAY_BY_DAY:
		_day(k)
	gut.p("the foray stands in the realm on day %d" % k.state.absolute_day())
	assert_gte(int(k.state.realms[raider]["host_day"]), 0, "the foray has crossed")
	assert_eq(ForeignCourts.band(k.state, raider), "Enemy")
	assert_eq(ForeignCourts.toll_permille(repo, k.state, raider), 0)
	for route: Dictionary in MarketSystem.routes(repo, k.state):
		if String(route["kingdom"]) == raider:
			assert_eq(int(route["toll"]), 0, "no toll on a route to the raider")


## A kept-home reserve stays assembled at its assembly point for good: its
## columns stand there and never cross (EnemyAi.step_day), so "no reserve
## column on the map" is a reserve that never leaves its assembly.
func test_three_months_of_tribute_keep_the_reserve_home() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	var raider := repo.resolve_realm("raider_realm")
	while k.state.tick < TRIBUTE_FROM:
		_day(k)
	@warning_ignore("integer_division")
	var gold := ForeignCourts.month_income(repo, k.state, raider) * int(repo.bal("tribute_default_permille")) / 1000
	var out: Dictionary = _run(k, &"try_execute", [ActionRequest.make("TRIBUTE_SET",
		{"kingdom": raider, "gold": gold, "months": TRIBUTE_MONTHS})])
	assert_eq(out["error"], Msg.ok())
	var main_advanced := false
	while k.state.absolute_day() < SECOND_WAVE_BY_DAY:
		_day(k)
		var reserve: Dictionary = k.state.ai_hosts["raid_reserve"]
		assert_true(String(reserve["mode"]) == EnemyAi.MODE_ASSEMBLE,
			"day %d: the reserve stays assembled" % k.state.absolute_day())
		main_advanced = main_advanced or String(k.state.ai_hosts["raid_main"]["mode"]) != EnemyAi.MODE_ASSEMBLE
	gut.p("tribute %d a month; row %s" % [gold, ForeignCourts.tribute_row(k.state, raider)])
	assert_eq(String(k.state.ai_hosts["raid_reserve"].get("kept_home", "")), "tribute")
	assert_true(main_advanced, "the main host crosses")


func test_a_loan_repaid_on_time_and_a_loan_defaulted() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	while k.state.tick < BORROW_IN:
		_day(k)
	var s := k.state
	# The guilds take a tariff only: the richest crown town's, up to GUILD_GOLD.
	var tariff: Dictionary = CrownLoans.securities(repo, s, CrownLoans.GUILDS).back()
	var guild_gold := mini(GUILD_GOLD, int(tariff["worth"]))
	gut.p("the guilds lend %d against %s" % [guild_gold, tariff["security"]])
	assert_eq(_borrow(k, CrownLoans.GUILDS, guild_gold, tariff["security"]), Msg.ok())
	var guild_loan := int((k.state.loans.back() as Dictionary)["id"])
	# Only a house takes a manor. No house of seed 44 can lend HOUSE_GOLD as
	# early as BORROW_IN, so the test fills one house's purse to HOUSE_PURSE.
	var house := _lending_house(k.state)
	_run(k, &"fixture", [func(st: GameState) -> void: st.houses[house]["purse"] = HOUSE_PURSE])
	assert_gte(CrownLoans.can_lend(repo, k.state, house), HOUSE_GOLD)
	var manor := CrownLoans.default_security(repo, k.state, house, HOUSE_GOLD)
	gut.p("%s lends %d against %s" % [house, HOUSE_GOLD, manor])
	assert_eq(_borrow(k, house, HOUSE_GOLD, manor), Msg.ok())

	while k.state.tick < REPAY_IN:
		_day(k)
	var guildmaster: Character = k.state.characters[ActionSystem.GUILDMASTER]
	var opinion := guildmaster.opinion
	var out: Dictionary = _run(k, &"try_execute", [ActionRequest.make("LOAN_REPAY", {"loan": guild_loan})])
	assert_eq(out["error"], Msg.ok())
	assert_true(CrownLoans.loan_of(k.state, guild_loan).is_empty(), "the guilds' loan is gone")
	assert_eq(guildmaster.opinion, mini(opinion + int(repo.bal("loan_memory_repaid")), 100), "the guildmaster +10")

	# The treasury is emptied on the term's last day, so the month's income
	# cannot cover the house's loan.
	while k.state.tick < DUE_IN or k.state.day < Calendar.DAYS_PER_TICK:
		_day(k)
	_run(k, &"fixture", [func(st: GameState) -> void: st.metrics["treasury"] = -100000.0])
	_day(k)
	assert_eq(k.state.tick, DUE_IN + 1)
	assert_eq(MapManors.owner_of(repo, k.state, int(manor["manor"])), house, "the manor passes")
	assert_eq(k.state.loans, [], "the rest is struck out")


func test_two_runs_of_one_save_are_the_same() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	var raider := repo.resolve_realm("raider_realm")
	var saved := ""
	while k.state.tick < LAST:
		if k.state.tick == BORROW_IN and k.state.day == 1:
			var security: Dictionary = CrownLoans.securities(repo, k.state, CrownLoans.GUILDS).back()["security"]
			var worth := CrownLoans.security_worth(repo, k.state, CrownLoans.security_of(security))
			assert_eq(_borrow(k, CrownLoans.GUILDS, worth, security), Msg.ok())
			var out: Dictionary = _run(k, &"try_execute", [ActionRequest.make("TRIBUTE_SET",
				{"kingdom": raider, "gold": 100, "months": 6})])
			assert_eq(out["error"], Msg.ok())
		if k.state.tick == SAVED_AT and k.state.day == 1 and saved == "":
			saved = JSON.stringify(k.state.to_dict(), "\t", true, true)
		_day(k)
	assert_false(saved == "", "the save was taken")
	var again := _kernel(GameState.from_dict(JSON.parse_string(saved)))
	while again.state.tick < LAST:
		_day(again)
	assert_eq(again.state.absolute_day(), k.state.absolute_day())
	assert_false(again.state.loans.is_empty(), "the loan stands")
	assert_eq(SaveLoad.state_hash(again.state), SaveLoad.state_hash(k.state),
		"the save plays on as the run it was taken from")


## The "plot" lines of every house's log.
func _plots(s: GameState) -> int:
	var n := 0
	for family: String in s.houses:
		for e: Dictionary in (s.houses[family] as Dictionary).get("log", []):
			if String(e["kind"]) == "plot":
				n += 1
	return n


## The first house by family name that lends at its regard and would take a
## manor of the crown's for HOUSE_GOLD.
func _lending_house(s: GameState) -> String:
	var families := HouseContract.houses(repo, s)
	families.sort()
	for family: String in families:
		if CrownLoans.gift_permille(repo, CrownLoans.lender_regard(repo, s, family)) >= 0 \
				and CrownLoans.default_security(repo, s, family, HOUSE_GOLD).has("manor"):
			return family
	fail_test("no house lends against a manor")
	return ""


func _borrow(k: Kernel, lender: String, gold: int, security: Dictionary) -> Dictionary:
	var out: Dictionary = _run(k, &"try_execute", [ActionRequest.make("LOAN_BORROW",
		{"lender": lender, "gold": gold, "security": security})])
	return out["error"]


## A kernel running `s`, adopted as a load would.
func _kernel(s: GameState) -> Kernel:
	var k := Kernel.new(repo)
	_run(k, &"adopt_state", [s])
	return k


## Posts one command, steps the kernel and returns the command's reply.
func _run(k: Kernel, kind: StringName, args: Array = []) -> Variant:
	var id := k.post(kind, args)
	k.step()
	for out: Dictionary in k.drain_outbox():
		if int(out["id"]) == id:
			return out["reply"]
	return null


## One whole day: an encounter's notice is acknowledged, a parley and a battle's decision
## are the commander's own; at a month's turn its beat is left unanswered, as
## nobody is at the table (the fixture command clears it).
func _day(k: Kernel) -> void:
	var tick := k.state.tick
	var out: Dictionary = _run(k, &"advance_day")
	while out["status"] == "blocked":
		var decision: Dictionary = out["decision"]
		var token := String(decision["token"])
		var choice := Play.unattended_choice(repo, k.state, decision)
		if choice == "":
			choice = BattleEvents.commander_choice(repo, k.state, k.state.battle_events[token])
		_run(k, &"resolve_battle_decision", [token, choice])
		out = _run(k, &"advance_day")
	if out["status"] != "complete":
		fail_test("day %d stopped: %s" % [k.state.absolute_day(), out])
	if k.state.tick != tick:
		_run(k, &"fixture", [func(s: GameState) -> void: s.pending_event = {}])
