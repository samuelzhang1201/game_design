class_name OrderPipeline
extends RefCounted
## One order end to end: execute the actions through
## ActionSystem, apply the validated world impacts through the ledger, apply
## the court reaction, charge the generic cost when a pure-impact order cost
## nothing, and write the ledger lines the screens print beneath the
## narrative — so what the court SAID and what the record SHOWS sit together.
## Kernel-pure; the Kernel command that calls it counts the change.


## What came of a typed order.
class Done:
	extends RefCounted

	## The orders that were carried out, and those that were refused.
	var executed: Array[OrderOutcome] = []
	var rejected: Array[OrderOutcome] = []
	## What moved in the world, and what the ledger struck out.
	var world_effects: Array[Effect] = []
	var world_rejected: Array[Change.OfWorld] = []
	## The generic price, where the order had no other.
	var cost_effects: Array[Effect] = []
	## The lines beneath the narrative: each a String, or a message the screen words.
	var ledger: Array = []


static func apply_order(data: DataRepository, state: GameState, engine: TickEngine,
		answer: CourtAnswer, source: String) -> Done:
	var done := Done.new()
	for req in answer.actions:
		if req.action_code == "EVENT_CHOICE":
			var answered: OrderOutcome.OfEvent = null
			if answer.event_id == PendingEvent.id_of(state.pending_event):   # another may have taken its place since
				answered = engine.events.apply_choice(String(req.params.get("choice_id", "")), state)
			if answered == null:
				done.rejected.append(OrderOutcome.refused(req.action_code, Msg.make("order.refused.no_choice_awaits")))
			else:
				done.executed.append(answered)
			continue
		var err := engine.actions.validate(req, state)
		if not Msg.is_ok(err):
			done.rejected.append(OrderOutcome.refused(req.action_code, err))
		else:
			done.executed.append(engine.actions.execute(req, state))
	for impact in answer.world:
		var out := WorldLedger.apply(data, state, impact.path, impact.delta,
			Msg.model(impact.reason), source, true)   # the model's words, as written (I18N.md §6)
		if out.moved():
			done.world_effects.append(out)
		else:
			out.path = impact.path
			done.world_rejected.append(out)
	engine.actions.apply_court_reaction(answer, state)
	# Every order carries a cost (invariant 8): an order that executed no action is
	# charged the generic row when its impacts were all gains.
	if done.executed.is_empty() and not done.world_effects.is_empty() \
			and not OrderCosts.has_cost(data, state, done.world_effects, [], {}):
		done.cost_effects = OrderCosts.charge(data, state, "generic_order", "")
	for o in done.executed:
		var line: Variant = describe_effects(o.effects, data)
		if not Msg.is_ok(line):
			done.ledger.append(Msg.make("court.ledger_line", {"notes": o.notes, "line": line}))
	if not done.world_effects.is_empty():
		done.ledger.append(describe_effects(done.world_effects, data))
	if not done.cost_effects.is_empty():
		done.ledger.append(describe_effects(done.cost_effects, data))
	# Rejected ACTIONS are already spoken by the screens ("The council cannot:
	# ..."); struck impacts have no other voice, so they are named here.
	for struck in done.world_rejected:
		done.ledger.append(Msg.make("court.clerk_struck", {"path": struck.path, "why": struck.refused}))
	return done

## "treasury -40: surveyors hired, grain +5: a gift" — every effect with its
## reason, whatever its kind, so the numbers and their causes read together.
## Each kind writes its own line (Effect.line). A message joining them.
static func describe_effects(effects: Array[Effect], data: DataRepository) -> Dictionary:
	var parts: Array = []
	for effect in effects:
		var line: Variant = effect.line(data)
		if not Msg.is_blank(line):
			parts.append(line)
	return Msg.make("court.effects", {"items": parts})

static func _name(state: GameState, id: String) -> String:
	return (state.characters[id] as Character).display_name if state.characters.has(id) else id
