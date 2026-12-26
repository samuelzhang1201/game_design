extends GutTest
## The CHRONICLE's page (Chronicle, data/story/arc_texts.csv; docs/design/PROLOGUE_ACTS.md §7.2):
## the stories that have opened, how each stands and what moved it, and nothing the king has not
## been told. The record it reads: test_chapter_stages.gd. Whole reigns: tests/simulation/test_chapter_run.gd.
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

const BROTHER := "half_brother"
const CROWD := "hungry_crowd"
const SPEARS := "spears"
const CORINA := "char_lady_corina"
const QUEEN := "char_queen"
## What a text's condition may ask: what the king heard, said and decreed, whom he holds, the year.
const KNOWN := ["always", "heard", "flag", "law", "held", "year"]

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)
	EventState.edit_of(s).scheduled.clear()


func __answer(event_id: String, choice_id: String) -> void:
	EventState.edit_of(s).scheduled = [EventState.Beat.new(event_id, s.tick)]
	assert_eq(PendingEvent.id_of(EventSystem.new(data).roll(s)), event_id)
	assert_not_null(EventSystem.new(data).apply_choice(choice_id, s), event_id + " " + choice_id)
	s.pending_event = null


func __story(state: GameState, arc: String) -> Chronicle.Story:
	for story in Chronicle.stories(data, state):
		if story.arc == arc:
			return story
	return null


func __words(m: Variant) -> String:
	return Words.text(data, s, m)


## Every word of the page, as the player reads it.
func __read(state: GameState) -> Array:
	var out: Array = []
	for story in Chronicle.stories(data, state):
		for m: Variant in [story.title, story.stands_at, story.since, story.stands, story.help]:
			out.append(Words.text(data, state, m))
		for move in story.moves:
			out.append([move.tick, Words.text(data, state, move.came_to), Words.text(data, state, move.said)])
	return out


func test_a_story_is_on_the_page_from_the_scene_that_opens_it() -> void:
	assert_eq(Chronicle.stories(data, s), [] as Array[Chronicle.Story])
	s.tick = 7
	__answer("c0_07", "lend")
	assert_eq(Chronicle.stories(data, s).map(func(story: Chronicle.Story) -> String: return story.arc), [CROWD])
	var crowd := __story(s, CROWD)
	assert_eq(__words(crowd.title), "The Hungry Crowd")
	assert_eq(__words(crowd.stands_at), "The Hungry Gap")
	assert_eq(crowd.since, 7)
	assert_string_contains(__words(crowd.stands), "is hungry")
	assert_ne(__words(crowd.help), "")
	assert_eq(crowd.moves.size(), 1)
	assert_eq(__words(crowd.moves[0].came_to), "The Hungry Gap")
	var said := __words(crowd.moves[0].said)
	assert_true(said.begins_with(Words.story_title(data, "c0_07") + ". You said: "), said)


## The page of a reign whose brother plots unseen, with the Queen beside him, is word for word that
## of one where he does not.
func test_what_nobody_has_found_out_is_not_on_the_page() -> void:
	var pages: Array = []
	for plots: bool in [false, true]:
		var one := s.copy()
		one.tick = 20
		FactionSystem.found(data, one, BROTHER, "obstruction", 75, [CORINA, "?" + QUEEN] if plots else [CORINA])
		var f := one.factions[BROTHER]
		f.told = "obstruction"
		ChapterArcs.settle_month(data, one)
		if plots:
			FactionSystem.log_line(one, f, "stage", "", 1, Msg.make("faction.reason.stronger"))
			f.stage = "conspiracy"
		one.tick = 21
		ChapterArcs.settle_month(data, one)
		pages.append(__read(one))
	assert_eq(pages[1], pages[0])
	assert_false(str(pages[1]).contains(Words.person_name(data, s, QUEEN)))


