class_name FightFactor
extends RefCounted
## What something makes of an arm's fighting, per mille: a terrain (a row of
## data/army/army_terrain.csv), a town's works (army_town_defence.csv) or the arm it meets
## (army_matchups.csv). A blank one changes nothing.

var defend := 1000
var attack := 1000


static func of(line: CsvLine, defend_column := "defend_permille") -> FightFactor:
	var out := FightFactor.new()
	out.defend = line.whole(defend_column)
	out.attack = line.whole("attack_permille")
	return out


## What `place` makes of `arm` by `table` ("place|arm"), a blank one where it says nothing.
static func at(table: Dictionary[String, FightFactor], place: String, arm: String) -> FightFactor:
	var found: FightFactor = table.get("%s|%s" % [place, arm])
	return found if found != null else FightFactor.new()


## By how the regiment stands: "attack", else "defend".
func by(stance: String) -> int:
	return attack if stance == "attack" else defend
