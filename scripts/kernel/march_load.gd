class_name MarchLoad
extends RefCounted
## One row of the march confirm, read only: a carried load of
## data/army/army_carry_loads.csv and what it means for this march. The column
## arrives after the courier's ride and the march at that load's pace along its
## route. It sets out with the full load when it stands in a realm town (the town
## tops it up, SupplyLines), else with what it holds now; a supply line is not counted.

## The load: the days its train is packed for.
var days := 0
## Its name in the table (a message, or the table's own words).
var label: Variant = ""
var pace_permille := 1000
## Days until the column arrives, the courier's ride among them.
var arrive := 0
## Days of the march alone.
var march := 0
## The supplies the train holds, and the days they last.
var units := 0
var lasts := 0
## The days of supplies it sets out with.
var set_out := 0
## The days of the march its supplies do not cover.
var short := 0


## One a load, in the table's order. `waypoints` in pack px.
static func of(repo: DataRepository, state: GameState, code: String, dest_px: Vector2,
		waypoints: Array) -> Array[MarchLoad]:
	var out: Array[MarchLoad] = []
	var reg := Units.row(repo, code, state)
	var entry := Units.record_or_start(repo, state, code)
	if reg.is_empty() or entry.is_empty():
		return out
	var use := ArmyStores.supply_use(repo, reg, state)
	var ride := CourierSystem.eta_days(repo, state, CourierSystem.ORDINARY, code) \
		if CourierSystem.carries_orders(reg) and not KingSystem.can_command(repo, state, code) else 0
	var topped := SupplyLines.home_town(repo, state, code) != ""
	var held := int(entry.get("supplies", 0))
	for row: Dictionary in repo.army_carry_loads:
		var carried := MarchLoad.new()
		carried.days = int(row["days"])
		carried.label = DataRepository.authored(row, "label")
		carried.pace_permille = int(row["pace_permille"])
		carried.arrive = CourierSystem.arrival_days(repo, state, code, dest_px, Vector2(-1, -1), ride, waypoints, carried.days)
		carried.march = maxi(0, carried.arrive - ride)
		@warning_ignore("integer_division")  # whole units, rounded UP as the town's top-up rounds them
		carried.units = (use * carried.days + Calendar.DAYS_PER_TICK - 1) / Calendar.DAYS_PER_TICK
		carried.lasts = ArmyStores.days_in_hand(carried.units, use)
		carried.set_out = ArmyStores.days_in_hand(carried.units if topped else held, use)
		carried.short = maxi(0, carried.march - carried.set_out)
		out.append(carried)
	return out


## The rows of a march drawn for SEVERAL regiments, `per` code -> its rows
## (`of`): one a load. The regiments' own rows say each, and are left as they are.
static func together(per: Dictionary) -> Array[MarchLoad]:
	var codes: Array = per.keys()
	codes.sort()
	var out: Array[MarchLoad] = []
	for code: String in codes:
		var rows: Array[MarchLoad] = per[code]
		for i in rows.size():
			if i < out.size():
				out[i] = out[i].with(rows[i])
			else:
				out.append(rows[i])
	return out


## This load carried by two: the LAST of them to arrive, the trains' supplies
## summed, the worst shortfall.
func with(other: MarchLoad) -> MarchLoad:
	var both := MarchLoad.new()
	both.days = days
	both.label = label
	both.pace_permille = pace_permille
	both.arrive = maxi(arrive, other.arrive)
	both.march = maxi(march, other.march)
	both.units = units + other.units
	both.lasts = mini(lasts, other.lasts)
	both.set_out = mini(set_out, other.set_out)
	both.short = maxi(short, other.short)
	return both
