class_name OrderLessons
extends RefCounted
## What a minister says of the king's first order of a kind while the council explains
## (COUNCIL_SYSTEM.md, "Scaffolding decay"): what it moved, from the lines that really applied, whom
## it pleased and displeased, and what follows from it (the row's line, which the talk words:
## ConversationBeats.lesson_lines). Nothing is written to the state.

const LEAST := 0.05  ## a figure that moved by less is not worth a word


class Said:
	extends RefCounted
	var kind := ""      ## OrderLesson.kind
	var speaker := ""   ## the person's id
	var changes: Array = []  ## messages: what it moved and whom it pleased; [] when nothing changed yet
	var lesson := ""    ## OrderLesson.lesson: what follows from it
	var months := 0     ## for how long the order cannot be given again


## What is said of `outcome`, null when nothing is: the phase does not explain, the order has no
## row, it was refused, it is not the first of its kind, or nobody sits at the council. `known` is when each kind
## was last given, as it was before this order. The minister who proposed it this month speaks,
## else the row's.
static func of(data: DataRepository, state: GameState, report: TickReport, known: Dictionary, outcome: OrderOutcome) -> Said:
	if not outcome.ok or not CouncilPhase.of(data, state).explains:
		return null
	var row := row_of(data, outcome.action_code, outcome.params)
	if row == null or known.has(row.kind()):
		return null
	var seat := ConcernScanner.speaker(state, data, __proposer(report, outcome, row.seat))
	if not state.council.has(seat):
		return null
	var said := Said.new()
	said.kind = row.kind()
	said.speaker = state.council[seat]
	said.changes = __moved(data, state, outcome) + __judged(state, outcome, said.speaker)
	said.lesson = row.lesson
	said.months = data.actions[row.order].cooldown_ticks
	return said


## The row that explains such an order, null when none does.
static func row_of(data: DataRepository, action_code: String, params: Dictionary) -> OrderLesson:
	for row in data.order_lessons:
		if row.fits(action_code, params):
			return row
	return null


static func __proposer(report: TickReport, outcome: OrderOutcome, otherwise: String) -> String:
	if report != null:
		var key := SuggestionGenerator.order_key(ActionRequest.make(outcome.action_code, outcome.params))
		for sug: Dictionary in report.suggestions:
			if SuggestionGenerator.order_key(sug["request"]) == key:
				return String(sug["seat"])
	return otherwise


## The realm's figures the order moved, each once and in the order they moved; [] when none did.
static func __moved(data: DataRepository, state: GameState, outcome: OrderOutcome) -> Array:
	var sums: Dictionary[String, float] = {}
	for effect in outcome.effects:
		var change := effect as Change.OfMetric
		if change != null and change.regiment == "" and state.metrics.has(change.metric):
			sums[change.metric] = sums.get(change.metric, 0.0) + change.delta
	var items: Array = []
	for metric in sums:
		var by := absf(sums[metric])
		if by < LEAST:
			continue
		items.append(Msg.make("court.lesson.up" if sums[metric] > 0.0 else "court.lesson.down",
			{"field_lower": WorldField.label_of(data, "metrics." + metric),
				"num": Msg.grouped(roundi(by)) if is_equal_approx(by, roundf(by)) else "%.1f" % by}))
	return [] if items.is_empty() else [Msg.make("court.lesson.moved", {"items": items})]


## Whom the order pleased most, and whom it displeased most, beside the one who speaks.
static func __judged(state: GameState, outcome: OrderOutcome, speaker: String) -> Array:
	var sums: Dictionary[String, float] = {}
	for effect: Effect in outcome.effects + (outcome.drift as Array):
		var change := effect as Change.OfOpinion
		if change != null and change.to == "" and change.character_id != speaker and state.characters.has(change.character_id):
			sums[change.character_id] = sums.get(change.character_id, 0.0) + change.delta
	var most := ""
	var least := ""
	for id in sums:
		if sums[id] > (sums[most] if most != "" else 0.0):
			most = id
		if sums[id] < (sums[least] if least != "" else 0.0):
			least = id
	var out: Array = []
	if most != "":
		out.append(Msg.make("court.lesson.pleased", {"character": most}))
	if least != "":
		out.append(Msg.make("court.lesson.displeased", {"character": least}))
	return out
