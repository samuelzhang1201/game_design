class_name MilitaryRoster
extends RefCounted

const People := RecruitmentProject.People

## A commander occupies one noble place, never an additional person.
## The caller supplies the recruitment cap from data; survivors are not capped.
static func composition(total: int, noble_permille: int, cap_permille: int) -> People:
	if total <= 0:
		return People.refused(Msg.make("order.refused.army_total_not_positive"))
	if cap_permille <= 0 or cap_permille > 1000:
		return People.refused(Msg.make("order.refused.army_noble_cap_bad"))
	if noble_permille < 0 or noble_permille > cap_permille:
		return People.refused(Msg.make("order.refused.army_noble_share_too_high"))
	@warning_ignore("integer_division")
	var nobles := maxi(1, total * noble_permille / 1000)
	if nobles * 1000 > total * cap_permille:
		return People.refused(Msg.make("order.refused.army_too_small_for_commander"))
	return People.of(total - nobles, nobles - 1, 1)

## Equipment quantities remain equipment: a ship's crew is not another ship.
## The people a unit's equipment needs: its men by arm times each arm's crew; -1 when a count
## is below 0.
static func unit_capacity(repo: DataRepository, unit: Unit) -> int:
	var total := 0
	for arm in repo.arms:
		if unit.men(arm) < 0:
			return -1
		total += unit.men(arm) * repo.arms[arm].crew
	return total


static func personnel_capacity(repo: DataRepository, equipment: Dictionary) -> int:
	var total := 0
	for arm in repo.arms:
		if not GameState.is_whole_count(equipment.get(arm, 0)):
			return -1
		total += int(equipment.get(arm, 0)) * repo.arms[arm].crew
	return total

const Population := preload("res://scripts/kernel/military_population.gd")
const Commanders := preload("res://scripts/kernel/military_commanders.gd")
const PERSONNEL_STATES: Array[String] = ["fit", "wounded", "captured_current", "dead", "released"]
const TRANSITIONS := {
	"fit": ["wounded", "captured_current", "dead", "released"],
	"wounded": ["fit", "captured_current", "dead", "released"],
	"captured_current": ["dead", "released"],
}

## Enlists `recruits`, new cohorts of fit people with ids of their own: all of them, or none.
## The caller pays and reserves equipment in the same synchronous order transaction.
static func mobilize(repo: DataRepository, state: GameState, event_id: String, recruits: Array[MilitaryCohort], reason: Variant) -> Answer:
	var request := {"kind": "mobilize", "reason": reason,
		"recruits": recruits.map(func(cohort: MilitaryCohort) -> Dictionary: return cohort.enlistment())}
	var repeated := __repeated(state, event_id, request, reason)
	if repeated != null:
		return repeated
	if recruits.is_empty():
		return Answer.refused(Msg.diag("military_roster.enlistment_needs_people"))
	var ids: Dictionary[String, bool] = {}
	var reserved: Dictionary[String, int] = {}
	var unit_additions: Dictionary[String, int] = {}
	var people: Dictionary[String, bool] = {}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.person_id != "" and cohort.released != 1:
			people[cohort.person_id] = true
	for cohort in recruits:
		var count := cohort.initial
		var person := cohort.person_id
		if cohort.id.is_empty() or cohort.unit_code.is_empty() or count <= 0 or cohort.fit != count \
				or ids.has(cohort.id) or state.military_cohorts.has(cohort.id):
			return Answer.refused(Msg.diag("military_roster.enlistment_needs_unique_cohort_unit"))
		ids[cohort.id] = true
		if not cohort.source_population_field in WorldField.PEOPLE or not repo.provinces.has(cohort.source_province):
			return Answer.refused(Msg.diag("military_roster.enlistment_needs_known_rural_urban"))
		if not cohort.stage in ["assembling", "active"] or not cohort.identity in ["commoner", "noble"]:
			return Answer.refused(Msg.diag("military_roster.enlistment_invalid_stage_identity"))
		if person != "":
			var character: Character = state.characters.get(person) as Character
			if count != 1 or cohort.identity != "noble" or character == null or people.has(person):
				return Answer.refused(Msg.diag("military_roster.named_officer_needs_one_unique"))
			var refusal := Commanders.candidate_error(repo, state, person)
			if not Msg.is_ok(refusal):
				return Answer.refused(refusal)
			if character.family_name != cohort.family_name or int(character.attributes.get("health", 0)) <= 0:
				return Answer.refused(Msg.diag("military_roster.named_personnel_retain_their_family"))
			people[person] = true
		var source := WorldField.people_path(cohort.source_province, cohort.source_population_field)
		reserved[source] = reserved.get(source, 0) + count
		if reserved[source] > Population.available(repo, state, cohort.source_province, cohort.source_population_field):
			return Answer.refused(Msg.diag("military_roster.not_enough_eligible_civilians_at", {"detail": source}))
		unit_additions[cohort.unit_code] = unit_additions.get(cohort.unit_code, 0) + count
	for code in unit_additions:
		var refusal := capacity_error(repo, state, code, unit_additions[code])
		if not Msg.is_ok(refusal):
			return Answer.refused(refusal)
	for cohort in recruits:
		state.military_cohorts[cohort.id] = cohort
		MilitaryIndex.added(state, cohort.id)
		if not state.military_rosters.has(cohort.unit_code):
			state.military_rosters[cohort.unit_code] = UnitRoster.new()
		var roster := UnitRoster.edit_of(state, cohort.unit_code)
		roster.add_cohort(cohort.id)
		roster.set_living_cap(int(repo.bal("army_living_cap_men")))
	PersonnelReceipt.file(state, event_id, request)
	return Answer.new()

