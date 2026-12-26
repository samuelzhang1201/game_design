class_name OrderCost
extends WordedRow
## A row of data/realm/order_costs.csv: what an order costs the crown when it carried no cost of
## its own, or every time (`always`). `generic_order` and `EVENT_CHOICE` have one and are no orders.

const EXEMPT := "none"

var action_code := ""
var cost := ""               ## EventEffects ops; "" for an exempt one
var always := false
var gold := 0.0              ## what the ops take from the treasury
var metrics: Dictionary[String, float] = {}   ## metric -> what the ops take out of it
var opinion_seats: Array[String] = []         ## whose opinion they lower, seats or "target", in order


static func of(line: CsvLine) -> OrderCost:
	var out := OrderCost.new()
	out.action_code = line.text("action_code")
	out.always = line.flag("always")
	out.cost = line.text("cost").strip_edges()
	if out.cost == EXEMPT:
		out.cost = ""
	for op in out.cost.split(";", false):
		out.__add(op.strip_edges().split(":"))
	return out


## Gold an action's cost row would take, as a positive number (affordability).
static func gold_of(data: DataRepository, action_code: String) -> float:
	var row: OrderCost = data.order_costs.get(action_code)
	return row.gold if row != null else 0.0


## What an action's cost row takes OUT of one metric, as a positive number
## (affordability, gold_of's sibling). A pool the row draws on — the
## strategic stock, the civil stores — cannot be spent below empty, so
## ActionSystem.validate refuses the order rather than settling a negative.
static func metric_cost_of(data: DataRepository, action_code: String, metric: String) -> float:
	var row: OrderCost = data.order_costs.get(action_code)
	return row.metrics.get(metric, 0.0) if row != null else 0.0


## The ops with `target` in the place of the word "target", so that a punishment charges the
## punished.
func ops_for(target: String) -> String:
	return cost.replace(":target:", ":%s:" % target) if target != "" else cost


## The reason its gold is paid for, as the table has it.
func gold_reason() -> String:
	for op in cost.split(";", false):
		var parts := op.strip_edges().split(":", true, 2)
		if parts[0] == "gold" and parts.size() > 2:
			return parts[2]
	return ""


func __add(op: PackedStringArray) -> void:
	match op[0]:
		"gold" when op.size() > 1:
			gold += maxf(-float(op[1]), 0.0)
		"metric" when op.size() > 2:
			metrics[op[1]] = metrics.get(op[1], 0.0) + maxf(-float(op[2]), 0.0)
		"opinion" when op.size() > 2:
			if float(op[2]) < 0.0 and not op[1] in opinion_seats:
				opinion_seats.append(op[1])
