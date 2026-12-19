extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var sys: ActionSystem
var gen: SuggestionGenerator

func before_each() -> void:
	data = SuiteData.repo()
	sys = ActionSystem.new(data)
	gen = SuggestionGenerator.new(data, sys)

func test_no_concerns_when_healthy() -> void:
	var s := SuiteData.campaign(data, 42)
	assert_eq(ConcernScanner.scan(s, data).size(), 0)

func test_low_grain_flags_steward_sorted_by_severity() -> void:
	var s := SuiteData.campaign(data, 42)
	s.metrics["grain"] = 10.0     # threshold 30 -> severe
	s.metrics["treasury"] = 95.0  # threshold 100 -> mild
	var concerns := ConcernScanner.scan(s, data)
	assert_eq(concerns.size(), 2)
	assert_eq(concerns[0]["metric"], "grain")
	assert_eq(concerns[0]["seat"], "steward")
	assert_gt(concerns[0]["severity"], concerns[1]["severity"])

func test_suggestions_valid_and_bounded() -> void:
	var s := SuiteData.campaign(data, 42)
	s.metrics["grain"] = 10.0
	s.metrics["unrest"] = 55.0
	var concerns := ConcernScanner.scan(s, data)
	var sugs := gen.generate(s, concerns)
	assert_between(sugs.size(), 2, 3)
	for sug in sugs:
		assert_eq(sys.validate(sug["request"], s), Msg.ok(), sug["request"].action_code + " must validate")
		assert_false(Msg.is_blank(sug["tradeoff"]))

func test_quiet_tick_still_offers_something() -> void:
	var s := SuiteData.campaign(data, 42)
	var sugs := gen.generate(s, [])
	assert_between(sugs.size(), 2, 3)

## User request 2026-08-31: every suggestion says where it came from, so the
## conversation stage can offer only topic-raised options while the court
## order bar keeps the standing menu too.
func test_suggestions_carry_their_source() -> void:
	var s := SuiteData.campaign(data, 42)
	for sug in gen.generate(s, []):
		assert_eq(String(sug["source"]), "standing",
			"a quiet tick offers only standing-menu fillers")
	s.metrics["grain"] = 10.0
	var concern_sugs := gen.generate(s, ConcernScanner.scan(s, data))
	var found_concern := false
	for sug in concern_sugs:
		if String(sug["source"]) == "concern":
			found_concern = true
	assert_true(found_concern, "a raised concern yields concern-tagged suggestions")

## The Steward warns when the crown's month of pay, against the month's
## income, empties the treasury within steward_treasury_warn_months, with the
## month's end it runs dry (ECONOMY_SYSTEM.md §8 step 1).
func test_a_treasury_the_pay_empties_within_three_months_raises_the_steward() -> void:
	var s := SuiteData.campaign(data, 42)
	s.metrics["treasury"] = 1000.0
	var bill := ArmyPay.month_bill(data, s)
	var found: Array = ConcernScanner.scan(s, data, bill - 400).filter(func(c: Dictionary) -> bool:
		return String(c["metric"]) == "treasury_months")
	assert_eq(found.size(), 1)
	assert_eq(String(found[0]["seat"]), "steward")
	assert_eq(int(found[0]["value"]), 3)
	assert_eq(found[0]["day"], Calendar.date(s.tick + 2))
	for income: int in [bill - 300, bill]:
		assert_true(ConcernScanner.scan(s, data, income).filter(func(c: Dictionary) -> bool:
			return String(c["metric"]) == "treasury_months").is_empty(), "%d months or more" % income)
	assert_true(ConcernScanner.scan(s, data).filter(func(c: Dictionary) -> bool:
		return String(c["metric"]) == "treasury_months").is_empty(), "no income known, no warning")
