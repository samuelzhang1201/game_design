class_name ConversationBeats
extends RefCounted
## Builds the turn's conversation as a beat queue. Pure - no Nodes. What a beat says
## (`text`) is messages, a list of them said together; the stage words it.

static func build(report: TickReport, state: GameState, data: DataRepository) -> Array:
	var beats: Array = []
	if not report.event.is_empty():
		beats.append({"kind": "event", "portrait_id": "round_table",
			"speaker": "council", "event": report.event})
	# A promise broken or kept (report.promise_events): the wronged/vindicated
	# minister speaks about it, before their (or anyone's) concern/pitch
	# beat, so it reads as the first thing said about them this session.
	for pe in report.promise_events:
		var pid := String(pe.get("character_id", ""))
		if not state.characters.has(pid):
			continue
		var pc: Character = state.characters[pid]
		beats.append({"kind": "minister", "portrait_id": pid,
			"speaker": pc.display_name,
			"text": TemplateVoicer.line(data, "promise_" + String(pe["status"]),
				pc.traits, report.tick),
			"suggestions": []})
	var per_minister := {}   # char_id -> {texts: [], suggestions: []}
	for c in report.concerns:
		var id := _seat_char(c["seat"], state)
		if id == "":
			continue
		var entry: Dictionary = per_minister.get_or_add(id, {"texts": [], "suggestions": []})
		# a concern that carries a date (treasury_months) names it as {day}
		var vars := {"value": MapRegiments.grouped(int(c["value"]))}
		if c.has("line"):   # one past a line names it as {line}
			vars["line"] = MapRegiments.grouped(int(c["line"]))
		if c.has("day"):
			vars["day"] = c["day"]
		if c.has("faction"):   # and one about a faction names it as {faction}
			vars["faction"] = DataRepository.authored(data.factions[c["faction"]], "label")
		entry["texts"].append(TemplateVoicer.line(data, "concern_" + String(c["told"]),
			state.characters[id].traits, report.tick, vars))
	for sug in report.suggestions:
		# Standing-menu fillers raise no topic of their own, so they neither
		# speak a pitch line nor render a reply option here;
		# they stay available on the court screen's order bar.
		if String(sug.get("source", "concern")) == "standing":
			continue
		var id := _seat_char(sug["seat"], state)
		if id == "":
			continue
		var entry: Dictionary = per_minister.get_or_add(id, {"texts": [], "suggestions": []})
		entry["texts"].append(TemplateVoicer.line(data, "pitch_" + String(sug["pitch_key"]),
			state.characters[id].traits, report.tick, {"tradeoff": sug["tradeoff"]}))
		entry["suggestions"].append(sug)
	for seat in state.council:   # seat order = insertion order (deterministic)
		var id: String = state.council[seat]
		if per_minister.has(id):
			beats.append({"kind": "minister", "portrait_id": id,
				"speaker": state.characters[id].display_name,
				"text": per_minister[id]["texts"],
				"suggestions": per_minister[id]["suggestions"]})
	# The summary beat carries no "text" - it's
	# computed at display time by summary_lines below, from whatever has
	# actually happened by the moment the player reaches it (report.outcomes
	# PLUS anything the player just decided earlier in this very
	# conversation via a quick-reply/free-text, which live-appends to
	# state.recent_outcomes).
	beats.append({"kind": "summary", "portrait_id": "round_table", "speaker": "council"})
	return beats

## The ministers this report would have speak, in the order they would —
## the WAR TABLE's seal shows them waiting to be heard.
static func waiting(report: TickReport, state: GameState, data: DataRepository) -> Array[String]:
	var out: Array[String] = []
	if report == null:
		return out
	for b: Dictionary in build(report, state, data):
		var id := String(b.get("portrait_id", ""))
		if String(b.get("kind", "")) == "minister" and state.characters.has(id) and not id in out:
			out.append(id)
	return out

## The councillor who brings the event that waits now before the crown
## (every event waits on the table, its presenter marked, until the
## player clicks them); "" when none waits or nobody can bring it.
static func event_presenter(state: GameState, data: DataRepository) -> String:
	return presenter_of(state.pending_event, state, data)

## The councillor who brings `event`: the holder of event_presenters.csv's seat for
## the event's id, else for its category; failing that (a seat empty, an event the
## table does not name) the holder of the first council_seats.csv seat with
## `presents_events` 1. "" for no event or nobody to bring it.
static func presenter_of(event: Dictionary, state: GameState, data: DataRepository) -> String:
	if event.is_empty():
		return ""
	var event_id := String(event.get("event_id", ""))
	var category := String((data.events_by_id.get(event_id, {}) as Dictionary).get("category", ""))
	for key in [event_id, category]:
		var seat := String(data.event_presenters.get(key, ""))
		var holder := _seat_char(seat, state) if seat != "" else ""
		if holder != "" and state.characters.has(holder):
			return holder
	for seat: String in data.seats:
		if String(data.seats[seat].get("presents_events", "0")) != "1":
			continue
		var id := _seat_char(seat, state)
		if id != "" and state.characters.has(id):
			return id
	return ""

## Composes the summary's lines (messages) at the moment it's shown (called from
## ConversationScene._advance, not from build): last-tick's already-decided
## outcomes (report.outcomes, prefixed once by council_summary_open) followed
## by anything resolved live during THIS conversation (state.recent_outcomes,
## one council_summary_now line each - see ActionSystem.execute, which
## appends there immediately on execution). Idle only when both are empty.
static func summary_lines(report: TickReport, state: GameState, data: DataRepository) -> Array:
	var lines: Array = []
	if not report.outcomes.is_empty():
		lines.append(TemplateVoicer.line(data, "council_summary_open", [], report.tick))
		for o in report.outcomes:
			lines.append(TemplateVoicer.line(data, "council_summary_decision", [],
				report.tick, {"label": o["notes"]}))
	for o in state.recent_outcomes:
		lines.append(TemplateVoicer.line(data, "council_summary_now", [],
			report.tick, {"label": o["notes"]}))
	if lines.is_empty():
		lines.append(TemplateVoicer.line(data, "council_summary_idle", [], report.tick))
	return lines

static func _seat_char(seat: String, state: GameState) -> String:
	return String(state.council.get(seat, ""))
