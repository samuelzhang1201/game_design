extends SceneTree
## The king's own siege of an enemy town, played by orders alone from the spy to the fall, to weigh how
## long a siege lasts, how long an army can sit before a town and how often the enemy relieves it (#1336):
##   Godot --headless --path . -s tools/balance/siege_trial.gd [-- --seeds 1,2,3 --from 110
##       --plans hunger,ladders,guns,mixed --works walls --army 6 --odds 50 --days 40 --king rides|stays
##       --set key=value,key=value --relief main=3000,raider=1500 --trace --twin 20]
##
## The realm lives to the day `--from` with no order but the cheapest answer to each event, once a seed;
## every plan starts from that day. Then the king sends a spy to the nearest enemy town of `--works`, and
## another when none has written; orders the `--army` strongest of his own regiments to besiege it, and rides with
## the first of them; takes what his marshal's letters on supply offer; divides the men as the plan says
## (PLANS) as soon as the siege opens and again when a tenth of them has come or gone; and orders the storm
## when the town can be stormed and his commander gives him `--odds` in a hundred. Every order goes through
## the kernel's queue, is paid and rides with its courier.
##
## A line a siege, its days counted from its opening: how it ended (`taken`, `yielded`, `lifted`, `open` when
## `--days` are over, `never opened`), when the ladders were ready, the walls breached and the town first
## hungry, the storms and those thrown back, the men and their dead, the least days of food the besiegers
## had and the days a regiment of theirs had none, the first day a host came to relieve the town and the
## battles that came of it. A line a plan sums them. `--trace` adds a line a day. `--twin D` plays each siege
## twice, the second time through a save on its day D, and tells whether both end alike.
## `--set` changes a value of a balance.csv and `--relief` a doctrine's relief_bonus, for this run only.

const Policies := preload("res://tools/balance/chapter0_policies.gd")

## What each plan puts the men to, per mille; once the ladders are ready, their makers join the blockade.
const PLANS: Dictionary[String, Dictionary] = {
	"hunger": {"blockade": 1000},
	"ladders": {"blockade": 500, "ladders": 500},
	"guns": {"blockade": 400, "bombard": 200, "engines": 400},
	"mixed": {"blockade": 400, "bombard": 100, "ladders": 250, "engines": 250},
}
const SPY_DAYS := 45      ## how long he waits for a spy's letter
const ROAD_DAYS := 60     ## how long the army may take to the town
const NEVER := -1

var __repo: DataRepository
var __king: Policies
var __town := ""
var __codes: Array = []
var __planned: Dictionary = {}   ## the division last ordered
var __out: Dictionary = {}
var __code := 1   ## what the program ends with; a script error on the way leaves it at 1


## _initialize has played everything or broken off: either way the program ends here.
func _process(_delta: float) -> bool:
	quit(__code)
	return true


func _initialize() -> void:
	__repo = DataRepository.load_all("res://data")
	if __repo == null:
		push_error("siege_trial: %s" % DataRepository.last_error)
		return
	var plans := __arg("--plans", ",".join(PLANS.keys())).split(",", false)
	if not __tune() or not Array(plans).all(func(plan: String) -> bool: return PLANS.has(plan)):
		printerr("siege_trial: no such value, doctrine or plan")
		__code = 2
		return
	var rows := {}
	for plan in plans:
		rows[plan] = []
	var broken := false
	for seed_text in __arg("--seeds", "1,2,3").split(",", false):
		var save := __before(int(seed_text))
		if save.is_empty():
			return
		for plan in plans:
			var row := __play(save, plan, NEVER)
			print("%s seed %s: %s" % [plan, seed_text, __told(row)])
			(rows[plan] as Array).append(row)
			broken = broken or row["error"] != ""
			var cut := int(__arg("--twin", str(NEVER)))
			if cut != NEVER:
				var alike: bool = __play(save, plan, cut)["state"] == row["state"]
				print("  through a save on day %d: %s" % [cut, "alike" if alike else "ANOTHER END"])
				broken = broken or not alike
	for plan in plans:
		print("== %s: %s" % [plan, __summed(rows[plan])])
	__code = 1 if broken else 0


