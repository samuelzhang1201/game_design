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
	var executed: Array = []
	var rejected: Array = []
	for req: ActionRequest in actions:
		if req.action_code == "EVENT_CHOICE":
			var ev_out := engine.events.apply_choice(String(req.params.get("choice_id", "")), state)
			if ev_out.is_empty():
				rejected.append({"request": req, "error": Msg.make("order.refused.no_choice_awaits")})
			else:
				executed.append({"action_code": "EVENT_CHOICE", "ok": true,
					"effects": ev_out["effects"], "notes": String(ev_out["label"]),
					"drift": ev_out["drift"], "event_id": String(ev_out["event_id"]),
					"choice_id": String(ev_out["choice_id"]), "pose": String(ev_out["pose"])})
			continue
		var err := engine.actions.validate(req, state)
		if not Msg.is_ok(err):
			rejected.append({"request": req, "error": err})
		else:
			executed.append(engine.actions.execute(req, state))
	var world_effects: Array = []
	var world_rejected: Array = []
	for imp in world:
		var out := WorldLedger.apply(data, state, String(imp["path"]), float(imp["delta"]),
			Msg.model(String(imp["reason"])), source)   # the model's words, as written (I18N.md §6)
		if out.has("error"):
			world_rejected.append({"path": String(imp["path"]), "error": out["error"]})
		else:
			out["kind"] = "world"
			world_effects.append(out)
	engine.actions.apply_court_reaction(court_reaction, state)
	# Every order carries a cost (invariant 8): an order that executed no action is
	# charged the generic row when its impacts were all gains.
	var cost_effects: Array = []
	if executed.is_empty() and not world_effects.is_empty() \
			and not OrderCosts.has_cost(data, state, world_effects, [], {}):
		cost_effects = OrderCosts.charge(data, state, "generic_order", "")
	var ledger: Array = []   # each line a String, or a message (Msg) the screen words
	for o in executed:
		var line: Variant = describe_effects(o["effects"], data)
		if not Msg.is_ok(line):
			ledger.append(Msg.make("court.ledger_line", {"notes": o["notes"], "line": line}))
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
## A law moved by an event reads "Tariff rate 3 → 4: <reason>"; a decree's
## own line (ActionSystem's "law" pseudo-metric) is its reason alone, which
## already names the law and its value. A message joining the parts.
static func describe_effects(effects: Array, data: DataRepository) -> Dictionary:
	var parts: Array = []
	for e in effects:
		var delta := float(e.get("delta", 0.0))
		var what: Variant = ""
		match String(e.get("kind", "metric")):
			"metric":
				var m := String(e.get("metric", ""))
				if m == "promise":
					continue
				if m == "law":
					parts.append(e.get("reason", ""))
					continue
				what = Msg.make("court.effect_what.field", {"field_lower": WorldLedger.label_of(data, "metrics." + m)})
			"law":
				var p := {"law_label": String(e.get("law", "")), "was": String(e.get("was", "")),
					"value": String(e.get("value", "")), "reason": e.get("reason", "")}
				parts.append(Msg.make("court.effect_law", p) if Msg.is_blank(p["reason"]) \
					else Msg.make("court.effect_law_reason", p))
				continue
			"loan", "departure":   # its reason says it whole
				parts.append(e["reason"])
				continue
			"commitment":
				what = Msg.make("court.effect_what.commitment", {"character": String(e.get("character_id", ""))})
			"opinion":
				what = Msg.make("court.effect_what.opinion", {"character": String(e.get("character_id", ""))})
			"attribute":
				what = Msg.make("court.effect_what.attribute", {"character": String(e.get("character_id", "")), "attribute_lower": WorldLedger.label_of(data, "attribute.%s.%s" % [e.get("character_id", ""), e.get("attribute", "")])})
			"relationship":
				what = Msg.make("court.effect_what.relationship", {"character_from": String(e.get("from", "")), "character_to": String(e.get("to", ""))})
			"world":
				what = Msg.make("court.effect_what.field", {"field_lower": WorldLedger.label_of(data, String(e.get("path", "")))})
			_:
				continue
		var num := (("%+d" % roundi(delta)) if delta == floorf(delta) else ("%+.1f" % delta)).replace("-", "−")
		var reason: Variant = e.get("reason", "")
		parts.append(Msg.make("court.effect", {"what": what, "num": num}) if Msg.is_blank(reason) \
			else Msg.make("court.effect_reason", {"what": what, "num": num, "reason": reason}))
	return Msg.make("court.effects", {"items": parts})

static func _name(state: GameState, id: String) -> String:
	return (state.characters[id] as Character).display_name if state.characters.has(id) else id
