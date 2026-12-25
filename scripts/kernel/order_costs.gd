class_name OrderCosts
extends RefCounted
## Every order carries a cost. A cost is a metric moved
## against its good direction, an opinion / relationship / attribute loss, or
## a world field moved against its good direction. Tone deltas and the kept
## promise pseudo-effect do not count. When an order carried none of its own,
## the action's row in data/realm/order_costs.csv is charged. Kernel-pure.

static func snapshot_opinions(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for id: String in state.characters:
		out[id] = (state.characters[id] as Character).opinion
	return out

## True when anything in the order was a loss for the crown.
static func has_cost(data: DataRepository, state: GameState, effects: Array[Effect], drift: Array[Change.OfOpinion],
		opinions_before: Dictionary) -> bool:
	for effect in effects:
		if effect.is_loss(data):
			return true
	for opinion in drift:
		if opinion.is_loss(data):
			return true
	for id in opinions_before:
		if state.characters.has(id) \
				and (state.characters[id] as Character).opinion < int(opinions_before[id]):
			return true
	return false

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

## Whose opinion an action's cost row takes: the seats (or "target") its
## opinion ops name, in row order, so a screen can mark an option that costs
## the goodwill of the one proposing it.
static func opinion_seats_of(data: DataRepository, action_code: String) -> Array[String]:
	var row: OrderCost = data.order_costs.get(action_code)
	if row == null:
		return []
	return row.opinion_seats

## Rows marked always=1 are charged every time, beside the action's own costs.
static func always(data: DataRepository, action_code: String) -> bool:
	var row: OrderCost = data.order_costs.get(action_code)
	return row != null and row.always

## Apply the action's cost row; `target` replaces the literal "target" in an
## op so CHARACTER_PUNISH can charge the punished. [] for exempt actions.
static func charge(data: DataRepository, state: GameState, action_code: String,
		target: String) -> Array[Effect]:
	var row: OrderCost = data.order_costs.get(action_code)
	if row == null or row.cost == "":
		return []
	return EventEffects.apply(row.ops_for(target), state, data, "", row.line_of("cost"))

## The guarantee: charge the row when the order carried no cost of its own
## (always rows are charged by ActionSystem regardless). Charged results are
## appended to `effects` so narration prints them like any other effect.
static func ensure(data: DataRepository, state: GameState, effects: Array[Effect], drift: Array[Change.OfOpinion],
		opinions_before: Dictionary, action_code: String, target: String) -> Array[Effect]:
	if has_cost(data, state, effects, drift, opinions_before):
		return []
	var charged := charge(data, state, action_code, target)
	effects.append_array(charged)
	return charged
