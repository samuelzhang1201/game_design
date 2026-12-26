class_name Companies
extends RefCounted
## Soldiers for hire (docs/design/ECONOMY_SYSTEM.md §5.6): a company of data/army/companies.csv is paid
## for, comes to the capital, serves as the crown's own men at its own rate of pay, and leaves when the
## king sends it away or leaves it unpaid. It takes no people, arms or stores from the realm: its men
## come from another realm's provinces. One at a time. GameState.companies keeps the service, Unit.company
## says which regiment is one.

const HIRE := "MERCENARY_HIRE"
const DISMISS := "MERCENARY_DISMISS"
const __FIELD := "rural_population"


## The company in the crown's service or on its way to it, "" for none.
static func serving(state: GameState) -> String:
	for company in state.companies:
		if state.companies[company].lasts():
			return company
	return ""


## The regiment `company` came as with the service it has now, whether it has come or not.
static func unit_of(state: GameState, company: String) -> String:
	return "company:%s:%d" % [company, state.companies[company].hired_day]


## The rule of the company that regiment `code` is, null for any other regiment.
static func of_unit(repo: DataRepository, state: GameState, code: String) -> CompanyRule:
	var unit := Units.row(repo, code, state)
	return repo.companies.get(unit.company) if unit != null and unit.company != "" else null


## What the crown pays the men of regiment `code`, per mille of a soldier's pay in the field.
static func pay_permille(repo: DataRepository, state: GameState, code: String) -> int:
	var rule := of_unit(repo, state, code)
	return rule.pay_permille if rule != null else 1000


## A month's pay of the whole company, in whole gold.
@warning_ignore("integer_division")  # whole gold
static func month_gold(repo: DataRepository, rule: CompanyRule) -> int:
	var wage_milli := int(MilitaryQuality.from_counts(repo, rule.men, 0)["wage_milli"])
	return ArmyPay.exact(repo, wage_milli * rule.pay_permille / 1000, 0, Calendar.DAYS_PER_TICK) / ArmyPay.DIVISOR


## The order that hires each company, in the table's order, unchecked (ActionSystem.check_offers).
static func offers(repo: DataRepository) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	for company in repo.companies:
		var rule := repo.companies[company]
		out.append(OrderOffer.make(HIRE, {"company": company}, Msg.make("order.company.hire",
			{"company": rule.named(), "men": Msg.grouped(rule.men), "arm": repo.arms[rule.arm].named(), "gold": Msg.grouped(rule.gold),
			"days": rule.days, "month": Msg.grouped(month_gold(repo, rule))})))
		out.back().short = Msg.make("order.company.hire_short", {"gold": Msg.grouped(rule.gold)})
	return out


## Msg.ok(), or why the crown cannot hire `company` now.
static func hire_refusal(repo: DataRepository, state: GameState, company: String) -> Dictionary:
	if not repo.companies.has(company):
		return Msg.make("order.refused.no_such_company")
	var rule := repo.companies[company]
	var now := serving(state)
	if now == company:
		return Msg.make("order.refused.company_yours", {"company": rule.named()})
	if now != "":
		return Msg.make("order.refused.company_serving", {"company": repo.companies[now].named()})
	if state.companies.has(company) and state.companies[company].left_why == CompanyService.UNPAID:
		return Msg.make("order.refused.company_was_unpaid", {"company": rule.named()})
	if not __is_open(repo, state):
		return Msg.make("order.refused.company_no_way_in", {"town": __capital(repo)})
	if __home_of(repo, state, rule) == "":
		return Msg.make("order.refused.company_no_men", {"company": rule.named()})
	if Purses.available_gold(state) < rule.gold:
		return Msg.make("order.refused.company_gold", {"company": rule.named(), "gold": Msg.grouped(rule.gold)})
	return Msg.ok()


## `company` is hired today; the caller has taken the gold.
static func hire(repo: DataRepository, state: GameState, company: String) -> void:
	state.companies[company] = CompanyService.of(state.absolute_day(), repo.companies[company].days)


