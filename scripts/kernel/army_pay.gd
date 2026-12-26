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
	var at := Units.provinces_now(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var service := Regiment.edit_of(state, code).house_service
		if service.pay_days == null:
			service.pay_days = Regiment.PayDays.new()
		var key := __payer(repo, state, code, at[code])
		service.pay_days.set(key, int(service.pay_days.get(key)) + 1)

## A month's wages, or why the crown's could not be paid.
class Paid:
	extends Answer

	var crown := 0
	## Family -> the gold its purse gave.
	var houses: Dictionary[String, int] = {}
	## What the crown owes its regiments now.
	var owed := 0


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
## and owes nothing; what it paid is a "pay" line of its log. A month is paid once
## (PersonnelReceipt, `military_wages:<tick>`): asked again, nobody is paid anything.
@warning_ignore("integer_division")  # whole gold, floored once per payer
static func settle_month(repo: DataRepository, state: GameState) -> Paid:
	var event_id := "military_wages:%d" % state.tick
	var paid := Paid.new()
	if state.military_events.has(event_id):
		return paid
	var crown := MapManors.crown(state)
	var codes: Array = []
	for code: String in state.regiments:
		var service := (state.regiments[code] as Regiment).house_service
		if service.pay_days != null or service.owed > 0:
			codes.append(code)
	codes = ArmySystem.ordered(repo, state, codes)
	var own: Array = codes.filter(func(c: String) -> bool: return HouseMen.house_of(repo, state, c) == crown)
	var others: Array = codes.filter(func(c: String) -> bool: return not c in own)
	var left := maxi(int(state.metrics.get("treasury", 0.0)), 0)
	var run := 0
	var dues: Dictionary = {}
	var house_exact: Dictionary = {}
	for code: String in own + others:
		var service := (state.regiments[code] as Regiment).house_service
		var days: Dictionary = service.pay_days.to_dict() if service.pay_days != null else {}
		var wage_milli := __wage_milli(repo, state, code)
		var crown_exact := exact(repo, wage_milli, int(days.get("crown_home", 0)), int(days.get("crown_field", 0)))
		var house_part := exact(repo, wage_milli, int(days.get("house_home", 0)), int(days.get("house_field", 0)))
		var share := (run + crown_exact) / DIVISOR - run / DIVISOR
		run += crown_exact
		var due := share + service.owed
		var gets := mini(due, left)
		left -= gets
		dues[code] = {"due": due, "paid": gets}
		if house_part > 0:
			var family := HouseMen.house_of(repo, state, code)
			house_exact[family] = int(house_exact.get(family, 0)) + house_part
	paid.crown = maxi(int(state.metrics.get("treasury", 0.0)), 0) - left
	if paid.crown > 0:
		var line := WorldLedger.apply(repo, state, "metrics.treasury", -paid.crown, Msg.make("world.reason.military_wages"), event_id)
		if not line.moved():
			paid.error = line.refused
			return paid
	for code: String in codes:
		var service := Regiment.edit_of(state, code).house_service
		service.pay_days = null
		var d: Dictionary = dues[code]
		if int(d["due"]) == 0:
			continue
		service.owed = int(d["due"]) - int(d["paid"])
		service.owed_months = 0 if service.owed == 0 else service.owed_months + 1
		paid.owed += service.owed
	var families: Array = house_exact.keys()
	families.sort()
	for family: String in families:
		var gold := HouseContract.pay_out(repo, state, family, int(house_exact[family]) / DIVISOR)
		paid.houses[family] = gold
		if gold > 0:
			HouseContract.log_line(repo, state, family, HouseBook.PAY, -gold, Msg.make("house.reason.paid_men", {"gold": gold}))
	PersonnelReceipt.file(state, event_id, {"kind": "military_wages", "tick": state.tick})
	return paid

## The month's arrears (ECONOMY_SYSTEM.md §8 steps 2 and 4), after
## settle_month, once a month: while the crown owes any regiment, the marshal's
## letter (RegimentLetters.pay_missed) gives what is owed, how many regiments,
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
		var service := (state.regiments[code] as Regiment).house_service
		if service.owed <= 0:
			continue
		owed += service.owed
		regiments += 1
		var months := service.owed_months
		if HouseMen.house_of(repo, state, code) != crown and service.service != null \
				and not service.going_home and months < leave:
			behind = maxi(behind, months)
	if regiments > 0:
		MissiveLog.add(repo, state, RegimentLetters.pay_missed(repo, state, owed, regiments,
			Calendar.date(state.tick + leave - behind) if behind > 0 else {}))
	unpaid_leave(repo, state)

## The houses take home their serving regiments the crown has owed pay for
## army_unpaid_leave_months or more (ECONOMY_SYSTEM.md §8 step 4), by the
## king's own HouseLevies.send_home with no thanks for an early return. One in
## a battle or a besieged town stays until that is over: this runs at the
## month's end and every day, so it goes the first day it is free. Each house
## that sends any files its letter (RegimentLetters.left_unpaid); a regiment
## going home is not sent again.
static func unpaid_leave(repo: DataRepository, state: GameState) -> void:
	var leave := int(repo.bal("army_unpaid_leave_months"))
	var crown := MapManors.crown(state)
	var by_house: Dictionary = {}
	for code: String in state.regiments:
		var service := (state.regiments[code] as Regiment).house_service
		if service.owed_months < leave or service.service == null or service.going_home:
			continue
		var family := HouseMen.house_of(repo, state, code)
		if family != crown:
			(by_house.get_or_add(family, []) as Array).append(code)
	var families: Array = by_house.keys()
	families.sort()
	for family: String in families:
		var sent := HouseLevies.send_home(repo, state, family, ArmySystem.ordered(repo, state, by_house[family]), false)
		if not sent.is_empty():
			MissiveLog.add(repo, state, RegimentLetters.left_unpaid(repo, state, family, sent))

## What a month costs the crown at today's state: each regiment the crown pays
## today, for thirty days where it stands now, floored once. Arrears are not in it.
@warning_ignore("integer_division")  # whole gold, floored once
static func month_bill(repo: DataRepository, state: GameState) -> int:
	var total := 0
	var at := Units.provinces_now(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var key := __payer(repo, state, code, at[code])
		var wage_milli := __wage_milli(repo, state, code)
		if key == "crown_home":
			total += exact(repo, wage_milli, Calendar.DAYS_PER_TICK, 0)
		elif key == "crown_field":
			total += exact(repo, wage_milli, 0, Calendar.DAYS_PER_TICK)
	return total / DIVISOR

## What a month of one regiment costs the crown, in whole gold.
class Upkeep:
	var code := ""
	var here := 0     ## where it stands
	var at_home := 0  ## at home: nothing for a house's men, whom their own house pays there; a company has no home


## What a month of each regiment the crown pays today costs it, where it stands and at home, each floored
## by itself: code -> its figures.
@warning_ignore("integer_division")  # whole gold, floored once a regiment
static func month_of_each(repo: DataRepository, state: GameState) -> Dictionary[String, Upkeep]:
	var out: Dictionary[String, Upkeep] = {}
	var at := Units.provinces_now(repo, state)
	for code: String in __paid_regiments(repo, state, at):
		var key := __payer(repo, state, code, at[code])
		if not key in ["crown_home", "crown_field"]:
			continue
		var wage_milli := __wage_milli(repo, state, code)
		var home := exact(repo, wage_milli, Calendar.DAYS_PER_TICK, 0) / DIVISOR
		var one := Upkeep.new()
		one.code = code
		one.here = home if key == "crown_home" else exact(repo, wage_milli, 0, Calendar.DAYS_PER_TICK) / DIVISOR
		one.at_home = one.here if Companies.of_unit(repo, state, code) != null \
			else home if HouseMen.house_of(repo, state, code) == MapManors.crown(state) else 0
		out[code] = one
	return out

## The exact pay for days at home and in the field, in DIVISORths of a gold,
## from a month's field wage in milli-gold (MilitaryQuality.profile's
## wage_milli): home days at army_pay_home_permille of the field rate, thirty
## days a month. A payer's sum of these, divided by DIVISOR, is its whole gold.
static func exact(repo: DataRepository, wage_milli: int, home_days: int, field_days: int) -> int:
	return wage_milli * (home_days * int(repo.bal("army_pay_home_permille")) + field_days * 1000)

## What the crown owes regiment `code` now, in whole gold: its arrears, and its pay for the days of this
## month so far.
@warning_ignore("integer_division")  # whole gold, floored once
static func due_now(repo: DataRepository, state: GameState, code: String) -> int:
	var service := (state.regiments[code] as Regiment).house_service
	var days := service.pay_days if service.pay_days != null else Regiment.PayDays.new()
	return service.owed + exact(repo, __wage_milli(repo, state, code), days.crown_home, days.crown_field) / DIVISOR


## A month's field pay of the regiment's living men at the rate it serves for, in milli-gold.
@warning_ignore("integer_division")  # whole milli-gold
static func __wage_milli(repo: DataRepository, state: GameState, code: String) -> int:
	return int(MilitaryQuality.profile(repo, state, code)["wage_milli"]) * Companies.pay_permille(repo, state, code) / 1000


## Who pays the regiment's day where it stands (`province`, "" for none). A
## land regiment in no province counts at home; a fleet there is at sea, in
## the field; a hired company has no home and is always in it.
static func __payer(repo: DataRepository, state: GameState, code: String, province: String) -> String:
	if Companies.of_unit(repo, state, code) != null:
		return "crown_field"
	var family := HouseMen.house_of(repo, state, code)
	var home := MapManors.controller_of(repo, state, province) == family if province != "" \
		else not Units.is_naval(repo, code, state)
	if family == MapManors.crown(state):
		return "crown_home" if home else "crown_field"
	if HouseMen.is_kings(repo, state, code):
		return "house_field" if (state.regiments[code] as Regiment).house_service.free_days > 0 else "crown_field"
	return "house_home" if home else "house_field"

## The player's living, uncaptured regiments and fleets of `at`
## (Units.provinces_now) that have a record, sorted.
static func __paid_regiments(repo: DataRepository, state: GameState, at: Dictionary) -> Array:
	var out: Array = []
	for code: String in at:
		var entry: Regiment = state.regiments.get(code)
		if entry == null or entry.tie.captured \
				or ArmySystem.living_count(repo, state, code) <= 0:
			continue
		out.append(code)
	out.sort()
	return out
