class_name GoodsFactor
extends RefCounted
## The factor who buys the crown's goods, one price for the whole realm: its markets sell through him.
## What the crown sells lies in his barns (GameState.factor_stock, by pool) until he has sold it on, and the
## fuller they are, the less he gives: from the full price with empty barns down to
## `goods_factor_least_permille` of it with full ones, in a straight line, and full barns take nothing
## more. A sale is paid along that line, so it brings the same in one order as in many. Each month he
## sells on `goods_factor_sells_on`. Pure; no RNG.

## The gold's worth of a pool's goods he has not yet sold on.
static func held(state: GameState, pool: String) -> int:
	return state.factor_stock.get(pool, 0)


## The gold's worth of the pool's goods he still takes today.
static func room(repo: DataRepository, state: GameState, pool: String) -> int:
	return maxi(int(repo.bal("goods_factor_room")) - held(state, pool), 0)


## His full price, per mille of the goods' worth, while his barns are empty.
static func full_permille(repo: DataRepository) -> int:
	return int(roundf(1000.0 * (1.0 - repo.bal("goods_trade_spread"))))


## Why he does not take `gold` worth more of the pool's goods; Msg.ok() when he does.
static func refusal(repo: DataRepository, state: GameState, pool: String, gold: int) -> Dictionary:
	var left := room(repo, state, pool)
	if gold <= left:
		return Msg.ok()
	return Msg.make("order.refused.goods_factor_full", {"pool": pool, "room": Msg.grouped(left),
		"month": Msg.grouped(int(repo.bal("goods_factor_sells_on")))})


## What he pays for `gold` worth of the pool's goods, whole gold, where the full price is `full`
## of their worth: the price half way through the sale, for all of it.
static func pays(repo: DataRepository, state: GameState, pool: String, gold: int, full: int) -> int:
	return int(roundf(float(gold) * full / 1000.0 * __share(repo, held(state, pool) + gold / 2.0)))


## Today's price for the next hundred gold's worth, where the full price is `full`.
static func price_of_hundred(repo: DataRepository, state: GameState, pool: String, full: int) -> int:
	return int(roundf(full / 10.0 * __share(repo, held(state, pool))))


## His price as the player reads it before he sells, and why it is low.
static func said(repo: DataRepository, state: GameState, pool: String, full: int) -> Dictionary:
	var facts := {"price": price_of_hundred(repo, state, pool, full), "pool": pool,
		"month": Msg.grouped(int(repo.bal("goods_factor_sells_on")))}
	var lying := held(state, pool)
	if lying == 0:
		return Msg.make("goods.factor.barns_empty", facts)
	@warning_ignore("integer_division")
	facts.merge({"full": full / 10, "held": Msg.grouped(lying)})
	return Msg.make("goods.factor.barns_fill" if room(repo, state, pool) > 0 else "goods.factor.barns_full", facts)


static func take_in(state: GameState, pool: String, gold: int) -> void:
	state.factor_stock[pool] = held(state, pool) + gold


## The month's trade: he sells on, and his price rises again.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	for pool: String in state.factor_stock.keys():
		var left := held(state, pool) - int(repo.bal("goods_factor_sells_on"))
		if left > 0:
			state.factor_stock[pool] = left
		else:
			state.factor_stock.erase(pool)


## The share of the full price he gives with `lying` gold's worth in his barns.
static func __share(repo: DataRepository, lying: float) -> float:
	var least := repo.bal("goods_factor_least_permille") / 1000.0
	return 1.0 - (1.0 - least) * minf(lying / repo.bal("goods_factor_room"), 1.0)
