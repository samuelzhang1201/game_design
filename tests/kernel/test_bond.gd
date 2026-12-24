extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The bond the king gives his council in C0-06 (Bond): its page, and what the ending says of it.

const BRANCHES := ["c0_br_ending", "c0_br_spared"]
const KEPT := {"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0}

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 9)
	s.tick = 5
	EventState.edit_of(s).scheduled.clear()
	__realm(KEPT)


func __realm(figures: Dictionary) -> void:
	for k: String in figures:
		s.metrics[k] = figures[k]


## The answers to `event_id`, id -> its effects.
func __answers(event_id: String) -> Dictionary:
	var out := {}
	for c: Dictionary in data.chapter_event_choices:
		if c["event_id"] == event_id:
			out[c["choice_id"]] = String(c["effects"])
	return out


func __give() -> void:
	EventEffects.apply(__answers("c0_06")["accept"], s, data)
	EventState.edit_of(s).scheduled.clear()
	__realm(KEPT)


## The page as the screens show it: a line's key -> its words.
func __page() -> Dictionary:
	var out := {}
	for f: Dictionary in MissiveLog.facts_of(data, s, MissiveLog.column(s, "truth")[0]):
		out[f["key"]] = Words.text(data, s, Intel.text_of(f))
	return out


func test_every_answer_to_the_dukes_offer_writes_the_page() -> void:
	for beat: String in ["c0_06", "c0_06p"]:
		var answers := __answers(beat)
		assert_eq(answers.size(), 3)
		for id: String in answers:
			var one := SuiteData.campaign(data, 9)
			var done := EventEffects.apply(answers[id], one, data)
			assert_eq(MissiveLog.column(one, "truth").size(), 1, "%s/%s" % [beat, id])
			assert_eq(MissiveLog.unseen(one), 1)
			assert_true(done.any(func(e: Effect) -> bool:
				return e is EventEffects.Deed and e.kind == "bond" and Words.text(data, one, e.reason).contains("MISSIVE")),
				"and the player is told where it lies")


func test_the_page_holds_every_line_and_the_month_it_is_read() -> void:
	__give()
	var page := __page()
	assert_eq(page.keys(), ["treasury", "grain", "unrest", "peasant_contentment", "due"])
	assert_string_contains(page["treasury"], "20,000")
	assert_string_contains(page["treasury"], "13,500")
	assert_string_contains(page["grain"], "39,600")
	assert_string_contains(page["unrest"], "25")
	assert_string_contains(page["peasant_contentment"], "45")
	assert_eq(page["due"], Words.text(data, s, Calendar.month(11)))


func test_the_page_tells_the_realm_as_it_stands() -> void:
	__give()
	__realm({"treasury": 9200.0, "unrest": 27.0})
	assert_string_contains(__page()["treasury"], "4,300 short")
	assert_string_contains(__page()["unrest"], "2 too high")
	__realm({"treasury": 13500.0})
	assert_string_contains(__page()["treasury"], "1 short", "the line itself is not past it")


func test_the_page_of_a_king_who_burned_the_mills_asks_other_lines() -> void:
	__give()
	__realm({"unrest": 30.0, "peasant_contentment": 5.0})
	assert_string_contains(__page()["unrest"], "too high")
	EventState.edit_of(s).flags.append("c0_path_suppress")
	assert_string_contains(__page()["unrest"], "35")
	assert_false(__page()["unrest"].contains("too high"))
	assert_string_contains(__page()["peasant_contentment"], "no longer")


## On every road, in every state of the four figures, what is said of the bond is what the branch
## makes of it: it breaks where the ending is the Empty Winter, and on the lines not met.
func test_what_is_said_of_the_bond_is_what_the_branch_makes_of_it() -> void:
	var figures := {"treasury": [13500.0, 13501.0], "grain": [39600.0, 39601.0], "unrest": [24.0, 30.0, 35.0],
		"peasant_contentment": [45.0, 46.0]}
	for branch: String in BRANCHES:
		for flags: Array in [[], ["c0_path_suppress"], ["c0_ledger_shown"], ["c0_path_suppress", "c0_ledger_shown"], ["c0_charter"]]:
			for t: float in figures["treasury"]:
				for g: float in figures["grain"]:
					for u: float in figures["unrest"]:
						for c: float in figures["peasant_contentment"]:
							s.missives = []
							EventState.edit_of(s).flags = flags.duplicate()
							EventState.edit_of(s).scheduled.clear()
							EventEffects.apply("bond:c0_br_ending|c0_br_spared", s, data)
							__realm({"treasury": t, "grain": g, "unrest": u, "peasant_contentment": c})
							EventEffects.apply("branch:" + branch, s, data)
							var beat := s.event_state.scheduled[0]
							var said: Dictionary = beat.note
							var burned := "c0_path_suppress" in flags
							var missed: Array = []
							if t <= 13500.0: missed.append("treasury")
							if g <= 39600.0: missed.append("grain")
							if u >= (35.0 if burned else 25.0): missed.append("unrest")
							if not burned and c <= 45.0: missed.append("contentment")
							var named: Array = said["params"].get("clauses", []).map(func(m: Dictionary) -> String:
								return String(m["params"]["figure"]["key"]).get_slice(".", 3))
							var where := "%s %s %s" % [branch, flags, [t, g, u, c]]
							if named != missed or missed.is_empty() == beat.event_id.begins_with("c0_16"):
								fail_test("%s: %s says %s, not %s" % [where, beat.event_id, named, missed])
								return
	pass_test("said as it is")


