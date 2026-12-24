extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Explicit opt-in: the houses' men over the campaign's first years (beria,
## seed 44; docs/design/ECONOMY_SYSTEM.md §12, stage 2), each day played on a
## Kernel by its advance_day command. Every write goes through the kernel's
## queue: orders by try_execute, a test's own arrangement by the fixture
## command (docs/architecture/KERNEL_INTERFACE.md §2.2, §2.5).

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
	var k := _kernel(SuiteData.campaign(repo, 44))
	for month in range(1, FIRST_YEAR + 1):
		_month(k)
		var s := k.state
		for code: String in s.regiments:
			var entry: Regiment = s.regiments[code]
			assert_eq([entry.service_read().owed, entry.service_read().owed_months], [0, 0],
				"month %d: the crown owes %s" % [month, code])
		for family: String in HouseContract.houses(repo, s):
			assert_gt(int(s.houses[family]["purse"]), 0, "month %d: %s's purse" % [month, family])
		gut.p("month %d: treasury %d" % [month, int(s.metrics["treasury"])])


func test_summoned_and_kept_the_houses_go_home_unpaid() -> void:
	var k := _kernel(SuiteData.campaign(repo, 44))
	var behind := -1
	var left := -1
	var saved := ""
	for month in range(1, LAST + 1):
		if month == SUMMONED_IN:
			var asked := _summon_all(k)
			assert_gt(asked, 0, "houses were summoned")
		_month(k)
		var s := k.state
		var owed_months := 0
		for code: String in s.regiments:
			owed_months = maxi(owed_months, s.regiments[code].service_read().owed_months)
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

	var again := _kernel(GameState.from_dict(JSON.parse_string(saved)))
	for i in (LAST - SAVED_AT):
		_month(again)
	assert_eq(again.state.tick, k.state.tick)
	assert_eq(SaveLoad.state_hash(again.state), SaveLoad.state_hash(k.state),
		"the save plays on as the run it was taken from")


func test_at_regard_twenty_a_summons_of_all_gives_the_king_four_fifths() -> void:
	var s := _summoned_at(20).state
	var share := _kings_share(s)
	gut.p("at regard 20 the king holds %d of %d men" % [share.x, share.y])
	assert_gte(share.x * 1000, share.y * 800, "at least 80% of the realm's men")


func test_at_regard_minus_thirty_a_summons_of_all_gives_only_his_own() -> void:
	var s := _summoned_at(-30).state
	var share := _kings_share(s)
	var own := 0
	for code: String in HouseLevies.regiments_of(repo, s, MapManors.crown(s)):
		own += ArmySystem.living_count(repo, s, code)
	gut.p("at regard -30 the king holds %d of %d men, %d his own" % [share.x, share.y, own])
	assert_eq(share.x, own, "only the crown's own")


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


## A campaign whose every house is summoned on the first day and played until
## every answer is in and every regiment sent has come. Until its answer each
## house's memory is set every morning so that its regard is `regard`, as a
## voice's opinion drifts from day to day.
func _summoned_at(regard: int) -> Kernel:
	var k := _kernel(SuiteData.campaign(repo, 44))
	_run(k, &"fixture", [func(s: GameState) -> void: HouseLevies.ensure(repo, s)])
	_hold(k, regard)
	assert_gt(_summon_all(k), 0, "houses were summoned")
	for i in RIDE_DAYS:
		if _all_come(k.state):
			break
		_hold(k, regard)
		_day(k)
	assert_true(_all_come(k.state), "every answer is in by day %d" % k.state.absolute_day())
	return k


## Sets, by the fixture command, the memory of every house not yet answering
## a summons so that its regard is `regard`.
func _hold(k: Kernel, regard: int) -> void:
	_run(k, &"fixture", [func(s: GameState) -> void:
		for family: String in HouseContract.houses(repo, s):
			var rec: Dictionary = (s.houses[family] as Dictionary).get("summons", {})
			if rec.is_empty() or String(rec["answer"]) == "":
				s.houses[family]["memory"] = int(s.houses[family]["memory"]) + regard \
					- HouseContract.regard(repo, s, family)])
	for family: String in HouseContract.houses(repo, k.state):
		var rec: Dictionary = (k.state.houses[family] as Dictionary).get("summons", {})
		if rec.is_empty() or String(rec["answer"]) == "":
			assert_eq(HouseContract.regard(repo, k.state, family), regard, family)


## Summons every house of the realm with men, by the order; returns how many.
func _summon_all(k: Kernel) -> int:
	var asked := 0
	for family: String in HouseContract.houses(repo, k.state):
		if HouseLevies.regiments_of(repo, k.state, family).is_empty():
			continue
		var result: Dictionary = _run(k, &"try_execute", [ActionRequest.make("HOUSE_SUMMON", {"house": family})])
		assert_eq(result["error"], Msg.ok(), family)
		asked += 1
	return asked


## Whether every summons is answered and no regiment sent is still to come.
func _all_come(s: GameState) -> bool:
	for family: String in s.houses:
		var rec: Dictionary = (s.houses[family] as Dictionary).get("summons", {})
		if not rec.is_empty() and String(rec["answer"]) == "":
			return false
	for code: String in s.regiments:
		var entry: Regiment = s.regiments[code]
		if entry.service_read().holds("service") and int(entry.service_read().service["from_day"]) > s.absolute_day():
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
	return s.regiments.values().filter(func(e: Regiment) -> bool: return e.service_read().holds("service")).size()


## One month of days; the month's beat is left unanswered, as nobody is at the
## table (the fixture command clears it).
func _month(k: Kernel) -> void:
	for d in Calendar.DAYS_PER_TICK:
		_day(k)
	_run(k, &"fixture", [func(s: GameState) -> void: s.pending_event = {}])


## One whole day: an encounter's notice is acknowledged, a parley and a battle's decision
## are the commander's own.
func _day(k: Kernel) -> void:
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
