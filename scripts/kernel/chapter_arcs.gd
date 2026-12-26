class_name ChapterArcs
extends RefCounted
## How far the chapter's stories have come, how they end, and when the chapter is over
## (docs/design/PROLOGUE_ACTS.md §1a, §5.2). Every rule of an end is a row of
## data/story/chapter_arcs.csv: an arc, an outcome, the condition (TriggerDsl) that
## brings it, the month it may come from and the months in a row it has to hold.
##
## Once a month an open story takes the outcome of its first rule, by `order`, that
## holds, has held long enough and may come. It keeps it, with the month and the
## rule's reason. The last rule of every story holds always from the chapter's last
## month, so none is open after it. No random number.
##
## A story stands at the stage of the last of its rows in data/story/arc_stages.csv, by
## `order`, that holds, and stays where it is while none does. The rows ask only what the king
## has been told, so nothing else can be read from the record: the scenes he has answered, and the stage
## of a faction he last heard of. With the stage the record keeps what moved the story: the
## answers data/story/arc_moves.csv names, and the changes of stage that no answer brought. An
## answer moves a story, and closes one that it ends, as it is given; the rest waits for
## the month. An ended story moves no more.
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
		__come_on(repo, state, arc)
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


## The king is about to answer a scene: what changed since the month began is not his answer's doing.
static func before_answer(repo: DataRepository, state: GameState) -> void:
	for arc: String in ids(repo):
		if outcome_of(state, arc) == "":
			__come_on(repo, state, arc)


## The king has answered `event_id` with `choice_id`, and what the answer does is done.
static func answered(repo: DataRepository, state: GameState, event_id: String, choice_id: String) -> void:
	for arc: String in ids(repo):
		if outcome_of(state, arc) != "":
			continue
		var to := __new_stage(repo, state, arc)
		if repo.arc_moves.any(func(row: ArcAnswers) -> bool: return row.arc_id == arc and row.has(event_id, choice_id)):
			ChapterArc.edit_of(state, arc).move(ArcMove.by_answer(state.tick, event_id, choice_id, to.stage if to != null else ""))
		else:
			__come_on(repo, state, arc)
		for rule in rules_of(repo, arc):
			if rule.run_months <= 1 and state.tick >= rule.from_tick and TriggerDsl.evaluate(rule.requires, state, repo):
				ChapterArc.edit_of(state, arc).end(rule.outcome, state.tick, rule.explained())
				break


## The story comes to the stage it stands at now, where that is a new one.
static func __come_on(repo: DataRepository, state: GameState, arc: String) -> void:
	var to := __new_stage(repo, state, arc)
	if to != null:
		ChapterArc.edit_of(state, arc).move(ArcMove.to_stage(state.tick, to.stage, __why(repo, state, to)))


## The row that brings `arc` to another stage than the record's; null where it stays.
static func __new_stage(repo: DataRepository, state: GameState, arc: String) -> ArcStage:
	var holds: ArcStage = null
	for row in repo.arc_stages:
		if row.arc_id == arc and (holds == null or row.order > holds.order) \
				and TriggerDsl.evaluate(row.requires, state, repo):
			holds = row
	return holds if holds != null and holds.stage != stage_of(state, arc) else null


## Why the story came to the stage of `row`: a faction's own reason, as far as the king knows
## its log, where the story is a faction's; the row's otherwise.
static func __why(repo: DataRepository, state: GameState, row: ArcStage) -> Dictionary:
	if repo.factions.has(row.arc_id) and state.factions.has(row.arc_id):
		var steps := FactionCourse.known_log(repo, state, row.arc_id).filter(
			func(line: Dictionary) -> bool: return String(line["kind"]) == "stage")
		if not steps.is_empty():
			return steps.back()["reason"]
	return row.explained()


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


## The stage the story `arc` has come to as far as the king knows, "" before it opens.
static func stage_of(state: GameState, arc: String) -> String:
	return state.arcs[arc].stage if state.arcs.has(arc) else ""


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
