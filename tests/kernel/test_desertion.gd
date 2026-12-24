extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const H := preload("res://tests/kernel/conduct_helpers.gd")
## Desertion: the conditions held,
## the law's multiplier and the day's loss with its remainder, hand-computed.
## With desert_permille_per_day 3: rate = 3 * 100 * n * mult / 1000 per 100000.

var repo: DataRepository
var state: GameState
var code: String


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 11)
	code = H.land_unit(repo, state)
	_men(1000)
	_cond(50, 50, true)


## The unit's men set by hand: all infantry, every other arm none.
func _men(n: int) -> void:
	var row: Dictionary = state.army_roster[code]
	for arm: String in repo.world_table("military", "unit_types"):
		if row.has(arm):
			row[arm] = "0"
	row["infantry"] = str(n)
	assert_true(Personnel.replace(repo, state, code, n).is_ok())


## Morale and training as given; supplies for 30 days in hand (fed) or none.
func _cond(morale: int, training: int, fed: bool) -> void:
	var reg := Units.row(repo, code, state)
	var entry := Regiment.edit_of(state, code)
	entry.morale = morale
	entry.training = training
	entry.supplies = ArmyStores.supply_use(repo, reg, state) if fed else 0
	entry.desertion.desert_rem = 0


func _law(value: String) -> void:
	state.law_in_force[LawSystem.UNIT_PREFIX + code] = LawsHeld.new({"desertion_penalty": LawVersion.new(value, 1)})


func test_conditions_counts_each_line() -> void:
	assert_eq(Desertion.conditions(repo, state, code), 0)
	_cond(10, 50, true)
	assert_eq(Desertion.conditions(repo, state, code), 1)
	_cond(10, 1, true)
	assert_eq(Desertion.conditions(repo, state, code), 2)
	_cond(10, 1, false)
	assert_eq(Desertion.conditions(repo, state, code), 3)



## Pay two months behind is a fourth line (ECONOMY_SYSTEM.md §8 step 3).
func test_two_months_unpaid_is_a_fourth_line() -> void:
	Regiment.edit_of(state, code).house_service.owed_months = 1
	assert_eq(Desertion.conditions(repo, state, code), 0)
	Regiment.edit_of(state, code).house_service.owed_months = 2
	assert_eq(Desertion.conditions(repo, state, code), 1)
	_cond(10, 1, false)
	assert_eq(Desertion.conditions(repo, state, code), 4)

func test_loss_by_conditions_and_law() -> void:
	_cond(10, 50, true)
	_law("fine")
	assert_eq(Desertion.multiplier_permille(repo, state, code), 1000)
	assert_eq(Desertion.daily_loss(repo, state, code), 3)
	assert_eq(Desertion.total(state, code), 3)
	before_each()
	_cond(10, 1, true)
	_law("lenient")
	assert_eq(Desertion.multiplier_permille(repo, state, code), 2000)
	assert_eq(Desertion.daily_loss(repo, state, code), 12)
	before_each()
	_cond(10, 1, false)
	_law("hanging")
	assert_eq(Desertion.multiplier_permille(repo, state, code), 400)
	assert_eq(Desertion.daily_loss(repo, state, code), 3)
	assert_eq(int(state.regiments[code].desertion.desert_rem), 60000)


func test_small_unit_remainder() -> void:
	_men(100)
	_cond(10, 50, true)
	_law("fine")
	var rems := [30000, 60000, 90000]
	for i in 3:
		state.day = i + 1
		assert_eq(Desertion.daily_loss(repo, state, code), 0)
		assert_eq(int(state.regiments[code].desertion.desert_rem), rems[i])
	state.day = 4
	assert_eq(Desertion.daily_loss(repo, state, code), 1)
	assert_eq(int(state.regiments[code].desertion.desert_rem), 20000)
	assert_eq(Desertion.total(state, code), 1)


## A save from before the count was kept has the receipts of every day instead.
func test_an_older_save_counts_its_receipts_once() -> void:
	_cond(10, 50, true)
	_law("fine")
	assert_eq(Desertion.daily_loss(repo, state, code), 3)
	var receipt := {"kind": "transfer_units", "reason": "desertion", "orders": [{"unit_code": code, "from": "fit", "to": "released", "count": 3}]}
	var saved := state.to_dict()
	saved["military_events"]["desertion:1:" + code] = {"request": receipt, "result": {"status": "applied", "changes": []}}
	assert_eq(Desertion.total(GameState.from_dict(saved), code), 3, "not counted twice")
	Regiment.edit_of(state, code).desertion.unset("deserters")
	saved["regiments"] = state.to_dict()["regiments"]
	assert_eq(Desertion.total(GameState.from_dict(saved), code), 3)


func test_no_fit_men() -> void:
	_cond(10, 1, false)
	assert_true(Personnel.move(repo, state, code, "fit", "wounded", 1000).is_ok())
	_law("lenient")
	assert_eq(Desertion.daily_loss(repo, state, code), 0)
	assert_eq(Desertion.total(state, code), 0)
	assert_eq(int(state.regiments[code].desertion.desert_rem), 0)
	# many days at a huge rate never desert more than the fit men
	before_each()
	_cond(10, 1, false)
	_law("lenient")
	_men(10)
	repo.balance["desert_permille_per_day"] = 1000.0
	for i in 5:
		state.day = i + 1
		Desertion.daily_loss(repo, state, code)
	assert_lte(Desertion.total(state, code), 10)
	assert_eq(ArmySystem.fit_count(repo, state, code), 10 - Desertion.total(state, code))


func test_fleet_untouched() -> void:
	var fleet := ""
	for c: String in state.regiments.keys():
		if String(Units.row(repo, c, state).get("is_naval", "0")) == "1":
			fleet = c
			break
	if fleet == "":
		pass_test("this pack has no fleet to test")
		return
	var entry := Regiment.edit_of(state, fleet)
	entry.morale = 0
	entry.training = 0
	entry.supplies = 0
	entry.desertion.desert_rem = 0
	assert_eq(Desertion.daily_loss(repo, state, fleet), 0)
	assert_eq(Desertion.total(state, fleet), 0)
	assert_eq(int(entry.desertion.desert_rem), 0)
