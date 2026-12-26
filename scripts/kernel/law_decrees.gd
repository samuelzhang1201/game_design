class_name LawDecrees
extends RefCounted
## The order LAW_SET: whether a law may be decreed and at what price, whom the decree is sent to, the
## couriers that carry it, what their arrival writes and how far it has got. What a law is and what
## stands is LawSystem's; what a camp follows, CampLaws'.


## Whether a decree may be sent. The laws screen words a refusal by its `key` (locale
## law.refusal_<key>): unchanged | cooldown | gold | no_recipient | honour_bound | invalid, "" when
## it may be sent. `days`: the cooldown's days left, counted as every day count shown is, day-ends
## with the running day first (the law may change again on the month the cooldown names,
## `law_cooldown`); 0 for any other.
class Refusal:
	extends Answer

	var key := ""
	var days := 0
	## What the order and its couriers take, for a decree that is not refused.
	var price := 0


	static func make(why: Variant, p_key: String, p_days := 0) -> Refusal:
		var no := Refusal.new()
		no.error = why
		no.key = p_key
		no.days = p_days
		return no


## What a decree would cost and take. The order charges exactly `gold` + `fee`.
class Quote:
	extends Refusal

	var couriers := 0
	## One ordinary fee a courier.
	var fee := 0
	## `order_gold`.
	var gold := 0
	## The longest ride.
	var max_days := 0


	func _init(why: Refusal) -> void:
		error = why.error
		key = why.key
		days = why.days


## An event's change of a law: the value it has now and the one it had.
class Imposed:
	extends Answer

	var value := ""
	var was := ""


	func _init(p_value := "", p_was := "") -> void:
		value = p_value
		was = p_was


	static func refused(why: Variant) -> Imposed:
		var imposed := Imposed.new()
		imposed.error = why
		return imposed


## How far the standing decree of a law has got. An undecreed law (decree id 0) is reached
## everywhere: a place with no entry follows the seeded LawSystem.value.
class Reach:
	## Its recipients now, and those whose entry holds it.
	var total := 0
	var reached := 0
	## The scope keys a courier of it still rides for, and the longest ride left (`delivery`).
	var riding: Array[String] = []
	var last_days := 0
	## The scope keys neither reached nor ridden for. Of these, `lost`: a courier set out (`sent`) and
	## never arrived; `laid_aside`: the house that holds the province laid it aside; `not_sent`: none
	## set out (a camp or province gained since).
	var missing: Array[String] = []
	var lost := 0
	var laid_aside := 0
	var not_sent := 0
	## A recipient kind (province | town | unit) -> [reached, total].
	var kinds := {}


	func count(kind: String, told: bool) -> void:
		if not kinds.has(kind):
			kinds[kind] = [0, 0]
		kinds[kind][1] += 1
		total += 1
		if told:
			kinds[kind][0] += 1
			reached += 1


## A place the standing decree of a law has not reached.
class Untold:
	var scope_key := ""
	var label := ""
	## The ride its courier has left, -1 for none.
	var days := -1
	## No courier rides for it: a decree of the same value sends it again.
	var lost := false
	## A courier set out for it (lost and not sent: a place gained since the decree).
	var sent := false
	## The house that holds the province lays the king's decrees aside.
	var laid_aside := false


