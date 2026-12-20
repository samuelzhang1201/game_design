class_name ManorEconomy
extends RefCounted
## A manor's MONTH in whole gold (spec 2026-09-14 §4): tax, the tariff its
## town pays, and the goods it makes — its chief good, its buildings' and
## its settlement's lines — each rounded to whole units and valued at
## goods_economy.csv prices into the strategic or the civil pool. THE ONLY
## ROUNDING IN THE ECONOMY HAPPENS HERE; provinces and the realm are sums.
## Nothing is stored: a line is a pure function of the pack, the state's
## buildings, focus and ledger figures, and the tick. Iteration is by good
## code, ascending, so a line is the same integers on every machine.

## "repo id|good" -> PackedInt32Array, index tick -> per-mille growth.
static var _growth: Dictionary = {}

static func forget() -> void:
	_growth.clear()

## A good's growth index at a tick, per mille: 1000 at tick 0, compounding
## growth_permille a month in INTEGERS (next = round(prev x (1000 + g) /
## 1000)), tabulated once per good as ticks pass. Integer, so a save ticks
## to the same numbers on every machine (invariant 2, architecture R-7).
static func growth_index(repo: DataRepository, good: String, tick: int) -> int:
	var g := int(repo.goods_economy_of(good)["growth_permille"])
	var key := "%d|%s" % [repo.get_instance_id(), good]
	var table: PackedInt32Array = _growth.get(key, PackedInt32Array([1000]))
	while table.size() <= tick:
		var prev := table[table.size() - 1]
		@warning_ignore("integer_division")  # whole per-mille, rounded half up (invariant 11)
		table.append((prev * (1000 + g) + 500) / 1000)
	_growth[key] = table
	return table[maxi(tick, 0)]

## What the chief good yields this month: {good, units} — people / 1000 x
## yield_per_1000 x land value x the settling-in ramp x (1 + the buildings'
## output bonus) x growth x the hazards' yield there (Hazards.yield_permille),
## rounded. {"", 0} for land that works nothing.
static func focus_units(repo: DataRepository, state: GameState, cell: int, people: int,
		tick: int) -> Dictionary:
	var code := ManorFocus.focus_of(repo, state, cell)
	var row: Dictionary = repo.manor_focus.get(code, {})
	if row.is_empty():
		return {"good": "", "units": 0}
	var good := String(row.get("good_code", ""))
	var exact := float(people) / 1000.0 * float(row.get("yield_per_1000", 0)) \
		* MapManors.land_value_of(repo, cell) * ManorFocus.focus_ramp(repo, state, cell) \
		* (1.0 + ManorBuildings.building_bonus(repo, state, cell, "output_bonus")) \
		* float(growth_index(repo, good, tick)) / 1000.0
	if state != null:
		exact *= float(Hazards.yield_permille(repo, state, cell, good)) / 1000.0
	return {"good": good, "units": int(roundf(exact))}

## The tax and tariff rates in force in a province, (tax, tariff): each the
## law's value there (`LawSystem.value`), so a province pays at what its
## last courier brought and an annexed one at the default (spec
## 2026-10-08-laws-tab-design §4.3, R13). Ranges are whole, so the rates are
## ints. A bare repository with neither the law nor the metric reads
## tax_rate_base and no tariff. Resolve it ONCE per province and pass it to
## line_of for every manor of it (RealmEconomy.recompute_province).
static func rates_of(repo: DataRepository, state: GameState, province: String) -> Vector2i:
	var tax := LawSystem.value(repo, state, "tax_rate", province)
	var tariff := LawSystem.value(repo, state, "tariff_rate", province)
	return Vector2i(int(tax) if tax.is_valid_int() else int(repo.bal("tax_rate_base")),
		int(tariff) if tariff.is_valid_int() else 0)

