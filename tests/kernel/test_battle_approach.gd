extends GutTest
## Foes who see each other draw up (BattleApproach): the data's battle_sight_km 12 and
## battle_sight_ahead_deg 60, contact at 5 km, the stand-off on, on ground with nothing in the way.
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

const AT := Vector2i(300000, 300000)

var repo: DataRepository
var state: GameState
var own := ""
var foe := ""
var friends: Array = []


func before_each() -> void:
	repo = SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	state = SuiteData.campaign(repo, 42)
	var mine := Play.land_regiments(repo, 400)
	Play.park_army(repo, state, AT)
	state.ai_hosts.clear()
	own = mine[0]
	friends = mine.slice(1)
	foe = state.foes.keys()[0]
	var kept := state.foes[foe].clone() as Regiment
	state.foes.clear()
	state.foes[foe] = kept
	_stand(own, AT)


func _stand(code: String, at: Vector2i) -> void:
	Play.place(repo, state, code, at, ArmySystem.ORDER_STANDBY)
	var entry := Regiment.edit_of(state, code)
	entry.camp_state = null
	entry.march.departure = null
	entry.host = ""


func _march(code: String, at: Vector2i, to: Vector2i) -> void:
	_stand(code, at)
	var entry := Regiment.edit_of(state, code)
	entry.order = ArmySystem.ORDER_MARCH
	entry.dest_x_m = to.x
	entry.dest_y_m = to.y


func _met() -> bool:
	state.battles.clear()
	state.contact_refused = {}
	BattleContacts.detect_contacts(repo, state)
	return not state.battles.is_empty()


func test_the_sight_is_the_crowns_and_a_day_s_step_from_the_lines() -> void:
	assert_eq(repo.bal("battle_sight_km"), repo.bal("player_sight_km"), "nobody is faced unseen")
	var each := (BattleApproach.sight_m(repo) - int(repo.bal("battle_standoff_gap_m")) - BattleCells.cell_m(repo)) / 2.0
	assert_lte(each, repo.bal("battle_deploy_step_m"), "both stand on their lines the next day")


func test_a_foe_who_comes_on_is_faced_as_soon_as_he_is_seen() -> void:
	_march(foe, AT + Vector2i(12001, 0), AT)
	assert_false(_met(), "a metre out of sight")
	_march(foe, AT + Vector2i(12000, 0), AT)
	assert_true(_met())
	var battle: Battle = state.battles[0]
	assert_eq(battle.at(), AT + Vector2i(6000, 0), "between the two")
	assert_eq(battle.att.units, [foe], "he came")
	for code: String in [own, foe]:
		assert_ne(Units.record(state, code).order, ArmySystem.ORDER_MARCH, "both halt")
	state.day += 1
	BattleDeployment.deploy_day(repo, state, battle)
	assert_eq(Units.at_m(repo, state, own), AT + Vector2i(3000, 0), "and each goes to his line")
	assert_eq(Units.at_m(repo, state, foe), AT + Vector2i(9000, 0))
	assert_true(BattleDeployment.drawn_up(repo, state, battle), "the next day they stand off")


func test_the_crowns_own_march_brings_it_about_too() -> void:
	_stand(foe, AT + Vector2i(11000, 0))
	_march(own, AT, AT + Vector2i(40000, 0))
	assert_true(_met())
	assert_eq((state.battles[0] as Battle).att.units, [own])


func test_only_a_march_toward_him_faces_a_foe() -> void:
	_stand(foe, AT + Vector2i(9000, 0))
	assert_false(_met(), "both stand where they are")
	_march(foe, AT + Vector2i(9000, 0), AT + Vector2i(60000, 0))
	assert_false(_met(), "he goes away")
	_march(foe, AT + Vector2i(9000, 0), AT + Vector2i(9000, 60000))
	assert_false(_met(), "he passes by")
	_stand(foe, AT + Vector2i(5000, 0))
	assert_true(_met(), "but in contact nobody asks which way he goes")


func test_who_is_on_his_way_out_is_not_faced_from_afar() -> void:
	_stand(foe, AT + Vector2i(9000, 0))
	_march(own, AT, AT + Vector2i(40000, 0))
	Regiment.edit_of(state, foe).tie.disengaging = 1
	assert_false(BattleApproach.faces(repo, state, own, foe), "he is ridden down, not faced")
	Regiment.edit_of(state, foe).tie.unset("disengaging")
	assert_true(BattleApproach.faces(repo, state, own, foe))
	Regiment.edit_of(state, foe).garrison_of = "a town"
	assert_false(BattleApproach.faces(repo, state, own, foe), "a garrison waits at its town")


