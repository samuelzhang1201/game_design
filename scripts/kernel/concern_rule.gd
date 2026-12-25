class_name ConcernRule
extends RefCounted
## When a minister worries about one of the realm's figures: a row of
## data/council/concerns.csv (ConcernScanner).

const MONTH_BILL := "month_bill"

var metric := ""
var seat := ""                  ## who speaks of it
var below := false              ## it worries under the line, else over it
var line := 0.0
var in_months_pay := false      ## `line` counts months of pay and salaries
var warn := 0.0                 ## how far before the line the minister speaks
var from_tick := 0              ## the first month it counts; 0 from the start
var to_tick := 0                ## the last one; 0 for no end
var by_tick := 0                ## weigh where this month's income leaves the figure then; 0 for today's
var requires := ""              ## TriggerDsl
var told := ""                  ## its line in templates.csv without `concern_`


static func of(row: CsvLine) -> ConcernRule:
	var out := ConcernRule.new()
	out.metric = row.text("metric")
	out.seat = row.text("seat")
	var way := row.text("way")
	if way != "below" and way != "above":
		row.wrong("way", "\"%s\" is neither below nor above" % way)
	out.below = way == "below"
	out.line = row.number("line")
	var unit := row.text("unit")
	if unit != "" and unit != MONTH_BILL:
		row.wrong("unit", "\"%s\" is no unit of a line" % unit)
	out.in_months_pay = unit == MONTH_BILL
	out.warn = row.number("warn")
	if row.text("from_tick") != "":
		out.from_tick = row.whole("from_tick")
	if row.text("to_tick") != "":
		out.to_tick = row.whole("to_tick")
	if row.text("by_tick") != "":
		out.by_tick = row.whole("by_tick")
	out.requires = row.text("requires")
	out.told = row.text("told")
	return out
