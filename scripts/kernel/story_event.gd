class_name StoryEvent
extends RefCounted
## A matter that comes before the council: a row of data/story/events.csv, the pool a month draws
## from, or of data/story/chapter_events.csv, the beats of the chapter, which are opened by name.

var event_id := ""
var category := ""
var trigger := ""          ## TriggerDsl; "never" for a beat
var weight := 0.0          ## its share of the month's draw
var cooldown_ticks := 0    ## the months before it can come again
var once := false          ## it comes once in a reign
var voice := ""
var title_key := ""
var start_tick := -1       ## the month a new reign schedules it for, -1 for none


## Whether it is a beat of the main story, which opens by itself and holds the clock until it is
## answered; an ambient event waits with the councillor who brings it.
func is_story() -> bool:
	return category == "chapter"


static func of(line: CsvLine) -> StoryEvent:
	var out := StoryEvent.new()
	out.event_id = line.text("event_id")
	out.category = line.text("category")
	out.trigger = line.text("trigger")
	out.weight = line.number("weight")
	out.cooldown_ticks = line.whole("cooldown_ticks")
	out.once = line.flag("once")
	out.voice = line.text("voice")
	out.title_key = line.text("title_key")
	if line.has("start_tick") and line.text("start_tick") != "":
		out.start_tick = line.whole("start_tick")
	return out
