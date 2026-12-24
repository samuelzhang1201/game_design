extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Purses: every move of a purse has its line, and the lines come to what the purse did.

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func __figures(state: GameState) -> Dictionary:
	var out := {}
	for purse in Purses.ALL:
		out[purse] = float(state.metrics[purse])
	return out


## Every purse at the start plus its lines is the purse at the end.
func __assert_told(before: Dictionary, months: Dictionary[String, PurseMonth], after: GameState, when: String) -> void:
	for purse in Purses.ALL:
		var moved := months[purse].moved() if months.has(purse) else 0.0
		assert_almost_eq(float(before[purse]) + moved, float(after.metrics[purse]), 0.01, "%s, %s" % [purse, when])


func test_a_move_is_counted_under_its_reason_and_the_kings_orders_apart() -> void:
	var s := CampaignFactory.new_campaign(repo, 42)
	assert_true(s.purse_month.is_empty(), "the founding is no month's gain")
	var start := __figures(s)
	Purses.move(s, "treasury", -3.0, Msg.make("world.month.carters"))
	Purses.move(s, "treasury", -4.0, Msg.make("world.month.carters"))
	Purses.move(s, "treasury", -800.0, "a gift", true)
	Purses.put(s, "grain", 12.0, Msg.make("world.month.ration"))
	Purses.move(s, "unrest", 5.0, "a riot")
	var month := s.purse_month["treasury"]
	assert_eq(month.lines.size(), 1, "one line a reason")
	assert_eq(month.gained(), -7.0, "the month without the king's own orders")
	assert_eq(month.moved(), -807.0)
	assert_eq(month.ordered[0].reason, "a gift")
	assert_false(s.purse_month.has("unrest"), "only the six purses are counted")
	__assert_told(start, s.purse_month, s, "after the moves")
	var closed := Purses.close_month(s)
	assert_eq(closed["treasury"], month)
	assert_true(s.purse_month.is_empty(), "the count begins again")


func test_a_copy_counts_for_itself() -> void:
	var s := CampaignFactory.new_campaign(repo, 42)
	Purses.move(s, "treasury", -3.0, Msg.make("world.month.carters"))
	var trial := s.copy()
	Purses.move(trial, "treasury", -4.0, Msg.make("world.month.carters"))
	assert_eq(s.purse_month["treasury"].moved(), -3.0)
	assert_eq(trial.purse_month["treasury"].moved(), -7.0)


## Months of a reign with the host in the field, a gift among them; one month is saved and loaded in its middle.
func test_every_month_with_an_army_in_the_field_adds_up() -> void:
	var s := CampaignFactory.new_campaign(repo, 42)
	var engine := TickEngine.new(repo)
	engine.advance(s)
	SuiteData.summoned(repo, s)
	var wages := false
	var fed := false
	for month in 3:
		var before := __figures(s)
		var report: TickReport = null
		for day in Calendar.DAYS_PER_TICK:
			s.pending_event = null
			if day == 10:
				Purses.move(s, "treasury", -80.0, "a gift", true)
			if day == 15:
				var saved := JSON.stringify(s.to_dict())
				var loaded := GameState.from_dict(JSON.parse_string(saved))
				assert_eq(JSON.stringify(loaded.to_dict()), saved, "a month saved in its middle keeps its count")
				s = loaded
			var out := engine.resolve_day(s)
			assert_eq(out["status"], "complete")
			if out["report"] != null:
				report = out["report"]
		assert_not_null(report, "month %d closed" % month)
		__assert_told(before, report.purses, s, "month %d" % month)
		assert_almost_eq(report.purses["treasury"].gained(), float(s.metrics["treasury"]) - float(before["treasury"]) + 80.0, 0.01,
			"the figure shown is the month's change without the king's own order")
		for line in report.purses["treasury"].lines:
			wages = wages or Msg.key_of(line.reason).contains("wages")
		for purse: String in ["strategic", "lord_strategic"]:
			for line in report.purses[purse].lines if report.purses.has(purse) else []:
				fed = fed or Msg.key_of(line.reason) == "world.month.army_supply"
	assert_true(wages, "the men's wages are a line of the month")
	assert_true(fed, "and so is what they ate")
