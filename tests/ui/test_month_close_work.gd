extends SessionTest
## What the screens do as a month closes falls into one frame, the one the day ends in. So the work is
## counted: no offer is priced before its hint is shown, and each view fills itself once.

## Counts the prices asked for.
class CountingKernel extends Kernel:
	var priced := 0

	func query(kind: StringName, args: Array = []) -> Variant:
		priced += int(kind == &"order_cost")
		return super(kind, args)


class CountingSeal extends WaxSeal:
	var filled := 0

	func refresh() -> void:
		filled += 1
		super()


class CountingTopBar extends TopBar:
	var filled := 0

	func refresh() -> void:
		filled += 1
		super()


var _kernel: CountingKernel


func before_each() -> void:
	var maker := session.kernel.campaign_maker
	_kernel = CountingKernel.new(session.kernel.data)
	_kernel.campaign_maker = maker
	session.kernel = _kernel
	session.run(&"start_campaign", [42])


func _close_a_month() -> void:
	session.run(&"next_tick")
	assert_not_null(session.kernel.current_report, "the month closed")
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])


func _court() -> CourtScreen:
	var court: CourtScreen = load("res://scenes/screens/court.tscn").instantiate()
	add_child_autofree(court)
	return court


func test_the_order_bar_asks_no_price_until_a_hint_is_shown() -> void:
	var court := _court()
	await wait_process_frames(1)
	_kernel.priced = 0
	_close_a_month()
	var offers := court.suggestion_buttons()
	assert_gt(offers.size(), 1, "the month's offers stand in the bar")
	assert_eq(_kernel.priced, 0, "and none was priced")
	court.reword()
	assert_eq(_kernel.priced, 0, "nor for another language")
	var hint := (offers[0] as OfferButton).get_tooltip()
	assert_ne(hint, "")
	assert_eq(_kernel.priced, 1, "a hint prices its own offer alone")
	assert_eq((offers[0] as OfferButton).get_tooltip(Vector2(3, 3)), hint)
	assert_eq(_kernel.priced, 1, "once, however the mouse moves over it")


## The order runs on another day than the one its offer was made on: the hint tells that day's price.
func test_a_hint_prices_the_offer_again_once_the_state_has_moved() -> void:
	var court := _court()
	_close_a_month()
	var offer := court.suggestion_buttons()[0] as OfferButton
	offer.get_tooltip()
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] += 5000.0)
	_kernel.priced = 0
	var hint := offer.get_tooltip()
	assert_eq(_kernel.priced, 1, "the state moved")
	var had: float = session.kernel.state.metrics["treasury"]
	assert_true((session.run(&"try_execute", [offer.offer["request"]]) as OrderOutcome).ok)
	var took := roundi(had - session.kernel.state.metrics["treasury"])
	if took > 0:
		assert_string_contains(hint, "Costs %d gold" % took)


func test_the_seal_and_the_top_bar_fill_themselves_once() -> void:
	var seal: CountingSeal = autofree(CountingSeal.new())
	add_child(seal)
	var bar: Node = load("res://scenes/hud/top_bar.tscn").instantiate()
	bar.set_script(CountingTopBar)
	add_child_autofree(bar)
	seal.filled = 0
	(bar as CountingTopBar).filled = 0
	session.run(&"next_tick")
	assert_eq(seal.filled, 1)
	assert_eq((bar as CountingTopBar).filled, 1)
	assert_ne((bar as CountingTopBar).delta_text("treasury"), "", "with the month that closed in it")


## A day that moved the state leaves the seal's row and the bar's month to what is left of the next frames.
func test_the_seal_and_the_months_figures_wait_for_a_share_of_a_frame() -> void:
	var seal: CountingSeal = autofree(CountingSeal.new())
	add_child(seal)
	var bar: TopBar = load("res://scenes/hud/top_bar.tscn").instantiate()
	add_child_autofree(bar)
	session.kernel.data.balance["frame_share_ms"] = 6.0
	session.frame_share = autofree(FrameShare.new(session.kernel.data))
	session.frame_share.steps_a_frame = 1
	seal.filled = 0
	assert_true(RealmEconomy.is_warm(session.kernel.data, session.kernel.state), "what costs is not the realm alone")
	bar._monthly["treasury"] = -1
	session.fixture()
	assert_eq(seal.filled, 0, "nothing in the frame of the day's end")
	assert_eq(int(bar._monthly["treasury"]), -1)
	seal.nudge()
	for i in 2:
		session.frame_share.share_out()
	assert_eq(seal.filled, 1)
	assert_eq(int(bar._monthly["treasury"]), RealmEconomy.purses(session.kernel.data, session.kernel.state).crown.tax)
	session.kernel.data.balance["frame_share_ms"] = 0.0
	session.frame_share = null
