class_name ArmyPay
extends RefCounted
## Soldiers' pay by the day and by who pays it (docs/design/ECONOMY_SYSTEM.md
## §5.5, §8). Each living regiment and fleet of the player's realm counts its days
## in `pay_days: {crown_home, crown_field, house_home, house_field}` on its
## record in GameState.regiments; the month's end pays them and clears the
## count. What the crown cannot pay stays on the regiment as `owed` (whole
## gold) with `owed_months`, the months in a row it went short.

## One whole gold in the units of `exact`: milli-gold x permille x days a month.
const DIVISOR := Calendar.DAYS_PER_TICK * 1000 * 1000

## One day for each living, uncaptured regiment and fleet: the crown pays its
## own (home in its own provinces, field elsewhere; a fleet is the crown's) and a house's serving regiment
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

## The month's end. Each payer's charge is floored once, from the exact sum of
## its regiments' men at the month's end x the rate x their days over 30. The
## crown pays its own men first, then the houses' men past their free days,
## each group in ArmySystem.ordered order; a regiment's due is its share of the
## crown's charge and its arrears, and the treasury never goes below zero. A
## regiment's share is the rise of the floored running total as the walk
## reaches it, so the shares add up to the one floored charge and a fraction
## falls to the regiment that completes a whole gold. What the crown cannot pay
## is owed and the regiment's owed_months grows by one; a regiment paid in full
## has owed_months 0. Each house pays its men from its purse, never below zero,
## and owes nothing; what it paid is a "pay" line of its log. Idempotent by the
## `military_wages:<tick>` event: {status, crown, houses: {family: gold}, owed,
## monthly_wages (the crown's), breakdown, lines, reason}.
@warning_ignore("integer_division")  # whole gold, floored once per payer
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
	var run := 0
	var dues: Dictionary = {}
	var house_exact: Dictionary = {}
	var breakdown: Array = []
	for code: String in own + others:
		var entry: Dictionary = state.regiments[code]
		var days: Dictionary = entry.get("pay_days", {})
		var wage_milli := int(MilitaryQuality.profile(repo, state, code)["wage_milli"])
		var crown_exact := exact(repo, wage_milli, int(days.get("crown_home", 0)), int(days.get("crown_field", 0)))
		var house_part := exact(repo, wage_milli, int(days.get("house_home", 0)), int(days.get("house_field", 0)))
		var share := (run + crown_exact) / DIVISOR - run / DIVISOR
		run += crown_exact
		var due := share + int(entry.get("owed", 0))
		var paid := mini(due, left)
		left -= paid
		dues[code] = {"due": due, "paid": paid}
		if house_part > 0:
			var family := HouseLevies.house_of(repo, state, code)
			house_exact[family] = int(house_exact.get(family, 0)) + house_part
		breakdown.append({"unit_code": code, "wage_milli": wage_milli, "pay_days": days.duplicate(),
			"crown": share, "paid": paid})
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
	var families: Array = house_exact.keys()
	families.sort()
	for family: String in families:
		houses[family] = HouseContract.pay_out(repo, state, family, int(house_exact[family]) / DIVISOR)
		if int(houses[family]) > 0:
			HouseContract.log_line(repo, state, family, "pay", -int(houses[family]),
				Msg.make("house.reason.paid_men", {"gold": int(houses[family])}))
	var result := {"status": "applied", "crown": gold, "houses": houses, "owed": owed, "monthly_wages": gold,
		"breakdown": breakdown, "lines": lines, "reason": reason}
	state.military_events[event_id] = {"request": {"kind": "military_wages", "tick": state.tick}, "result": result.duplicate(true)}
	return result

## The month's arrears (ECONOMY_SYSTEM.md §8 steps 2 and 4), after
## settle_month, once a month: while the crown owes any regiment, the marshal's
## letter (MissiveWriter.pay_missed) gives what is owed, how many regiments,
## and, when a serving house regiment is owed and has not yet gone, the day the
## houses go home: the end of the month in which the longest owed of them
## reaches army_unpaid_leave_months. Then the houses take theirs home
## (unpaid_leave).
static func settle_arrears(repo: DataRepository, state: GameState) -> void:
	if int(state.conduct_marks.get("pay_missed", -1)) == state.tick:
		return
	state.conduct_marks["pay_missed"] = state.tick
	var leave := int(repo.bal("army_unpaid_leave_months"))
	var crown := MapManors.crown(state)
	var owed := 0
	var regiments := 0
	var behind := 0
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var entry: Dictionary = state.regiments[code]
		if int(entry.get("owed", 0)) <= 0:
			continue
		owed += int(entry["owed"])
		regiments += 1
		var months := int(entry.get("owed_months", 0))
		if HouseLevies.house_of(repo, state, code) != crown and entry.has("service") \
				and not bool(entry.get("going_home", false)) and months < leave:
			behind = maxi(behind, months)
	if regiments > 0:
		MissiveLog.add(repo, state, MissiveWriter.pay_missed(repo, state, owed, regiments,
			Calendar.date(state.tick + leave - behind) if behind > 0 else {}))
	unpaid_leave(repo, state)

