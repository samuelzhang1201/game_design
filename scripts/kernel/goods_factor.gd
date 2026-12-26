class_name GoodsFactor
extends RefCounted
## The factor who buys the crown's goods, one price for the whole realm: its markets sell through him.
## What the crown sells lies in his barns (GameState.factor_stock, by pool) until he has sold it on, and the
## fuller they are, the less he gives: from the full price with empty barns down to
## `goods_factor_least_permille` of it with full ones, in a straight line, and full barns take nothing
## more. A sale is paid along that line, so it brings the same in one order as in many. Each month he
## sells on `goods_factor_sells_on`, and more for each building of the crown's that brings him trade
## (`market_per_tick` of manor_buildings.csv); his barns grow with his trade. Pure; no RNG.

## The gold's worth of a pool's goods he has not yet sold on.
static func held(state: GameState, pool: String) -> int:
	return state.factor_stock.get(pool, 0)


## The gold's worth of a pool's goods he sells on in a month.
static func a_month(repo: DataRepository, state: GameState) -> int:
	return int(repo.bal("goods_factor_sells_on")) + brought(repo, state)


## The part of it that the buildings bring which work on the crown's own land.
static func brought(repo: DataRepository, state: GameState) -> int:
	var sum := 0
	for key: String in state.manor_buildings:
		if MapManors.is_crowns(repo, state, int(key)):
			sum += ManorBuildings.yields_of(repo, state, int(key)).market
	return sum


## The gold's worth of a pool's goods his barns hold: `goods_factor_room`, wider as his trade is.
static func barns(repo: DataRepository, state: GameState) -> int:
	return int(repo.bal("goods_factor_room") * a_month(repo, state) / repo.bal("goods_factor_sells_on"))


## The gold's worth of the pool's goods he still takes today.
static func room(repo: DataRepository, state: GameState, pool: String) -> int:
	return maxi(barns(repo, state) - held(state, pool), 0)


## His full price, per mille of the goods' worth, while his barns are empty.
static func full_permille(repo: DataRepository) -> int:
	return int(roundf(1000.0 * (1.0 - repo.bal("goods_trade_spread"))))


## Why he does not take `gold` worth more of the pool's goods; Msg.ok() when he does.
static func refusal(repo: DataRepository, state: GameState, pool: String, gold: int) -> Dictionary:
	var left := room(repo, state, pool)
	if gold <= left:
		return Msg.ok()
	return Msg.make("order.refused.goods_factor_full", {"pool": pool, "room": Msg.grouped(left),
		"month": Msg.grouped(a_month(repo, state))})


## What he pays for `gold` worth of the pool's goods, whole gold, where the full price is `full`
## of their worth: the price half way through the sale, for all of it.
static func pays(repo: DataRepository, state: GameState, pool: String, gold: int, full: int) -> int:
	return int(roundf(float(gold) * full / 1000.0 * __share(repo, state, held(state, pool) + gold / 2.0)))


## Today's price for the next hundred gold's worth, where the full price is `full`.
static func price_of_hundred(repo: DataRepository, state: GameState, pool: String, full: int) -> int:
	return int(roundf(full / 10.0 * __share(repo, state, held(state, pool))))


## His price as the player reads it before he sells, and why it is low.
static func said(repo: DataRepository, state: GameState, pool: String, full: int) -> Dictionary:
	var facts := {"price": price_of_hundred(repo, state, pool, full), "pool": pool,
		"month": Msg.grouped(a_month(repo, state))}
	var lying := held(state, pool)
	if lying == 0:
		return Msg.make("goods.factor.barns_empty", facts)
	@warning_ignore("integer_division")
	facts.merge({"full": full / 10, "held": Msg.grouped(lying)})
	return Msg.make("goods.factor.barns_fill" if room(repo, state, pool) > 0 else "goods.factor.barns_full", facts)


## How far the crown's buildings widen his trade, or what would.
static func said_of_buildings(repo: DataRepository, state: GameState) -> Dictionary:
	var more := brought(repo, state)
	if more == 0:
		return Msg.make("goods.factor.no_buildings")
	return Msg.make("goods.factor.buildings", {"more": Msg.grouped(more)})


static func take_in(state: GameState, pool: String, gold: int) -> void:
	state.factor_stock[pool] = held(state, pool) + gold


## The month's trade: he sells on, and his price rises again.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	var sold_on := a_month(repo, state)
	for pool: String in state.factor_stock.keys():
		var left := held(state, pool) - sold_on
		if left > 0:
			state.factor_stock[pool] = left
		else:
			state.factor_stock.erase(pool)


## The share of the full price he gives with `lying` gold's worth in his barns.
static func __share(repo: DataRepository, state: GameState, lying: float) -> float:
	var least := repo.bal("goods_factor_least_permille") / 1000.0
	return 1.0 - (1.0 - least) * minf(lying / barns(repo, state), 1.0)
