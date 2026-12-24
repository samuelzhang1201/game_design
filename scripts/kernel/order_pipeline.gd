class_name OrderPipeline
extends RefCounted
## One order end to end: execute the actions through
## ActionSystem, apply the validated world impacts through the ledger, apply
## the court reaction, charge the generic cost when a pure-impact order cost
## nothing, and write the ledger lines the screens print beneath the
## narrative — so what the court SAID and what the record SHOWS sit together.
## Kernel-pure; the Kernel command that calls it counts the change.

static func apply_order(data: DataRepository, state: GameState, engine: TickEngine,
		actions: Array, world: Array, court_reaction: Dictionary, source: String) -> Dictionary:
	var executed: Array[OrderOutcome] = []
	var rejected: Array = []
	for req: ActionRequest in actions:
		if req.action_code == "EVENT_CHOICE":
			var answered := engine.events.apply_choice(String(req.params.get("choice_id", "")), state)
			if answered == null:
				rejected.append({"request": req, "error": Msg.make("order.refused.no_choice_awaits")})
			else:
				executed.append(answered)
			continue
		var err := engine.actions.validate(req, state)
		if not Msg.is_ok(err):
			rejected.append({"request": req, "error": err})
		else:
			executed.append(engine.actions.execute(req, state))
	var world_effects: Array[Effect] = []
	var world_rejected: Array = []
	for imp in world:
		var out := WorldLedger.apply(data, state, String(imp["path"]), float(imp["delta"]),
			Msg.model(String(imp["reason"])), source)   # the model's words, as written (I18N.md §6)
		if out.moved():
			world_effects.append(out)
		else:
			world_rejected.append({"path": String(imp["path"]), "error": out.refused})
	engine.actions.apply_court_reaction(court_reaction, state)
	# Every order carries a cost (invariant 8): an order that executed no action is
	# charged the generic row when its impacts were all gains.
	var cost_effects: Array[Effect] = []
	if executed.is_empty() and not world_effects.is_empty() \
			and not OrderCosts.has_cost(data, state, world_effects, [], {}):
		cost_effects = OrderCosts.charge(data, state, "generic_order", "")
	var ledger: Array = []   # each line a String, or a message (Msg) the screen words
	for o in executed:
		var line: Variant = describe_effects(o.effects, data)
		if not Msg.is_ok(line):
			ledger.append(Msg.make("court.ledger_line", {"notes": o.notes, "line": line}))
	if not world_effects.is_empty():
		ledger.append(describe_effects(world_effects, data))
	if not cost_effects.is_empty():
		ledger.append(describe_effects(cost_effects, data))
	# Rejected ACTIONS are already spoken by the screens ("The council cannot:
	# ..."); struck impacts have no other voice, so they are named here.
	for r in world_rejected:
		ledger.append(Msg.make("court.clerk_struck", {"path": String(r["path"]), "why": r["error"]}))
	return {"executed": executed, "rejected": rejected, "world_effects": world_effects,
		"world_rejected": world_rejected, "cost_effects": cost_effects, "ledger": ledger}

## "treasury -40: surveyors hired, grain +5: a gift" — every effect with its
## reason, whatever its kind, so the numbers and their causes read together.
## Each kind of change writes its own line (Change.line). A message joining them.
static func describe_effects(effects: Array[Effect], data: DataRepository) -> Dictionary:
	var parts: Array = []
	for effect in effects:
		var line: Variant = effect.line(data)
		if not Msg.is_blank(line):
			parts.append(line)
	return Msg.make("court.effects", {"items": parts})

static func _name(state: GameState, id: String) -> String:
	return (state.characters[id] as Character).display_name if state.characters.has(id) else id
