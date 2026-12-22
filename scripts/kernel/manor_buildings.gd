class_name ManorBuildings
extends RefCounted
## A manor's buildings: what stands, where a building may stand and what it
## needs first, its slots and the works in progress, demolition, and what the
## buildings yield (docs/design/MANOR_SYSTEM.md §5).

# ---- buildings, rent, defence -------------------------------------------------

static func buildings_of(state: GameState, cell_id: int) -> Array:
	return (state.manor_buildings.get(str(cell_id), []) as Array).duplicate()

static func has_building(state: GameState, cell_id: int, building_code: String) -> bool:
	return buildings_of(state, cell_id).has(building_code)

## Raise a building. Refuses an unknown manor or building, a duplicate, and
## an empty reason; logs into manor_log with a "building" field.
static func build(repo: DataRepository, state: GameState, cell_id: int, building_code: String,
		reason: Variant) -> bool:
	if not MapManors.is_manor(repo, cell_id) or not repo.manor_buildings.has(building_code):
		return false
	if MapManors.no_reason(reason) or has_building(state, cell_id, building_code):
		return false
	var key := str(cell_id)
	if not state.manor_buildings.has(key):
		state.manor_buildings[key] = []
	(state.manor_buildings[key] as Array).append(building_code)
	state.manor_log.append({"tick": state.tick, "cell": cell_id, "building": building_code,
		"reason": reason})
	return true

# ---- where a building may stand -----------------------------

## Whether a manor's ground takes something: `tokens` is "any" (or empty),
## or tokens joined by | of which ONE must hold — `coast` (a sea neighbour),
## `high` / `peak` (height at or above manor_focus_high_height /
## manor_focus_peak_height), `town` (a town stands in the manor),
## `focus:<code>` (the manor works that chief good), or a biome id. The same
## language as manor_focus.csv's default_on, so the land reads one way.
static func land_allows(repo: DataRepository, state: GameState, cell_id: int, tokens: String) -> bool:
	var t := tokens.strip_edges()
	if t == "" or t == "any":
		return true
	var cell: Dictionary = repo.cells.get(cell_id, {})
	var biome := str(int(cell.get("biome_id", -1)))
	var height := float(cell.get("height", 0.0))
	for raw: String in t.split("|"):
		var tok := raw.strip_edges()
		if tok == "coast" and ManorFocus.is_coastal(repo, cell_id):
			return true
		if tok == "high" and height >= repo.bal("manor_focus_high_height"):
			return true
		if tok == "peak" and height >= repo.bal("manor_focus_peak_height"):
			return true
		if tok == "town" and MapManors.burg_of(repo, cell_id) != "":
			return true
		if tok.begins_with("focus:") and ManorFocus.focus_of(repo, state, cell_id) == tok.substr(6):
			return true
		if tok == biome:
			return true
	return false

## The buildings that must stand before this one is begun.
static func building_prereqs(repo: DataRepository, building_code: String) -> Array:
	var out: Array = []
	for raw: String in String((repo.manor_buildings.get(building_code, {}) as Dictionary).get("prereq", "")).split("|"):
		if raw.strip_edges() != "":
			out.append(raw.strip_edges())
	return out

## Whether a manor's ground takes a building at all (its `land`).
static func building_land_ok(repo: DataRepository, state: GameState, cell_id: int, building_code: String) -> bool:
	return land_allows(repo, state, cell_id,
		String((repo.manor_buildings.get(building_code, {}) as Dictionary).get("land", "any")))

