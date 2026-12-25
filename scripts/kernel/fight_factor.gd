class_name FightFactor
extends RefCounted
## What a place makes of an arm's fighting, per mille: a row of data/army/army_terrain.csv (a
## terrain) or of data/army/army_town_defence.csv (a town's works). A blank one changes nothing.

var defend := 1000
var attack := 1000


static func of(line: CsvLine) -> FightFactor:
	var out := FightFactor.new()
	out.defend = line.whole("defend_permille")
	out.attack = line.whole("attack_permille")
	return out


## What `place` makes of `arm` by `table` ("place|arm"), a blank one where it says nothing.
static func at(table: Dictionary[String, FightFactor], place: String, arm: String) -> FightFactor:
	var found: FightFactor = table.get("%s|%s" % [place, arm])
	return found if found != null else FightFactor.new()


## By how the regiment stands: "attack", else "defend".
func by(stance: String) -> int:
	return attack if stance == "attack" else defend
