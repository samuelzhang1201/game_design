class_name FactionDemand
extends RefCounted
## A law a faction wants: a row of data/council/faction_demands.csv. What it asks for now is the
## first of its rows that is not met (FactionOrders.demand).

var faction_id := ""
var unmet := ""   ## TriggerDsl; it holds until the king has granted it
var law := ""
var value := ""


static func of(line: CsvLine) -> FactionDemand:
	var out := FactionDemand.new()
	out.faction_id = line.text("faction_id")
	out.unmet = line.text("unmet")
	out.law = line.text("law")
	out.value = line.text("value")
	return out
