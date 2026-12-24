class_name ConcernScanner
extends RefCounted

## What the ministers worry about this month. The lines are data/council/concerns.csv:
## of a metric's rows, the first one whose months hold this tick and whose `requires`
## (TriggerDsl) holds is the one that counts. `unit` month_bill counts the line in months
## of pay and salaries; `warn` is how many points before the line the minister speaks;
## with `by_tick`, what is weighed is not the figure today but where this month's income
## leaves it on that tick.
const MONTH_BILL := "month_bill"
## The one metric of the table that is no figure of GameState.metrics: how many empty seats
## somebody can be asked to (CouncilSeats).
const EMPTY_SEATS := "empty_seats"


## The concerns of the month, the gravest first: each metric past its line, the men's
## pay that empties the treasury (treasury_months) and the factions (__factions). The
## incomes are the month's own, treasury and grain; null leaves out what is counted from
## them. A concern: {seat: who speaks (speaker), metric, value, line, severity, told: its
## line in templates.csv without `concern_`}.
static func scan(state: GameState, data: DataRepository, treasury_income: Variant = null, grain_income: Variant = null) -> Array:
	var out: Array = []
	if treasury_income != null:
		out.append_array(treasury_months(state, data, int(treasury_income)))
	var a_month := {}
	if treasury_income != null:
		a_month["treasury"] = int(treasury_income) - ArmyPay.month_bill(data, state)
	if grain_income != null:
		a_month["grain"] = int(grain_income)
	var weighed := {}
	for row: Dictionary in data.concerns:
		var metric := String(row["metric"])
		if weighed.has(metric) or not __counts(row, state, data):
			continue
		weighed[metric] = true
		if metric == "treasury" and not out.is_empty():
			continue   # the Steward speaks of the purse once
		var value := float(CouncilSeats.to_fill(data, state).size() if metric == EMPTY_SEATS else state.metrics[metric])
		if String(row["by_tick"]) != "" and a_month.has(metric):
			value += float(a_month[metric]) * float(maxi(int(row["by_tick"]) - state.tick, 0))
		if __past(row, value, state, data):
			var speaks_at := __speaks_at(row, state, data)
			out.append({"seat": speaker(state, data, String(row["seat"])), "metric": metric, "value": value,
				"line": __line(row, state, data), "told": String(row["told"]),
				"severity": clampf(absf(value - speaks_at) / maxf(speaks_at, 1.0), 0.05, 1.0)})
	out.append_array(__factions(state, data))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["severity"] > b["severity"] if a["severity"] != b["severity"] else String(a["metric"]) < String(b["metric"]))
	return out


## Who speaks for `seat`: its own minister, or with the chair empty the first filled seat
## of council_seats.csv. `seat` itself when nobody sits.
static func speaker(state: GameState, data: DataRepository, seat: String) -> String:
	if state.council.has(seat):
		return seat
	for other: String in data.seats:
		if state.council.has(other):
			return other
	return seat


## Whether `value` of `metric` would worry a minister today.
static func worries(state: GameState, data: DataRepository, metric: String, value: float) -> bool:
	for row: Dictionary in data.concerns:
		if row["metric"] == metric and __counts(row, state, data):
			return __past(row, value, state, data)
	return false


## The line of `metric` today, 0 when no row counts.
static func line_of(state: GameState, data: DataRepository, metric: String) -> float:
	for row: Dictionary in data.concerns:
		if row["metric"] == metric and __counts(row, state, data):
			return __line(row, state, data)
	return 0.0


static func __counts(row: Dictionary, state: GameState, data: DataRepository) -> bool:
	return state.tick >= int(row["from_tick"]) and (String(row["to_tick"]) == "" or state.tick <= int(row["to_tick"])) \
		and TriggerDsl.evaluate(String(row["requires"]), state, data)


static func __line(row: Dictionary, state: GameState, data: DataRepository) -> float:
	var line := float(row["line"])
	return line * float(ArmyPay.month_bill(data, state) + TickEngine.salaries(data, state)) if row["unit"] == MONTH_BILL else line


static func __speaks_at(row: Dictionary, state: GameState, data: DataRepository) -> float:
	return __line(row, state, data) + (float(row["warn"]) if row["way"] == "below" else -float(row["warn"]))


static func __past(row: Dictionary, value: float, state: GameState, data: DataRepository) -> bool:
	var speaks_at := __speaks_at(row, state, data)
	return value < speaks_at if row["way"] == "below" else value > speaks_at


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
	return [{"seat": speaker(state, data, "steward"), "metric": "treasury_months", "told": "treasury_months", "value": months,
		"day": Calendar.date(state.tick + months - 1),
		"severity": clampf(float(warn + 1 - months) / float(warn), 0.05, 1.0)}]


## A faction at concern_faction_stage or above, by the stage the king was told of: the
## Chancellor speaks of it, or the Spymaster where there is no Chancellor or the Chancellor
## stands in it. Who stands in it says nothing, seen in it or not.
static func __factions(state: GameState, data: DataRepository) -> Array:
	var out: Array = []
	var ids: Array = state.factions.keys()
	ids.sort()
	for faction: String in ids:
		var f := state.factions[faction]
		if not f.stands() or f.told == "" or not data.factions.has(faction):
			continue
		var stage := int(data.faction_stages[f.told]["stage"])
		if stage < int(data.bal("concern_faction_stage")):
			continue
		for seat: String in ["chancellor", "spymaster"]:
			if state.council.has(seat) and not f.members.has(String(state.council[seat])):
				out.append({"seat": seat, "metric": "faction", "told": "faction", "faction": faction, "value": stage,
					"severity": clampf(float(stage) / float(data.faction_stages.size()), 0.05, 1.0)})
				break
	return out
