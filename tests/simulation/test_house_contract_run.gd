extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Explicit opt-in: the houses of the realm over 36 months with no order given
## (docs/design/ECONOMY_SYSTEM.md §12), the days played as
## tools/balance/chapter0_numbers.gd plays them.

const MONTHS := 36
const FIRST_YEAR := 12
## The month whose save the second run starts from: before the main host comes.
const SAVED_AT := 20

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.loaded()


func test_the_purses_over_thirty_six_months() -> void:
	var engine := TickEngine.new(repo)
	var s := SuiteData.campaign(repo, 44)
	var crown := MapManors.crown(s)
	var disturbed := {}
	var saved := ""
	for month in range(1, MONTHS + 1):
		for d in Calendar.DAYS_PER_TICK - 1:
			_day(engine, s)
			_note_foes(s, disturbed)
		_check_settlement(s, month, crown)
		var months: Dictionary = RealmEconomy.purses(repo, s)["houses"]
		_day(engine, s)
		_note_foes(s, disturbed)
		for e: Dictionary in s.manor_log:
			disturbed[String(e.get("from", ""))] = true
			disturbed[String(e.get("to", ""))] = true
		s.pending_event = null   # nobody is at the table to answer it
		var sum := 0
		var withholding := 0
		var most := 0.0
		for family: String in s.houses:
			var purse := int(s.houses[family]["purse"])
			var m: Dictionary = months.get(family, {})
			var tax := int(m.get("tax", 0))
			sum += purse
			withholding += int(int(m.get("withheld", 0)) > 0)
			most = maxf(most, float(purse) / maxi(tax, 1))
			assert_gte(purse, 0, "month %d: %s's purse" % [month, family])
			if not disturbed.has(family):
				assert_lte(purse, 12 * tax, "month %d: %s holds over twelve months of tax" % [month, family])
			if month <= FIRST_YEAR:
				assert_lte(int(m.get("withheld", 0)) * 10, int(m.get("dues", 0)),
					"month %d: %s withholds over a tenth of its dues" % [month, family])
		gut.p("month %d: treasury %d, purses %d, withholding %d, largest purse %.2f months of tax"
			% [month, int(s.metrics["treasury"]), sum, withholding, most])
		if month == SAVED_AT:
			saved = _save_of(s)
	var left_alone := s.houses.keys().filter(func(family: String) -> bool: return not disturbed.has(family))
	gut.p("left in peace: %s" % [left_alone])
	assert_gte(left_alone.size(), 10, "the bound of twelve months was asked of most houses to the end")

	var again := GameState.from_dict(JSON.parse_string(saved))
	engine = TickEngine.new(repo)
	for i in (MONTHS - SAVED_AT) * Calendar.DAYS_PER_TICK:
		_day(engine, again)
		if again.day == 1:
			again.pending_event = null
	assert_eq(again.tick, s.tick)
	assert_eq(SaveLoad.state_hash(again), SaveLoad.state_hash(s), "the save plays on as the run it was taken from")


## The month settled on a copy: every manor's tax goes to the crown's house, a
## house of the realm or a holder outside it, and each house's tax is its dues
## paid, its household and the change of its purse, to the coin.
func _check_settlement(s: GameState, month: int, crown: String) -> void:
	var t := s.copy()
	var p := RealmEconomy.purses(repo, t)
	var e := RealmEconomy.realm(repo, t)
	var by: Dictionary = e["by_house"]
	var tax := 0
	for family: String in by:
		tax += int(by[family])
		assert_true(family == crown or p["houses"].has(family) or _outside(t, family),
			"month %d: the tax of '%s' reaches nobody" % [month, family])
	assert_eq(tax, int(e["realm"]["tax"]), "month %d: the realm's tax" % month)
	var before := t.houses.duplicate(true)
	TickEngine.new(repo)._settle_economy(t, TickReport.new())
	var paid := 0
	for family: String in t.houses:
		var m: Dictionary = p["houses"].get(family, {"paid": 0, "household": 0, "withheld": 0})
		var moved := int(t.houses[family]["purse"]) - int(before[family]["purse"])
		assert_eq(int(by.get(family, 0)), moved + int(m["paid"]) + int(m["household"]), "month %d: %s" % [month, family])
		assert_eq(int(t.houses[family]["unpaid"]), int(before[family]["unpaid"]) + int(m["withheld"]),
			"month %d: what %s owes" % [month, family])
		paid += int(m["paid"])
	assert_eq(int(t.metrics["tax_income"]), int(by.get(crown, 0)) + paid, "month %d: what reached the crown" % month)


## Whether `family` is the house of a province outside the player's realm.
func _outside(s: GameState, family: String) -> bool:
	for code: String in repo.provinces:
		if MapManors.province_house(repo, s, code) == family and not MapObjects.province_is_players(repo, s, code):
			return true
	return false


## Adds the houses whose provinces hold a living foe.
func _note_foes(s: GameState, disturbed: Dictionary) -> void:
	for code: String in s.foes:
		if ArmySystem.living_count(repo, s, code) > 0:
			var province := LedgerLinks.province_now(repo, s, Unit.from_row({"regiment_code": code}))
			if province != "":
				disturbed[MapManors.controller_of(repo, s, province)] = true


## The campaign's save as its file holds it.
func _save_of(s: GameState) -> String:
	return JSON.stringify(s.to_dict(), "\t", true, true)


## One whole day: every encounter goes on, a battle's decision is the commander's own.
func _day(engine: TickEngine, s: GameState) -> void:
	var out := Play.day(engine, s, true)
	while out.status == "blocked":
		var token := String(out.decision["token"])
		engine.resolve_decision(s, token, BattleEvents.commander_choice(repo, s, s.battle_events[token]))
		out = Play.day(engine, s, true)
	if out.status != "complete":
		fail_test("day %d stopped: %s" % [s.absolute_day(), out])
