class_name EventSystem
extends RefCounted
## Rolls and resolves random events. The roll draws from the saved state.rng,
## so headless and UI runs match.

var data: DataRepository

func _init(d: DataRepository) -> void:
	data = d

## The event that waits, opened now when none did; null for none.
func roll(state: GameState) -> PendingEvent:
	if state.pending_event != null:
		return state.pending_event
	# chains first: due scheduled events fire regardless of the random roll.
	# The first due entry in queue order fires, except that a beat the kernel
	# fires off the war, a faction or an ended story (_yields) yields to any other due
	# entry, so the prologue's month-exact chain never slips: the waiting beat
	# opens once that beat is answered (__open_waiting_beat).
	var remaining: Array[EventState.Beat] = []
	for beat in state.event_state.scheduled:
		if not data.events_by_id.has(beat.event_id):
			printerr("EventSystem: scheduled event %s not in events_by_id — dropped" % beat.event_id)
			continue
		if beat.due_tick <= state.tick and __scene_of(beat.event_id, state) == "":
			continue   # settled since it was scheduled
		remaining.append(beat)
	var pick := -1
	for i in remaining.size():
		if remaining[i].due_tick > state.tick:
			continue
		if pick < 0:
			pick = i
		elif _yields(remaining[pick].event_id) and not _yields(remaining[i].event_id):
			pick = i
			break
	var due: EventState.Beat = null
	if pick >= 0:
		due = remaining.pop_at(pick)
	var story := EventState.edit_of(state)
	story.scheduled = remaining
	if due != null:
		return __fire_due(due, state)
	story.pity += 1
	var forced: bool = story.pity > int(data.bal("event_pity_ticks"))
	if not forced and not state.rng.chance(data.bal("event_base_chance")):
		return null
	var pool := eligible(state)
	if pool.is_empty():
		return null
	var weights: Array = pool.map(func(event: StoryEvent) -> float: return event.weight)
	return _fire(pool[state.rng.pick_weighted(weights)].event_id, state)

## The ambient events that could fire this month, in the table's order: the
## trigger holds, the cooldown has run out and a `once` event is unspent.
func eligible(state: GameState) -> Array[StoryEvent]:
	var out: Array[StoryEvent] = []
	for event in data.events:
		var id := event.event_id
		if id in state.event_state.once:
			continue
		if state.event_state.cooldowns.get(id, EventState.NEVER) > state.tick:
			continue
		if TriggerDsl.evaluate(event.trigger, state, data):
			out.append(event)
	return out

## A beat that is not the chain's yields the council's first place to any other
## due beat: a war beat, a faction's demand (FactionSystem.is_beat), or the scene of an
## ended story (ChapterArcs.is_beat).
func _yields(event_id: String) -> bool:
	return event_id.begins_with(DefeatSystem.BEAT_PREFIX) or FactionSystem.is_beat(data, event_id) \
		or ChapterArcs.is_beat(data, event_id)

## Opens the next matter of the council that has just answered one: the beat its
## answer scheduled for this same month (`schedule:<id>:0`, or a branch whose rule
## has no delay), else a due beat that waited (_yields).
func __open_next(state: GameState, effects: Array[Effect]) -> void:
	var scheduled := EventState.edit_of(state).scheduled
	for effect in effects:
		var deed := effect as Effect.Deed
		if deed == null or deed.kind not in ["schedule", "branch"]:
			continue
		for i in scheduled.size():
			if scheduled[i].event_id == deed.about and scheduled[i].due_tick <= state.tick:
				__fire_due(scheduled.pop_at(i), state)
				if state.pending_event != null:
					return
				break
	__open_waiting_beat(state)


## Opens the first due beat that yielded (_yields) in the council that has just answered its
## matter, so its news never waits for a month the chain leaves empty.
func __open_waiting_beat(state: GameState) -> void:
	var scheduled := EventState.edit_of(state).scheduled
	for i in scheduled.size():
		var event_id := scheduled[i].event_id
		if _yields(event_id) and scheduled[i].due_tick <= state.tick and data.events_by_id.has(event_id):
			__fire_due(scheduled.pop_at(i), state)
			return

## Opens a scheduled beat, with the note it carries; null where nothing is left to open.
func __fire_due(due: EventState.Beat, state: GameState) -> PendingEvent:
	var scene := __scene_of(due.event_id, state)
	return _fire(scene, state, due.note) if scene != "" else null


## The scene that a due beat opens as: a branch of the beat's own name (chapter_branches.csv) is
## read as it opens, for what may change between the answer that scheduled it and its month. Its
## rule names the beat itself, another in its place, or nothing ("") for a matter settled since. A
## beat without such a branch opens as itself.
func __scene_of(event_id: String, state: GameState) -> String:
	for rule: BranchRule in data.chapter_branches.get(event_id, []):
		if TriggerDsl.evaluate(rule.requires, state, data):
			return rule.event_id
	return event_id