## Why a building cannot be begun on a manor for want of land or of the
## buildings it needs — "" when nothing stands in the way (room, goods and
## duplicates are the order's own checks).
## Why the building cannot rise here on its ground and what must stand first;
## Msg.ok() when nothing blocks it. The land's words are the screen's
## (Words, param `land`).
static func building_blocked(repo: DataRepository, state: GameState, cell_id: int, building_code: String) -> Dictionary:
	var row: Dictionary = repo.manor_buildings.get(building_code, {})
	if row.is_empty():
		return Msg.make("order.refused.no_building", {"building_id": building_code})
	if not building_land_ok(repo, state, cell_id, building_code):
		return Msg.make("order.refused.building_needs_land", {"building": building_code,
			"land": String(row.get("land", "any"))})
	for p: String in building_prereqs(repo, building_code):
		if not has_building(state, cell_id, p):
			return Msg.make("order.refused.building_needs_first", {"building": building_code, "prereq": p})
	return Msg.ok()

# ---- the crown's grain land (the prologue's harvest) ----------

## The crown's own manors whose chief good is grain, most people first (ties to
## the lower cell).
static func grain_manors(repo: DataRepository, state: GameState) -> Array:
	var out: Array = MapManors.manors_of_house(repo, state, MapManors.crown(state)).filter(
		func(cell: int) -> bool: return ManorFocus.focus_of(repo, state, cell) == "grain")
	var people := {}
	for cell: int in out:
		people[cell] = MapManors.people_of(repo, state, cell)
	out.sort_custom(func(a: int, b: int) -> bool:
		return a < b if people[a] == people[b] else people[a] > people[b])
	return out

## The first of the crown's grain manors where `building_code` can be begun today
## (MANOR_BUILD's own rules but its price), -1 when there is none.
static func first_site(repo: DataRepository, state: GameState, building_code: String) -> int:
	for cell: int in grain_manors(repo, state):
		if MapManors.crown_controls(repo, state, MapManors.province_of(repo, cell, state)) \
				and Msg.is_ok(building_blocked(repo, state, cell, building_code)) \
				and not has_building(state, cell, building_code) \
				and not is_building(state, cell, building_code) and free_slots(repo, state, cell) > 0:
			return cell
	return -1

## How many buildings that bring in grain (`grain_per_tick`: mills and
## granaries) stand on the crown's grain manors.
static func grain_works(repo: DataRepository, state: GameState) -> int:
	var n := 0
	for cell: int in grain_manors(repo, state):
		for code: String in buildings_of(state, cell):
			if float((repo.manor_buildings.get(code, {}) as Dictionary).get("grain_per_tick", 0)) > 0.0:
				n += 1
	return n

# ---- slots and works (building takes time and room) ----------

## How many buildings a manor has room for: manor_slots_base, and
## manor_slots_burg_bonus more when a town stands in it.
static func slots_of(repo: DataRepository, cell_id: int) -> int:
	var n := int(repo.bal("manor_slots_base"))
	if MapManors.burg_of(repo, cell_id) != "":
		n += int(repo.bal("manor_slots_burg_bonus"))
	return n

## Works in progress on a manor: [{building, start, days}], copies.
static func works_of(state: GameState, cell_id: int) -> Array:
	return (state.manor_works.get(str(cell_id), []) as Array).duplicate(true)

static func is_building(state: GameState, cell_id: int, building_code: String) -> bool:
	for w: Dictionary in works_of(state, cell_id):
		if String(w["building"]) == building_code:
			return true
	return false

## Slots taken: finished buildings and works alike.
static func slots_used(state: GameState, cell_id: int) -> int:
	return buildings_of(state, cell_id).size() + works_of(state, cell_id).size()

static func free_slots(repo: DataRepository, state: GameState, cell_id: int) -> int:
	return slots_of(repo, cell_id) - slots_used(state, cell_id)

