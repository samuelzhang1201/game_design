extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## data/economy/goods_economy.csv: every good of the pack has a pool, a
## whole-gold price and an integer growth; a good the table does not name takes
## its first tag's default row.

var data: DataRepository

func before_each() -> void:
	data = SuiteData.repo()

func test_every_pack_good_resolves_to_a_pool_and_a_price() -> void:
	var goods: Dictionary = data.world_table("economy", "goods")
	assert_gt(goods.size(), 60, "the pack's goods loaded")
	for code: String in goods:
		var ge := data.goods_economy_of(code)
		assert_gt(ge.price_gold, 0, "%s has a price" % code)
		assert_true(data.goods_economy.has(code), "%s is named in the table, not defaulted" % code)


func test_an_unnamed_good_takes_its_tags_default() -> void:
	var r: DataRepository = DataRepository.new()
	r.goods_economy_defaults = {"military": SuiteData.filled(GoodWorth.new(), {"pool": "strategic", "price_gold": 9, "growth_permille": 4})}
	r.register_table("economy", "goods", {"halberds": {"good_code": "halberds", "tags": "military|luxury"}})
	var ge := r.goods_economy_of("halberds")
	assert_eq(ge.pool, "strategic")
	assert_eq(ge.price_gold, 9)
	assert_eq(ge.growth_permille, 4)
	var none := r.goods_economy_of("nothing")
	assert_eq([none.pool, none.price_gold, none.growth_permille], ["civil", 1, 0])