func test_the_page_keeps_the_figures_it_was_read_at() -> void:
	__give()
	__realm({"grain": 37200.0})
	EventEffects.apply("branch:c0_br_ending", s, data)
	__realm({"grain": 90000.0})
	assert_eq(MissiveLog.column(s, "truth").size(), 1, "one page")
	assert_eq(Bond.standing(s), {}, "and no bond stands")
	assert_string_contains(__page()["grain"], "37,200")
	assert_string_contains(__page()["verdict"], "2,400 short")
	assert_eq(MissiveLog.unseen(s), 1, "it lies there to be read again")


## The scene the bond ends in says what decided it, a save between the two included.
func test_the_ending_says_which_line_decided_it() -> void:
	__give()
	__realm({"grain": 37200.0, "unrest": 31.0})
	EventEffects.apply("branch:c0_br_ending", s, data)
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	s.tick += 1
	var ending := EventSystem.new(data).roll(s)
	assert_eq(ending.event_id, "c0_16")
	var said := Words.text(data, s, ending.note)
	assert_string_contains(said, "2,400 short")
	assert_string_contains(said, "6 too high")
	assert_false(said.contains("13,500"), "nothing of a line that was met")


func test_no_other_letter_pushes_the_page_off_the_board() -> void:
	__give()
	for i in int(data.bal("missive_keep_per_column")) + 5:
		MissiveLog.add(data, s, MissiveLog.make("monthly", "truth", i, MapTarget.point(Vector2.ZERO), "A letter", []))
	assert_false(Bond.standing(s).is_empty())


## The figures are noted when the month of the reckoning opens. What the king gathers, or loses,
## before he hears the matter moves neither the page nor the ending, a save between included.
func test_a_king_who_waits_past_the_reckoning_is_held_to_its_month() -> void:
	__give()
	__realm({"grain": 37200.0})
	s.tick = int(data.bal("bond_month")) - 1
	Bond.open_month(data, s)
	assert_null(s.event_state.reckoning, "not before its month")
	s.tick += 1
	Bond.open_month(data, s)
	__realm({"grain": 90000.0, "unrest": 80.0})
	s.tick += 3
	Bond.open_month(data, s)
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(s.event_state.reckoning.tick, int(data.bal("bond_month")))
	assert_string_contains(__page()["grain"], "2,400 short")
	EventEffects.apply("branch:c0_br_ending", s, data)
	assert_eq(s.event_state.scheduled[0].event_id, "c0_16")
	assert_string_contains(__page()["grain"], "37,200")
	assert_string_contains(__page()["verdict"], "2,400 short")
	assert_false(__page()["verdict"].contains("unrest"), "nor is he charged with what came after")


## He gives the bond after its month has come: the page shows the figures already noted.
func test_a_bond_given_too_late_is_read_as_that_month_left_it() -> void:
	__realm({"treasury": 9200.0})
	s.tick = int(data.bal("bond_month"))
	Bond.open_month(data, s)
	__give()
	assert_string_contains(__page()["treasury"], "4,300 short")


## Other branches of the chapter ask the realm of today, whatever was noted.
func test_only_the_bonds_branches_read_the_noted_figures() -> void:
	__give()
	s.tick = int(data.bal("bond_month"))
	Bond.open_month(data, s)
	assert_false(Bond.figures_for(s, "c0_br_ending").is_empty())
	assert_eq(Bond.figures_for(s, "c0_br_sermons"), {} as Dictionary[String, float])


## A reign begun before there was a page reads its branch as it did.
func test_a_reign_without_the_page_ends_as_it_did() -> void:
	EventEffects.apply("branch:c0_br_ending", s, data)
	assert_eq(StateRecord.save_list(s.event_state.scheduled).map(func(b: Dictionary) -> Array: return b.keys()), [["event_id", "due_tick"]])
	assert_eq(MissiveLog.column(s, "truth"), [])


## The council and the page never name two lines for one figure: on every road, from the month
## after the bond is set to its reckoning, a minister is worried by the page's own line
## (concerns.csv against chapter_branches.csv).
func test_the_council_speaks_of_the_pages_lines() -> void:
	__give()
	for flags: Array in [[], ["c0_path_suppress"]]:
		EventState.edit_of(s).flags = flags.duplicate()
		for tick in range(6, 12):
			s.tick = tick
			for l: TriggerDsl.MetricLine in Bond.lines(data, s, "c0_br_ending"):
				assert_eq(ConcernScanner.line_of(s, data, l.metric), l.bound, "%s, month %d, %s" % [l.metric, tick, flags])
