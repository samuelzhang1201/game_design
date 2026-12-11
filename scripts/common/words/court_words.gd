class_name CourtWords
extends RefCounted
## The words for what Session.submit_free_text returns. The session gives the raw
## answer ({speaker_id, text, absent}) and, for a refusal it makes itself, a
## code; this names the speaker and writes the herald's lines.

## Why the kernel refused a typed order, in the court's words. A refusal
## without a code is the model's or the validator's own reason.
static func error_of(res: Dictionary) -> String:
	match String(res.get("refusal", "")):
		"prompt_cap":
			return Words.say(null, null, "ui.court.prompt_cap")
	return Words.text(null, null, res.get("error", ""))


## The reply's speaker and text, for the transcript: {speaker, text}. A reply
## that addressed only the absent (user ruling 2026-08-30: no conversations
## with the absent) is the herald's note.
static func reply(data: DataRepository, state: GameState, raw: Dictionary) -> Dictionary:
	if bool(raw.get("absent", false)):
		return {"speaker": "herald", "text": TemplateVoicer.line_for(data, "converse_no_one", [], state.tick)}
	var id := String(raw.get("speaker_id", ""))
	var name := (state.characters[id] as Character).display_name if state.characters.has(id) else "herald"
	return {"speaker": name, "text": String(raw.get("text", ""))}
