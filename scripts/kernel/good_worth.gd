class_name GoodWorth
extends RefCounted
## What a unit of a good is worth to the realm: a row of data/economy/goods_economy.csv, or of
## goods_economy_defaults.csv for the goods of a tag. A good neither names is civil at 1 gold.

const POOLS: Array[String] = ["civil", "strategic"]

var pool := "civil"         ## which of the lord's stores it goes into
var price_gold := 1
var growth_permille := 0    ## what its output grows by in a month


static func of(line: CsvLine) -> GoodWorth:
	var out := GoodWorth.new()
	out.pool = line.text("pool")
	out.price_gold = line.whole("price_gold")
	out.growth_permille = line.whole("growth_permille")
	if not out.pool in POOLS:
		line.wrong("pool", "\"%s\" is no store of the lord's" % out.pool)
	return out
