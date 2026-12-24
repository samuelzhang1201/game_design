class_name HouseLevies
extends RefCounted
## Whose a regiment of the player's realm is (docs/design/ECONOMY_SYSTEM.md
## §5.1, §5.4), stored on its record in GameState.regiments: `house` (a
## family; the crown's is MapManors.crown), `free_days` (its free days left
## this year), `service: {from_day, warned?}` while summoned (`warned`: the
## marshal's free-days letter counted it), `going_home` while it marches home,
## `cut_off` (HouseWayHome) while an enemy shuts its way home,
## and `crown_raised` on a regiment the crown recruited.
##
## Pinned to the crown for good (__pinned): a militia, the royal household,
## the royal train, a fleet and a regiment the crown recruited. Every other
## regiment follows the province it was raised from: it is its controller's.

## Where a regiment's record keeps the newest order that reached it: of its
## place (a march, a halt, a town's seat) and of how it fights.
const PLACE_MARKS := ["order_id", "stance_order_id"]

## The house a regiment belongs to: the one stored on its record, else the one
## it would be given (__house_for).
static func house_of(repo: DataRepository, state: GameState, code: String) -> String:
	var entry: Regiment = state.regiments.get(code)
	if entry != null and entry.service_read().holds("house"):
		return entry.service_read().house
	return __house_for(repo, state, code)

## Whether the regiment takes the king's orders: the crown's own, or serving
## from its service's first day and not marching home.
static func is_kings(repo: DataRepository, state: GameState, code: String) -> bool:
	if house_of(repo, state, code) == MapManors.crown(state):
		return true
	var entry: Regiment = state.regiments.get(code)
	if entry == null or not entry.service_read().holds("service") or entry.service_read().going_home:
		return false
	return state.absolute_day() >= int(entry.service_read().service["from_day"])

## Whether the regiment still defends its house's land by itself (§5.2): it
## does not serve, or it was summoned and no order of the king's on its place,
## its fighting or an area task has reached it since (HouseSummons takes the
## marks of an earlier service off it). An order on its supplies leaves it so.
static func on_its_own(state: GameState, code: String) -> bool:
	var entry: Regiment = state.regiments[code]
	var service := entry.service_read()
	if not service.holds("service"):
		return true
	return not service.going_home \
		and not PLACE_MARKS.any(func(mark: String) -> bool: return entry.holds(mark)) \
		and not ArmyTasks.reached_since(state, code, int(service.service["from_day"]))

## Why the king may not give `req` (§5.2, §5.4): the refusal for the first
## regiment it names (`regiment`, or each of `unit_codes`) that is his realm's
## but not his: at home, summoned but not yet come, or marching home. A foe's
## or another realm's regiment passes here and meets the order's own refusal.
## KING_FOLLOW passes: the king rides with the regiment, it takes no order.
static func order_refusal(repo: DataRepository, state: GameState, req: ActionRequest) -> Dictionary:
	if req.action_code == "KING_FOLLOW":
		return Msg.ok()
	var codes: Array = [req.params.get("regiment", "")]
	var units: Variant = req.params.get("unit_codes", [])
	if units is Array:
		codes.append_array(units)
	for c: Variant in codes:
		var code := str(c)
		if not state.regiments.has(code) or ArmySystem.is_foe(state, code) \
				or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm") \
				or is_kings(repo, state, code):
			continue
		var service := (state.regiments[code] as Regiment).service_read()
		var family := house_of(repo, state, code)
		if service.going_home:
			return Msg.make("order.refused.going_home", {"regiment": code, "house": family})
		if service.holds("service"):
			return Msg.make("order.refused.house_regiment_late", {"regiment": code, "house": family,
				"day": Calendar.date_of_day(int(service.service["from_day"]))})
		return Msg.make("order.refused.house_regiment", {"regiment": code, "house": family})
	return Msg.ok()

## Whether the regiment may not leave where it fights: it is in a battle, or
## defends a town under siege (ECONOMY_SYSTEM.md §5.4).
static func engaged(repo: DataRepository, state: GameState, code: String) -> bool:
	if not BattleSystem.battle_of(state, code).is_empty():
		return true
	var town := ArmyGround.garrison_town(repo, state, code)
	return town != "" and SiegeSystem.besieged(repo, state, town)

