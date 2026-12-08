class_name CourtSpeech
extends RefCounted
## Who hears the ruler's words and who answers them (spec 2026-09-09 §4).
## The kernel picks the speaker BEFORE the model is called, so the model
## speaks in one persona (root CLAUDE.md, invariant 1). Only someone at the
## player's location may answer or hear (user ruling 2026-08-30: no
## conversations with the absent). Pure functions over the repository and
## the state; `hear` is the one writer (AgentMemory).


## Everyone the words reach: the explicit `audience`, else whoever is at the
## player's location.
static func listeners(repo: DataRepository, state: GameState, audience: Array) -> Array:
	return audience if not audience.is_empty() \
		else LocationSystem.occupants(repo, state, state.current_location)


## Who answers: the character the player faces (`hint`); else someone present
## whose name or seat the text mentions; else the present holder of the seat
## whose topics (council_seats.csv) the text touches; else the Chancellor if
## present; else anyone present; else "" (the herald).
static func speaker_for(repo: DataRepository, state: GameState, text: String, hint: String,
		present: Array) -> String:
	if hint in present:
		return hint
	var lower := text.to_lower()
	for id in present:
		var c: Character = state.characters.get(String(id))
		if c == null or String(id) == "you":
			continue
		for token in c.display_name.split(" ", false):
			if token.length() > 3 and lower.contains(token.to_lower()):
				return String(id)
		if c.seat != "" and lower.contains(c.seat.to_lower()):
			return String(id)
	# A question in a seat's domain goes to that seat's holder when present
	# ("how is my army?" -> the Marshal).
	for seat: String in repo.seats:
		var holder := String(state.council.get(seat, ""))
		if holder == "" or not holder in present:
			continue
		for word in String(repo.seats[seat].get("topics", "")).split("|", false):
			if mentions(lower, word):
				return holder
	var chancellor := String(state.council.get("chancellor", ""))
	if chancellor in present:
		return chancellor
	return String(present[0]) if not present.is_empty() else ""


## True when the reply addressed real characters and none of them heard it.
static func addressed_absent(state: GameState, court_reaction: Dictionary, heard_by: Array) -> bool:
	var named := 0
	for id in court_reaction.get("addressed", []):
		if state.characters.has(String(id)) and String(id) != "you":
			named += 1
			if String(id) in heard_by:
				return false
	return named > 0


## Words spoken aloud by `speaker_id` ("you" for the ruler): everyone who
## heard them remembers them, the speaker included (review finding
## 2026-09-01). A speaker who is no character (the herald, "") is not
## remembered. True when anything was written.
static func hear(repo: DataRepository, state: GameState, speaker_id: String, text: String,
		heard_by: Array) -> bool:
	if speaker_id == "" or (speaker_id != "you" and not state.characters.has(speaker_id)):
		return false
	for id in heard_by:
		AgentMemory.remember(repo, state, String(id), speaker_id, text, heard_by,
			state.current_location, state.tick)
	return not heard_by.is_empty()


## Whole-word match, so "port" does not fire on "important".
static func mentions(lower: String, word: String) -> bool:
	var at := lower.find(word)
	while at >= 0:
		var before_ok := at == 0 or not __is_word_char(lower.unicode_at(at - 1))
		var end := at + word.length()
		var after_ok := end >= lower.length() or not __is_word_char(lower.unicode_at(end))
		if before_ok and after_ok:
			return true
		at = lower.find(word, at + 1)
	return false


static func __is_word_char(c: int) -> bool:
	return (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
