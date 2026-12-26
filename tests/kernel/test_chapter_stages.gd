extends GutTest
## How far the chapter's stories have come and what moved them (ChapterArcs,
## data/story/arc_stages.csv, arc_moves.csv; docs/design/PROLOGUE_ACTS.md §1a), and that the
## record holds nothing the king has not been told. How they end: test_chapter_arcs.gd.
const SuiteData := preload("res://tests/suite_data.gd")

const BROTHER := "half_brother"
const CROWD := "hungry_crowd"
const SPEARS := "spears"
const CASSIAN := "char_prophet_cassian"
const TOMAS := "char_duke_tomas"

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)
	EventState.edit_of(s).scheduled.clear()


## `event_id` before the king, unanswered.
func __open(event_id: String) -> void:
	EventState.edit_of(s).scheduled = [EventState.Beat.new(event_id, s.tick)]
	assert_eq(PendingEvent.id_of(EventSystem.new(data).roll(s)), event_id)


func __answer(event_id: String, choice_id: String) -> void:
	__open(event_id)
	assert_not_null(EventSystem.new(data).apply_choice(choice_id, s), event_id + " " + choice_id)
	s.pending_event = null


func __moves(arc: String) -> Array:
	return StateRecord.save_list(s.arcs[arc].moves) if s.arcs.has(arc) else []


func test_a_story_opens_with_the_answer_to_its_scene() -> void:
	s.tick = 6
	ChapterArcs.settle_month(data, s)
	assert_eq(ChapterArcs.stage_of(s, CROWD), "")
	__open("c0_07")
	s.tick = 7
	ChapterArcs.settle_month(data, s)
	assert_eq(ChapterArcs.stage_of(s, CROWD), "", "a scene that waits for the king has told him nothing")
	EventSystem.new(data).apply_choice("lend", s)
	assert_eq(ChapterArcs.stage_of(s, CROWD), "hungry_gap")
	assert_eq(__moves(CROWD), [{"tick": 7, "event_id": "c0_07", "choice_id": "lend", "stage": "hungry_gap"}])
	assert_eq(s.arcs[CROWD].stage_tick(), 7)


## An earlier choice counts from the start: it is in the record before the story opens.
func test_an_answer_moves_a_story_before_it_opens_and_after() -> void:
	s.tick = 4
	__answer("c0_06", "revoke")
	assert_eq(__moves(BROTHER), [{"tick": 4, "event_id": "c0_06", "choice_id": "revoke"}])
	assert_eq(ChapterArcs.stage_of(s, BROTHER), "")
	s.tick = 5
	__answer("c0_08", "grant_tithe")
	assert_eq(__moves(BROTHER).size(), 1, "this answer is not about him")
	assert_eq(__moves(CROWD).size(), 1)


## The stage is the one the king was told of, which goes back as well as on.
func test_the_brothers_stage_is_the_one_the_king_was_told_of() -> void:
	s.tick = 13
	FactionSystem.found(data, s, BROTHER, "grumbling", 60, [])
	ChapterArcs.settle_month(data, s)
	assert_false(s.arcs.has(BROTHER), "nobody has told him")
	var f := s.factions[BROTHER]
	f.told = "grumbling"
	ChapterArcs.settle_month(data, s)
	assert_eq(__moves(BROTHER), [{"tick": 13, "stage": "grumbling", "reason": Msg.make("data.arc_stage.half_brother.1.reason")}])
	s.tick = 16
	FactionSystem.log_line(s, f, "stage", "", 1, Msg.make("faction.reason.stronger"))
	f.stage = "petition"
	f.told = "petition"
	ChapterArcs.settle_month(data, s)
	s.tick = 17
	ChapterArcs.settle_month(data, s)
	FactionSystem.log_line(s, f, "stage", "", -1, Msg.make("faction.reason.weaker"))
	f.stage = "grumbling"
	f.told = "grumbling"
	ChapterArcs.settle_month(data, s)
	assert_eq(__moves(BROTHER).slice(1), [{"tick": 16, "stage": "petition", "reason": Msg.make("faction.reason.stronger")},
		{"tick": 17, "stage": "grumbling", "reason": Msg.make("faction.reason.weaker")}])


