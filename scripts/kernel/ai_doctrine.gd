class_name AiDoctrine
extends RefCounted
## How a host of the enemy makes war: a row of data/battle/ai_doctrines.csv, by the host's role.
## A blank one wants nothing.

## The ways to take a town that a doctrine shares its men out to.
const SIEGE_TACTICS := ["blockade", "mine", "bombard", "ladders", "engines"]

var role := ""
var greed_permille := 0           ## of a target's value
var caution_permille := 0         ## of its defence
var dist_cost := 0                ## gold a day's march counts against it
var engage_odds_permille := 0     ## the odds from which it takes a battle
var retreat_morale := 0
var town_bonus := 0               ## gold a town is worth to it beyond its value
var target_kinds: Array[String] = []
var relief_bonus := 0              ## gold it is worth to relieve a besieged town of its realm, beyond the town's value
var leave_after_days := 0         ## it goes home after them, 0 for never
var muster_days := 0              ## it gathers so long at its camp, at first and whenever it has come home (EnemyMuster)
var muster_morale := 0            ## and until its columns have this much heart
var comes_again := 0              ## how many times it sets out again after it came home, -1 for always
var hold_days := 0                ## how long it stays in a town it took, 0 for good
var garrison_permille := 0        ## the men it leaves there
var siege_shares: Dictionary[String, int] = {}   ## a tactic of AiDoctrine.SIEGE_TACTICS -> the men it gets
var storm_odds_permille := 0      ## the odds from which it storms a town
var storm_rest_days := 0          ## of siege before its first storm, and between two


static func of(line: CsvLine) -> AiDoctrine:
	var out := AiDoctrine.new()
	out.role = line.text("role")
	out.greed_permille = line.whole("greed_permille")
	out.caution_permille = line.whole("caution_permille")
	out.dist_cost = line.whole("dist_cost")
	out.engage_odds_permille = line.whole("engage_odds_permille")
	out.retreat_morale = line.whole("retreat_morale")
	out.town_bonus = line.whole("town_bonus")
	out.target_kinds = line.parts("target_kinds")
	out.relief_bonus = line.whole("relief_bonus")
	out.leave_after_days = line.whole("leave_after_days")
	out.muster_days = line.whole("muster_days")
	out.muster_morale = line.whole("muster_morale")
	out.comes_again = line.whole("comes_again")
	out.hold_days = line.whole("hold_days")
	out.garrison_permille = line.whole("garrison_permille")
	for tactic: String in AiDoctrine.SIEGE_TACTICS:
		out.siege_shares[tactic] = line.whole("siege_%s_permille" % tactic)
	out.storm_odds_permille = line.whole("storm_odds_permille")
	out.storm_rest_days = line.whole("storm_rest_days")
	return out
