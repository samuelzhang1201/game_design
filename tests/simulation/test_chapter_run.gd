extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Policies := preload("res://tools/balance/chapter0_policies.gd")
## Explicit opt-in: whole reigns played with no screen to the chapter's last month, each
## council answered by a policy: all three stories have ended by then, and not all of them
## before the second year is out (docs/design/PROLOGUE_ACTS.md §5.2). In every month each line
## of the CHRONICLE is true of the realm, and says nothing the king has not been told.

const LAST_MONTH := 36


## Month by month, without the days between: no host crosses in such a reign.
func test_every_reign_has_three_endings_by_the_last_month() -> void:
	for reign: Array in [["first", 42], ["last", 43], ["gentle", 44], ["random7", 45]]:
		var player := Policies.new(SuiteData.repo())
		player.start(reign[1])
		while player.state().tick < LAST_MONTH and player.play_month() != null:
			player.answer_council(reign[0])
			__true(player, str(reign))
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
		if player.state().absolute_day() % Calendar.DAYS_PER_TICK == 0:
			__true(player, "gentle, day by day")
	__ended(player, "gentle, day by day")


func __ended(player: Policies, reign: String) -> void:
	var state := player.state()
	assert_eq(state.tick, LAST_MONTH, reign)
	assert_true(ChapterArcs.over(player.repo, state), "%s: %s" % [reign, StateRecord.save_table(state.arcs)])
	gut.p("%s: %s" % [reign, state.arcs.keys().map(func(arc: String) -> String: return arc + " " + ChapterArcs.outcome_of(state, arc))])


## Holds the CHRONICLE's page of this month to the state.
func __true(player: Policies, reign: String) -> void:
	var state := player.state()
	var at := "%s, month %d: " % [reign, state.tick]
	for story in Chronicle.stories(player.repo, state):
		var where := at + story.arc
		var record := state.arcs[story.arc]
		for m: Variant in [story.title, story.stands_at, story.stands] + ([] if story.ended else [story.help]):
			var said := Words.text(player.repo, state, m)
			assert_true(said != "" and not said.contains("{") and not said.contains("chronicle."), where + ": " + said)
		assert_between(story.since, 1, state.tick, where)
		var newest := state.tick
		for move in story.moves:
			assert_between(move.tick, 0, newest, where + ": the newest first")
			newest = move.tick
			var said := Words.text(player.repo, state, move.said)
			assert_true(said != "" and not said.contains("{"), where + ": " + said)
		if not story.ended:
			__true_of(player.repo, state, record.stage, story, where)


## What a stage's lines state, against the realm itself.
func __true_of(repo: DataRepository, state: GameState, stage: String, story: Chronicle.Story, where: String) -> void:
	var key := Msg.key_of(story.stands)
	match story.arc:
		"half_brother":
			var f := state.factions["half_brother"]
			assert_true(stage == f.told or stage == "conspiracy" and TriggerDsl.evaluate("heard=c0_32|c0_32c|c0_32q|c0_32g|c0_32cg", state, repo),
				where + " is at a stage he was told of")
			for who: String in f.members:
				if f.members[who].hidden:
					assert_false(str(story.moves.map(func(m: Chronicle.Move) -> Variant: return m.said)).contains(who), where + " names " + who)
			if key.contains("obstruction.stands.2") and f.stage == "obstruction":
				assert_false(FactionSystem.obstructing(repo, state).is_empty(), where + ": the houses keep back")
		"hungry_crowd":
			if key.contains("hungry_gap.stands.2"):
				assert_lt(state.tick, 12, where + ": the first year's harvest is not in")
			if __params(story.help).has("months"):
				assert_true(__can_end(repo, state, story), where + ": no ending asks for these figures")
		"spears":
			if stage == "spears_come":
				assert_false(HostMind.hosts_in(repo, state, RaidHost.INVASION).is_empty(), where + ": an army")


## Whether an ending still open to the story asks for the figures its help names: every clause of
## its rule holds but the figures'.
func __can_end(repo: DataRepository, state: GameState, story: Chronicle.Story) -> bool:
	return ChapterArcs.rules_of(repo, story.arc).any(func(rule: ArcEnding) -> bool:
		var figures := {"months": rule.run_months}
		for clause in rule.requires.split("&"):
			var line := TriggerDsl.metric_line(clause)
			if line != null:
				figures[line.metric] = Msg.num(int(line.bound))
			elif not TriggerDsl.evaluate(clause, state, repo):
				return false
		return figures == __params(story.help))


func __params(m: Variant) -> Dictionary:
	return (m as Dictionary).get("params", {})
