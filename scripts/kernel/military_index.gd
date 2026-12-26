class_name MilitaryIndex
extends RefCounted
## Who is enlisted in which cohort: person id -> cohort ids, derived from
## state.military_cohorts and never saved. Asking it replaces a scan
## of every cohort (MilitaryPopulation.service_refusal would cost ~0.5 ms a call, asked
## for each candidate officer and twice a substep for each marching commander).
##
## The index is rebuilt when the cohorts table is another object or another
## size than it was built from. The writers of cohort ids (MilitaryRoster,
## MilitaryReorganization, MilitaryBootstrap, TownMilitia) report each write:
## `added` and `removed` keep it current, `invalidate` drops it. Every answer is checked against the cohort
## itself, so an entry that no longer holds the person is never returned.


## The ids of the cohorts that hold `person`, in no particular order.
static func cohorts_of(state: GameState, person: String) -> Array:
	var out: Array = []
	for id: String in __by_person(state).get(person, []):
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if cohort != null and cohort.person_id == person:
			out.append(id)
	return out


## Drop the index; the next question rebuilds it.
static func invalidate(state: GameState) -> void:
	state.military_index = {}


## Cohort `id` was just written to state.military_cohorts: added, or an
## existing id given a new record. Keeps a current index current; an index
## already out of date is dropped instead. An entry the write made stale stays
## listed: cohorts_of checks every id against the table.
static func added(state: GameState, id: String) -> void:
	var cache := state.military_index
	var size := state.military_cohorts.size()
	if cache.is_empty() or not is_same(cache["cohorts"], state.military_cohorts) \
			or not int(cache["size"]) in [size - 1, size]:
		invalidate(state)
		return
	cache["size"] = size
	var person := state.military_cohorts[id].person_id
	if person != "":
		if not cache["by_person"].has(person):
			cache["by_person"][person] = []
		if not id in cache["by_person"][person]:
			cache["by_person"][person].append(id)


## A cohort was just erased from state.military_cohorts. Its id may stay listed:
## cohorts_of checks every id against the table.
static func removed(state: GameState) -> void:
	var cache := state.military_index
	if cache.is_empty() or not is_same(cache["cohorts"], state.military_cohorts) \
			or int(cache["size"]) != state.military_cohorts.size() + 1:
		invalidate(state)
		return
	cache["size"] = state.military_cohorts.size()


static func __by_person(state: GameState) -> Dictionary:
	var cache := state.military_index
	if cache.is_empty() or not is_same(cache["cohorts"], state.military_cohorts) \
			or int(cache["size"]) != state.military_cohorts.size():
		var by_person := {}
		for id: String in state.military_cohorts:
			var person := state.military_cohorts[id].person_id
			if person == "":
				continue
			if not by_person.has(person):
				by_person[person] = []
			by_person[person].append(id)
		cache = {"cohorts": state.military_cohorts, "size": state.military_cohorts.size(), "by_person": by_person}
		state.military_index = cache
	return cache["by_person"]


## Whether `person` is dead: of age or illness (Character.is_dead), or on the
## field, where only the place on the roster records it.
static func is_dead(state: GameState, person: String) -> bool:
	var c: Character = state.characters.get(person)
	return c != null and (c.is_dead() or cohorts_of(state, person).any(
		func(id: String) -> bool: return state.military_cohorts[id].dead > 0))


## Whether an enemy holds `person` prisoner.
static func is_captive(state: GameState, person: String) -> bool:
	return cohorts_of(state, person).any(func(id: String) -> bool:
		return state.military_cohorts[id].captured_current > 0)
