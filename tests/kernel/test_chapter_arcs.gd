extends GutTest
## How the chapter's three stories end (ChapterArcs, data/story/chapter_arcs.csv;
## docs/design/PROLOGUE_ACTS.md §1a, §5.2). tests/simulation/test_chapter_run.gd plays
## whole reigns to their endings.
const SuiteData := preload("res://tests/suite_data.gd")

const BROTHER := "half_brother"
const CROWD := "hungry_crowd"
const CASSIAN := "char_prophet_cassian"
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
		EventState.edit_of(one).flags.append_array(case[3])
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
	for rule in data.chapter_arcs:
		assert_has(reached, "%s/%s" % [rule.arc_id, rule.outcome], "no state here reaches it")


## The outcome of the hungry crowd in month 24 + `months`, its figures standing still.
func __crowd_after(months: int, flags: Array, metrics: Dictionary) -> String:
	var one := s.copy()
	EventState.edit_of(one).flags.append_array(flags)
	one.metrics.merge(metrics, true)
	for i in mini(months, LAST_MONTH - 25):
		one.tick = 25 + i
		ChapterArcs.settle_month(data, one)
	return ChapterArcs.outcome_of(one, CROWD)


func test_an_outcome_that_has_to_last_begins_again_when_it_is_broken() -> void:
	var rule := ChapterArcs.rules_of(data, CROWD)[0]
	assert_eq(rule.outcome, "fed")
	var need := rule.run_months
	var month := func(contentment: float) -> void:
		s.tick += 1
		s.metrics.merge({"grain": 90000.0, "peasant_contentment": contentment}, true)
		ChapterArcs.settle_month(data, s)
	s.tick = rule.from_tick - need - 1   # so that the end is well before the last month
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
	EventState.edit_of(s).flags.append("spears_turned")
	ChapterArcs.settle_month(data, s)
	s.tick = 24
	EventState.edit_of(s).flags.append("border_lost")
	ChapterArcs.settle_month(data, s)
	var arc := s.arcs[SPEARS]
	assert_eq(arc.outcome, "spears_turned")
	assert_eq(arc.tick, 23)
	assert_eq(arc.reason, Msg.make("data.chapter_arc.spears.3.reason"))


func test_no_story_ends_before_the_second_year() -> void:
	EventState.edit_of(s).flags.append_array(["arc1_crushed", "border_lost", "gap_shut"])
	for month in range(1, 13):
		s.tick = month
		ChapterArcs.settle_month(data, s)
		assert_eq(ChapterArcs.ids(data).filter(func(arc: String) -> bool:
			return ChapterArcs.outcome_of(s, arc) != ""), [], "month %d" % month)


func test_the_stories_are_saved_as_they_stand() -> void:
	s.tick = 25
	s.metrics.merge({"grain": 90000.0, "peasant_contentment": 70.0}, true)
	EventState.edit_of(s).flags.append("border_burned")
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
		var last := ChapterArcs.rules_of(data, arc)[-1]
		assert_eq([last.requires, last.from_tick, last.run_months], ["always", LAST_MONTH, 1], arc)


## An ended story brings its scene before the council once, in the month of arc_beats.csv or
## the first after it, and a reign saved between the two hears it as well.
func test_an_ended_story_brings_its_scene() -> void:
	var beat := data.arc_beats[0]
	assert_eq(beat.arc_id, CROWD)
	var first := beat.from_tick
	EventState.edit_of(s).flags.append("gap_shut")
	EventState.edit_of(s).scheduled.clear()
	s.metrics.merge({"grain": 0.0, "unrest": 10.0}, true)
	for month in range(first - 7, first):
		s.tick = month
		ChapterArcs.settle_month(data, s)
		assert_eq(__due(s), [], "month %d" % month)
	assert_eq(ChapterArcs.outcome_of(s, CROWD), "suppressed", "it had ended before")
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	s.tick = first
	ChapterArcs.settle_month(data, s)
	assert_eq(__due(s), ["c0_38s"])
	assert_eq(EventSystem.new(data).roll(s)["event_id"], "c0_38s", "in that same month's council")
	s.pending_event = null
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	s.tick = first + 1
	ChapterArcs.settle_month(data, s)
	assert_eq(__due(s), [], "once")


## The story that only the last month ends has its scene in the last month's council.
func test_the_deadline_has_its_scene_too() -> void:
	EventState.edit_of(s).scheduled.clear()
	EventState.edit_of(s).flags.append("gap_fed")
	s.metrics.merge({"grain": 0.0, "unrest": 80.0}, true)
	s.tick = LAST_MONTH
	ChapterArcs.settle_month(data, s)
	assert_eq(EventSystem.new(data).roll(s)["event_id"], "c0_38w")


## The scene gives the council's first place to the chain's beat of the same month, and
## opens behind its answer.
func test_the_scene_waits_behind_the_chain() -> void:
	s.tick = 33
	EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_38w", 33), EventState.Beat.new("c0_39", 33)]
	var events := EventSystem.new(data)
	assert_eq(events.roll(s)["event_id"], "c0_39")
	events.apply_choice("silence", s)
	assert_eq(PendingEvent.id_of(s.pending_event), "c0_38w")


## Which text comes, by how the story ended, where Cassian is (named among the facts where he is in
## the cells) and what the king did.
func test_the_valleys_answer_is_the_one_the_reign_earned() -> void:
	for case: Array in [["fed", [], "c0_38f"], ["fed", [CASSIAN], "c0_38fh"],
			["fed", ["gap_shut"], "c0_38f"], ["co_opted", ["gap_shared", "c0_charter"], "c0_38g"],
			["co_opted", ["gap_shared", "c0_charter_tithe"], "c0_38g"],
			["co_opted", ["gap_shared", "c0_charter", "church_bread"], "c0_38b"],
			["co_opted", ["gap_shared", "prophet_debated"], "c0_38d"], ["suppressed", ["gap_shut"], "c0_38s"],
			["suppressed", ["gap_shut", CASSIAN], "c0_38sh"],
			["suppressed", ["sermons_stopped", CASSIAN], "c0_38sh"], ["suppressed", ["gap_fed"], "c0_38w"]]:
		var one := s.copy()
		one.tick = 30
		EventState.edit_of(one).scheduled.clear()
		EventState.edit_of(one).flags.append_array(case[1].filter(func(fact: String) -> bool: return fact != CASSIAN))
		(one.characters[CASSIAN] as Character).hold(CASSIAN in case[1])
		ChapterArc.edit_of(one, CROWD).end(case[0], 29, Msg.make("ui.close"))
		ChapterArcs.settle_month(data, one)
		assert_eq(__due(one), [case[2]], str(case))


## The events that wait for a council.
func __due(state: GameState) -> Array:
	return state.event_state.scheduled.map(func(e: EventState.Beat) -> String: return e.event_id)
