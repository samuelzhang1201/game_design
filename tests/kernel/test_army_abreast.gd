extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Field := preload("res://tests/battle_field.gd")
const Play := preload("res://tests/invasion_play.gd")
## Units sent to one point stand side by side there, none in another's way.

var repo: DataRepository
var state: GameState
var spot: Vector2i
var codes: Array
var from := {}


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	SuiteData.summoned(repo, state)
	spot = Field.ground(repo, false)
	Play.park_army(repo, state, spot)
	codes = Play.land_regiments(repo, 300).filter(func(c: String) -> bool: return c.ends_with("_foot")).slice(0, 3)
	from = {}
	for i: int in codes.size():
		# coming from the west, the last code the northernmost
		from[codes[i]] = ArmyRoute.metres_to_pack(repo, spot + Vector2i(-12000, 4000 * (1 - i)))


func __placed() -> Dictionary:
	var out := {}
	var places := ArmyAbreast.places(repo, state, from, [], ArmyRoute.metres_to_pack(repo, spot))
	for c: String in places:
		out[c] = ArmyRoute.pack_to_metres(repo, places[c]) - spot
	return out


func test_the_line_stands_across_the_way_in_the_order_the_units_come_in() -> void:
	var at := __placed()
	var pitch := BattleCells.pitch_m(repo)
	assert_eq(at[codes[0]], Vector2i(0, pitch), "the southernmost stays the southernmost: no way crosses another")
	assert_eq(at[codes[1]], Vector2i.ZERO, "the middle on the point")
	assert_eq(at[codes[2]], Vector2i(0, -pitch))


func test_ground_a_camped_unit_holds_is_left_to_it_and_nobody_stands_ahead_of_the_line() -> void:
	var camped: String = Play.land_regiments(repo, 300).filter(func(c: String) -> bool: return not c in codes)[0]
	Play.place(repo, state, camped, spot, ArmySystem.ORDER_GARRISON)
	var at := __placed()
	assert_eq(at.size(), 3)
	for c: String in at:
		assert_lte((at[c] as Vector2i).x, 1, "in the line or behind it")
		assert_gte(Vector2(at[c]).length(), float(ArmyGround.unit_radius(repo, Units.row(repo, c, state)) + ArmyGround.unit_radius(repo, Units.row(repo, camped, state))))


func test_a_town_is_marched_to_as_one() -> void:
	var town: String = repo.burgs.keys()[0]
	var point := Vector2(float(repo.burgs[town]["x"]), float(repo.burgs[town]["y"]))
	assert_eq(ArmyAbreast.places(repo, state, from, [], point), {}, "its seat and camps are given on arrival")
