class_name MarketGood
extends RefCounted
## What a market holds of a good, and asks for it: a row of a map pack's economy/market_goods.csv
## (MarketSystem.goods_of_market).

var market_id := ""
var good_code := ""
var stock := 0.0
var price := 0.0   ## gold a unit


static func of(line: CsvLine) -> MarketGood:
	var out := MarketGood.new()
	out.market_id = line.text("market_id")
	out.good_code = line.text("good_code")
	out.stock = line.number("stock")
	out.price = line.number("price")
	return out
