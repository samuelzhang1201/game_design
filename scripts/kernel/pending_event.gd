class_name PendingEvent
extends StateRecord
## The event that waits before the crown (GameState.pending_event), with the answers it was
## opened with. EventSystem opens it and takes it off the table; between the two it is not written.

const ALWAYS: Array[String] = ["event_id", "title_key", "voice", "choices"]
const SOMETIMES: Array[String] = ["note"]

var event_id := ""
var title_key := ""
var voice := ""
var choices: Array[Choice] = []
var note := {}   ## a message said before its scene (what decided an ending); {} for none


## One answer the crown may give.
class Choice extends StateRecord:
	const ALWAYS: Array[String] = ["choice_id", "label"]
	var choice_id := ""
	var label: Variant = ""   ## the table's line, or a message (DataRepository.authored)

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


static func of(p_event_id: String, p_title_key := "", p_voice := "") -> PendingEvent:
	var event := PendingEvent.new()
	event.event_id = p_event_id
	event.title_key = p_title_key
	event.voice = p_voice
	return event


## The id of `event`, "" when none waits.
static func id_of(event: PendingEvent) -> String:
	return event.event_id if event != null else ""


## Adds an answer, while the event is being opened.
func offer(choice_id: String, label: Variant = "") -> void:
	touch()
	var choice := Choice.new()
	choice.choice_id = choice_id
	choice.label = label
	choices.append(choice)


func offers(choice_id: String) -> bool:
	return choices.any(func(choice: Choice) -> bool: return choice.choice_id == choice_id)
