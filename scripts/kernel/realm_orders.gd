class_name RealmOrders
extends RefCounted
## The orders that are about the whole realm and name no one thing in it, as the place that gives
## each offers it (COUNCIL_SYSTEM.md, "Every order has a place of its own"): the drill in a
## regiment's menu, the public works on a province's card, the whisperers on the Spymaster's page.
## A minister may propose any of them too (SuggestionGenerator). Whether one is refused now is
## asked with ActionSystem.check_offers.

const DRILL := "LEVY_RAISE"
const WORKS := "BUILD_ECONOMIC"
const WHISPERS := "SPY_MISSION"


## The drill of all the crown's regiments: its label with the price, what it does in words.
static func drill(repo: DataRepository) -> OrderOffer:
	return OrderOffer.make(DRILL, {}, Msg.make("order.army.drill.label", {"gold": gold_of(repo, DRILL),
		"goods": int(OrderCost.metric_cost_of(repo, DRILL, "strategic"))}))


static func drill_hint(repo: DataRepository) -> Dictionary:
	return Msg.make("order.army.drill.hint", {"quality": int(repo.bal("levy_army_gain")), "unrest": int(repo.bal("levy_unrest"))})


## The public works as the card of `province` offers them: a granary for the whole realm, and the
## province's road while it has none and the crown holds manors there that it would help.
static func works(repo: DataRepository, state: GameState, province: String) -> Array[OrderOffer]:
	var gold := gold_of(repo, WORKS)
	var granary := OrderOffer.make(WORKS, {"project": "granary"},
		Msg.make("card.order.granary_full", {"gold": gold, "goods": int(repo.bal("granary_civil_gain"))}))
	granary.short = Msg.make("card.order.granary", {"gold": gold})
	var out: Array[OrderOffer] = [granary]
	var gain := ProvinceRoads.gain_of(repo, state, province)
	if gain > 0 and not ProvinceRoads.stands(state, province):
		var price := Msg.grouped(ProvinceRoads.price_of(repo, state, province))
		var road := OrderOffer.make(WORKS, {"project": ProvinceRoads.PROJECT, "province": province},
			Msg.make("card.order.road_full", {"price": price, "gain": Msg.grouped(gain), "province": province}))
		road.short = Msg.make("card.order.road", {"price": price})
		out.append(road)
	return out


## The Spymaster's people sent among the talk of the taverns.
static func whispers() -> OrderOffer:
	return OrderOffer.make(WHISPERS, {"target": "rumors"}, Msg.make("card.order.whispers"))


static func whispers_hint(repo: DataRepository) -> Dictionary:
	return Msg.make("ui.dossier.whispers", {"gold": gold_of(repo, WHISPERS), "legitimacy": int(repo.bal("spy_legitimacy_gain"))})


## All the gold an order takes: its own price and the fee of its row in order_costs.csv.
static func gold_of(repo: DataRepository, code: String) -> int:
	return int(repo.actions[code].gold_cost(repo) + OrderCost.gold_of(repo, code))
