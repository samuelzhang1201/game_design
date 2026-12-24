extends GutTest
## The chapter's close, C0-40 (docs/design/PROLOGUE_ACTS.md §5.1): when it comes, and that
## its five pages tell the reign that was played.
const SuiteData := preload("res://tests/suite_data.gd")

const LAST_MONTH := 36
const CLOSED := "chapter_closed"
const LETTER := "c0_39"

## Each page in turn: what the reign came to -> the text that tells it.
const ACT_ONE := {"c0_end_just": "c0_40j", "c0_end_compromise": "c0_40c", "c0_end_iron": "c0_40i",
	"c0_end_winter": "c0_40w"}
## The outcome, and the flag of the scene that brought it ("" for the deadline).
const BROTHER := {"reconciled|arc1_reconciled": "c0_40tr", "crushed|arc1_crushed": "c0_40tc",
	"marginalized|arc1_marginalized": "c0_40th", "marginalized|": "c0_40td", "conceded|tomas_regent": "c0_40tg",
	"unsettled|": "c0_40tu"}
const VALLEY := {"fed": "c0_40vf", "co_opted": "c0_40vg", "suppressed": "c0_40vs"}
## The outcome, and whether the enemy still holds a town.
const WEST := {"border_lost|held": "c0_40wl", "border_lost|": "c0_40wr", "border_burned|": "c0_40wb",
	"spears_turned|": "c0_40wt", "spears_never_came|": "c0_40wn"}
const NORTH := {"north_acknowledged": "c0_40np", "emperor_answered": "c0_40ne", "letter_unanswered": "c0_40ns"}

var data: DataRepository
var s: GameState
var events: EventSystem


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 40)
	EventState.edit_of(s).scheduled.clear()
	s.pending_event = null
	events = EventSystem.new(data)


## A reign whose stories have all ended, one mix of outcomes.
func __reign(act_one: String, brother: String, valley: String, west: String, north: String) -> GameState:
	var one := s.copy()
	one.tick = 35
	var flags := EventState.edit_of(one).flags
	flags.append_array([act_one, north])
	if brother.get_slice("|", 1) != "":
		flags.append(brother.get_slice("|", 1))
	for ending: Array in [["half_brother", brother.get_slice("|", 0)], ["hungry_crowd", valley], ["spears", west.get_slice("|", 0)]]:
		ChapterArc.edit_of(one, ending[0]).end(ending[1], 30, Msg.make("ui.close"))
		ChapterArc.edit_of(one, ending[0]).tell(31)
	if west.get_slice("|", 1) == "held":
		var host: String = EnemyAi.hosts_in(data, one, "main|reserve")[0]
		one.occupations["a_town"] = Occupation.make("a_town", "raider", "player", "", host, "", 0, {})
	return one


## Opens the close and answers it to its end, or for `most` pages: the beats in their order.
func __read(state: GameState, most := 9) -> Array[String]:
	var out: Array[String] = []
	ChapterArcs.settle_month(data, state)
	events.roll(state)
	while state.pending_event != null and out.size() < most:
		var id := state.pending_event.event_id
		out.append(id)
		events.apply_choice(state.pending_event.choices[0].choice_id, state)
	return out


## A page hears only its own story, so each page's outcomes are opened once and are not
## mixed with each other.
func test_every_outcome_has_its_page() -> void:
	var pages: Array[Dictionary] = [ACT_ONE, BROTHER, VALLEY, WEST, NORTH]
	for page in pages.size():
		for outcome: String in pages[page]:
			var came: Array = pages.map(func(p: Dictionary) -> String: return p.keys()[0])
			came[page] = outcome
			var told := __read(__reign.callv(came), page + 1)
			assert_eq(told.slice(page), [pages[page][outcome]] as Array[String], outcome)


func test_one_council_reads_the_five_pages_in_order() -> void:
	var one := __reign("c0_end_just", "reconciled|arc1_reconciled", "fed", "spears_turned|", "emperor_answered")
	assert_eq(__read(one), ["c0_40j", "c0_40tr", "c0_40vf", "c0_40wt", "c0_40ne"] as Array[String])
	assert_has(one.event_state.flags, CLOSED)


