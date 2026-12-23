class_name MilitaryRoster
extends RefCounted

## A commander occupies one noble place, never an additional person.
## The caller supplies the recruitment cap from data; survivors are not capped.
static func composition(total: int, noble_permille: int, cap_permille: int) -> Dictionary:
	if total <= 0:
		return {"error": Msg.make("order.refused.army_total_not_positive")}
	if cap_permille <= 0 or cap_permille > 1000:
		return {"error": Msg.make("order.refused.army_noble_cap_bad")}
	if noble_permille < 0 or noble_permille > cap_permille:
		return {"error": Msg.make("order.refused.army_noble_share_too_high")}
	@warning_ignore("integer_division")
	var nobles := maxi(1, total * noble_permille / 1000)
	if nobles * 1000 > total * cap_permille:
		return {"error": Msg.make("order.refused.army_too_small_for_commander")}
	return {"commoners": total - nobles, "noble_troops": nobles - 1, "commander": 1}

## Equipment quantities remain equipment: a ship's crew is not another ship.
static func personnel_capacity(repo: DataRepository, equipment: Dictionary) -> int:
	var total := 0
	var types := repo.world_table("military", "unit_types")
	for code: String in types:
		var row: Dictionary = types[code]
		if not ArmySplit.is_whole_count(equipment.get(code, 0)) or not ArmySplit.is_whole_count(row.get("crew", 0)) or int(row.get("crew", 0)) <= 0:
			return -1
		total += int(equipment.get(code, 0)) * int(row["crew"])
	return total

const Population := preload("res://scripts/kernel/military_population.gd")
const Commanders := preload("res://scripts/kernel/military_commanders.gd")
const PERSONNEL_STATES: Array[String] = ["fit", "wounded", "captured_current", "dead", "released"]
const TRANSITIONS := {
	"fit": ["wounded", "captured_current", "dead", "released"],
	"wounded": ["fit", "captured_current", "dead", "released"],
	"captured_current": ["dead", "released"],
}

## The caller pays and reserves equipment in the same synchronous order transaction.
## No mutation occurs on a refused enlistment, including a partially valid batch.
static func mobilize(repo: DataRepository, state: GameState, event_id: String, recruits: Array, reason: Variant) -> Dictionary:
	var normalized := normalize_rows(recruits, ["id", "unit_code", "source_province", "source_population_field", "identity", "family_name", "stage", "person_id"])
	if normalized.has("error"):
		return normalized
	recruits = normalized["rows"]
	var request := {"kind": "mobilize", "recruits": recruits, "reason": reason}
	var replay := _replay(state, event_id, request, reason)
	if not replay.is_empty():
		return replay
	if recruits.is_empty():
		return {"error": Msg.diag("military_roster.enlistment_needs_people")}
	var additions: Dictionary = {}
	var reserved: Dictionary = {}
	var unit_additions: Dictionary = {}
	var people: Dictionary = {}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.person_id != "" and cohort.released != 1:
			people[cohort.person_id] = true
	for raw: Dictionary in recruits:
		var id := String(raw.get("id", ""))
		var province := String(raw.get("source_province", ""))
		var field := String(raw.get("source_population_field", ""))
		var code := String(raw.get("unit_code", ""))
		var count := int(raw.get("count", 0))
		var stage := String(raw.get("stage", ""))
		var identity := String(raw.get("identity", ""))
		var person := String(raw.get("person_id", ""))
		if id.is_empty() or code.is_empty() or count <= 0 or additions.has(id) or state.military_cohorts.has(id):
			return {"error": Msg.diag("military_roster.enlistment_needs_unique_cohort_unit")}
		if not field in Population.FIELDS or not repo.provinces.has(province):
			return {"error": Msg.diag("military_roster.enlistment_needs_known_rural_urban")}
		if not stage in ["assembling", "active"] or not identity in ["commoner", "noble"]:
			return {"error": Msg.diag("military_roster.enlistment_invalid_stage_identity")}
		if person != "":
			var character: Character = state.characters.get(person) as Character
			if count != 1 or identity != "noble" or character == null or people.has(person):
				return {"error": Msg.diag("military_roster.named_officer_needs_one_unique")}
			var refusal := Commanders.candidate_error(repo, state, person)
			if not Msg.is_ok(refusal):
				return {"error": refusal}
			if character.family_name != String(raw["family_name"]) or int(character.attributes.get("health", 0)) <= 0:
				return {"error": Msg.diag("military_roster.named_personnel_retain_their_family")}
			people[person] = true
		var source := Population.path(province, field)
		reserved[source] = int(reserved.get(source, 0)) + count
		if int(reserved[source]) > Population.available(repo, state, province, field):
			return {"error": Msg.diag("military_roster.not_enough_eligible_civilians_at", {"detail": source})}
		var added := MilitaryCohort.new()
		added.id = id
		added.unit_code = code
		added.source_province = province
		added.source_population_field = field
		added.identity = identity
		added.family_name = String(raw.get("family_name", ""))
		added.stage = stage
		added.initial = count
		added.fit = count
		added.person_id = person
		additions[id] = added
	for cohort: MilitaryCohort in additions.values():
		unit_additions[cohort.unit_code] = int(unit_additions.get(cohort.unit_code, 0)) + cohort.fit
	for code: String in unit_additions:
		var refusal := capacity_error(repo, state, code, int(unit_additions[code]))
		if not Msg.is_ok(refusal): return {"error": refusal}
	for id: String in additions:
		var cohort: MilitaryCohort = additions[id]
		StateTx.put(state.military_cohorts, id, cohort)
		MilitaryIndex.added(state, id)
		var code := cohort.unit_code
		if not state.military_rosters.has(code):
			StateTx.put(state.military_rosters, code, UnitRoster.new())
		state.military_rosters[code].add_cohort(id)
		state.military_rosters[code].set_living_cap(int(repo.bal("army_living_cap_men")))
	return _record(state, event_id, request, {"status": "applied", "cohort_ids": additions.keys()})

