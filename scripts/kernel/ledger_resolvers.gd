# scripts/kernel/ledger_resolvers.gd
class_name LedgerResolvers
extends RefCounted
## The LEDGER's readers (spec 2026-09-30-ledger-ontology-design §7.2): one
## per live link type of data/ledger/ledger_link_types.csv. Each reads the real
## systems and returns the TRUTH; Ledger turns it into belief through Intel.
## They never write state and never draw RNG.
##
## A returned link: {from, to, flow, subj, key}
##   from / to - node ids: "type:<type_id>" at the type level, "<type>:<id>"
##               for an instance
##   flow      - whole units a month, or a count; -1 for no magnitude (a
##               lever, or a tie that is only there or not)
##   subj      - the Intel subject that gates it ({} = the crown's own
##               records, always "full")
##   key       - the fact key Intel words it by
##
## focus {} is the type level (one link between the two type spheres, the
## crown's own figures); {"id": node id} the links touching that instance;
## {"all": true} every instance link (the court lens). The links are
## LedgerLinks', the flows LedgerFlows'; `run` dispatches a link type to them.

const NAMES := ["works", "part_of", "yields_civil", "yields_strategic", "taxed", "trade_gold",
	"rations", "stands_on", "holds", "member", "sits", "based_in", "carries", "spies_on",
	"describes", "court_relations", "converts_in", "converts_out", "stocks", "dispatches", "sells_to", "supplies_out", "garrisons",
	"governs", "skims", "builds", "consumes", "trades", "routes", "dues", "static"]
const INSTANCE_LISTS := ["peasants", "manors", "provinces", "regiments", "characters", "houses",
	"seats", "reports", "couriers", "workshops", "supply_lines", "artisans", "markets", "trade_routes", "static"]
const REPORT_KINDS := {"describes_province": "province", "describes_manor": "manor",
	"describes_regiment": "regiment", "describes_town": "burg"}


# One snapshot's plans (fix round 1 of M3 Task 4): Ledger.snapshot turns the
# memo on at its start and off at its end, so SupplySystem.plan,
# WorkshopSystem.plan, IndustrySystem.plan and MarketSystem.routes run at
# most once a snapshot and never outlive it.
static var _memo: Dictionary = {}
static var _memo_on := false


static func begin_memo() -> void:
	_memo.clear()
	_memo_on = true


static func end_memo() -> void:
	_memo.clear()
	_memo_on = false


static func memo_active() -> bool:
	return _memo_on


## One named cache of the running memo (a Dictionary kept by reference, made
## on first ask); callers check `memo_active()` first — outside a memo the
## bucket is thrown away at the next begin_memo.
static func memo_bucket(bucket: String) -> Dictionary:
	if not _memo.has(bucket):
		_memo[bucket] = {}
	return _memo[bucket]


## A value remembered within the memo under a SUBJECT dictionary (an Intel
## subject: kind and code or cell): keyed by the dictionary's hash and
## confirmed by equality, so two subjects whose hashes collide never share
## an answer, and no subject is stringified (str() of a dictionary per call
## cost the opened galaxy ~6 ms; Task 11 fix round 1, F7). Returns [found,
## value].
static func memo_subject(bucket: String, subj: Dictionary) -> Array:
	var hits: Array = memo_bucket(bucket).get(subj.hash(), [])
	for e: Array in hits:
		if e[0] == subj:
			return [true, e[1]]
	return [false, null]


static func memo_subject_put(bucket: String, subj: Dictionary, value: Variant) -> void:
	var cache := memo_bucket(bucket)
	var h := subj.hash()
	var hits: Array = cache.get(h, [])
	hits.append([subj.duplicate(true), value])
	cache[h] = hits




## Whether the running memo holds `key` (a value memo_put stored).
static func memo_has(key: String) -> bool:
	return _memo.has(key)


## The running memo's value under `key`, `default` when it holds none.
static func memo_value(key: String, default: Variant = null) -> Variant:
	return _memo.get(key, default)


## Remembers `value` under `key` until the memo ends.
static func memo_put(key: String, value: Variant) -> void:
	_memo[key] = value
static func supply_plan(repo: DataRepository, state: GameState) -> Array:
	if not memo_active():
		return SupplySystem.plan(repo, state)
	if not memo_has("supply"):
		memo_put("supply", SupplySystem.plan(repo, state))
	return memo_value("supply")


