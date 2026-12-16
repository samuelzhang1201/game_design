class_name EventEffects
extends RefCounted
## Executes an event choice's effect ops (spec §4.1). Deterministic, no RNG.

## `reason_label`: FIX 2(a) — when non-empty (EventSystem.apply_choice passes
## the resolved choice's label), metric/gold results carry it as "reason" so
## the conversation and court screens can narrate them the same way
## ActionSystem outcomes already are (see ConversationScene._on_event_choice /
## CourtScreen's outcome logging). Left "" for callers (e.g. direct unit tests)
## that don't need narration; those results simply omit the "reason" key, as
## before this fix.
static func apply(ops: String, state: GameState, data: DataRepository,
		reason_label: Variant = "") -> Array:
	var results: Array = []
	for raw in ops.split(";", false):
		var op := raw.strip_edges()
		if op == "":
			continue
		var p := op.split(":")
		match p[0]:
			"metric":
				# metric:<name>:<delta>[:<reason>] — an op's own reason wins
				# over the choice label, so a cost row can say why.
				# A law's rate mirror moves only with a decree (law:<code>:<value>):
				# moved here it would change the display and no province's rate.
				if p[1] in LawSystem.METRIC_OF.values():
					push_error("EventEffects: metric:%s moves a law's mirror alone; a law changes by law:<code>:<value>" % p[1])
					continue
				state.metrics[p[1]] =float(state.metrics.get(p[1], 0.0)) + float(p[2])
				var r := {"kind": "metric", "metric": p[1], "delta": float(p[2])}
				if p.size() > 3 and p[3] != "":
					r["reason"] = p[3]
				elif not Msg.is_blank(reason_label):
					r["reason"] = reason_label
				results.append(r)
			"gold":
				# gold:<amount>[:<reason>]
				state.metrics["treasury"] = float(state.metrics["treasury"]) + float(p[1])
				var r2 := {"kind": "metric", "metric": "treasury", "delta": float(p[1])}
				if p.size() > 2 and p[2] != "":
					r2["reason"] = p[2]
				elif not Msg.is_blank(reason_label):
					r2["reason"] = reason_label
				results.append(r2)
			"law":
				# law:<code>:<value>[:<reason>] — a law's value, or a range
				# law's signed step (+1) clamped to its range; decreed and in
				# force everywhere at once, for an event is no courier
				# (LawSystem.impose).
				var l := LawSystem.impose(data, state, p[1], p[2] if p.size() > 2 else "")
				if l.has("error"):
					push_error("EventEffects: %s" % [l["error"]])
				else:
					var lr := {"kind": "law", "law": p[1], "value": String(l["value"]),
						"was": String(l["was"]), "reason": p[3] if p.size() > 3 and p[3] != "" \
							else (reason_label if not Msg.is_blank(reason_label) else Msg.make("outcome.event_changed_law"))}
					if String(LawSystem.def(data, p[1])["kind"]) == "range":
						lr["delta"] = float(int(String(l["value"])) - int(String(l["was"])))
					results.append(lr)
			"world":
				# world:<path>:<delta>:<reason> — any ledger field (spec
				# §2); the ledger clamps, logs, and refuses the unlisted.
				var w := WorldLedger.apply(data, state, p[1], float(p[2]),
					p[3] if p.size() > 3 else reason_label, "event")
				if w.has("error"):
					push_error("EventEffects: %s" % [w["error"]])
				else:
					results.append({"kind": "world", "path": w["path"], "delta": w["delta"],
						"reason": w["reason"]})
			"attribute":
				# attribute:<who>:<name>:<delta>:<reason> — a role-level metric.
				var who := _resolve(p[1], state)
				if who != "":
					state.characters[who].change_attribute(p[2], int(p[3]), p[4], state.tick)
					results.append({"kind": "attribute", "character_id": who, "attribute": p[2],
						"delta": int(p[3]), "reason": p[4]})
			"opinion":
				var id := _resolve(p[1], state)
				if id != "":
					state.characters[id].change_opinion(int(p[2]), p[3], state.tick)
					results.append({"kind": "opinion", "character_id": id,
						"delta": int(p[2]), "reason": p[3]})
			"rel":
				# rel:<from>:<to>:<delta>:<reason> — a relationship shock
				# between two roles (seat codes resolve like opinion's do).
				var rf := _resolve(p[1], state)
				var rt := _resolve(p[2], state)
				if rf != "" and rt != "":
					RelationshipGraph.adjust(state, rf, rt, float(p[3]), p[4], state.tick)
					results.append({"kind": "relationship", "from": rf, "to": rt,
						"delta": float(p[3]), "reason": p[4]})
			"schedule":
				state.event_state["scheduled"].append(
					{"event_id": p[1], "due_tick": state.tick + int(p[2])})
				results.append({"kind": "schedule", "event_id": p[1]})
			"branch":
				# branch:<branch_id> — a scripted chapter's fork
				# (data/story/chapter_branches.csv): schedule the FIRST rule whose
				# `requires` holds, in the table's own order. The rule
				# carries its own delay, so the chapter's calendar lives in
				# the table and not in every choice that reaches it. Every
				# table ends in an `always` rule, so a branch cannot
				# dead-end; a missing table is a loud error, not silence.
				var rules: Array = data.chapter_branches.get(p[1], [])
				if rules.is_empty():
					push_error("EventEffects: no branch table: " + p[1])
				var taken := ""
				for rule: Dictionary in rules:
					if TriggerDsl.evaluate(String(rule["requires"]), state, data):
						taken = String(rule["event_id"])
						state.event_state["scheduled"].append({"event_id": taken,
							"due_tick": state.tick + int(rule["ticks"])})
						break
				if taken == "":
					push_error("EventEffects: branch %s matched no rule" % p[1])
				else:
					results.append({"kind": "branch", "branch_id": p[1], "event_id": taken})
			"flag":
				if not p[1] in state.event_state["flags"]:
					state.event_state["flags"].append(p[1])
				results.append({"kind": "flag", "flag": p[1]})
			"clear_flag":
				# clear_flag:<name> — a standing fact has stopped being true
				# (a prisoner let out of the cells).
				(state.event_state["flags"] as Array).erase(p[1])
				results.append({"kind": "clear_flag", "flag": p[1]})
			"leave_court":
				# leave_court:<who>:<reason> — a person goes from the court: the
				# council seat they hold falls vacant and no place of the court
				# finds them (LocationSystem.occupants). They stay a character.
				# A person already gone stays gone: no second result.
				var gone := _resolve(p[1], state)
				if gone != "" and not Character.LEFT_COURT in state.characters[gone].flags:
					var c: Character = state.characters[gone]
					var left: String = c.seat
					c.flags.append(Character.LEFT_COURT)
					if String(state.council.get(left, "")) == gone:
						state.council.erase(left)
					c.seat = ""
					results.append({"kind": "leave_court", "character_id": gone, "seat": left, "reason": p[2]})
			"promise":
				var id2 := _resolve(p[1], state)
				if id2 != "":
					state.promises.append({"character_id": id2, "promise_code": p[2],
						"made_tick": state.tick, "tick_due": state.tick + int(p[3]),
						"status": "open"})
					results.append({"kind": "promise", "character_id": id2})
			_:
				push_error("EventEffects: unknown op: " + op)
	return results

static func _resolve(key: String, state: GameState) -> String:
	if state.characters.has(key):
		return key
	if state.council.has(key):
		return String(state.council[key])
	return ""