## The town a house's regiment goes home to: its row's camp_town, else the
## town of the province it was raised from.
static func home_town(repo: DataRepository, state: GameState, code: String) -> String:
	var r := Units.row(repo, code, state)
	var town := String(r.get("camp_town", ""))
	if town == "":
		town = String((repo.provinces.get(String(r.get("province_code", "")), {}) as Dictionary).get("capital_burg", ""))
	return town

## The day of the house regiments (ECONOMY_SYSTEM.md §5.4), after ArmyPay's
## day, so the day a regiment spends its last free day is still its house's.
## On the first day of spring every regiment not serving gets house_free_days.
## A regiment going home stops serving once it no longer marches and is not
## engaged: in its home town, or wherever its march home ended (halted on the
## road, or no known home town to march to); when a spring began since it was
## summoned it gets its free days then. A serving regiment that has come spends a free day.
## Then the marshal warns of each house's free days running out (__warn_free_days), and the king
## hears of the regiments cut off from home (HouseWayHome).
static func step_day(repo: DataRepository, state: GameState) -> void:
	var today := state.absolute_day()
	var spring := today - (today - 1) % Calendar.DAYS_PER_YEAR
	var free := int(repo.bal("house_free_days"))
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var service := (state.regiments[code] as Regiment).service_read()
		if not service.holds("service"):
			if today == spring:
				Regiment.edit_of(state, code).service_part().free_days = free   # HOLD? free_days
			continue
		if service.going_home:
			if (state.regiments[code] as Regiment).order != ArmySystem.ORDER_MARCH and not engaged(repo, state, code):
				var home := Regiment.edit_of(state, code).service_part()
				if int(home.service["from_day"]) < spring:
					home.free_days = free   # HOLD? free_days
				home.clear("service")
				home.clear("going_home")
			continue
		if today >= int(service.service["from_day"]) and service.free_days > 0 \
				and not (state.regiments[code] as Regiment).tie_read().captured:
			Regiment.edit_of(state, code).service_part().free_days -= 1   # HOLD? free_days (reaches 0)
	__warn_free_days(repo, state)
	HouseWayHome.step_day(repo, state)

## The marshal's letter (MissiveWriter.free_days_ending) on a house's regiments
## that serve and have come, a summons's or a crown's column that passed into
## the house's service: when the fewest free days left of those no letter has
## counted reach house_free_days_warn. It counts them all (`warned` on their
## service), so men who came together are written of once.
static func __warn_free_days(repo: DataRepository, state: GameState) -> void:
	var today := state.absolute_day()
	var warn := int(repo.bal("house_free_days_warn"))
	var families: Array = state.houses.keys()
	families.sort()
	for family: String in families:
		var came: Array = serving(repo, state, family).filter(func(c: String) -> bool:
			return today >= int((state.regiments[c] as Regiment).service_read().service["from_day"]))
		var fewest := warn + 1
		for c: String in came:
			var service := (state.regiments[c] as Regiment).service_read()
			if not bool(service.service.get("warned", false)):
				fewest = mini(fewest, service.free_days)
		if fewest > warn:
			continue
		for c: String in came:
			Regiment.edit_of(state, c).service_part().service["warned"] = true
		MissiveLog.add(repo, state, MissiveWriter.free_days_ending(repo, state, family, fewest, came.size()))