## Apply every cohort change and every originating population loss, or none.
## released and dead are terminal: re-enlistment creates a new paid cohort.
static func transition(repo: DataRepository, state: GameState, event_id: String, moves: Array[MenMove.OfCohort], reason: Variant) -> Answer:
	var request := {"kind": "transition", "changes": StateRecord.save_list(moves), "reason": reason}
	var repeated := __repeated(state, event_id, request, reason)
	if repeated != null:
		return repeated
	return _apply_transition(repo, state, event_id, moves, reason, request)

## Combat, recovery and desertion submit whole-unit counts together. Resolve
## their original sources before any write, including both sides of a battle.
static func transfer_units(repo: DataRepository, state: GameState, event_id: String, orders: Array[MenMove.OfUnit], reason: Variant) -> Answer:
	var request := {"kind": "transfer_units", "orders": StateRecord.save_list(orders), "reason": reason}
	var repeated := __repeated(state, event_id, request, reason)
	if repeated != null:
		return repeated
	var groups: Dictionary = {}
	for order in orders:
		var code := order.unit_code
		var from := order.from
		var to := order.to
		if not state.military_rosters.has(code) or order.count <= 0 or not to in TRANSITIONS.get(from, []):
			return Answer.refused(Msg.diag("military_roster.invalid_unit_personnel_transfer"))
		if not groups.has(code):
			groups[code] = {}
		if not groups[code].has(from):
			groups[code][from] = {}
		groups[code][from][to] = int(groups[code][from].get(to, 0)) + order.count
	var moves: Array[MenMove.OfCohort] = []
	var codes := groups.keys()
	codes.sort()
	for code: String in codes:
		var ids: Array = state.military_rosters[code].cohort_ids.duplicate()
		ids.sort()
		var seen: Dictionary = {}
		for id: String in ids:
			if seen.has(id) or not state.military_cohorts.has(id) or state.military_cohorts[id].unit_code != code:
				return Answer.refused(Msg.diag("military_roster.unit_inconsistent_personnel_roster"))
			seen[id] = true
		var origins: Array = groups[code].keys()
		origins.sort()
		for from: String in origins:
			var weights: Array = []
			var available := 0
			for id: String in ids:
				var cohort: MilitaryCohort = state.military_cohorts[id]
				var count := cohort.count_of(from) if cohort.stage == "active" else 0
				weights.append(count)
				available += count
			var destinations: Array = groups[code][from].keys()
			destinations.sort()
			var total := 0
			for to: String in destinations:
				total += int(groups[code][from][to])
			if total > available:
				return Answer.refused(Msg.diag("military_roster.not_enough_personnel", {"detail": code + ":" + from}))
			# Apportion the combined loss first, then split its destinations.
			# This prevents independent wound/death rounding claiming one head twice.
			var remaining := apportion(weights, total)
			for to: String in destinations:
				var shares := apportion(remaining, int(groups[code][from][to]))
				for i: int in ids.size():
					var count := int(shares[i])
					if count > 0:
						moves.append(MenMove.OfCohort.new(ids[i], from, to, count))
						remaining[i] = int(remaining[i]) - count
	StoryPeople.spare_the_dead(repo, state, moves)
	return _apply_transition(repo, state, event_id, moves, reason, request)

