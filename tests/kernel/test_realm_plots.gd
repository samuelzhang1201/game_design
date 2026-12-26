extends GutTest
## Plots (ECONOMY_SYSTEM.md §7): a Rival or Enemy realm with money to spare
## pays the house with the lowest regard in ForeignCourts.settle_month, and a
## spymaster of skill finds who paid and who was paid.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	ForeignCourts.ensure(data, s)
	s.closed_routes = data.kingdoms.keys()

func _plots() -> Array:
	var out: Array = []
	for family: String in s.houses:
		for e in s.houses[family].log:
			if e.kind in [HouseBook.PLOT, HouseBook.PLOT_FOUND]:
				out.append([family, e])
	return out

func _path() -> String:
	return "economy.kingdoms.corwyn.treasury"

## Corwyn at war with `extra` gold above its line; returns the paid house.
func _enemy_with_money(extra: int) -> String:
	ForeignRealm.edit_of(s, "corwyn").band = "Enemy"
	ForeignRealm.edit_of(s, "corwyn").standing = -80
	var line := int(data.bal("plot_spare_months")) * ForeignCourts.month_income(data, s, "corwyn")
	var have := int(WorldFigures.value_of(data, s, _path()))
	WorldLedger.apply(data, s, _path(), float(line + extra - have), Msg.make("realm.reason.gift", {"kingdom": "corwyn", "gold": 0}), "test")
	var families := HouseContract.houses(data, s)
	var regards := HouseContract.regards(data, s, families)
	var low: String = families[0]
	for f: String in families:
		if regards[f] < regards[low]:
			low = f
	return low

func test_no_realm_plots_at_the_opening() -> void:
	for i in 12:
		ForeignCourts.settle_month(data, s)
	assert_true(_plots().is_empty())

func test_an_enemy_with_money_pays_the_house_with_the_lowest_regard() -> void:
	var low := _enemy_with_money(1000)
	var purse := s.houses[low].purse
	var memory := s.houses[low].memory
	ForeignCourts.settle_month(data, s)
	var gold := 1000 * int(data.bal("plot_permille")) / 1000
	assert_eq(s.houses[low].purse, purse + gold)
	assert_eq(s.houses[low].memory, memory + int(data.bal("plot_memory")))
	var plots := _plots()
	assert_eq(plots.size(), 1)
	assert_eq(plots[0][0], low)
	assert_eq(int(plots[0][1].delta), gold, "the line shows the purse's gold, not the memory")

func test_a_skilled_spymaster_finds_it_and_names_both() -> void:
	var low := _enemy_with_money(1000)
	s.characters[s.council["spymaster"]].skills["sk_intrigue"] = int(data.bal("plot_find_skill"))
	ForeignCourts.settle_month(data, s)
	assert_eq(_plots()[0][1].kind, HouseBook.PLOT_FOUND)
	var letters: Array = s.missives.filter(func(m: Missive) -> bool: return m.kind == "plot")
	assert_eq(letters.size(), 1)
	assert_eq((letters[0].title as Dictionary)["params"]["kingdom"], "corwyn")
	assert_eq((letters[0].facts[0].told() as Dictionary)["params"]["house"], low)

func test_an_unfound_plot_hides_its_reason_on_the_house_page() -> void:
	var low := _enemy_with_money(1000)
	s.characters[s.council["spymaster"]].skills["sk_intrigue"] = int(data.bal("plot_find_skill")) - 1
	ForeignCourts.settle_month(data, s)
	assert_eq(_plots()[0][1].kind, HouseBook.PLOT)
	assert_true(s.missives.filter(func(m: Missive) -> bool: return m.kind == "plot").is_empty())
	var card := MapCards.house_card(data, s, low)
	var reasons: Array = card.facts.map(func(f: FactCard.Fact) -> Variant: return f.label)
	assert_true(reasons.any(func(r: Variant) -> bool: return Msg.is_message(r) and r["key"] == "house.reason.unknown"))
	assert_false(reasons.any(func(r: Variant) -> bool: return Msg.is_message(r) and r["key"] == "house.reason.plot"))
