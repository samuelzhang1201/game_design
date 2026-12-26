class_name ConversationBeats
extends RefCounted
## Builds the turn's conversation as a queue of beats. Pure - no Nodes.


## One turn on the stage: what stands before the player until they move on. The opening's
## pages are beats too (OpeningNarration.Page).
@abstract class Beat extends RefCounted:
	var portrait_id := "round_table"   ## who faces the player: a character's id, or the round table
	var speaker := "council"           ## who the words are: a person's id, "council" or "herald"; "" is nobody

	## Whether it is one scene, which holds the stage until it is answered.
	func is_authored() -> bool:
		return false


## An event before the crown, with its choices.
class OfEvent extends Beat:
	var event: PendingEvent

	static func of(p_event: PendingEvent) -> OfEvent:
		var beat := OfEvent.new()
		beat.event = p_event
		return beat

	func is_authored() -> bool:
		return true


## A minister speaks, and may offer orders.
class OfMinister extends Beat:
	var text: Variant             ## messages, a list of them said together; the stage words it
	var suggestions: Array = []   ## the reply options
	var is_matter := false        ## what the month gives them to say, worked out again as it comes up (as_it_stands)

	static func of(id: String, p_text: Variant, p_suggestions: Array = []) -> OfMinister:
		var beat := OfMinister.new()
		beat.portrait_id = id
		beat.speaker = id
		beat.text = p_text
		beat.suggestions = p_suggestions
		return beat


## One of the two ministers of a council debate speaks (TalkDebate plays it): first the one
## who approves of what the king did, then the other, who answers.
class OfDebate extends Beat:
	var debate: CouncilDebate
	var is_answer := false   ## the second of the two, under whose words the king rules

	static func of(p_debate: CouncilDebate, who: String) -> OfDebate:
		var beat := OfDebate.new()
		beat.debate = p_debate
		beat.portrait_id = who
		beat.speaker = who
		beat.is_answer = who == p_debate.opposes
		return beat

	func is_authored() -> bool:
		return true


## The council's last word: what came of last month's orders and of this council's. Its lines
## are composed when the player reaches it (summary_lines), so an order given earlier in the
## same conversation is in them.
class OfSummary extends Beat:
	pass


static func build(report: TickReport, state: GameState, data: DataRepository) -> Array[Beat]:
	var beats: Array[Beat] = []
	if report.event != null:
		beats.append(OfEvent.of(report.event))
	# A promise broken or kept (report.promise_events): the wronged/vindicated
	# minister speaks about it, before their (or anyone's) concern/pitch
	# beat, so it reads as the first thing said about them this session.
	for pe in report.promise_events:
		var pid := pe.to
		if not state.characters.has(pid):
			continue
		var pc: Character = state.characters[pid]
		beats.append(OfMinister.of(pid,
			TemplateVoicer.line(data, "promise_" + pe.status, pc.traits, report.tick)))
	var per_minister: Dictionary[String, OfMinister] = {}   # by character id; each text is a list
	var concerns := ConcernScanner.today(state, data, report)
	for c: Dictionary in concerns:
		var id := _seat_char(c["seat"], state)
		if id == "":
			continue
		# a concern that carries a date (treasury_months) names it as {day}
		var vars := {"value": Msg.grouped(int(c["value"]))}
		if c.has("line"):   # one past a line names it as {line}
			vars["line"] = Msg.grouped(int(c["line"]))
		if c.has("day"):
			vars["day"] = c["day"]
		if c.has("faction"):   # and one about a faction names it as {faction}
			vars["faction"] = data.factions[String(c["faction"])].named()
		(__beat_of(id, per_minister).text as Array).append(TemplateVoicer.line(data, "concern_" + String(c["told"]),
			state.characters[id].traits, report.tick, vars))
	for sug: Dictionary in SuggestionGenerator.today(data, state, report, concerns).values():
		# Standing-menu fillers raise no topic of their own, so they neither
		# speak a pitch line nor render a reply option here;
		# they stay available on the court screen's order bar.
		if String(sug.get("source", "concern")) == "standing":
			continue
		var id := _seat_char(sug["seat"], state)
		if id == "":
			continue
		(__beat_of(id, per_minister).text as Array).append(TemplateVoicer.line(data, "pitch_" + String(sug["pitch_key"]),
			state.characters[id].traits, report.tick, {"tradeoff": sug["tradeoff"]}))
		per_minister[id].suggestions.append(sug)
	for seat in state.council:   # seat order = insertion order (deterministic)
		var id: String = state.council[seat]
		if per_minister.has(id):
			beats.append(per_minister[id])
	beats.append(OfSummary.new())
	return beats

## `beat` as it can be said now: a minister's matter is built again from the realm as it is,
## null when nothing is left for them to say; anything else is itself.
static func as_it_stands(beat: OfMinister, report: TickReport, state: GameState, data: DataRepository) -> OfMinister:
	if not beat.is_matter:
		return beat
	for b in build(report, state, data):
		if b is OfMinister and b.is_matter and b.portrait_id == beat.portrait_id:
			return b
	return null


## A council debate: the two of it in turn.
static func of_debate(debate: CouncilDebate) -> Array[Beat]:
	return [OfDebate.of(debate, debate.favours), OfDebate.of(debate, debate.opposes)]

## The one beat of minister `id`, begun when their first line comes.
static func __beat_of(id: String, begun: Dictionary[String, OfMinister]) -> OfMinister:
	if not begun.has(id):
		begun[id] = OfMinister.of(id, [])
		begun[id].is_matter = true
	return begun[id]


## The ministers this report would have speak, in the order they would —
## the WAR TABLE's seal shows them waiting to be heard.
static func waiting(report: TickReport, state: GameState, data: DataRepository) -> Array[String]:
	var out: Array[String] = []
	if report == null:
		return out
	for beat in build(report, state, data):
		if beat is OfMinister and not beat.portrait_id in out:
			out.append(beat.portrait_id)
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
static func presenter_of(event: PendingEvent, state: GameState, data: DataRepository) -> String:
	if event == null:
		return ""
	var known: StoryEvent = data.events_by_id.get(event.event_id)
	var category := known.category if known != null else ""
	for key in [event.event_id, category]:
		var seat := String(data.event_presenters.get(key, ""))
		var holder := _seat_char(seat, state) if seat != "" else ""
		if holder != "" and state.characters.has(holder):
			return holder
	for seat: String in data.seats:
		if not data.seats[seat].presents_events:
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
				report.tick, {"label": o.notes}))
	for o in state.recent_outcomes:
		lines.append(TemplateVoicer.line(data, "council_summary_now", [],
			report.tick, {"label": o.notes}))
	if lines.is_empty():
		lines.append(TemplateVoicer.line(data, "council_summary_idle", [], report.tick))
	if CouncilPhase.begins_to_remind(data, state):
		lines.append(TemplateVoicer.line(data, "council_summary_reminds", [], report.tick))
	return lines

## What a minister says of an order he explains (OrderLessons): messages, said together.
static func lesson_lines(said: OrderLessons.Said, state: GameState, data: DataRepository) -> Array:
	return said.changes + [TemplateVoicer.line(data, "lesson_" + said.lesson, state.characters[said.speaker].traits,
		state.tick, {"months": said.months})]


static func _seat_char(seat: String, state: GameState) -> String:
	return String(state.council.get(seat, ""))
