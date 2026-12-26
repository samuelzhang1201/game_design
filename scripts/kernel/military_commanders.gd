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

## Whether somebody leads regiment `code` where it is sent: an officer who may command it, or the
## captain a hired company brings (ECONOMY_SYSTEM.md §5.6), who is no person of the court.
static func is_led(repo: DataRepository, state: GameState, code: String) -> bool:
	var unit := Units.row(repo, code, state)
	if unit != null and unit.company != "":
		return true
	var person := UnitRoster.commander_of(state, code)
	return person != "" and eligible_for_unit(repo, state, code, person)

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
	var commission: Commission = repo.commissions.get(person)
	if unit == null or not state.military_rosters.has(code) or character == null:
		return Eligible.not_for(Msg.diag("military_commanders.no_unit_or_person"))
	var refusal := command_error(repo, state, person, unit.kingdom_code)
	if not Msg.is_ok(refusal):
		return Eligible.not_for(refusal)
	if not Units.arm_of(repo, unit) in commission.arms:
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
## (ties end on the id), so leaving the taken out afterwards keeps it. Kept on the
## repository: sorting the pool on every pick was most of a new campaign's officer appointments.
static func __order(repo: DataRepository, realm: String, arm: String) -> Array[String]:
	var kept := repo.derived_cache.bucket(&"military_commanders")
	var bindings := hash(repo.realm_bindings)
	if kept.is_empty() or not is_same(kept["commissions"], repo.commissions) \
			or int(kept["size"]) != repo.commissions.size() or int(kept["bindings"]) != bindings:
		kept.merge({"commissions": repo.commissions, "size": repo.commissions.size(), "bindings": bindings, "orders": {}}, true)
	var key := realm + "|" + arm
	if kept["orders"].has(key):
		return kept["orders"][key]
	var candidates: Array[String] = []
	for id in repo.commissions:
		if repo.resolve_realm(repo.commissions[id].realm_slot) == realm and arm in repo.commissions[id].arms:
			candidates.append(id)
	candidates.sort_custom(func(a: String, b: String) -> bool:
		var ac := repo.commissions[a]
		var bc := repo.commissions[b]
		if ac.is_reserve != bc.is_reserve:
			return bc.is_reserve
		if ac.arms.size() != bc.arms.size():
			return ac.arms.size() < bc.arms.size()
		return a < b if ac.priority == bc.priority else ac.priority < bc.priority)
	kept["orders"][key] = candidates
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
	if character == null or Character.LEFT_COURT in character.flags:
		return Msg.make("order.refused.commander_not_eligible")
	return __service_error(repo, state, person)

## Msg.ok() when `person` may command for `realm`, else why not: an officer of that realm who may
## serve. In a revolt the rebels' officers are the crown's own, who left its court or stayed with
## their regiment (Revolts).
static func command_error(repo: DataRepository, state: GameState, person: String, realm: String) -> Dictionary:
	var character: Character = state.characters.get(person) as Character
	var rebel := state.revolt != null and state.revolt.realm == realm
	if character != null and character.kingdom != (repo.resolve_realm("player_realm") if rebel else realm):
		return Msg.diag("military_commanders.other_realm")
	if character != null and rebel and Character.WENT_OVER in character.flags:
		return __service_error(repo, state, person)
	return candidate_error(repo, state, person)

static func __service_error(repo: DataRepository, state: GameState, person: String) -> Dictionary:
	var character: Character = state.characters[person]
	var commission: Commission = repo.commissions.get(person)
	if commission == null or not commission.eligible:
		return Msg.make("order.refused.commander_not_eligible")
	if character.category == "player" or character.family_name.is_empty():
		return Msg.make("order.refused.commander_cannot_enlist")
	if character.kingdom != repo.resolve_realm(commission.realm_slot):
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
