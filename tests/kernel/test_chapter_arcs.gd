extends GutTest
## How the chapter's three stories end (ChapterArcs, data/story/chapter_arcs.csv;
## docs/design/PROLOGUE_ACTS.md §1a, §5.2).
const SuiteData := preload("res://tests/suite_data.gd")
const Policies := preload("res://tools/balance/chapter0_policies.gd")

const BROTHER := "half_brother"
const CROWD := "hungry_crowd"
const SPEARS := "spears"
const LAST_MONTH := 36

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)


## A state built for each outcome of each story: the flags the scenes leave, the stage
## of the Duke's party, and whether the valley is fed. `at` is the month it is settled in.
func test_every_outcome_is_reached() -> void:
	var fed := {"grain": 90000.0, "peasant_contentment": 70.0, "unrest": 10.0}
	var hungry := {"grain": 0.0, "peasant_contentment": 20.0, "unrest": 10.0}
	var cases: Array[Array] = [
		[BROTHER, "reconciled", 25, ["arc1_reconciled"], "petition", hungry],
		[BROTHER, "crushed", 25, ["arc1_crushed"], "", hungry],
		[BROTHER, "marginalized", 25, ["arc1_marginalized"], "", hungry],
		[BROTHER, "marginalized", LAST_MONTH, [], "petition", hungry],
		[BROTHER, "marginalized", LAST_MONTH, [], "", hungry],
		[BROTHER, "conceded", 25, ["tomas_regent"], "", hungry],
		[BROTHER, "unsettled", LAST_MONTH, [], "obstruction", hungry],
		[CROWD, "fed", LAST_MONTH, [], "", fed],
		[CROWD, "suppressed", LAST_MONTH, [], "", hungry],
		[SPEARS, "border_lost", 24, ["border_lost"], "", hungry],
		[SPEARS, "border_burned", 24, ["border_burned"], "", hungry],
		[SPEARS, "spears_turned", 24, ["spears_turned"], "", hungry],
		[SPEARS, "spears_never_came", 24, ["spears_never_came"], "", hungry],
		[SPEARS, "spears_never_came", LAST_MONTH, [], "", hungry]]
	var reached := {}
	for case: Array in cases:
		var one := s.copy()
		one.tick = case[2]
		(one.event_state["flags"] as Array).append_array(case[3])
		one.metrics.merge(case[5], true)
		if case[4] != "":
			FactionSystem.found(data, one, BROTHER, case[4], 60, [])
		ChapterArcs.settle_month(data, one)
		assert_eq(ChapterArcs.outcome_of(one, case[0]), case[1], str(case))
		reached[case[0] + "/" + case[1]] = true
	for flag: String in ["c0_charter", "c0_charter_tithe", "church_bread", "prophet_debated"]:
		assert_eq(__crowd_after(12, ["gap_shared", flag], hungry), "co_opted", flag)
		reached[CROWD + "/co_opted"] = true
	for flag: String in ["gap_shut", "sermons_stopped"]:
		assert_eq(__crowd_after(12, [flag], hungry), "suppressed", flag)
	for rule: Dictionary in data.chapter_arcs:
		assert_has(reached, "%s/%s" % [rule["arc_id"], rule["outcome"]], "no state here reaches it")


## The outcome of the hungry crowd in month 24 + `months`, its figures standing still.
func __crowd_after(months: int, flags: Array, metrics: Dictionary) -> String:
	var one := s.copy()
	(one.event_state["flags"] as Array).append_array(flags)
	one.metrics.merge(metrics, true)
	for i in mini(months, LAST_MONTH - 25):
		one.tick = 25 + i
		ChapterArcs.settle_month(data, one)
	return ChapterArcs.outcome_of(one, CROWD)


func test_an_outcome_that_has_to_last_begins_again_when_it_is_broken() -> void:
	var rule: Dictionary = ChapterArcs.rules_of(data, CROWD)[0]
	assert_eq(rule["outcome"], "fed")
	var need := int(rule["run_months"])
	var month := func(contentment: float) -> void:
		s.tick += 1
		s.metrics.merge({"grain": 90000.0, "peasant_contentment": contentment}, true)
		ChapterArcs.settle_month(data, s)
	s.tick = int(rule["from_tick"]) - need - 1   # so that the end is well before the last month
	for i in need - 1:
		month.call(70.0)
	month.call(10.0)
	for i in need - 1:
		month.call(70.0)
	assert_eq(ChapterArcs.outcome_of(s, CROWD), "", "the hungry month broke the run")
	month.call(70.0)
	assert_eq(ChapterArcs.outcome_of(s, CROWD), "fed")


