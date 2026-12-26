class_name SiegePage
extends RefCounted
## The king's own siege as its commander's page shows it: how it stands, the men's work and what it
## buys, the orders still on the road, and what the three orders would cost now.

## One kind of work the men can be put to.
class Work:
	extends RefCounted
	var tactic := ""
	var label: Dictionary
	var men := 0   ## as it is divided now

	func _init(p_tactic: String, p_men: int) -> void:
		tactic = p_tactic
		label = SiegeTactics.word(p_tactic)
		men = p_men


## An order, or a siege's orders to go home, and why it cannot be given.
class Quote:
	extends OrderQuote
	var requests: Array[ActionRequest] = []


var town := ""
var men := 0                       ## who can be put to work today
var works: Array[Work] = []
var stands: Array[Dictionary] = [] ## how it stands before the town, messages
var riding: Array[Dictionary] = [] ## the orders a courier still carries, messages


## The page of the siege that `code` lies in; null for a unit in none.
static func of(repo: DataRepository, state: GameState, code: String) -> SiegePage:
	var besieged := SiegeGround.investing(state, code)
	var rec := SiegeOrders.of(repo, state, besieged) if besieged != "" else null
	if rec == null:
		return null
	var id := Siege.of_town(state, besieged)
	var page := SiegePage.new()
	page.town = rec.town
	page.men = SiegeTactics.pool(repo, state, id)
	for tactic: String in AiDoctrine.SIEGE_TACTICS:
		if tactic != SiegeTactics.MINE:
			page.works.append(Work.new(tactic, SiegeTactics.men_for(repo, state, id, tactic)))
	page.stands.assign(SiegeLetters.camp_lines(repo, state, rec))
	for courier in state.couriers:
		for order in courier.orders:
			if order is CourierOrder.SiegePlan and order.town == rec.town:
				page.riding.append(Msg.make("siege.page.riding_plan"))
			elif order is CourierOrder.Assault and order.town == rec.town:
				page.riding.append(Msg.make("siege.page.riding_storm"))
	return page


## What `with_men` men put to `tactic` before `town` get done, a message.
static func buys(repo: DataRepository, state: GameState, town: String, tactic: String, with_men: int) -> Dictionary:
	var rec := Siege.at_town(state, town)
	match tactic:
		"blockade":
			return __blockade_buys(repo, state, rec, with_men)
		"bombard":
			return __guns_buy(repo, state, rec, with_men)
		"engines":
			return __engines_buy(repo, state, rec, with_men)
		"ladders":
			return __ladders_buy(repo, state, rec, with_men)
	return Msg.make("order.refused.not_built", {"action": SiegeTactics.word(tactic)})


## A unit closes one way at most, so few units leave ways open however many men they have.
static func __blockade_buys(repo: DataRepository, state: GameState, rec: Siege, with_men: int) -> Dictionary:
	var by_land := rec.entries.values().filter(func(entry: Siege.Entry) -> bool: return entry.group != Siege.SEA).size()
	var units := SiegeGround.stationed(repo, state, Siege.of_town(state, rec.town)).size()
	@warning_ignore("integer_division")
	var by_men := with_men / int(repo.bal("siege_blockade_men_per_entry"))
	return Msg.make("siege.buys.ways", {"closed": mini(mini(by_men, units), by_land), "ways": rec.entries.size()})


static func __guns_buy(repo: DataRepository, state: GameState, rec: Siege, with_men: int) -> Dictionary:
	if TownMilitia.works_rule(repo, state, rec.town).bombard_damage <= 0:
		return Msg.make("siege.buys.no_walls")
	var have := rec.engines_built
	for code: String in SiegeGround.stationed(repo, state, Siege.of_town(state, rec.town)):
		have += SiegeTactics.fit_guns(repo, state, code)
	if have == 0:
		return Msg.make("siege.buys.no_guns")
	@warning_ignore("integer_division")
	return Msg.make("siege.buys.crews", {"crewed": mini(with_men / int(repo.bal("siege_engine_crew")), have), "have": have})


static func __engines_buy(repo: DataRepository, state: GameState, rec: Siege, with_men: int) -> Dictionary:
	if TownMilitia.works_rule(repo, state, rec.town).bombard_damage <= 0:
		return Msg.make("siege.buys.no_walls")
	if with_men <= 0:
		return Msg.make("siege.buys.nothing")
	var left := maxi(1, int(repo.bal("siege_engine_man_days")) - rec.engine_work)
	return Msg.make("siege.buys.engine", {"days": ceili(float(left) / with_men), "gold": int(repo.bal("siege_engine_gold"))})


static func __ladders_buy(repo: DataRepository, state: GameState, rec: Siege, with_men: int) -> Dictionary:
	if not TownWalls.is_fortified(repo, state, rec.town):
		return Msg.make("siege.buys.no_walls")
	if SiegeTactics.ladders_ready(repo, state, rec):
		return Msg.make("siege.buys.ladders_ready")
	if with_men <= 0:
		return Msg.make("siege.buys.nothing")
	return Msg.make("siege.buys.ladders", {"days": SiegeTactics.ladders_days(repo, state, rec, with_men)})


## The order that divides the men as `alloc` says.
static func plan_quote(repo: DataRepository, state: GameState, town: String, alloc: Dictionary) -> Quote:
	return __quote(repo, state, town, "SIEGE_PLAN", {"town": town, "alloc": alloc})


static func storm_quote(repo: DataRepository, state: GameState, town: String) -> Quote:
	return __quote(repo, state, town, "SIEGE_ASSAULT", {"town": town})


static func __quote(repo: DataRepository, state: GameState, town: String, action: String, params: Dictionary) -> Quote:
	var quote := Quote.new()
	quote.requests.append(ActionRequest.make(action, params))
	quote.reason = ActionSystem.new(repo).validate(quote.requests[0], state)
	quote.filing_gold = int(OrderCost.gold_of(repo, action))
	var lead := SiegeOrders.commander(repo, state, town)
	if lead != "":
		quote.courier_gold = ActionValidators.fee_for(repo, state, lead)
		quote.local = KingSystem.can_command(repo, state, lead)
	return quote


## Lifting the siege of `town`: every task that has units before it or on the road to it is called off.
static func lift_quote(repo: DataRepository, state: GameState, town: String) -> Quote:
	var quote := Quote.new()
	quote.local = true
	var actions := ActionSystem.new(repo)
	for task in ArmySieges.tasks_at(state, town):
		var request := ActionRequest.make("ARMY_TASK_CANCEL", {"request_id": "lift:%s:%d" % [task.id, task.newest()], "task_id": task.id})
		quote.requests.append(request)
		if Msg.is_ok(quote.reason):
			quote.reason = actions.validate(request, state)
		quote.filing_gold += int(OrderCost.gold_of(repo, "ARMY_TASK_CANCEL"))
		var units := task.live_units()
		quote.courier_gold += ArmyTasks.courier_fees(repo, state, units)
		quote.local = quote.local and units.all(func(unit: String) -> bool: return KingSystem.can_command(repo, state, unit))
	if quote.requests.is_empty():
		quote.reason = Msg.make("order.refused.siege_none", {"town": town})
	return quote
