extends GutTest
## Integer walk/run ground speed and the run supply increment.
## Every
## expected value below is hand-computed from army_run_speed_permille = 1200,
## army_run_supply_permille = 1300 and battle_substeps = 10.
const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository

func before_all() -> void:
	repo = SuiteData.repo()

func _substeps() -> int:
	return int(repo.bal("battle_substeps"))

## Run `count` substeps; the number of them actually run.
func _run(entry: Regiment, base_bite: int, run_bite: int, count: int) -> int:
	var ran := 0
	for i in count:
		if UnitGait.run_substep(repo, entry, base_bite, run_bite, _substeps()):
			ran += 1
	return ran

func test_tuning_lives_in_csv() -> void:
	assert_eq(int(repo.bal("army_run_speed_permille")), 1200)
	assert_eq(int(repo.bal("army_run_supply_permille")), 1300)
	assert_eq(_substeps(), 10)

func test_run_ground_speed_is_120_percent_of_walk() -> void:
	assert_eq(UnitGait.run_step_m(repo, 100), 120)
	assert_eq(UnitGait.run_step_m(repo, 0), 0)
	# 600 m: six walking substeps at 100, five running at 120.
	assert_eq(ceili(600.0 / 100.0), 6)
	assert_eq(ceili(600.0 / float(UnitGait.run_step_m(repo, 100))), 5)

func test_full_day_run_costs_130_half_day_115() -> void:
	# Base 100 a day eaten at day end; the increment is paid per run substep.
	var full := Regiment.from_dict({"supplies": 1000})
	assert_eq(_run(full, 100, 100, 10), 10)
	assert_eq(1000 - full.supplies + 100, 130)
	var half := Regiment.from_dict({"supplies": 1000})
	assert_eq(_run(half, 100, 100, 5), 5)
	assert_eq(1000 - half.supplies + 100, 115)

func test_only_running_personnel_pay_the_increment() -> void:
	# 40 of the 100 base belong to people who run all day; the other 60 walk.
	var entry := Regiment.from_dict({"supplies": 1000})
	assert_eq(_run(entry, 100, 40, 10), 10)
	assert_eq(1000 - entry.supplies + 100, 112)
	assert_eq(entry.march_read().run_supply_rem, 0)

func test_same_distance_running_costs_108_permille_more_not_130() -> void:
	# 600 m: walking six substeps eats 6 × 10 base; running five eats 5 × 10
	# base plus the increment of five substeps (3 each).
	var entry := Regiment.from_dict({"supplies": 1000})
	_run(entry, 100, 100, 5)
	var run_total := 5 * 10 + (1000 - entry.supplies)
	assert_eq(run_total, 65)
	assert_eq(run_total * 1000 / (6 * 10), 1083)

func test_remainder_is_saved_so_small_steps_are_never_free() -> void:
	# 3 × 300 = 900 per substep over 10 000: nothing until the 12th substep.
	var entry := Regiment.from_dict({"supplies": 50})
	assert_eq(_run(entry, 3, 3, 11), 11)
	assert_eq(entry.supplies, 50)
	assert_eq(entry.march_read().run_supply_rem, 9900)
	assert_true(UnitGait.run_substep(repo, entry, 3, 3, _substeps()))
	assert_eq(entry.supplies, 49)
	assert_eq(entry.march_read().run_supply_rem, 800)

func test_remainder_survives_json() -> void:
	var straight := Regiment.from_dict({"supplies": 1000})
	_run(straight, 100, 40, 7)
	var split := Regiment.from_dict({"supplies": 1000})
	_run(split, 100, 40, 3)
	split = Regiment.from_dict(JSON.parse_string(JSON.stringify(split.to_dict())))
	_run(split, 100, 40, 4)
	assert_eq(split.supplies, straight.supplies)
	assert_eq(split.march_read().run_supply_rem, straight.march_read().run_supply_rem)

func test_base_ration_comes_first_and_stores_never_go_negative() -> void:
	# 103 in hand, 100 reserved for today's base: one run substep (3), then walk.
	var entry := Regiment.from_dict({"supplies": 103})
	assert_eq(_run(entry, 100, 100, 10), 1)
	assert_eq(entry.supplies, 100)
	# A walking substep leaves the remainder untouched.
	var tight := Regiment.from_dict({"supplies": 100, "run_supply_rem": 4000})
	assert_false(UnitGait.run_substep(repo, tight, 100, 100, _substeps()))
	assert_eq(tight.supplies, 100)
	assert_eq(tight.march_read().run_supply_rem, 4000)
	# The base itself short: walk, the hunger rules take it from there.
	var hungry := Regiment.from_dict({"supplies": 99})
	assert_false(UnitGait.run_substep(repo, hungry, 100, 1, _substeps()))
	assert_eq(hungry.supplies, 99)


