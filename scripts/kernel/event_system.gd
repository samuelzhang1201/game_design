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
	var remaining: Array = []
	for sc in state.event_state["scheduled"]:
		var event_id := String(sc["event_id"])
		if not data.events_by_id.has(event_id):
			printerr("EventSystem: scheduled event %s not in events_by_id — dropped" % event_id)
			continue
		remaining.append(sc)
	var pick := -1
	for i in remaining.size():
		if int(remaining[i]["due_tick"]) > state.tick:
			continue
		if pick < 0:
			pick = i
		elif _yields(String(remaining[pick]["event_id"])) and not _yields(String(remaining[i]["event_id"])):
			pick = i
			break
	var due := {}
	if pick >= 0:
		due = remaining.pop_at(pick)
	state.event_state["scheduled"] = remaining
	if not due.is_empty():
		return __fire_due(due, state)
	state.event_state["pity"] = int(state.event_state["pity"]) + 1
	var forced: bool = int(state.event_state["pity"]) > int(data.bal("event_pity_ticks"))
	if not forced and not state.rng.chance(data.bal("event_base_chance")):
		return null
	var pool := eligible(state)
	if pool.is_empty():
		return null
	var weights: Array = pool.map(func(row: Dictionary) -> float: return float(row["weight"]))
	return _fire(String(pool[state.rng.pick_weighted(weights)]["event_id"]), state)

## The ambient events that could fire this month, in the table's order: the
## trigger holds, the cooldown has run out and a `once` event is unspent.
func eligible(state: GameState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in data.events:
		var id := String(row["event_id"])
		if id in state.event_state["once"]:
			continue
		if int(state.event_state["cooldowns"].get(id, -99999)) > state.tick:
			continue
		if TriggerDsl.evaluate(String(row["trigger"]), state, data):
			out.append(row)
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
	var scheduled: Array = state.event_state["scheduled"]
	for effect in effects:
		var deed := effect as EventEffects.Deed
		if deed == null or deed.kind not in ["schedule", "branch"]:
			continue
		for i in scheduled.size():
			if scheduled[i]["event_id"] == deed.about and int(scheduled[i]["due_tick"]) <= state.tick:
				__fire_due(scheduled.pop_at(i), state)
				if state.pending_event != null:
					return
				break
	__open_waiting_beat(state)


## Opens the first due beat that yielded (_yields) in the council that has just answered its
## matter, so its news never waits for a month the chain leaves empty.
func __open_waiting_beat(state: GameState) -> void:
	var scheduled: Array = state.event_state["scheduled"]
	for i in scheduled.size():
		var event_id := String(scheduled[i]["event_id"])
		if _yields(event_id) and int(scheduled[i]["due_tick"]) <= state.tick and data.events_by_id.has(event_id):
			__fire_due(scheduled.pop_at(i), state)
			return

## Opens a scheduled beat, with the note it carries.
func __fire_due(due: Dictionary, state: GameState) -> PendingEvent:
	return _fire(String(due["event_id"]), state, due.get("note", {}))


## Opens the event `event_id`; `note` is said before its scene.
func _fire(event_id: String, state: GameState, note := {}) -> PendingEvent:
	var row: Dictionary = data.events_by_id[event_id]
	# Build choices FIRST to detect if any are eligible
	var event := PendingEvent.of(event_id, String(row["title_key"]), String(row["voice"]))
	event.note = note
	for c in data.event_choices_all():
		if String(c["event_id"]) != event_id:
			continue
		if not _requires_met(String(c.get("requires", "")), state):
			continue
		event.offer(String(c["choice_id"]), DataRepository.authored(c, "label"))
	# If no eligible choices, return null without mutating state
	if event.choices.is_empty():
		printerr("EventSystem: event %s fired with no eligible choices — skipped" % event_id)
		return null
	# Now mutate state
	state.event_state["pity"] = 0
	state.event_state["cooldowns"][event_id] = state.tick + int(row["cooldown_ticks"])
	if String(row["once"]) == "1":
		state.event_state["once"].append(event_id)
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
		if String(c["event_id"]) == event_id and String(c["choice_id"]) == choice_id:
			# Pass the choice's own label as the effects' narration
			# reason (ConversationScene._on_event_choice narrates metric effects
			# via TemplateVoicer — see event_effects.gd).
			var answered := OrderOutcome.OfEvent.new("EVENT_CHOICE", String(c["label"]))
			answered.event_id = event_id
			answered.choice_id = choice_id
			answered.pose = String(c.get("pose", ""))
			answered.effects = EventEffects.apply(String(c["effects"]), state, data,
				DataRepository.authored(c, "label"), DataRepository.ops_line(c, "effects"))
			var sig := {}
			for ax in OpinionDrift.AXES:
				sig[ax] = float(c[ax])
			var all_zero := true
			for ax in OpinionDrift.AXES:
				if sig[ax] != 0.0:
					all_zero = false
			if not all_zero:
				answered.drift = OpinionDrift.apply(data, state, sig, DataRepository.authored(c, "label"))
			state.pending_event = null
			__open_next(state, answered.effects)
			return answered
	return null
