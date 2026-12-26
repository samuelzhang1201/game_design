class_name ArcStage
extends WordedRow
## What brings a story of the chapter to one of its stages: a row of data/story/arc_stages.csv.

var arc_id := ""
var order := 0
var stage := ""
var requires := ""   ## TriggerDsl, and only of what the king knows (ChapterArcs)
var reason := ""


static func of(line: CsvLine) -> ArcStage:
	var out := ArcStage.new()
	out.arc_id = line.text("arc_id")
	out.order = line.whole("order")
	out.stage = line.text("stage")
	out.requires = line.text("requires")
	out.reason = line.text("reason")
	return out


func explained() -> Variant:
	return said("reason", reason)
