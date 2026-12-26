class_name TownWorks
extends RefCounted
## What a town's works mean in a siege: a row of data/battle/siege_tactics.csv
## (TownMilitia.works_of_town).

var works := ""           ## town, walls, citadel
var stores_days := 0      ## the food it opens a siege with
var bombard_damage := 0   ## what a day of cannon does to them
var ladder_man_days := 0  ## the work the ladders for them take, 0 for none needed


static func of(line: CsvLine) -> TownWorks:
	var out := TownWorks.new()
	out.works = line.text("works")
	out.stores_days = line.whole("stores_days")
	out.bombard_damage = line.whole("bombard_damage")
	out.ladder_man_days = line.whole("ladder_man_days")
	return out
