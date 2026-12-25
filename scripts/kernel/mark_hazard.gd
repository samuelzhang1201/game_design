class_name MarkHazard
extends RefCounted
## What a mark of the map takes from the supply that passes it: a row of
## data/army/war_mark_hazards.csv.

var type := ""                  ## the mark's type: brigands, pirates
var reach_km := 0.0
var supply_loss_permille := 0


static func of(line: CsvLine) -> MarkHazard:
	var out := MarkHazard.new()
	out.type = line.text("type")
	out.reach_km = line.number("reach_km")
	out.supply_loss_permille = line.whole("supply_loss_permille")
	return out
