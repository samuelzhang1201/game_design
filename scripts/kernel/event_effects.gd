class_name EventEffects
extends RefCounted
## Executes an event choice's effect ops. Deterministic, no RNG.

## A law that an operation changed for the whole realm at once, or that the council decreed: then
## couriers ride with it.
class LawSet:
	extends Effect
	const ALWAYS: Array[String] = ["law", "was", "value", "reason"]
	const SOMETIMES: Array[String] = ["decreed", "couriers", "days"]

	var law := ""
	var was := ""
	var value := ""
	## The council decreed it: so many couriers ride, the last for so many days.
	var decreed := false
	var couriers := 0
	var days := 0


	func _init(p_law := "", p_was := "", p_value := "", p_reason: Variant = "") -> void:
		law = p_law
		was = p_was
		value = p_value
		reason = p_reason


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	## A decree is told by the scene, not by the ledger.
	func line(_data: DataRepository) -> Variant:
		if decreed:
			return ""
		var p := {"law_label": law, "was": was, "value": value, "reason": reason}
		return Msg.make("court.effect_law", p) if Msg.is_blank(reason) else Msg.make("court.effect_law_reason", p)


## `reason_label`: the reason of a metric or gold line whose own op names none
## (EventSystem.apply_choice passes the choice's label), so that the screens can
## narrate it as an order's; "" for callers that narrate nothing.
## `line`: the key the ops' own reasons stand under in the translation table
## (WordedRow.line_of), so an op's reason is the message `<line>.<n>`, n the
## op's place in `ops`; "" for ops no table mirrors, whose reasons are handed as written.
static func apply(ops: String, state: GameState, data: DataRepository,
		reason_label: Variant = "", line: String = "") -> Array[Effect]:
	var results: Array[Effect] = []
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
				var moved_why: Variant = reason_label if Msg.is_blank(why) else why
				Purses.move(state, p[1], float(p[2]), moved_why, true)
				results.append(__metric(p[1], float(p[2]), moved_why))
			"gold":
				# gold:<amount>[:<reason>]
				var paid_why: Variant = reason_label if Msg.is_blank(why) else why
				Purses.move(state, "treasury", float(p[1]), paid_why, true)
				results.append(__metric("treasury", float(p[1]), paid_why))
			"law":
				# law:<code>:<value>[:<reason>] — a law's value, or a range
				# law's signed step (+1) clamped to its range; decreed and in
				# force everywhere at once, for an event is no courier
				# (LawDecrees.impose).
				var l := LawDecrees.impose(data, state, p[1], p[2] if p.size() > 2 else "")
				if not l.is_ok():
					push_error("EventEffects: %s" % [l.error])
				else:
					results.append(LawSet.new(p[1], l.was, l.value, why if not Msg.is_blank(why) \
						else (reason_label if not Msg.is_blank(reason_label) else Msg.make("outcome.event_changed_law"))))
			"decree":
				# decree:<law>:<value> — the council decrees a law, as the LAWS
				# screen's order does (EventEffects.send_decree): the order's price,
				# and couriers who bring it into force place by place. It is the
				# answer to a matter before the council, so nothing refuses it: not
				# the law's cooldown (which starts again), not a short treasury,
				# not the value that already stands (it is proclaimed again).
				var to := LawSystem.canonical(data, p[1], p[2] if p.size() > 2 else "")
				if not LawSystem.allowed(data, p[1], to):
					push_error("EventEffects: no such law or value: " + op)
					continue
				results.append_array(OrderCosts.charge(data, state, CourierOrder.Decree.ACTION, ""))
				results.append(send_decree(data, state, results, p[1], to))
			"world":
				# world:<path>:<delta>:<reason> — any ledger field; the
				# ledger clamps, logs, and refuses the unlisted.
				var w := WorldLedger.apply(data, state, p[1], float(p[2]),
					why if not Msg.is_blank(why) else reason_label, "event", true)
				if not w.moved():
					push_error("EventEffects: %s" % [w.refused])
				else:
					results.append(w.in_order())
			"attribute":
				# attribute:<who>:<name>:<delta>:<reason> — a role-level metric.
				var who := _resolve(p[1], state)
				if who != "":
					state.characters[who].change_attribute(p[2], int(p[3]), why, state.tick)
					results.append(Change.OfAttribute.new(who, p[2], int(p[3]), why))
			"opinion":
				var id := _resolve(p[1], state)
				if id != "":
					state.characters[id].change_opinion(int(p[2]), why, state.tick)
					var opinion := Change.OfOpinion.new(id, int(p[2]), why)
					opinion.kind = "opinion"
					results.append(opinion)
			"rel":
				# rel:<from>:<to>:<delta>:<reason> — a relationship shock
				# between two roles (seat codes resolve like opinion's do).
				var rf := _resolve(p[1], state)
				var rt := _resolve(p[2], state)
				if rf != "" and rt != "":
					RelationshipGraph.adjust(state, rf, rt, float(p[3]), why, state.tick)
					results.append(Change.OfRelationship.new(rf, rt, float(p[3]), why))
			"loan":
				# loan:<pay|renew|default> — the answer to a lender who calls in
				# his loan (CrownLoans.to_call): paid today as at its term, given
				# new terms, or refused. Nothing where the loan is gone by now.
				var loan := CrownLoans.to_call(state)
				if loan != null:
					results.append_array(__answer_loan(data, state, loan, p[1]))
			"schedule":
				EventState.edit_of(state).schedule(p[1], state.tick + int(p[2]))
				results.append(Effect.Deed.new("schedule", p[1]))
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
				var figures := Bond.figures_for(state, p[1])   # before the page is read and settled
				var verdict := Bond.read(data, state, p[1])
				var taken: BranchRule = null
				for rule: BranchRule in rules:
					if TriggerDsl.evaluate(rule.requires, state, data, figures):
						taken = rule
						break
				if taken == null:
					push_error("EventEffects: branch %s matched no rule" % p[1])
				elif taken.event_id != "":
					# the scene it leads to says what decided it
					EventState.edit_of(state).schedule(taken.event_id, state.tick + taken.ticks,
						{} if Msg.is_ok(verdict) else verdict)
					results.append(Effect.Deed.new("branch", taken.event_id))
			"bond":
				# bond:<branch|branch> — the king's bond is written down (Bond.write): the
				# lines of those branches, held against the figures of bond_month
				Bond.write(data, state, Array(p[1].split("|")))
				results.append(Effect.Deed.new("bond", "", "", Msg.make("outcome.bond.written")))
			"flag":
				EventState.edit_of(state).raise_flag(p[1])
				results.append(Effect.Deed.new("flag", p[1]))
			"hazard":
				# hazard:<kind> — the kind laid over the player realm's manors
				# whose chief good is one of its goods, for its months
				# (Hazards.lay_over_goods; a lean year, PROLOGUE_ACTS.md §3.4).
				var laid := Hazards.lay_over_goods(data, state, p[1])
				if laid != "":
					results.append(Effect.Deed.new("hazard", laid))
			"manor_work":
				# manor_work:<building> — the building begun at the crown's best
				# site for it (ManorBuildings.first_site), its goods paid by the
				# lord's stores as MANOR_BUILD pays them. Nothing where no site
				# is left or the stores fall short.
				var site := ManorBuildings.first_site(data, state, p[1])
				var goods := data.manor_buildings[p[1]].civil_cost if data.manor_buildings.has(p[1]) else 0
				if site >= 0 and float(state.metrics["lord_civil"]) >= float(goods) \
						and ManorBuildings.start_work(data, state, site, p[1], Msg.make("manor.reason.begun")):
					var built_why := Msg.make("outcome.manor.build_paid", {"building": p[1], "manor": site})
					Purses.move(state, "lord_civil", -float(goods), built_why, true)
					results.append(__metric("lord_civil", -float(goods), built_why))
					results.append(Effect.Deed.new("manor_work", p[1], "", "", site))
			"show_manor":
				# show_manor:<building> — names the manor the screen should open:
				# the crown's best site for the building, else its first grain
				# manor. Changes no state.
				var shown := ManorBuildings.first_site(data, state, p[1])
				var fields := ManorBuildings.grain_manors(data, state)
				if shown < 0 and not fields.is_empty():
					shown = int(fields[0])
				if shown >= 0:
					results.append(Effect.Deed.new("show_manor", p[1], "", "", shown))
			"harvest_works":
				# harvest_works:<reason> — the harvest's share from the crown's
				# own land: harvest_work_grain for each work standing on its
				# grain manors (ManorBuildings.grain_works), up to harvest_works_cap.
				var share := minf(ManorBuildings.grain_works(data, state) * data.bal("harvest_work_grain"),
					data.bal("harvest_works_cap"))
				if share > 0.0:
					var h := WorldLedger.apply(data, state, "metrics.grain", share, why, "event", true)
					if not h.moved():
						push_error("EventEffects: %s" % [h.refused])
					else:
						results.append(h.in_order())
			"king_rides":
				# king_rides — the king sets out for his army (KingSystem.ride_to_army)
				var ride: Variant = KingSystem.ride_to_army(data, state)
				if not Msg.is_blank(ride):
					results.append(Effect.Deed.new("king_rides", "", "", ride))
			"clear_flag":
				# clear_flag:<name> — a standing fact has stopped being true
				# (a danger that has passed).
				EventState.edit_of(state).drop_flag(p[1])
				results.append(Effect.Deed.new("clear_flag", p[1]))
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
				results.append(Effect.Deed.new("learn", p[2], told))
			"leave_court":
				# leave_court:<who>:<reason> — a person goes from the court: the
				# council seat they hold falls vacant and no place of the court
				# finds them (LocationSystem.occupants). A regiment they led is without
				# a commander. They stay a character.
				# A person already gone stays gone: no second result.
				var gone := _resolve(p[1], state)
				if gone != "" and not Character.LEFT_COURT in state.characters[gone].flags:
					MilitaryCommanders.relieve(state, gone, why)
					results.append(Effect.Deed.new("leave_court", CouncilSeats.vacate(state, gone), gone, why))
			"hold":
				# hold:<who>:<reason> — the crown holds the person from now on: in a
				# cell where they have left the court (`leave_court`), else at court
				# under the king's eye. One who is held already gives no result.
				var taken := _resolve(p[1], state)
				if taken != "" and not state.characters[taken].is_held() and not MilitaryIndex.is_dead(state, taken):
					state.characters[taken].hold(true)
					results.append(Effect.Deed.new("hold", "", taken, why))
			"free":
				# free:<who>:<reason> — the way back from `hold`. Whether the court
				# finds them again is `return_court`'s to say.
				var freed := _resolve(p[1], state)
				if freed != "" and state.characters[freed].is_held():
					state.characters[freed].hold(false)
					results.append(Effect.Deed.new("free", "", freed, why))
			"go_over":
				# go_over:<who>:<faction>:<commitment>:<reason> — a person leaves the
				# court (as `leave_court`) to stand with a faction openly, which one
				# who is merely gone cannot. Nothing where the faction does not stand.
				var over := _resolve(p[1], state)
				if over != "" and not Character.LEFT_COURT in state.characters[over].flags \
						and FactionSystem.join(state, p[2], over, int(p[3]), why):
					MilitaryCommanders.relieve(state, over, why)
					CouncilSeats.go_over(state, over)
					results.append(Effect.Deed.new("go_over", p[2], over, why))
			"return_court":
				# return_court:<who>:<reason> — the way back from `leave_court`: the
				# court finds the person again. The seat they held stays as it is.
				# One who never left, or is dead, gives no result.
				var back := _resolve(p[1], state)
				if back != "" and Character.LEFT_COURT in state.characters[back].flags and not MilitaryIndex.is_dead(state, back):
					CouncilSeats.come_back(state, back)
					results.append(Effect.Deed.new("return_court", "", back, why))
			"die":
				# die:<who>:<reason> — a death of age or illness, not of battle: the
				# person goes from the court (as `leave_court`), nobody holds them any
				# more, and their health is gone. A commander's place in his regiment is a death on its roster,
				# and the command falls vacant (MilitaryRoster.person_died). No house
				# holds it against the crown. It happens once.
				var late := _resolve(p[1], state)
				if late != "" and not MilitaryIndex.is_dead(state, late):
					var d: Character = state.characters[late]
					d.hold(false)
					d.change_attribute("health", -int(d.attributes.get("health", 0)), why, state.tick)
					var post := MilitaryRoster.person_died(data, state, late, why)
					if not post.is_ok():
						push_error("EventEffects: %s" % [post.error])
					results.append(Effect.Deed.new("die", CouncilSeats.vacate(state, late), late, why))
			"faction_found":
				# faction_found:<faction>:<stage>:<commitment>:<members> — a faction
				# comes into being (FactionSystem.found). Members are ids joined
				# by "|", a "?" before one the king does not see; the leader is
				# its row's. One already founded stays as it is.
				if FactionSystem.found(data, state, p[1], p[2], int(p[3]), p[4].split("|", false)):
					results.append(Effect.Deed.new("faction_found", p[1]))
			"faction_join":
				# faction_join:<faction>:<who>:<commitment>:<reason> — a person
				# stands with a faction openly
				if FactionSystem.join(state, p[1], _resolve(p[2], state), int(p[3]), why):
					results.append(Effect.Deed.new("faction_join", p[1], _resolve(p[2], state), why))
			"faction_leave":
				# faction_leave:<faction>:<who>:<reason> — nothing for its leader
				# and for one who is no member
				if FactionSystem.leave(data, state, p[1], _resolve(p[2], state), why):
					results.append(Effect.Deed.new("faction_leave", p[1], _resolve(p[2], state), why))
			"faction_end":
				# faction_end:<faction>:<reason> — nothing where it does not stand
				if FactionSystem.end(data, state, p[1], why):
					results.append(Effect.Deed.new("faction_end", p[1], "", why))
			"faction_depose":
				# faction_depose:<faction>:<reason> — it has taken the crown, once the
				# king has lost its revolt
				if FactionCourse.depose(data, state, p[1], why):
					results.append(Effect.Deed.new("faction_depose", p[1], "", why))
			"revolt_open":
				# revolt_open:<faction> — it takes up arms (Revolts.open)
				if Revolts.open(data, state, p[1]):
					results.append(Effect.Deed.new("revolt_open", p[1]))
			"revolt_start":
				# revolt_start:<days> — the king has lost so many days before he
				# could answer the rebels
				Revolts.give_start(state, int(p[1]))
				results.append(Effect.Deed.new("revolt_start"))
			"revolt_go_home":
				# revolt_go_home:<who>:<reason> — his house leaves the revolt with its land
				# and men, or the house that goes least far where his is not in arms; never the last
				var home := Revolts.send_home(data, state, p[1], why)
				if home != "":
					results.append(Effect.Deed.new("revolt_go_home", home, "", why))
			"revolt_march":
				# revolt_march:<reason> — the rebels' host, still waiting, sets out today
				if RevoltHostage.let_loose(data, state):
					results.append(Effect.Deed.new("revolt_march", state.revolt.faction, "", why))
			"revolt_end":
				# revolt_end:<won|lost|terms>:<reason> — the war is over by an answer
				# of the king's; nothing where none is fought
				if state.revolt != null and state.revolt.is_open():
					Revolts.end(data, state, p[1], why)
					results.append(Effect.Deed.new("revolt_end", p[1], "", why))
			"faction_commit":
				# faction_commit:<faction>:<who|all>:<delta>:<reason> — how far
				# its members will go for it. Nothing where it is not founded.
				var moved := FactionSystem.commit(state, p[1], p[2], int(p[3]), why)
				for who_moved: String in moved:
					results.append(Effect.Deed.new("faction_commit", p[1], who_moved, why))
			"promise":
				var id2 := _resolve(p[1], state)
				if id2 != "":
					state.promises.append(RoyalPromise.new(id2, p[2], state.tick, state.tick + int(p[3])))
					results.append(Effect.Deed.new("promise", p[2], id2))
			_:
				push_error("EventEffects: unknown op: " + op)
	return results

