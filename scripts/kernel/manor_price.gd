class_name ManorPrice
extends RefCounted
## Whether the crown may buy a manor and into which province, what it is worth, and what its house asks or
## the crown gets for it (docs/design/MANOR_SYSTEM.md §5).




## How the crown may buy a manor (`purchase_of`), or why it may not.
class Purchase:
	extends Answer

	## "own", "domestic" or "foreign"; "" where it may not be bought.
	var kind := ""
	## The province it lies in, or for one abroad the province it would join.
	var province := ""


	static func of(p_kind: String, p_province: String) -> Purchase:
		var purchase := Purchase.new()
		purchase.kind = p_kind
		purchase.province = p_province
		return purchase


	static func none(why: Dictionary) -> Purchase:
		var purchase := Purchase.new()
		purchase.error = why
		return purchase


## The province of the player's realm a border manor would join: of the
## realm's provinces its cell touches, the one richest in gold — the most
## tax a month (RealmEconomy), ties to the code that sorts first. "" when
## the manor touches none.
static func annex_target(repo: DataRepository, state: GameState, cell_id: int) -> String:
	var realm := repo.resolve_realm("player_realm")
	var best := ""
	var best_tax := -1
	var seen: Dictionary = {}
	for n: int in ((repo.cells.get(cell_id, {}) as Dictionary).get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if not MapManors.is_manor(repo, n):
			continue
		var p := MapManors.province_of(repo, n, state)
		if p == "" or seen.has(p) or MapOwnership.owner_of(repo, state, p) != realm:
			continue
		seen[p] = true
		var tax := RealmEconomy.province(repo, state, p).tax
		if tax > best_tax or (tax == best_tax and p < best):
			best = p
			best_tax = tax
	return best


## How the crown may buy a manor.
## "own" — a manor in a province the crown controls; "domestic" — in another
## province of the realm that borders one the crown controls. Both are paid
## from the LORD's purse. "foreign" — a manor across the border whose cell
## touches the realm's land, paid from the CROWN's treasury and annexed into
## `province` (annex_target). Refused with the reason for anything else,
## the wildlands among it: no house holds a manor there, so nobody can sell it.
static func purchase_of(repo: DataRepository, state: GameState, cell_id: int) -> Purchase:
	var prov := MapManors.province_of(repo, cell_id, state)
	if MapOwnership.owner_of(repo, state, prov) == repo.resolve_realm("player_realm"):
		var mine := MapManors.controlled_provinces(repo, state)
		if prov in mine:
			return Purchase.of("own", prov)
		for other: String in MapManors.province_neighbours(repo).get(prov, []):
			if other in mine:
				return Purchase.of("domestic", prov)
		return Purchase.none(Msg.make("order.refused.manor_not_bordering", {"manor": cell_id}))
	var target := annex_target(repo, state, cell_id)
	if target == "":
		return Purchase.none(Msg.make("order.refused.manor_abroad_not_touching", {"manor": cell_id}))
	if MapManors.owner_of(repo, state, cell_id) == "":
		return Purchase.none(Msg.make("order.refused.manor_unheld", {"manor": cell_id}))
	return Purchase.of("foreign", target)


## What a manor is worth before anyone's feelings: people, output, buildings,
## and the land — MANOR_SYSTEM.md §5. Every figure comes off the one integer
## economy: whole people, and the units of goods the manor
## ships in a month as RealmEconomy has them cached — its chief good, its
## buildings' and its town's alike, which is what the ECONOMY column counts.
static func base_value_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return value_of_line(repo, state, cell_id, RealmEconomy.line_of(repo, state, cell_id))


## The same for a caller that already holds the manor's month — the Manor
## Master, which reads a whole province's lines at once
## (RealmEconomy.lines_table) rather than one line per row.
static func value_of_line(repo: DataRepository, state: GameState, cell_id: int,
		line: Dictionary) -> float:
	var base := float(line.get("people", 0)) / 1000.0 * repo.bal("manor_price_per_1000") \
		+ float(line.get("units", 0)) * repo.bal("manor_price_per_unit") \
		+ ManorBuildings.building_cost(repo, state, cell_id) * repo.bal("manor_price_building_ratio")
	var land := 1.0 + (MapManors.land_value_of(repo, cell_id) - 0.5) * repo.bal("manor_price_land_swing")
	return base * land


## The holding house's asking price to the crown: the value marked up by
## how little the house likes the crown (opinion -100..100 -> markup 0..max).
static func price_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	var opinion := MapManors.house_opinion(repo, state, MapManors.owner_of(repo, state, cell_id))
	var coolness := clampf((100.0 - float(opinion)) / 200.0, 0.0, 1.0)
	return round(base_value_of(repo, state, cell_id) * (1.0 + repo.bal("manor_markup_max") * coolness))


## What the crown gets selling a manor back to its province's house.
static func sell_price_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return round(base_value_of(repo, state, cell_id) * repo.bal("manor_sell_ratio"))