static func _apply_transition(repo: DataRepository, state: GameState, event_id: String, moves: Array[MenMove.OfCohort], reason: Variant, request: Dictionary) -> Answer:
	if moves.is_empty():
		return Answer.refused(Msg.diag("military_roster.personnel_transition_needs_changes"))
	var updated: Dictionary = {}
	var consumed: Dictionary = {}
	var deaths: Dictionary = {}
	for move in moves:
		var id := move.cohort_id
		var from := move.from
		var to := move.to
		var count := move.count
		if not state.military_cohorts.has(id) or count <= 0 or not to in TRANSITIONS.get(from, []):
			return Answer.refused(Msg.diag("military_roster.invalid_personnel_transition"))
		var original: MilitaryCohort = state.military_cohorts[id]
		var code := original.unit_code
		if original.id != id or not id in UnitRoster.cohort_ids_of(state, code):
			return Answer.refused(Msg.diag("military_roster.original_cohort_inconsistent_roster_reference"))
		var integrity: Variant = cohort_error(repo, original)
		if not integrity.is_empty():
			return Answer.refused(integrity)
		var source_key := id + ":" + from
		consumed[source_key] = int(consumed.get(source_key, 0)) + count
		if not updated.has(id):
			updated[id] = original.clone()
		var cohort: MilitaryCohort = updated[id]
		if original.count_of(from) < int(consumed[source_key]):
			return Answer.refused(Msg.diag("military_roster.not_enough_personnel", {"detail": id + ":" + from}))
		cohort.set_count(from, cohort.count_of(from) - count)
		cohort.set_count(to, cohort.count_of(to) + count)
		if to == "dead":
			var source := WorldField.people_path(cohort.source_province, cohort.source_population_field)
			deaths[source] = int(deaths.get(source, 0)) + count
	# Preflight the exact ledger writes: never accept clamping a death away.
	var sources := deaths.keys()
	sources.sort()
	for source: String in sources:
		var current: Variant = WorldFigures.value_of(repo, state, source)
		var schema := WorldField.schema_for(repo, source)
		if current == null or schema == null or schema.type != "int":
			return Answer.refused(Msg.diag("military_roster.no_population_ledger", {"detail": source}))
		var target := int(current) - int(deaths[source])
		if target < schema.lowest or target > schema.highest:
			return Answer.refused(Msg.diag("military_roster.population_cannot_account_these_deaths", {"detail": source}))
		var parts := source.split(".")
		var occupied_after := MilitaryCohort.held_from(state, parts[2], parts[3])
		for id: String in updated:
			var after: MilitaryCohort = updated[id]
			if after.source_province != parts[2] or after.source_population_field != parts[3]:
				continue
			occupied_after += after.held() - state.military_cohorts[id].held()
		if target < occupied_after:
			return Answer.refused(Msg.diag("military_roster.origin_population_conflicts_surviving_reserved", {"detail": source}))
	for id: String in updated:
		state.military_cohorts[id] = updated[id]
		MilitaryIndex.added(state, id)
	Commanders.clear_unfit(state, reason)
	for source: String in sources:
		WorldLedger.apply(repo, state, source, -int(deaths[source]), reason, event_id)
	PersonnelReceipt.file(state, event_id, request, moves)
	return Answer.new()