## UnitGait.refresh's choice in its plain form: the commander asked BEFORE any reason to run.
## The reference its faster form must answer like.
func _refresh_reference(state: GameState, code: String, entry: Regiment) -> void:
	var gait: Regiment.Gait = entry.gait
	if gait != null and (gait.until == "town_clear" \
			or not UnitGait.holds(repo, state, code, entry, gait)):
		entry.unset("gait")
		gait = null
	if gait != null or entry.order != ArmySystem.ORDER_MARCH \
			or ArmyRoute.is_naval(repo, state, code) or not UnitGait.commander_runs(repo, state, code):
		return
	if entry.tie_read().disengaging == 1:
		entry.gait = _gait({"mode": "run", "reason": "withdrawal", "until": "march_end"})
		return
	if BattleTaskSystem.pursuing(repo, state, code):
		entry.gait = _gait({"mode": "run", "reason": "pursuit", "until": "task_end"})
		return
	for battle: Dictionary in state.battles:
		if UnitGait.joins(repo, state, code, entry, battle):
			entry.gait = _gait({"mode": "run", "reason": "join_battle", "until": "battle_over",
				"battle_id": int(battle["id"])})
			return
	var town := UnitGait.key_point(repo, state, code, entry)
	if town != "":
		entry.gait = _gait({"mode": "run", "reason": "key_point", "until": "town_clear", "town": town})


func _gait(saved: Dictionary) -> Regiment.Gait:
	return Regiment.from_dict({"gait": saved}).gait


## Every marching unit is asked twice a tactical substep, nearly always with no reason to run:
## the reason is looked for first, and the commander (a walk of the whole personnel ledger)
## asked only when there is one. Same gait chosen in every case.
func test_refresh_asks_the_commander_only_with_a_reason_to_run() -> void:
	var state := SuiteData.campaign(repo, 1)
	var mine: Array = state.regiments.keys().filter(func(c: String) -> bool: return not ArmyRoute.is_naval(repo, state, c))
	mine.sort()
	var foes: Array = state.foes.keys()
	foes.sort()
	var units: Array = mine.slice(0, 8) + foes.slice(0, 8)
	var friend := String(mine[20])
	var runs := 0
	var cases := 0
	for code: String in units:
		var base: Regiment = ArmyMarch.entry_of(state, code)
		var dest := Vector2i(base.x_m + 9000, base.y_m)
		state.battles = [{"id": 7, "att": [String(foes[20])], "def": [friend], "place_x_m": dest.x, "place_y_m": dest.y}]
		for setup: Dictionary in [{}, {"order": ArmySystem.ORDER_MARCH}, {"order": ArmySystem.ORDER_MARCH, "disengaging": 1},
				{"order": ArmySystem.ORDER_MARCH, "dest_x_m": dest.x, "dest_y_m": dest.y},
				{"order": ArmySystem.ORDER_MARCH, "gait": {"mode": "run", "reason": "withdrawal", "until": "march_end"}},
				{"order": ArmySystem.ORDER_MARCH, "disengaging": 1, "gait": {"mode": "run", "reason": "key_point", "until": "town_clear", "town": "x"}}]:
			var saved := base.to_dict()
			saved.merge(setup.duplicate(true), true)
			var old := Regiment.from_dict(saved)
			var new: Regiment = old.clone()
			_refresh_reference(state, code, old)
			UnitGait.refresh(repo, state, code, new)
			assert_eq(new.to_dict(), old.to_dict(), "%s with %s" % [code, setup])
			cases += 1
			runs += 1 if new.gait != null else 0
	assert_eq(cases, 96)
	assert_gt(runs, 10, "the fixture has commanders who run, with reasons to")
	assert_lt(runs, cases, "and marches with none")
	state.battles = []
	# A plain march, no reason to run: the commander is not asked. Asking him looks him up in
	# the index of the enlisted (MilitaryIndex), which is built at the first question.
	var plain: Regiment = ArmyMarch.entry_of(state, String(foes[0])).clone()
	plain.order = ArmySystem.ORDER_MARCH
	MilitaryIndex.invalidate(state)
	UnitGait.refresh(repo, state, String(foes[0]), plain)
	assert_null(plain.gait)
	assert_true(state.military_index.is_empty(), "nobody looked the commander up")
	_refresh_reference(state, String(foes[0]), plain)
	assert_false(state.military_index.is_empty(), "asking him first does")
