class_name SoldierQuality
extends RefCounted
## What a commoner or a noble is worth under arms, and costs: a row of data/army/noble_quality.csv
## (MilitaryQuality).

var identity := ""
var power_permille := 0
var discipline_permille := 0
var supply_permille := 0
var wage_per_1000_per_month := 0


static func of(line: CsvLine) -> SoldierQuality:
	var out := SoldierQuality.new()
	out.identity = line.text("identity")
	out.power_permille = line.whole("power_permille")
	out.discipline_permille = line.whole("discipline_permille")
	out.supply_permille = line.whole("supply_permille")
	out.wage_per_1000_per_month = line.whole("wage_per_1000_per_month")
	return out