## The king sends regiments of `family` home (ECONOMY_SYSTEM.md §5.4): each
## of `codes` that serves and is not engaged. One summoned but not yet come
## stops serving where it is; one that has come drops its area task, its
## battle task and its supply line, carries the default days' load again and
## marches to its home town going home, where step_day ends its service. Its
## newest-order marks (order_id, stance_order_id, carry_order_id) pass every
## courier sent so far, so an order still riding to it is set aside. With `early_ok` the
## house remembers house_memory_sent_early once per summons (the `sent_early`
## mark on its record), when any sent had come and still had free days; with
## no summons on record there is none. Returns the codes sent, in their order.
static func send_home(repo: DataRepository, state: GameState, family: String, codes: Array, early_ok: bool) -> Array:
	var sent: Array = []
	var early := false
	for code: String in codes:
		var seen: Regiment = state.regiments.get(code)
		if seen == null or not seen.service_read().holds("service") or seen.service_read().going_home \
				or engaged(repo, state, code):
			continue
		sent.append(code)
		if state.absolute_day() < int(seen.service_read().service["from_day"]):
			Regiment.edit_of(state, code).service_part().clear("service")
			continue
		early = early or seen.service_read().free_days > 0
		var why := Msg.make("army.task.sent_home", {"house": family})
		ArmyTasks.release(state, code, why)
		BattleTaskSystem.clear(state, code, why)
		SupplyLines.retire(state, code)
		var entry := Regiment.edit_of(state, code)
		entry.carry_days = int(repo.bal("army_carry_default_days"))
		var mark := state.next_courier_id + 1   # PLACE_MARKS and the carry mark
		entry.set_order_id(mark)
		entry.set_stance_order_id(mark)
		entry.set_carry_order_id(mark)
		var town := home_town(repo, state, code)
		if repo.burgs.has(town):
			ArmyRoute.set_march(repo, state, code, SupplyLines.burg_px(repo, town))
		Regiment.edit_of(state, code).service_part().going_home = true
	var rec: Dictionary = (state.houses.get(family, {}) as Dictionary).get("summons", {})
	if early_ok and early and not rec.is_empty() and not bool(rec.get("sent_early", false)):
		rec["sent_early"] = true
		HouseContract.remember(repo, state, family, int(repo.bal("house_memory_sent_early")),
			Msg.make("house.reason.sent_early"))
	return sent

## The month's end, after ArmyPay's: each house with a serving regiment that
## has come and has no free days left remembers house_memory_kept_late once,
## and each with a regiment the crown owes pay (owed_months > 0)
## house_memory_unpaid once.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	var late: Dictionary = {}
	var unpaid: Dictionary = {}
	for code: String in state.regiments:
		var service := (state.regiments[code] as Regiment).service_read()
		var family := service.house
		if is_kings(repo, state, code) and service.holds("service") and service.free_days <= 0:
			late[family] = true
		if service.owed_months > 0:
			unpaid[family] = true
	var houses := HouseContract.houses(repo, state)
	HouseContract.ensure(repo, state)
	for family: String in houses:
		if late.has(family):
			HouseContract.remember(repo, state, family, int(repo.bal("house_memory_kept_late")),
				Msg.make("house.reason.kept_late"))
		if unpaid.has(family):
			HouseContract.remember(repo, state, family, int(repo.bal("house_memory_unpaid")),
				Msg.make("house.reason.unpaid"))

## The regiments of `family` serving now and not going home, summoned and
## not yet come included, in regiments_of's order.
static func serving(repo: DataRepository, state: GameState, family: String) -> Array:
	return regiments_of(repo, state, family).filter(func(c: String) -> bool:
		var service := (state.regiments[c] as Regiment).service_read()
		return service.holds("service") and not service.going_home)

## The living, uncaptured land regiments of `family`, in ArmySystem.ordered order.
static func regiments_of(repo: DataRepository, state: GameState, family: String) -> Array:
	var out: Array = []
	for code: String in state.regiments:
		var entry: Regiment = state.regiments[code]
		if house_of(repo, state, code) == family and not entry.tie_read().captured \
				and String(Units.row(repo, code, state).get("is_naval", "0")) != "1" \
				and ArmySystem.living_count(repo, state, code) > 0:
			out.append(code)
	return ArmySystem.ordered(repo, state, out)

## Gives every regiment without a house its house and its free days. A house's
## regiment in the field (__serve_if_in_field) starts serving today: an old save's
## regiments already in the field count as summoned that day.
static func ensure(repo: DataRepository, state: GameState) -> void:
	var codes: Array = state.regiments.keys()
	codes.sort()
	var crown := MapManors.crown(state)
	var at: Dictionary = {}
	for code: String in codes:
		if not (state.regiments[code] as Regiment).service_read().holds("free_days"):
			Regiment.edit_of(state, code).service_part().free_days = int(repo.bal("house_free_days"))   # HOLD? free_days
		if (state.regiments[code] as Regiment).service_read().holds("house"):
			continue
		var family := __house_for(repo, state, code)
		Regiment.edit_of(state, code).service_part().house = family   # HOLD? house
		if family == crown:
			continue
		if at.is_empty():
			at = LedgerLinks.regiment_provinces(repo, state)
		__serve_if_in_field(repo, state, code, family, at)