## Opens the event `event_id`; `note` is said before its scene.
func _fire(event_id: String, state: GameState, note := {}) -> PendingEvent:
	var opened := data.events_by_id[event_id]
	# Build choices FIRST to detect if any are eligible
	var event := PendingEvent.of(event_id, opened.title_key, opened.voice)
	event.note = note
	for c in data.event_choices_all():
		if c.event_id == event_id and _requires_met(c.requires, state):
			event.offer(c.choice_id, c.named())
	# If no eligible choices, return null without mutating state
	if event.choices.is_empty():
		printerr("EventSystem: event %s fired with no eligible choices — skipped" % event_id)
		return null
	# Now mutate state
	var story := EventState.edit_of(state)
	story.pity = 0
	story.cooldowns[event_id] = state.tick + opened.cooldown_ticks
	if opened.once:
		story.once.append(event_id)
	state.pending_event = event
	return event

func _requires_met(requires: String, state: GameState) -> bool:
	if requires.strip_edges() == "":
		return true
	return TriggerDsl.evaluate(requires, state, data)

## The crown's purses and stores, and the lord's own: what an answer pays out of.
const POOLS := ["treasury", "grain", "strategic", "lord_gold", "lord_strategic", "lord_civil"]

## What one answer to an event (`costs`) or one order (ActionSystem.cost_of) would take.
class Cost extends RefCounted:
	## What each pool that would fall loses: pool -> whole amount, in the order of POOLS.
	var paid: Dictionary[String, int] = {}
	## The treasury it would leave, below 0 with the crown in debt.
	var treasury := 0
	## Whether it costs somebody's opinion by name (its `opinion` ops; how the council
	## leans on its politics is not told).
	var minds := false

	## How far below nothing its own gold would leave the treasury, 0 when it does not.
	func short() -> int:
		return maxi(0, -treasury) if paid.has("treasury") else 0

	## The cost of what turned `before` into `after`, its copy, with these `effects`.
	static func between(before: GameState, after: GameState, effects: Array[Effect]) -> Cost:
		var cost := Cost.new()
		for pool: String in POOLS:
			var lost := roundi(float(before.metrics.get(pool, 0.0)) - float(after.metrics.get(pool, 0.0)))
			if lost > 0:
				cost.paid[pool] = lost
		cost.treasury = roundi(float(after.metrics["treasury"]))
		cost.minds = effects.any(func(effect: Effect) -> bool:
			var opinion := effect as Change.OfOpinion
			return opinion != null and opinion.kind == "opinion" and opinion.delta < 0)
		return cost


## What each choice of the pending event would take: choice id -> Cost. Each is answered
## on a copy of the state, so what is told is what apply_choice takes. The live state is
## untouched.
func costs(state: GameState) -> Dictionary[String, Cost]:
	var out: Dictionary[String, Cost] = {}
	if state.pending_event == null:
		return out
	for choice in state.pending_event.choices:
		var id := choice.choice_id
		var after := StateTx.trial(state)
		var answer := apply_choice(id, after)
		if answer == null:
			continue
		out[id] = Cost.between(state, after, answer.effects)
	return out

## Answers the pending event and opens the council's next matter behind it
## (__open_next): `pending_event` may hold that beat when this returns. null when no
## such choice waits.
func apply_choice(choice_id: String, state: GameState) -> OrderOutcome.OfEvent:
	if state.pending_event == null:
		return null
	var event_id := state.pending_event.event_id
	if not state.pending_event.offers(choice_id):
		return null
	for c in data.event_choices_all():
		if c.event_id == event_id and c.choice_id == choice_id:
			# Pass the choice's own label as the effects' narration
			# reason (ConversationScene._on_event_choice narrates metric effects
			# via TemplateVoicer — see event_effects.gd).
			ChapterArcs.before_answer(data, state)
			var answered := OrderOutcome.OfEvent.new("EVENT_CHOICE", data.fill_realms(c.label))
			answered.event_id = event_id
			answered.choice_id = choice_id
			answered.pose = c.pose
			answered.effects = EventEffects.apply(data.fill_realms(c.effects), state, data, c.named(), c.line_of("effects"))
			if c.leans():
				answered.drift = OpinionDrift.apply(data, state, c.leaning, c.named())
				CouncilDebates.open(data, state, answered.action_code, c.named(), c.leaning, answered.drift)
			state.pending_event = null
			ChapterArcs.answered(data, state, event_id, choice_id)
			__open_next(state, answered.effects)
			return answered
	return null
