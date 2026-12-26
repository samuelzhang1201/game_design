class_name IdleRegiments
extends RefCounted
## The regiments whose pay the crown could save (ECONOMY_SYSTEM.md §8): they stand in the realm, the
## crown pays them as men in the field (ArmyPay), and no enemy is near. The marshal's letter on missed
## pay names the dearest (RegimentLetters.pay_missed) and offers the orders that send them home.


## Every one of them, the dearest first.
static func of(repo: DataRepository, state: GameState) -> Array[ArmyPay.Upkeep]:
	var out: Array[ArmyPay.Upkeep] = []
	var pay := ArmyPay.month_of_each(repo, state)
	for code: String in pay:
		var saved := pay[code].here - pay[code].at_home
		if saved > 0 and __is_free(repo, state, code):
			out.append(pay[code])
	out.sort_custom(func(a: ArmyPay.Upkeep, b: ArmyPay.Upkeep) -> bool:
		return a.here - a.at_home > b.here - b.at_home if a.here - a.at_home != b.here - b.at_home else a.code < b.code)
	return out


## The orders that send the dearest home as they stand now, unchecked (MissiveBoard.orders_of checks
## them): a house's men by the crown's leave, the crown's own by a march.
static func offers(repo: DataRepository, state: GameState) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	for idle in of(repo, state).slice(0, int(repo.bal("pay_letter_regiments"))):
		var label := Msg.make("letter.order.send_home", {"regiment": idle.code})
		var house := HouseMen.house_of(repo, state, idle.code)
		if house != MapManors.crown(state):
			out.append(OrderOffer.make("HOUSE_SEND_HOME", {"house": house, "regiments": [idle.code]}, label))
			continue
		var town := __crown_town_for(repo, state, idle.code)
		if town != "":
			var at := MapManors.burg_px(repo, town)
			out.append(OrderOffer.make("ARMY_MARCH", {"regiment": idle.code, "x": at.x, "y": at.y}, label))
	return out


## Whether it could go home today: no battle, siege or order of march holds it, it stands in the realm,
## and no enemy with men under arms is within pay_letter_foe_km.
static func __is_free(repo: DataRepository, state: GameState, code: String) -> bool:
	if Units.is_naval(repo, code, state) or HouseLevies.engaged(repo, state, code) \
			or not WarRoom.pennant_of(repo, state, code).is_empty():
		return false
	var province := Units.province_of_code(repo, state, code)
	if province == "" or not MapOwnership.province_is_players(repo, state, province):
		return false
	var at := Units.at_m(repo, state, code)
	var near := int(repo.bal("pay_letter_foe_km")) * 1000
	return not state.foes.keys().any(func(foe: String) -> bool:
		return ArmySystem.living_count(repo, state, foe) > 0 and MapCoords.dist2(at, Units.at_m(repo, state, foe)) <= near * near)


## Where one of the crown's own is at home: the town it camps by when that is the crown's land, else the
## nearest town that is; "" for none.
static func __crown_town_for(repo: DataRepository, state: GameState, code: String) -> String:
	var own := HouseLevies.home_town(repo, state, code)
	if own != "" and __is_crowns(repo, state, own):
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