## The month's end: each regiment not pinned to the crown passes to whoever
## now controls the province it was raised from, when that is the crown or a
## house of the realm: the crown's to a house, a house's to the crown or to
## another house. Its free days left this year go with it, whoever takes it. Its
## service goes with it to another house and ends at the crown, whose men serve
## nobody. A crown's regiment passing to a house while in the field
## (__serve_if_in_field) serves it from that day, so the king keeps a column at
## the front.
static func settle_owners(repo: DataRepository, state: GameState) -> void:
	ensure(repo, state)
	var crown := MapManors.crown(state)
	var houses := HouseContract.houses(repo, state)
	var codes: Array = state.regiments.keys()
	codes.sort()
	var at: Dictionary = {}
	for code: String in codes:
		if __pinned(repo, state, code):
			continue
		var holder := MapManors.controller_of(repo, state,
			String(Units.row(repo, code, state).get("province_code", "")))
		if not (holder == crown or holder in houses):
			continue
		var service := Regiment.edit_of(state, code).service_part()
		var was := service.house
		service.house = holder   # HOLD? house
		if holder == crown:
			service.clear("service")
			service.clear("going_home")
			service.clear("cut_off")
		elif was == crown:
			if at.is_empty():
				at = LedgerLinks.regiment_provinces(repo, state)
			__serve_if_in_field(repo, state, code, holder, at)

## A regiment of `family` in the field starts serving today with the free days
## it has left this year: it has a march order, is engaged, or stands outside
## the house's provinces (`at`: LedgerLinks.regiment_provinces). A captured
## regiment, or one standing in no province, counts as at home. It was the
## king's until today, so it stays under his orders (not on_its_own).
static func __serve_if_in_field(repo: DataRepository, state: GameState, code: String, family: String,
		at: Dictionary) -> void:
	var seen: Regiment = state.regiments[code]
	var here := String((at.get(code, {}) as Dictionary).get("province", ""))
	var away := here != "" and not seen.tie_read().captured \
		and not here in HouseContract.provinces_of(repo, state, family)
	if seen.order == ArmySystem.ORDER_MARCH or away or engaged(repo, state, code):
		var entry := Regiment.edit_of(state, code)
		entry.service_part().service = {"from_day": state.absolute_day()}
		entry.set_order_id(entry.order_id)

## The house a regiment is given (ECONOMY_SYSTEM.md §5.1): the crown's for a
## militia, a fleet, the royal household, the royal train and a regiment the
## crown recruited; else the controller of the province it was raised from,
## and when that is no house of the realm, the province's own house.
static func __house_for(repo: DataRepository, state: GameState, code: String) -> String:
	var crown := MapManors.crown(state)
	if __pinned(repo, state, code):
		return crown
	var province := String(Units.row(repo, code, state).get("province_code", ""))
	var holder := MapManors.controller_of(repo, state, province)
	if holder == crown or holder in HouseContract.houses(repo, state):
		return holder
	return MapManors.province_house(repo, state, province)

## Whether the regiment is the crown's for good: a militia, the royal
## household, the royal train (no parent, not a fleet), a fleet, or one the
## crown recruited.
static func __pinned(repo: DataRepository, state: GameState, code: String) -> bool:
	var r := Units.row(repo, code, state)
	return TownMilitia.town_of(state, code) != "" \
		or (state.regiments.has(code) and (state.regiments[code] as Regiment).service_read().crown_raised) \
		or String(r.get("is_royal", "0")) == "1" or String(r.get("is_naval", "0")) == "1" \
		or String(r.get("parent_code", "")) == ""

