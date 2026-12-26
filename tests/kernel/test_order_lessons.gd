extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## What a minister explains of the king's first order of a kind (OrderLessons), and when nobody does.

var data: DataRepository
var state: GameState
var told: Array[OrderLessons.Said] = []


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.metrics["treasury"] = 60000.0
	state.metrics["lord_gold"] = 60000.0
	session.use_data(data)
	session.run(&"adopt_state", [state])
	told = []
	session.on(&"order_explained", __hear)


func after_each() -> void:
	session.off(&"order_explained", __hear)
	TranslationServer.set_locale("en")
	super()


func __hear(lesson: OrderLessons.Said) -> void:
	told.append(lesson)


func __order(code: String, params := {}) -> OrderOutcome:
	var outcome: OrderOutcome = session.run(&"try_execute", [ActionRequest.make(code, params)])
	assert_true(outcome.ok, "%s: %s" % [code, outcome.error])
	return outcome


func __words(lesson: OrderLessons.Said) -> String:
	return " ".join(Words.each(data, session.kernel.state,
		ConversationBeats.lesson_lines(lesson, session.kernel.state, data)))


func test_the_first_relief_is_explained_from_what_it_moved() -> void:
	__order("ROYAL_RELIEF")
	assert_eq(told.size(), 1)
	assert_eq(told[0].speaker, session.kernel.state.council["chaplain"])
	var words := __words(told[0])
	assert_string_contains(words, "treasury down %s" % Msg.grouped(int(data.bal("relief_gold"))))
	assert_string_contains(words, "peasant contentment up %d" % int(data.bal("relief_contentment")))
	assert_string_contains(words, "%d months" % data.actions["ROYAL_RELIEF"].cooldown_ticks)
	TranslationServer.set_locale("zh")
	assert_string_contains(__words(told[0]), "国库少了%s" % Msg.grouped(int(data.bal("relief_gold"))))


func test_only_the_first_of_a_kind_is_explained() -> void:
	__order("GOODS_BUY", {"pool": "civil", "gold": 100})
	__order("GOODS_BUY", {"pool": "civil", "gold": 200})
	assert_eq(told.size(), 1)


## Another law is another kind where it has a row; the laws without one share the general one.
func test_each_law_with_a_row_is_a_kind_of_its_own() -> void:
	__order("LAW_SET", {"law": "tax_rate", "value": "4"})
	__order("LAW_SET", {"law": "tournaments", "value": "on"})
	__order("LAW_SET", {"law": "wear_badges", "value": "on"})
	assert_eq(told.map(func(l: OrderLessons.Said) -> String: return l.kind), ["LAW_tax_rate", "LAW_tournaments"],
		"a law without a row is explained only as the first law of all")


func test_nobody_explains_once_the_council_only_reminds() -> void:
	session.fixture(func(s: GameState) -> void: s.tick = 13)
	__order("ROYAL_RELIEF")
	assert_eq(told, [])
	session.run(&"keep_council_phase", [CouncilPhase.GUIDED])
	__order("GOODS_BUY", {"pool": "civil", "gold": 100})
	assert_eq(told.size(), 1, "kept in Guided, the council goes on explaining")


func test_a_refused_order_is_not_explained() -> void:
	var outcome: OrderOutcome = session.run(&"try_execute", [ActionRequest.make("GOODS_BUY", {"pool": "civil", "gold": -1})])
	assert_false(outcome.ok)
	assert_eq(told, [])


func test_the_minister_who_proposed_it_explains_it() -> void:
	var report := TickReport.new()
	report.suggestions = [{"seat": "marshal", "request": ActionRequest.make("ROYAL_RELIEF")}]
	var outcome := OrderOutcome.new("ROYAL_RELIEF")
	assert_eq(OrderLessons.of(data, state, report, {}, outcome).speaker, state.council["marshal"])
	assert_eq(OrderLessons.of(data, state, null, {}, outcome).speaker, state.council["chaplain"])


## Nothing is said to have moved that the order did not move.
func test_an_order_that_moved_nothing_says_no_figures() -> void:
	var lesson := OrderLessons.of(data, state, null, {}, OrderOutcome.new("ROYAL_RELIEF"))
	assert_eq(lesson.changes, [])


func test_it_names_whom_the_order_pleased_and_displeased() -> void:
	var outcome := OrderOutcome.new("ROYAL_RELIEF")
	var marshal: String = state.council["marshal"]
	var steward: String = state.council["steward"]
	outcome.drift = [Change.OfOpinion.new(marshal, -4), Change.OfOpinion.new(steward, 3),
		Change.OfOpinion.new(state.council["chaplain"], 9)]
	var lines := OrderLessons.of(data, state, null, {}, outcome).changes
	assert_eq(lines, [Msg.make("court.lesson.pleased", {"character": steward}),
		Msg.make("court.lesson.displeased", {"character": marshal})])


## An order the council learns to propose needs its explanation in the same change.
func test_whatever_the_council_can_propose_has_a_row_and_a_line() -> void:
	var generator := SuggestionGenerator.new(data, ActionSystem.new(data))
	var asked: Array = generator._standing_menu(state)
	for rule: ConcernRule in data.concerns:
		if rule.metric != "faction":
			asked += generator._candidates_for({"metric": rule.metric, "seat": rule.seat, "value": 0.0, "line": 5000.0}, state, 0)
	assert_gt(asked.size(), 12)
	for sug: Dictionary in asked:
		var req: ActionRequest = sug["request"]
		assert_not_null(OrderLessons.row_of(data, req.action_code, req.params), "%s %s" % [req.action_code, req.params])
	for order in [FactionOrders.SPLIT, FactionOrders.NEGOTIATE]:
		assert_not_null(OrderLessons.row_of(data, order, {}), order)


func test_every_row_names_an_order_a_seat_and_a_line() -> void:
	for row in data.order_lessons:
		assert_true(data.actions.has(row.order), row.order)
		assert_true(data.seats.has(row.seat), row.seat)
		assert_true(data.templates.any(func(line: TemplateLine) -> bool: return line.key == "lesson_" + row.lesson), row.lesson)
		assert_eq(OrderLessons.row_of(data, row.order, {row.param: row.value}), row, "%s is reached" % row.lesson)
		if row.param == OrderLesson.LAW:
			assert_true(data.laws.has(row.value), row.value)