## Who a decree of `law` is sent to, sorted by scope key: a province law
## each province the realm holds, ending at its capital town; a camp law each
## held town with a camp of the realm's land units (target `town:<code>`) and
## each land unit camped by no held town (target its code, chased as it
## moves). Fleets never. Each {scope_key, kind: province|town|unit, target,
## to_px}. `only_missing`: only the places `delivery` counts as missing.
static func recipients(repo: DataRepository, state: GameState, law: String, only_missing := false) -> Array:
	var d := LawSystem.def(repo, law)
	var out: Array = []
	if d == null:
		return out
	var realm := repo.resolve_realm("player_realm")
	if not d.for_camps:
		for code: String in MapOwnership.provinces_of(repo, state, realm):
			out.append({"scope_key": LawsHeld.PROVINCE_PREFIX + code, "kind": "province",
				"target": LawsHeld.PROVINCE_PREFIX + code, "to_px": MapManors.province_px(repo, code)})
	else:
		var towns := {}
		for r: Unit in Units.regiments_of(repo, realm, state):
			if not CourierSystem.carries_orders(r):
				continue
			var code := r.regiment_code
			var town := ArmySeats.camped_by(repo, state, code)
			if town != "":
				towns[town] = true
			else:
				out.append({"scope_key": LawsHeld.UNIT_PREFIX + code, "kind": "unit", "target": code,
					"to_px": Units.position_of(repo, state, r)})
		for town: String in towns:
			out.append({"scope_key": LawsHeld.TOWN_PREFIX + town, "kind": "town", "target": LawsHeld.TOWN_PREFIX + town,
				"to_px": __town_px(repo, town)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["scope_key"]) < String(b["scope_key"]))
	if only_missing:
		var missing := __tally(repo, state, law).missing
		out = out.filter(func(r: Dictionary) -> bool: return String(r["scope_key"]) in missing)
	return out


## Whether a decree of `value` re-sends the standing decree: the same
## value, with places it has not reached and no courier riding for.
static func __resend(repo: DataRepository, state: GameState, law: String, val: String) -> bool:
	return LawSystem.decreed(repo, state, law) == val and not __tally(repo, state, law).missing.is_empty()


## Gold the law's own cost ops take, as a positive LawSystem.number.
static func __ops_gold(ops: String) -> int:
	var gold := 0
	for raw in ops.split(";", false):
		var p := raw.strip_edges().split(":")
		if p[0] == "gold" and p.size() > 1:
			gold += maxi(-int(p[1]), 0)
	return gold


## The gold a decree of `law` costs besides its couriers: the order's own row
## (order_costs.csv), the law's gold_cost and its cost ops' gold. A re-send
## changes no law, so it pays the order's row alone.
static func order_gold(repo: DataRepository, law: String, resend := false) -> int:
	var d := LawSystem.def(repo, law)
	if resend:
		return int(OrderCost.gold_of(repo, CourierOrder.Decree.ACTION))
	return int(OrderCost.gold_of(repo, CourierOrder.Decree.ACTION)) + (d.gold_cost + __ops_gold(d.cost_ops) if d != null else 0)


## Whether a decree of `value` would re-send the standing decree.
static func is_resend(repo: DataRepository, state: GameState, law: String, val: Variant) -> bool:
	return __resend(repo, state, law, LawSystem.canonical(repo, law, val))


## Why a decree of `law` to `value` (a law's String) is refused, as a message
## (Msg.ok() when it may be sent). ActionSystem's LAW_SET validation (the
## model and the news bar read its words).
static func refusal(repo: DataRepository, state: GameState, law: String, val: String) -> Dictionary:
	return refusal_of(repo, state, law, val).error