static func workshop_plan(repo: DataRepository, state: GameState) -> Array:
	if not memo_active():
		return WorkshopSystem.plan(repo, state)
	if not memo_has("workshop"):
		memo_put("workshop", WorkshopSystem.plan(repo, state))
	return memo_value("workshop")


## A house's manors (MapManors.manors_of_house), from ONE index of every
## manor by its holder built per memo — the scan per house cost ~136 ms a
## galaxy (spec 2026-09-30-ledger-galaxy-design §3). Outside a memo, the scan.
static func manors_of_house(repo: DataRepository, state: GameState, family: String) -> Array:
	if not memo_active():
		return MapManors.manors_of_house(repo, state, family)
	if not memo_has("house_manors"):
		var idx := {}
		var ids: Array = repo.manors.keys()
		ids.sort()
		for cell: int in ids:
			var owner := String(MapManors.owner_of(repo, state, cell))
			if owner != "":
				(idx.get_or_add(owner, []) as Array).append(cell)
		memo_put("house_manors", idx)
	return (memo_value("house_manors") as Dictionary).get(family, [])


## Intel.level, cached per subject within one memo (Ledger._account calls
## this instead of Intel.level directly). A pure function of repo + state +
## subj while the memo's state stands still, so caching it is safe; `holds`'
## house index alone asks it once per manor a house owns anywhere, and
## `_account` asked it again for every believed link the galaxy read.
static func intel_level(repo: DataRepository, state: GameState, subj: Dictionary) -> String:
	if not memo_active():
		return Intel.level(repo, state, subj)
	var got := memo_subject("intel_level", subj)
	if bool(got[0]):
		return String(got[1])
	var lvl := Intel.level(repo, state, subj)
	memo_subject_put("intel_level", subj, lvl)
	return lvl


## MarketSystem.province_of_burg, cached per burg within one memo
## (Ledger._province_code's `town` branch calls this instead). The
## uncached call scans every entry of `state.manor_province` looking for
## one that names this burg; a town's LEDGER links (`stands_on`,
## `garrisons`, `describes_town`) ask its province up to four times over
## (fix round 1, controller ruling).
static func burg_province(repo: DataRepository, state: GameState, burg: String) -> String:
	if not memo_active():
		return MarketSystem.province_of_burg(repo, state, burg)
	var cache: Dictionary = memo_value("burg_province", {})
	if not cache.has(burg):
		cache[burg] = MarketSystem.province_of_burg(repo, state, burg)
		memo_put("burg_province", cache)
	return cache[burg]


static func industry_plan(repo: DataRepository, state: GameState) -> Array:
	if not memo_active():
		return IndustrySystem.plan(repo, state)
	if not memo_has("industry"):
		memo_put("industry", IndustrySystem.plan(repo, state))
	return memo_value("industry")


static func routes(repo: DataRepository, state: GameState) -> Array:
	if not memo_active():
		return MarketSystem.routes(repo, state)
	if not memo_has("routes"):
		memo_put("routes", MarketSystem.routes(repo, state))
	return memo_value("routes")


## RealmEconomy.purses()["houses"], read once per memo: a galaxy asks once per house.
static func house_months(repo: DataRepository, state: GameState) -> Dictionary:
	if not memo_active():
		return RealmEconomy.purses(repo, state)["houses"]
	if not memo_has("house_months"):
		memo_put("house_months", RealmEconomy.purses(repo, state)["houses"])
	return memo_value("house_months")


static func has(name: String) -> bool:
	return name in NAMES


static func has_instances(name: String) -> bool:
	return name in INSTANCE_LISTS


