class_name TownStock
extends StateRecord
## Strategic goods by whose they are: the crown's, the lord's, and the houses', which the crown may
## buy. A row of GameState.town_stock by its town, in supply units (TownStores); a month's goods on
## their way to a town are one too, in gold (TownStores.month_inflow). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4).

const POOLS: Array[String] = ["crown", "lord", "house"]

var crown := 0
var lord := 0
var house := 0


func _init(p_crown := 0, p_lord := 0, p_house := 0) -> void:
	crown = p_crown
	lord = p_lord
	house = p_house


func _always() -> Array[String]:
	return POOLS


## What `pool`, one of POOLS, holds.
func held(pool: String) -> int:
	match pool:
		"crown":
			return crown
		"lord":
			return lord
	return house


func put(pool: String, amount: int) -> void:
	touch()
	match pool:
		"crown":
			crown = amount
		"lord":
			lord = amount
		"house":
			house = amount


func total() -> int:
	return crown + lord + house


## The stock of town `burg` to write, begun empty when it has none.
static func edit_of(state: GameState, burg: String) -> TownStock:
	if not state.town_stock.has(burg):
		state.town_stock[burg] = TownStock.new()
	return StateRecord.edit(state.town_stock, burg) as TownStock
