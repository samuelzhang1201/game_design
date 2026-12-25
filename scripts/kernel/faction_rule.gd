class_name FactionRule
extends WordedRow
## A faction the story knows: a row of data/council/factions.csv. How it stands and who stands
## in it is the state's (Faction).

var faction_id := ""
var label := ""
var leader := ""           ## a person's id
var stage_cap := 0         ## the highest rank of a stage it may stand at
var enforced_by := ""      ## TriggerDsl; while it holds, its houses pay their dues and read out the decrees
var bargain_after := ""    ## the stage whose beat tells the king what it wants; he can deal with it from then on


static func of(line: CsvLine) -> FactionRule:
	var out := FactionRule.new()
	out.faction_id = line.text("faction_id")
	out.label = line.text("label")
	out.leader = line.text("leader")
	out.stage_cap = line.whole("stage_cap")
	out.enforced_by = line.text("enforced_by")
	out.bargain_after = line.text("bargain_after")
	return out


func named() -> Variant:
	return said("label", label)