static func run(row: Dictionary, repo: DataRepository, state: GameState, focus: Dictionary) -> Array:
	var from_t := String(row["from_type"])
	var to_t := String(row["to_type"])
	var id := String(focus.get("id", ""))
	var all := bool(focus.get("all", false))
	match String(row["resolver"]):
		"works":
			return LedgerLinks.works(repo, state, id)
		"part_of":
			return LedgerLinks.part_of(repo, state, id)
		"yields_civil":
			return LedgerLinks.yields(repo, state, id, "civil", to_t)
		"yields_strategic":
			return LedgerLinks.yields(repo, state, id, "strategic", to_t)
		"taxed":
			return LedgerLinks.yields(repo, state, id, "tax", to_t)
		"trade_gold":
			return [LedgerLinks.type_link(from_t, to_t, -1, "gold")] if id == "" and not all else []
		"rations":
			return [LedgerLinks.type_link(from_t, to_t, TickEngine.ration_of(repo, state), "gold")] \
				if id == "" and not all else []
		"stands_on":
			return LedgerLinks.stands_on(repo, state, id)
		"holds":
			return LedgerLinks.holds(repo, state, id)
		"member":
			return LedgerLinks.member(state, id)
		"sits":
			return LedgerLinks.sits(state, id)
		"based_in":
			return LedgerLinks.based_in(repo, state, id)
		"carries":
			return LedgerLinks.couriers(repo, state, id, false)
		"spies_on":
			return LedgerLinks.couriers(repo, state, id, true)
		"describes":
			return LedgerLinks.describes(state, id, String(row["link_id"]), to_t)
		"court_relations":
			return LedgerLinks.relations(state, id, all, String(row["link_id"]))
		"converts_in":
			return LedgerFlows.workshops(repo, state, id, true)
		"converts_out":
			return LedgerFlows.workshops(repo, state, id, false)
		"stocks":
			return LedgerFlows.stocks(repo, state, id)
		"dispatches":
			return LedgerFlows.dispatches(repo, state, id)
		"sells_to":
			return LedgerFlows.sells_to(repo, state, id)
		"supplies_out":
			return LedgerFlows.supply(repo, state, id)
		"garrisons":
			return LedgerFlows.garrisons(repo, state, id)
		"governs":
			return LedgerFlows.governs(repo, state, id, to_t)
		"skims":
			return LedgerFlows.skims(repo, state, id, to_t)
		"builds":
			return LedgerFlows.builds(repo, state, id)
		"consumes":
			return LedgerFlows.consumes(repo, state, id, to_t)
		"trades":
			return LedgerFlows.trades(repo, state, id, to_t)
		"routes":
			return LedgerFlows.routes_to_gold(repo, state, id)
		"dues":
			return LedgerFlows.dues(repo, state, id)
		"static":
			return LedgerLinks.static_links(row, repo, id, all)
	return []


# --- properties (spec 2026-09-30-ledger-ontology-design §6.3 "a property") ---

## The gauges a sphere carries: [{key, label, value, max}], whole numbers.
## A regiment the crown knows in full (its own; any in DEV MODE) carries its
## supply score (ArmySystem.bars_of, per mille) and its morale (0..100); the
## civil and strategic goods TYPE spheres carry the crown's and the lord's
## stock against ledger_gauge_stock_months of the month's intake. Anything
## else carries none.
static func props_of(repo: DataRepository, state: GameState, id: String) -> Array:
	match id:
		"type:civil_goods":
			return [_stock(repo, state, "civil", ["grain", "lord_civil"])]
		"type:strategic_goods":
			return [_stock(repo, state, "strategic", ["strategic", "lord_strategic"])]
	if not id.begins_with("regiment:"):
		return []
	var code := LedgerLinks.rest(id)
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return []
	var subj := MissiveLog.subject("regiment", code, -1, ArmyRoute.position_of(repo, state, reg))
	if Intel.level(repo, state, subj) != "full":
		return []
	var st := Units.record_or_start(repo, state, code)
	if st.is_empty():
		st = ArmySystem.starting_state(repo, reg)  # a foreign regiment, read as it would start
	return [{"key": "supplies", "label": Msg.make("ledger.gauge.supplies"), "value": ArmySystem.bars_of(repo, state, code).y, "max": 1000},
		{"key": "morale", "label": Msg.make("ledger.gauge.morale"), "value": clampi(int(st["morale"]), 0, 100), "max": 100}]


static func _stock(repo: DataRepository, state: GameState, pool: String, metrics: Array) -> Dictionary:
	var n := 0
	for m: String in metrics:
		n += maxi(int(state.metrics.get(m, 0.0)), 0)
	var cap := maxi(int(LedgerLinks.intake(repo, state)[pool]) * int(repo.bal("ledger_gauge_stock_months")), 1)
	return {"key": "stock", "label": Msg.make("ledger.gauge.stock"), "value": n, "max": cap}


# --- instances and names ---------------------------------------------------

