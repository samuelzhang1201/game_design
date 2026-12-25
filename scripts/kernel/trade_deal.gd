class_name TradeDeal
extends RefCounted
## What one party of the starting world sells another every month: a row of a map pack's
## economy/deals.csv (MarketSystem, WarEconomy).

const MARKET := "market"

var seller_type := ""   ## "market" or "burg", as `buyer_type`
var seller := ""
var buyer_type := ""
var buyer := ""
var good := ""
var units := 0.0
var price := 0.0        ## gold a unit


static func of(line: CsvLine) -> TradeDeal:
	var out := TradeDeal.new()
	out.seller_type = line.text("seller_type")
	out.seller = line.text("seller")
	out.buyer_type = line.text("buyer_type")
	out.buyer = line.text("buyer")
	out.good = line.text("good_code")
	out.units = line.number("units")
	out.price = line.number("price")
	return out


## Its gold a month.
func worth() -> float:
	return units * price
