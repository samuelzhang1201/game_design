class_name ArmyPay
extends RefCounted
## Soldiers' pay by the day and by who pays it (docs/design/ECONOMY_SYSTEM.md
## §5.5, §8). Each living land regiment of the player's realm counts its days
## in `pay_days: {crown_home, crown_field, house_home, house_field}` on its
## record in GameState.regiments; the month's end pays them and clears the
## count. What the crown cannot pay stays on the regiment as `owed` (whole
## gold) with `owed_months`, the months in a row it went short.

## One day for each living, uncaptured land regiment: the crown pays its own
## (home in its own provinces, field elsewhere) and a house's serving regiment
## past its free days (field); the house pays its regiment at home (home in its
## provinces, field outside) and its serving regiment with free days left
## (field). A regiment standing in no province counts at home.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var at := LedgerLinks.regiment_provinces(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var entry: Dictionary = state.regiments[code]
		if not entry.has("pay_days"):
			entry["pay_days"] = {"crown_home": 0, "crown_field": 0, "house_home": 0, "house_field": 0}
		var key := __payer(repo, state, code, String(at[code]["province"]))
		entry["pay_days"][key] = int(entry["pay_days"][key]) + 1

## The month's end. The crown pays its own men first, then the houses' men past
## their free days, each group in ArmySystem.ordered order; a regiment's due is
## the month's pay and its arrears, and the treasury never goes below zero.
## What it cannot pay is owed and the regiment's owed_months grows by one; a
## regiment paid in full has owed_months 0. Each house pays its men from its
## purse, never below zero, and owes nothing. Idempotent by the
## `military_wages:<tick>` event: {status, crown, houses: {family: gold}, owed,
## monthly_wages (the crown's), breakdown, lines, reason}.
static func settle_month(repo: DataRepository, state: GameState) -> Dictionary:
	var event_id := "military_wages:%d" % state.tick
	if state.military_events.has(event_id):
		return (state.military_events[event_id]["result"] as Dictionary).duplicate(true)
	var crown := MapManors.crown(state)
	var codes: Array = []
	for code: String in state.regiments:
		var entry: Dictionary = state.regiments[code]
		if entry.has("pay_days") or int(entry.get("owed", 0)) > 0:
			codes.append(code)
	codes = ArmySystem.ordered(repo, state, codes)
	var own: Array = codes.filter(func(c: String) -> bool: return HouseLevies.house_of(repo, state, c) == crown)
	var others: Array = codes.filter(func(c: String) -> bool: return not c in own)
	var left := maxi(int(state.metrics.get("treasury", 0.0)), 0)
	var dues: Dictionary = {}
	var house_bills: Dictionary = {}
	var breakdown: Array = []
	for code: String in own + others:
		var entry: Dictionary = state.regiments[code]
		var days: Dictionary = entry.get("pay_days", {})
		var wage_milli := int(MilitaryQuality.profile(repo, state, code)["wage_milli"])
		var crown_bill := bill(repo, wage_milli, int(days.get("crown_home", 0)), int(days.get("crown_field", 0)))
		var house_bill := bill(repo, wage_milli, int(days.get("house_home", 0)), int(days.get("house_field", 0)))
		var due := crown_bill + int(entry.get("owed", 0))
		var paid := mini(due, left)
		left -= paid
		dues[code] = {"due": due, "paid": paid}
		if house_bill > 0:
			var family := HouseLevies.house_of(repo, state, code)
			house_bills[family] = int(house_bills.get(family, 0)) + house_bill
		breakdown.append({"unit_code": code, "wage_milli": wage_milli, "pay_days": days.duplicate(),
			"crown": crown_bill, "house": house_bill, "paid": paid})
	var gold := maxi(int(state.metrics.get("treasury", 0.0)), 0) - left
	var reason := Msg.make("world.reason.military_wages")
	var lines: Array = []
	if gold > 0:
		var line := WorldLedger.apply(repo, state, "metrics.treasury", -gold, reason, event_id)
		if line.has("error"):
			return line
		line["delta"] = int(line["delta"])
		line["value"] = int(line["value"])
		lines.append(line)
	var owed := 0
	for code: String in codes:
		var entry: Dictionary = state.regiments[code]
		entry.erase("pay_days")
		var d: Dictionary = dues[code]
		if int(d["due"]) == 0:
			continue
		entry["owed"] = int(d["due"]) - int(d["paid"])
		entry["owed_months"] = 0 if int(entry["owed"]) == 0 else int(entry.get("owed_months", 0)) + 1
		owed += int(entry["owed"])
	var houses: Dictionary = {}
	var families: Array = house_bills.keys()
	families.sort()
	for family: String in families:
		houses[family] = HouseContract.pay_out(repo, state, family, int(house_bills[family]))
	var result := {"status": "applied", "crown": gold, "houses": houses, "owed": owed, "monthly_wages": gold,
		"breakdown": breakdown, "lines": lines, "reason": reason}
	state.military_events[event_id] = {"request": {"kind": "military_wages", "tick": state.tick}, "result": result.duplicate(true)}
	return result

## What a month costs the crown at today's state: each regiment the crown pays
## today, for thirty days where it stands now. Arrears are not in it.
static func month_bill(repo: DataRepository, state: GameState) -> int:
	var total := 0
	var at := LedgerLinks.regiment_provinces(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var key := __payer(repo, state, code, String(at[code]["province"]))
		var wage_milli := int(MilitaryQuality.profile(repo, state, code)["wage_milli"])
		if key == "crown_home":
			total += bill(repo, wage_milli, Calendar.DAYS_PER_TICK, 0)
		elif key == "crown_field":
			total += bill(repo, wage_milli, 0, Calendar.DAYS_PER_TICK)
	return total

## Whole gold for days at home and in the field, from a month's field wage in
## milli-gold (MilitaryQuality.profile's wage_milli): home days at
## army_pay_home_permille of the field rate, thirty days a month, floored once.
@warning_ignore("integer_division")  # whole gold, floored once
static func bill(repo: DataRepository, wage_milli: int, home_days: int, field_days: int) -> int:
	var day_permille := home_days * int(repo.bal("army_pay_home_permille")) + field_days * 1000
	return wage_milli * day_permille / (Calendar.DAYS_PER_TICK * 1000 * 1000)

## Who pays the regiment's day where it stands (`province`, "" for none).
static func __payer(repo: DataRepository, state: GameState, code: String, province: String) -> String:
	var family := HouseLevies.house_of(repo, state, code)
	var home := province == "" or MapManors.controller_of(repo, state, province) == family
	if family == MapManors.crown(state):
		return "crown_home" if home else "crown_field"
	if HouseLevies.is_kings(repo, state, code):
		return "house_field" if int(state.regiments[code].get("free_days", 0)) > 0 else "crown_field"
	return "house_home" if home else "house_field"

## The player's living, uncaptured land regiments of `at`
## (LedgerLinks.regiment_provinces) that have a record, sorted.
static func __paid_regiments(repo: DataRepository, state: GameState, at: Dictionary) -> Array:
	var out: Array = []
	for code: String in at:
		var entry: Dictionary = state.regiments.get(code, {})
		if entry.is_empty() or bool(entry.get("captured", false)) \
				or String(Units.row(repo, code, state).get("is_naval", "0")) == "1" \
				or ArmySystem.living_count(repo, state, code) <= 0:
			continue
		out.append(code)
	out.sort()
	return out
