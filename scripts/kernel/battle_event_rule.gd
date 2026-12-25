class_name BattleEventRule
extends RefCounted
## Something that can happen in a battle and asks for an answer: a row of
## data/battle/battle_events.csv. Its scene and title are the story's (StorySource), its answers
## BattleChoice.

var event_id := ""
var trigger := ""          ## BattleEvents.__trigger
var art_key := ""
var phase := ""
var weight := 0
var chance_permille := 0
var cooldown_days := 0
var threshold := 0         ## the trigger's


static func of(line: CsvLine) -> BattleEventRule:
	var out := BattleEventRule.new()
	out.event_id = line.text("event_id")
	out.trigger = line.text("trigger")
	out.art_key = line.text("art_key")
	out.phase = line.text("phase")
	out.weight = line.whole("weight")
	out.chance_permille = line.whole("chance_permille")
	out.cooldown_days = line.whole("cooldown_days")
	out.threshold = line.whole("threshold")
	return out
