class_name EventChoice
extends WordedRow
## One answer to a matter before the council: a row of data/story/event_choices.csv or
## data/story/chapter_event_choices.csv.

var event_id := ""
var choice_id := ""
var label := ""
var leaning: Dictionary[String, float] = {}   ## where it stands on AuthoredPerson.AXES
var effects := ""    ## EventEffects' ops
var requires := ""   ## TriggerDsl; "" for an answer always offered
var pose := ""       ## how who brought the matter takes it (the optional column `pose`)


static func of(line: CsvLine) -> EventChoice:
	var out := EventChoice.new()
	out.event_id = line.text("event_id")
	out.choice_id = line.text("choice_id")
	out.label = line.text("label")
	out.leaning = ActionSignature.leaning_in(line)
	out.effects = line.text("effects")
	out.requires = line.text("requires")
	if line.has("pose"):
		out.pose = line.text("pose")
	return out


## Whether it takes a stand on any axis.
func leans() -> bool:
	return leaning.values().any(func(stand: float) -> bool: return stand != 0.0)


func named() -> Variant:
	return said("label", label)
