class_name HouseSummons
extends RefCounted
## The king's summons to a house and its answer (docs/design/ECONOMY_SYSTEM.md
## §5.3). The summons rides by an ordinary courier whose first order is
## {action_code: ACTION, house, regiments}; the house answers the day he
## arrives (arrive) and files its letter that day. The record is the
## HouseBook.Summons in the house's book. The king may counter a short answer
## once (counter).

const ACTION := "HOUSE_SUMMON"

## What a house answers a summons.
class Reply extends RefCounted:
	var answer := ""                 ## a row of data/realm/summons_answers.csv
	var delay_days := 0
	var sent: Array[String] = []     ## the regiments it sends
	var asked := 0                   ## how many it was asked for
	var shield_gold := 0
	var score: Dictionary[String, int] = {}   ## what weighed with it (HouseSummons.score)
	var next_gap := 0                ## the points it lacks for the next better answer, 0 at the best
	var worth := 0                   ## what the king's counter-offer adds to its memory

## The house's score for a summons now, its memory moved by `memory_delta`, part by
## part and in this order: regard, enemy_realm (an enemy on the realm's land),
## enemy_house (on the house's own provinces), owed (the crown owes its men pay) and
## faction (what the faction it stands in asks of it).
static func score(repo: DataRepository, state: GameState, family: String, memory_delta := 0) -> Dictionary[String, int]:
	var foes := HouseContract.foe_provinces(repo, state)
	var held := HouseContract.provinces_of(repo, state, family)
	var owed := false
	for code: String in state.regiments:
		if (state.regiments[code] as Regiment).house_service.owed > 0:
			owed = true
			break
	return {
		"regard": HouseContract.regard(repo, state, family, memory_delta),
		"enemy_realm": int(repo.bal("summons_enemy_realm")) if not foes.is_empty() else 0,
		"enemy_house": int(repo.bal("summons_enemy_house"))
			if foes.any(func(p: String) -> bool: return p in held) else 0,
		"owed": int(repo.bal("summons_owed")) if owed else 0,
		"faction": int((FactionSystem.obstructing(repo, state).get(family, {}) as Dictionary).get("summons", 0))}

## What a score comes to.
static func total_of(parts: Dictionary[String, int]) -> int:
	var total := 0
	for part: String in parts:
		total += parts[part]
	return total

## What the house answers a summons for `wanted` ([] for the default: all of
## its regiments but those on a town's seat), without writing anything. The answer is the
## first row of repo.summons_answers whose min_score the score reaches; a house
## that controls no province refuses. A men answer sends its row's men_permille
## of the wanted regiments, whole and rounded up, in ArmySystem.ordered order,
## then drops the last while its purse cannot pay those sent their free days in
## the field, keeping at least one. On an answer short of all (half, money) the
## house pays shield money for each regiment not sent: summons_shield_permille
## of the field pay of its free days, floored once, at most what its purse holds
## beyond the pay of those it sends. `memory_delta` and `purse_delta` give
## the answer it would make with that much more memory and gold.
@warning_ignore("integer_division")  # whole regiments and whole gold, floored once
static func answer(repo: DataRepository, state: GameState, family: String, wanted: Array,
		memory_delta := 0, purse_delta := 0) -> Reply:
	var out := Reply.new()
	out.score = score(repo, state, family, memory_delta)
	var total := total_of(out.score)
	var rows := repo.summons_answers
	var at := rows.size() - 1
	for i: int in rows.size():
		if total >= int(rows[i]["min_score"]):
			at = i
			break
	out.next_gap = int(rows[at - 1]["min_score"]) - total if at > 0 else 0
	if HouseContract.provinces_of(repo, state, family).is_empty():
		at = rows.size() - 1
		out.next_gap = 0
	var row: Dictionary = rows[at]
	var asked := __asked(repo, state, family, wanted)
	var purse := HouseContract.purse_of(state, family) + purse_delta
	var permille := int(row["men_permille"])
	var count := (asked.size() * permille + 999) / 1000
	while count > 1 and __keep_exact(repo, state, asked.slice(0, count)) / ArmyPay.DIVISOR > purse:
		count -= 1
	out.sent = asked.slice(0, count)
	if permille < 1000 and String(row["answer"]) != "refuse":
		var rest := __keep_exact(repo, state, asked.slice(count))
		var room := maxi(purse - __keep_exact(repo, state, out.sent) / ArmyPay.DIVISOR, 0)
		out.shield_gold = mini(rest * int(repo.bal("summons_shield_permille")) / (1000 * ArmyPay.DIVISOR), room)
	out.answer = String(row["answer"])
	out.delay_days = int(row["delay_days"])
	out.asked = asked.size()
	return out