## Who came to his brother and who left, once the king knows of them.
func test_the_brothers_people_are_what_moved_his_story() -> void:
	s.tick = 13
	FactionSystem.found(data, s, BROTHER, "petition", 60, [])
	s.factions[BROTHER].told = "petition"
	ChapterArcs.settle_month(data, s)
	s.tick = 15
	FactionSystem.enter(s, s.factions[BROTHER], CORINA, 60, false, Msg.make("faction.reason.stronger"))
	var story := __story(s, BROTHER)
	assert_false(str(story.moves.map(func(m: Chronicle.Move) -> String: return __words(m.said))).contains("Tomas"), "he leads it")
	var newest := story.moves[0]
	assert_eq(newest.tick, 15)
	assert_string_contains(__words(newest.said), Words.person_name(data, s, CORINA))


## A town the invasion takes moves the war's story while that story is open.
func test_a_lost_town_moves_the_wars_story() -> void:
	s.tick = 22
	EventState.edit_of(s).once.append("war_02e")
	ChapterArcs.settle_month(data, s)
	var was := __story(s, SPEARS).moves.size()
	s.tick = 23
	var towns := TownStores.realm_towns(data, s)
	s.town_losses.append(TownTake.Loss.lost(String(towns[0]), Play.host(data, RaidHost.ROLE_MAIN), s.absolute_day()))
	var story := __story(s, SPEARS)
	assert_eq(story.moves.size(), was + 1)
	assert_string_contains(__words(story.moves[0].said), data.burg_label(String(towns[0])))


func test_an_ended_story_says_why_and_asks_for_nothing() -> void:
	s.tick = 26
	FactionSystem.found(data, s, BROTHER, "conspiracy", 75, [CORINA])
	s.factions[BROTHER].heard["conspiracy"] = 26
	__answer("c0_32", "arrest")
	var story := __story(s, BROTHER)
	assert_true(story.ended)
	assert_eq(__words(story.stands_at), "Put Down")
	assert_eq(story.since, 26)
	assert_eq(__words(story.stands), "Duke Tomas was taken for his plot against the crown.")
	assert_eq(__words(story.help), "")
	assert_true(__words(story.moves[0].said).begins_with(Words.story_title(data, "c0_32")), "the newest first")
	assert_false(__words(story.moves[0].said).contains("taken for his plot"), "why it ended is said once")


# --- The table ----------------------------------------------------------------------

## Whatever the reign, a story at a stage has a line on how it stands and one on what to do: the last
## of each asks nothing.
func test_every_stage_has_both_its_texts() -> void:
	for stage in data.arc_stages:
		for part: String in [ArcText.STANDS, ArcText.HELP]:
			var rows := data.arc_texts.filter(func(row: ArcText) -> bool:
				return row.arc_id == stage.arc_id and row.stage == stage.stage and row.part == part)
			assert_false(rows.is_empty(), "%s %s %s" % [stage.arc_id, stage.stage, part])
			rows.sort_custom(func(a: ArcText, b: ArcText) -> bool: return a.order < b.order)
			if not rows.is_empty():
				assert_eq(rows.back().requires, "always", rows.back().words_key)


func test_a_text_asks_only_what_the_king_knows() -> void:
	var answers := " ".join(data.event_choices_all().map(func(c: EventChoice) -> String: return c.effects))
	for row in data.arc_texts:
		assert_true(data.arc_stages.any(func(stage: ArcStage) -> bool:
			return stage.arc_id == row.arc_id and stage.stage == row.stage), row.words_key + " belongs to a stage")
		for clause in row.requires.split("&"):
			var asks := clause.trim_prefix("!")
			var about := asks.get_slice("=", 0).get_slice("<", 0).get_slice(">", 0)
			assert_has(KNOWN, about, row.words_key)
			if about == "flag":
				assert_string_contains(answers, asks.trim_prefix("flag="), "an answer of the king's sets it")


## The figures a text names are its ending's own, and no slot is left open.
func test_a_text_names_the_figures_its_ending_asks_for() -> void:
	s.tick = 26
	EventState.edit_of(s).flags.append("gap_shut")
	var crowd := ChapterArc.edit_of(s, CROWD)
	for stage: String in ["gap_again", "sermons"]:
		crowd.stage = stage
		var help := __words(__story(s, CROWD).help)
		assert_string_contains(help, "39,600")
		assert_string_contains(help, "45")
		assert_string_contains(help, "6 months")
		assert_false(help.contains("{"), help)
