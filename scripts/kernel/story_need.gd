class_name StoryNeed
extends RefCounted
## One way the story is done with a person it needs: a row of data/council/story_people.csv
## (StoryPeople). A person may have several.

var person := ""
var from_tick := 0      ## the first month it can be
var done_when := ""     ## TriggerDsl; `never` needs them for as long as they live


static func of(line: CsvLine) -> StoryNeed:
	var out := StoryNeed.new()
	out.person = line.text("person")
	out.from_tick = line.whole("from_tick")
	out.done_when = line.text("done_when")
	return out
