extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## One order end to end: actions, world impacts, the
## court reaction, the cost rule, and the ledger lines the screens print.

var data: DataRepository
var state: GameState
var engine: TickEngine

func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	engine = TickEngine.new(data)
	engine.advance(state)
	state.pending_event = null

## The court's answer applied to the realm.
func _apply(actions: Array[ActionRequest], world: Array[CourtAnswer.Impact] = []) -> OrderPipeline.Done:
	var answer := CourtAnswer.new()
	answer.actions = actions
	answer.world = world
	answer.event_id = PendingEvent.id_of(state.pending_event)
	return OrderPipeline.apply_order(data, state, engine, answer, "order")

func test_actions_and_impacts_apply_and_print() -> void:
	var grain: float = state.metrics["grain"]
	var out := _apply([ActionRequest.make("SPY_MISSION")], [CourtAnswer.Impact.new("metrics.grain", 10.0, "a gift of grain")])
	assert_eq(out.executed.size(), 1)
	assert_eq(state.metrics["grain"], grain + 10.0)
	assert_eq(out.world_effects.size(), 1)
	assert_true(out.cost_effects.is_empty(), "the action's own gold was the cost")
	var joined := "\n".join(Words.each(data, state, out.ledger))
	assert_string_contains(joined, "civil goods +10")
	assert_string_contains(joined, "a gift of grain")
	assert_string_contains(joined, "treasury")

func test_a_pure_impact_order_without_a_cost_is_charged_the_generic_cost() -> void:
	var gold: float = state.metrics["treasury"]
	var out := _apply([], [CourtAnswer.Impact.new("metrics.peasant_contentment", 2.0, "a feast")])
	assert_eq(out.cost_effects.size(), 1)
	assert_lt(state.metrics["treasury"], gold)
	assert_string_contains("\n".join(Words.each(data, state, out.ledger)), "clerks")

func test_a_pure_impact_order_with_a_cost_is_not_charged_twice() -> void:
	var gold: float = state.metrics["treasury"]
	_apply([], [CourtAnswer.Impact.new("metrics.treasury", -20.0, "alms")])
	assert_eq(state.metrics["treasury"], gold - 20.0)

func test_rejected_impacts_and_actions_are_reported() -> void:
	var out := _apply([ActionRequest.make("LAW_SET", {"law": "tax_rate", "value": 99})], [CourtAnswer.Impact.new("metrics.grain", 1.0, "")])
	assert_eq(out.rejected.size(), 1, "the illegal value is rejected by validate")
	assert_eq(out.world_rejected.size(), 1, "the ledger refuses an impact with no reason")
	assert_string_contains("\n".join(Words.each(data, state, out.ledger)), "struck")

func test_event_choice_rides_through_the_pipeline() -> void:
	engine.events._fire("ev_01", state)
	var choice: String = state.pending_event.choices[0].choice_id
	var out := _apply([ActionRequest.make("EVENT_CHOICE", {"choice_id": choice})])
	assert_eq(out.executed[0].action_code, "EVENT_CHOICE")
	assert_null(state.pending_event)

func test_world_impacts_are_logged_with_their_source() -> void:
	_apply([], [CourtAnswer.Impact.new("military.kingdoms.player_realm.cavalry", -20.0, "horses sold")])
	assert_eq(String(state.world_log[-1].source), "order")
	assert_eq(state.world_log[-1].reason, Msg.model("horses sold"), "the model's words, as written")
