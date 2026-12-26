class_name ArcText
extends WordedRow
## What the CHRONICLE says of a story at one of its stages: a row of data/story/arc_texts.csv.
## Of the rows of one part the first by `order` whose `requires` holds is the one said.

const STANDS := "stands"   ## how things stand
const HELP := "help"       ## what the story wants of the king, and what he can do about it

var arc_id := ""
var stage := ""
var part := ""
var order := 0
var requires := ""     ## TriggerDsl, and only of what the king knows
var figures_of := ""   ## an outcome of the arc whose rule's figures the text names; "" for none
var text := ""


static func of(line: CsvLine) -> ArcText:
	var out := ArcText.new()
	out.arc_id = line.text("arc_id")
	out.stage = line.text("stage")
	out.part = line.text("part")
	out.order = line.whole("order")
	out.requires = line.text("requires")
	out.figures_of = line.text("figures_of")
	out.text = line.text("text")
	return out