## Begin a building: it takes build_days (data/economy/manor_buildings.csv) from
## today and a slot until it stands. Refuses an unknown manor or building,
## one already standing or begun, a full manor, and an empty reason; logs
## into manor_log with a "begun" field.
static func start_work(repo: DataRepository, state: GameState, cell_id: int, building_code: String,
		reason: Variant) -> bool:
	if not MapManors.is_manor(repo, cell_id) or not repo.manor_buildings.has(building_code):
		return false
	if MapManors.no_reason(reason) or has_building(state, cell_id, building_code) \
			or is_building(state, cell_id, building_code) or free_slots(repo, state, cell_id) <= 0:
		return false
	var key := str(cell_id)
	if not state.manor_works.has(key):
		state.manor_works[key] = []
	var days := maxi(int(float((repo.manor_buildings[building_code] as Dictionary).get("build_days", 0))), 0)
	(state.manor_works[key] as Array).append({"building": building_code,
		"start": state.absolute_day(), "days": days})
	state.manor_log.append({"tick": state.tick, "cell": cell_id, "building": building_code,
		"begun": days, "reason": reason})
	return true

## Days a work still needs, 0 when it is done; -1 for no such work. Once
## advance_works has stepped the work at least once (its "done"
## permille-days set at the artisans' pace), this is
## ceil((build_days*1000 - done) / work_speed_permille(province)) at the
## province's CURRENT speed, the same figure MANOR_RUSH caps its cut by and
## prices in gold — so a province with faster artisans shows fewer days to
## go and costs less to hurry. A work with no "done" (an older save,
## or one advance_works has never touched) falls back to the plain
## elapsed-days share, as before.
static func work_days_left(repo: DataRepository, state: GameState, cell_id: int, building_code: String) -> int:
	for w: Dictionary in works_of(state, cell_id):
		if String(w["building"]) == building_code:
			var days := int(w["days"])
			if w.has("done"):
				var remaining := days * 1000 - int(w["done"])
				if remaining <= 0:
					return 0
				var speed := maxi(work_speed_permille(repo, state, MapManors.province_of(repo, cell_id, state)), 1)
				return int(ceil(float(remaining) / float(speed)))
			return maxi(int(w["start"]) + days - state.absolute_day(), 0)
	return -1

## How far along a work is, 0..1. Once advance_works has touched it at
## least once, its "done" field (permille-days at the artisans' pace) is
## the true measure; before that (and for a work with no days) the plain
## elapsed-days share stands in.
static func work_progress(state: GameState, cell_id: int, building_code: String) -> float:
	for w: Dictionary in works_of(state, cell_id):
		if String(w["building"]) == building_code:
			var days := int(w["days"])
			if days <= 0:
				return 1.0
			if w.has("done"):
				return clampf(float(w["done"]) / (float(days) * 1000.0), 0.0, 1.0)
			return clampf(float(state.absolute_day() - int(w["start"])) / float(days), 0.0, 1.0)
	return 0.0

## Cut `days` off a work in progress (gold hurries the
## masons), never past what work_days_left already reports for the
## province's own artisan pace — the cap and the price both follow that
## corrected figure. A work advance_works has already touched (its "done"
## permille-days set) is hurried by ADDING cut*work_speed_permille to
## "done" (the same currency advance_works itself spends each day), so a
## rush at a faster province's pace finishes the same number of DAYS
## sooner, not the same number of permille-days; a work with no "done" yet
## (never ticked, or an older save) falls back to cutting the plain
## "days" field, exactly as before. Returns the days actually cut; 0 for no
## such work or an empty reason. Logs into manor_log with a "rushed" field.
static func rush_work(repo: DataRepository, state: GameState, cell_id: int, building_code: String,
		days: int, reason: Variant) -> int:
	if days <= 0 or MapManors.no_reason(reason):
		return 0
	var key := str(cell_id)
	if not state.manor_works.has(key):
		return 0
	for w: Dictionary in state.manor_works[key]:
		if String(w["building"]) != building_code:
			continue
		var left := work_days_left(repo, state, cell_id, building_code)
		var cut := mini(days, left)
		if cut <= 0:
			return 0
		if w.has("done"):
			var speed := maxi(work_speed_permille(repo, state, MapManors.province_of(repo, cell_id, state)), 1)
			w["done"] = int(w["done"]) + cut * speed
		else:
			w["days"] = int(w["days"]) - cut
		state.manor_log.append({"tick": state.tick, "cell": cell_id, "building": building_code,
			"rushed": cut, "reason": reason})
		return cut
	return 0

