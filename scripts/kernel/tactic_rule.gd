class_name TacticRule
extends RefCounted
## What a unit does for the whole of a field battle: a row of data/battle/tactics.csv, with what it
## is worth against each other tactic (tactic_matchups.csv).

var tactic := ""
var arm := ""                  ## BattleTactics.FOOT, HORSE or ARCHERS
var stance := ""               ## attack or hold
var attack_permille := 1000
var defence_permille := 1000
var flanked_permille := 1000   ## what is left of its strength while its flank or rear is struck
var needs_open_side := false   ## it can only ride at a foe whose line has one
var rest_days := 0             ## after a ride
var bold_lean := 0             ## how much a bold commander favours it
var against: Dictionary[String, int] = {}   ## the foe's tactic -> per mille of its attack; 1000 for one not here


static func of(line: CsvLine) -> TacticRule:
	var out := TacticRule.new()
	out.tactic = line.text("tactic")
	out.arm = line.text("arm")
	out.stance = line.text("stance")
	out.attack_permille = line.whole("attack_permille")
	out.defence_permille = line.whole("defence_permille")
	out.flanked_permille = line.whole("flanked_permille")
	out.needs_open_side = line.flag("needs_open_side")
	out.rest_days = line.whole("rest_days")
	out.bold_lean = line.whole("bold_lean")
	return out
