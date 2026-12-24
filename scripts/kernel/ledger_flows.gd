class_name LedgerFlows
extends RefCounted
## The LEDGER's flows: the supply chain (workshops, stocks, dispatches,
## sales, garrisons, who governs and skims a flow) and industry and trade
## (raised, built, consumed, traded, tolls). Read only;
## LedgerResolvers.run dispatches a link type to them.

# --- the supply chain --------------
# Each reads the ONE plan function the tick settles, so the LEDGER's figures
# are the month's own; the crown's own depots, so every account is full.

static func workshops(repo: DataRepository, state: GameState, id: String, inward: bool) -> Array[LedgerLink.Reading]:
	var rows := LedgerResolvers.workshop_plan(repo, state)
	var key := "take" if inward else "make"
	if id == "":
		var n := 0
		var said := 0
		for row: Dictionary in rows:
			n += int(row[key])
			said += int(row["claimed"])
		if inward:
			return [LedgerLink.Reading.of_types("civil_goods", "workshop", n, "gold")]
		return [LedgerLink.Reading.of_types("workshop", "strategic_goods", n, "gold") \
			.claimed([_governor_says(repo, state, "workshop", said)])]
	var out: Array[LedgerLink.Reading] = []
	for row: Dictionary in rows:
		var wid := "workshop:%d" % int(row["cell"])
		if id != wid:
			continue
		if inward:
			out.append(LedgerLink.Reading.between("type:civil_goods", wid, int(row["take"]), "gold"))
		else:
			out.append(LedgerLink.Reading.between(wid, "type:strategic_goods", int(row["make"]), "gold") \
				.claimed([_governor_says(repo, state, "workshop", int(row["claimed"]))]))
	return out


