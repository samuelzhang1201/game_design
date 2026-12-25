class_name FactionLeverage
extends WordedRow
## What the state gives a faction or takes from it: a row of data/council/faction_leverage.csv.

var faction_id := ""
var requires := ""   ## TriggerDsl; it counts while this holds
var power := 0       ## in points, less than 0 where it hurts the faction
var label := ""


static func of(line: CsvLine) -> FactionLeverage:
	var out := FactionLeverage.new()
	out.faction_id = line.text("faction_id")
	out.requires = line.text("requires")
	out.power = line.whole("power")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
