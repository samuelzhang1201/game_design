class_name CourtWords
extends RefCounted
## The words for what Session.submit_free_text returns. The session gives the raw
## answer ({speaker_id, text, absent}) and, for a refusal it makes itself, a
## code; this names the speaker and picks the herald's lines, as messages.

## Why the kernel refused a typed order: a message. A refusal without a code is
## the model's or the validator's own reason, as it stands.
static func error_of(res: Dictionary) -> Variant:
	match String(res.get("refusal", "")):
		"prompt_cap":
			return Msg.make("ui.court.prompt_cap")
	return res.get("error", "")


## The reply's speaker and text, for the transcript: {speaker, text} — the model's
## words as written, or the herald's line, a message. A reply
## that addressed only the absent (there are no conversations with the absent)
## is the herald's note.
static func reply(data: DataRepository, state: GameState, raw: Dictionary) -> Dictionary:
	if bool(raw.get("absent", false)):
		return {"speaker": "herald", "text": TemplateVoicer.line(data, "converse_no_one", [], state.tick)}
	var id := String(raw.get("speaker_id", ""))
	var name := (state.characters[id] as Character).display_name if state.characters.has(id) else "herald"
	return {"speaker": name, "text": String(raw.get("text", ""))}