## The same refusal with its key and its days.
static func refusal_of(repo: DataRepository, state: GameState, law: String, val: String) -> Refusal:
	val = LawSystem.canonical(repo, law, val)
	var d := LawSystem.def(repo, law)
	if d == null:
		return Refusal.make(Msg.make("order.refused.law_unknown", {"law_id": law}), "invalid")
	if not LawSystem.allowed(repo, law, val):
		return Refusal.make(Msg.make("order.refused.law_bad_value", {"value": val, "law_label": law}), "invalid")
	if __honour_bound(repo, state, law, val):
		return Refusal.make(Msg.make("law.refusal_honour_bound"), "honour_bound")
	var resend := __resend(repo, state, law, val)
	if LawSystem.decreed(repo, state, law) == val and not resend:
		return Refusal.make(Msg.make("order.refused.law_unchanged", {"law_label": law, "value_word_lower": val}), "unchanged")
	var until := int(state.law_cooldown.get(law, 0))
	if not resend and until > state.tick:
		var days := (until - state.tick - 1) * Calendar.DAYS_PER_TICK + Calendar.DAYS_PER_TICK - state.day + 1
		return Refusal.make(Msg.make("order.refused.law_cooldown", {"law_label": law, "tick": until}), "cooldown", days)
	var n := recipients(repo, state, law, resend).size()
	if n == 0:
		return Refusal.make(Msg.make("order.refused.law_no_recipient"), "no_recipient")
	var none := Refusal.new()
	none.price = order_gold(repo, law, resend) + n * CourierSystem.fee_gold(repo, CourierKind.ORDINARY)
	if float(state.metrics.get("treasury", 0.0)) < float(none.price):
		return Refusal.make(Msg.make("order.refused.law_no_gold"), "gold")
	return none


## Whether the player's realm, at a tier carrying the `honour_bound` flag, may
## not decree this option (data/realm/honour_bound_options.csv).
static func __honour_bound(repo: DataRepository, state: GameState, law: String, val: String) -> bool:
	if not (repo.honour_bound_options.get(law, []) as Array).has(val):
		return false
	return DevelopmentSystem.flag(repo, state, repo.resolve_realm("player_realm"), "honour_bound")


## What a decree would cost and take, for the screen. An unchanged value (the decree's own,
## nothing missing — most rows of the screen) is refused before any ride is worked out: zeros.
static func preview(repo: DataRepository, state: GameState, law: String, val: String) -> Quote:
	val = LawSystem.canonical(repo, law, val)
	var quote := Quote.new(refusal_of(repo, state, law, val))
	if quote.key in ["invalid", "unchanged"]:
		return quote
	var resend := __resend(repo, state, law, val)
	var to := recipients(repo, state, law, resend)
	quote.couriers = to.size()
	quote.fee = to.size() * CourierSystem.fee_gold(repo, CourierKind.ORDINARY)
	quote.gold = order_gold(repo, law, resend)
	for r: Dictionary in to:
		quote.max_days = maxi(quote.max_days, CourierSystem.eta_days_to(repo, state, CourierKind.ORDINARY, r["to_px"]))
	return quote


## Decree `law` to `value` (validated by the caller): a new value is a new
## decree — the decree, its cooldown, the metric mirror — sent to every
## recipient; the standing value re-sends that decree, same id, to the places
## it is missing in. The decree's `sent` lists every place a courier of it
## set out for (so a missing place is told apart: its courier lost, or none
## sent — a place gained since). Returns the couriers sent, in scope-key
## order. Charges nothing: the fees are ActionSystem's ledger lines.
static func decree(repo: DataRepository, state: GameState, law: String, val: String) -> Array[Courier]:
	val = LawSystem.canonical(repo, law, val)
	var resend := __resend(repo, state, law, val)
	var to := recipients(repo, state, law, resend)
	if not resend:
		var raised := LawSystem.as_number(repo, law, val) > LawSystem.as_number(repo, law, LawSystem.decreed(repo, state, law))
		state.law_decree[law] = LawDecree.new(val, LawDecree.id_of(state, law) + 1, state.absolute_day())
		var d := LawSystem.def(repo, law)
		var cd := d.cooldown_ticks if d != null else 0
		if cd > 0:
			state.law_cooldown[law] = state.tick + cd
		LawSystem.mirror(state, law, val)
		# what TriggerDsl's action_since=LAW_<law> and LAW_<law>_raised read (an
		# event that follows a decree, data/story/events.csv)
		var story := EventState.edit_of(state)
		story.note_action("LAW_" + law, state.tick)
		if raised:
			story.note_action("LAW_%s_raised" % law, state.tick)
	var id := LawDecree.id_of(state, law)
	var places: Array[String] = []
	for r: Dictionary in to:
		places.append(String(r["scope_key"]))
	LawDecree.send(state, law, places)
	var sent: Array[Courier] = []
	for r: Dictionary in to:
		var order := CourierOrder.Decree.new(law, val, id, String(r["scope_key"]))
		if String(r["kind"]) == "unit":
			sent.append(CourierSystem.dispatch(repo, state, CourierKind.ORDINARY, String(r["target"]), order))
		else:
			sent.append(CourierSystem.dispatch_to(repo, state, CourierKind.ORDINARY, String(r["target"]),
				order, r["to_px"]))
	# the chancery's letter, at once: how many ride and the longest ride
	if not sent.is_empty():
		var last := 0
		for c in sent:
			last = maxi(last, CourierSystem.days_left(repo, state, c))
		MissiveLog.add(repo, state, RealmLetters.law_decree(repo, state, law, sent.size(), last))
	return sent


