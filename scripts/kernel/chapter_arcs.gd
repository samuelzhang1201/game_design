class_name ChapterArcs
extends RefCounted
## How the chapter's stories end, and when the chapter is over
## (docs/design/PROLOGUE_ACTS.md §1a, §5.2). Every rule is a row of
## data/story/chapter_arcs.csv: an arc, an outcome, the condition (TriggerDsl) that
## brings it, the month it may come from and the months in a row it has to hold.
##
## Once a month an open story takes the outcome of its first rule, by `order`, that
## holds, has held long enough and may come. It keeps it, with the month and the
## rule's reason. The last rule of every story holds always from the chapter's last
## month, so none is open after it. No random number.
##
## An ended story may have a scene of its own (data/story/arc_beats.csv): its branch opens
## one, in the month the row names or the first after the ending, once. The row whose arc
## is `all` is the chapter's close: its branch opens once every story has ended and no beat
## of the chain is still to come. That it has opened is read from the events themselves
## (`event_state`), so the save keeps nothing more for it.

## The arc of the row that waits for every story.
const ALL := "all"


static func settle_month(repo: DataRepository, state: GameState) -> void:
	for arc: String in ids(repo):
		if outcome_of(state, arc) != "":
			continue
		var before: Dictionary[String, int] = {}
		if state.arcs.has(arc):
			before = state.arcs[arc].months_held
		var now: Dictionary[String, int] = {}
		var ending: ArcEnding = null
		for rule in rules_of(repo, arc):
			if not TriggerDsl.evaluate(rule.requires, state, repo):
				continue
			if rule.run_months > 1:
				now[rule.outcome] = before.get(rule.outcome, 0) + 1
			if ending == null and state.tick >= rule.from_tick and now.get(rule.outcome, 1) >= rule.run_months:
				ending = rule
		if ending != null:
			ChapterArc.edit_of(state, arc).end(ending.outcome, state.tick, ending.explained())
		elif now != before:
			ChapterArc.edit_of(state, arc).count(now)
	__tell(repo, state)


static func __tell(repo: DataRepository, state: GameState) -> void:
	for beat in repo.arc_beats:
		var arc := beat.arc_id
		if state.tick < beat.from_tick:
			continue
		if arc == ALL:
			if over(repo, state) and not __chain_goes_on(repo, state) and not __opened(repo, state, beat.branch):
				EventEffects.apply("branch:" + beat.branch, state, repo)
			continue
		if outcome_of(state, arc) == "" or state.arcs[arc].told > 0:
			continue
		EventEffects.apply("branch:" + beat.branch, state, repo)
		ChapterArc.edit_of(state, arc).tell(state.tick)


## Whether a beat of the chain is to come in a later month. The war's beats are not the chain's.
static func __chain_goes_on(repo: DataRepository, state: GameState) -> bool:
	return state.event_state.scheduled.any(func(beat: EventState.Beat) -> bool:
		var event: StoryEvent = repo.events_by_id.get(beat.event_id)
		return beat.due_tick > state.tick and event != null and event.category == "chapter" \
			and not beat.event_id.begins_with(DefeatSystem.BEAT_PREFIX))


## Whether one of the branch's beats waits for its council or has come before one.
static func __opened(repo: DataRepository, state: GameState, branch: String) -> bool:
	var known: Array = state.event_state.once + state.event_state.scheduled.map(
		func(beat: EventState.Beat) -> String: return beat.event_id)
	return known.any(func(event_id: String) -> bool: return repo.branch_opens(branch, event_id))


## Whether the event is the scene of an ended story, or the first page of the chapter's close.
static func is_beat(repo: DataRepository, event_id: String) -> bool:
	return repo.arc_beats.any(func(beat: ArcBeat) -> bool: return repo.branch_opens(beat.branch, event_id))


## How the story `arc` ended, "" while it is open.
static func outcome_of(state: GameState, arc: String) -> String:
	return state.arcs[arc].outcome if state.arcs.has(arc) else ""


## Whether every story of the chapter has ended.
static func over(repo: DataRepository, state: GameState) -> bool:
	return ids(repo).all(func(arc: String) -> bool: return outcome_of(state, arc) != "")


## The chapter's stories, in the table's order.
static func ids(repo: DataRepository) -> Array[String]:
	var out: Array[String] = []
	for rule in repo.chapter_arcs:
		if not rule.arc_id in out:
			out.append(rule.arc_id)
	return out


## The rules of one story, by their order.
static func rules_of(repo: DataRepository, arc: String) -> Array[ArcEnding]:
	var out := repo.chapter_arcs.filter(func(rule: ArcEnding) -> bool: return rule.arc_id == arc)
	out.sort_custom(func(a: ArcEnding, b: ArcEnding) -> bool: return a.order < b.order)
	return out
