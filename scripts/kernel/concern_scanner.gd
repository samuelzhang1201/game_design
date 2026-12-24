class_name ConcernScanner
extends RefCounted

## metric -> [balance threshold key, owning seat, direction]
## direction "below" fires when value < threshold, "above" when value > threshold.
const RULES := {
	"treasury": ["concern_treasury_low", "steward", "below"],
	"grain": ["concern_grain_low", "steward", "below"],
	"unrest": ["concern_unrest_high", "chancellor", "above"],
	"church_opinion": ["concern_church_low", "chaplain", "below"],
	"army_quality": ["concern_army_low", "marshal", "below"],
	"legitimacy": ["concern_legitimacy_low", "spymaster", "below"],
}

## The concerns of the month: each RULES metric past its threshold, each empty
## seat someone can be asked to (seat_vacancies), and, when the treasury's month
## income is given, the Steward's treasury_months.
static func scan(state: GameState, data: DataRepository, treasury_income: Variant = null) -> Array:
	var out: Array = []
	if treasury_income != null:
		out.append_array(treasury_months(state, data, int(treasury_income)))
	for metric in RULES:
		var rule: Array = RULES[metric]
		var threshold := data.bal(rule[0])
		var value: float = state.metrics[metric]
		var breached := value < threshold if rule[2] == "below" else value > threshold
		if breached:
			var severity := absf(value - threshold) / maxf(threshold, 1.0)
			out.append({"seat": rule[1], "metric": metric, "value": value,
				"severity": clampf(severity, 0.05, 1.0)})
	out.append_array(seat_vacancies(state, data))
	out.sort_custom(func(a, b): return a["severity"] > b["severity"])
	return out

## The Steward's warning (ECONOMY_SYSTEM.md §8 step 1): at today's month of
## pay (ArmyPay.month_bill) against the month's `income`, the treasury is
## empty within steward_treasury_warn_months. `value` is the months it lasts
## (at least 1), `day` the end of the month it runs dry (a date); the sooner,
## the more severe. [] when the income covers the pay or it lasts longer.
@warning_ignore("integer_division")  # whole months, rounded up
static func treasury_months(state: GameState, data: DataRepository, income: int) -> Array:
	var drain := ArmyPay.month_bill(data, state) - income
	if drain <= 0:
		return []
	var warn := int(data.bal("steward_treasury_warn_months"))
	var months := maxi(1, (maxi(int(state.metrics["treasury"]), 0) + drain - 1) / drain)
	if months > warn:
		return []
	return [{"seat": "steward", "metric": "treasury_months", "value": months,
		"day": Calendar.date(state.tick + months - 1),
		"severity": clampf(float(warn + 1 - months) / float(warn), 0.05, 1.0)}]

## An empty chair with someone to ask (CourtRecruitment). The Chancellor raises
## it, and with that chair empty the first filled seat of council_seats.csv.
static func seat_vacancies(state: GameState, data: DataRepository) -> Array:
	var speaker := ""
	for seat: String in data.seats:
		if state.council.has(seat):
			speaker = seat
			break
	var out: Array = []
	if speaker == "":
		return out
	for seat: String in data.seats:
		if not CourtRecruitment.open_candidates(data, state, seat).is_empty():
			out.append({"seat": speaker, "metric": "seat_vacant", "value": 0, "vacant": seat,
				"severity": data.bal("concern_vacancy_severity")})
	return out
