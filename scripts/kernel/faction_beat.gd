class_name FactionBeat
extends RefCounted
## A scene a faction brings before the council by itself: a row of data/council/faction_beats.csv.
## FactionSystem says when.

var faction_id := ""
var stage := ""         ## the stage it comes at, or "": it is looked for at every stage
var branch := ""        ## a branch of chapter_branches.csv
var from_tick := 0
var to_tick := 0        ## the last month it may come, 0 for no end
var secret := false     ## the king has to find it out: the faction does not wait for him
var ending := false     ## it closes the faction's story


static func of(line: CsvLine) -> FactionBeat:
	var out := FactionBeat.new()
	out.faction_id = line.text("faction_id")
	out.stage = line.text("stage")
	out.branch = line.text("branch")
	out.from_tick = line.whole("from_tick")
	out.to_tick = line.whole("to_tick") if line.text("to_tick") != "" else 0
	out.secret = line.yes("secret")
	out.ending = line.yes("ending")
	return out


## What Faction.heard keeps it by.
func key() -> String:
	return branch if stage == "" else stage


func in_season(tick: int) -> bool:
	return tick >= from_tick and (to_tick == 0 or tick <= to_tick)