## The death, off the field, of `person`, wherever a roster holds him as a named
## place (fit, wounded or captured): that place is dead, the province he came
## from counts one fewer, a command he held falls vacant, and whoever held him
## captive holds nobody (PrisonerSystem.close_dead). Done, too, for a person no
## roster holds.
static func person_died(repo: DataRepository, state: GameState, person: String, reason: Variant) -> Answer:
	var ids := state.military_cohorts.keys()
	ids.sort()
	for id: String in ids:
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.person_id != person:
			continue
		for from: String in ["fit", "wounded", "captured_current"]:
			if cohort.count_of(from) > 0:
				var result := transition(repo, state, "died:" + person, [MenMove.OfCohort.new(id, from, "dead", 1)], reason)
				if result.is_ok():
					PrisonerSystem.close_dead(state, reason)
				return result
	return Answer.new()


## `person` leaves whatever regiment holds a place for him, and goes home: his places are released
## (transition, event `event_id` and the cohort). A command he held is the caller's to end
## (MilitaryCommanders.relieve). Done, too, for a person no roster holds.
static func person_goes_home(repo: DataRepository, state: GameState, event_id: String, person: String, reason: Variant) -> Answer:
	var ids := MilitaryIndex.cohorts_of(state, person)
	ids.sort()
	for id: String in ids:
		for from: String in ["fit", "wounded"]:
			if state.military_cohorts[id].count_of(from) > 0:
				var gone := transition(repo, state, "%s:%s" % [event_id, id], [MenMove.OfCohort.new(id, from, "released", 1)], reason)
				if not gone.is_ok():
					return gone
	return Answer.new()


static func assign_commander(repo: DataRepository, state: GameState, code: String, character_id: String, reason: Variant) -> Answer:
	return Commanders.assign(repo, state, code, character_id, reason)

## Complete a paid assembly without creating people or reversing casualties.
static func activate(state: GameState, event_id: String, ids: Array, reason: Variant, repo: DataRepository = null) -> Answer:
	var request := {"kind": "activate", "cohort_ids": ids.duplicate(), "reason": reason}
	var repeated := __repeated(state, event_id, request, reason)
	if repeated != null:
		return repeated
	if ids.is_empty():
		return Answer.refused(Msg.diag("military_roster.activation_needs_assembling_personnel"))
	var seen: Dictionary = {}
	for id: Variant in ids:
		if not id is String or seen.has(id) or not state.military_cohorts.has(id) \
				or state.military_cohorts[id].stage != "assembling":
			return Answer.refused(Msg.diag("military_roster.activation_needs_unique_assembling_cohorts"))
		seen[id] = true
	for id: String in ids:
		var code := state.military_cohorts[id].unit_code
		var cap := int(repo.bal("army_living_cap_men")) if repo != null else (state.military_rosters[code].living_cap_men if state.military_rosters.has(code) else 0)
		if cap <= 0 or assigned_living(state, code) > cap:
			return Answer.refused(Msg.diag("military_roster.activation_requires_reconciled_assigned_living"))
	for id: String in ids:
		var active := state.military_cohorts[id].clone()   # replaced, never edited in place
		active.stage = "active"
		state.military_cohorts[id] = active
	PersonnelReceipt.file(state, event_id, request)
	return Answer.new()

## Ends the mustering of cohorts `ids` (those already gone are passed over):
## their fit and wounded go home (transition, event `event_id`, `reason`), and
## none of them is assembling any more, so what is left is the unit's record.
## Refused, with nothing changed, when they cannot be released.
static func send_home(repo: DataRepository, state: GameState, event_id: String, ids: Array, reason: Variant) -> Answer:
	var held: Array = ids.filter(func(id: String) -> bool: return state.military_cohorts.has(id))
	var leaving: Array[MenMove.OfCohort] = []
	for id: String in held:
		for from: String in ["fit", "wounded"]:
			var count: int = state.military_cohorts[id].count_of(from)
			if count > 0:
				leaving.append(MenMove.OfCohort.new(id, from, "released", count))
	if not leaving.is_empty():
		var gone := transition(repo, state, event_id, leaving, reason)
		if not gone.is_ok():
			return gone
	for id: String in held:
		var closed := state.military_cohorts[id].clone()   # replaced, never edited in place
		closed.stage = "active"
		state.military_cohorts[id] = closed
	return Answer.new()