static func instances(name: String, repo: DataRepository, state: GameState, type_id: String = "") -> Array:
	var out: Array = []
	var realm := repo.resolve_realm("player_realm")
	match name:
		"peasants":
			for code: String in MapManors.controlled_provinces(repo, state):
				out.append({"id": "peasants:" + code, "strain": 0})
		"manors":
			for cell: int in LedgerLinks.controlled_manors(repo, state):
				out.append({"id": "manor:%d" % cell,
					"strain": int(RealmEconomy.line_of(repo, state, cell)["people"])})
		"provinces":
			for code: String in MapOwnership.provinces_of(repo, state, realm):
				out.append({"id": "province:" + code, "strain": 2 - int(state.wealth_tiers.get(code, 1))})
		"regiments":
			for reg: Dictionary in MapRegiments.regiments_of(repo, realm, state):
				var code := String(reg["regiment_code"])
				out.append({"id": "regiment:" + code, "strain": 1000 - ArmySystem.bars_of(repo, state, code).x})
		"characters":
			for cid: String in state.characters:
				out.append({"id": "character:" + cid, "strain": -(state.characters[cid] as Character).opinion})
		"houses":
			var seen := {}
			for code: String in MapOwnership.provinces_of(repo, state, realm):
				var fam := MapObjects.house_name_of(repo, code)
				if fam != "" and not seen.has(fam):
					seen[fam] = true
					out.append({"id": "house:" + fam, "strain": 0})
		"seats":
			for seat: String in repo.seats:
				out.append({"id": "seat:" + seat, "strain": 0 if state.council.has(seat) else 1})
		"reports":
			for m: Dictionary in state.missives:
				out.append({"id": "report:%d" % int(m["id"]), "strain": int(m["day"])})
		"couriers":
			for c: Dictionary in state.couriers:
				out.append({"id": "courier:%d" % int(c["id"]), "strain": int(c.get("days", 0))})
		"workshops":
			for c: int in WorkshopSystem.cells(repo, state):
				out.append({"id": "workshop:%d" % c, "strain": 1000 - WorkshopSystem.rate_of(state, c)})
		"supply_lines":
			for row: Dictionary in supply_plan(repo, state):
				out.append({"id": "supply_line:" + String(row["code"]), "strain": int(row["loss_permille"])})
		"artisans":
			for code: String in MapManors.controlled_provinces(repo, state):
				out.append({"id": "artisans:" + code,
					"strain": ManorBuildings.work_speed_permille(repo, state, code) - 1000})
		"markets":
			for m: String in MarketSystem.realm_markets(repo, state):
				out.append({"id": "market:" + m, "strain": MarketSystem.market_value(repo, m, "civil")
					+ MarketSystem.market_value(repo, m, "strategic")})
		"trade_routes":
			for r: Dictionary in routes(repo, state):
				out.append({"id": "trade_route:" + String(r["kingdom"]), "strain": int(r["value"])})
		"static":
			for n: Dictionary in repo.ledger_static_nodes:
				if String(n["type_id"]) == type_id:
					out.append({"id": String(n["node_id"]), "strain": 0})
	for row: Dictionary in out:
		row["label"] = label_of(repo, state, String(row["id"]))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["strain"]) != int(b["strain"]):
			return int(a["strain"]) > int(b["strain"])
		# a data label sorts by name; a composed one (a message) by its id
		return _sort_name(a) < _sort_name(b))
	return out


static func _sort_name(row: Dictionary) -> String:
	return String(row["label"]) if row["label"] is String else String(row["id"])


## A node's name, or "" when what it names no longer exists, cached per id
## within one memo (fix round: the galaxy's worklist checks a new end's
## label once to tell whether it still exists, then `_node` asked for the
## same label again to build it — a manor's or a building's label rebuilds
## MapManors.label_of's lookups each time, doubling the cost of every newly
## discovered node and pushing the galaxy over its ms budget).
static func label_of(repo: DataRepository, state: GameState, id: String) -> Variant:
	if not memo_active():
		return _label_of_raw(repo, state, id)
	var cache: Dictionary = memo_value("label_of", {})
	if not cache.has(id):
		cache[id] = _label_of_raw(repo, state, id)
		memo_put("label_of", cache)
	return cache[id]