## Pages that can stand in one close share no sentence, in either language; nor does a page
## with the line its answer brings.
func test_no_sentence_is_said_twice() -> void:
	var pages: Array[Array] = [ACT_ONE.values(), BROTHER.values(), VALLEY.values(), WEST.values(), NORTH.values()]
	for lang: String in ["", "zh"]:
		var scenes: Dictionary = data.event_scenes if lang == "" else StorySource.load_all_scenes(StorySource.locale_root(lang))
		var said := {}   # sentence -> the page it stands on
		for page in pages.size():
			for id: String in pages[page]:
				assert_true(scenes.has(id), "%s has a text (%s)" % [id, lang])
				for sentence: String in String(scenes.get(id, "")).replace("。", ".").split(".", false):
					var bare := sentence.strip_edges()
					if bare.length() < 4:
						continue
					assert_true(int(said.get(bare, page)) == page, "said on two pages: " + bare)
					said[bare] = page


## It waits for the last story to end, and for the chain's own beats, and comes once.
func test_it_comes_once_when_all_is_told() -> void:
	var open := __reign("c0_end_just", "reconciled|arc1_reconciled", "fed", "spears_turned|", "emperor_answered")
	open.arcs.erase("half_brother")
	EventState.edit_of(open).drop_flag("arc1_reconciled")
	ChapterArcs.settle_month(data, open)
	assert_eq(__waiting(open), [], "a story is still open")

	var one := __reign("c0_end_just", "reconciled|arc1_reconciled", "fed", "spears_turned|", "emperor_answered")
	EventState.edit_of(one).schedule(LETTER, 36)
	ChapterArcs.settle_month(data, one)
	assert_eq(__waiting(one), [LETTER], "the letter is still to come")
	EventState.edit_of(one).scheduled.clear()
	one.tick = 28
	ChapterArcs.settle_month(data, one)
	assert_eq(__waiting(one), [], "not before its month")
	one.tick = 34
	ChapterArcs.settle_month(data, one)
	assert_eq(__waiting(one), ["c0_40j"])
	one = GameState.from_dict(JSON.parse_string(JSON.stringify(one.to_dict())))
	ChapterArcs.settle_month(data, one)
	assert_eq(__waiting(one), ["c0_40j"], "it waits for its council already, after a load too")
	assert_eq(__read(one).size(), 5)
	one.tick = 35
	ChapterArcs.settle_month(data, one)
	assert_eq(__waiting(one), [], "once")


## Where the last month ends a story, that story's scene and the close share its council.
func test_the_last_month_still_closes_the_chapter() -> void:
	var one := __reign("c0_end_winter", "unsettled|", "suppressed", "border_lost|", "letter_unanswered")
	one.arcs.erase("hungry_crowd")
	one.tick = LAST_MONTH
	one.metrics.merge({"grain": 0.0, "unrest": 80.0}, true)
	assert_eq(__read(one), ["c0_38w", "c0_40w", "c0_40tu", "c0_40vs", "c0_40wr", "c0_40ns"] as Array[String])


## The close and the lost game have their cards, which wait for pictures.
func test_the_cards_of_the_close_and_of_the_lost_game() -> void:
	var pictured := func(card: String) -> Dictionary:
		var rows := data.chapter_cards.filter(func(row: Dictionary) -> bool: return row["card_id"] == card)
		assert_eq(rows.size(), 1, card)
		return rows[0] if not rows.is_empty() else {"requires": "never"}
	var close: Dictionary = pictured.call("close")
	var lost: Dictionary = pictured.call("lost")
	assert_false(TriggerDsl.evaluate(close["requires"], s, data))
	assert_false(TriggerDsl.evaluate(lost["requires"], s, data))
	EventState.edit_of(s).raise_flag(CLOSED)
	assert_true(TriggerDsl.evaluate(close["requires"], s, data))
	assert_false(TriggerDsl.evaluate(lost["requires"], s, data))


func __waiting(state: GameState) -> Array:
	return state.event_state.scheduled.map(func(beat: EventState.Beat) -> String: return beat.event_id)
