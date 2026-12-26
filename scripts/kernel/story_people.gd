class_name StoryPeople
extends RefCounted
## The people the story still needs (data/council/story_people.csv): the council scenes speak of
## them as present. A commander among them can be wounded in war, as in a duel
## (BattleParley.is_story_cast), but neither killed nor taken. The story is done with a person as
## soon as one of their rows holds; somebody without a row it does not need.


static func needed(repo: DataRepository, state: GameState, person: String) -> bool:
	return repo.story_needs.has(person) and not repo.story_needs[person].any(func(need: StoryNeed) -> bool:
		return state.tick >= need.from_tick and TriggerDsl.evaluate(need.done_when, state, repo))


## Whether `move` moves somebody needed.
static func moves_needed(repo: DataRepository, state: GameState, move: MenMove.OfCohort) -> bool:
	var cohort: MilitaryCohort = state.military_cohorts.get(move.cohort_id)
	return cohort != null and cohort.person_id != "" and needed(repo, state, cohort.person_id)


## Edits the moves of a unit-wide transfer so that none
## of its deaths is somebody needed: another man of the same unit falls in their
## place, so the unit loses as many. The last man standing is wounded instead.
static func spare_the_dead(repo: DataRepository, state: GameState, moves: Array[MenMove.OfCohort]) -> void:
	for move: MenMove.OfCohort in moves.duplicate():
		if move.to != "dead" or not moves_needed(repo, state, move):
			continue
		var other := __stand_in(state, moves, state.military_cohorts[move.cohort_id].unit_code, move.from)
		if other != "":
			move.take_from(other)
		elif move.from == "fit":
			move.spare()
		else:
			moves.erase(move)


## The nameless cohort of `code` with the most men in `from` whom `moves` leave there; "" for none.
static func __stand_in(state: GameState, moves: Array[MenMove.OfCohort], code: String, from: String) -> String:
	var left := {}
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage == "active" and cohort.person_id == "":
			left[id] = cohort.count_of(from)
	for move in moves:
		if move.from == from and left.has(move.cohort_id):
			left[move.cohort_id] -= move.count
	var ids := left.keys()
	ids.sort()
	var best := ""
	for id: String in ids:
		if int(left[id]) > (int(left[best]) if best != "" else 0):
			best = id
	return best