func test_an_ending_stays_with_its_month_and_its_reason() -> void:
	s.tick = 23
	(s.event_state["flags"] as Array).append("spears_turned")
	ChapterArcs.settle_month(data, s)
	s.tick = 24
	(s.event_state["flags"] as Array).append("border_lost")
	ChapterArcs.settle_month(data, s)
	var arc := s.arcs[SPEARS]
	assert_eq(arc.outcome, "spears_turned")
	assert_eq(arc.tick, 23)
	assert_eq(arc.reason, Msg.make("data.chapter_arc.spears.3.reason"))


func test_no_story_ends_before_the_second_year() -> void:
	(s.event_state["flags"] as Array).append_array(["arc1_crushed", "border_lost", "gap_shut"])
	for month in range(1, 13):
		s.tick = month
		ChapterArcs.settle_month(data, s)
		assert_eq(ChapterArcs.ids(data).filter(func(arc: String) -> bool:
			return ChapterArcs.outcome_of(s, arc) != ""), [], "month %d" % month)


func test_the_stories_are_saved_as_they_stand() -> void:
	s.tick = 25
	s.metrics.merge({"grain": 90000.0, "peasant_contentment": 70.0}, true)
	(s.event_state["flags"] as Array).append("border_burned")
	ChapterArcs.settle_month(data, s)
	assert_eq(s.arcs[CROWD].months_held, {"fed": 1} as Dictionary[String, int])
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(StateRecord.save_table(back.arcs), StateRecord.save_table(s.arcs))
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	var old := s.to_dict()
	old.erase("arcs")
	var loaded := GameState.from_dict(old)
	assert_eq(loaded.arcs.size(), 0, "a save from before the stories were kept has them open")
	ChapterArcs.settle_month(data, loaded)
	assert_eq(ChapterArcs.outcome_of(loaded, SPEARS), "border_burned", "and the flags settle them")


func test_a_copy_of_the_state_has_stories_of_its_own() -> void:
	s.tick = 25
	s.metrics.merge({"grain": 90000.0, "peasant_contentment": 70.0}, true)
	ChapterArcs.settle_month(data, s)
	var one := s.copy()
	one.tick = 26
	ChapterArcs.settle_month(data, one)
	assert_eq(one.arcs[CROWD].months_held["fed"], 2)
	assert_eq(s.arcs[CROWD].months_held["fed"], 1)


## Every story's last rule holds always from the last month, so none can stay open.
func test_every_story_has_a_last_rule() -> void:
	for arc: String in ChapterArcs.ids(data):
		var last: Dictionary = ChapterArcs.rules_of(data, arc).back()
		assert_eq([last["requires"], int(last["from_tick"]), int(last["run_months"])], ["always", LAST_MONTH, 1], arc)


## Reigns played month by month with no screen, each council answered by a policy: the
## chapter is over by its last month, and not before a story could end. The days
## between the months are not played here, so no host crosses: test_chapter_run.gd does.
func test_every_reign_has_three_endings_by_the_last_month() -> void:
	var player := Policies.new(data)
	for reign: Array in [["first", 42], ["last", 43], ["gentle", 44], ["random7", 45]]:
		player.start(reign[1])
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(reign[0])
		while player.state().tick < LAST_MONTH and player.play_month() != null:
			while not player.state().pending_event.is_empty():
				var ev: Dictionary = player.state().pending_event
				var picked := player.pick_of(reign[0], player.rows_of(ev["event_id"], ev["choices"]), rng.randi_range(0, 99))
				player.run(&"apply_event_choice", [picked["choice_id"]])
			if player.state().tick < 13:
				assert_false(ChapterArcs.over(data, player.state()), str(reign))
		assert_eq(player.state().tick, LAST_MONTH, str(reign))
		assert_true(ChapterArcs.over(data, player.state()), "%s: %s" % [reign, StateRecord.save_table(player.state().arcs)])