## The gold that sends the company away: what it is owed, and its pay for the days of this month.
static func farewell_gold(repo: DataRepository, state: GameState) -> int:
	return ArmyPay.due_now(repo, state, unit_of(state, serving(state)))


## The order that sends away the company regiment `code` is, unchecked; null for any other regiment.
static func farewell(repo: DataRepository, state: GameState, code: String) -> OrderOffer:
	var company := serving(state)
	if company == "" or unit_of(state, company) != code:
		return null
	var gold := Msg.grouped(farewell_gold(repo, state))
	var out := OrderOffer.make(DISMISS, {}, Msg.make("order.company.dismiss", {"gold": gold}))
	out.short = Msg.make("order.company.dismiss_short", {"gold": gold})
	return out


## Msg.ok(), or why the company cannot be sent away now.
static func dismiss_refusal(repo: DataRepository, state: GameState) -> Dictionary:
	var company := serving(state)
	if company == "" or not state.regiments.has(unit_of(state, company)):
		return Msg.make("order.refused.company_none")
	if HouseLevies.engaged(repo, state, unit_of(state, company)):
		return Msg.make("order.refused.company_engaged", {"company": repo.companies[company].named()})
	var gold := farewell_gold(repo, state)
	if Purses.available_gold(state) < gold:
		return Msg.make("order.refused.company_gold", {"company": repo.companies[company].named(), "gold": Msg.grouped(gold)})
	return Msg.ok()


## The company goes; the caller has paid it.
static func dismiss(repo: DataRepository, state: GameState) -> Answer:
	return __leave(repo, state, serving(state), CompanyService.DISMISSED)


## The day, after the day's pay: a company that is due comes, one that was wiped out or taken whole is
## the crown's no longer, and one left unpaid too long goes, the first day no fight holds it.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var company := serving(state)
	if company == "":
		return
	var code := unit_of(state, company)
	if not state.army_roster.has(code):
		if state.absolute_day() >= state.companies[company].comes_day and __is_open(repo, state):
			__arrive(repo, state, company)
		return
	var regiment := state.regiments[code]
	if regiment.tie.captured or ArmySystem.living_count(repo, state, code) <= 0:
		__forget_pay(state, code)
		CompanyService.edit_of(state, company).end(state.absolute_day(), CompanyService.LOST)
	elif regiment.house_service.owed_months >= int(repo.bal("company_unpaid_leave_months")) and not HouseLevies.engaged(repo, state, code):
		var letter := RegimentLetters.company_left(repo, state, company, code)
		if __leave(repo, state, company, CompanyService.UNPAID).is_ok():
			MissiveLog.add(repo, state, letter)


## The month's end, after ArmyPay's: its captain writes the first time its pay falls short.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	var company := serving(state)
	if company == "" or not state.regiments.has(unit_of(state, company)):
		return
	if state.regiments[unit_of(state, company)].house_service.owed_months == 1:
		MissiveLog.add(repo, state, RegimentLetters.company_unpaid(repo, state, company, unit_of(state, company)))


static func __capital(repo: DataRepository) -> String:
	return repo.kingdoms[repo.resolve_realm("player_realm")].capital_burg


## Whether soldiers can reach the capital: the crown holds it and nobody besieges it.
static func __is_open(repo: DataRepository, state: GameState) -> bool:
	return ArmySeats.holds(repo, state, repo.resolve_realm("player_realm"), __capital(repo)) \
		and not SiegeGround.besieged(repo, state, __capital(repo))


## The province the company's men come from: the one of its home realm with the most who can serve;
## "" where none has enough.
static func __home_of(repo: DataRepository, state: GameState, rule: CompanyRule) -> String:
	var best := ""
	var most := rule.men - 1
	var provinces := repo.provinces.keys()
	provinces.sort()
	for province: String in provinces:
		if MapOwnership.owner_of(repo, state, province) != repo.resolve_realm(rule.home_realm):
			continue
		var can_serve := MilitaryPopulation.available(repo, state, province, __FIELD)
		if can_serve > most:
			most = can_serve
			best = province
	return best