## After a day's ride (CourierArrivals.ride_day): a standing decree whose last
## courier is now home — delivered, set aside, lost or out of time — and none
## rides for it any more files its reach letter (`RealmLetters.law_reach`:
## reached of its recipients now, days since it was decreed, the decree's
## day counted) and marks that day's LAST event of it with `reach`
## ({reached, total, days}), which the news bar says once
## (`CourierNews.news`). A courier of an older decree closes nothing; a
## re-send closes again when its own couriers are home.
static func close_rides(repo: DataRepository, state: GameState, events: Array) -> void:
	var seen := {}
	for i in range(events.size() - 1, -1, -1):
		var e: Dictionary = events[i]
		if not e.has("law") or String(e["type"]) == "slow":
			continue
		var law := String(e["law"])
		if seen.has(law) or int(e.get("decree_id", -1)) != LawDecree.id_of(state, law):
			continue
		seen[law] = true
		if not __riders(state, law).is_empty():
			continue
		var t := __tally(repo, state, law)
		var days := state.absolute_day() - state.law_decree[law].day + 1
		e["reach"] = {"reached": t.reached, "total": t.total, "days": days}
		var not_reached: Array[String] = []
		for place in untold(repo, state, law):
			not_reached.append(place.label)
		MissiveLog.add(repo, state, RealmLetters.law_reach(repo, state, law, t.reached, t.total, days, not_reached))


## An event's change of law (EventEffects' `law:` op): no courier carries it,
## so it is a new decree (riding couriers of the old one arrive stale) that
## every place it would be sent to follows at once. `raw` is one of the law's
## values or, for a range law, a signed step ("+1", "-2") clamped to its
## range. No cooldown and no stamp: it is no order of the crown's.
static func impose(repo: DataRepository, state: GameState, law: String, raw: String) -> Imposed:
	var d := LawSystem.def(repo, law)
	if d == null:
		return Imposed.refused(Msg.diag("law_system.no_such_law", {"law_code": law}))
	var was := LawSystem.decreed(repo, state, law)
	var text := raw.strip_edges()
	if d.is_range() and (text.begins_with("+") or text.begins_with("-")) \
			and text.substr(1).is_valid_int():
		text = d.nearest(int(was) + int(text))
	text = LawSystem.canonical(repo, law, text)
	if not LawSystem.allowed(repo, law, text):
		return Imposed.refused(Msg.diag("law_system.not_a_value", {"value": text, "law_code": law}))
	var to := recipients(repo, state, law)
	var id := LawDecree.id_of(state, law) + 1
	state.law_decree[law] = LawDecree.new(text, id, state.absolute_day())
	LawSystem.mirror(state, law, text)
	for r: Dictionary in to:
		LawsHeld.follow(state, String(r["scope_key"]), law, LawVersion.new(text, id))
	return Imposed.new(text, was)


