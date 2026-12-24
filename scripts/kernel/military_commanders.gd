class_name MilitaryCommanders
extends RefCounted
## A named officer has a one-person noble cohort. Appointment references it;
## changing the appointment never creates, transfers or revives personnel.


## Whether a person may command a unit, and his place in it.
class Eligible:
	extends Answer

	## The cohort that is his; "" where he may not.
	var cohort_id := ""


	static func not_for(why: Dictionary) -> Eligible:
		var none := Eligible.new()
		none.error = why
		return none


static func eligible_for_unit(repo: DataRepository, state: GameState, code: String, person: String) -> bool:
	return __eligibility(repo, state, code, person).is_ok()

static func assign(repo: DataRepository, state: GameState, code: String, person: String, reason: Variant) -> Answer:
	if Msg.is_blank(reason):
		return Answer.refused(Msg.diag("military_commanders.no_reason"))
	var place := __eligibility(repo, state, code, person)
	if not place.is_ok():
		return place
	var roster: UnitRoster = state.military_rosters[code]
	if roster.commander_id != person or roster.commander_cohort_id != place.cohort_id:
		_record(state, code, person, place.cohort_id, reason)
	return Answer.new()

static func __eligibility(repo: DataRepository, state: GameState, code: String, person: String) -> Eligible:
	var unit := Units.row(repo, code, state)
	var character: Character = state.characters.get(person) as Character
	var definition: Dictionary = repo.commanders.get(person, {})
	if unit.is_empty() or not state.military_rosters.has(code) or character == null:
		return Eligible.not_for(Msg.diag("military_commanders.no_unit_or_person"))
	var refusal := candidate_error(repo, state, person)
	if not Msg.is_ok(refusal):
		return Eligible.not_for(refusal)
	var realm := String(unit.get("kingdom_code", ""))
	if character.kingdom != realm or repo.resolve_realm(String(definition.get("realm_slot", ""))) != realm:
		return Eligible.not_for(Msg.diag("military_commanders.other_realm"))
	if not MapRegiments.regiment_arm(repo, unit) in String(definition.get("unit_kinds", "")).split("|"):
		return Eligible.not_for(Msg.diag("military_commanders.not_qualified"))
	for other: String in state.military_rosters:
		if other != code and state.military_rosters[other].commander_id == person:
			return Eligible.not_for(Msg.diag("military_commanders.commands_another"))
	var roster: UnitRoster = state.military_rosters[code]
	var place := Eligible.new()
	for id: String in roster.cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if cohort != null and cohort.person_id == person and cohort.unit_code == code \
				and cohort.identity == "noble" and cohort.stage == "active" \
				and cohort.initial == 1 and cohort.fit == 1:
			place.cohort_id = id
			break
	if place.cohort_id.is_empty():
		return Eligible.not_for(Msg.diag("military_commanders.not_enlisted_noble"))
	return place

## The next free officer of `realm` qualified for `arm`: the active pool before the reserve, then
## the narrowest qualification (broad officers stay for units lacking specialists), then
## `reserve_priority`, then the id. `taken` holds the people already spoken for.
static func pick(repo: DataRepository, state: GameState, realm: String, arm: String, taken: Dictionary) -> String:
	# the first in that order who may serve: `candidate_error` is asked of the few at the
	# head of the line, never of the whole pool
	for id: String in __order(repo, realm, arm):
		if taken.has(id):
			continue
		if Msg.is_ok(candidate_error(repo, state, id)):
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
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.person_id != "":
			out[cohort.person_id] = true
	for roster: UnitRoster in state.military_rosters.values():
		if roster.commander_id != "":
			out[roster.commander_id] = true
	return out

## Recruitment and appointment share the same eligibility gate. In particular,
## the king must never enter a cohort that ordinary surrender can capture.
## Msg.ok() when `person` may serve as a commander, else why not (a message).
static func candidate_error(repo: DataRepository, state: GameState, person: String) -> Dictionary:
	var character: Character = state.characters.get(person) as Character
	var definition: Dictionary = repo.commanders.get(person, {})
	if character == null or definition.get("eligible", "0") != "1" or Character.LEFT_COURT in character.flags:
		return Msg.make("order.refused.commander_not_eligible")
	if character.category == "player" or character.family_name.is_empty():
		return Msg.make("order.refused.commander_cannot_enlist")
	if character.kingdom != repo.resolve_realm(String(definition.get("realm_slot", ""))):
		return Msg.make("order.refused.commander_other_realm")
	if person in state.council.values() or not character.seat.is_empty() or int(character.attributes.get("health", 0)) <= 0:
		return Msg.make("order.refused.commander_conflicting_office")
	return MilitaryPopulation.service_refusal(state, person)

## A casualty cannot remain in command. Recovery or release never silently
## restores the appointment; selection is a separate legal decision.
static func clear_unfit(state: GameState, reason: Variant) -> void:
	var codes := state.military_rosters.keys()
	codes.sort()
	for code: String in codes:
		var roster: UnitRoster = state.military_rosters[code]
		if roster.commander_id.is_empty():
			continue
		var cohort: MilitaryCohort = state.military_cohorts.get(roster.commander_cohort_id)
		if cohort == null or cohort.fit != 1 or cohort.stage != "active":
			_record(state, code, "", "", reason)

## `person` commands no regiment any longer; whoever follows is a separate decision.
static func relieve(state: GameState, person: String, reason: Variant) -> void:
	for code: String in state.military_rosters:
		var roster: UnitRoster = state.military_rosters[code]
		if roster.commander_id == person:
			_record(state, code, "", "", reason)

static func _record(state: GameState, code: String, person: String, cohort_id: String, reason: Variant) -> void:
	UnitRoster.edit_of(state, code).appoint(state.absolute_day(), person, cohort_id, reason)