func __arg(name: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else fallback


## `--set` and `--relief` written into this run's data; false for a name that is none.
func __tune() -> bool:
	for pair in __arg("--set", "").split(",", false):
		if not __repo.balance.has(pair.get_slice("=", 0)):
			return false
		__repo.balance[pair.get_slice("=", 0)] = float(pair.get_slice("=", 1))
	for pair in __arg("--relief", "").split(",", false):
		if not __repo.ai_doctrines.has(pair.get_slice("=", 0)):
			return false
		__repo.ai_doctrines[pair.get_slice("=", 0)].relief_bonus = int(pair.get_slice("=", 1))
	return true


# ---- the reign ---------------------------------------------------------

func __state() -> GameState:
	return __king.state()


## The realm of `seed_value` on the day `--from`, as a save; {} when a day stopped.
func __before(seed_value: int) -> Dictionary:
	__king = Policies.new(__repo)
	__king.start(seed_value)
	__king.run(&"next_tick")   # the opening month, as GameRoot opens it
	while __state().absolute_day() < int(__arg("--from", "110")):
		if __day() != "":
			return {}
	return __state().to_dict()


## One day, the events answered first; "" or why it stopped.
func __day() -> String:
	__king.answer_council("cheapest")
	var day := __king.play_day()
	if day.status == Progress.COMPLETE:
		return ""
	push_error("siege_trial: stopped on day %d: %s" % [__state().absolute_day(), day.error])
	return "stopped"


func __adopt(save: Dictionary) -> void:
	__king = Policies.new(__repo)
	__king.kernel = Kernel.new(__repo)
	__king.run(&"adopt_state", [GameState.from_dict(save)])


## Gives an order; false when it is refused, which `refused` counts by its reason.
func __order(request: ActionRequest) -> bool:
	var done: OrderOutcome = __king.run(&"try_execute", [request])
	if not done.ok:
		var why := "%s %s" % [request.action_code, Msg.key_of(done.error)]
		__out["refused"][why] = int(__out["refused"].get(why, 0)) + 1
	return done.ok


# ---- one siege ---------------------------------------------------------

## The siege of `plan` from `save`; read from a save again on its day `cut` unless that is NEVER.
func __play(save: Dictionary, plan: String, cut: int) -> Dictionary:
	__out = {"end": "never opened", "town": "", "learnt": NEVER, "road": NEVER, "days": 0, "ladders": NEVER, "breached": NEVER,
		"starving": NEVER, "storms": 0, "repulsed": 0, "men": 0, "dead": 0, "food": NEVER, "unfed": 0, "relief": NEVER, "relief_by": "",
		"fights": 0, "refused": {}, "error": "", "state": ""}
	__planned = {}
	__codes = []
	__adopt(save)
	if __learn_of_a_town():
		__march_and_sit(plan, cut)
	__out["dead"] = __men_dead()
	__out["state"] = SaveLoad.state_hash(__state())
	return __out


## A spy to the nearest enemy town of the wanted works, and another when he is lost, until the crown knows it.
func __learn_of_a_town() -> bool:
	__town = __nearest_town()
	__out["town"] = __town
	if __town == "":
		__out["end"] = "no such town"
		return false
	var at := MapCoords.metres_to_pack(__repo, MapManors.town_point_m(__repo, __town))
	for waited in SPY_DAYS:
		if ArmyTasks.known_town(__repo, __state(), __town):
			__out["learnt"] = waited
			return true
		if not __state().couriers.any(func(rider: Courier) -> bool: return rider.kind == CourierKind.SPY):
			__order(ActionRequest.make("SPY_SEND", {"x": at.x, "y": at.y}))
		__out["error"] = __day()
		if __out["error"] != "":
			return false
	__out["end"] = "no word of the town"
	return false


func __nearest_town() -> String:
	var wanted := __arg("--works", "walls")
	var player := __repo.resolve_realm("player_realm")
	var from := Vector2(__state().king_state.x_m, __state().king_state.y_m)
	var best := ""
	var least := INF
	var towns := __repo.burgs.keys()
	towns.sort()
	for town: String in towns:
		if TownWalls.works_of(__repo, __state(), town) != wanted or not ArmySieges.can_besiege(__repo, __state(), player, town):
			continue
		var far := from.distance_to(Vector2(MapManors.town_point_m(__repo, town)))
		if far < least:
			least = far
			best = town
	return best


func __march_and_sit(plan: String, cut: int) -> void:
	__codes = __strongest(int(__arg("--army", "6")))
	__out["men"] = __fit()
	if __codes.is_empty() or not __order(ArmySieges.order_for(__repo, __state(), __codes, __town)):
		__out["end"] = "no army"
		return
	for day in ROAD_DAYS:
		if SiegeOrders.of(__repo, __state(), __town) != null or not __goes_on():
			break
		__out["road"] = day + 1
	var last := int(__arg("--days", "40"))
	while SiegeOrders.of(__repo, __state(), __town) != null:
		__out["end"] = "open"
		__out["days"] += 1
		if int(__out["days"]) > last:
			__out["days"] = last
			return
		if int(__out["days"]) == cut:
			__adopt(JSON.parse_string(JSON.stringify(__state().to_dict())))
		__divide(plan)
		__storm()
		if not __goes_on():
			return


## The strongest of the king's own regiments that can march, by their power in attack.
func __strongest(most: int) -> Array:
	var state := __state()
	var free := state.regiments.keys().filter(func(code: String) -> bool:
		return HouseMen.is_kings(__repo, state, code) and Regiment.militia_town_of(state, code) == "" \
			and not Units.is_naval(__repo, code, state) and Units.can_fight(__repo, state, code) and Battle.of(state, code) == null)
	var ranked := free.map(func(code: String) -> Array: return [-ArmyPower.power(__repo, state, code, "attack"), code])
	ranked.sort()
	return ranked.slice(0, most).map(func(row: Array) -> String: return row[1])


## A day of the war: the marshal's offers taken, the day played and what came of it written down; false when
## it stopped or the siege is over.
func __goes_on() -> bool:
	__feed()
	__ride()
	var fought := __state().battle_records.size()
	__out["error"] = __day()
	if __out["error"] != "":
		return false
	return __look(__state().battle_records.values().slice(fought))


## The king joins the first of the army that is out of its town, unless he stays at home.
func __ride() -> void:
	if __arg("--king", "rides") != "rides" or __state().king_state.follow_code in __codes:
		return
	for code: String in __codes:
		var ride := ActionRequest.make("KING_FOLLOW", {"regiment": code})
		if Msg.is_ok(__king.kernel.engine.actions.validate(ride, __state())):
			__order(ride)
			return


## What the marshal's letters of the last day offer for the army's supply.
func __feed() -> void:
	var state := __state()
	for letter: Missive in state.missives:
		if letter.supply == null or letter.day < state.absolute_day() - 1:
			continue
		for offer in MissiveBoard.orders_of(__repo, state, letter):
			if Msg.is_ok(offer.error) and String(offer.request.params.get("regiment", "")) in __codes:
				__order(offer.request)


## The men divided as `plan` says, when a tenth of them has come or gone, or the ladders are ready, since the last.
func __divide(plan: String) -> void:
	var state := __state()
	var rec := SiegeOrders.of(__repo, state, __town)
	var men := SiegeTactics.pool(__repo, state, Siege.of_town(state, __town))
	var shares := PLANS[plan].duplicate()
	if shares.has("ladders") and SiegeTactics.ladders_ready(__repo, state, rec):
		shares["blockade"] += shares["ladders"]
		shares.erase("ladders")
	var before: int = __planned.values().reduce(func(sum: int, n: int) -> int: return sum + n, 0)
	if shares.keys() == __planned.keys() and absi(men - before) * 10 <= before or men <= 0:
		return
	var alloc := TownStores.apportion(men, shares)
	if __order(ActionRequest.make("SIEGE_PLAN", {"town": __town, "alloc": alloc})):
		__planned = {}
		for tactic: String in shares:   # in the shares' order, which `keys()` above compares
			__planned[tactic] = int(alloc[tactic])


## The storm ordered, when it can be and the commander's odds are good enough; none on its way already.
func __storm() -> void:
	var state := __state()
	if not Msg.is_ok(SiegeOrders.assault_refusal(__repo, state, __town)) \
			or SiegeStorm.known_odds(__repo, state, Siege.of_town(state, __town)) < int(__arg("--odds", "50")) * 10:
		return
	for rider in state.couriers:
		if rider.orders.any(func(order: CourierOrder) -> bool: return order is CourierOrder.Assault):
			return
	if __order(ActionRequest.make("SIEGE_ASSAULT", {"town": __town})):
		__out["storms"] += 1


# ---- what is measured --------------------------------------------------

## The day's news of the siege; false once it is over.
func __look(fights: Array) -> bool:
	var state := __state()
	var today := int(__out["days"])
	for event: Dictionary in __king.kernel.engine.day_siege:
		if event.get("town", "") != __town:
			continue
		match String(event.get("kind", "")):
			"siege_ours_ladders", "siege_ours_breached", "siege_ours_starving":
				var what := String(event["kind"]).trim_prefix("siege_ours_")
				if int(__out[what]) == NEVER:
					__out[what] = today
			"siege_ours_repulsed":
				__out["repulsed"] += 1
			"siege_ours_taken":
				__out["end"] = "yielded" if event.has("yielded") else "taken"
				return false
			"siege_ours_lifted":
				__out["end"] = "lifted (%s)" % event["why"]
				return false
	for record: BattleRecord in fights:
		if record.town != __town and record.rounds > 0 and record.participants.any(func(unit: BattleRecord.Participant) -> bool: return unit.code in __codes):
			__out["fights"] += 1
	if int(__out["relief"]) == NEVER:
		for host: String in state.ai_hosts:
			var mind := state.ai_hosts[host]
			if mind.target_kind == HostMind.KIND_RELIEF and mind.target_id == __town and mind.mode in HostMind.TARGETING:
				__out["relief"] = today
				__out["relief_by"] = HostMind.role_of(__repo, state, host)
	if today > 0:
		__count_food()
	if "--trace" in OS.get_cmdline_user_args():
		__trace()
	return true


## The least days of food a besieging regiment has, and the days on which one has none.
func __count_food() -> void:
	var state := __state()
	var least := NEVER
	for code: String in __codes:
		if not state.regiments.has(code) or ArmySystem.fit_count(__repo, state, code) <= 0:
			continue
		var days := ArmyStores.days_in_hand(state.regiments[code].supplies, ArmyStores.supply_use(__repo, Units.row(__repo, code, state), state))
		least = days if least == NEVER else mini(least, days)
	if least == NEVER:
		return
	__out["food"] = least if int(__out["food"]) == NEVER else mini(int(__out["food"]), least)
	__out["unfed"] += 1 if least == 0 else 0


func __fit() -> int:
	return __codes.reduce(func(sum: int, code: String) -> int:
		return sum + (ArmySystem.fit_count(__repo, __state(), code) if __state().regiments.has(code) else 0), 0)


## The king's dead in the battles his besiegers fought.
func __men_dead() -> int:
	var dead := 0
	for record: BattleRecord in __state().battle_records.values():
		for unit in record.participants:
			if unit.code in __codes:
				dead += record.personnel.side(unit.side).dead
				break
	return dead


func __trace() -> void:
	var state := __state()
	var rec := SiegeOrders.of(__repo, state, __town)
	var lines := ", ".join(__codes.filter(func(code: String) -> bool: return state.regiments.has(code)).map(func(code: String) -> String:
		var far := Vector2(state.regiments[code].at() - MapManors.town_point_m(__repo, __town)).length()
		return "%s %d km %s" % [state.regiments[code].order, roundi(far / 1000.0), SupplyLines.state_of(state, code)]))
	if rec == null:
		print("  day %d on the road, %d men, %s" % [state.absolute_day(), __fit(), lines])
		return
	print("  day %d of the siege: %d men, ways %d of %d shut, stores %d, walls %d, ladders %d%%, engines %d, food for %d days, %s" % [
		int(__out["days"]), SiegeTactics.pool(__repo, state, Siege.of_town(state, __town)), rec.closed_ways(), rec.entries.size(),
		rec.stores, rec.integrity, SiegeTactics.ladders_percent(__repo, state, rec), rec.engines_built, int(__out["food"]), lines])


func __told(row: Dictionary) -> String:
	return "%s after %d days (%s), word of it after %d, road %d, ladders %d, breach %d, hungry %d, storms %d (%d thrown back), men %d, dead %d, least food %d days, unfed on %d, relief %d %s, battles in the field %d, refused %s" % [
		row["end"], row["days"], row["town"], row["learnt"], row["road"], row["ladders"], row["breached"], row["starving"], row["storms"],
		row["repulsed"], row["men"], row["dead"], row["food"], row["unfed"], row["relief"], row["relief_by"], row["fights"], row["refused"]]


func __summed(rows: Array) -> String:
	var won := rows.filter(func(row: Dictionary) -> bool: return row["end"] in ["taken", "yielded"])
	var opened := rows.filter(func(row: Dictionary) -> bool: return int(row["days"]) > 0)
	var days: int = won.reduce(func(sum: int, row: Dictionary) -> int: return sum + int(row["days"]), 0)
	return "%d of %d opened, %d won in %.1f days, %d relieved, %d with a day unfed" % [opened.size(), rows.size(), won.size(),
		float(days) / maxi(1, won.size()), rows.filter(func(row: Dictionary) -> bool: return int(row["relief"]) != NEVER).size(),
		rows.filter(func(row: Dictionary) -> bool: return int(row["unfed"]) > 0).size()]
