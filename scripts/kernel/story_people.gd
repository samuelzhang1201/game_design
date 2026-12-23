class_name StoryPeople
extends RefCounted
## The people the story still needs. A commander whose `needed_until`
## (data/army/commanders.csv, a TriggerDsl expression) does not hold yet can be
## wounded in war, as in a duel (BattleParley.is_story_cast), but neither killed
## nor taken: the council scenes speak of them as present. "" needs nobody;
## `never` needs them for as long as they live.


static func needed(repo: DataRepository, state: GameState, person: String) -> bool:
	var until := String((repo.commanders.get(person, {}) as Dictionary).get("needed_until", ""))
	return until != "" and not TriggerDsl.evaluate(until, state, repo)


## Whether `change`, a row {cohort_id, …} of a roster transition, moves somebody needed.
static func moves_needed(repo: DataRepository, state: GameState, change: Dictionary) -> bool:
	var cohort: MilitaryCohort = state.military_cohorts.get(String(change["cohort_id"]))
	return cohort != null and cohort.person_id != "" and needed(repo, state, cohort.person_id)


## Edits the rows {cohort_id, from, to, count} of a unit-wide transfer so that none
## of its deaths is somebody needed: another man of the same unit falls in their
## place, so the unit loses as many. The last man standing is wounded instead.
static func spare_the_dead(repo: DataRepository, state: GameState, changes: Array) -> void:
	for change: Dictionary in changes.duplicate():
		if change["to"] != "dead" or not moves_needed(repo, state, change):
			continue
		var other := __stand_in(state, changes, state.military_cohorts[change["cohort_id"]].unit_code, change["from"])
		if other != "":
			change["cohort_id"] = other
		elif change["from"] == "fit":
			change["to"] = "wounded"
		else:
			changes.erase(change)


## The nameless cohort of `code` with the most men in `from` whom `changes` leaves there; "" for none.
static func __stand_in(state: GameState, changes: Array, code: String, from: String) -> String:
	var left := {}
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage == "active" and cohort.person_id == "":
			left[id] = cohort.count_of(from)
	for change: Dictionary in changes:
		if change["from"] == from and left.has(change["cohort_id"]):
			left[change["cohort_id"]] -= int(change["count"])
	var ids := left.keys()
	ids.sort()
	var best := ""
	for id: String in ids:
		if int(left[id]) > (int(left[best]) if best != "" else 0):
			best = id
	return best