## The houses take home their serving regiments the crown has owed pay for
## army_unpaid_leave_months or more (ECONOMY_SYSTEM.md §8 step 4), by the
## king's own HouseLevies.send_home with no thanks for an early return. One in
## a battle or a besieged town stays until that is over: this runs at the
## month's end and every day, so it goes the first day it is free. Each house
## that sends any files its letter (MissiveWriter.left_unpaid); a regiment
## going home is not sent again.
static func unpaid_leave(repo: DataRepository, state: GameState) -> void:
	var leave := int(repo.bal("army_unpaid_leave_months"))
	var crown := MapManors.crown(state)
	var by_house: Dictionary = {}
	for code: String in state.regiments:
		var entry: Dictionary = state.regiments[code]
		if int(entry.get("owed_months", 0)) < leave or not entry.has("service") \
				or bool(entry.get("going_home", false)):
			continue
		var family := HouseLevies.house_of(repo, state, code)
		if family != crown:
			(by_house.get_or_add(family, []) as Array).append(code)
	var families: Array = by_house.keys()
	families.sort()
	for family: String in families:
		var sent := HouseLevies.send_home(repo, state, family, ArmySystem.ordered(repo, state, by_house[family]), false)
		if not sent.is_empty():
			MissiveLog.add(repo, state, MissiveWriter.left_unpaid(repo, state, family, sent))

## What a month costs the crown at today's state: each regiment the crown pays
## today, for thirty days where it stands now, floored once. Arrears are not in it.
@warning_ignore("integer_division")  # whole gold, floored once
static func month_bill(repo: DataRepository, state: GameState) -> int:
	var total := 0
	var at := LedgerLinks.regiment_provinces(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var key := __payer(repo, state, code, String(at[code]["province"]))
		var wage_milli := int(MilitaryQuality.profile(repo, state, code)["wage_milli"])
		if key == "crown_home":
			total += exact(repo, wage_milli, Calendar.DAYS_PER_TICK, 0)
		elif key == "crown_field":
			total += exact(repo, wage_milli, 0, Calendar.DAYS_PER_TICK)
	return total / DIVISOR

## The exact pay for days at home and in the field, in DIVISORths of a gold,
## from a month's field wage in milli-gold (MilitaryQuality.profile's
## wage_milli): home days at army_pay_home_permille of the field rate, thirty
## days a month. A payer's sum of these, divided by DIVISOR, is its whole gold.
static func exact(repo: DataRepository, wage_milli: int, home_days: int, field_days: int) -> int:
	return wage_milli * (home_days * int(repo.bal("army_pay_home_permille")) + field_days * 1000)

## Who pays the regiment's day where it stands (`province`, "" for none). A
## land regiment in no province counts at home; a fleet there is at sea, in
## the field.
static func __payer(repo: DataRepository, state: GameState, code: String, province: String) -> String:
	var family := HouseLevies.house_of(repo, state, code)
	var home := MapManors.controller_of(repo, state, province) == family if province != "" \
		else String(Units.row(repo, code, state).get("is_naval", "0")) != "1"
	if family == MapManors.crown(state):
		return "crown_home" if home else "crown_field"
	if HouseLevies.is_kings(repo, state, code):
		return "house_field" if int(state.regiments[code].get("free_days", 0)) > 0 else "crown_field"
	return "house_home" if home else "house_field"

## The player's living, uncaptured regiments and fleets of `at`
## (LedgerLinks.regiment_provinces) that have a record, sorted.
static func __paid_regiments(repo: DataRepository, state: GameState, at: Dictionary) -> Array:
	var out: Array = []
	for code: String in at:
		var entry: Dictionary = state.regiments.get(code, {})
		if entry.is_empty() or bool(entry.get("captured", false)) \
				or ArmySystem.living_count(repo, state, code) <= 0:
			continue
		out.append(code)
	out.sort()
	return out
