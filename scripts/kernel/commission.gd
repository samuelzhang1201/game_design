class_name Commission
extends RefCounted
## Who may command in war, and what: a row of data/army/commanders.csv, by the person's id.

var character_id := ""
var realm_slot := ""             ## the part whose kingdom they serve
var eligible := false
var arms: Array[String] = []     ## the arms they may command
var portrait_key := ""           ## "" for one without a portrait
var priority := 0                ## who is taken first, the lowest before the others
var is_reserve := false          ## taken only when nobody of the active pool is left
var story_cast := false          ## a duel only ever wounds them
var needed_until := ""           ## the condition that ends the story's need of them (StoryPeople)


static func of(line: CsvLine) -> Commission:
	var out := Commission.new()
	out.character_id = line.text("character_id")
	out.realm_slot = line.text("realm_slot")
	out.eligible = line.flag("eligible")
	out.arms = line.parts("unit_kinds")
	out.portrait_key = line.text("portrait_key")
	out.priority = line.whole("reserve_priority")
	out.is_reserve = line.text("pool_role") == "reserve"
	if not out.is_reserve and line.text("pool_role") != "active":
		line.wrong("pool_role", "an officer is active or reserve")
	out.story_cast = line.flag("story_cast")
	out.needed_until = line.text("needed_until")
	return out
