class_name IdleRegiments
extends RefCounted
## The regiments whose pay the crown could save (ECONOMY_SYSTEM.md §8): they stand in the realm, the
## crown pays them as men in the field (ArmyPay), and no enemy is near. The marshal's letter on missed
## pay names the dearest (RegimentLetters.pay_missed) and offers the orders that send them all home.

## The order that sends the crown's own among them home, all at once. It has no parameters.
const CROWN_HOME := "CROWN_SEND_HOME"


## Every one of them, the dearest first.
static func of(repo: DataRepository, state: GameState) -> Array[ArmyPay.Upkeep]:
	var out: Array[ArmyPay.Upkeep] = []
	var pay := ArmyPay.month_of_each(repo, state)
	for code: String in pay:
		var saved := pay[code].here - pay[code].at_home
		if saved > 0 and __is_free(repo, state, code) and __home_of(repo, state, code) != "":
			out.append(pay[code])
	out.sort_custom(func(a: ArmyPay.Upkeep, b: ArmyPay.Upkeep) -> bool:
		return a.here - a.at_home > b.here - b.at_home if a.here - a.at_home != b.here - b.at_home else a.code < b.code)
	return out


## The orders that send them home as they stand now, unchecked (MissiveBoard.orders_of checks them):
## one for the crown's own, one for the men of each house, in the order of their dearest.
static func offers(repo: DataRepository, state: GameState) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	var of_house := {}   # family -> the codes of its men
	for idle in of(repo, state):
		(of_house.get_or_add(HouseMen.house_of(repo, state, idle.code), []) as Array).append(idle.code)
	for family: String in of_house:
		if family == MapManors.crown(state):
			out.append(OrderOffer.make(CROWN_HOME, {}, Msg.make("letter.order.crown_home")))
		else:
			out.append(OrderOffer.make("HOUSE_SEND_HOME", {"house": family, "regiments": of_house[family]},
				Msg.make("letter.order.house_home", {"house": family})))
	return out


## Why the crown's men cannot be sent home now, or Msg.ok(): none of them stands idle.
static func crown_refusal(repo: DataRepository, state: GameState) -> Dictionary:
	return Msg.ok() if not __crowns(repo, state).is_empty() else Msg.make("order.refused.none_idle")


## CROWN_SEND_HOME: each of the crown's own marches to the crown's land by itself, as a house's men do.
## Returns the codes sent.
static func send_crown_home(repo: DataRepository, state: GameState) -> Array[String]:
	var sent := __crowns(repo, state)
	for code in sent:
		HouseLevies.walk_home(repo, state, code, __home_of(repo, state, code), Msg.make("army.task.sent_to_quarters"))
	return sent


static func __crowns(repo: DataRepository, state: GameState) -> Array[String]:
	var out: Array[String] = []
	for idle in of(repo, state):
		if HouseMen.house_of(repo, state, idle.code) == MapManors.crown(state):
			out.append(idle.code)
	return out


## Whether it could go home today: no battle, siege, order to besiege, march or courier with a march holds it, it stands in
## the realm, and no enemy with men under arms is within pay_letter_foe_km.
static func __is_free(repo: DataRepository, state: GameState, code: String) -> bool:
	if Units.is_naval(repo, code, state) or HouseLevies.engaged(repo, state, code) or __is_marching(state, code) \
			or ArmyTasks.besieging(state, code) != "":
		return false
	var province := Units.province_of_code(repo, state, code)
	if province == "" or not MapOwnership.province_is_players(repo, state, province):
		return false
	var at := Units.at_m(repo, state, code)
	var near := int(repo.bal("pay_letter_foe_km")) * 1000
	return not state.foes.keys().any(func(foe: String) -> bool:
		return ArmySystem.living_count(repo, state, foe) > 0 and MapCoords.dist2(at, Units.at_m(repo, state, foe)) <= near * near)


static func __is_marching(state: GameState, code: String) -> bool:
	var regiment := Regiment.of(state, code)
	return regiment.order == ArmySystem.ORDER_MARCH or state.couriers.any(func(c: Courier) -> bool:
		return c.target == code and c.id >= regiment.order_given() \
			and c.orders.any(func(o: CourierOrder) -> bool: return o is CourierOrder.March))


## The town it goes home to, "" for none: a house's its own (HouseLevies.home_town); the crown's the town
## it camps by when that is the crown's land, else the nearest town that is.
static func __home_of(repo: DataRepository, state: GameState, code: String) -> String:
	var own := HouseLevies.home_town(repo, state, code)
	if HouseMen.house_of(repo, state, code) != MapManors.crown(state) or own != "" and __is_crowns(repo, state, own):
		return own
	var from := MapCoords.metres_to_pack(repo, Units.at_m(repo, state, code))
	var best := ""
	for town: String in TownStores.realm_towns(repo, state):
		if __is_crowns(repo, state, town) and (best == "" \
				or from.distance_to(MapManors.burg_px(repo, town)) < from.distance_to(MapManors.burg_px(repo, best))):
			best = town
	return best


static func __is_crowns(repo: DataRepository, state: GameState, town: String) -> bool:
	return MapManors.controller_of(repo, state, repo.province_of_burg(town)) == MapManors.crown(state)
