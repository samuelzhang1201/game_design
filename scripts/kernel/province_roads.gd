class_name ProvinceRoads
extends RefCounted
## The roads the king pays for, one to a province (MANOR_SYSTEM.md, "A province's road"). With its
## road the crown's own manors of the province pay more tax (ManorEconomy.road_tax); what that comes
## to is worked out from the manors on each read. GameState.province_road says where there is one.

const PROJECT := "road"


static func stands(state: GameState, province: String) -> bool:
	return state != null and state.province_road.has(province)


## The province that a player or the model named: its code, or its label in any case. "" for none.
static func find(repo: DataRepository, text: String) -> String:
	var named := text.strip_edges()
	if repo.provinces.has(named):
		return named
	for code: String in repo.provinces:
		if repo.provinces[code].label.nocasecmp_to(named) == 0:
			return code
	return ""


## The gold a month that the road of `province` brings the king from the crown's manors there, or
## would bring if it stood.
static func gain_of(repo: DataRepository, state: GameState, province: String) -> int:
	var rates := ManorEconomy.rates_of(repo, state, province)
	var people := MapManors.people_table(repo, state, province)
	var gain := 0
	for cell: int in MapManors.manors_of_province(repo, province, state):
		if MapManors.is_crowns(repo, state, cell):
			gain += ManorEconomy.road_tax(repo, state, cell, int(people.get(cell, 0)), rates)
	return gain


## What it takes from the king's own purse: as many months of its gain as it should take to pay for itself.
static func price_of(repo: DataRepository, state: GameState, province: String) -> int:
	return gain_of(repo, state, province) * int(repo.bal("road_payback_months"))


## Why the king cannot build a road in the province `named`, ok when he can.
static func refusal(repo: DataRepository, state: GameState, named: String) -> Dictionary:
	var province := find(repo, named)
	if province == "" or MapOwnership.owner_of(repo, state, province) != repo.resolve_realm("player_realm"):
		return Msg.make("order.refused.road_where")
	if stands(state, province):
		return Msg.make("order.refused.road_stands", {"province": province})
	var price := price_of(repo, state, province)
	if price == 0:
		return Msg.make("order.refused.road_no_manors", {"province": province})
	if float(state.metrics["lord_gold"]) < price:
		return Msg.make("order.refused.road_purse_short", {"province": province, "price": Msg.grouped(price)})
	return Msg.ok()


static func build(state: GameState, province: String) -> void:
	state.province_road[province] = state.tick


## The provinces of the realm where a road would bring something and none stands, the most gold first.
static func sites(repo: DataRepository, state: GameState) -> Array[String]:
	var gains: Dictionary[String, int] = {}
	for province: String in repo.provinces:
		if MapOwnership.owner_of(repo, state, province) == repo.resolve_realm("player_realm") and not stands(state, province):
			var gain := gain_of(repo, state, province)
			if gain > 0:
				gains[province] = gain
	var out: Array[String] = []
	out.assign(gains.keys())
	out.sort_custom(func(a: String, b: String) -> bool: return a < b if gains[a] == gains[b] else gains[a] > gains[b])
	return out