## The company stands at the capital with its own arms and its own food. One that cannot (its men are
## no longer there, no room to camp) comes the first day it can.
@warning_ignore("integer_division")  # whole crews
static func __arrive(repo: DataRepository, state: GameState, company: String) -> void:
	var rule := repo.companies[company]
	var code := unit_of(state, company)
	var town := __capital(repo)
	var home := __home_of(repo, state, rule)
	var point := CampSlots.free_slot(repo, MapManors.town_point_m(repo, town), rule.arm, ArmyGround.held_taken(repo, state, code), town)
	if home == "" or point == CampSlots.NONE:
		return
	var recruits: Array[MilitaryCohort] = [MilitaryCohort.of(code + ":men", code, home, __FIELD, "commoner", rule.men)]
	if not MilitaryRoster.mobilize(repo, state, code, recruits, Msg.make("army.personnel.company_came", {"company": rule.named()})).is_ok():
		return
	var crew := repo.arms[rule.arm].crew
	var row := Unit.from_row({"regiment_code": code, "label": rule.label, "kingdom_code": repo.resolve_realm("player_realm"),
		"province_code": home, "parent_code": code, "organization_arm": rule.arm, "camp_town": town, "company": company, "source_parts": []})
	row.put_px(repo.burgs[town].at)
	row.set_men(rule.arm, rule.men / crew)
	row.source_parts.append(Unit.Part.of({"regiment_code": code, "province_code": home, "arm": rule.arm,
		"equipment_count": rule.men / crew, "crew_per_element": crew}))
	state.army_roster[code] = row
	var entry := ArmySystem.starting_state(repo, row, state)
	entry.training = rule.training
	entry.morale = rule.morale
	# the crown's own and nobody's levy, as a regiment it recruited is (ECONOMY_SYSTEM.md §5.1)
	entry.house_service.house = MapManors.crown(state)
	entry.house_service.crown_raised = true
	entry.house_service.free_days = int(repo.bal("house_free_days"))
	state.regiments[code] = entry
	ArmyGround.put(Regiment.edit_of(state, code), point)
	CampLaws.on_settle(repo, state, code)
	MissiveLog.add(repo, state, RegimentLetters.company_came(repo, state, company, code))


## Its men go home and it serves no longer. Those an enemy holds stay his prisoners. The regiment is
## left with nobody in it, as one lost in battle is.
static func __leave(repo: DataRepository, state: GameState, company: String, why: String) -> Answer:
	var code := unit_of(state, company)
	var reason := Msg.make("army.personnel.company_left", {"company": repo.companies[company].named()})
	var gone := MilitaryRoster.send_home(repo, state, code + ":left", UnitRoster.cohort_ids_of(state, code), reason)
	if not gone.is_ok():
		return gone
	ArmyTasks.release(state, code, reason)
	BattleTaskSystem.clear(state, code, reason)
	SupplyLines.retire(state, code)
	ArmyGroups.leave(repo, state, code, reason)
	if state.king_state != null and state.king_state.follow_code == code:
		var king := King.edit_of(state)
		king.halt()
		king.follow_code = ""
	for town: String in state.town_seat.keys():
		if String(state.town_seat[town]) == code:
			state.town_seat.erase(town)
	ArmyRoute.set_garrison(repo, state, code)
	__forget_pay(state, code)
	CompanyService.edit_of(state, company).end(state.absolute_day(), why)
	return Answer.new()


## Nothing is owed to a regiment that has gone.
static func __forget_pay(state: GameState, code: String) -> void:
	var service := Regiment.edit_of(state, code).house_service
	service.pay_days = null
	service.owed = 0
	service.owed_months = 0