## Apply every cohort change and every originating population loss, or none.
## released and dead are terminal: re-enlistment creates a new paid cohort.
static func transition(repo: DataRepository, state: GameState, event_id: String, changes: Array, reason: Variant) -> Dictionary:
	var normalized := normalize_rows(changes, ["cohort_id", "from", "to"])
	if normalized.has("error"):
		return normalized
	changes = normalized["rows"]
	var request := {"kind": "transition", "changes": changes, "reason": reason}
	var replay := _replay(state, event_id, request, reason)
	if not replay.is_empty():
		return replay
	return _apply_transition(repo, state, event_id, changes, reason, request)

## Combat, recovery and desertion submit whole-unit counts together. Resolve
## their original sources before any write, including both sides of a battle.
static func transfer_units(repo: DataRepository, state: GameState, event_id: String, orders: Array, reason: Variant) -> Dictionary:
	var normalized := normalize_rows(orders, ["unit_code", "from", "to"])
	if normalized.has("error"):
		return normalized
	orders = normalized["rows"]
	var request := {"kind": "transfer_units", "orders": orders, "reason": reason}
	var replay := _replay(state, event_id, request, reason)
	if not replay.is_empty():
		return replay
	var groups: Dictionary = {}
	for order: Dictionary in orders:
		var code := String(order["unit_code"])
		var from := String(order["from"])
		var to := String(order["to"])
		if not state.military_rosters.has(code) or int(order["count"]) <= 0 or not to in TRANSITIONS.get(from, []):
			return {"error": Msg.diag("military_roster.invalid_unit_personnel_transfer")}
		if not groups.has(code):
			groups[code] = {}
		if not groups[code].has(from):
			groups[code][from] = {}
		groups[code][from][to] = int(groups[code][from].get(to, 0)) + int(order["count"])
	var changes: Array = []
	var codes := groups.keys()
	codes.sort()
	for code: String in codes:
		var ids: Array = state.military_rosters[code].cohort_ids.duplicate()
		ids.sort()
		var seen: Dictionary = {}
		for id: String in ids:
			if seen.has(id) or not state.military_cohorts.has(id) or state.military_cohorts[id].unit_code != code:
				return {"error": Msg.diag("military_roster.unit_inconsistent_personnel_roster")}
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
				return {"error": Msg.diag("military_roster.not_enough_personnel", {"detail": code + ":" + from})}
			# Apportion the combined loss first, then split its destinations.
			# This prevents independent wound/death rounding claiming one head twice.
			var remaining := BattleRounds.apportion(weights, total)
			for to: String in destinations:
				var shares := BattleRounds.apportion(remaining, int(groups[code][from][to]))
				for i: int in ids.size():
					var count := int(shares[i])
					if count > 0:
						changes.append({"cohort_id": ids[i], "from": from, "to": to, "count": count})
						remaining[i] = int(remaining[i]) - count
	StoryPeople.spare_the_dead(repo, state, changes)
	return _apply_transition(repo, state, event_id, changes, reason, request)

