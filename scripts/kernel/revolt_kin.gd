class_name RevoltKin
extends RefCounted
## Somebody who leaves the court with a rebel without standing in his faction: a row of
## data/council/revolt_kin.csv (Revolts).

var faction_id := ""
var person := ""
var goes_with := ""   ## the member they follow
var requires := ""    ## TriggerDsl; they go where it holds on the day of the rising


static func of(line: CsvLine) -> RevoltKin:
	var out := RevoltKin.new()
	out.faction_id = line.text("faction_id")
	out.person = line.text("person")
	out.goes_with = line.text("goes_with")
	out.requires = line.text("requires")
	return out
