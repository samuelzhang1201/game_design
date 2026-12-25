extends GutTest
## The records of a planned round (PendingRound, LinePair, UnitAction) read the rows a battle
## saves today and give them back unchanged: the rows of a round played to its event.

const DrawnUp := preload("res://tests/fixtures/battle_drawn_up.gd")
const SuiteData := preload("res://tests/suite_data.gd")

const DAYS := 20   ## far more than the two lines need to close


func test_the_rows_of_a_played_round_go_through_the_records_unchanged() -> void:
	var repo := SuiteData.repo()
	var f := DrawnUp.field(repo, 11, ["infantry", "infantry", "archers"], ["infantry", "infantry", "archers"])
	var event := __first_round(repo, f.state)
	assert_false(event.is_empty(), "the lines met")
	if event.is_empty():
		return
	var planned := {"day": int(f.state.day), "round": event["round"], "att": event["att"], "def": event["def"],
		"tier": {"tier": event["tier"], "wounded_share_permille": 250, "unit_loss_permille": {f.att[0]: 3},
			"unit_morale": {f.att[0]: -2}},
		"att_power": event["att_power"], "def_power": event["def_power"], "odds": event["odds"],
		"roll": event["roll"], "eff": event["eff"], "pairs": event["pairs"], "contexts": event["contexts"],
		"costs": event["costs"], "charged": [], "reason": {"key": "army.personnel.battle_round"},
		"unit_actions": event["unit_actions"]}
	var round_ := PendingRound.from_dict(planned)
	assert_eq(round_.to_dict(), planned)
	assert_eq(round_.clone().to_dict(), planned)
	assert_eq(round_.number, int(event["round"]))
	assert_eq(round_.pairs.size(), (event["pairs"] as Array).size())
	assert_not_null(round_.pairs[0].outcome)
	assert_eq(round_.extra, {}, "every key of the round is a field")
	for p: LinePair in round_.pairs:
		assert_eq(p.extra, {}, "every key of a pair is a field")
	for unit: String in round_.unit_actions:
		assert_eq(round_.unit_actions[unit].extra, {}, "every key of an action is a field")


func test_an_unresolved_pair_has_no_outcome() -> void:
	var row := {"kind": "line", "file": 0, "att": "a", "def": "d", "att_flank": [], "def_flank": [],
		"att_shots": [], "def_shots": []}
	var pair := LinePair.from_dict(row)
	assert_null(pair.outcome)
	assert_eq(pair.to_dict(), row)


func test_an_action_keeps_a_chase_in_no_region() -> void:
	var row := {"kind": "attack", "reason": {"key": "k"}, "task_id": "t", "pursuit_target": "d",
		"pursuit_region": ""}
	assert_eq(UnitAction.from_dict(row).to_dict(), row)


static func __first_round(repo: DataRepository, state: GameState) -> Dictionary:
	var f := {"repo": repo, "state": state, "battle": state.battles[0]}
	for day in DAYS:
		var event := DrawnUp.fight(f)
		if not event.is_empty():
			return event
		DrawnUp.next_day(f)
	return {}
