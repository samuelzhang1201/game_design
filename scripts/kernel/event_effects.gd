class_name EventEffects
extends RefCounted
## Executes an event choice's effect ops. Deterministic, no RNG.

## `reason_label`: when non-empty (EventSystem.apply_choice passes
## the resolved choice's label), metric/gold results carry it as "reason" so
## the conversation and court screens can narrate them the same way
## ActionSystem outcomes already are (see ConversationScene._on_event_choice /
## CourtScreen's outcome logging). Left "" for callers (e.g. direct unit tests)
## that don't need narration; those results simply omit the "reason" key.
## `line`: the key the ops' own reasons stand under in the translation table
## (DataRepository.ops_line), so an op's reason is the message `<line>.<n>`, n the
## op's place in `ops`; "" for ops no table mirrors, whose reasons are handed as written.
static func apply(ops: String, state: GameState, data: DataRepository,
		reason_label: Variant = "", line: String = "") -> Array:
	var results: Array = []
	var n := -1
	for raw in ops.split(";", false):
		var op := raw.strip_edges()
		if op == "":
			continue
		n += 1
		var p := op.split(":")
		var why: Variant = __reason(p, line, n)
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
				if not Msg.is_blank(why):
					r["reason"] = why
				elif not Msg.is_blank(reason_label):
					r["reason"] = reason_label
				results.append(r)
			"gold":
				# gold:<amount>[:<reason>]
				state.metrics["treasury"] = float(state.metrics["treasury"]) + float(p[1])
				var r2 := {"kind": "metric", "metric": "treasury", "delta": float(p[1])}
				if not Msg.is_blank(why):
					r2["reason"] = why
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
						"was": String(l["was"]), "reason": why if not Msg.is_blank(why) \
							else (reason_label if not Msg.is_blank(reason_label) else Msg.make("outcome.event_changed_law"))}
					if String(LawSystem.def(data, p[1])["kind"]) == "range":
						lr["delta"] = float(int(String(l["value"])) - int(String(l["was"])))
					results.append(lr)
			"decree":
				# decree:<law>:<value> — the council decrees a law, as the LAWS
				# screen's order does (ActionSystem.send_decree): the order's price,
				# and couriers who bring it into force place by place. It is the
				# answer to a matter before the council, so nothing refuses it: not
				# the law's cooldown (which starts again), not a short treasury,
				# not the value that already stands (it is proclaimed again).
				var to := LawSystem.canonical(data, p[1], p[2] if p.size() > 2 else "")
				if not LawSystem.allowed(data, p[1], to):
					push_error("EventEffects: no such law or value: " + op)
					continue
				results.append_array(OrderCosts.charge(data, state, LawSystem.ACTION, ""))
				var sent := ActionSystem.send_decree(data, state, p[1], to)
				for paid: Dictionary in sent["paid"]:
					results.append({"kind": "metric"}.merged(paid, true))
				results.append({"kind": "decree", "law": p[1], "value": to, "was": sent["was"],
					"couriers": sent["couriers"], "days": sent["days"], "reason": sent["reason"]})
			"world":
				# world:<path>:<delta>:<reason> — any ledger field; the
				# ledger clamps, logs, and refuses the unlisted.
				var w := WorldLedger.apply(data, state, p[1], float(p[2]),
					why if not Msg.is_blank(why) else reason_label, "event")
				if w.has("error"):
					push_error("EventEffects: %s" % [w["error"]])
				else:
					results.append({"kind": "world", "path": w["path"], "delta": w["delta"],
						"reason": w["reason"]})
			"attribute":
				# attribute:<who>:<name>:<delta>:<reason> — a role-level metric.
				var who := _resolve(p[1], state)
				if who != "":
					state.characters[who].change_attribute(p[2], int(p[3]), why, state.tick)
					results.append({"kind": "attribute", "character_id": who, "attribute": p[2],
						"delta": int(p[3]), "reason": why})
			"opinion":
				var id := _resolve(p[1], state)
				if id != "":
					state.characters[id].change_opinion(int(p[2]), why, state.tick)
					results.append({"kind": "opinion", "character_id": id,
						"delta": int(p[2]), "reason": why})
			"rel":
				# rel:<from>:<to>:<delta>:<reason> — a relationship shock
				# between two roles (seat codes resolve like opinion's do).
				var rf := _resolve(p[1], state)
				var rt := _resolve(p[2], state)
				if rf != "" and rt != "":
					RelationshipGraph.adjust(state, rf, rt, float(p[3]), why, state.tick)
					results.append({"kind": "relationship", "from": rf, "to": rt,
						"delta": float(p[3]), "reason": why})
			"loan":
				# loan:<pay|renew|default> — the answer to a lender who calls in
				# his loan (CrownLoans.to_call): paid today as at its term, given
				# new terms, or refused. Nothing where the loan is gone by now.
				var loan := CrownLoans.to_call(state)
				if not loan.is_empty():
					results.append_array(__answer_loan(data, state, loan, p[1]))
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
				# dead-end by accident: a rule that names no event opens
				# nothing, and says so. A missing table is a loud error.
				var rules: Array = data.chapter_branches.get(p[1], [])
				if rules.is_empty():
					push_error("EventEffects: no branch table: " + p[1])
				var taken := {}
				for rule: Dictionary in rules:
					if TriggerDsl.evaluate(String(rule["requires"]), state, data):
						taken = rule
						break
				if taken.is_empty():
					push_error("EventEffects: branch %s matched no rule" % p[1])
				elif String(taken["event_id"]) != "":
					state.event_state["scheduled"].append({"event_id": String(taken["event_id"]),
						"due_tick": state.tick + int(taken["ticks"])})
					results.append({"kind": "branch", "branch_id": p[1], "event_id": String(taken["event_id"])})
			"flag":
				if not p[1] in state.event_state["flags"]:
					state.event_state["flags"].append(p[1])
				results.append({"kind": "flag", "flag": p[1]})
			"hazard":
				# hazard:<kind> — the kind laid over the player realm's manors
				# whose chief good is one of its goods, for its months
				# (Hazards.lay_over_goods; a lean year, PROLOGUE_ACTS.md §3.4).
				var laid := Hazards.lay_over_goods(data, state, p[1])
				if laid != "":
					results.append({"kind": "hazard", "hazard_id": laid})
			"manor_work":
				# manor_work:<building> — the building begun at the crown's best
				# site for it (ManorBuildings.first_site), its goods paid by the
				# lord's stores as MANOR_BUILD pays them. Nothing where no site
				# is left or the stores fall short.
				var site := ManorBuildings.first_site(data, state, p[1])
				var goods := int(float((data.manor_buildings.get(p[1], {}) as Dictionary).get("civil_cost", 0)))
				if site >= 0 and float(state.metrics["lord_civil"]) >= float(goods) \
						and ManorBuildings.start_work(data, state, site, p[1], Msg.make("manor.reason.begun")):
					state.metrics["lord_civil"] = float(state.metrics["lord_civil"]) - float(goods)
					results.append({"kind": "metric", "metric": "lord_civil", "delta": -float(goods),
						"reason": Msg.make("outcome.manor.build_paid", {"building": p[1], "manor": site})})
					results.append({"kind": "manor_work", "manor": site, "building": p[1]})
			"show_manor":
				# show_manor:<building> — names the manor the screen should open:
				# the crown's best site for the building, else its first grain
				# manor. Changes no state.
				var shown := ManorBuildings.first_site(data, state, p[1])
				var fields := ManorBuildings.grain_manors(data, state)
				if shown < 0 and not fields.is_empty():
					shown = int(fields[0])
				if shown >= 0:
					results.append({"kind": "show_manor", "manor": shown})
			"harvest_works":
				# harvest_works:<reason> — the harvest's share from the crown's
				# own land: harvest_work_grain for each work standing on its
				# grain manors (ManorBuildings.grain_works), up to harvest_works_cap.
				var share := minf(ManorBuildings.grain_works(data, state) * data.bal("harvest_work_grain"),
					data.bal("harvest_works_cap"))
				if share > 0.0:
					var h := WorldLedger.apply(data, state, "metrics.grain", share, why, "event")
					if h.has("error"):
						push_error("EventEffects: %s" % [h["error"]])
					else:
						results.append({"kind": "world", "path": h["path"], "delta": h["delta"],
							"reason": h["reason"]})
			"king_rides":
				# king_rides — the king sets out for his army (KingSystem.ride_to_army)
				var ride: Variant = KingSystem.ride_to_army(data, state)
				if not Msg.is_blank(ride):
					results.append({"kind": "king_rides", "reason": ride})
			"clear_flag":
				# clear_flag:<name> — a standing fact has stopped being true
				# (a prisoner let out of the cells).
				(state.event_state["flags"] as Array).erase(p[1])
				results.append({"kind": "clear_flag", "flag": p[1]})
			"learn":
				# learn:<who>:<fact>:<credibility> — a person is told a fact of
				# the realm (KnowledgeBase). One who already holds it more surely
				# keeps that.
				var told := _resolve(p[1], state)
				if told == "" or not state.knowledge.has(p[2]):
					push_error("EventEffects: no such person or fact: " + op)
					continue
				var sure := maxf(float(p[3]), KnowledgeBase.credibility_of(state, told, p[2]))
				KnowledgeBase.learn(state, told, p[2], sure)
				results.append({"kind": "learn", "character_id": told, "fact": p[2], "credibility": sure})
			"leave_court":
				# leave_court:<who>:<reason> — a person goes from the court: the
				# council seat they hold falls vacant and no place of the court
				# finds them (LocationSystem.occupants). A regiment they led is without
				# a commander. They stay a character.
				# A person already gone stays gone: no second result.
				var gone := _resolve(p[1], state)
				if gone != "" and not Character.LEFT_COURT in state.characters[gone].flags:
					MilitaryCommanders.relieve(state, gone, why)
					results.append({"kind": "leave_court", "character_id": gone, "seat": __vacate(state, gone), "reason": why})
			"return_court":
				# return_court:<who>:<reason> — the way back from `leave_court`: the
				# court finds the person again. The seat they held stays as it is.
				# One who never left, or is dead, gives no result.
				var back := _resolve(p[1], state)
				if back != "" and Character.LEFT_COURT in state.characters[back].flags and not MilitaryRoster.is_dead(state, back):
					state.characters[back].flags.erase(Character.LEFT_COURT)
					results.append({"kind": "return_court", "character_id": back, "reason": why})
			"die":
				# die:<who>:<reason> — a death of age or illness, not of battle: the
				# person goes from the court (as `leave_court`) and their health is
				# gone. A commander's place in his regiment is a death on its roster,
				# and the command falls vacant (MilitaryRoster.person_died). No house
				# holds it against the crown. It happens once.
				var late := _resolve(p[1], state)
				if late != "" and not MilitaryRoster.is_dead(state, late):
					var d: Character = state.characters[late]
					d.change_attribute("health", -int(d.attributes.get("health", 0)), why, state.tick)
					var post := MilitaryRoster.person_died(data, state, late, why)
					if post.has("error"):
						push_error("EventEffects: %s" % [post["error"]])
					results.append({"kind": "die", "character_id": late, "seat": __vacate(state, late), "reason": why})
			"faction_found":
				# faction_found:<faction>:<stage>:<commitment>:<members> — a faction
				# comes into being (FactionSystem.found). Members are ids joined
				# by "|", a "?" before one the king does not see; the leader is
				# its row's. One already founded stays as it is.
				if FactionSystem.found(data, state, p[1], p[2], int(p[3]), p[4].split("|", false)):
					results.append({"kind": "faction_found", "faction": p[1]})
			"faction_join":
				# faction_join:<faction>:<who>:<commitment>:<reason> — a person
				# stands with a faction openly
				if FactionSystem.join(state, p[1], _resolve(p[2], state), int(p[3]), why):
					results.append({"kind": "faction_join", "faction": p[1], "character_id": _resolve(p[2], state), "reason": why})
			"faction_leave":
				# faction_leave:<faction>:<who>:<reason> — nothing for its leader
				# and for one who is no member
				if FactionSystem.leave(data, state, p[1], _resolve(p[2], state), why):
					results.append({"kind": "faction_leave", "faction": p[1], "character_id": _resolve(p[2], state), "reason": why})
			"faction_end":
				# faction_end:<faction>:<reason> — nothing where it does not stand
				if FactionSystem.end(data, state, p[1], why):
					results.append({"kind": "faction_end", "faction": p[1], "reason": why})
			"faction_commit":
				# faction_commit:<faction>:<who|all>:<delta>:<reason> — how far
				# its members will go for it. Nothing where it is not founded.
				# The result says what each really moved by.
				var moved := FactionSystem.commit(state, p[1], p[2], int(p[3]), why)
				for who_moved: String in moved:
					results.append({"kind": "faction_commit", "faction": p[1], "character_id": who_moved,
						"delta": moved[who_moved], "reason": why})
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