## A line an operation wrote: the save tells it from an order's own by its `kind`.
static func __metric(metric: String, delta: float, reason: Variant) -> Change.OfMetric:
	var line := Change.OfMetric.new(metric, delta, reason)
	line.kind = "metric"
	return line


## The loan called in, answered: the treasury's lines, then the deed, whose
## reason says what became of the loan.
static func __answer_loan(data: DataRepository, state: GameState, called: CrownLoan, answer: String) -> Array[Effect]:
	var word := CrownLoans.lender_word(data, state, called.to)
	var owed := called.owed()
	var out: Array[Effect] = []
	var why: Dictionary
	if answer == "renew":
		var loan := CrownLoans.renew(data, state, called.id)
		why = Msg.make("outcome.loan.renewed", {"lender": word, "repay": loan.repay,
			"date": Calendar.date(loan.due_tick)})
	else:
		var lines: Array[Change.OfMetric] = []
		var ended := CrownLoans.call_in(data, state, called.id, answer == "pay", lines)
		out.append_array(lines)
		why = Msg.make("outcome.loan.defaulted", {"lender": word, "gold": ended.left}) if ended.is_broken() \
			else Msg.make("outcome.loan.repaid", {"lender": word, "gold": owed})
	out.append(Effect.Deed.new("loan", answer, "", why))
	return out