func test_with_no_stand_off_they_meet_at_contact() -> void:
	repo.balance["battle_standoff_days"] = 0
	_march(foe, AT + Vector2i(9000, 0), AT)
	assert_false(_met())


## Two who see each other beside a battle go to its lines and open none of their own.
func test_a_second_pair_in_sight_joins_the_battle() -> void:
	var friend := String(friends[0])
	var other := foe + "_2"
	var row := state.army_roster[foe].clone() as Unit
	row.regiment_code = other
	state.army_roster[other] = row
	state.foes[other] = state.foes[foe].clone() as Regiment
	state.military_rosters[other] = state.military_rosters[foe].clone()
	_march(foe, AT + Vector2i(11000, 0), AT)
	assert_true(_met())
	_stand(friend, AT + Vector2i(0, 9000))
	assert_eq(BattleApproach.battle_in_sight(repo, state, friend, other), state.battles[0])
	_stand(friend, AT + Vector2i(0, 60000))
	_stand(other, AT + Vector2i(11000, 60000))
	assert_null(BattleApproach.battle_in_sight(repo, state, friend, other), "far away it is another matter")


## The day's road is the one he set out on: orders given while it runs turn nobody round before tomorrow.
func test_one_turned_round_during_the_day_is_faced_on_the_road_he_walks() -> void:
	_march(own, AT, AT + Vector2i(60000, 0))
	_stand(foe, AT + Vector2i(11000, 0))
	state.day_resolution = DayResolution.begin(state.day, false, state.absolute_day(), int(repo.bal("battle_substeps")))
	state.day_resolution.march_entries = {own: DayColumn.of_unit(state.regiments[own], 10000)}
	Regiment.edit_of(state, own).dest_x_m = AT.x - 60000
	var today := state.day_resolution
	state.day_resolution = null
	assert_false(_met(), "tomorrow he goes the other way")
	state.day_resolution = today
	assert_true(_met())


## Two who march at each other are drawn where the day has them meet, the foe's own march reckoned in.
func test_the_day_s_walk_reckons_with_the_foe_s_march() -> void:
	_march(own, AT, AT + Vector2i(60000, 0))
	_march(foe, AT + Vector2i(20000, 0), AT)
	for code: String in [own, foe]:
		var entry := Regiment.edit_of(state, code)
		entry.supplies = 100000
		entry.morale = 100
	var told := ArmyMarch.day_walk_of(repo, state, own, MarchGround.of(repo, state))
	assert_between(told.share, 0.1, 0.9, "they see each other during the day")
	var steps := int(repo.bal("battle_substeps"))
	state.day_resolution = DayResolution.begin(state.day, false, state.absolute_day(), steps)
	for code: String in [own, foe]:
		state.day_resolution.march_entries[code] = DayColumn.of_unit(Units.record(state, code), ArmyMarch.day_walk_budget(repo, state, code))
	for step in steps:
		ArmyMarch.march_day_saved(repo, state, steps, step, state.day_resolution.march_entries)
		if _met():
			assert_almost_eq(told.share, float(step + 1) / steps, 0.001)
			break
	assert_false(state.battles.is_empty())
	assert_lt(Vector2(told.at).distance_to(Vector2(Units.at_m(repo, state, own))), 50.0, "drawn where he halts")


## The map walks a column no nearer to a foe than where the two will face each other.
func test_the_day_s_walk_ends_where_a_foe_in_sight_is_faced() -> void:
	_stand(foe, AT + Vector2i(40000, 0))
	_march(own, AT, AT + Vector2i(60000, 0))
	Regiment.edit_of(state, own).supplies = 100000
	Regiment.edit_of(state, own).morale = 100
	var walked_m := func(walk: MarchWalk) -> float: return MarchRoute.length_from(AT, walk.passed + [walk.at])
	var free := ArmyMarch.day_walk_of(repo, state, own, MarchGround.of(repo, state))
	assert_eq(free.share, 1.0, "nobody in its way")
	assert_gt(walked_m.call(free), 3000.0)
	_stand(foe, AT + Vector2i(11900, 0))
	var held := ArmyMarch.day_walk_of(repo, state, own, MarchGround.of(repo, state))
	assert_eq(held.share, 0.1, "he is in sight already: the first step of the day")
	assert_almost_eq(walked_m.call(held), walked_m.call(free) / 10.0, 2.0)
	_march(own, AT, AT - Vector2i(60000, 0))
	assert_eq(ArmyMarch.day_walk_of(repo, state, own, MarchGround.of(repo, state)).share, 1.0, "going away it walks its day")