## A law courier arrives (CourierArrivals.deliver): his place's entry takes
## the decree when it is newer than the entry's, or the same decree with a
## different value; else he is set aside ("stale"). A province the realm no
## longer holds, or a town with no camp now, is "lost", and one held by a house
## that obstructs (FactionSystem.lays_aside) is "laid_aside": nothing is written.
## A unit's courier was already lost (CourierArrivals.ride_one) if the unit is gone.
static func deliver(repo: DataRepository, state: GameState, c: Courier) -> Dictionary:
	var order := c.first() as CourierOrder.Decree   # a decree's courier carries it alone
	var key := order.scope_key
	var law := order.law
	var ev := CourierSystem.event_of("delivered", c)
	if key.begins_with(LawsHeld.PROVINCE_PREFIX):
		if MapOwnership.owner_of(repo, state, key.trim_prefix(LawsHeld.PROVINCE_PREFIX)) != repo.resolve_realm("player_realm"):
			ev["type"] = "lost"
			return ev
		if FactionSystem.lays_aside(repo, state, key.trim_prefix(LawsHeld.PROVINCE_PREFIX)):
			ev["type"] = "laid_aside"
			return ev
	elif key.begins_with(LawsHeld.TOWN_PREFIX):
		if not CampLaws.has_camp(repo, state, key.trim_prefix(LawsHeld.TOWN_PREFIX)):
			ev["type"] = "lost"
			return ev
	var version := LawVersion.new(order.value, order.decree_id)
	var was := LawsHeld.at(state, key, law)
	if was != null and (was.decree_id > version.decree_id or was.same_as(version)):
		ev["type"] = "stale"
		return ev
	# what the province followed until now (its entry, else the default)
	var before := LawSystem.value(repo, state, law, key.trim_prefix(LawsHeld.PROVINCE_PREFIX)) \
		if key.begins_with(LawsHeld.PROVINCE_PREFIX) else ""
	LawsHeld.follow(state, key, law, version)
	# the one-shots: paid here, once, only on a real change of value
	if key.begins_with(LawsHeld.PROVINCE_PREFIX):
		LawEffects.apply_lines(repo, state, LawEffects.once_lines(repo, state, law, before, version.value,
			key.trim_prefix(LawsHeld.PROVINCE_PREFIX)))
	return ev


## How far the standing decree of `law` has got, the longest ride left with it.
static func delivery(repo: DataRepository, state: GameState, law: String) -> Reach:
	var out := __tally(repo, state, law)
	for c in __riders(state, law):
		out.last_days = maxi(out.last_days, CourierSystem.days_left(repo, state, c))
	return out


## The couriers of the standing decree of `law` still on the road.
static func __riders(state: GameState, law: String) -> Array[Courier]:
	var id := LawDecree.id_of(state, law)
	return state.couriers.filter(func(c: Courier) -> bool:
		var order := c.first() as CourierOrder.Decree
		return order != null and order.law == law and order.decree_id == id)


## The places the standing decree of `law` has not reached (the laws screen's list), sorted by
## scope key.
static func untold(repo: DataRepository, state: GameState, law: String) -> Array[Untold]:
	var days := {}
	for c in __riders(state, law):
		var key := (c.first() as CourierOrder.Decree).scope_key
		var left := CourierSystem.days_left(repo, state, c)
		days[key] = mini(left, int(days[key])) if days.has(key) else left
	var t := __tally(repo, state, law)
	var keys := t.riding.duplicate()
	keys.append_array(t.missing)
	keys.sort()
	var sent := __sent(state, law)
	var out: Array[Untold] = []
	for key in keys:
		var place := Untold.new()
		place.scope_key = key
		place.label = place_label(repo, state, key)
		place.days = int(days.get(key, -1))
		place.lost = not days.has(key)
		place.sent = sent.has(key)
		place.laid_aside = place.lost and place.sent and __lays_aside(repo, state, key)
		out.append(place)
	return out


