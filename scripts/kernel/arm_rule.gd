class_name ArmRule
extends RefCounted
## How the game treats an arm, in any map pack: its rows of data/army/army_speed.csv,
## army_split.csv, army_clearance.csv, army_scouting.csv and recruitment.csv. What the arm is, is
## the pack's (Arm).

var km_per_day := 0          ## its own march on a road-less day of good order
var clear_m := 0             ## the radius it keeps clear of other units, whole metres
var scout_km := 0            ## how far a marching crown unit sees ahead of it, over arc_deg
var arc_deg := 0
var split: Split             ## null for an arm that no regiment of several arms is split into: the fleet
var hire: Hire               ## null for an arm nobody can recruit


## The units a regiment of several arms becomes: one of each.
class Split:
	extends RefCounted

	var start_ring := 1          ## the first ring round a town it camps on
	var code_word := ""          ## what it adds to the regiment's code, and to its name
	var label_word := ""
	var pooled := false          ## all a kingdom has of it is ONE unit at its capital


	static func of(line: CsvLine) -> Split:
		var out := Split.new()
		out.start_ring = line.whole("start_ring")
		out.code_word = line.text("code_word")
		out.label_word = line.text("label_word")
		out.pooled = line.flag("pooled")
		return out


## What it costs to raise it, in whole gold.
class Hire:
	extends RefCounted

	var commoner_gold := 0
	var noble_gold := 0
	var commander_gold := 0
	var equipment_gold := 0      ## for each gun, ship, horse or kit
	var build_days := 0
	var requires_port := false


	static func of(line: CsvLine) -> Hire:
		var out := Hire.new()
		out.commoner_gold = __not_below_0(line, "commoner_gold")
		out.noble_gold = __not_below_0(line, "noble_gold")
		out.commander_gold = __not_below_0(line, "commander_gold")
		out.equipment_gold = __not_below_0(line, "equipment_gold_per_element")
		out.build_days = __not_below_0(line, "build_days")
		out.requires_port = line.flag("requires_port")
		return out


	static func __not_below_0(line: CsvLine, column: String) -> int:
		var out := line.whole(column)
		if out < 0:
			line.wrong(column, "%d is below 0" % out)
		return out