## A conspiracy that nobody has found leaves no trace: the record of such a reign is that of one
## whose faction never went so far.
func test_a_conspiracy_nobody_found_is_not_in_the_record() -> void:
	var records: Array = []
	for stage: String in ["obstruction", "conspiracy"]:
		var one := s.copy()
		one.tick = 20
		FactionSystem.found(data, one, BROTHER, "obstruction", 75, ["char_lady_corina", "?char_queen"])
		var f := one.factions[BROTHER]
		f.told = "obstruction"
		ChapterArcs.settle_month(data, one)
		if stage == "conspiracy":
			FactionSystem.log_line(one, f, "stage", "", 1, Msg.make("faction.reason.stronger"))
			f.stage = stage
		for month in range(21, 30):
			one.tick = month
			ChapterArcs.settle_month(data, one)
		assert_eq(ChapterArcs.stage_of(one, BROTHER), "obstruction")
		records.append(StateRecord.save_table(one.arcs))
	assert_eq(records[0], records[1])


## He hears of it in the scene, though nobody writes him a letter (the Queen told him), and sees
## it fall back.
func test_a_conspiracy_found_out_is_the_stage_from_that_answer_on() -> void:
	s.tick = 26
	FactionSystem.found(data, s, BROTHER, "conspiracy", 75, ["char_lady_corina", "char_lord_edgar"])
	var f := s.factions[BROTHER]
	f.told = "obstruction"
	f.heard["conspiracy"] = 26
	ChapterArcs.settle_month(data, s)
	__open("c0_32q")
	assert_eq(ChapterArcs.stage_of(s, BROTHER), "obstruction")
	EventSystem.new(data).apply_choice("confront", s)
	assert_eq(ChapterArcs.stage_of(s, BROTHER), "conspiracy")
	assert_eq(__moves(BROTHER).back(), {"tick": 26, "event_id": "c0_32q", "choice_id": "confront", "stage": "conspiracy"})
	f = s.factions[BROTHER]
	f.stage = "obstruction"
	ChapterArcs.settle_month(data, s)
	assert_eq(ChapterArcs.stage_of(s, BROTHER), "obstruction")


## What came in the days before an answer is not that answer's doing.
func test_a_stage_that_came_before_the_answer_keeps_its_own_reason() -> void:
	s.tick = 27
	FactionSystem.found(data, s, BROTHER, "petition", 75, [])
	s.factions[BROTHER].told = "petition"
	__answer("c0_33", "home")
	assert_eq(__moves(BROTHER), [{"tick": 27, "stage": "petition", "reason": Msg.make("data.arc_stage.half_brother.2.reason")},
		{"tick": 27, "event_id": "c0_33", "choice_id": "home"}])


## The scene that ends a story ends it as it is answered, and an ended story moves no more.
func test_an_answer_that_ends_a_story_closes_it_at_once() -> void:
	s.tick = 26
	FactionSystem.found(data, s, BROTHER, "conspiracy", 75, ["char_lady_corina"])
	s.factions[BROTHER].heard["conspiracy"] = 26
	__answer("c0_32", "arrest")
	assert_eq(ChapterArcs.outcome_of(s, BROTHER), "crushed")
	assert_eq(s.arcs[BROTHER].tick, 26)
	assert_eq(s.arcs[BROTHER].moves.back().choice_id, "arrest")
	var was := __moves(BROTHER)
	s.tick = 27
	ChapterArcs.settle_month(data, s)
	__answer("c0_33", "home")
	assert_eq(__moves(BROTHER), was)
	assert_eq(ChapterArcs.outcome_of(s, CROWD), "", "the others go on")


func test_an_answer_ends_no_story_before_its_first_month() -> void:
	s.tick = 12
	EventState.edit_of(s).flags.append("border_lost")
	__answer("c0_12", "nothing")
	assert_eq(ChapterArcs.outcome_of(s, SPEARS), "")


func test_the_record_is_saved_as_it_stands() -> void:
	s.tick = 7
	__answer("c0_07", "lend")
	s.tick = 13
	FactionSystem.found(data, s, BROTHER, "petition", 60, [])
	s.factions[BROTHER].told = "petition"
	ChapterArcs.settle_month(data, s)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(StateRecord.save_table(back.arcs), StateRecord.save_table(s.arcs))
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	assert_eq(back.arcs[CROWD].moves[0].choice_id, "lend")