## A house's men defend its land by themselves (ECONOMY_SYSTEM.md §5.2), in
## AI_AND_SCOUT after the enemy thinks. A house's free regiments are those
## on their own (on_its_own), not holding the seat of their home town (one a regiment fell back
## or was sent to is not its to keep), not engaged and not falling back from a
## battle. When the realm sees foes in the house's provinces
## (Sighting.seen_foes) that are not turning for home (BattleRetreat.homeward:
## a house lets an enemy leaving its land go), its free regiments standing inside those provinces
## weigh them all as EnemyAi.engages does, and when their odds reach
## house_engage_odds_permille they all march on the nearest. Every other free
## regiment not standing camped by its home town or in its reach marches back
## to it. One outside its house's provinces, its march home cut short, is the
## house's where it stands (step_day), but it defends that land only from
## inside it: it marches home first, or waits where HouseWayHome says while its way home is shut.
static func defend_day(repo: DataRepository, state: GameState) -> void:
	var seen := Sighting.seen_foes(repo, state).filter(func(c: String) -> bool:
		return not BattleRetreat.homeward(state, c))
	var stance := func(c: String) -> String: return BattleSystem.stance_of(state, c)
	var in_lands := func(c: String, lands: Array) -> bool:
		return LedgerLinks.province_now(repo, state, {"regiment_code": c}) in lands
	# a quiet realm asks no house for its provinces: they are dear to work out
	var ground: MarchGround = null   # made for the first regiment cut off
	var held := {} if seen.is_empty() else HouseContract.provinces_by_holder(repo, state)
	for family: String in HouseContract.houses(repo, state):
		var free: Array = regiments_of(repo, state, family).filter(func(c: String) -> bool:
			var seat := ArmyGround.seated_in(repo, state, c)
			return on_its_own(state, c) and not (state.regiments[c] as Regiment).tie_read().battle_retreat \
				and (seat == "" or seat != home_town(repo, state, c)) and not engaged(repo, state, c))
		if free.is_empty():
			continue
		var lands: Array = held.get(family, [])
		var foes: Array = seen.filter(func(c: String) -> bool: return in_lands.call(c, lands))
		var inside: Array = []
		if not foes.is_empty():
			inside = free.filter(func(c: String) -> bool: return in_lands.call(c, lands))
		if not inside.is_empty() and BattleRounds.odds_permille(
				BattleRounds.side_power(repo, state, inside, stance, true, foes),
				BattleRounds.side_power(repo, state, foes, stance, false, inside)) \
				< int(repo.bal("house_engage_odds_permille")):
			inside = []
		var target := __nearest_foe(repo, state, inside, foes)
		for code: String in free:
			if code in inside:
				__march(repo, state, code, target)
				continue
			var town := home_town(repo, state, code)
			var standing := (state.regiments[code] as Regiment).order != ArmySystem.ORDER_MARCH
			var home := ArmyGround.camped_by(repo, state, code) == town \
				or ArmyTerrain.town_of(repo, Units.row(repo, code, state), state) == town
			if not repo.burgs.has(town):
				continue
			if standing and home:
				if (state.regiments[code] as Regiment).service_read().holds("cut_off"):
					Regiment.edit_of(state, code).service_part().clear("cut_off")
				continue
			var goal := HouseWayHome.home_m(repo, state, code)
			if (state.regiments[code] as Regiment).service_read().holds("cut_off"):
				if ground == null:
					ground = MarchGround.of(repo, state)
				goal = HouseWayHome.goal_m(repo, state, code, ground)
			if goal != HouseWayHome.STAY:
				__march(repo, state, code, goal)

## Where the foe of `foes` nearest any of `codes` stands, whole metres; ties
## to the first in code order.
static func __nearest_foe(repo: DataRepository, state: GameState, codes: Array, foes: Array) -> Vector2i:
	var best := Vector2i.ZERO
	var best_d := -1
	for f: String in foes:
		var at := Units.at_m(repo, state, f)
		for c: String in codes:
			var d := (at - Units.at_m(repo, state, c)).length_squared()
			if best_d < 0 or d < best_d:
				best = at
				best_d = d
	return best

## Sets `code` marching to `dest` unless it already marches there.
static func __march(repo: DataRepository, state: GameState, code: String, dest: Vector2i) -> void:
	var entry: Regiment = state.regiments[code]
	if entry.order == ArmySystem.ORDER_MARCH and Vector2i(entry.dest_x_m, entry.dest_y_m) == dest:
		return
	ArmyRoute.set_march_m(repo, state, code, dest)