static func _label_of_raw(repo: DataRepository, state: GameState, id: String) -> Variant:
	var written := LedgerLinks.static_node(repo, id)
	if not written.is_empty():
		return DataRepository.authored(written, "label")
	var kind := id.get_slice(":", 0)
	var rest := LedgerLinks.rest(id)
	match kind:
		"type":
			for r: Dictionary in repo.ledger_types:
				if String(r["type_id"]) == rest:
					return DataRepository.authored(r, "label")
			return ""
		"manor":
			return MapManors.label_of(repo, int(rest)) if repo.manors.has(int(rest)) else ""
		"province":
			return String((repo.provinces.get(rest, {}) as Dictionary).get("label", ""))
		"peasants":
			var p := String((repo.provinces.get(rest, {}) as Dictionary).get("label", ""))
			return "" if p == "" else Msg.make("ledger.label.peasants", {"province": rest})
		"town":
			return String((repo.burgs.get(rest, {}) as Dictionary).get("label", ""))
		"building":
			var cell := int(rest.get_slice(":", 0))
			var b: Dictionary = repo.manor_buildings.get(rest.get_slice(":", 1), {})
			# a building that no longer stands (demolished) names nothing; one
			# still in work is named as a work (M5: the artisans raise it)
			if b.is_empty() or not repo.manors.has(cell):
				return ""
			if ManorBuildings.has_building(state, cell, rest.get_slice(":", 1)):
				return Msg.make("ledger.label.building", {"building": rest.get_slice(":", 1), "manor": cell})
			if ManorBuildings.is_building(state, cell, rest.get_slice(":", 1)):
				return Msg.make("ledger.label.building_in_work", {"building": rest.get_slice(":", 1), "manor": cell})
			return ""
		"artisans":
			# The artisans are the LEDGER's own (M5: work_speed_permille gives
			# the plain 1000‰ outside a controlled province, Minor2) — one not
			# controlled names nothing, and the focus falls back to whatever
			# reads it next.
			if not MapManors.controlled_provinces(repo, state).has(rest):
				return ""
			var p := String((repo.provinces.get(rest, {}) as Dictionary).get("label", ""))
			return "" if p == "" else Msg.make("ledger.label.artisans", {"province": rest})
		"market":
			# A market not the crown's own kingdom's names nothing (Task 4
			# ruled minors): a foreign market is not the LEDGER's to show.
			if not MarketSystem.is_realm_market(repo, state, rest):
				return ""
			var town := String((repo.world_table("economy", "markets").get(rest, {}) as Dictionary).get(
				"center_burg", ""))
			return "" if town == "" else Msg.make("ledger.label.market", {"town": town})
		"trade_route":
			for r: Dictionary in routes(repo, state):
				if String(r["kingdom"]) == rest:
					return Msg.make("ledger.label.trade_route", {"kingdom": rest})
			return ""
		"character":
			var c: Character = state.characters.get(rest)
			return "" if c == null else c.display_name
		"house":
			return "" if rest == "" else Msg.make("ledger.label.house", {"house": rest})
		"seat":
			return Msg.make("ledger.label.seat", {"seat": rest}) if repo.seats.has(rest) else ""
		"regiment":
			return String(Units.row(repo, rest, state).get("label", ""))
		"workshop":
			return Msg.make("ledger.label.workshop", {"manor": int(rest)}) \
				if rest.is_valid_int() and int(rest) in WorkshopSystem.cells(repo, state) else ""
		"supply_line":
			var reg := Units.row(repo, rest, state)
			# one per ordered line: a land regiment of the crown's with a supply point
			if reg.is_empty() or not state.supply_lines.has(rest) \
					or String(reg.get("is_naval", "0")) == "1":
				return ""
			var from := String(state.supply_lines[rest]["town"])
			return Msg.make("ledger.label.supply_line", {"town": from, "regiment": rest})
		"courier":
			for c: Dictionary in state.couriers:
				if str(int(c["id"])) == rest:
					return Msg.make("ledger.label.spy", {"id": rest}) if String(c["kind"]) == CourierSystem.SPY \
						else Msg.make("ledger.label.courier", {"id": rest})
			return ""
		"report":
			return MissiveLog.find(state, int(rest)).get("title", "")
		"more":
			return Msg.make("ledger.label.more", {"count": rest.get_slice(":", 1)})
	return ""