## Sends the summons: the house's record and an ordinary courier to the town
## of its first province (MissiveWriter.house_province), the province's centre
## when it has no town. Returns the courier. The fee is the order's.
static func send(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Courier:
	HouseContract.ensure(repo, state)
	HouseBook.edit_of(state, family).summons = HouseBook.Summons.new(state.absolute_day(), wanted)
	var prov: Dictionary = repo.provinces.get(MissiveWriter.house_province(repo, state, family), {})
	var town := String(prov.get("capital_burg", ""))
	var to := Vector2(float(repo.burgs[town]["x"]), float(repo.burgs[town]["y"])) if repo.burgs.has(town) \
		else Vector2(float(prov.get("center_x", 0)), float(prov.get("center_y", 0)))
	return CourierSystem.dispatch_to(repo, state, CourierSystem.ORDINARY, "",
		CourierOrder.Summons.new(family), to)

## The summons reaches the house: it answers (answer), the regiments it sends
## start serving from today plus the answer's delay, its shield money moves from
## its purse to the treasury, and its letter is filed.
static func arrive(repo: DataRepository, state: GameState, family: String) -> void:
	var called := HouseBook.of(state, family).summons
	if called == null:
		return
	var result := answer(repo, state, family, called.regiments)
	__start(repo, state, result)
	var gold := HouseContract.pay_out(repo, state, family, result.shield_gold)
	result.shield_gold = gold
	if gold > 0:
		WorldLedger.apply(repo, state, "metrics.treasury", float(gold),
			Msg.make("world.reason.shield_money", {"house": family}), "summons:%s:%d" % [family, state.absolute_day()], true)
	var summons := HouseBook.edit_of(state, family).summons
	summons.answer = result.answer
	summons.answered_day = state.absolute_day()
	summons.shield_gold = gold
	MissiveLog.add(repo, state, MissiveWriter.summons_answer(repo, state, family, result))

## What an offer (HOUSE_COUNTER's params: offer gold with `gold`, manor with
## `manor`, or forgive) adds to the house's memory: gold and a manor 1 for
## each hundredth of the house's yearly tax they are worth (a manor at
## MapManors.base_value_of), at most summons_counter_gold_max and
## summons_counter_manor_max; forgiving its unpaid dues
## HouseContract.forgive_worth. A house with no tax gets the most.
@warning_ignore("integer_division")  # whole points, floored once
static func counter_worth(repo: DataRepository, state: GameState, family: String, offer: Dictionary) -> int:
	var kind := String(offer.get("offer", ""))
	if kind == "forgive":
		return HouseContract.forgive_worth(repo, state, family)
	var year := __year_tax(repo, state, family)
	var most := int(repo.bal("summons_counter_gold_max" if kind == "gold" else "summons_counter_manor_max"))
	var gold := int(offer.get("gold", 0)) if kind == "gold" \
		else int(MapManors.base_value_of(repo, state, int(offer.get("manor", -1))))
	return most if year <= 0 else mini(gold * 100 / year, most)

## The house's new answer to its summons if the king makes `offer`, before he
## makes it: answer for the regiments it has not sent, with the offer's memory
## (counter_worth) and, for gold, the gold in its purse.
static func counter_preview(repo: DataRepository, state: GameState, family: String, offer: Dictionary) -> Reply:
	var worth := counter_worth(repo, state, family, offer)
	var gold := int(offer.get("gold", 0)) if String(offer.get("offer", "")) == "gold" else 0
	var result := answer(repo, state, family, HouseBook.of(state, family).summons.regiments, worth, gold)
	result.worth = worth
	return result

## A year of the tax of the manors a house of the realm holds, 0 for any other family.
static func __year_tax(repo: DataRepository, state: GameState, family: String) -> int:
	var month: HouseContract.Month = RealmEconomy.purses(repo, state).houses.get(family)
	return month.tax * Calendar.TICKS_PER_YEAR if month != null else 0

## The words of each counter-offer's order.
const COUNTER_WORDS := {"gold": "letter.order.counter_gold", "manor": "letter.order.counter_manor",
	"forgive": "letter.order.counter_forgive"}

## The counter-offers the king may make to a short answer `gap` points short
## of the next better one, one order an offer, each label saying the answer it
## would bring (counter_preview), unchecked. The gold is
## the fewest whole gold worth `gap` points, the manor the crown's least
## valuable manor outside a town that is worth them, each as far as its cap
## goes (the crown's most valuable when none is); forgiving is the third. With
## no such manor there is no manor offer.
@warning_ignore("integer_division")  # whole gold, rounded up once
static func counter_offers(repo: DataRepository, state: GameState, family: String, gap: int) -> Array[OrderOffer]:
	var year := __year_tax(repo, state, family)
	var points := mini(gap, int(repo.bal("summons_counter_gold_max")))
	var offers: Array = [{"offer": "gold", "gold": maxi((points * year + 99) / 100, 1)}]
	var manor := __manor_worth(repo, state, family, mini(gap, int(repo.bal("summons_counter_manor_max"))))
	if manor >= 0:
		offers.append({"offer": "manor", "manor": manor})
	offers.append({"offer": "forgive"})
	var out: Array[OrderOffer] = []
	for offer: Dictionary in offers:
		var params := offer.duplicate()
		params["house"] = family
		var said := offer.duplicate()
		said["answer"] = MissiveWriter.summons_said(state, family, counter_preview(repo, state, family, offer))
		out.append(OrderOffer.make("HOUSE_COUNTER", params,
			Msg.make(String(COUNTER_WORDS[String(offer["offer"])]), said)))
	return out

## Why the king may not counter the house's answer, Msg.ok() for nothing: it
## gave no short answer (none yet, or all now), he countered already, or it
## answered more than summons_counter_days ago.
static func counter_refusal(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var summons := HouseBook.of(state, family).summons
	if summons == null or summons.answer in ["", "all"] or summons.countered \
			or state.absolute_day() - summons.answered_day > int(repo.bal("summons_counter_days")):
		return Msg.make("order.refused.counter_not_open", {"house": family})
	return Msg.ok()

## The king's offer reaches the house, which answers at once (counter_preview):
## the gold enters its purse (the order takes it from the treasury), the manor
## passes to it, or its unpaid dues are struck out; its memory rises by the
## offer's worth. The regiments it now sends start serving from today plus the
## new delay, and one already sent and not yet come comes by then at the
## latest. Its shield money is the new answer's: what it adds the house pays,
## what it saves the treasury returns as far as it holds. Its letter is filed
## and the answer stands. Returns the new answer.
static func counter(repo: DataRepository, state: GameState, family: String, offer: Dictionary) -> Reply:
	var kind := String(offer["offer"])
	var worth := counter_worth(repo, state, family, offer)
	match kind:
		"gold":
			HouseContract.pay_in(repo, state, family, int(offer["gold"]))
			HouseContract.remember(repo, state, family, worth,
				Msg.make("house.reason.counter_gold", {"gold": int(offer["gold"])}))
		"manor":
			var cell := int(offer["manor"])
			MapManors.set_owner(repo, state, cell, family, Msg.make("manor.reason.counter_offer", {"house": family}))
			HouseContract.remember(repo, state, family, worth, Msg.make("house.reason.counter_manor", {"manor": cell}))
		"forgive":
			HouseContract.forgive(repo, state, family)
	var result := answer(repo, state, family, HouseBook.of(state, family).summons.regiments)
	__start(repo, state, result)
	var latest := state.absolute_day() + result.delay_days
	for code: String in HouseLevies.regiments_of(repo, state, family):
		var service := (state.regiments[code] as Regiment).house_service.service
		if service != null and service.from_day > latest:
			Regiment.edit_of(state, code).house_service.service.from_day = latest
	var paid := HouseBook.of(state, family).summons.shield_gold
	var shield := result.shield_gold
	if shield > paid:
		shield = paid + HouseContract.pay_out(repo, state, family, shield - paid)
	elif shield < paid:
		var back := mini(paid - shield, maxi(int(state.metrics.get("treasury", 0.0)), 0))
		HouseContract.pay_in(repo, state, family, back)
		shield = paid - back
	if shield != paid:
		WorldLedger.apply(repo, state, "metrics.treasury", float(shield - paid),
			Msg.make("world.reason.shield_money", {"house": family}), "counter:%s:%d" % [family, state.absolute_day()], true)
	result.shield_gold = shield
	result.worth = worth
	var summons := HouseBook.edit_of(state, family).summons
	summons.answer = result.answer
	summons.countered = true
	summons.shield_gold = shield
	MissiveLog.add(repo, state, MissiveWriter.summons_answer(repo, state, family, result))
	return result

## Why the king may not summon `family` for `wanted` now, Msg.ok() for
## nothing: the last summons is still riding (no answer, sent within
## courier_max_days), or was answered fewer than summons_cooldown_days ago
## while no enemy is on the realm's land, and the refusal names the first day
## he may summon again (while the courier rides, the day he will arrive, his
## days_left, plus the cooldown); or it would ask for no one (__asked), every regiment
## wanted already serving, on its way or going home.
static func refusal(repo: DataRepository, state: GameState, family: String, wanted: Array = []) -> Dictionary:
	var summons := HouseBook.of(state, family).summons
	if summons == null:
		return __none_asked(repo, state, family, wanted)
	var today := state.absolute_day()
	var answered := summons.is_answered()
	var riding := not answered and today - summons.sent_day <= int(repo.bal("courier_max_days"))
	var again := (summons.answered_day if answered else summons.sent_day) + int(repo.bal("summons_cooldown_days"))
	if riding:
		for c in state.couriers:
			if c.house_bound() and (c.first() as CourierOrder.Summons).house == family:
				again = today + CourierSystem.days_left(repo, state, c) - 1 + int(repo.bal("summons_cooldown_days"))
	if riding or (answered and today < again and HouseContract.foe_provinces(repo, state).is_empty()):
		return Msg.make("order.refused.summons_too_soon", {"house": family, "day": Calendar.date_of_day(again)})
	return __none_asked(repo, state, family, wanted)

## The refusal of a summons that would ask for no one, Msg.ok() for one that asks.
static func __none_asked(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Dictionary:
	if __asked(repo, state, family, wanted).is_empty():
		return Msg.make("order.refused.none_to_summon", {"house": family})
	return Msg.ok()

## The regiments an answer sends start serving from today plus its delay,
## keeping the free days they have left, and defend their house's land by
## themselves until an order reaches them (HouseLevies.on_its_own): the marks of
## the orders of an earlier service come off. They stay on a regiment a courier
## of that service still rides to, so what he carries is still set aside; it
## waits for an order where it stands.
static func __start(repo: DataRepository, state: GameState, result: Reply) -> void:
	var from_day := state.absolute_day() + result.delay_days
	for code in result.sent:
		var entry := Regiment.edit_of(state, code)
		var service := entry.house_service
		service.service = Regiment.Service.new(from_day)
		service.unset("going_home")
		if not state.couriers.any(func(c: Courier) -> bool: return c.target == code):
			for mark: String in HouseLevies.PLACE_MARKS:
				entry.unset(mark)
		if service.free_days < 0:
			service.free_days = int(repo.bal("house_free_days"))

## The regiments asked for, in ArmySystem.ordered order, of the house's that
## have no service (serving or summoned and not yet come are left as they
## are): those of `wanted`, or with none named, every one but those on a
## town's seat.
static func __asked(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Array[String]:
	var out: Array[String] = []
	for code: String in HouseLevies.regiments_of(repo, state, family):
		if (state.regiments[code] as Regiment).house_service.service != null:
			continue
		if ArmyGround.seated_in(repo, state, code) == "" if wanted.is_empty() else code in wanted:
			out.append(code)
	return out

## The field pay of `codes` for their free days left, in ArmyPay.DIVISORths of a gold.
static func __keep_exact(repo: DataRepository, state: GameState, codes: Array) -> int:
	var sum := 0
	for code: String in codes:
		var service := (state.regiments[code] as Regiment).house_service
		var days := service.free_days if service.free_days >= 0 else int(repo.bal("house_free_days"))
		sum += ArmyPay.exact(repo, int(MilitaryQuality.profile(repo, state, code)["wage_milli"]), 0, days)
	return sum

## The crown's manor outside a town and pledged to no loan of least base value
## worth `points` to `family` as a counter-offer (counter_worth), else its most
## valuable; -1 when the crown holds none. Ties to the lower cell.
static func __manor_worth(repo: DataRepository, state: GameState, family: String, points: int) -> int:
	var cells: Array = MapManors.manors_of_house(repo, state, MapManors.crown(state)).filter(
		func(c: int) -> bool: return MapManors.burg_of(repo, c) == "" \
			and not CrownLoans.pledged(state, CrownLoan.Security.of_manor(c)))
	if cells.is_empty():
		return -1
	var value := {}
	for c: int in cells:
		value[c] = MapManors.base_value_of(repo, state, c)
	cells.sort_custom(func(a: int, b: int) -> bool: return a < b if value[a] == value[b] else value[a] < value[b])
	for c: int in cells:
		if counter_worth(repo, state, family, {"offer": "manor", "manor": c}) >= points:
			return c
	return int(cells.back())
