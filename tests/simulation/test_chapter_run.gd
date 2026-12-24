extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Policies := preload("res://tools/balance/chapter0_policies.gd")
## Explicit opt-in: whole reigns played with no screen to the chapter's last month, each
## council answered by a policy: all three stories have ended by then, and not all of them
## before the second year is out (docs/design/PROLOGUE_ACTS.md §5.2).

const LAST_MONTH := 36


## Month by month, without the days between: no host crosses in such a reign.
func test_every_reign_has_three_endings_by_the_last_month() -> void:
	for reign: Array in [["first", 42], ["last", 43], ["gentle", 44], ["random7", 45]]:
		var player := Policies.new(SuiteData.repo())
		player.start(reign[1])
		while player.state().tick < LAST_MONTH and player.play_month() != null:
			player.answer_council(reign[0])
			if player.state().tick <= 24:
				assert_false(ChapterArcs.over(player.repo, player.state()), str(reign))
		__ended(player, str(reign))


## Day by day, with the war on the map.
func test_a_reign_through_the_war_has_three_endings() -> void:
	var player := Policies.new(SuiteData.loaded())
	player.start(44)
	while player.state().tick < LAST_MONTH:
		var day := player.play_day()
		if day.status != Progress.COMPLETE:
			fail_test("stopped on day %d: %s" % [player.state().absolute_day(), day.error])
			return
		player.answer_council("gentle")
	__ended(player, "gentle, day by day")


func __ended(player: Policies, reign: String) -> void:
	var state := player.state()
	assert_eq(state.tick, LAST_MONTH, reign)
	assert_true(ChapterArcs.over(player.repo, state), "%s: %s" % [reign, StateRecord.save_table(state.arcs)])
	gut.p("%s: %s" % [reign, state.arcs.keys().map(func(arc: String) -> String: return arc + " " + ChapterArcs.outcome_of(state, arc))])
