class_name LedgerFlows
extends RefCounted
## The LEDGER's flows: the supply chain (workshops, stocks, dispatches,
## sales, garrisons, who governs and skims a flow; spec
## 2026-09-30-ledger-supply-design) and industry and trade (raised, built,
## consumed, traded, tolls; spec 2026-09-30-ledger-industry-trade-design).
## Read only; LedgerResolvers.run dispatches a link type to them.

# --- the supply chain (spec 2026-09-30-ledger-supply-design §5) --------------
# Each reads the ONE plan function the tick settles, so the LEDGER's figures
# are the month's own; the crown's own depots, so every account is full.

static func workshops(repo: DataRepository, state: GameState, id: String, inward: bool) -> Array:
	var rows := LedgerResolvers.workshop_plan(repo, state)
	var key := "take" if inward else "make"
	if id == "":
		var n := 0
		var said := 0
		for row: Dictionary in rows:
			n += int(row[key])
			said += int(row["claimed"])
		if inward:
			return [LedgerLinks.type_link("civil_goods", "workshop", n, "gold")]
		var t := LedgerLinks.type_link("workshop", "strategic_goods", n, "gold")
		t["claims"] = [{"value": said, "source": _governor_source(repo, state, "workshop")}]
		return [t]
	var out: Array = []
	for row: Dictionary in rows:
		var wid := "workshop:%d" % int(row["cell"])
		if id != wid:
			continue
		if inward:
			out.append(LedgerLinks.link("type:civil_goods", wid, int(row["take"]), "gold"))
		else:
			var l := LedgerLinks.link(wid, "type:strategic_goods", int(row["make"]), "gold")
			l["claims"] = [{"value": int(row["claimed"]), "source": _governor_source(repo, state, "workshop")}]
			out.append(l)
	return out


static func supply(repo: DataRepository, state: GameState, id: String) -> Array:
	var rows := LedgerResolvers.supply_plan(repo, state)
	if id == "":
		var n := 0
		var said := 0
		for row: Dictionary in rows:
			n += int(row["delivered"])
			said += int(row["claimed"])
		var t := LedgerLinks.type_link("supply_line", "regiment", n, "units")
		t["claims"] = _supply_claims(repo, state, said, n, Msg.make("ledger.source.regiments_count"))
		return [t]
	var out: Array = []
	for row: Dictionary in rows:
		var code := String(row["code"])
		var line := "supply_line:" + code
		if id == line or id == "regiment:" + code:
			var l := LedgerLinks.link(line, "regiment:" + code, int(row["delivered"]), "units")
			l["claims"] = _supply_claims(repo, state, int(row["claimed"]), int(row["delivered"]),
				Msg.make("ledger.source.regiment_count"))
			out.append(l)
	return out