## The loan called in, answered: the treasury's lines, then {kind: "loan",
## answer, reason}, whose reason says what became of the loan.
static func __answer_loan(data: DataRepository, state: GameState, loan: Dictionary, answer: String) -> Array:
	var word := CrownLoans.lender_word(data, state, String(loan["lender"]))
	var owed := CrownLoans.owed(loan)
	var out: Array = []
	var why: Dictionary
	if answer == "renew":
		CrownLoans.renew(data, state, loan)
		why = Msg.make("outcome.loan.renewed", {"lender": word, "repay": int(loan["repay"]),
			"date": Calendar.date(int(loan["due_tick"]))})
	else:
		for line: Dictionary in CrownLoans.call_in(data, state, loan, answer == "pay"):
			out.append({"kind": "metric"}.merged(line))
		why = Msg.make("outcome.loan.defaulted", {"lender": word, "gold": int(loan["left"])}) if bool(loan["defaulted"]) \
			else Msg.make("outcome.loan.repaid", {"lender": word, "gold": owed})
	out.append({"kind": "loan", "answer": answer, "reason": why})
	return out

## The part of an op that is its reason, by the op's name (tools/words/data_words.py
## mirrors the same part).
const REASON_AT := {"metric": 3, "gold": 2, "law": 3, "world": 3, "attribute": 4, "opinion": 3,
	"rel": 4, "leave_court": 2, "return_court": 2, "die": 2, "harvest_works": 1,
	"faction_join": 4, "faction_commit": 4, "faction_leave": 3, "faction_end": 2}


## Op `n`'s own reason: its line of the table, the text as written when no table
## mirrors the ops, "" when the op names none.
static func __reason(p: PackedStringArray, line: String, n: int) -> Variant:
	var at := int(REASON_AT.get(p[0], p.size()))
	if p.size() <= at or p[at] == "":
		return ""
	return p[at] if line == "" else Msg.make("%s.%d" % [line, n])


## Takes `who` off the court (Character.LEFT_COURT) and out of the council; the
## seat that falls vacant, "" for none.
static func __vacate(state: GameState, who: String) -> String:
	var c: Character = state.characters[who]
	var left := c.seat
	if not Character.LEFT_COURT in c.flags:
		c.flags.append(Character.LEFT_COURT)
	if String(state.council.get(left, "")) == who:
		state.council.erase(left)
	c.seat = ""
	return left


static func _resolve(key: String, state: GameState) -> String:
	if state.characters.has(key):
		return key
	if state.council.has(key):
		return String(state.council[key])
	return ""