## A save from before the stages were kept has each story at its stage from the next month on.
func test_an_earlier_save_finds_its_stages() -> void:
	s.tick = 15
	EventState.edit_of(s).once.append_array(["c0_07", "war_02e", "c0_21"])
	ChapterArcs.settle_month(data, s)
	assert_eq(ChapterArcs.stage_of(s, CROWD), "hungry_gap")
	assert_eq(__moves(SPEARS), [{"tick": 15, "stage": "muster", "reason": Msg.make("data.arc_stage.spears.2.reason")}])


# --- The tables ---------------------------------------------------------------------

## Every row names a story, scenes and answers that there are, and each story has stages.
func test_the_tables_name_what_there_is() -> void:
	var arcs := ChapterArcs.ids(data)
	var choices := {}
	for choice in data.event_choices_all():
		(choices.get_or_add(choice.event_id, []) as Array).append(choice.choice_id)
	for row in data.arc_moves:
		assert_has(arcs, row.arc_id)
		for event_id in row.events:
			assert_has(choices, event_id)
			for choice_id in row.choices:
				assert_has(choices[event_id], choice_id, event_id)
	for arc in arcs:
		assert_true(data.arc_stages.any(func(row: ArcStage) -> bool: return row.arc_id == arc), arc)
	for row in data.arc_stages:
		assert_has(arcs, row.arc_id)
		for clause in row.requires.split("&"):
			if clause.begins_with("heard="):
				for event_id in clause.trim_prefix("heard=").split("|"):
					assert_true(data.events_by_id.has(event_id) and data.events_by_id[event_id].once, event_id)
					assert_true(data.arc_moves.any(func(m: ArcAnswers) -> bool:
						return m.arc_id == row.arc_id and event_id in m.events and m.choices.is_empty()),
						"a scene that brings a stage moves the story whatever the king answers: " + event_id)


## A stage is told by a scene the king has answered or by what he was told of a faction. A clause
## that reads the faction itself may only stand beside one of those.
func test_a_stage_asks_only_what_the_king_was_told() -> void:
	for row in data.arc_stages:
		var clauses := Array(row.requires.split("&"))
		assert_true(clauses[0].begins_with("heard=") or clauses[0].begins_with("faction_told="), row.requires)
		assert_true(clauses.slice(1).all(func(c: String) -> bool: return c.begins_with("faction>=")), row.requires)
		if row.arc_id == BROTHER:
			assert_has(data.faction_stages, row.stage)


## The answers that move a story are those that touch what its ends read: for the first the Duke's
## opinion of the king, his faction and the flags, for the others the flags and Cassian himself. A
## scene told once the story has ended (arc_beats.csv) moves it no more.
func test_no_answer_that_moves_a_story_is_left_out() -> void:
	var afterwards: Array = []
	for beat in data.arc_beats:
		afterwards.append_array((data.chapter_branches[beat.branch] as Array[BranchRule]).map(
			func(rule: BranchRule) -> String: return rule.event_id))
	var flags := {}   # arc -> the flags its ends read, or its faction's strength
	var note := func(arc: String, requires: String) -> void:
		for clause in requires.split("&"):
			if "flag=" in clause:
				(flags.get_or_add(arc, []) as Array).append(clause.trim_prefix("!").trim_prefix("flag="))
	for rule in data.chapter_arcs:
		note.call(rule.arc_id, rule.requires)
	for given in data.faction_leverage:
		note.call(given.faction_id, given.requires)
	for choice in data.event_choices_all().filter(func(c: EventChoice) -> bool:
			return not c.event_id.begins_with("ev_") and not c.event_id in afterwards):
		var ops := Array(choice.effects.split(";")).map(func(op: String) -> String: return op.strip_edges())
		for arc: String in ChapterArcs.ids(data):
			var touches := ops.any(func(op: String) -> bool:
				if op.begins_with("flag:"):
					return op.trim_prefix("flag:") in flags[arc]
				if arc == CROWD:
					return op.begins_with("hold:" + CASSIAN) or op.begins_with("free:" + CASSIAN)
				return arc == BROTHER and (op.begins_with("opinion:" + TOMAS + ":") or op.begins_with("faction_") \
					and op.get_slice(":", 1) == BROTHER and not op.begins_with("faction_found")))
			if touches:
				assert_true(data.arc_moves.any(func(row: ArcAnswers) -> bool:
					return row.arc_id == arc and row.has(choice.event_id, choice.choice_id)),
					"%s: %s %s" % [arc, choice.event_id, choice.choice_id])