## Active and paid assembling people share one reservation budget; custody does not.
static func assigned_living(state: GameState, code: String) -> int:
	var total := 0
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage in ["active", "assembling"]:
			total += cohort.fit + cohort.wounded
	return total

## Msg.ok() when `added` more personnel fit the unit, else why not (a message).
static func capacity_error(repo: DataRepository, state: GameState, code: String, added := 0) -> Dictionary:
	var cap := int(repo.bal("army_living_cap_men"))
	if cap <= 0: return Msg.make("order.refused.army_capacity_not_positive")
	var remaining := maxi(0, cap - assigned_living(state, code))
	if added > remaining or assigned_living(state, code) > cap:
		return Msg.make("order.refused.army_capacity_full", {"cap": cap, "remaining": remaining})
	return Msg.ok()

## Captives and released civilians never remain in their original fighting unit.
static func living(state: GameState, code: String) -> int:
	return _count(state, code, true)

static func fit(state: GameState, code: String) -> int:
	return _count(state, code, false)

static func _count(state: GameState, code: String, include_wounded: bool) -> int:
	var total := 0
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage != "active":
			continue
		total += cohort.fit
		if include_wounded:
			total += cohort.wounded
	return total

## The answer to a request already met (PersonnelReceipt.repeated), or to one without an id or a
## reason; null for a new one.
static func __repeated(state: GameState, event_id: String, request: Dictionary, reason: Variant) -> Answer:
	if event_id.strip_edges().is_empty() or Msg.is_blank(reason):
		return Answer.refused(Msg.diag("military_roster.personnel_changes_need_event_id"))
	return PersonnelReceipt.repeated(state, event_id, request)

## Drops the receipts that nothing can replay any more; the rest stay, for an
## order may come again with its id. Spent are those the calendar names, older
## than last month (a day's desertion; a month's wages, foraging, hazards and
## recoveries), and the rounds of a battle that is over with their family losses.
static func forget_spent(state: GameState) -> void:
	var live := {}
	for battle: Battle in state.battles:
		live[str(battle.id)] = true
	var since := state.tick - 1
	var since_day := Calendar.absolute_day(since, 1)
	for id: String in state.military_events.keys():
		var part := id.trim_prefix("family:").split(":")
		var spent := false
		match part[0]:
			"desertion":
				spent = int(part[1]) < since_day
			"military_wages", "forage", "hazard", "recovery":
				spent = int(part[1]) < since
			"battle":
				spent = not live.has(part[1])
		if spent:
			state.military_events.erase(id)

## Validate original balances before any source is consumed by an atomic batch.
static func cohort_error(repo: DataRepository, cohort: MilitaryCohort) -> Variant:
	if not repo.provinces.has(cohort.source_province) \
			or not cohort.source_population_field in WorldField.PEOPLE \
			or not cohort.identity in ["commoner", "noble"] \
			or not cohort.stage in ["active", "assembling"]:
		return Msg.diag("military_roster.invalid_personnel_identity_origin")
	var total := 0
	for status: String in PERSONNEL_STATES:
		var count := cohort.count_of(status)
		if count < 0:
			return Msg.diag("military_roster.invalid_original_personnel_count")
		total += count
	if cohort.initial < 0 or total != cohort.initial:
		return Msg.diag("military_roster.original_personnel_does_not_conserve")
	return ""


## `total` shared out over `weights` by largest remainder (the method of
## MapManors.apportion, in whole numbers only): each gets the floor of its
## share, the units left go to the largest remainders, ties to the earlier
## index. All zeros when there is nothing to give or no weight to give by.
static func apportion(weights: Array, total: int) -> Array:
	var out: Array = []
	var sum := 0
	for w: Variant in weights:
		sum += maxi(0, int(w))
	out.resize(weights.size())
	out.fill(0)
	if total <= 0 or sum <= 0:
		return out
	var rem: Array = []
	var given := 0
	for i in weights.size():
		var share := total * maxi(0, int(weights[i]))
		@warning_ignore("integer_division")  # the floor of the share
		out[i] = share / sum
		rem.append(share % sum)
		given += int(out[i])
	var order: Array = range(weights.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return a < b if rem[a] == rem[b] else rem[a] > rem[b])
	for k in total - given:
		out[order[k]] += 1
	return out
