extends GutTest
## KnownStrength: what the crown knows of a unit's strength in a battle. A foe's never tells more
## than the seers' estimate, an own unit's no more than its last report.

const SuiteData = preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var repo: DataRepository
var state: GameState
var foe := ""
var own := ""


func before_each() -> void:
	repo = SuiteData.repo()
	state = Scenario.contact(repo, 10)
	foe = String(state.foes.keys()[0])


## The two units in a battle, `men` strong each as they came.
func _battle(men: int) -> Dictionary:
	own = ""
	for code: String in state.regiments:
		if Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, foe), 2000):
			own = code
	for code: String in [own, foe]:
		assert_false(Personnel.replace(repo, state, code, men).has("error"))
	BattleContacts.discover_contacts(repo, state)
	return BattleSystem.battle_of(state, foe)


func test_a_foes_strength_is_the_estimate_in_quarters() -> void:
	var battle := _battle(1000)
	var by_estimate := {}
	var seen := {}
	var before := 1000
	for men: int in [1000, 990, 940, 880, 860, 700, 640, 610, 500, 380, 360, 300, 130, 40, 1]:
		Personnel.move(repo, state, foe, "fit", "dead", before - men)
		before = men
		var known := KnownStrength.of(repo, state, battle, foe)
		var about := Sighting.about(repo, men, int(repo.bal("player_sight_estimate_quality")), 0)
		assert_true(known.estimate)
		assert_eq(known.men % 250, 0, "%d men: whole quarters of a full unit" % men)
		assert_gt(known.men, 0, "a foe that stands is never shown as gone")
		assert_almost_eq(known.men, maxi(about, 250), 125, "%d men, reckoned %d" % [men, about])
		assert_eq(by_estimate.get_or_add(about, known.men), known.men, "two strengths the seers cannot tell apart look the same")
		assert_eq(known.brought, 1000)
		assert_false(known.shaken, "the crown does not know a foe's heart")
		seen[known.men] = Map3DBlock.figures(repo, known.men, known.brought)
	assert_eq(seen, {1000: 12, 750: 9, 500: 6, 250: 3}, "his block falls by the quarter, as his bar does")


func test_an_own_unit_the_king_can_reach_is_known_to_the_man() -> void:
	var battle := _battle(900)
	state.king_state["x_m"] = Units.at_m(repo, state, own).x
	state.king_state["y_m"] = Units.at_m(repo, state, own).y
	assert_true(BattlePresentation.local_unit(repo, state, own), "the king is by")
	Personnel.move(repo, state, own, "fit", "wounded", 60)
	Personnel.move(repo, state, own, "fit", "dead", 17)
	var known := KnownStrength.of(repo, state, battle, own)
	assert_eq([known.men, known.brought, known.estimate, known.stale], [823, 900, false, false])
	for morale: int in [31, 30, 20]:
		Regiment.edit_of(state, own).morale = morale
		assert_eq(KnownStrength.of(repo, state, battle, own).shaken, morale <= 30, "morale %d; it breaks at 20" % morale)


func test_an_own_unit_far_from_the_king_stands_as_last_reported() -> void:
	var battle := _battle(900)
	var at := Units.at_m(repo, state, own)
	state.king_state["x_m"] = at.x + 10 * int(repo.bal("king_command_radius_m"))
	state.king_state["y_m"] = at.y
	assert_true(BattlePresentation.awaits_report(repo, state, own), "nobody has told him")
	assert_false(KnownStrength.of(repo, state, battle, own).stale, "nor has there been anything to tell")
	battle["rounds"] = 2
	battle["last_resolved_day"] = state.absolute_day()
	Personnel.move(repo, state, own, "fit", "dead", 400)
	Regiment.edit_of(state, own).morale = 21
	var known := KnownStrength.of(repo, state, battle, own)
	assert_eq([known.men, known.brought, known.stale, known.shaken], [900, 900, true, false], "as it came, and no word of its heart")
	state.king_state["battle_reports"] = [{"unit_readings": {own: {"fit": 640, "wounded": 0, "morale": 25, "supplies": 3, "day": state.absolute_day() - 1}}}]
	known = KnownStrength.of(repo, state, battle, own)
	assert_eq([known.men, known.brought, known.stale, known.shaken], [640, 900, true, true], "as the rider told it")
	state.king_state["battle_reports"][0]["unit_readings"][own]["day"] = state.absolute_day()
	assert_false(KnownStrength.of(repo, state, battle, own).stale, "word of the last round is no old word")
