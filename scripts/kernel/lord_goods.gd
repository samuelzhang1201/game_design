class_name LordGoods
extends RefCounted
## What the king gives of his own, as lord of his land (MANOR_SYSTEM.md §5e): his gold to the treasury
## (TREASURY_GIFT), and his civil goods to the people or to the stores of a town of the realm
## (GOODS_GIVE). A gift of goods goes through the factor's hands like a sale
## (GoodsFactor): it is worth what he would pay for it today, and it fills his barns, so giving and selling
## share one market and neither is without end.

const PEOPLE := "people"
const TOWN := "town"


## Why the gift is refused, Msg.ok() when it may be given.
static func refusal(repo: DataRepository, state: GameState, req: ActionRequest) -> Dictionary:
	var gold := int(req.params.get("gold", 0))
	if gold <= 0:
		return Msg.make("order.refused.bad_gold_amount")
	match str(req.params.get("to", "")):
		PEOPLE:
			pass
		TOWN:
			var town := str(req.params.get("town", ""))
			if not TownStores.is_realm_town(repo, state, town):
				return Msg.make("order.refused.not_realm_town")
			if SiegeGround.besieged(repo, state, town):
				return Msg.make("order.refused.give_town_besieged", {"town": town})
		_:
			return Msg.make("order.refused.give_to_whom")
	return refused_amount(repo, state, "lord_civil", "civil", gold)


## Why the gift of gold to the treasury is refused, Msg.ok() when it may be given.
static func gold_refusal(state: GameState, gold: int) -> Dictionary:
	if gold <= 0:
		return Msg.make("order.refused.bad_gold_amount")
	var have := int(state.metrics["lord_gold"])
	if have < gold:
		return Msg.make("order.refused.own_gold_low", {"house": MapManors.crown(state), "have": Msg.grouped(have)})
	return Msg.ok()


## Moves `gold` from his own purse into the treasury; returns what it moved.
static func give_gold(state: GameState, gold: int) -> Array[Effect]:
	var out: Array[Effect] = [
		Change.OfMetric.new("lord_gold", -float(gold), Msg.make("outcome.own_gold.given")),
		Change.OfMetric.new("treasury", float(gold), Msg.make("outcome.own_gold.received", {"house": MapManors.crown(state)}))]
	for change: Change.OfMetric in out:
		Purses.move(state, change.metric, change.delta, change.reason, true)
	return out


## Why the lord's own purse of goods, or the factor's barns, do not bear `gold` worth; Msg.ok() when they do.
static func refused_amount(repo: DataRepository, state: GameState, metric: String, pool: String, gold: int) -> Dictionary:
	var have := int(state.metrics[metric])
	if have < gold:
		if metric.begins_with("lord_"):
			return Msg.make("order.refused.lord_goods_low", {"house": MapManors.crown(state), "pool": pool, "have": have})
		return Msg.make("order.refused.goods_stock_low", {"pool": pool, "have": have})
	return GoodsFactor.refusal(repo, state, pool, gold)


## What `gold` worth of his goods comes to today, whole gold: what the factor would pay.
static func worth(repo: DataRepository, state: GameState, gold: int) -> int:
	return GoodsFactor.pays(repo, state, "civil", gold, GoodsFactor.full_permille(repo))


## The contentment a gift to the people brings today, to a tenth of a point.
static func thanks(repo: DataRepository, state: GameState, gold: int) -> float:
	return snappedf(worth(repo, state, gold) * repo.bal("goods_give_contentment_per_1000") / 1000.0, 0.1)


## What a gift comes to, as the player reads it before he gives.
static func said(repo: DataRepository, state: GameState, req: ActionRequest) -> Dictionary:
	var gold := int(req.params["gold"])
	var why := GoodsFactor.said(repo, state, "civil", GoodsFactor.full_permille(repo))
	if String(req.params["to"]) == PEOPLE:
		return Msg.make("goods.give.people", {"points_tenths": roundi(thanks(repo, state, gold) * 10.0), "why": why})
	return Msg.make("goods.give.town", {"gold": worth(repo, state, gold), "why": why})


## Carries out a gift that `refusal` lets pass; returns what it moved.
static func give(repo: DataRepository, state: GameState, req: ActionRequest) -> Array[Effect]:
	var gold := int(req.params["gold"])
	var out: Array[Effect] = [Change.OfMetric.new("lord_civil", -float(gold), Msg.make("outcome.goods.given", {"gold": gold}))]
	if String(req.params["to"]) == PEOPLE:
		out.append(Change.OfMetric.new("peasant_contentment", thanks(repo, state, gold), Msg.make("outcome.goods.people_fed")))
	else:
		var town := str(req.params["town"])   # a number where the LEDGER names it
		var stores := worth(repo, state, gold)
		TownStores.add(state, town, "crown", stores * TownStores.units_per_gold(repo))
		out.append(Change.OfMetric.new("strategic", float(stores), Msg.make("outcome.goods.town_stocked", {"town": town})))
	for change: Change.OfMetric in out:
		Purses.move(state, change.metric, change.delta, change.reason, true)
	GoodsFactor.take_in(state, "civil", gold)
	return out