## The part of an op that is its reason, by the op's name (tools/words/data_words.py
## mirrors the same part).
const REASON_AT := {"metric": 3, "gold": 2, "law": 3, "world": 3, "attribute": 4, "opinion": 3,
	"rel": 4, "leave_court": 2, "return_court": 2, "hold": 2, "free": 2, "die": 2, "harvest_works": 1,
	"faction_join": 4, "go_over": 4, "faction_commit": 4, "faction_leave": 3, "faction_end": 2,
	"faction_depose": 2, "revolt_end": 2, "revolt_go_home": 2, "revolt_march": 1}


## Op `n`'s own reason: its line of the table, the text as written when no table
## mirrors the ops, "" when the op names none.
static func __reason(p: PackedStringArray, line: String, n: int) -> Variant:
	var at := int(REASON_AT.get(p[0], p.size()))
	if p.size() <= at or p[at] == "":
		return ""
	return p[at] if line == "" else Msg.make("%s.%d" % [line, n])


static func _resolve(key: String, state: GameState) -> String:
	if state.characters.has(key):
		return key
	if state.council.has(key):
		return String(state.council[key])
	return ""


## Decree `law` to `value` (one of its values) and pay for it: the law's own gold
## and cost ops, the decree and its couriers (LawDecrees.decree), and one ordinary
## fee a courier as one ledger line. The one way a decree is sent, for LAW_SET and
## for an event's `decree` op; the order's own row (order_costs.csv) is its
## caller's to charge. Where the value already stands the law does not change, so
## neither its gold nor its cost ops are paid. The ledger lines go to `effects`; returns the law
## as it was set, and who rides with it.
static func send_decree(repo: DataRepository, state: GameState, effects: Array[Effect], law: String,
		value: String) -> LawSet:
	var d := LawSystem.def(repo, law)
	var was := LawSystem.decreed(repo, state, law)
	var again := LawDecrees.is_resend(repo, state, law, value)
	if d.gold_cost > 0 and was != value:
		__pay(state, effects, -float(d.gold_cost), Msg.make("outcome.decree.cost", {"law": law}))
	if d.cost_ops != "" and was != value:
		effects.append_array(apply(d.cost_ops, state, repo,
			Msg.make("outcome.decree.cost", {"law": law}), d.line_of("cost_ops")))
	var sent := LawDecrees.decree(repo, state, law, value)
	var n := sent.size()
	__pay(state, effects, -float(n * CourierSystem.fee_gold(repo, CourierKind.ORDINARY)),
		Msg.make("outcome.decree.couriers", {"n": n, "law": law}))
	var last := 0
	for c in sent:
		last = maxi(last, CourierSystem.days_left(repo, state, c))
	var decree := LawSet.new(law, was, value,
		Msg.make("law.reason.sent_again" if again else "law.reason.decreed", {"law_label": law,
			"value_word_lower": value, "n": n, "days": Msg.make("words.days", {"n": last})}))
	decree.decreed = true
	decree.couriers = n
	decree.days = last
	return decree


static func __pay(state: GameState, effects: Array[Effect], delta: float, reason: Variant) -> void:
	Purses.move(state, "treasury", delta, reason, true)
	effects.append(Change.OfMetric.new("treasury", delta, reason))