static func _apply_transition(repo: DataRepository, state: GameState, event_id: String, changes: Array, reason: Variant, request: Dictionary) -> Dictionary:
	if changes.is_empty():
		return {"error": Msg.diag("military_roster.personnel_transition_needs_changes")}
	var updated: Dictionary = {}
	var consumed: Dictionary = {}
	var deaths: Dictionary = {}
	for change: Dictionary in changes:
		var id := String(change.get("cohort_id", ""))
		var from := String(change.get("from", ""))
		var to := String(change.get("to", ""))
		var count := int(change.get("count", 0))
		if not state.military_cohorts.has(id) or count <= 0 or not to in TRANSITIONS.get(from, []):
			return {"error": Msg.diag("military_roster.invalid_personnel_transition")}
		var original: MilitaryCohort = state.military_cohorts[id]
		var code := original.unit_code
		if original.id != id or not id in UnitRoster.cohort_ids_of(state, code):
			return {"error": Msg.diag("military_roster.original_cohort_inconsistent_roster_reference")}
		var integrity: Variant = cohort_error(repo, original)
		if not integrity.is_empty():
			return {"error": integrity}
		var source_key := id + ":" + from
		consumed[source_key] = int(consumed.get(source_key, 0)) + count
		if not updated.has(id):
			updated[id] = original.clone()
		var cohort: MilitaryCohort = updated[id]
		if original.count_of(from) < int(consumed[source_key]):
			return {"error": Msg.diag("military_roster.not_enough_personnel", {"detail": id + ":" + from})}
		cohort.set_count(from, cohort.count_of(from) - count)
		cohort.set_count(to, cohort.count_of(to) + count)
		if to == "dead":
			var source := Population.path(cohort.source_province, cohort.source_population_field)
			deaths[source] = int(deaths.get(source, 0)) + count
	# Preflight the exact ledger writes: never accept clamping a death away.
	var sources := deaths.keys()
	sources.sort()
	for source: String in sources:
		var current: Variant = WorldLedger.value_of(repo, state, source)
		var schema := WorldLedger.schema_for(repo, source)
		if current == null or String(schema.get("type", "")) != "int":
			return {"error": Msg.diag("military_roster.no_population_ledger", {"detail": source})}
		var target := int(current) - int(deaths[source])
		if target < int(schema.get("min", 0)) or target > int(schema.get("max", 0)):
			return {"error": Msg.diag("military_roster.population_cannot_account_these_deaths", {"detail": source})}
		var parts := source.split(".")
		var occupied_after := Population.occupied(state, parts[2], parts[3])
		for id: String in updated:
			var after: MilitaryCohort = updated[id]
			if after.source_province != parts[2] or after.source_population_field != parts[3]:
				continue
			occupied_after += after.held() - state.military_cohorts[id].held()
		if target < occupied_after:
			return {"error": Msg.diag("military_roster.origin_population_conflicts_surviving_reserved", {"detail": source})}
	for id: String in updated:
		StateTx.put(state.military_cohorts, id, updated[id])
		MilitaryIndex.added(state, id)
	Commanders.clear_unfit(state, reason)
	var lines: Array = []
	for source: String in sources:
		var line := WorldLedger.apply(repo, state, source, -int(deaths[source]), reason, event_id)
		line["delta"] = int(line["delta"])
		line["value"] = int(line["value"])
		lines.append(line)
	return _record(state, event_id, request, {"status": "applied", "population": lines, "changes": changes.duplicate(true)})

