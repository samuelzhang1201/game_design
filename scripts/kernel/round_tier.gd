class_name RoundTier
extends RefCounted
## How a round of a battle can end: a row of data/battle/battle_outcomes.csv. A blank one costs
## nobody anything.

var tier := ""
var eff_min := 0                  ## it holds from here to under `eff_max` of the round's eff
var eff_max := 0
var attacker_loss_permille := 0   ## of the side's heads
var defender_loss_permille := 0
var wounded_share_permille := 0   ## the part of the loss that is wounded, the rest are dead
var attacker_morale := 0
var defender_morale := 0
var rout := "none"                ## the side that breaks: attacker, defender or none
var siege := ""                   ## what an assault's round does to the siege: repulsed, breach or ""


static func of(line: CsvLine) -> RoundTier:
	var out := RoundTier.new()
	out.tier = line.text("tier")
	out.eff_min = line.whole("eff_min")
	out.eff_max = line.whole("eff_max")
	out.attacker_loss_permille = line.whole("attacker_loss_permille")
	out.defender_loss_permille = line.whole("defender_loss_permille")
	out.wounded_share_permille = line.whole("wounded_share_permille")
	out.attacker_morale = line.whole("attacker_morale")
	out.defender_morale = line.whole("defender_morale")
	out.rout = line.text("rout")
	out.siege = line.text("siege")
	return out


## What `side` ("att" or "def") loses, and how its morale moves.
func loss_permille(side: String) -> int:
	return attacker_loss_permille if side == "att" else defender_loss_permille


func morale(side: String) -> int:
	return attacker_morale if side == "att" else defender_morale