## Whether the scope `key` is a province whose house lays the king's decrees aside.
static func __lays_aside(repo: DataRepository, state: GameState, key: String) -> bool:
	return key.begins_with(LawsHeld.PROVINCE_PREFIX) and FactionSystem.lays_aside(repo, state, key.trim_prefix(LawsHeld.PROVINCE_PREFIX))


## The places a courier of the standing decree of `law` set out for (an
## event's decree, or a save from before `sent` was kept: none).
static func __sent(state: GameState, law: String) -> Array[String]:
	var none: Array[String] = []
	return state.law_decree[law].sent if state.law_decree.has(law) else none


## The realm's land units by the held town they camp by: town -> codes, in
## code order.
static func __campers(repo: DataRepository, state: GameState) -> Dictionary:
	var out := {}
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if not CourierSystem.carries_orders(r):
			continue
		var code := r.regiment_code
		var town := ArmySeats.camped_by(repo, state, code)
		if town != "":
			var list: Array = out.get(town, [])
			list.append(code)
			out[town] = list
	return out


## Whether a camp no courier reached is told all the same: every unit camped
## there reads decree `id` of `law` or a newer one (a camp formed after the
## decree of units that carried it in).
static func __camp_told(state: GameState, town: String, codes: Array, law: String, id: int) -> bool:
	if codes.is_empty():
		return false
	for code: String in codes:
		var read := CampLaws.camp_read(state, town, code, law)
		if read == null or read.decree_id < id:
			return false
	return true


## `delivery` without the days: no ride is reckoned.
static func __tally(repo: DataRepository, state: GameState, law: String) -> Reach:
	var id := LawDecree.id_of(state, law)
	var riding := {}
	for c in __riders(state, law):
		riding[(c.first() as CourierOrder.Decree).scope_key] = true
	var out := Reach.new()
	var campers := __campers(repo, state) if repo.laws.has(law) and repo.laws[law].for_camps else {}
	for r: Dictionary in recipients(repo, state, law):
		var key := String(r["scope_key"])
		var kind := String(r["kind"])
		var entry := LawsHeld.at(state, key, law)
		var told := id == 0 or (entry != null and entry.decree_id >= id) \
				or (kind == "town" and __camp_told(state, key.trim_prefix(LawsHeld.TOWN_PREFIX),
					campers.get(key.trim_prefix(LawsHeld.TOWN_PREFIX), []), law, id))
		out.count(kind, told)
		if told:
			continue
		if riding.has(key):
			out.riding.append(key)
		else:
			out.missing.append(key)
	var sent := __sent(state, law)
	for key in out.missing:
		if not sent.has(key):
			out.not_sent += 1
		elif __lays_aside(repo, state, key):
			out.laid_aside += 1
		else:
			out.lost += 1
	return out


## A courier's or a recipient's place in words: `province:<code>` the
## province's name, `town:<code>` the town's, a unit code the unit's label.
static func place_label(repo: DataRepository, state: GameState, target: String) -> String:
	if target.begins_with(LawsHeld.PROVINCE_PREFIX):
		var pcode := target.trim_prefix(LawsHeld.PROVINCE_PREFIX)
		return repo.province_label(pcode)
	if target.begins_with(LawsHeld.TOWN_PREFIX):
		var town := target.trim_prefix(LawsHeld.TOWN_PREFIX)
		return repo.burg_label(town)
	var code := target.trim_prefix(LawsHeld.UNIT_PREFIX)
	return Units.label_of(repo, code, state, code)


## A place courier's end point in pack px (where his road was set to end).
static func place_px(repo: DataRepository, target: String) -> Vector2:
	if target.begins_with(LawsHeld.PROVINCE_PREFIX):
		return MapManors.province_px(repo, target.trim_prefix(LawsHeld.PROVINCE_PREFIX))
	return __town_px(repo, target.trim_prefix(LawsHeld.TOWN_PREFIX))


static func __town_px(repo: DataRepository, town: String) -> Vector2:
	return repo.burgs[town].at if repo.burgs.has(town) else Vector2.ZERO
