extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Explicit opt-in: the houses' men over the campaign's first years (beria,
## seed 44; docs/design/ECONOMY_SYSTEM.md §12, stage 2), the days played as
## test_house_contract_run plays them.

const FIRST_YEAR := 12
## The month every house is summoned in, and the most months after it the
## crown may take to fall one month behind its men's pay.
const SUMMONED_IN := 4
const BEHIND_WITHIN := 9
## The most months after the first month behind in which the first house
## takes its men home (army_unpaid_leave_months is 3: two more months owed).
const LEAVE_WITHIN := 3
## The month whose save the second run starts from, and the run's last month.
const SAVED_AT := 8
const LAST := 18
## The most days a summons takes to ride and be answered.
const RIDE_DAYS := 40

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.loaded()


func test_a_king_who_does_nothing_owes_no_pay_in_year_one() -> void:
	var engine := TickEngine.new(repo)
	var s := SuiteData.campaign(repo, 44)
	for month in range(1, FIRST_YEAR + 1):
		_month(engine, s)
		for code: String in s.regiments:
			var entry: Dictionary = s.regiments[code]
			assert_eq([int(entry.get("owed", 0)), int(entry.get("owed_months", 0))], [0, 0],
				"month %d: the crown owes %s" % [month, code])
		for family: String in HouseContract.houses(repo, s):
			assert_gt(int(s.houses[family]["purse"]), 0, "month %d: %s's purse" % [month, family])
		gut.p("month %d: treasury %d" % [month, int(s.metrics["treasury"])])


func test_summoned_and_kept_the_houses_go_home_unpaid() -> void:
	var engine := TickEngine.new(repo)
	var s := SuiteData.campaign(repo, 44)
	var behind := -1
	var left := -1
	var saved := ""
	for month in range(1, LAST + 1):
		if month == SUMMONED_IN:
			var asked := _summon_all(s)
			assert_gt(asked, 0, "houses were summoned")
		_month(engine, s)
		var owed_months := 0
		for code: String in s.regiments:
			owed_months = maxi(owed_months, int((s.regiments[code] as Dictionary).get("owed_months", 0)))
		if behind < 0 and owed_months >= 1:
			behind = month
		if left < 0 and s.missives.any(func(m: Dictionary) -> bool: return String(m["kind"]) == "left_unpaid"):
			left = month
		gut.p("month %d: treasury %d, longest owed %d months, serving %d" % [month, int(s.metrics["treasury"]),
			owed_months, _serving(s)])
		if month == SAVED_AT:
			saved = JSON.stringify(s.to_dict(), "\t", true, true)
	gut.p("first month behind %d, first house gone home unpaid in month %d" % [behind, left])
	assert_between(behind, SUMMONED_IN, SUMMONED_IN + BEHIND_WITHIN, "the crown falls behind within nine months")
	assert_between(left, behind, behind + LEAVE_WITHIN, "the houses take their men home soon after")

	var again := GameState.from_dict(JSON.parse_string(saved))
	engine = TickEngine.new(repo)
	for i in (LAST - SAVED_AT):
		_month(engine, again)
	assert_eq(again.tick, s.tick)
	assert_eq(SaveLoad.state_hash(again), SaveLoad.state_hash(s), "the save plays on as the run it was taken from")


func test_at_regard_twenty_a_summons_of_all_gives_the_king_four_fifths() -> void:
	var s := _summoned_at(20)
	var share := _kings_share(s)
	gut.p("at regard 20 the king holds %d of %d men" % [share.x, share.y])
	assert_gte(share.x * 1000, share.y * 800, "at least 80% of the realm's men")


func test_at_regard_minus_thirty_a_summons_of_all_gives_only_his_own() -> void:
	var s := _summoned_at(-30)
	var share := _kings_share(s)
	var own := 0
	for code: String in HouseLevies.regiments_of(repo, s, MapManors.crown(s)):
		own += ArmySystem.living_count(repo, s, code)
	gut.p("at regard -30 the king holds %d of %d men, %d his own" % [share.x, share.y, own])
	assert_eq(share.x, own, "only the crown's own")


## A campaign whose every house is summoned on the first day and played until
## every answer is in and every regiment sent has come. Until its answer each
## house's memory is set every morning so that its regard is `regard`, as a
## voice's opinion drifts from day to day.
func _summoned_at(regard: int) -> GameState:
	var engine := TickEngine.new(repo)
	var s := SuiteData.campaign(repo, 44)
	HouseLevies.ensure(repo, s)
	_hold(s, regard)
	assert_gt(_summon_all(s), 0, "houses were summoned")
	for i in RIDE_DAYS:
		if _all_come(s):
			break
		_hold(s, regard)
		_day(engine, s)
	assert_true(_all_come(s), "every answer is in by day %d" % s.absolute_day())
	return s


## Sets the memory of every house not yet answering a summons so that its
## regard is `regard`.
func _hold(s: GameState, regard: int) -> void:
	for family: String in HouseContract.houses(repo, s):
		var rec: Dictionary = (s.houses[family] as Dictionary).get("summons", {})
		if not rec.is_empty() and String(rec["answer"]) != "":
			continue
		s.houses[family]["memory"] = int(s.houses[family]["memory"]) + regard - HouseContract.regard(repo, s, family)
		assert_eq(HouseContract.regard(repo, s, family), regard, family)


## Summons every house of the realm with men, by the order; returns how many.
func _summon_all(s: GameState) -> int:
	var sys := ActionSystem.new(repo)
	var asked := 0
	for family: String in HouseContract.houses(repo, s):
		if HouseLevies.regiments_of(repo, s, family).is_empty():
			continue
		var req := ActionRequest.make("HOUSE_SUMMON", {"house": family})
		assert_eq(sys.validate(req, s), Msg.ok(), family)
		sys.execute(req, s)
		asked += 1
	return asked


## Whether every summons is answered and no regiment sent is still to come.
func _all_come(s: GameState) -> bool:
	for family: String in s.houses:
		var rec: Dictionary = (s.houses[family] as Dictionary).get("summons", {})
		if not rec.is_empty() and String(rec["answer"]) == "":
			return false
	for code: String in s.regiments:
		var entry: Dictionary = s.regiments[code]
		if entry.has("service") and int(entry["service"]["from_day"]) > s.absolute_day():
			return false
	return true


## The men of the king's land regiments and of all the realm's, as (king's, all).
func _kings_share(s: GameState) -> Vector2i:
	var kings := 0
	var all := 0
	for family: String in [MapManors.crown(s)] + HouseContract.houses(repo, s):
		for code: String in HouseLevies.regiments_of(repo, s, family):
			var men := ArmySystem.living_count(repo, s, code)
			all += men
			if HouseLevies.is_kings(repo, s, code):
				kings += men
	return Vector2i(kings, all)


## The regiments serving now.
func _serving(s: GameState) -> int:
	return s.regiments.values().filter(func(e: Dictionary) -> bool: return e.has("service")).size()


## One month of days; the month's beat is left unanswered, as nobody is at the table.
func _month(engine: TickEngine, s: GameState) -> void:
	for d in Calendar.DAYS_PER_TICK:
		_day(engine, s)
	s.pending_event = {}


## One whole day: every encounter goes on, a battle's decision is the commander's own.
func _day(engine: TickEngine, s: GameState) -> void:
	var out := Play.day(engine, s, true)
	while out["status"] == "blocked":
		var token := String(out["decision"]["token"])
		engine.resolve_decision(s, token, BattleEvents.commander_choice(repo, s, s.battle_events[token]))
		out = Play.day(engine, s, true)
	if out["status"] != "complete":
		fail_test("day %d stopped: %s" % [s.absolute_day(), out])
