class_name FocusRule
extends WordedRow
## A chief good a manor can work at: a row of data/economy/manor_focus.csv. Which one a manor
## works is the state's (ManorFocus).

var focus_code := ""
var label := ""
var good_code := ""
var any_biome := false                ## any land will do, else one of `biomes`
var biomes: Array[int] = []
var needs_coast := false
var yield_per_1000 := 0.0             ## units a month from 1,000 people on land of value 1
var switch_cost_gold := 0
var transition_ticks := 0             ## the months until a manor turned to it yields in full
var default_on: Array[String] = []    ## the land it is worked on unasked (ManorFocus.default_focus)


static func of(line: CsvLine) -> FocusRule:
	var out := FocusRule.new()
	out.focus_code = line.text("focus_code")
	out.label = line.text("label")
	out.good_code = line.text("good_code")
	out.any_biome = line.text("biomes") == "any"
	if not out.any_biome:
		for id in line.parts("biomes"):
			if not id.is_valid_int():
				line.wrong("biomes", "\"%s\" is no biome's number" % id)
			out.biomes.append(int(id))
	out.needs_coast = line.flag("coast")
	out.yield_per_1000 = line.number("yield_per_1000")
	out.switch_cost_gold = line.whole("switch_cost_gold")
	out.transition_ticks = line.whole("transition_ticks")
	out.default_on = line.parts("default_on")
	return out


func named() -> Variant:
	return said("label", label)
