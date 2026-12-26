extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## What the council thinks of a march (MarchAbroad, the ARMY_MARCH rows of
## data/realm/action_signatures.csv): the defence of the realm moves nobody, and the marches over
## the border move a councillor once in a month, however many regiments go.

const CHAPLAIN := "char_chaplain"
const MARSHAL := "char_marshal"

var data: DataRepository
var state: GameState
var actions: ActionSystem
var ours: String
var theirs: String


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.metrics["treasury"] = 10000.0
	actions = ActionSystem.new(data)
	ours = data.resolve_realm("player_realm")
	theirs = data.resolve_realm("raider_realm")


func _capital(realm: String) -> Vector2:
	return data.capital_of(realm).at


## The crown's own regiments on foot, that can be sent anywhere on land.
func _columns() -> Array:
	return Units.regiments_of(data, ours, state).filter(func(r: Unit) -> bool:
		return not r.is_naval and HouseMen.house_of(data, state, r.regiment_code) == MapManors.crown(state) \
			and ArmyRoute.base_pace_km(data, r) > 0)


func _march(column: Unit, to: Vector2, params := {}) -> Array:
	var out := actions.execute(ActionRequest.make("ARMY_MARCH",
		{"regiment": column.regiment_code, "x": to.x, "y": to.y}.merged(params)), state)
	assert_true(out.ok, str(out.error))
	return out.drift


func test_a_march_inside_the_realm_moves_nobody() -> void:
	var before := OrderCosts.snapshot_opinions(state)
	for column: Unit in _columns().slice(0, 3):
		assert_eq(_march(column, _capital(ours)), [])
	assert_eq(OrderCosts.snapshot_opinions(state), before)


func test_the_marches_of_a_month_over_the_border_are_one_decision() -> void:
	var columns := _columns()
	var chaplain: int = state.characters[CHAPLAIN].opinion
	var marshal: int = state.characters[MARSHAL].opinion
	assert_gt(_march(columns[0], _capital(theirs)).size(), 0)
	var once: int = state.characters[CHAPLAIN].opinion
	assert_lt(once, chaplain, "a pious man has no love for a war")
	assert_gt(state.characters[MARSHAL].opinion, marshal)
	assert_eq(_march(columns[1], _capital(theirs)), [], "the second regiment is the same decision")
	assert_eq(state.characters[CHAPLAIN].opinion, once)


func test_the_next_month_is_a_new_decision() -> void:
	var columns := _columns()
	var first := _march(columns[0], _capital(theirs)).size()
	state.tick += 1
	assert_eq(_march(columns[1], _capital(theirs)).size(), first)


func test_a_march_home_first_does_not_use_up_the_month() -> void:
	var columns := _columns()
	_march(columns[0], _capital(ours))
	assert_gt(_march(columns[1], _capital(theirs)).size(), 0)


func test_a_waypoint_over_the_border_counts() -> void:
	assert_false(MarchAbroad.leads(data, state, [_capital(ours)]))
	assert_true(MarchAbroad.leads(data, state, [_capital(ours), _capital(theirs)]))


func test_a_town_taken_from_the_realm_is_still_its_own_to_win_back() -> void:
	var town := data.capital_of(theirs).code
	assert_true(MarchAbroad.leads(data, state, [_capital(theirs)]))
	state.occupations[town] = Occupation.make(town, theirs, ours, "", "raid_main", "", state.absolute_day(), {})
	assert_false(MarchAbroad.leads(data, state, [_capital(theirs)]))


func test_the_month_holds_through_a_save() -> void:
	var columns := _columns()
	_march(columns[0], _capital(theirs))
	state = GameState.from_dict(state.to_dict())
	assert_eq(_march(columns[1], _capital(theirs)), [])
