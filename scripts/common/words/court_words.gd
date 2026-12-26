class_name CourtWords
extends RefCounted
## Who answers a typed order at court, and with what words (Session.submit_free_text), and
## how what an order or an answer costs is said.


## One line of the transcript: the speaker (a person's id, or a speaker's code), and the words, as written or a message.
class Line:
	extends RefCounted

	var speaker := ""
	var text: Variant = ""


	func _init(p_speaker: String, p_text: Variant) -> void:
		speaker = p_speaker
		text = p_text


## The model's words as written, by the one who speaks them.
static func said_by(state: GameState, id: String, words: String) -> Line:
	return Line.new(id if state.characters.has(id) else "herald", words)


## The herald's note where only the absent were addressed (there are no conversations with the absent).
static func nobody_here(data: DataRepository, state: GameState) -> Line:
	return Line.new("herald", TemplateVoicer.line(data, "converse_no_one", [], state.tick))


## What is said as an order is carried out (`outcome_<code>` in data/council/templates.csv), a message.
static func done(data: DataRepository, state: GameState, code: String) -> Dictionary:
	var said: Variant = TemplateVoicer.line(data, "outcome_" + code, [], state.tick)
	return said if Msg.is_message(said) else Msg.legacy(String(said))


## What each purse pays, a message a purse; none for what costs nothing or is refused (a null cost).
static func paid(cost: EventSystem.Cost) -> Array:
	var lines: Array = []
	if cost == null:
		return lines
	for pool: String in cost.paid:
		var amount := cost.paid[pool]
		lines.append(Msg.make("ui.talk.costs", {"gold": amount}) if pool == "treasury" \
			else Msg.make("ui.talk.costs_from." + pool, {"amount": amount}))
	return lines