static func supply(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var months := LedgerResolvers.supply_plan(repo, state)
	if id == "":
		var n := 0
		var said := 0
		for month: SupplyRoad.Month in months:
			n += month.delivered
			said += month.claimed
		return [LedgerLink.Reading.of_types("supply_line", "regiment", n, "units") \
			.claimed(_two_claims(repo, state, "supply_line", said, n, "ledger.source.regiments_count"))]
	var out: Array[LedgerLink.Reading] = []
	for month: SupplyRoad.Month in months:
		var line := "supply_line:" + month.code
		if id == line or id == "regiment:" + month.code:
			out.append(LedgerLink.Reading.between(line, "regiment:" + month.code, month.delivered, "units") \
				.claimed(_two_claims(repo, state, "supply_line", month.claimed, month.delivered, "ledger.source.regiment_count")))
	return out


## manor -> town: the month's strategic goods into its catchment town
## (gold).
static func stocks(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	if id == "":
		var inflow := TownStores.month_inflow(repo, state)
		var n := 0
		for t: String in inflow:
			n += int(inflow[t]["lord"]) + int(inflow[t]["crown"]) + int(inflow[t]["house"])
		return [LedgerLink.Reading.of_types("manor", "town", n, "gold")]
	var out: Array[LedgerLink.Reading] = []
	if id.begins_with("manor:"):
		var cell := int(id.substr(6))
		var town := String(TownStores.catchment(repo, state).get(cell, ""))
		if town != "":
			out.append(LedgerLink.Reading.between(id, "town:" + town, int(RealmEconomy.line_of(repo, state, cell)["strategic"]), "gold",
				LedgerLinks.manor_subj(repo, cell)))
	elif id.begins_with("town:"):
		for cell: int in _cells_of_town(repo, state).get(id.substr(5), []):
			out.append(LedgerLink.Reading.between("manor:%d" % cell, id, int(RealmEconomy.line_of(repo, state, cell)["strategic"]), "gold",
				LedgerLinks.manor_subj(repo, cell)))
	return out


## town -> its catchment's cells in order, built once per memo (one index for
## the whole galaxy rather than a scan of the catchment per town asked).
static func _cells_of_town(repo: DataRepository, state: GameState) -> Dictionary:
	if LedgerResolvers.memo_active() and LedgerResolvers.memo_has("town_cells"):
		return LedgerResolvers.memo_value("town_cells")
	var catch := TownStores.catchment(repo, state)
	var cells: Array = catch.keys()
	cells.sort()
	var idx: Dictionary = {}
	for cell: int in cells:
		(idx.get_or_add(String(catch[cell]), []) as Array).append(cell)
	if LedgerResolvers.memo_active():
		LedgerResolvers.memo_put("town_cells", idx)
	return idx


## town -> supply_line: what each line draws in the month (gold).
static func dispatches(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var months := LedgerResolvers.supply_plan(repo, state)
	if id == "":
		var n := 0
		for month: SupplyRoad.Month in months:
			n += month.paid
		return [LedgerLink.Reading.of_types("town", "supply_line", n, "gold")]
	var out: Array[LedgerLink.Reading] = []
	for month: SupplyRoad.Month in months:
		var lid := "supply_line:" + month.code
		var tid := "town:" + month.road.town
		if id == lid or id == tid:
			out.append(LedgerLink.Reading.between(tid, lid, month.paid, "gold"))
	return out


## house -> town: what the crown bought from a house this month (gold, from
## the lines' month counters).
static func sells_to(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var by: Dictionary = {}
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var ln: Dictionary = state.supply_lines.get(code, {})
		var entry: Dictionary = state.regiments[code]
		# the line's own purchases, and the entry's (top-ups in town, a retired
		# line's): the town that sold them is the line's, else the one held
		var sold := {}
		SupplyLines.add_houses(sold, ln.get("m_bought", {}))
		SupplyLines.add_houses(sold, entry.get("m_bought", {}))
		if sold.is_empty():
			continue
		var town := String(ln.get("town", ""))
		if town == "":
			town = ArmyGround.camped_by(repo, state, code)
		if town == "":
			continue
		for house: String in sold:
			var key := "%s>%s" % [house, town]
			by[key] = int(by.get(key, 0)) + TownStores.gold_of_units(repo, int(sold[house]))
	if id == "":
		var n := 0
		for k: String in by:
			n += int(by[k])
		if n <= 0:
			return []
		return [LedgerLink.Reading.of_types("house", "town", n, "gold")]
	var out: Array[LedgerLink.Reading] = []
	var keys: Array = by.keys()
	keys.sort()
	for k: String in keys:
		var parts := k.split(">")
		var hid := "house:" + parts[0]
		var tid := "town:" + parts[1]
		if id == hid or id == tid:
			out.append(LedgerLink.Reading.between(hid, tid, int(by[k]), "gold"))
	return out


static func _governor_says(repo: DataRepository, state: GameState, flow: String, said: int) -> LedgerLink.Account:
	return LedgerLink.Account.figure(said, _governor_source(repo, state, flow), state.absolute_day())


## The two accounts of a flow somebody counts in at its end: what its governor
## says he sent, and what arrived by the count of the message `counter`: a
## regiment's (or, at the type level, the regiments'), the treasury's.
static func _two_claims(repo: DataRepository, state: GameState, flow: String, said: int, counted: int,
		counter: String) -> Array[LedgerLink.Account]:
	return [_governor_says(repo, state, flow, said),
		LedgerLink.Account.figure(counted, Msg.make(counter), state.absolute_day())]


## "Steward: Mirella of the Weighhouse" — the governor's word under HIS OWN
## seat's office, and "(given the supply lines)" when the flow was given
## away from its seat (e.g. Father Odo is the Chaplain).
static func _governor_source(repo: DataRepository, state: GameState, flow: String) -> Dictionary:
	var gid := Governance.governor_of(repo, state, flow)
	if gid == "":
		return Msg.make("ledger.source.no_account")
	var seats: Array = state.council.keys()
	seats.sort()
	var office := ""
	for seat: String in seats:
		if String(state.council[seat]) == gid:
			office = seat
			break
	var out := Msg.make("ledger.source.governor", {"character": gid}) if office == "" \
		else Msg.make("ledger.source.office", {"seat": office, "character": gid})
	var row: Dictionary = repo.ledger_governance.get(flow, {})
	if gid != String(state.council.get(String(row.get("seat", "")), "")):
		out = Msg.make("ledger.source.given", {"source": out, "flow": flow})
	return out


static func instances_of_flow(repo: DataRepository, state: GameState, flow: String) -> Array:
	var out: Array = []
	match flow:
		"workshop":
			for c: int in WorkshopSystem.cells(repo, state):
				out.append("workshop:%d" % c)
		"supply_line":
			for month: SupplyRoad.Month in LedgerResolvers.supply_plan(repo, state):
				out.append("supply_line:" + month.code)
		"trade_route":
			for row: Dictionary in LedgerResolvers.routes(repo, state):
				out.append("trade_route:" + String(row["kingdom"]))
		"works":
			# the building works are drawn on the artisans who do them
			for code: String in MapManors.controlled_provinces(repo, state):
				out.append("artisans:" + code)
		_:
			push_error("LedgerResolvers: no instances for flow '%s'" % flow)
	return out


## Who governs a flow's instances: a tie (flow -1) from the man who governs
## it now to each workshop / supply line / trade route / the artisans of
## each province. The link row's to_type names the flow through its LEDGER
## type (Governance.flow_of_type: the artisans are the works').
static func governs(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array[LedgerLink.Reading]:
	var flow := Governance.flow_of_type(repo, to_t)
	var gid := Governance.governor_of(repo, state, flow)
	if gid == "":
		# An empty seat: the type level still draws the tie,
		# greyed and saying no one governs it; there is no man to draw it from
		# at the instance level.
		if id != "":
			return []
		var t := LedgerLink.Reading.of_types("character", to_t, LedgerLink.Account.TIE, "count")
		t.vacant = true
		return [t]
	if id == "":
		return [LedgerLink.Reading.of_types("character", to_t, LedgerLink.Account.TIE, "count")]
	var who := "character:" + gid
	var out: Array[LedgerLink.Reading] = []
	if id.begins_with("character:") and id != who:
		return out   # governs nothing here: the flow's instances need not be listed
	for node: String in instances_of_flow(repo, state, flow):
		if id == node or id == who:
			out.append(LedgerLink.Reading.tie(who, node))
	return out


## What an audit caught: ONE link per caught
## man and flow, character -> the flow's TYPE, carrying his caught total on
## it. Keyed on GameState.caught — whoever was caught, governor now or not —
## so it survives a handover; drawn on his own ego (and the type level),
## never on a workshop's or a supply line's.
static func skims(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array[LedgerLink.Reading]:
	var flow := Governance.flow_of_type(repo, to_t)
	var ids: Array = state.caught.keys()
	ids.sort()
	var all := 0
	var out: Array[LedgerLink.Reading] = []
	for gid: String in ids:
		var total := 0
		for hit: Dictionary in state.caught[gid]:
			if String(hit["flow"]) == flow:
				total += int(hit["amount"])
		all += total
		if total > 0 and id == "character:" + gid:
			out.append(LedgerLink.Reading.between(id, "type:" + to_t, total, "gold"))
	if id == "":
		if all <= 0:
			return []
		return [LedgerLink.Reading.of_types("character", to_t, all, "gold")]
	return out


## The unit holding a town's seat garrisons that town (ArmyGround.seated_in;
## one camped round it, or halted in the open, does not).
static func garrisons(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var seats := LedgerResolvers.memo_bucket("garrison_towns") if LedgerResolvers.memo_active() else {}
	if seats.is_empty():
		var codes: Array = state.regiments.keys()
		codes.sort()
		for c: String in codes:
			seats[c] = ArmyGround.seated_in(repo, state, c)
	var out: Array[LedgerLink.Reading] = []
	for c: String in seats:
		var town := String(seats[c])
		if town == "":
			continue
		var rid := "regiment:" + c
		if id == "" or id == rid or id == "town:" + town:
			out.append(LedgerLink.Reading.tie(rid, "town:" + town))
	if id == "":
		return [LedgerLink.Reading.of_types("regiment", "town", out.size(), "count")]
	return out


# --- industry and trade -------
# Each reads the ONE function the tick settles (IndustrySystem.plan,
# ManorBuildings.work_speed_permille, MarketSystem.routes / market_value): the
# crown's own books, every account full.

## The pool a goods type sphere stands for.
static func _pool_of_type(to_t: String) -> String:
	return "strategic" if to_t == "strategic_goods" else "civil"


## The buildings the artisans of a crown province raise: every building
## standing, or in work, on a crown manor of that province, cells ascending,
## codes sorted. [[cell, code]].
static func _raised_in(repo: DataRepository, state: GameState, province: String) -> Array:
	var out: Array = []
	for cell: int in MapManors.manors_of_province(repo, province, state):
		if not MapManors.is_crowns(repo, state, cell):
			continue
		var codes: Array = ManorBuildings.buildings_of(state, cell)
		for w: Dictionary in ManorBuildings.works_of(state, cell):
			if not String(w["building"]) in codes:
				codes.append(String(w["building"]))
		codes.sort()
		for code: String in codes:
			out.append([cell, code])
	return out


## artisans -> building: the pace the artisans add to a province's works, per
## mille over the plain 1000 (work_speed_permille − 1000). The type level
## carries the home province's bonus.
static func builds(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	if id == "":
		var home := MapManors.home_province(repo, state)
		var bonus := 0 if home == "" else ManorBuildings.work_speed_permille(repo, state, home) - 1000
		return [LedgerLink.Reading.of_types("artisans", "building", bonus, "permille")]
	var provinces: Array = []
	if id.begins_with("artisans:"):
		provinces = [LedgerLinks.rest(id)]
	elif id.begins_with("building:"):
		provinces = [MapManors.province_of(repo, int(LedgerLinks.rest(id).get_slice(":", 0)), state)]
	var mine := MapManors.controlled_provinces(repo, state)
	var out: Array[LedgerLink.Reading] = []
	for p: String in provinces:
		if not p in mine:
			continue
		var bonus := ManorBuildings.work_speed_permille(repo, state, p) - 1000
		for pair: Array in _raised_in(repo, state, p):
			var bid := "building:%d:%s" % [int(pair[0]), String(pair[1])]
			if id == bid or id == "artisans:" + p:
				out.append(LedgerLink.Reading.between("artisans:" + p, bid, bonus, "permille"))
	return out


## building -> civil / strategic goods: the gold of inputs a building buys
## from the lord's pool of `to_t` a month (IndustrySystem.plan's rows of that
## pool, summed per building); the type level every building's.
static func consumes(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array[LedgerLink.Reading]:
	var pool := _pool_of_type(to_t)
	var by: Dictionary = {}  # building node id -> gold, in the plan's order
	var total := 0
	for row: Dictionary in LedgerResolvers.industry_plan(repo, state):
		if String(row["pool"]) != pool:
			continue
		var bid := "building:%d:%s" % [int(row["cell"]), String(row["code"])]
		by[bid] = int(by.get(bid, 0)) + int(row["gold"])
		total += int(row["gold"])
	if id == "":
		return [LedgerLink.Reading.of_types("building", to_t, total, "gold")]
	if not by.has(id):
		return []
	return [LedgerLink.Reading.between(id, "type:" + to_t, int(by[id]), "gold")]


## market -> civil / strategic goods: a realm market's stock of the
## pool's goods at its own prices (MarketSystem.market_value); the type
## level every realm market's.
static func trades(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array[LedgerLink.Reading]:
	var pool := _pool_of_type(to_t)
	var markets := MarketSystem.realm_markets(repo, state)
	if id == "":
		var total := 0
		for m: String in markets:
			total += MarketSystem.market_value(repo, m, pool)
		return [LedgerLink.Reading.of_types("market", to_t, total, "gold")]
	if id.begins_with("market:") and LedgerLinks.rest(id) in markets:
		return [LedgerLink.Reading.between(id, "type:" + to_t, MarketSystem.market_value(repo, LedgerLinks.rest(id), pool), "gold")]
	return []


## trade_route -> gold: the toll a route pays the treasury a month, as a
## governed flow: the steward's word (the toll he collects, whole) and the
## treasury's own count (what reaches it, less his skim) — a venal steward
## splits the thread.
static func routes_to_gold(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var rows := LedgerResolvers.routes(repo, state)
	if id == "":
		var said := 0
		var paid := 0
		for r: Dictionary in rows:
			said += int(r["claimed"])
			paid += int(r["toll"])
		return [LedgerLink.Reading.of_types("trade_route", "gold", paid, "gold") \
			.claimed(_two_claims(repo, state, "trade_route", said, paid, "ledger.source.treasury_count"))]
	var out: Array[LedgerLink.Reading] = []
	for r: Dictionary in rows:
		var rid := "trade_route:" + String(r["kingdom"])
		if id != rid:
			continue
		out.append(LedgerLink.Reading.between(rid, "type:gold", int(r["toll"]), "gold") \
			.claimed(_two_claims(repo, state, "trade_route", int(r["claimed"]), int(r["toll"]), "ledger.source.treasury_count")))
	return out


## civil goods -> peasants: the bread the crown gives a province this month,
## its part of the court's ration (TickEngine.ration_of) by its people. The
## provinces' parts add up to the ration.
static func rations(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	if not id.begins_with("peasants:"):
		return []
	var parts := LedgerResolvers.ration_parts(repo, state)
	var province := LedgerLinks.rest(id)
	if not parts.has(province):
		return []
	return [LedgerLink.Reading.between("type:civil_goods", id, int(parts[province]), "gold")]


## house -> gold: the dues each house of the realm paid the crown this month
## (RealmEconomy.purses), whole gold; the type level is their sum. A house that
## paid nothing has no link.
static func dues(repo: DataRepository, state: GameState, id: String) -> Array[LedgerLink.Reading]:
	var months := LedgerResolvers.house_months(repo, state)
	if id == "":
		var n := 0
		for family: String in months:
			n += int((months[family] as Dictionary)["paid"])
		if n <= 0:
			return []
		return [LedgerLink.Reading.of_types("house", "gold", n, "gold")]
	var family := LedgerLinks.rest(id)
	if id != "house:" + family or not months.has(family) or int((months[family] as Dictionary)["paid"]) <= 0:
		return []
	return [LedgerLink.Reading.between(id, "type:gold", int((months[family] as Dictionary)["paid"]), "gold")]
