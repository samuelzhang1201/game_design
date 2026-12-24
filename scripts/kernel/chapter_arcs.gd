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


static func settle_month(repo: DataRepository, state: GameState) -> void:
	for arc: String in ids(repo):
		if outcome_of(state, arc) != "":
			continue
		var before: Dictionary[String, int] = {}
		if state.arcs.has(arc):
			before = state.arcs[arc].months_held
		var now: Dictionary[String, int] = {}
		var ending: Dictionary = {}
		for rule: Dictionary in rules_of(repo, arc):
			if not TriggerDsl.evaluate(String(rule["requires"]), state, repo):
				continue
			var outcome := String(rule["outcome"])
			var months := int(rule["run_months"])
			if months > 1:
				now[outcome] = before.get(outcome, 0) + 1
			if ending.is_empty() and state.tick >= int(rule["from_tick"]) and now.get(outcome, 1) >= months:
				ending = rule
		if not ending.is_empty():
			ChapterArc.edit_of(state, arc).end(String(ending["outcome"]), state.tick, repo.authored(ending, "reason"))
		elif now != before:
			ChapterArc.edit_of(state, arc).count(now)


## How the story `arc` ended, "" while it is open.
static func outcome_of(state: GameState, arc: String) -> String:
	return state.arcs[arc].outcome if state.arcs.has(arc) else ""


## Whether every story of the chapter has ended.
static func over(repo: DataRepository, state: GameState) -> bool:
	return ids(repo).all(func(arc: String) -> bool: return outcome_of(state, arc) != "")


## The chapter's stories, in the table's order.
static func ids(repo: DataRepository) -> Array[String]:
	var out: Array[String] = []
	for rule: Dictionary in repo.chapter_arcs:
		if not String(rule["arc_id"]) in out:
			out.append(String(rule["arc_id"]))
	return out


## The rules of one story, by their order.
static func rules_of(repo: DataRepository, arc: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = repo.chapter_arcs.filter(func(rule: Dictionary) -> bool: return rule["arc_id"] == arc)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["order"]) < int(b["order"]))
	return out
