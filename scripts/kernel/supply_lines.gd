class_name SupplyLines
extends RefCounted
## Supply lines: ONE per regiment at most, from a realm town, over the road
## to where the column stands each day. A line is ORDERED while the courier
## rides to the town, RIDING while its first wagons are on the road, then
## FLOWING — or CUT on a day a hostile regiment stands by its road (no
## rerouting), or FRONT on a day its town lies AHEAD of the column.
## GameState.supply_lines; whole numbers; regiment code order.

const ORDERED := "ordered"
const RIDING := "riding"
const FLOWING := "flowing"
const CUT := "cut"
## Broken because its town lies on the frontier side of the column (`front_of`):
## it draws and pays nothing, like a cut line, and flows again by itself.
const FRONT := "front"
const RATES := [800, 1000, 1200]


## The line of `code` to read, or null when it has none.
static func line(state: GameState, code: String) -> SupplyLine:
	return state.supply_lines.get(code) if state != null else null


## The town `code`'s line draws on; "" when it has none.
static func town_of(state: GameState, code: String) -> String:
	var ln := line(state, code)
	return ln.town if ln != null else ""


## The state of `code`'s line (ORDERED, RIDING, …); "" when it has none.
static func state_of(state: GameState, code: String) -> String:
	var ln := line(state, code)
	return ln.state if ln != null else ""


## The lines DRAWN broken: every FRONT line — its town
## ahead of the column — in code order; a cut line is not drawn at all.
static func drawn_broken(state: GameState) -> Array:
	var out: Array = []
	if state == null:
		return out
	for c: Variant in state.supply_lines.keys():
		if state.supply_lines[c].state == FRONT:
			out.append(String(c))
	out.sort()
	return out


## The road from `town` to the regiment, pack px (the courier's road:
## RoadGraph.ride_between), the town first and the column last.
static func road_px(repo: DataRepository, state: GameState, code: String, town: String) -> PackedVector2Array:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return PackedVector2Array()
	return road_between_px(repo, town, Units.position_of(repo, state, reg))