## How fast a province's works go: 1000 per mille a day, plus its townsfolk's
## bonus scaled by the master of works' efficiency (Governance flow "works"),
## exactly as every other governed flow reads it (WorkshopSystem,
## SupplySystem) — an empty Master of Works seat (never filled by
## data/council/founding_council.csv on a fresh campaign) is not a special
## case: Governance.factors gives a vacant flow the row's min_permille (600)
## like any other, which is also the FLOOR a seated governor's efficiency
## clamps to — so appointing anyone, however unskilled or resentful, can never
## make the artisans slower than having no Master of Works at all (no
## appointment is ever WORSE than an empty seat).
static func work_speed_permille(repo: DataRepository, state: GameState, province: String) -> int:
	# The artisans are the LEDGER's own: a province the crown does not
	# control has no master of works speeding anything, so a manor bought
	# abroad builds at the plain pace, like the LEDGER's own artisans:<p>
	# node, which names nothing there either.
	if not MapManors.controlled_provinces(repo, state).has(province):
		return 1000
	var urban := RealmEconomy.figure(repo, state, "economy.provinces.%s.urban_population" % province)
	@warning_ignore("integer_division")
	var bonus := mini(int(repo.bal("artisan_speed_cap_permille")),
		urban / maxi(int(repo.bal("artisan_per_step")), 1) * int(repo.bal("artisan_step_permille")))
	var eff := int(Governance.factors(repo, state, "works")["efficiency"])
	@warning_ignore("integer_division")
	return 1000 + bonus * eff / 1000

## The day's step for every work: those whose progress (permille-days,
## accumulated in "done" at the artisans' pace) has reached days × 1000
## become buildings. An old work carrying only "start" (an older save)
## is not stalled or jumped: its days already spent are reconstructed at
## the plain 1000‰ pace before today's own speed is added. Returns
## [{cell, building}] finished today, cell order.
static func advance_works(repo: DataRepository, state: GameState) -> Array:
	var done: Array = []
	var today := state.absolute_day()
	var keys: Array = state.manor_works.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
	for key: String in keys:
		var speed := work_speed_permille(repo, state, MapManors.province_of(repo, int(key), state))
		var left: Array = []
		for w: Dictionary in state.manor_works[key]:
			var progressed := int(w.get("done", maxi(today - 1 - int(w["start"]), 0) * 1000)) + speed
			w["done"] = progressed
			if progressed >= int(w["days"]) * 1000:
				var code := String(w["building"])
				if build(repo, state, int(key), code, Msg.make("manor.reason.finished", {"days": int(w["days"])})):
					done.append({"cell": int(key), "building": code})
			else:
				left.append(w)
		if left.is_empty():
			state.manor_works.erase(key)
		else:
			state.manor_works[key] = left
	return done

## Pull a building down, or stop a work: the slot frees and
## manor_demolish_refund of its CIVIL COST comes back — a build is paid for
## in civil goods, so its timber and stone return to the stores, never to
## the chest. Whole goods. Returns the refund, or -1 when there was nothing
## to pull down (or no reason).
static func demolish(repo: DataRepository, state: GameState, cell_id: int, building_code: String,
		reason: Variant) -> float:
	if MapManors.no_reason(reason) or not repo.manor_buildings.has(building_code):
		return -1.0
	var key := str(cell_id)
	var found := false
	if has_building(state, cell_id, building_code):
		(state.manor_buildings[key] as Array).erase(building_code)
		if (state.manor_buildings[key] as Array).is_empty():
			state.manor_buildings.erase(key)
		if building_code == WorkshopSystem.BUILDING:
			WorkshopSystem.forget(state, cell_id)  # its rate goes with it
		# An idle mark goes with it too: a new one raised this month
		# starts working, not idle for its predecessor's unpaid bill.
		if state.idle_buildings.has(key):
			(state.idle_buildings[key] as Array).erase(building_code)
			if (state.idle_buildings[key] as Array).is_empty():
				state.idle_buildings.erase(key)
		found = true
	elif is_building(state, cell_id, building_code):
		var left: Array = []
		for w: Dictionary in state.manor_works[key]:
			if String(w["building"]) != building_code:
				left.append(w)
		if left.is_empty():
			state.manor_works.erase(key)
		else:
			state.manor_works[key] = left
		found = true
	if not found:
		return -1.0
	var refund := roundf(float((repo.manor_buildings[building_code] as Dictionary).get("civil_cost", 0))
		* repo.bal("manor_demolish_refund"))
	state.manor_log.append({"tick": state.tick, "cell": cell_id, "building": building_code,
		"demolished": refund, "reason": reason})
	return refund

