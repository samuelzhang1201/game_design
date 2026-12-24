class_name CourtWords
extends RefCounted
## Who answers a typed order at court, and with what words (Session.submit_free_text).


## One line of the transcript: the speaker's name, and the words, as written or a message.
class Line:
	extends RefCounted

	var speaker := ""
	var text: Variant = ""


	func _init(p_speaker: String, p_text: Variant) -> void:
		speaker = p_speaker
		text = p_text


## The model's words as written, by the one who speaks them.
static func said_by(state: GameState, id: String, words: String) -> Line:
	return Line.new((state.characters[id] as Character).display_name if state.characters.has(id) else "herald", words)


## The herald's note where only the absent were addressed (there are no conversations with the absent).
static func nobody_here(data: DataRepository, state: GameState) -> Line:
	return Line.new("herald", TemplateVoicer.line(data, "converse_no_one", [], state.tick))
