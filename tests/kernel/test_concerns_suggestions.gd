extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var sys: ActionSystem
var gen: SuggestionGenerator

func before_each() -> void:
	data = SuiteData.repo()
	sys = ActionSystem.new(data)
	gen = SuggestionGenerator.new(data, sys)

## A state past the first year that no line of concerns.csv is crossed in, under a king who has
## the council propose orders for ever.
func __healthy() -> GameState:
	var s := SuiteData.campaign(data, 42)
	s.tick = 14
	s.council_phase_kept = CouncilPhase.GUIDED
	s.metrics["treasury"] = 60000.0
	s.metrics["grain"] = 60000.0
	TownWalls.begin(data, s, TownWalls.most_exposed(data, s))   # a wall is ordered: the Marshal is quiet
	return s


func __metrics(concerns: Array) -> Array:
	return concerns.map(func(c: Dictionary) -> String: return c["metric"])


func __keys(sugs: Array) -> Array:
	return sugs.map(func(s: Dictionary) -> String: return SuggestionGenerator.order_key(s["request"]))


func test_no_concerns_when_healthy() -> void:
	var s := __healthy()
	assert_eq(ConcernScanner.scan(s, data).size(), 0)

func test_low_grain_flags_steward_sorted_by_severity() -> void:
	var s := __healthy()
	s.metrics["grain"] = 10.0
	s.metrics["church_opinion"] = 34.0
	var concerns := ConcernScanner.scan(s, data)
	assert_eq(concerns.size(), 2)
	assert_eq(__metrics(concerns), ["grain", "church_opinion"])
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

## Every suggestion says where it came from, so the
## conversation stage can offer only topic-raised options while the court
## order bar keeps the standing menu too.
func test_suggestions_carry_their_source() -> void:
	var s := __healthy()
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


## The people have a voice: under the line the Chaplain speaks of their contentment, and
## two ministers bring two ways to mend it.
func test_unhappy_people_are_heard_and_answered() -> void:
	var s := __healthy()
	s.metrics["peasant_contentment"] = 19.0
	var concerns := ConcernScanner.scan(s, data)
	assert_eq(__metrics(concerns), ["peasant_contentment"])
	assert_eq(String(concerns[0]["seat"]), "chaplain")
	var sugs := gen.generate(s, concerns)
	assert_eq(__keys(sugs), ["LAW_SET:grain_ration:release", "LAW_SET:justice_severity:2"])
	assert_eq(sugs.map(func(x: Dictionary) -> String: return x["seat"]), ["chaplain", "chancellor"])


## An empty chair keeps nothing quiet: the first filled seat speaks for it.
func test_an_empty_seats_concern_is_spoken_by_another() -> void:
	var s := __healthy()
	s.council.erase("chancellor")
	s.metrics["unrest"] = 37.0
	var concerns := ConcernScanner.scan(s, data)
	assert_eq(__metrics(concerns), ["unrest", "empty_seats"])
	for concern: Dictionary in concerns:
		assert_eq(String(concern["seat"]), "marshal")
	for sug: Dictionary in gen.generate(s, concerns):
		assert_true(s.council.has(String(sug["seat"])), "%s is spoken by someone at the table" % sug["pitch_key"])


## While the bond stands, a store is weighed by where this month's income leaves it on
## the day of the reckoning, and the peace is spoken of before the bond's line.
func test_the_bond_is_measured_by_where_the_month_leads() -> void:
	var s := __healthy()
	s.tick = 8
	s.metrics["grain"] = 30000.0
	s.metrics["unrest"] = 21.0
	assert_eq(__metrics(ConcernScanner.scan(s, data, null, 4000)), ["unrest"], "30,000 and three months of 4,000 is enough")
	var short := ConcernScanner.scan(s, data, null, 1000).filter(func(c: Dictionary) -> bool: return c["metric"] == "grain")
	assert_eq(int(short[0]["value"]), 33000)
	assert_eq(int(short[0]["line"]), 39600)
	EventState.edit_of(s).flags.append("c0_path_suppress")
	assert_eq(__metrics(ConcernScanner.scan(s, data, null, 4000)), [], "the iron bond asks for less peace")


## The bond's lines are those its reckoning reads (chapter_branches.csv, c0_br_ending).
func test_the_bonds_lines_are_the_reckonings() -> void:
	var asked := {}
	for rule: BranchRule in data.chapter_branches["c0_br_ending"]:
		for clause: String in rule.requires.split("&"):
			for sign: String in [">", "<"]:
				if sign in clause and not "=" in clause:
					asked[clause.get_slice(sign, 0) + ":" + clause.get_slice(sign, 1)] = true
	var spoken := {}
	for row: ConcernRule in data.concerns:
		if row.told.ends_with("_bond"):
			spoken["%s:%d" % [row.metric, int(row.line)]] = true
	assert_eq(spoken, asked)