## The death, off the field, of `person`, wherever a roster holds him as a named
## place (fit, wounded or captured): that place is dead, the province he came
## from counts one fewer, a command he held falls vacant, and whoever held him
## captive holds nobody (PrisonerSystem.close_dead). {} for a person no roster
## holds.
static func person_died(repo: DataRepository, state: GameState, person: String, reason: Variant) -> Dictionary:
	var ids := state.military_cohorts.keys()
	ids.sort()
	for id: String in ids:
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.person_id != person:
			continue
		for from: String in ["fit", "wounded", "captured_current"]:
			if cohort.count_of(from) > 0:
				var result := transition(repo, state, "died:" + person, [{"cohort_id": id, "from": from, "to": "dead", "count": 1}], reason)
				if not result.has("error"):
					PrisonerSystem.close_dead(state, reason)
				return result
	return {}

## Whether `person` is dead: of age or illness (Character.is_dead), or on the
## field, where only the place on the roster records it.
static func is_dead(state: GameState, person: String) -> bool:
	var c: Character = state.characters.get(person)
	return c != null and (c.is_dead() or MilitaryIndex.cohorts_of(state, person).any(
		func(id: String) -> bool: return state.military_cohorts[id].dead > 0))

static func assign_commander(repo: DataRepository, state: GameState, code: String, character_id: String, reason: Variant) -> Dictionary:
	return Commanders.assign(repo, state, code, character_id, reason)

## Complete a paid assembly without creating people or reversing casualties.
static func activate(state: GameState, event_id: String, ids: Array, reason: Variant, repo: DataRepository = null) -> Dictionary:
	var request := {"kind": "activate", "cohort_ids": ids.duplicate(), "reason": reason}
	var replay := _replay(state, event_id, request, reason)
	if not replay.is_empty():
		return replay
	if ids.is_empty():
		return {"error": Msg.diag("military_roster.activation_needs_assembling_personnel")}
	var seen: Dictionary = {}
	for id: Variant in ids:
		if not id is String or seen.has(id) or not state.military_cohorts.has(id) \
				or state.military_cohorts[id].stage != "assembling":
			return {"error": Msg.diag("military_roster.activation_needs_unique_assembling_cohorts")}
		seen[id] = true
	for id: String in ids:
		var code := state.military_cohorts[id].unit_code
		var cap := int(repo.bal("army_living_cap_men")) if repo != null else (state.military_rosters[code].living_cap_men if state.military_rosters.has(code) else 0)
		if cap <= 0 or assigned_living(state, code) > cap:
			return {"error": Msg.diag("military_roster.activation_requires_reconciled_assigned_living")}
	for id: String in ids:
		var active := state.military_cohorts[id].clone()   # replaced, never edited in place
		active.stage = "active"
		StateTx.put(state.military_cohorts, id, active)
	return _record(state, event_id, request, {"status": "active", "cohort_ids": ids.duplicate()})

## Ends the mustering of cohorts `ids` (those already gone are passed over):
## their fit and wounded go home (transition, event `event_id`, `reason`), and
## none of them is assembling any more, so what is left is the unit's record.
## The transition's {error}, with nothing changed, when they cannot be released.
static func send_home(repo: DataRepository, state: GameState, event_id: String, ids: Array, reason: Variant) -> Dictionary:
	var held: Array = ids.filter(func(id: String) -> bool: return state.military_cohorts.has(id))
	var leaving: Array = []
	for id: String in held:
		for from: String in ["fit", "wounded"]:
			var count: int = state.military_cohorts[id].count_of(from)
			if count > 0:
				leaving.append({"cohort_id": id, "from": from, "to": "released", "count": count})
	if not leaving.is_empty():
		var gone := transition(repo, state, event_id, leaving, reason)
		if gone.has("error"):
			return gone
	for id: String in held:
		var closed := state.military_cohorts[id].clone()   # replaced, never edited in place
		closed.stage = "active"
		StateTx.put(state.military_cohorts, id, closed)
	return {}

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