## The manor's month: {people, tax, tariff, strategic, civil, units, fed}
## — `fed` is building code -> {good: own units eaten} for each working
## input building (M5), `units` what is left after it ate.
## `tax` INCLUDES the tariff (the tariff is also given on its own for the
## card). tax = round(people / 1000 x manor_tax_per_1000 x tax_rate /
## tax_rate_base x (1 + Σ tax_bonus)); tariff = round(town goods' gold x
## tariff_rate x tariff_per_sales_tax / 100); a town's lines are the pack's
## production rows for its burg, each x growth x (1 + Σ output_bonus).
## The rates are the manor's province's in force (`rates_of`); a caller that
## walks a province's manors passes them as `rates`, resolved once.
static func line_of(repo: DataRepository, state: GameState, cell: int, tick: int,
		rates := Vector2i(-1, -1)) -> Dictionary:
	if rates.x < 0:
		rates = rates_of(repo, state, MapManors.province_of(repo, cell, state))
	var people := MapManors.people_of(repo, state, cell)
	var tax := int(roundf(float(people) / 1000.0 * repo.bal("manor_tax_per_1000")
		* float(rates.x) / repo.bal("tax_rate_base")
		* (1.0 + ManorBuildings.building_bonus(repo, state, cell, "tax_bonus"))))
	var units: Dictionary = {}
	var f := focus_units(repo, state, cell, people, tick)
	if int(f["units"]) > 0:
		units[f["good"]] = int(f["units"])
	var made := ManorBuildings.building_output_of(repo, state, cell)
	var made_codes: Array = made.keys()
	made_codes.sort()
	for good: String in made_codes:
		var u := int(roundf(float(made[good]) * float(growth_index(repo, good, tick)) / 1000.0))
		if u > 0:
			units[good] = int(units.get(good, 0)) + u
	var out_bonus := 1.0 + ManorBuildings.building_bonus(repo, state, cell, "output_bonus")
	var town: Dictionary = (MapEconomy.manors(repo).get(cell, {}) as Dictionary).get("goods", {})
	var town_codes: Array = town.keys()
	town_codes.sort()
	var town_gold := 0
	for good: String in town_codes:
		var u := int(roundf(float(town[good]) * float(growth_index(repo, good, tick)) / 1000.0 * out_bonus))
		if u <= 0:
			continue
		units[good] = int(units.get(good, 0)) + u
		town_gold += u * int(repo.goods_economy_of(good)["price_gold"])
	var tariff := 0
	if town_gold > 0:
		tariff = int(roundf(float(town_gold) * float(rates.y)
			* repo.bal("tariff_per_sales_tax") / 100.0))
	# Buildings eat (spec 2026-09-30-ledger-industry-trade-design, M5): each
	# standing, working input building is fed from this manor's own units
	# first — so the pools below count only what is left, and a forge's own
	# iron is not sold as well as eaten; what it still needs the lord's
	# stores sell it at the month's end (IndustrySystem). Buildings in code
	# order, inputs in file order: one order on every machine.
	var fed: Dictionary = {}
	var standing: Array = ManorBuildings.buildings_of(state, cell)
	standing.sort()
	for code: String in standing:
		if ManorBuildings.is_idle(state, cell, code) or not repo.building_inputs.has(code):
			continue
		var eaten: Dictionary = {}
		for inp: Dictionary in repo.building_inputs[code]:
			var good := String(inp["good"])
			var own := mini(int(units.get(good, 0)), int(inp["units"]))
			if own > 0:
				units[good] = int(units[good]) - own
				if int(units[good]) == 0:
					units.erase(good)
			eaten[good] = own
		fed[code] = eaten
	var strategic := 0
	var civil := 0
	var codes: Array = units.keys()
	codes.sort()
	for good: String in codes:
		var ge := repo.goods_economy_of(good)
		var gold := int(units[good]) * int(ge["price_gold"])
		if String(ge["pool"]) == "strategic":
			strategic += gold
		else:
			civil += gold
	return {"people": people, "tax": tax + tariff, "tariff": tariff,
		"strategic": strategic, "civil": civil, "units": units, "fed": fed}