## An order proposed last month rests, whether or not the king took it; the menu turns over.
func test_no_advice_stands_two_months_running() -> void:
	var s := __healthy()
	s.metrics["peasant_contentment"] = 19.0
	var before: Array = []
	for month in 8:
		var sugs := gen.generate(s, ConcernScanner.scan(s, data))
		assert_between(sugs.size(), 2, 3)
		for key: String in __keys(sugs):
			assert_false(key in before, "month %d proposes %s again" % [month, key])
		before = __keys(sugs)
		SuggestionGenerator.remember(s, sugs)
		s.tick += 1
	var back := GameState.from_dict(s.to_dict())
	assert_eq(back.advice, s.advice, "a save keeps what was proposed")


## Every line a concern or an order is spoken with is in the templates, with its reply.
func test_every_concern_and_order_has_its_words() -> void:
	var words := {}
	for row: TemplateLine in data.templates:
		words[row.key] = true
	for row: ConcernRule in data.concerns:
		assert_true(words.has("concern_" + row.told), row.told)
	var s := __healthy()
	var pitches: Array = gen._standing_menu(s)
	for metric: String in ["grain", "treasury", "unrest", "peasant_contentment", "church_opinion", "army_quality", "legitimacy"]:
		pitches += gen._candidates_for({"metric": metric, "value": 1000.0, "line": 5000.0}, s)
	s.council.erase("chancellor")
	pitches += gen._candidates_for({"metric": ConcernScanner.EMPTY_SEATS}, s)
	pitches += gen._candidates_for({"metric": ConcernScanner.OPEN_TOWNS}, s)
	for sug: Dictionary in pitches:
		for kind: String in ["pitch_", "reply_"]:
			assert_true(words.has(kind + String(sug["pitch_key"])), kind + String(sug["pitch_key"]))
		assert_true(words.has("outcome_" + (sug["request"] as ActionRequest).action_code))
		assert_ne(tr(String(sug["tradeoff"]["key"])), String(sug["tradeoff"]["key"]))


## What an order is said to cost (ActionSystem.cost_of) is what it takes, for every order
## the council can propose, and a gold figure in its words is what the treasury moves by.
func test_every_proposal_costs_what_it_says() -> void:
	var s := __healthy()
	var pitches: Array = gen._standing_menu(s)
	for metric: String in ["grain", "treasury", "unrest", "peasant_contentment", "church_opinion", "army_quality", "legitimacy"]:
		pitches += gen._candidates_for({"metric": metric, "value": 1000.0, "line": 5000.0}, s)
	s.council.erase("chancellor")   # and those who can be asked to an empty seat, from month 14
	s.tick = 14
	pitches += gen._candidates_for({"metric": ConcernScanner.EMPTY_SEATS}, s)
	pitches += gen._candidates_for({"metric": ConcernScanner.OPEN_TOWNS}, s)
	var bought := false
	for sug: Dictionary in pitches:
		var request: ActionRequest = sug["request"]
		var what := SuggestionGenerator.order_key(request)
		var before := s.fingerprints()
		var cost := sys.cost_of(request, s)
		assert_eq(s.fingerprints(), before, what + ": asking changed nothing")
		if cost == null:
			assert_false(Msg.is_ok(sys.validate(request, s)), what)
			continue
		var after := s.copy()
		sys.execute(request, after)
		var moved := roundi(after.metrics["treasury"] - s.metrics["treasury"])
		assert_eq(int(cost.paid.get("treasury", 0)), maxi(-moved, 0), what)
		var said: Dictionary = sug["tradeoff"]["params"]
		if said.has("gold"):
			assert_eq(String(said["gold"]), Msg.grouped(absi(moved)), what)
		if request.action_code == "GOODS_BUY":
			bought = true
			assert_eq(String(said["goods"]), Msg.grouped(roundi(after.metrics["grain"] - s.metrics["grain"])), what)
	assert_true(bought, "grain was among them")


func test_a_refused_order_has_no_cost() -> void:
	var s := __healthy()
	var request := ActionRequest.make(CourierOrder.Decree.ACTION, {"law": "grain_ration", "value": LawSystem.decreed(data, s, "grain_ration")})
	assert_null(sys.cost_of(request, s), "the law stands there already")
