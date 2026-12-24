extends GutTest
## A battle under way in a save from before the cells (BattleCellsMigration).
const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository
var state: GameState
var ours: Array[String] = []
var theirs: Array[String] = []


## Two against two in an older save's battle: rows of a hundred round each unit's own point.
func before_each() -> void:
	repo = SuiteData.open_country(SuiteData.repo())
	state = SuiteData.campaign(repo, 11)
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	ours.assign(__first_two(state.regiments))
	theirs.assign(__first_two(state.foes))
	state.battles.assign([Battle.from_dict({"id": 9911, "att": theirs.duplicate(), "def": ours.duplicate(), "rounds": 3, "town": "",
		"place_x_m": 32000, "place_y_m": 30000, "start_day": 1, "formed_day": {ours[0]: 1, theirs[0]: 1},
		"actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}, "reports": [{"unit": ours[0], "loss": 9}],
		"group_size_version": 2, "group_size_men": 100, "group_size_reason": "", "group_size_regroup_pending": false,
		"geometry_version": 1, "geometry_reason": "", "line_slot_m": {ours[0]: [1, 2]},
		"groups": {}, "group_facing": {}, "group_anchor_m": {}})])
	BattleFormation.ensure(state.battles[0])
	for side: Array in [ours, theirs]:
		for i: int in side.size():
			var entry := Regiment.edit_of(state, side[i])
			entry.x_m = 30000 if side == ours else 34000
			entry.y_m = 30000 + i * 3000
			entry.extra["group_next_slot"] = 12
			entry.tie.charge = Regiment.Charge.new()
			entry.morale = 80
			state.battles[0].extra["groups"][side[i]] = [{"slot": 0, "count": 100, "role": "front",
				"x_m": entry.x_m, "y_m": entry.y_m}]
			state.battles[0].extra["group_facing"][side[i]] = 0
			state.battles[0].extra["group_anchor_m"][side[i]] = [entry.x_m, entry.y_m]


func __first_two(table: Dictionary) -> Array:
	var codes := table.keys().filter(func(code: String) -> bool:
		return String(Units.row(repo, code, state).get("is_naval", "0")) != "1")
	codes.sort()
	return codes.slice(0, 2)


func test_an_old_battle_is_laid_out_in_cells() -> void:
	var before := state.to_dict()
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	var battle: Battle = state.battles[0]
	assert_eq(int(battle.ground.cells_version), 1)
	assert_eq([battle.att.brought, battle.def.brought], [theirs, ours])
	for side: Array in [ours, theirs]:
		for code: String in side:
			assert_false(BattleLines.cell_of(battle, code).is_empty(), code)
			assert_false(Units.record(state, code).extra.has("group_next_slot"))
			assert_false(Units.record(state, code).tie.charge != null)
	assert_eq(int(battle.ground.joined_day), state.absolute_day(), "it was fighting: its lines are closed")
	for key: String in BattleCellsMigration.OLD_KEYS:
		assert_false(battle.to_dict().has(key), key)
	assert_eq(battle.rounds, 3)
	assert_eq(battle.extra["reports"], [{"unit": ours[0], "loss": 9}])
	assert_eq(BattleOrders.kind(battle, "att"), "attack")
	var after := state.to_dict()
	for field: String in ["military_cohorts", "military_rosters", "army_roster", "metrics", "military_events", "rng"]:
		assert_eq(after[field], before[field], field)
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(after)))
	var frozen := SaveLoad.state_hash(loaded)
	assert_eq(MilitaryReorganization.reconcile(repo, loaded).status, Progress.COMPLETE)
	assert_eq(SaveLoad.state_hash(loaded), frozen, "laying out once is enough")


func test_an_old_battle_not_yet_fought_keeps_who_had_formed() -> void:
	state.battles[0].rounds = 0
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	assert_eq(state.battles[0].ground.joined_day, -1)
	assert_eq(state.battles[0].ground.formed_day, {ours[0]: 1, theirs[0]: 1})


func test_an_old_rout_counts_as_broken() -> void:
	Regiment.edit_of(state, theirs[1]).tie.withdrawal_cause = "rout"
	Regiment.edit_of(state, theirs[1]).tie.battle_retreat = true
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.COMPLETE)
	assert_eq(state.battles[0].flight.broken.keys(), [theirs[1]])
	assert_true(BattleLines.cell_of(state.battles[0], theirs[1]).is_empty())


func test_an_old_pending_round_finishes_first() -> void:
	state.battles[0].pending_round = PendingRound.from_dict({"day": state.absolute_day(), "round": 4, "roll": 319})
	var frozen := SaveLoad.state_hash(state)
	assert_eq(MilitaryReorganization.reconcile(repo, state).status, Progress.RUNNING)
	assert_eq(SaveLoad.state_hash(state), frozen)


func test_an_old_battle_fights_on_the_same_from_either_copy() -> void:
	var twin := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	for copy: GameState in [state, twin]:
		assert_eq(MilitaryReorganization.reconcile(repo, copy).status, Progress.COMPLETE)
	var fought := 0
	for day: int in 4:
		for copy: GameState in [state, twin]:
			var events := BattleSystem.settle_day(repo, copy)
			fought += events.filter(func(event: Dictionary) -> bool: return event["kind"] == "round").size()
			copy.day += 1
		assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(state))
	assert_gt(fought, 0)