## The road from `town` to any pack point (the courier's road), the town first
## and the point last — a march's end, for the supply town chosen on its
## confirm. The courier's road already goes round ground a horse cannot climb
## and crosses water.
static func road_between_px(repo: DataRepository, town: String, to: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not repo.burgs.has(town):
		return out
	var from := MapManors.burg_px(repo, town)
	out.append(from)
	for p: Array in RoadGraph.ride_between(repo, from, to):
		out.append(MapCoords.metres_to_pack(repo, Vector2i(int(p[0]), int(p[1]))))
	if out[out.size() - 1].distance_to(to) > 0.001:
		out.append(to)
	return out


static func road_km(repo: DataRepository, route: PackedVector2Array) -> int:
	var m := 0.0
	for i in range(1, route.size()):
		m += route[i - 1].distance_to(route[i]) * float(MapCoords.metres_per_pack_px(repo))
	return int(m / 1000.0)


## About what a line of rate `rate` costs a day on the road to `town`, in
## MILLIGOLD (the card's and the rate menu's one formula): the month's draw at
## that rate over the road's km, a day of thirty; `km` < 0 measures the road now.
static func day_fee_milli(repo: DataRepository, state: GameState, code: String, town: String,
		rate: int, km := -1) -> int:
	var use := ArmyStores.supply_use(repo, Units.row(repo, code, state), state)
	var length := km if km >= 0 else road_km(repo, road_px(repo, state, code, town))
	@warning_ignore("integer_division")
	return use * rate / 1000 * length * int(repo.bal("supply_cart_milligold_per_unit_km")) / Calendar.DAYS_PER_TICK


## Milligold read in tenths of a gold ("0.4") — for display only.
static func gold_words(milli: int) -> String:
	return "%.1f" % (float(milli) / 1000.0)


static func wagon_days(repo: DataRepository, km: int) -> int:
	var per := maxi(1, int(repo.bal("supply_wagon_km_per_day")))
	@warning_ignore("integer_division")  # whole days, rounded up
	return maxi(1, (km + per - 1) / per)


## Every realm town -> Msg.ok() when it may supply `code` now, else why not
## (a message, order.refused.supply_too_far).
static func eligibility(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var out: Dictionary = {}
	var max_days := int(repo.bal("supply_point_max_days"))
	for town: String in TownStores.realm_towns(repo, state):
		var days := wagon_days(repo, road_km(repo, road_px(repo, state, code, town)))
		out[town] = Msg.ok() if days <= max_days else Msg.make("order.refused.supply_too_far",
			{"town": town, "days": days, "max": max_days})
	return out


## The towns that may supply `code` on a march to `dest_px`: those the
## kernel takes NOW (eligibility, measured from where the column stands, as
## the order is validated when sent) whose wagons also reach the march's
## end within supply_point_max_days, and none AHEAD of the column
## (`mark_ahead`); town -> Msg.ok() or why not (a message:
## order.refused.supply_too_far_end, supply_ahead).
static func march_eligibility(repo: DataRepository, state: GameState, code: String, dest_px: Vector2) -> Dictionary:
	var out := eligibility(repo, state, code)
	var max_days := int(repo.bal("supply_point_max_days"))
	for town: String in out:
		if not Msg.is_ok(out[town]):
			continue
		var days := wagon_days(repo, road_km(repo, road_between_px(repo, town, dest_px)))
		if days > max_days:
			out[town] = Msg.make("order.refused.supply_too_far_end", {"town": town, "days": days, "max": max_days})
	return mark_ahead(repo, state, code, out)


## `why` (town -> Msg.ok() or why not) with every allowed town AHEAD of `code`
## greyed, whichever way or whether it marches; the column is where the
## kernel has it. Returns `why`, changed in place.
static func mark_ahead(repo: DataRepository, state: GameState, code: String, why: Dictionary) -> Dictionary:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return why
	var at := Units.position_of(repo, state, reg)
	var rear := KingSystem.origin(repo, state)
	for town: String in why:
		if Msg.is_ok(why[town]) and is_ahead(repo, rear, at, MapManors.burg_px(repo, town)):
			why[town] = Msg.make("order.refused.supply_ahead", {"town": town})
	return why


## A town is AHEAD of a column at `at` when it lies FARTHER from the crown's
## rear `rear` (its capital's point) than the column by more than
## supply_ahead_km: the frontier side, whichever way the column marches.
## Nearer the rear, or within the tolerance, is not ahead.
## `less_km` narrows the tolerance (a broken line's way back, `front_of`).
static func is_ahead(repo: DataRepository, rear: Vector2, at: Vector2, town: Vector2, less_km := 0.0) -> bool:
	var tol := (repo.bal("supply_ahead_km") - less_km) * 1000.0 / float(MapCoords.metres_per_pack_px(repo))
	return town.distance_to(rear) > at.distance_to(rear) + tol


## Whether `code`'s line from `town` is broken today because the town lies
## AHEAD of the column where it stands now: past supply_ahead_km it
## breaks; a line already broken (`broken`) flows again only within
## supply_ahead_km less supply_front_resume_km, so a column on the
## boundary does not flicker.
static func front_of(repo: DataRepository, state: GameState, code: String, town: String, broken: bool) -> bool:
	var reg := Units.row(repo, code, state)
	if reg == null or not repo.burgs.has(town):
		return false
	return is_ahead(repo, KingSystem.origin(repo, state), Units.position_of(repo, state, reg),
		MapManors.burg_px(repo, town), repo.bal("supply_front_resume_km") if broken else 0.0)


## A supply row's words, a message: order.supply.<key>.<col> ("label" or
## "hint") with `fields` ({town}, {regiment} codes, {days}).
static func words(key: String, fields: Dictionary, col := "hint") -> Dictionary:
	return Msg.make("order.supply.%s.%s" % [key, col], fields)




## The words of a line broken FRONT for the cards ("Broken: Walborough lies on
## the frontier side of the column — …", `front_card`); "" for any other line.
static func front_words(repo: DataRepository, state: GameState, code: String) -> Variant:
	if state_of(state, code) != FRONT:
		return ""
	return words("front_card", {"town": town_of(state, code)})


## The WAR ROOM piece slip's words for a FRONT line (`front_slip`): {title:
## the rubric ("Line broken"), text: the sentence}; {} for any other line.
static func slip_words(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	if state_of(state, code) != FRONT:
		return {}
	return {"title": words("front_slip", {}, "label"),
		"text": words("front_slip", {"town": town_of(state, code)})}


## The news bar's lines for a day's supply events (DayNews, after the day):
## a line turning FRONT and one flowing again, each said once (`front_news`,
## `front_cleared_news`); the other events go only into the dispatch letter.
static func news(repo: DataRepository, state: GameState, events: Array) -> Array:
	var out: Array = []
	for e: Dictionary in events:
		var key := ""
		match String(e.get("type", "")):
			"front":
				key = "front_news"
			"front_cleared":
				key = "front_cleared_news"
			_:
				continue
		out.append(event_words(repo, state, e, key))
	return out


## The supply-point warrants delivered in a day's courier events whose
## wagons now set out (CourierArrivals.deliver's `supply`), for the day's
## supply dispatch.
static func set_out_events(courier_events: Array) -> Array:
	var out: Array = []
	for e: Dictionary in courier_events:
		out.append_array(e.get("supply", []))
	return out


## A front / front_cleared / set_out event in words (`key`: front_news,
## front_cleared_news, set_out_news).
static func event_words(repo: DataRepository, state: GameState, e: Dictionary, key: String) -> Dictionary:
	return words(key, {"regiment": String(e["regiment"]), "town": String(e.get("town", "")), "days": int(e.get("days", 0))})


## The towns in the order the march's confirm lists them: the allowed ones
## first, nearest the column by road first, a tie to the one nearer the
## crown's capital, then by code; the refused after, the same way.
## `km` town -> road km to the column, `to_capital` town -> distance to it.
static func rear_sorted(why: Dictionary, km: Dictionary, to_capital: Dictionary) -> Array:
	var towns: Array = why.keys()
	towns.sort_custom(func(a: String, b: String) -> bool:
		var ra := not Msg.is_ok(why[a])
		var rb := not Msg.is_ok(why[b])
		if ra != rb:
			return rb
		if int(km.get(a, 0)) != int(km.get(b, 0)):
			return int(km.get(a, 0)) < int(km.get(b, 0))
		if float(to_capital.get(a, 0.0)) != float(to_capital.get(b, 0.0)):
			return float(to_capital.get(a, 0.0)) < float(to_capital.get(b, 0.0))
		return a < b)
	return towns


## `rear_sorted` on the pack's roads: each town's road km to `code` where it
## stands, and its distance to the crown's capital.
static func rear_order(repo: DataRepository, state: GameState, code: String, why: Dictionary) -> Array:
	var km := {}
	var to_capital := {}
	var cap_px := KingSystem.origin(repo, state)
	for town: String in why:
		km[town] = road_km(repo, road_px(repo, state, code, town))
		to_capital[town] = MapManors.burg_px(repo, town).distance_to(cap_px)
	return rear_sorted(why, km, to_capital)


## The hostile regiments' positions (data/army/army_hostile_stances.csv), [[px, kingdom]], without those
## the crown shuts up in a town (SiegeGround.shut_in): they reach a road only by a way out (`ways_out`).
static func hostiles(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var shut := SiegeGround.shut_in(repo, state)
	var realm := repo.resolve_realm("player_realm")
	var rows: Array[Unit] = ArmySystem.roster(repo, state).values()
	rows.sort_custom(func(a: Unit, b: Unit) -> bool:
		return a.regiment_code < b.regiment_code)
	for r: Unit in rows:
		var k := r.kingdom_code
		if k == realm or shut.has(r.regiment_code) or not ForeignCourts.stance_of(repo, state, k) in repo.army_hostile_stances:
			continue
		out.append([Units.position_of(repo, state, r), k])
	return out


## The road entries the crown's besiegers have not shut, of the towns where they shut foes up (SiegeBlockade;
## never the countryside or a sea entry), [[px, kingdom]]: there the garrison still comes out upon a road.
static func ways_out(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var shut := SiegeGround.shut_in(repo, state)
	var towns: Array = []
	for code: String in shut:
		if not shut[code] in towns:
			towns.append(shut[code])
	for town: String in towns:
		var rec := Siege.at_town(state, town)
		var ids: Array = rec.entries.keys()
		ids.sort()
		for e: String in ids:
			var way := rec.entries[e]
			if way.closed_by == "" and not way.group in [Siege.COUNTRYSIDE, Siege.SEA]:
				out.append([MapCoords.metres_to_pack(repo, Vector2i(way.x_m, way.y_m)), rec.defender])
	return out


## A line whose regiment GARRISONS a town under siege (ArmyGround.garrison_town,
## SiegeGround.besieged) is cut by the besiegers only where its road (`route`,
## pack px; its line's road_px when empty) passes within siege_entry_reach_m of
## a CLOSED road entry of the town (SiegeBlockade; never the countryside or a
## sea entry; entry id order): {at (that entry's point, PACK px), by (the
## leading host's kingdom), host}; {} otherwise.
static func siege_cut(repo: DataRepository, state: GameState, code: String,
		route := PackedVector2Array()) -> Dictionary:
	var held := ArmyGround.garrison_town(repo, state, code)
	if held == "" or not SiegeGround.besieged(repo, state, held):
		return {}
	if route.is_empty() and line(state, code) != null:
		route = road_px(repo, state, code, town_of(state, code))
	var rec := Siege.at_town(state, held)
	var entries: Dictionary[String, Siege.Entry] = rec.entries if rec != null else {}
	var reach := float(repo.bal("siege_entry_reach_m")) / float(MapCoords.metres_per_pack_px(repo))
	var ids: Array = entries.keys()
	ids.sort()
	for e: String in ids:
		var en := entries[e]
		if en.closed_by == "" or en.group in [Siege.COUNTRYSIDE, Siege.SEA]:
			continue
		var p := MapCoords.metres_to_pack(repo, Vector2i(int(en.x_m), int(en.y_m)))
		for i in range(1, route.size()):
			if Geometry2D.get_closest_point_to_segment(p, route[i - 1], route[i]).distance_to(p) <= reach:
				var host := SiegeGround.lead_of(repo, state, held)
				var kingdom := ""
				for c: String in HostMind.regiments_of(state, host):
					kingdom = Units.realm_of(repo, c, state)
					break
				return {"at": p, "by": kingdom if kingdom != "" else host, "host": host}
	return {}


## Where a hostile regiment stands within supply_cut_reach_m of the road, or a besieged garrison has a way out
## within siege_entry_reach_m of it: {at: the nearest road point (pack px), by: its kingdom}; {} when clear.
static func cut_point(repo: DataRepository, state: GameState, route: PackedVector2Array) -> Dictionary:
	if route.size() < 2:
		return {}
	var cut := __first_within(route, hostiles(repo, state), float(repo.bal("supply_cut_reach_m")) / float(MapCoords.metres_per_pack_px(repo)))
	return cut if not cut.is_empty() else __first_within(route, ways_out(repo, state),
		float(repo.bal("siege_entry_reach_m")) / float(MapCoords.metres_per_pack_px(repo)))


## The first of `places` ([[px, kingdom]]) within `reach` of `route`: {at, by}; {} when none is.
static func __first_within(route: PackedVector2Array, places: Array, reach: float) -> Dictionary:
	for h: Array in places:
		var p: Vector2 = h[0]
		for i in range(1, route.size()):
			var q := Geometry2D.get_closest_point_to_segment(p, route[i - 1], route[i])
			if q.distance_to(p) <= reach:
				return {"at": q, "by": String(h[1])}
	return {}


static func new_record(town: String, rate: int, order_id: int) -> SupplyLine:
	return SupplyLine.new(town, rate, ORDERED, order_id)


const MONTH_KEYS := ["m_drawn", "m_arrived", "m_claimed", "m_skim", "m_fee", "m_buy"]


## A line leaves state.supply_lines (cleared, cancelled, purged): its month's
## counters are folded into the regiment's month (Regiment.Month), so the
## marshal's report still tells of its cartage and its skim is still banked.
static func retire(state: GameState, code: String) -> void:
	var ln := line(state, code)
	if ln != null and state.regiments.has(code):
		__fold_month(Regiment.edit_of(state, code).provisions.month, ln)
	state.supply_lines.erase(code)


## The month figures (MONTH_KEYS and m_bought, house -> units) of `rec`, a line or a month,
## added into `month`; a figure at 0 leaves the month's at rest.
static func __fold_month(month: Regiment.Month, rec: StateRecord) -> void:
	for k: String in MONTH_KEYS:
		month.set(k, int(month.get(k)) + int(rec.get(k)))
	add_houses(month.m_bought, rec.get("m_bought"))


static func add_houses(into: Dictionary, bought: Dictionary) -> void:
	for house: String in bought:
		into[house] = int(into.get(house, 0)) + int(bought[house])


## The record for a `pending` point replacing `old`: ORDERED, the month's
## counters of the line it follows carried over so the marshal's report keeps them.
static func _renewed(old: SupplyLine, pending: SupplyLine.Point) -> SupplyLine:
	var rec := new_record(pending.town, pending.rate, pending.order_id)
	for k: String in ["m_drawn", "m_arrived", "m_claimed", "m_skim", "m_fee", "m_buy", "fee_milli", "buy_milli",
			"arrive_milli", "claim_milli", "skim_milli"]:
		rec.set(k, old.get(k))
	rec.m_bought = old.m_bought.duplicate(true)
	return rec


## ActionSystem's SUPPLY_POINT_SET: a new line waits ORDERED; a line already
## running keeps running and holds the new point as `pending`.
static func order_set(state: GameState, code: String, town: String, rate: int, order_id: int) -> void:
	if line(state, code) == null:
		state.supply_lines[code] = new_record(town, rate, order_id)
	else:
		SupplyLine.edit_of(state, code).pending = SupplyLine.Point.new(town, rate, order_id)


## A supply order delivered (CourierArrivals.deliver: `order`, one of the
## courier's orders, his first when none is given) — at its town, or with the
## column's own courier. An older order than the line's
## newest is set aside; a SET for the town a flowing or cut line already
## draws on changes only its rate. A SET that starts the wagons from the town
## carries `set_out` (the day's supply dispatch: set_out_news).
static func deliver(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder) -> Delivery:
	var code := c.target
	var id := c.id
	var done := Delivery.new()
	match order.action_code:
		"SUPPLY_CARRY_SET":
			var entry: Regiment = state.regiments.get(code)
			if entry == null or entry.carry_order_id > id:
				done.type = Delivery.STALE
				return done
			entry = Regiment.edit_of(state, code)
			entry.carry_days = (order as CourierOrder.Carry).days
			entry.carry_order_id = id
		"SUPPLY_POINT_SET":
			var ln := line(state, code)
			var p: SupplyLine.Point = ln.pending if ln != null else null
			if p != null and p.order_id == id and p.town == ln.town and ln.state in [FLOWING, CUT]:
				# a new rate from the same town: the wagons already roll
				ln = SupplyLine.edit_of(state, code)
				ln.rate = p.rate
				ln.order_id = id
				ln.pending = null
				return done
			if p != null and p.order_id == id:
				ln = _renewed(ln, p)
				state.supply_lines[code] = ln
			elif ln == null or ln.order_id != id:
				done.type = Delivery.STALE
				return done
			else:
				ln = SupplyLine.edit_of(state, code)
			ln.state = RIDING
			var km := road_km(repo, road_px(repo, state, code, ln.town))
			var days := wagon_days(repo, km)
			ln.ready_day = state.absolute_day() + days
			done.set_out = {"type": "set_out", "regiment": code, "town": ln.town, "days": days}
		"SUPPLY_POINT_CLEAR":
			var ln := line(state, code)
			if ln == null or ln.order_id > id:
				done.type = Delivery.STALE
				return done
			var held := ln.pending
			if held != null and held.order_id > id:
				# a newer SET is still riding: the wagons stop, the new point waits
				state.supply_lines[code] = _renewed(ln, held)
			else:
				retire(state, code)
	return done


## Draws up to `units` from `town`: crown, lord, then the house's stock
## BOUGHT at value × (1000 + supply_buy_markup_permille) / 1000 while the
## treasury can pay, the price accrued in milligold on `acc["buy_milli"]`
## (owed, not yet charged) and whole gold taken as it crosses — never past
## what the treasury holds. {got, house, house_gold}. `acc` is a line, or a regiment's
## provisions.
static func _draw(repo: DataRepository, state: GameState, town: String, units: int, acc: StateRecord) -> Dictionary:
	var got := TownStores.take(state, town, "crown", units)
	got += TownStores.take(state, town, "lord", units - got)
	var want := units - got
	var bought := 0
	var paid := 0
	if want > 0:
		@warning_ignore("integer_division")  # whole milligold a unit
		var milli_each := int(repo.bal("army_supply_gold_permille")) * (1000 + int(repo.bal("supply_buy_markup_permille"))) / 1000
		var owed := int(acc.get("buy_milli"))
		var purse := maxi(int(state.metrics.get("treasury", 0.0)) * 1000 - owed, 0)
		@warning_ignore("integer_division")  # whole units the purse covers
		var afford := purse / maxi(milli_each, 1)
		bought = TownStores.take(state, town, "house", mini(want, afford))
		var milli := owed + bought * milli_each
		@warning_ignore("integer_division")  # whole gold, the rest carried
		paid = milli / 1000
		acc.set("buy_milli", milli % 1000)
		if paid > 0:
			Purses.move(state, "treasury", -float(paid), Msg.make("world.month.stock_bought"))
			HouseContract.pay_in(repo, state, MapManors.controller_of(repo, state,
				repo.burgs[town].province_code), paid)
	return {"got": got + bought, "house": bought, "house_gold": paid}


## The units a regiment may still take today: up to `target`, never past
## army_supply_max_days after today's meal.
static func _room(repo: DataRepository, supplies: int, use: int, day: int, target: int) -> int:
	var bite := ArmyStores.day_bite(use, day)
	return maxi(mini(target, ArmyStores.max_units(repo, use) + bite) - supplies, 0)


## The realm town a land unit camps by (ArmySeats.camped_by), which tops it
## up each day; "" on the march, in the field or afloat.
static func home_town(repo: DataRepository, state: GameState, code: String) -> String:
	var held := ArmySeats.camped_by(repo, state, code)
	return held if held != "" and TownStores.is_realm_town(repo, state, held) else ""


## Where a regiment's daily top-up comes from, for the cards: {town: its home
## town ("" in the field), from: that town; while the town's stores are dry
## (the regiment's `supply_dry` mark), the depot, or "" when the realm's other
## towns fed it too (`supply_fed`)}.
static func refill_of(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var town := home_town(repo, state, code)
	var entry: Regiment = state.regiments.get(code) if state != null else null
	var eats: Regiment.Provisions = entry.provisions if entry != null else Regiment.Provisions.new()
	if town == "" or eats.supply_dry != town:
		return {"town": town, "from": town}
	return {"town": town, "from": eats.supply_fed if eats.supply_fed != Regiment.Provisions.UNFED else TownStores.depot(repo, state)}


## The cards' words for refill_of: "" in the field, "<town> tops it up", or
## "<town>'s stores are empty: it is fed from <depot | the realm's stores>".
static func refill_words(repo: DataRepository, state: GameState, code: String) -> Variant:
	var r := refill_of(repo, state, code)
	if String(r["town"]) == "":
		return ""
	if String(r["from"]) == String(r["town"]):
		return Msg.make("supply.refill.tops_up", {"town": String(r["town"])})
	return Msg.make("supply.refill.fed_from", {"town": String(r["town"]), "from": fed_from_words(repo, String(r["from"]))})


## A dry town's feeder in words: the depot's name, or a message for the
## realm's stores ("").
static func fed_from_words(repo: DataRepository, from: String) -> Variant:
	if from == "":
		return Msg.make("supply.refill.realm_stores")
	return repo.burg_label(from)


## A land regiment standing in a realm town is topped up to its carried load each day, free of
## cartage and road, from: its own town (crown, lord, the houses' stock bought); then the depot
## (crown, lord); then the CROWN's stock of the other realm towns, nearest first — but a
## town under siege (SiegeGround.besieged) feeds its garrison from its own stores alone. Nothing
## past its own town is bought. The first day its town falls short returns a `town_dry` event
## {depot, realm: the other towns were drawn}, said once until its town fills it again
## (`supply_dry`);
## `supply_fed` keeps where it was fed from last (the depot, "" the realm's).
## A house's regiment not serving eats its house's stock in a town of its
## house's provinces first, free (ECONOMY_SYSTEM.md §5.2), then draws as every
## regiment does; in another house's town or the crown's (its march home cut
## short: HouseLevies.step_day) that stock is not its house's, and it draws as
## every regiment does there too.
static func _refill_in_town(repo: DataRepository, state: GameState, code: String, reg: Unit) -> Dictionary:
	var entry: Regiment = state.regiments[code]
	var held := home_town(repo, state, code)
	if held == "":
		_wet(state, code)
		return {}
	var use := ArmyStores.supply_use(repo, reg, state)
	@warning_ignore("integer_division")  # whole units, rounded UP so the days in hand read the load (not one short)
	var target := (use * ArmyStores.carry_of(repo, entry) + Calendar.DAYS_PER_TICK - 1) / Calendar.DAYS_PER_TICK \
		+ ArmyStores.day_bite(use, state.day)
	var room := _room(repo, entry.supplies, use, state.day, target)
	if room <= 0:
		return {}
	entry = Regiment.edit_of(state, code)
	var family := HouseMen.house_of(repo, state, code)
	var serving := entry.house_service.service != null
	if not serving and family != MapManors.crown(state) \
			and MapManors.controller_of(repo, state, repo.burgs[held].province_code) == family:
		var own := TownStores.take(state, held, "house", room)
		entry.supplies += own
		room -= own
		if room <= 0:
			_wet(state, code)
			return {}
	var d := _draw(repo, state, held, room, entry.provisions)
	entry.supplies += int(d["got"])
	_count_buy(repo, state, entry.provisions.month, held, d)
	var rest := room - int(d["got"])
	if rest <= 0:
		_wet(state, code)
		return {}
	if SiegeGround.besieged(repo, state, held):
		return {}   # the besiegers let nothing in: the garrison eats what it carries
	var dep := TownStores.depot(repo, state)
	var got := 0
	if dep != held:
		got = TownStores.take(state, dep, "crown", rest)
		got += TownStores.take(state, dep, "lord", rest - got)
	var realm := 0
	if got < rest:   # only now: the other towns' order is read
		for t: String in TownStores.nearest_first(repo, state, held):
			if t != dep:
				realm += TownStores.take(state, t, "crown", rest - got - realm)
			if got + realm >= rest:
				break
	if got + realm <= 0:
		return {}
	entry.supplies += got + realm
	entry.provisions.supply_fed = "" if realm > 0 else dep
	if entry.provisions.supply_dry == held:
		return {}
	entry.provisions.supply_dry = held
	return {"type": "town_dry", "regiment": code, "town": held, "depot": dep, "realm": realm > 0}


## Its own town feeds it again (or it has left town): the dry marks go.
static func _wet(state: GameState, code: String) -> void:
	var eats := state.regiments[code].provisions
	if eats == null or not (eats.supply_dry != "" or eats.supply_fed != Regiment.Provisions.UNFED):
		return
	var marks := Regiment.edit_of(state, code).provisions
	marks.unset("supply_dry")
	marks.unset("supply_fed")


## The month's purchases from the houses on `rec` (a line, or the regiment's month for a
## refill in town) for the marshal's report: m_buy (gold paid), m_bought (house -> units).
static func _count_buy(repo: DataRepository, state: GameState, rec: StateRecord, town: String, d: Dictionary) -> void:
	rec.set("m_buy", int(rec.get("m_buy")) + int(d["house_gold"]))
	if int(d["house"]) <= 0:
		return
	var house := MapManors.controller_of(repo, state, repo.burgs[town].province_code)
	add_houses(rec.get("m_bought"), {house: int(d["house"])})


## Adds `thou` thousandths of a unit to the remainder `key` carried on `ln`
## and returns the whole units now due (the rest stays carried).
static func _carry(ln: SupplyLine, key: String, thou: int) -> int:
	var t := int(ln.get(key)) + thou
	ln.set(key, t % 1000)
	@warning_ignore("integer_division")  # whole units, the rest carried
	return t / 1000


## A flowing line's day: the day's quota at its rate, drawn, thinned by the
## road (`loss`, per mille: its length's and its robbers',
## RoadLoss.whole) and the marshal, its cartage charged.
static func _deliver_line(repo: DataRepository, state: GameState, code: String, reg: Unit,
		ln: SupplyLine, km: int, loss: int) -> void:
	var entry: Regiment = state.regiments[code]
	var use := ArmyStores.supply_use(repo, reg, state)
	@warning_ignore("integer_division")  # the rate's whole units
	var quota := ArmyStores.day_bite(use * ln.rate / 1000, state.day)
	var send := mini(quota, _room(repo, entry.supplies, use, state.day,
		ArmyStores.max_units(repo, use) + ArmyStores.day_bite(use, state.day)))
	if send <= 0:
		return
	var d := _draw(repo, state, ln.town, send, ln)
	var got := int(d["got"])
	var g := Governance.factors(repo, state, "supply_line")
	var eff := int(g["efficiency"])
	var keep := 1000 - loss
	# In thousandths of a unit, each remainder carried on the line, so a
	# month's small daily draws come to what SupplyRoad.months projects: the
	# skim off the draw, then the road and the marshal on the rest.
	var skim_thou := got * int(g["skim"])
	@warning_ignore("integer_division")  # thousandths, floored once a day
	var arrive_thou := (got * 1000 - skim_thou) * keep * eff / 1_000_000
	@warning_ignore("integer_division")  # his word: as if nothing were skimmed
	var claim_thou := got * keep * eff / 1000
	var skimmed := _carry(ln, "skim_milli", skim_thou)
	var arrived := _carry(ln, "arrive_milli", arrive_thou)
	var claimed := _carry(ln, "claim_milli", claim_thou)
	Regiment.edit_of(state, code).supplies += arrived
	var milli := ln.fee_milli + got * km * int(repo.bal("supply_cart_milligold_per_unit_km"))
	@warning_ignore("integer_division")  # whole gold, the rest carried
	var fee := milli / 1000
	ln.fee_milli = milli % 1000
	if fee > 0:
		Purses.move(state, "treasury", -float(fee), Msg.make("world.month.carters"))
	ln.m_drawn += got
	ln.m_arrived += arrived
	ln.m_claimed += claimed
	ln.m_skim += skimmed
	ln.m_fee += fee
	_count_buy(repo, state, ln, ln.town, d)


## The order ids the couriers on the road carry now.
static func _riding_orders(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for c in state.couriers:
		out[c.id] = true
	return out


## An ORDERED line whose own courier no longer rides (lost on the road): a
## `pending` point whose courier still rides becomes the order waited on; a
## SET courier still riding for this line's town (a CLEAR that overwrote its
## id was lost) is waited on again; else null — nothing is coming.
static func _still_ordered(state: GameState, code: String, ln: SupplyLine, riding: Dictionary) -> SupplyLine:
	if riding.has(ln.order_id):
		return ln
	var p := ln.pending
	if p != null and riding.has(p.order_id):
		var rec := _renewed(ln, p)
		state.supply_lines[code] = rec
		return rec
	var newest := 0
	for c in state.couriers:
		if c.target == code and c.id > newest and __points_to(c) == ln.town:
			newest = c.id
	if newest > 0:
		ln = SupplyLine.edit_of(state, code)
		ln.order_id = newest
		return ln
	return null


## The town `c` tells a regiment to draw on, by the last such order he carries; "" for none.
static func __points_to(c: Courier) -> String:
	for i in range(c.orders.size() - 1, -1, -1):
		if c.orders[i].action_code == "SUPPLY_POINT_SET":
			return (c.orders[i] as CourierOrder.Supply).town
	return ""


## The day's supply for every regiment of the realm, in code order
## (TickEngine, after the couriers ride, before the host eats):
## the town refills (a dry town's rest from the depot and the realm), then each line's
## state, interception and delivery. An ORDERED line, or a `pending` point,
## whose courier no longer rides (lost on the road) is dropped
## (_still_ordered). A line whose town lies AHEAD of its column (`front_of`)
## is FRONT: it draws and pays nothing that day, said once as `front`, and
## once as `front_cleared` when it flows again; a CUT road wins over it (its
## foe and place are the news), and a cut that clears on a line still ahead
## turns FRONT, never `restored`. Returns the day's events {type, regiment,
## town, by?, at?, depot?, realm?} for the dispatches; the low / empty /
## town_low warnings are warn_day's, once the host has eaten.
static func day_step(repo: DataRepository, state: GameState) -> Array:
	TownStores.reconcile(repo, state)
	var events: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		var dry := _refill_in_town(repo, state, code, reg)
		if not dry.is_empty():
			events.append(dry)
	var riding := _riding_orders(state)
	var lines: Array = state.supply_lines.keys()
	lines.sort()
	for c in lines:
		var code := String(c)
		var ln: SupplyLine = state.supply_lines[code]
		var reg := Units.row(repo, code, state)
		if reg == null or not state.regiments.has(code):
			retire(state, code)
			continue
		var town := ln.town
		if ln.state == ORDERED and TownStores.is_realm_town(repo, state, town):
			ln = _still_ordered(state, code, ln, riding)
			if ln == null:   # its courier was lost: the town never heard of it
				retire(state, code)
				events.append({"type": "order_lost", "regiment": code, "town": town})
				continue
		if not TownStores.is_realm_town(repo, state, ln.town):
			retire(state, code)
			events.append({"type": "cancelled", "regiment": code, "town": town})
			continue
		town = ln.town
		if ln.pending != null and not riding.has(ln.pending.order_id):
			ln = SupplyLine.edit_of(state, code)
			ln.pending = null
		if ln.state == ORDERED:
			continue
		if ln.state == RIDING and state.absolute_day() < ln.ready_day:
			continue
		# from here the day writes the line: its state, its cut, its wagons
		ln = SupplyLine.edit_of(state, code)
		if ln.state == RIDING:
			ln.state = FLOWING
			# its first wagons arrive at a column that has passed behind the
			# town: only the break is said (below), never an opening
			if not front_of(repo, state, code, town, false):
				events.append({"type": "opened", "regiment": code, "town": town})
		var route := road_px(repo, state, code, town)
		var cut := siege_cut(repo, state, code, route)
		if cut.is_empty():
			cut = cut_point(repo, state, route)
		if not cut.is_empty():
			if ln.state != CUT:
				var at := MapCoords.pack_to_metres(repo, cut["at"])
				ln.cut_x_m = at.x
				ln.cut_y_m = at.y
				ln.cut_by = String(cut["by"])
				var ev := {"type": "cut", "regiment": code, "town": town, "by": String(cut["by"]), "at": cut["at"]}
				if cut.has("host"):
					ev["host"] = String(cut["host"])
				events.append(ev)
			ln.state = CUT
			continue
		if front_of(repo, state, code, town, ln.state == FRONT):
			if ln.state != FRONT:
				ln.state = FRONT
				ln.clear_cut()
				events.append({"type": "front", "regiment": code, "town": town})
			continue   # broken: no stores, no cartage, as a cut line
		if ln.state == FRONT:
			ln.state = FLOWING
			events.append({"type": "front_cleared", "regiment": code, "town": town})
		if ln.state == CUT:
			ln.state = FLOWING
			ln.clear_cut()
			events.append({"type": "restored", "regiment": code, "town": town})
		# the road's length and its robbers (the marks and the hazards) read
		# once a line a day
		var km := road_km(repo, route)
		var loss := CampSystem.reduced_supply_loss(repo, state, code, RoadLoss.of(repo, state, code, route).whole(repo, km))
		_deliver_line(repo, state, code, reg, ln, km, loss)
	TownStores.sync_metrics(repo, state, Msg.make("world.month.army_supply"))
	return events


## Low and empty regiments, and supply towns running short, each said when its
## state gets worse and not again until it has recovered (the `supply_warn` mark on
## the regiment, `warned` on the line): it holds `supply_recovered_days` more than
## the days it was warned at. One that lives from hand to mouth, a day's bread one day
## and none the next, is told of once. TickEngine runs it after the host has eaten the day.
static func warn_day(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var low := int(repo.bal("army_supply_low_days"))
	var margin := int(repo.bal("supply_recovered_days"))
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		var entry: Regiment = state.regiments[code]
		var use := ArmyStores.supply_use(repo, reg, state)
		if use <= 0:
			continue   # it eats nothing: never low, never empty
		var days := ArmyStores.days_in_hand(entry.supplies, use)
		var now := "empty" if entry.supplies <= 0 else ("low" if days < low else "")
		var warned := entry.provisions.supply_warn
		if now == "" and days >= low + margin:
			Regiment.edit_of(state, code).provisions.supply_warn = ""
		elif now != "" and now != warned and warned != "empty":
			Regiment.edit_of(state, code).provisions.supply_warn = now
			out.append({"type": now, "regiment": code, "town": town_of(state, code)})
	var warn_days := int(repo.bal("supply_warn_town_days"))
	var draw: Dictionary = {}
	var keys: Array = state.supply_lines.keys()
	keys.sort()
	for code: String in keys:
		var ln: SupplyLine = state.supply_lines[code]
		if ln.state != FLOWING:
			continue
		var use := ArmyStores.supply_use(repo, Units.row(repo, code, state), state)
		@warning_ignore("integer_division")  # the month's whole units
		draw[ln.town] = int(draw.get(ln.town, 0)) + use * ln.rate / 1000
	var towns: Array = draw.keys()
	towns.sort()
	for t: String in towns:
		var holds := TownStores.days_of_stock(state, t, int(draw[t]))
		for code: String in keys:
			var ln: SupplyLine = state.supply_lines[code]
			if ln.town != t:
				continue
			var short := holds < warn_days
			if short and ln.warned != "town_low":
				out.append({"type": "town_low", "regiment": code, "town": t, "days": holds})
			var now := "town_low" if short else ("" if holds >= warn_days + margin else ln.warned)
			if now != ln.warned:
				SupplyLine.edit_of(state, code).warned = now
	return out


## The month's close (TickEngine.advance): a row per land regiment for the
## marshal's report, the skims banked (Governance.add_skims), the month's
## counters reset. The in-town refills of a regiment's own entry count with
## its line's purchases. The carried remainders (*_milli) are fractions still
## owed, and cross the month.
static func settle_month(repo: DataRepository, state: GameState) -> Array:
	var rows: Array = []
	var gov := Governance.governor_of(repo, state, "supply_line")
	var upg := TownStores.units_per_gold(repo)
	var codes: Array = ArmySystem.ordered(repo, state, state.regiments.keys())
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		var entry: Regiment = state.regiments[code]
		var ln := line(state, code)
		var use := ArmyStores.supply_use(repo, reg, state)
		# The month's figures: the line's own plus those folded onto the regiment
		# (its refills in town, a line retired mid-month).
		var sum := Regiment.Month.new()
		if ln != null:
			__fold_month(sum, ln)
		var folded := entry.provisions.month
		if folded != null:
			__fold_month(sum, folded)
		var skimmed := TownStores.gold_of_units(repo, sum.m_skim)
		var route := PackedVector2Array() if ln == null else road_px(repo, state, code, ln.town)
		var km := road_km(repo, route)
		var robbed := RoadLoss.of(repo, state, code, route)
		rows.append({"code": code, "town": town_of(state, code), "rate": ln.rate if ln != null else 0,
			"days": ArmyStores.days_in_hand(entry.supplies, use), "carry": ArmyStores.carry_of(repo, entry),
			"km": km, "loss_permille": robbed.whole(repo, km),
			"robbers": robbed.names(),
			"drawn": sum.m_drawn, "arrived": sum.m_arrived,
			"claimed": sum.m_claimed, "fee": sum.m_fee,
			"buy": sum.m_buy, "bought": sum.m_bought,
			"skimmed": skimmed, "governor": gov})
		if ln != null:
			ln = SupplyLine.edit_of(state, code)
			for k: String in MONTH_KEYS:
				ln.set(k, 0)
			ln.m_bought = {}
		var month := Regiment.edit_of(state, code).provisions.month
		month.m_drawn = 0
		month.m_arrived = 0
		month.m_claimed = 0
		month.m_fee = 0
		month.m_buy = 0
		# the fraction of a gold not yet banked is still owed, and stays
		month.m_skim = sum.m_skim % upg
		month.m_bought = {}
	Governance.add_skims(state, rows, "supply_line")
	return rows
