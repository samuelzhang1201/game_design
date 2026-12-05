class_name MilitaryCommanders
extends RefCounted
## A named officer has a one-person noble cohort. Appointment references it;
## changing the appointment never creates, transfers or revives personnel.

static func eligible_for_unit(repo: DataRepository, state: GameState, code: String, person: String) -> bool:
	return not _eligibility(repo, state, code, person).has("error")

static func assign(repo: DataRepository, state: GameState, code: String, person: String, reason: String) -> Dictionary:
	if reason.strip_edges().is_empty():
		return {"error": "An appointment needs a reason."}
	var eligibility := _eligibility(repo, state, code, person)
	if eligibility.has("error"):
		return eligibility
	var roster: Dictionary = state.military_rosters[code]
	var cohort_id := String(eligibility["cohort_id"])
	if roster.get("commander_id", "") == person and roster.get("commander_cohort_id", "") == cohort_id:
		return {"status": "unchanged", "commander_id": person}
	_record(state, roster, person, cohort_id, reason)
	return {"status": "appointed", "commander_id": person}

static func _eligibility(repo: DataRepository, state: GameState, code: String, person: String) -> Dictionary:
	var unit := Units.row(repo, code, state)
	var character: Character = state.characters.get(person) as Character
	var definition: Dictionary = repo.commanders.get(person, {})
	if unit.is_empty() or not state.military_rosters.has(code) or character == null:
		return {"error": "Appointment needs an existing unit and person."}
	var refusal := candidate_error(repo, state, person)
	if refusal != "":
		return {"error": refusal}
	var realm := String(unit.get("kingdom_code", ""))
	if character.kingdom != realm or repo.resolve_realm(String(definition.get("realm_slot", ""))) != realm:
		return {"error": "Commander and unit must belong to the same realm."}
	if not MapObjects.regiment_arm(repo, unit) in String(definition.get("unit_kinds", "")).split("|"):
		return {"error": "This commander is not qualified for the unit's arm."}
	for other: String in state.military_rosters:
		if other != code and state.military_rosters[other].get("commander_id", "") == person:
			return {"error": "This person already commands another unit."}
	var roster: Dictionary = state.military_rosters[code]
	var cohort_id := ""
	for id: String in roster.get("cohort_ids", []):
		var cohort: Dictionary = state.military_cohorts.get(id, {})
		if cohort.get("person_id", "") == person and cohort.get("unit_code", "") == code \
				and cohort.get("identity", "") == "noble" and cohort.get("stage", "") == "active" \
				and int(cohort.get("initial", 0)) == 1 and int(cohort.get("fit", 0)) == 1:
			cohort_id = id
			break
	if cohort_id.is_empty():
		return {"error": "Commander must be a fit, enlisted noble in this unit."}
	return {"cohort_id": cohort_id}

## The next free officer of `realm` qualified for `arm`: the active pool before the reserve, then
## the narrowest qualification (broad officers stay for units lacking specialists), then
## `reserve_priority`, then the id. `taken` holds the people already spoken for.
static func pick(repo: DataRepository, state: GameState, realm: String, arm: String, taken: Dictionary) -> String:
	# the first in that order who may serve: `candidate_error` is asked of the few at the
	# head of the line, never of the whole pool
	for id: String in __order(repo, realm, arm):
		if taken.has(id):
			continue
		if candidate_error(repo, state, id) == "":
			return id
	return ""

## Every officer of `realm` qualified for `arm`, in pick's order. The order is total
## (ties end on the id), so leaving the taken out afterwards keeps it.
static func __order(repo: DataRepository, realm: String, arm: String) -> Array[String]:
	var cache := repo.commander_order_cache
	var bindings := hash(repo.realm_bindings)
	if cache.is_empty() or not is_same(cache["commanders"], repo.commanders) \
			or int(cache["size"]) != repo.commanders.size() or int(cache["bindings"]) != bindings:
		cache = {"commanders": repo.commanders, "size": repo.commanders.size(), "bindings": bindings, "orders": {}}
		repo.commander_order_cache = cache
	var key := realm + "|" + arm
	if cache["orders"].has(key):
		return cache["orders"][key]
	var candidates: Array[String] = []
	for id: String in repo.commanders:
		var definition: Dictionary = repo.commanders[id]
		if repo.resolve_realm(String(definition["realm_slot"])) == realm \
				and arm in String(definition["unit_kinds"]).split("|"):
			candidates.append(id)
	candidates.sort_custom(func(a: String, b: String) -> bool:
		var ad: Dictionary = repo.commanders[a]
		var bd: Dictionary = repo.commanders[b]
		var ar := 1 if ad.get("pool_role", "active") == "reserve" else 0
		var br := 1 if bd.get("pool_role", "active") == "reserve" else 0
		if ar != br:
			return ar < br
		var ac := String(ad["unit_kinds"]).split("|").size()
		var bc := String(bd["unit_kinds"]).split("|").size()
		if ac != bc:
			return ac < bc
		var ap := int(ad.get("reserve_priority", 0))
		var bp := int(bd.get("reserve_priority", 0))
		return a < b if ap == bp else ap < bp)
	cache["orders"][key] = candidates
	return candidates

## Everyone who holds or has held a personnel place, or a command: none of them is free to be
## named again without a fresh paid enlistment.
static func serving(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for cohort: Dictionary in state.military_cohorts.values():
		if String(cohort.get("person_id", "")) != "":
			out[String(cohort.person_id)] = true
	for roster: Dictionary in state.military_rosters.values():
		if String(roster.get("commander_id", "")) != "":
			out[String(roster.commander_id)] = true
	return out

## Recruitment and appointment share the same eligibility gate. In particular,
## the king must never enter a cohort that ordinary surrender can capture.
static func candidate_error(repo: DataRepository, state: GameState, person: String) -> String:
	var character: Character = state.characters.get(person) as Character
	var definition: Dictionary = repo.commanders.get(person, {})
	if character == null or definition.get("eligible", "0") != "1":
		return "This person is not an eligible noble commander."
	if character.category == "player" or character.family_name.is_empty():
		return "This person cannot enlist as military personnel."
	if character.kingdom != repo.resolve_realm(String(definition.get("realm_slot", ""))):
		return "Commander eligibility belongs to another realm."
	if person in state.council.values() or not character.seat.is_empty() or int(character.attributes.get("health", 0)) <= 0:
		return "This person has a conflicting office or cannot serve."
	return MilitaryPopulation.service_refusal(state, person)

## A casualty cannot remain in command. Recovery or release never silently
## restores the appointment; selection is a separate legal decision.
static func clear_unfit(state: GameState, reason: String) -> void:
	var codes := state.military_rosters.keys()
	codes.sort()
	for code: String in codes:
		var roster: Dictionary = state.military_rosters[code]
		var person := String(roster.get("commander_id", ""))
		if person.is_empty():
			continue
		var cohort: Dictionary = state.military_cohorts.get(roster.get("commander_cohort_id", ""), {})
		if int(cohort.get("fit", 0)) != 1 or cohort.get("stage", "") != "active":
			_record(state, roster, "", "", reason)

static func _record(state: GameState, roster: Dictionary, person: String, cohort_id: String, reason: String) -> void:
	if not roster.has("appointments"):
		roster["appointments"] = []
	roster["appointments"].append({"day": state.absolute_day(),
		"from": String(roster.get("commander_id", "")), "to": person, "reason": reason})
	roster["commander_id"] = person
	roster["commander_cohort_id"] = cohort_id
