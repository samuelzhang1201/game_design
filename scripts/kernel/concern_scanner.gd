class_name ConcernScanner
extends RefCounted

## What the ministers worry about this month. The lines are data/council/concerns.csv:
## of a metric's rows, the first one whose months hold this tick and whose `requires`
## (TriggerDsl) holds is the one that counts. `unit` month_bill counts the line in months
## of pay and salaries; `warn` is how many points before the line the minister speaks;
## with `by_tick`, what is weighed is not the figure today but where this month's income
## leaves it on that tick (__ahead).

## The metrics of the table that are no figure of GameState.metrics: how many empty seats somebody can be
## asked to (CouncilSeats); and 1 while the crown has a town to wall and has walled none yet (TownWalls).
const EMPTY_SEATS := "empty_seats"
const OPEN_TOWNS := "open_towns"


## The concerns of the month, the gravest first: each metric past its line, the men's
## pay that empties the treasury (treasury_months) and the factions (__factions). The
## incomes are the month's own, treasury and grain; null leaves out what is counted from
## them. A concern: {seat: who speaks (speaker), metric, value, line, severity, told: its
## line in templates.csv without `concern_`}.
static func scan(state: GameState, data: DataRepository, treasury_income: Variant = null, grain_income: Variant = null) -> Array:
	var out: Array = []
	var a_month := {}
	var bill := ArmyPay.month_bill(data, state)
	if treasury_income != null:
		a_month["treasury"] = int(treasury_income) - bill
		out.append_array(treasury_months(state, data, a_month["treasury"]))
	if grain_income != null:
		a_month["grain"] = int(grain_income)
	var weighed := {}
	for row: ConcernRule in data.concerns:
		var metric := row.metric
		if weighed.has(metric) or not __counts(row, state, data):
			continue
		weighed[metric] = true
		if metric == "treasury" and not out.is_empty():
			continue   # the Steward speaks of the purse once
		var value := __value_of(metric, state, data)
		if row.by_tick > 0 and a_month.has(metric):
			value = __ahead(row, state, int(a_month[metric]))
		var speaks_at := __speaks_at(row, state, data, bill)
		if __past(row, value, speaks_at):
			out.append({"seat": speaker(state, data, row.seat), "metric": metric, "value": value,
				"line": __line(row, state, data, bill), "told": row.told,
				"severity": clampf(absf(value - speaks_at) / maxf(speaks_at, 1.0), 0.05, 1.0)})
	out.append_array(__factions(state, data))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["severity"] > b["severity"] if a["severity"] != b["severity"] else String(a["metric"]) < String(b["metric"]))
	return out


static func __value_of(metric: String, state: GameState, data: DataRepository) -> float:
	match metric:
		EMPTY_SEATS: return CouncilSeats.to_fill(data, state).size()
		OPEN_TOWNS: return float(state.town_walls.is_empty() and TownWalls.most_exposed(data, state) != "")
	return float(state.metrics[metric])


## The concerns as they stand now, from the realm as it is and the incomes of the month that
## closed: what the council says is worked out when it is said. `report` is that month's; one
## that settled no month (no line in it) is told as it was written.
static func today(state: GameState, data: DataRepository, report: TickReport) -> Array:
	if report.metric_deltas.is_empty():
		return report.concerns
	return scan(state, data, report.income("treasury"), report.income("grain"))


## The gold the bond asks for: where a month's `income` leaves the purse on the day it falls
## due, and its line. Null while no bond's line for the purse counts.
static func bond_purse(state: GameState, data: DataRepository, income: int) -> BondPurse:
	for row: ConcernRule in data.concerns:
		if row.metric == "treasury" and __counts(row, state, data):
			if row.by_tick == 0:
				return null
			var bill := ArmyPay.month_bill(data, state)
			var out := BondPurse.new()
			out.gold = int(__ahead(row, state, income - bill))
			out.line = int(__line(row, state, data, bill))
			return out
	return null


class BondPurse extends RefCounted:
	var gold := 0
	var line := 0


## Where `a_month` more each month leaves the row's metric on its `by_tick`. Once the bond's
## figures are noted (Bond.open_month), the one noted.
static func __ahead(row: ConcernRule, state: GameState, a_month: int) -> float:
	if Bond.is_noted(state):
		return state.event_state.reckoning.figures[row.metric]
	return float(state.metrics[row.metric]) + float(a_month) * float(maxi(row.by_tick - state.tick, 0))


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
	for row: ConcernRule in data.concerns:
		if row.metric == metric and __counts(row, state, data):
			return __past(row, value, __speaks_at(row, state, data, __bill_of(row, state, data)))
	return false


## The line of `metric` today, 0 when no row counts.
static func line_of(state: GameState, data: DataRepository, metric: String) -> float:
	for row: ConcernRule in data.concerns:
		if row.metric == metric and __counts(row, state, data):
			return __line(row, state, data, __bill_of(row, state, data))
	return 0.0


static func __counts(row: ConcernRule, state: GameState, data: DataRepository) -> bool:
	return state.tick >= row.from_tick and (row.to_tick == 0 or state.tick <= row.to_tick) \
		and TriggerDsl.evaluate(row.requires, state, data)


## The men's pay of a month (ArmyPay.month_bill), where the row's line counts in it. It asks every
## regiment, so a scan of all the rows asks it once.
static func __bill_of(row: ConcernRule, state: GameState, data: DataRepository) -> int:
	return ArmyPay.month_bill(data, state) if row.in_months_pay else 0


static func __line(row: ConcernRule, state: GameState, data: DataRepository, bill: int) -> float:
	return row.line * float(bill + RealmEconomy.salaries(data, state)) if row.in_months_pay else row.line


static func __speaks_at(row: ConcernRule, state: GameState, data: DataRepository, bill: int) -> float:
	return __line(row, state, data, bill) + (row.warn if row.below else -row.warn)


static func __past(row: ConcernRule, value: float, speaks_at: float) -> bool:
	return value < speaks_at if row.below else value > speaks_at


## The Steward's warning (ECONOMY_SYSTEM.md §8 step 1): at what a month leaves the
## treasury (`a_month`, its income less the men's pay), it is
## empty within steward_treasury_warn_months. `value` is the months it lasts
## (at least 1), `day` the end of the month it runs dry (a date); the sooner,
## the more severe. [] when the income covers the pay or it lasts longer.
@warning_ignore("integer_division")  # whole months, rounded up
static func treasury_months(state: GameState, data: DataRepository, a_month: int) -> Array:
	var drain := -a_month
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
		var stage := data.faction_stages[f.told].rank
		if stage < int(data.bal("concern_faction_stage")):
			continue
		for seat: String in ["chancellor", "spymaster"]:
			if state.council.has(seat) and not f.members.has(String(state.council[seat])):
				out.append({"seat": seat, "metric": "faction", "told": "faction", "faction": faction, "value": stage,
					"severity": clampf(float(stage) / float(data.faction_stages.size()), 0.05, 1.0)})
				break
	return out