## manor -> town: the month's strategic goods into its catchment town (gold;
## spec 2026-10-07-army-supply-lines §2.3).
static func stocks(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		var inflow := TownStores.month_inflow(repo, state)
		var n := 0
		for t: String in inflow:
			n += int(inflow[t]["lord"]) + int(inflow[t]["crown"]) + int(inflow[t]["house"])
		return [LedgerLinks.type_link("manor", "town", n, "gold")]
	var out: Array = []
	if id.begins_with("manor:"):
		var cell := int(id.substr(6))
		var town := String(TownStores.catchment(repo, state).get(cell, ""))
		if town != "":
			out.append(LedgerLinks.link(id, "town:" + town, int(RealmEconomy.line_of(repo, state, cell)["strategic"]), "gold",
				LedgerLinks.manor_subj(repo, cell)))
	elif id.begins_with("town:"):
		for cell: int in _cells_of_town(repo, state).get(id.substr(5), []):
			out.append(LedgerLinks.link("manor:%d" % cell, id, int(RealmEconomy.line_of(repo, state, cell)["strategic"]), "gold",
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
static func dispatches(repo: DataRepository, state: GameState, id: String) -> Array:
	var rows := LedgerResolvers.supply_plan(repo, state)
	if id == "":
		var n := 0
		for row: Dictionary in rows:
			n += int(row["paid"])
		return [LedgerLinks.type_link("town", "supply_line", n, "gold")]
	var out: Array = []
	for row: Dictionary in rows:
		var lid := "supply_line:" + String(row["code"])
		var tid := "town:" + String(row["town"])
		if id == lid or id == tid:
			out.append(LedgerLinks.link(tid, lid, int(row["paid"]), "gold"))
	return out


## house -> town: what the crown bought from a house this month (gold, from
## the lines' month counters).
static func sells_to(repo: DataRepository, state: GameState, id: String) -> Array:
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
		return [LedgerLinks.type_link("house", "town", n, "gold")] if n > 0 else []
	var out: Array = []
	var keys: Array = by.keys()
	keys.sort()
	for k: String in keys:
		var parts := k.split(">")
		var hid := "house:" + parts[0]
		var tid := "town:" + parts[1]
		if id == hid or id == tid:
			out.append(LedgerLinks.link(hid, tid, int(by[k]), "gold"))
	return out


## A supply line's two accounts (spec 2026-09-30-ledger-governors-design §4):
## what the marshal says he delivered, and what the regiment (or, at the
## type level, the regiments) counted in.
static func _supply_claims(repo: DataRepository, state: GameState, said: int, counted: int,
		counter: Variant) -> Array:
	return [{"value": said, "source": _governor_source(repo, state, "supply_line")},
		{"value": counted, "source": counter}]


## "Steward: Mirella of the Weighhouse" — the governor's word under HIS OWN
## seat's office, and "(given the supply lines)" when the flow was given
## away from its seat (fix round 1: Father Odo is the Chaplain).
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
			for row: Dictionary in LedgerResolvers.supply_plan(repo, state):
				out.append("supply_line:" + String(row["code"]))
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


## Who governs a flow's instances (spec §4): a tie (flow -1) from the man
## who governs it now to each workshop / supply line / trade route / the
## artisans of each province. The link row's to_type names the flow through
## its LEDGER type (Governance.flow_of_type: the artisans are the works').
static func governs(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array:
	var flow := Governance.flow_of_type(repo, to_t)
	var gid := Governance.governor_of(repo, state, flow)
	if gid == "":
		# An empty seat (final review M8): the type level still draws the tie,
		# greyed and saying no one governs it; there is no man to draw it from
		# at the instance level.
		if id != "":
			return []
		var t := LedgerLinks.type_link("character", to_t, -1, "count")
		t["vacant"] = true
		return [t]
	if id == "":
		return [LedgerLinks.type_link("character", to_t, -1, "count")]
	var who := "character:" + gid
	var out: Array = []
	for node: String in instances_of_flow(repo, state, flow):
		if id == node or id == who:
			out.append(LedgerLinks.link(who, node, -1, "count"))
	return out


## What an audit caught (spec §4, fix round 1 ruling): ONE link per caught
## man and flow, character -> the flow's TYPE, carrying his caught total on
## it. Keyed on GameState.caught — whoever was caught, governor now or not —
## so it survives a handover; drawn on his own ego (and the type level),
## never on a workshop's or a supply line's.
static func skims(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array:
	var flow := Governance.flow_of_type(repo, to_t)
	var ids: Array = state.caught.keys()
	ids.sort()
	var all := 0
	var out: Array = []
	for gid: String in ids:
		var total := 0
		for hit: Dictionary in state.caught[gid]:
			if String(hit["flow"]) == flow:
				total += int(hit["amount"])
		all += total
		if total > 0 and id == "character:" + gid:
			out.append(LedgerLinks.link(id, "type:" + to_t, total, "gold"))
	if id == "":
		return [LedgerLinks.type_link("character", to_t, all, "gold")] if all > 0 else []
	return out


## The unit holding a town's seat garrisons that town (ArmyGround.seated_in;
## one camped round it, or halted in the open, does not).
static func garrisons(repo: DataRepository, state: GameState, id: String) -> Array:
	var seats := LedgerResolvers.memo_bucket("garrison_towns") if LedgerResolvers.memo_active() else {}
	if seats.is_empty():
		var codes: Array = state.regiments.keys()
		codes.sort()
		for c: String in codes:
			seats[c] = ArmyGround.seated_in(repo, state, c)
	var out: Array = []
	for c: String in seats:
		var town := String(seats[c])
		if town == "":
			continue
		var rid := "regiment:" + c
		if id == "" or id == rid or id == "town:" + town:
			out.append(LedgerLinks.link(rid, "town:" + town, -1, "count"))
	if id == "":
		return [LedgerLinks.type_link("regiment", "town", out.size(), "count")]
	return out


# --- industry and trade (spec 2026-09-30-ledger-industry-trade-design) -------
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


## artisans -> building (M5): the pace the artisans add to a province's
## works, per mille over the plain 1000 (work_speed_permille − 1000). The type
## level carries the home province's bonus.
static func builds(repo: DataRepository, state: GameState, id: String) -> Array:
	if id == "":
		var home := MapManors.home_province(repo, state)
		var bonus := 0 if home == "" else ManorBuildings.work_speed_permille(repo, state, home) - 1000
		return [LedgerLinks.type_link("artisans", "building", bonus, "permille")]
	var provinces: Array = []
	if id.begins_with("artisans:"):
		provinces = [LedgerLinks.rest(id)]
	elif id.begins_with("building:"):
		provinces = [MapManors.province_of(repo, int(LedgerLinks.rest(id).get_slice(":", 0)), state)]
	var mine := MapManors.controlled_provinces(repo, state)
	var out: Array = []
	for p: String in provinces:
		if not p in mine:
			continue
		var bonus := ManorBuildings.work_speed_permille(repo, state, p) - 1000
		for pair: Array in _raised_in(repo, state, p):
			var bid := "building:%d:%s" % [int(pair[0]), String(pair[1])]
			if id == bid or id == "artisans:" + p:
				out.append(LedgerLinks.link("artisans:" + p, bid, bonus, "permille"))
	return out


## building -> civil / strategic goods (M5): the gold of inputs a building
## buys from the lord's pool of `to_t` a month (IndustrySystem.plan's rows of
## that pool, summed per building); the type level every building's.
static func consumes(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array:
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
		return [LedgerLinks.type_link("building", to_t, total, "gold")]
	return [LedgerLinks.link(id, "type:" + to_t, int(by[id]), "gold")] if by.has(id) else []


## market -> civil / strategic goods (M6): a realm market's stock of the
## pool's goods at its own prices (MarketSystem.market_value); the type
## level every realm market's.
static func trades(repo: DataRepository, state: GameState, id: String, to_t: String) -> Array:
	var pool := _pool_of_type(to_t)
	var markets := MarketSystem.realm_markets(repo, state)
	if id == "":
		var total := 0
		for m: String in markets:
			total += MarketSystem.market_value(repo, m, pool)
		return [LedgerLinks.type_link("market", to_t, total, "gold")]
	if id.begins_with("market:") and LedgerLinks.rest(id) in markets:
		return [LedgerLinks.link(id, "type:" + to_t, MarketSystem.market_value(repo, LedgerLinks.rest(id), pool), "gold")]
	return []


## trade_route -> gold (M6): the toll a route pays the treasury a month, as
## a governed flow (spec 2026-09-30-ledger-governors-design §4): the
## steward's word (the toll he collects, whole) and the treasury's own count
## (what reaches it, less his skim) — a venal steward splits the thread.
static func routes_to_gold(repo: DataRepository, state: GameState, id: String) -> Array:
	var rows := LedgerResolvers.routes(repo, state)
	if id == "":
		var said := 0
		var paid := 0
		for r: Dictionary in rows:
			said += int(r["claimed"])
			paid += int(r["toll"])
		var t := LedgerLinks.type_link("trade_route", "gold", paid, "gold")
		t["claims"] = _toll_claims(repo, state, said, paid)
		return [t]
	var out: Array = []
	for r: Dictionary in rows:
		var rid := "trade_route:" + String(r["kingdom"])
		if id != rid:
			continue
		var l := LedgerLinks.link(rid, "type:gold", int(r["toll"]), "gold")
		l["claims"] = _toll_claims(repo, state, int(r["claimed"]), int(r["toll"]))
		out.append(l)
	return out


## house -> gold: the dues each house of the realm paid the crown this month
## (RealmEconomy.purses), whole gold; the type level is their sum. A house that
## paid nothing has no link.
static func dues(repo: DataRepository, state: GameState, id: String) -> Array:
	var months := LedgerResolvers.house_months(repo, state)
	if id == "":
		var n := 0
		for family: String in months:
			n += int((months[family] as Dictionary)["paid"])
		return [LedgerLinks.type_link("house", "gold", n, "gold")] if n > 0 else []
	var family := LedgerLinks.rest(id)
	if id != "house:" + family or not months.has(family) or int((months[family] as Dictionary)["paid"]) <= 0:
		return []
	return [LedgerLinks.link(id, "type:gold", int((months[family] as Dictionary)["paid"]), "gold")]


static func _toll_claims(repo: DataRepository, state: GameState, said: int, paid: int) -> Array:
	return [{"value": said, "source": _governor_source(repo, state, "trade_route")},
		{"value": paid, "source": Msg.make("ledger.source.treasury_count")}]
