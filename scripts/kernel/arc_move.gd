class_name ArcMove
extends StateRecord
## Once that one of the chapter's stories moved: an answer of the king's, a new stage, or an
## answer that brought one. A part of ChapterArc, made once and never written.

const ALWAYS: Array[String] = ["tick"]
const SOMETIMES: Array[String] = ["event_id", "choice_id", "stage", "reason"]

var tick := 0
var event_id := ""            # the scene he answered, and what he said; "" where no answer moved it
var choice_id := ""
var stage := ""               # the stage it came to with this; "" where it stayed where it was
var reason: Dictionary = {}   # the message that says why, where no answer does


static func by_answer(month: int, event: String, choice: String, to: String) -> ArcMove:
	var out := ArcMove.new()
	out.tick = month
	out.event_id = event
	out.choice_id = choice
	out.stage = to
	return out


static func to_stage(month: int, to: String, why: Dictionary) -> ArcMove:
	var out := ArcMove.new()
	out.tick = month
	out.stage = to
	out.reason = why
	return out


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES
