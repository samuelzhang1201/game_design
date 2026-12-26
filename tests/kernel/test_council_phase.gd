extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## How much the council helps (CouncilPhase): orders in the first year, only concerns after it,
## and the king who has it propose orders for ever.

const LAST_GUIDED := 12

var data: DataRepository
var state: GameState


## The same troubled realm for every month asked: its people and its peace past their lines.
func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.metrics["treasury"] = 60000.0
	state.metrics["unrest"] = 55.0
	state.metrics["peasant_contentment"] = 19.0
	state.tick = LAST_GUIDED + 1


func __orders() -> Array:
	return SuggestionGenerator.new(data, ActionSystem.new(data)).generate(state, ConcernScanner.scan(state, data))


func __concerns() -> Array:
	return ConcernScanner.scan(state, data).map(func(c: Dictionary) -> String: return "%s:%s" % [c["seat"], c["metric"]])


func test_the_phases_follow_the_months() -> void:
	for month in [1, LAST_GUIDED]:
		state.tick = month
		assert_true(CouncilPhase.of(data, state).proposes, "month %d" % month)
	for month in [LAST_GUIDED + 1, 37]:
		state.tick = month
		assert_false(CouncilPhase.of(data, state).proposes, "month %d" % month)
	assert_false(CouncilPhase.begins_to_remind(data, state))
	state.tick = LAST_GUIDED + 1
	assert_true(CouncilPhase.begins_to_remind(data, state))


func test_the_rows_begin_with_the_reign_and_come_in_order() -> void:
	assert_eq(data.council_phases[0].phase, CouncilPhase.GUIDED)
	assert_lte(data.council_phases[0].from_tick, 1)
	for i in range(1, data.council_phases.size()):
		assert_gt(data.council_phases[i].from_tick, data.council_phases[i - 1].from_tick)


## The same realm in the two phases has the same concerns, and orders only in the first.
func test_the_council_reminds_and_proposes_nothing() -> void:
	var reminded := __concerns()
	assert_gt(reminded.size(), 1)
	assert_eq(__orders(), [])
	assert_true(CouncilPhase.keep(data, state, CouncilPhase.GUIDED))
	assert_eq(__concerns(), reminded)
	assert_gt(__orders().size(), 1)


## What a month's report holds is not offered any more once the king lets the council remind.
func test_the_months_proposals_leave_with_the_phase() -> void:
	CouncilPhase.keep(data, state, CouncilPhase.GUIDED)
	var report := TickReport.new()
	report.tick = state.tick
	report.concerns = ConcernScanner.scan(state, data)
	report.suggestions = __orders()
	assert_gt(SuggestionGenerator.today(data, state, report, report.concerns).size(), 0)
	CouncilPhase.keep(data, state, "")
	assert_eq(SuggestionGenerator.today(data, state, report, report.concerns).size(), 0)


func test_the_kings_choice_is_written_through_the_kernel_and_kept_by_a_save() -> void:
	session.run(&"start_campaign", [42])
	assert_false(session.run(&"keep_council_phase", ["no_such_phase"]))
	assert_false(session.run(&"keep_council_phase", [""]), "it follows the months already")
	assert_true(session.run(&"keep_council_phase", [CouncilPhase.GUIDED]))
	var kept := session.kernel.state.to_dict()
	assert_eq(GameState.from_dict(kept).council_phase_kept, CouncilPhase.GUIDED)
	kept.erase("council_phase_kept")
	assert_eq(GameState.from_dict(kept).council_phase_kept, "", "a save from before it")


func test_a_phase_the_table_no_longer_has_follows_the_months() -> void:
	state.council_phase_kept = "gone"
	assert_eq(CouncilPhase.of(data, state).phase, "assisted")


## A played month's close: the thirteenth brings the concerns and no order.
func test_the_month_that_ends_the_first_year() -> void:
	state.tick = LAST_GUIDED
	var kept := state.copy()
	kept.council_phase_kept = CouncilPhase.GUIDED
	var report := TickEngine.new(data).advance(state)
	assert_eq(report.tick, LAST_GUIDED + 1)
	assert_gt(report.concerns.size(), 0)
	assert_eq(report.suggestions, [])
	assert_gt(TickEngine.new(data).advance(kept).suggestions.size(), 0)


func test_the_council_says_so_in_its_summary() -> void:
	var report := TickReport.new()
	report.tick = state.tick
	var said := func() -> String: return " ".join(Words.each(data, state, ConversationBeats.summary_lines(report, state, data)))
	var line := "The year of learning is over"
	assert_string_contains(said.call(), line)
	CouncilPhase.keep(data, state, CouncilPhase.GUIDED)
	assert_false((said.call() as String).contains(line), "not to a king who keeps its proposals")
	CouncilPhase.keep(data, state, "")
	state.tick += 1
	assert_false((said.call() as String).contains(line), "and once only")