static func _replay(state: GameState, event_id: String, request: Dictionary, reason: Variant) -> Dictionary:
	if event_id.strip_edges().is_empty() or Msg.is_blank(reason):
		return {"error": Msg.diag("military_roster.personnel_changes_need_event_id")}
	if not state.military_events.has(event_id):
		return {}
	var previous: Variant = state.military_events[event_id]
	if not previous is Dictionary or not previous.get("result", null) is Dictionary:
		return {"error": Msg.diag("military_roster.saved_personnel_receipt_malformed")}
	if previous.has("request_digest"):
		if String(previous["request_digest"]) != request_digest(request):
			return {"error": Msg.diag("military_roster.personnel_event_id_was_already")}
	elif not previous.get("request", null) is Dictionary:
		return {"error": Msg.diag("military_roster.saved_personnel_receipt_malformed")}
	elif previous["request"] != request:
		return {"error": Msg.diag("military_roster.personnel_event_id_was_already")}
	return (previous["result"] as Dictionary).duplicate(true)

static func _record(state: GameState, event_id: String, request: Dictionary, result: Dictionary) -> Dictionary:
	state.military_events[event_id] = receipt(request, result)
	return result

## Drops the receipts that nothing can replay any more; the rest stay, for an
## order may come again with its id. Spent are those the calendar names, older
## than last month (a day's desertion; a month's wages, foraging, hazards and
## recoveries), and the rounds of a battle that is over with their family losses.
static func forget_spent(state: GameState) -> void:
	var live := {}
	for battle: Dictionary in state.battles:
		live[str(int(battle["id"]))] = true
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

## The saved receipt of a personnel event: the request and its result. A
## mobilization's request repeats every recruit row the cohorts already hold
## (the opening one ~430 KB of a save) and nothing reads it but the replay
## check, so its receipt keeps the request's digest instead.
static func receipt(request: Dictionary, result: Dictionary) -> Dictionary:
	if String(request.get("kind", "")) == "mobilize":
		return {"request_digest": request_digest(request), "result": result.duplicate(true)}
	return {"request": request.duplicate(true), "result": result.duplicate(true)}

## sha256 of the request's canonical JSON (sorted keys), stable across builds.
static func request_digest(request: Dictionary) -> String:
	return JSON.stringify(request, "", true, true).sha256_text()

## Keep only validated request fields; UI metadata never becomes save state.
static func normalize_rows(rows: Array, string_fields: Array[String]) -> Dictionary:
	var normalized: Array = []
	for raw: Variant in rows:
		if not raw is Dictionary:
			return {"error": Msg.diag("military_roster.personnel_entries_records")}
		var count: Variant = raw.get("count", 0)
		if not (count is int or count is float):
			return {"error": Msg.diag("military_roster.personnel_count_whole_number")}
		if count is float and (not is_finite(count) or count != floor(count)):
			return {"error": Msg.diag("military_roster.personnel_count_whole_number")}
		var row := {"count": int(count)}
		for field: String in string_fields:
			var value: Variant = raw.get(field, "")
			if not value is String:
				return {"error": Msg.diag("military_roster.personnel_field_text", {"detail": field})}
			row[field] = value
		normalized.append(row)
	return {"rows": normalized}

## Validate original balances before any source is consumed by an atomic batch.
static func cohort_error(repo: DataRepository, cohort: MilitaryCohort) -> Variant:
	if not repo.provinces.has(cohort.source_province) \
			or not cohort.source_population_field in Population.FIELDS \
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

## cohort_error for a saved record not yet typed (a main-v7 import).
static func record_error(repo: DataRepository, cohort: Dictionary) -> Variant:
	if not repo.provinces.has(String(cohort.get("source_province", ""))) \
			or not String(cohort.get("source_population_field", "")) in Population.FIELDS \
			or not String(cohort.get("identity", "")) in ["commoner", "noble"] \
			or not String(cohort.get("stage", "")) in ["active", "assembling"]:
		return Msg.diag("military_roster.invalid_personnel_identity_origin")
	var total := 0
	for status: String in PERSONNEL_STATES:
		if not ArmySplit.is_whole_count(cohort.get(status, -1)):
			return Msg.diag("military_roster.invalid_original_personnel_count")
		total += int(cohort[status])
	if not ArmySplit.is_whole_count(cohort.get("initial", -1)) or total != int(cohort["initial"]):
		return Msg.diag("military_roster.original_personnel_does_not_conserve")
	return ""