## What finished buildings on these manors add to the crown's metrics
## each tick: {treasury, grain, church_opinion, peasant_contentment, unrest}
## from the *_per_tick columns (church_bonus is church_opinion's).
static func building_effects(repo: DataRepository, state: GameState, cells: Array) -> Dictionary:
	var out := {"treasury": 0.0, "grain": 0.0, "church_opinion": 0.0,
		"peasant_contentment": 0.0, "unrest": 0.0}
	for cell: int in cells:
		out["treasury"] += building_bonus(repo, state, cell, "gold_per_tick")
		out["grain"] += building_bonus(repo, state, cell, "grain_per_tick")
		out["church_opinion"] += building_bonus(repo, state, cell, "church_bonus")
		out["peasant_contentment"] += building_bonus(repo, state, cell, "contentment_per_tick")
		out["unrest"] += building_bonus(repo, state, cell, "unrest_per_tick")
	return out

static func crown_building_effects(repo: DataRepository, state: GameState) -> Dictionary:
	return building_effects(repo, state,
		MapManors.manors_of_house(repo, state, MapManors.crown(state), repo.resolve_realm("player_realm")))

## Whether a standing building stands IDLE this month for want of inputs
## (IndustrySystem).
static func is_idle(state: GameState, cell_id: int, code: String) -> bool:
	return code in (state.idle_buildings.get(str(cell_id), []) as Array)

## Goods a manor's finished buildings make: {good: units}. An idle building
## (its inputs went unpaid) makes nothing.
static func building_output_of(repo: DataRepository, state: GameState, cell_id: int) -> Dictionary:
	var out: Dictionary = {}
	for code: String in buildings_of(state, cell_id):
		if is_idle(state, cell_id, code):
			continue
		var row: Dictionary = repo.manor_buildings.get(code, {})
		var good := String(row.get("produce_good", "")).strip_edges()
		var units := float(row.get("produce_units", 0))
		if good != "" and units > 0.0:
			out[good] = float(out.get(good, 0.0)) + units
	return out

## The sum of one bonus column over a manor's WORKING buildings: an idle
## one (its inputs went unpaid) gives nothing while idle — no goods and no
## bonus, so its tax, output, defence and church bonuses and its
## *_per_tick effects all lapse.
static func building_bonus(repo: DataRepository, state: GameState, cell_id: int, column: String) -> float:
	var sum := 0.0
	for code: String in buildings_of(state, cell_id):
		if is_idle(state, cell_id, code):
			continue
		sum += float((repo.manor_buildings.get(code, {}) as Dictionary).get(column, 0))
	return sum

## What a manor's standing buildings cost to raise, in civil goods — the
## price input of value_of_line (a build is bought with civil
## goods, so that is what a buyer is paying for).
static func building_cost(repo: DataRepository, state: GameState, cell_id: int) -> float:
	var sum := 0.0
	for code: String in buildings_of(state, cell_id):
		sum += float((repo.manor_buildings.get(code, {}) as Dictionary).get("civil_cost", 0))
	return sum
