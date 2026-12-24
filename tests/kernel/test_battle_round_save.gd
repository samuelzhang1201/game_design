extends GutTest
## The keys a resolved round leaves in its event: the planned round's rows as they are saved (in
## the day journal and the battle's report), pinned so that a change of the classes behind them
## cannot change the save unnoticed.

const DrawnUp := preload("res://tests/fixtures/battle_drawn_up.gd")
const SuiteData := preload("res://tests/suite_data.gd")

const EVENT := ["att", "att_power", "battle_id", "contexts", "costs", "def", "def_power", "eff", "kind",
	"left", "odds", "pairs", "place_x_m", "place_y_m", "results", "roll", "round", "tier", "town",
	"unit_actions"]
const PAIR := ["att", "att_flank", "att_power", "att_shots", "def", "def_flank", "def_power", "def_shots",
	"eff", "file", "kind", "loss_permille", "morale", "odds", "roll", "tier", "wounded_share_permille"]
const CONTEXT := ["kind", "loss_permille", "reason"]
const COST := ["code", "reason", "supplies"]
const ACTION := ["kind", "reason", "task_id"]
const DAYS := 20   ## far more than the two lines need to close


func test_a_resolved_round_keeps_these_keys() -> void:
	var repo := SuiteData.repo()
	var f := DrawnUp.draw_up(DrawnUp.field(repo, 11, ["infantry"], ["infantry"]))
	var state: GameState = f.state
	var event := {}
	for day in DAYS:
		var result := BattleSystem.step_battle(repo, state, DrawnUp.ID)
		for e: Dictionary in result.events:
			if event.is_empty() and e["kind"] == "round":
				event = e
		if not event.is_empty():
			break
		state.day += 1
	assert_false(event.is_empty(), "the lines met")
	if event.is_empty():
		return
	assert_eq(__keys(event), EVENT)
	assert_eq(__keys(event["pairs"][0]), PAIR)
	assert_eq(__keys(event["contexts"]["att"]), CONTEXT)
	assert_eq(__keys(event["costs"][0]), COST, "the attacker pays supplies")
	assert_eq(__keys(event["unit_actions"][f.att[0]]), ACTION)


static func __keys(row: Dictionary) -> Array:
	var out: Array = row.keys()
	out.sort()
	return out
