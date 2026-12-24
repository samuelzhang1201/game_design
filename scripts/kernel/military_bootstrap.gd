class_name MilitaryBootstrap
extends RefCounted
## Build the complete opening personnel ledger before deploying any army.
## Opening station is an explicit origin policy, not invented ancestry.
const Roster := preload("res://scripts/kernel/military_roster.gd")
const Commanders := preload("res://scripts/kernel/military_commanders.gd")
const Population := preload("res://scripts/kernel/military_population.gd")
const VERSION := 1
const RATE_SCALE := 1_000_000
const INITIAL_EVENT := "military:initial"

static func initialize(repo: DataRepository, state: GameState) -> Dictionary:
	if int(state.military_migration.get("version", 0)) == VERSION:
		if state.military_rosters.is_empty() or state.military_cohorts.is_empty():
			return {"error": Msg.diag("military_bootstrap.military_initialization_marker_no_personnel")}
		var integrity: Variant = integrity_error(repo, state)
		if not Msg.is_blank(integrity):
			return {"error": integrity}
		return {"status": "unchanged"}
	if not state.military_migration.is_empty() or not state.military_rosters.is_empty() \
			or not state.military_cohorts.is_empty() or not state.military_events.is_empty():
		return {"error": Msg.diag("military_bootstrap.cannot_initialize_partial_unsupported_military")}
	if state.army_roster.is_empty():
		return {"error": Msg.diag("military_bootstrap.military_initialization_needs_actual_army")}
	var plan := _plan(repo, state)
	if plan.has("error"):
		return plan
	# Mobilization and every appointment succeed on a private candidate first.
	# No failed late appointment leaves an earlier origin reserved in live state.
	var tx := StateTx.begin(state)
	var candidate := tx.work
	# Build a disposable personnel plan, partition with the saved-unit allocator,
	# then enlist only the capped leaves through the ordinary ledger boundary.
	for raw: Dictionary in plan["recruits"]:
		var record := raw.duplicate(true)
		record.initial = int(record.count)
		record.fit = int(record.count)
		record.erase("count")
		for status: String in ["wounded", "captured_current", "dead", "released"]: record[status] = 0
		var cohort := MilitaryCohort.from_dict(record)
		candidate.military_cohorts[cohort.id] = cohort
		MilitaryIndex.added(candidate, cohort.id)
		var code := cohort.unit_code
		if not candidate.military_rosters.has(code):
			candidate.military_rosters[code] = UnitRoster.new()
		UnitRoster.edit_of(candidate, code).add_cohort(cohort.id)
	for code: String in plan["appointments"]:
		UnitRoster.edit_of(candidate, code).set_commander_cohort("initial:" + code + ":commander")
	var partition := MilitaryReorganization.reconcile(repo, candidate)
	if partition.has("error") or partition.get("status") != "complete":
		return partition
	var recruits: Array = []
	for cohort: MilitaryCohort in candidate.military_cohorts.values():
		if cohort.initial == 0: continue
		var row := cohort.to_dict()
		row.count = cohort.initial
		recruits.append(row)
	# the officers the partition found for its split-off leaves (MilitaryReorganization._appoint)
	for code: String in candidate.military_rosters:
		var person := candidate.military_rosters[code].commander_id
		if person != "": plan["appointments"][code] = person
	candidate.military_cohorts.clear()
	MilitaryIndex.invalidate(candidate)
	candidate.military_rosters.clear()
	var result := Roster.mobilize(repo, candidate, INITIAL_EVENT, recruits, Msg.make("army.personnel.opening_service"))
	if result.has("error"):
		return result
	for code: String in plan["appointments"]:
		result = Roster.assign_commander(repo, candidate, code, plan["appointments"][code], Msg.make("army.personnel.opening_command"))
		if result.has("error"):
			return result
	candidate.military_migration.merge({"version": VERSION, "status": "initialized",
		"origin_rule": "opening_province_recruitment_weights", "organization_version": 1, "event_id": INITIAL_EVENT}, true)
	tx.commit(["army_roster", "military_rosters", "military_cohorts", "military_events", "military_migration"])
	return {"status": "initialized", "units": state.military_rosters.size()}

static func integrity_error(repo: DataRepository, state: GameState) -> Variant:
	var pending := RecruitmentSystem.pending_new_units(repo, state)
	if pending.has("error"): return String(pending.error) if pending.error is String else Msg.key_of(pending.error)
	for code: String in state.army_roster:
		if not state.military_rosters.has(code):
			return Msg.diag("military_bootstrap.initialized_unit_no_personnel_roster", {"detail": code})
	var referenced: Dictionary = {}
	for code: String in state.military_rosters:
		if not state.army_roster.has(code) and not pending.units.has(code):
			return Msg.diag("military_bootstrap.personnel_roster_no_saved_equipment", {"detail": code})
		var ids: Array = state.military_rosters[code].cohort_ids
		if ids.is_empty():
			return Msg.diag("military_bootstrap.initialized_unit_no_personnel_cohorts", {"detail": code})
		for id: String in ids:
			if referenced.has(id) or not state.military_cohorts.has(id):
				return Msg.diag("military_bootstrap.missing_duplicated_initialized_cohort", {"detail": id})
			if state.military_cohorts[id].unit_code != code:
				return Msg.diag("military_bootstrap.initialized_cohort_belongs_different_unit", {"detail": id})
			referenced[id] = true
	if referenced.size() != state.military_cohorts.size():
		return Msg.diag("military_bootstrap.initialized_personnel_contains_unassigned_cohort")
	return ""

static func _plan(repo: DataRepository, state: GameState) -> Dictionary:
	var recruits: Array = []
	var appointments: Dictionary = {}
	var assigned: Dictionary = {}
	var codes := state.army_roster.keys()
	codes.sort()
	for code: String in codes:
		var unit: Dictionary = state.army_roster[code]
		var origins := _origins(repo, state, unit)
		if origins.has("error"):
			return origins
		var rows: Array = origins["rows"]
		var weights: Array = []
		var total := 0
		for row: Dictionary in rows:
			weights.append(row["count"])
			total += int(row["count"])
		if total != Roster.personnel_capacity(repo, unit):
			return {"error": Msg.diag("military_bootstrap.equipment_source_personnel_disagree", {"detail": code})}
		var composition := Roster.composition(total, int(repo.bal("army_noble_start_permille")), int(repo.bal("army_noble_cap_permille")))
		if not Msg.is_ok(composition.error):
			return {"error": code + ": " + Msg.key_of(composition.error)}
		var person := Commanders.pick(repo, state, String(unit.get("kingdom_code", "")), MapRegiments.regiment_arm(repo, unit), assigned)
		if person.is_empty():
			return {"error": Msg.diag("military_bootstrap.no_eligible_unassigned_commander", {"detail": code})}
		assigned[person] = true
		appointments[code] = person
		var family := (state.characters[person] as Character).family_name
		var nobles := BattleRounds.apportion(weights, composition.nobles())
		var officer_placed := false
		for i: int in rows.size():
			var origin: Dictionary = rows[i]
			var noble_count := int(nobles[i])
			var commoners := int(origin["count"]) - noble_count
			if commoners > 0:
				recruits.append(_cohort(code, origin, "commoner", commoners, ""))
			if noble_count > 0 and not officer_placed:
				var officer := _cohort(code, origin, "noble", 1, family)
				officer["id"] = "initial:" + code + ":commander"
				officer["person_id"] = person
				recruits.append(officer)
				officer_placed = true
				noble_count -= 1
			if noble_count > 0:
				recruits.append(_cohort(code, origin, "noble", noble_count, family))
	return {"recruits": recruits, "appointments": appointments}

static func _origins(repo: DataRepository, state: GameState, unit: Dictionary) -> Dictionary:
	var parts: Array = unit.get("source_parts", [])
	if parts.is_empty():
		return {"error": Msg.diag("military_bootstrap.opening_personnel_need_equipment_provenance")}
	var types := repo.world_table("military", "unit_types")
	var totals: Dictionary = {}
	for part: Dictionary in parts:
		var province := String(part.get("province_code", ""))
		var arm := String(part.get("arm", ""))
		var count := int(part.get("equipment_count", 0))
		var crew := int(part.get("crew_per_element", 0))
		if not repo.provinces.has(province) or not types.has(arm) or count <= 0 or crew <= 0:
			return {"error": Msg.diag("military_bootstrap.invalid_opening_equipment_origin")}
		var weights: Array = []
		for field: String in Population.FIELDS:
			var people: Variant = WorldLedger.value_of(repo, state, Population.path(province, field))
			var key := "rural_rate" if field == "rural_population" else "urban_rate"
			var rate := float(types[arm].get(key, 0))
			if people == null or int(people) < 0 or not is_finite(rate) or rate < 0:
				return {"error": Msg.diag("military_bootstrap.invalid_opening_population_recruitment_rate")}
			weights.append(int(people) * roundi(rate * RATE_SCALE))
		if int(weights[0]) + int(weights[1]) == 0:
			return {"error": Msg.diag("military_bootstrap.no_supported_population_origin", {"detail": arm + " in " + province})}
		var shares := BattleRounds.apportion(weights, count * crew)
		for i: int in Population.FIELDS.size():
			if int(shares[i]) <= 0:
				continue
			var field := Population.FIELDS[i]
			var key := Population.path(province, field)
			if not totals.has(key):
				totals[key] = {"source_province": province, "source_population_field": field, "count": 0}
			totals[key]["count"] = int(totals[key]["count"]) + int(shares[i])
	var keys := totals.keys()
	keys.sort()
	var rows: Array = []
	for key: String in keys:
		rows.append(totals[key])
	return {"rows": rows}

static func _cohort(code: String, origin: Dictionary, identity: String, count: int, family: String) -> Dictionary:
	return {"id": "initial:%s:%s:%s:%s" % [code, origin["source_province"], origin["source_population_field"], identity],
		"unit_code": code, "source_province": origin["source_province"],
		"source_population_field": origin["source_population_field"], "count": count,
		"identity": identity, "family_name": family, "stage": "active"}

## One-time import of saved personnel facts. Organization is deliberately left
## on its saved IDs until a later safe boundary can remap every reference.
## Historical deaths are imported, never replayed against today's population.
static func migrate(repo: DataRepository, state: GameState) -> Dictionary:
	if not state.day_resolution.is_empty():
		var incompatibility: Variant = DayResolution.incompatibility_reason(state.day_resolution)
		if not incompatibility.is_empty():
			return {"error": incompatibility}
	if state.military_migration.has("import_main_v7"):
		return _import_main_v7(repo, state)
	if int(state.military_migration.get("version", 0)) == VERSION:
		var error: Variant = _migration_integrity_error(repo, state)
		if not error.is_empty():
			return {"error": error}
		_mark_living_pending(repo, state)
		return {"status": "unchanged"}
	if not state.military_migration.is_empty() or not state.military_rosters.is_empty() \
			or not state.military_cohorts.is_empty() or not state.military_events.is_empty():
		return {"error": Msg.diag("military_bootstrap.cannot_migrate_partial_unsupported_military")}
	if state.army_roster.is_empty():
		return {"error": Msg.diag("military_bootstrap.personnel_migration_needs_saved_army")}
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var authored := CharacterFactory.build_roster(repo)
	for id: String in repo.commanders:
		if not candidate.characters.has(id) and authored.has(id):
			candidate.characters[id] = authored[id]
	var codes: Array = candidate.army_roster.keys()
	codes.sort()
	var assigned: Dictionary = {}
	var reconstructed: Array[String] = []
	var fallback_sources: Array[String] = []
	var origin_estimates: Array = []
	for code: String in codes:
		var unit: Dictionary = candidate.army_roster[code]
		var sources := ArmySplit.saved_sources(repo, unit)
		if sources.has("error"):
			return sources
		if bool(sources["reconstructed"]):
			unit["source_parts"] = sources["parts"]
			reconstructed.append(code)
		for part: Dictionary in sources["parts"]:
			if part.has("origin_reason") and not part["origin_reason"] in origin_estimates:
				origin_estimates.append(part["origin_reason"])
		var origin_state := GameState.new()
		origin_state.world = candidate.world.duplicate(true)
		# Origin weights are not historical facts. Where today's source has no
		# residents, use the same province's authored opening population only.
		for part: Dictionary in sources["parts"]:
			var province := String(part["province_code"])
			var weighted_total := 0
			var arm_type := repo.world_row("military", "unit_types", String(part["arm"]))
			for field: String in Population.FIELDS:
				var residents: Variant = WorldLedger.value_of(repo, candidate, Population.path(province, field))
				var rate := float(arm_type.get("rural_rate" if field == "rural_population" else "urban_rate", 0))
				if residents == null or not ArmySplit.is_whole_count(residents) or not is_finite(rate) or rate < 0:
					return {"error": Msg.diag("military_bootstrap.invalid_saved_population_recruitment_weight", {"detail": province})}
				weighted_total += int(residents) * roundi(rate * RATE_SCALE)
			if weighted_total != 0:
				continue
			var opening := repo.world_row("economy", "provinces", province)
			for field: String in Population.FIELDS:
				if not ArmySplit.is_whole_count(opening.get(field, -1)):
					return {"error": Msg.diag("military_bootstrap.no_valid_opening_population_fallback", {"detail": province})}
				origin_state.world[Population.path(province, field)] = int(opening[field])
			if not province in fallback_sources:
				fallback_sources.append(province)
		var origins := _origins(repo, origin_state, unit)
		if origins.has("error"):
			return origins
		var total := Roster.personnel_capacity(repo, unit)
		var entry: Regiment = candidate.regiments.get(code, candidate.foes.get(code))
		if candidate.regiments.has(code) and candidate.foes.has(code):
			return {"error": Msg.diag("military_bootstrap.saved_unit_conflicting_live_records", {"detail": code})}
		# `deserted` and `captured_current` are keys of an older save's row, kept in `extra`
		var kept: Dictionary = entry.extra if entry != null else {}
		var statuses := {"dead": entry.dead if entry != null else 0, "wounded": entry.wounded if entry != null else 0,
			"released": kept.get("deserted", 0), "captured_current": kept.get("captured_current", 0)}
		var lost := 0
		for status: String in statuses:
			if not ArmySplit.is_whole_count(statuses[status]):
				return {"error": Msg.diag("military_bootstrap.saved_personnel_loss_whole_nonnegative", {"detail": code})}
			statuses[status] = int(statuses[status])
			lost += int(statuses[status])
		if total <= 0 or lost > total:
			return {"error": Msg.diag("military_bootstrap.saved_losses_exceed_equipment_personnel", {"detail": code})}
		var fit := total - lost
		var person := ""
		if fit > 0:
			person = Commanders.pick(repo, candidate, String(unit.get("kingdom_code", "")), MapRegiments.regiment_arm(repo, unit), assigned)
			if person.is_empty():
				return {"error": Msg.diag("military_bootstrap.no_eligible_commander_saved_survivors", {"detail": code})}
			assigned[person] = true
		candidate.military_rosters[code] = UnitRoster.new()
		var remaining: Array = []
		var rows: Array = origins["rows"]
		for origin: Dictionary in rows:
			remaining.append(int(origin["count"]))
		for status: String in statuses:
			var allocation := BattleRounds.apportion(remaining, int(statuses[status]))
			for i: int in rows.size():
				var count := int(allocation[i])
				if count > 0:
					_migration_cohort(candidate, code, rows[i], "commoner", status, count, "", "")
					remaining[i] = int(remaining[i]) - count
		if fit > 0:
			var share := int(repo.bal("army_noble_start_permille"))
			var cap := int(repo.bal("army_noble_cap_permille"))
			if share < 0 or share > cap or cap <= 0 or cap > 1000:
				return {"error": Msg.diag("military_bootstrap.invalid_noble_share_saved_survivors")}
			@warning_ignore("integer_division")
			var nobles := BattleRounds.apportion(remaining, maxi(1, fit * share / 1000))
			var family := (candidate.characters[person] as Character).family_name
			var placed := false
			for i: int in rows.size():
				var noble_count := int(nobles[i])
				var commoners := int(remaining[i]) - noble_count
				if commoners > 0:
					_migration_cohort(candidate, code, rows[i], "commoner", "fit", commoners, "", "")
				if noble_count > 0 and not placed:
					_migration_cohort(candidate, code, rows[i], "noble", "fit", 1, family, person)
					placed = true
					noble_count -= 1
				if noble_count > 0:
					_migration_cohort(candidate, code, rows[i], "noble", "fit", noble_count, family, "")
			var appointment := Roster.assign_commander(repo, candidate, code, person, Msg.make("army.personnel.migration_appointed"))
			if appointment.has("error"):
				return appointment
	var integrity: Variant = _migration_integrity_error(repo, candidate)
	if not integrity.is_empty():
		return {"error": integrity}
	var conflicts := _migration_conflicts(repo, candidate)
	var event_id := "military:migration:personnel:v1"
	candidate.military_events[event_id] = {"request": {"kind": "legacy_personnel_import",
		"reason": Msg.diag("military_bootstrap.personnel_import_preserved", {"estimates": origin_estimates})},
		"result": {"status": "personnel_migrated", "units": codes.size()}}
	candidate.military_migration = {"version": VERSION, "status": "personnel_migrated",
		"organization_pending": true, "event_id": event_id,
		"origin_rule": "saved_equipment_provenance_current_population_weights_with_opening_fallback",
		"reconstructed_provenance": reconstructed, "opening_population_fallback": fallback_sources,
		"origin_estimates": origin_estimates,
		"historical_identity_rule": "unrecorded_anonymous_losses_not_family_facts;surviving_fit_use_configured_noble_share",
		"historical_population_rule": "not_replayed", "recruitment_blocked": not conflicts.is_empty(), "conflicts": conflicts}
	tx.commit(["characters", "army_roster", "military_rosters", "military_cohorts", "military_events", "military_migration"])
	return {"status": "personnel_migrated", "units": codes.size(), "organization_pending": true, "conflicts": conflicts}

## Completed historical organization does not establish the assigned-living cap.
static func _mark_living_pending(repo: DataRepository, state: GameState) -> void:
	for roster: UnitRoster in state.military_rosters.values():
		var assigned := 0
		for id: String in roster.cohort_ids:
			assigned += state.military_cohorts[id].fit + state.military_cohorts[id].wounded
		if assigned > int(repo.bal("army_living_cap_men")):
			state.military_migration.organization_pending = true

static func _migration_cohort(state: GameState, code: String, origin: Dictionary, identity: String,
		status: String, count: int, family: String, person: String) -> void:
	var id := "legacy:%s:%s:%s:%s:%s" % [code, origin["source_province"], origin["source_population_field"], identity, status]
	if person != "":
		id += ":commander"
	var cohort := MilitaryCohort.new()
	cohort.id = id
	cohort.unit_code = code
	cohort.source_province = String(origin["source_province"])
	cohort.source_population_field = String(origin["source_population_field"])
	cohort.identity = identity
	cohort.family_name = family
	cohort.stage = "active"
	cohort.initial = count
	cohort.set_count(status, count)
	if status != "fit":
		cohort.extra["historical_identity"] = "unrecorded"
	cohort.person_id = person
	state.military_cohorts[id] = cohort
	MilitaryIndex.added(state, id)
	UnitRoster.edit_of(state, code).add_cohort(id)

static func _migration_integrity_error(repo: DataRepository, state: GameState) -> Variant:
	var integrity: Variant = integrity_error(repo, state)
	if not Msg.is_blank(integrity):
		return integrity
	if state.military_cohorts.is_empty():
		return Msg.diag("military_bootstrap.military_marker_no_personnel_ledger")
	var named: Dictionary = {}
	for id: String in state.military_cohorts:
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.id != id or not repo.provinces.has(cohort.source_province) \
				or not cohort.source_population_field in Population.FIELDS \
				or not cohort.identity in ["commoner", "noble"] \
				or not cohort.stage in ["active", "assembling"]:
			return Msg.diag("military_bootstrap.invalid_personnel_identity_origin", {"detail": id})
		var total := 0
		for status: String in Roster.PERSONNEL_STATES:
			if cohort.count_of(status) < 0:
				return Msg.diag("military_bootstrap.invalid_personnel_status_count", {"detail": id})
			total += cohort.count_of(status)
		if cohort.initial < 0 or total != cohort.initial:
			return Msg.diag("military_bootstrap.personnel_conservation_failed", {"detail": id})
		var person := cohort.person_id
		if person != "":
			if total != 1 or not state.characters.has(person) or cohort.identity != "noble":
				return Msg.diag("military_bootstrap.invalid_named_personnel_record", {"detail": id})
			if cohort.released != 1:
				if named.has(person):
					return Msg.diag("military_bootstrap.duplicate_serving_named_person", {"detail": person})
				named[person] = true
	var commanders: Dictionary = {}
	for code: String in state.military_rosters:
		var roster: UnitRoster = state.military_rosters[code]
		var person := roster.commander_id
		if person.is_empty():
			continue
		var cohort_id := roster.commander_cohort_id
		var cohort: MilitaryCohort = state.military_cohorts.get(cohort_id)
		var unit: Dictionary = state.army_roster.get(code, {})
		var character: Character = state.characters.get(person) as Character
		var definition: Dictionary = repo.commanders.get(person, {})
		if commanders.has(person) or cohort == null or cohort.person_id != person \
				or cohort.unit_code != code or cohort.fit != 1 \
				or cohort.stage != "active" or character == null \
				or not Msg.is_ok(Commanders.candidate_error(repo, state, person)) \
				or character.kingdom != unit.get("kingdom_code", "") \
				or not MapRegiments.regiment_arm(repo, unit) in String(definition.get("unit_kinds", "")).split("|"):
			return Msg.diag("military_bootstrap.invalid_saved_commander_appointment", {"detail": code})
		commanders[person] = true
	return ""

static func _migration_conflicts(repo: DataRepository, state: GameState) -> Array:
	var origins: Dictionary = {}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		var source := Population.path(cohort.source_province, cohort.source_population_field)
		origins[source] = int(origins.get(source, 0)) + cohort.held()
	var keys := origins.keys()
	keys.sort()
	var conflicts: Array = []
	for source: String in keys:
		var population := int(WorldLedger.value_of(repo, state, source))
		@warning_ignore("integer_division")
		var eligible := population * clampi(int(repo.bal("recruitment_eligible_permille")), 0, 1000) / 1000
		if int(origins[source]) > eligible:
			conflicts.append({"source": source, "occupied": int(origins[source]), "eligible": eligible,
				"reason": Msg.diag("military_bootstrap.residents_exceed_eligible")})
	return conflicts

## Main's version-seven ledger is translated privately, never re-enlisted or charged.
static func _import_main_v7(repo: DataRepository, state: GameState) -> Dictionary:
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var imported: Dictionary = candidate.military_migration["import_main_v7"]
	if not ArmySplit.is_whole_count(imported.get("organization_version", -1)) \
			or int(imported["organization_version"]) > 1:
		return {"error": Msg.diag("military_bootstrap.unsupported_saved_military_organization_version")}
	var version := int(imported["organization_version"])
	if candidate.military_import_cohorts.is_empty() and candidate.military_import_rosters.is_empty() and candidate.military_events.is_empty():
		if version > 0:
			return {"error": Msg.diag("military_bootstrap.completed_organization_no_ledger")}
		candidate.military_migration = {}
		var legacy := migrate(repo, candidate)
		if legacy.has("error"):
			return legacy
	else:
		for id: String in candidate.military_import_cohorts:
			var cohort: Dictionary = candidate.military_import_cohorts[id]
			if cohort.get("stage", "") == "mustering":
				cohort["stage"] = "assembling"
			var error: Variant = Roster.record_error(repo, cohort)
			if not error.is_empty():
				return {"error": Msg.diag("military_bootstrap.record_invalid", {"detail": error, "id": id})}
		# validated: the records become typed cohorts
		candidate.military_cohorts = {}
		StateRecord.load_table(GameState.whole(candidate.military_import_cohorts), candidate.military_cohorts)
		candidate.military_import_cohorts = {}
		MilitaryIndex.invalidate(candidate)
		candidate.military_rosters = {}
		StateRecord.load_table(GameState.whole(candidate.military_import_rosters), candidate.military_rosters)
		candidate.military_import_rosters = {}
		for code: String in candidate.military_rosters:
			var roster: UnitRoster = candidate.military_rosters[code]
			var person := roster.commander_id
			if person.is_empty():
				continue
			var matches: Array = []
			for id: String in roster.cohort_ids:
				var cohort: MilitaryCohort = candidate.military_cohorts.get(id)
				if cohort != null and cohort.person_id == person and cohort.fit == 1 and cohort.stage == "active":
					matches.append(id)
			if matches.size() != 1:
				return {"error": Msg.diag("military_bootstrap.saved_commander_needs_one_existing", {"detail": code})}
			UnitRoster.edit_of(candidate, code).set_commander_cohort(matches[0])
		for id: String in candidate.military_events:
			var converted := _main_receipt(id, candidate.military_events[id])
			if converted.has("error"):
				return converted
			candidate.military_events[id] = converted
		candidate.military_migration = {"version": VERSION, "status": "main_v7_imported"}
	for code: String in candidate.army_roster:
		var source := ArmySplit.saved_sources(repo, candidate.army_roster[code])
		if source.has("error"):
			return source
		candidate.army_roster[code]["source_parts"] = source["parts"]
	var integrity: Variant = _migration_integrity_error(repo, candidate)
	if not integrity.is_empty():
		return {"error": integrity}
	var conflicts: Array = imported.get("conflicts", []).duplicate(true)
	for conflict: Dictionary in _migration_conflicts(repo, candidate):
		if not conflict in conflicts:
			conflicts.append(conflict)
	candidate.military_migration.merge({"version": VERSION, "organization_version": version,
		"organization_pending": version == 0 or bool(imported.get("organization_pending", false)),
		"unit_mapping": imported.get("unit_mapping", {}).duplicate(true),
		"conflicts": conflicts, "recruitment_blocked": not conflicts.is_empty(),
		"import_evidence": imported.duplicate(true), "historical_population_rule": "not_replayed"}, true)
	for battle: Dictionary in BattleSystem.edit_all(candidate):
		if bool(battle.get("ended", false)) or bool(battle.get("finished", false)):
			continue
		if not battle.has("id") or not battle.get("att", null) is Array or not battle.get("def", null) is Array:
			return {"error": Msg.diag("military_bootstrap.malformed_saved_active_battlefield")}
		BattleRules.freeze(repo, candidate, battle)
		BattleFormation.ensure(battle)
		if not battle.has("actions"):
			battle["actions"] = {"att": {"kind": "attack", "reason": Msg.make("battle.reason.resume_engagement")},
				"def": {"kind": "hold", "reason": Msg.make("battle.reason.defend_engagement")}}
	# Completed main organization IDs are authoritative even if today's cap differs.
	if version == 1:
		candidate.military_migration["organization_pending"] = false
	_mark_living_pending(repo, candidate)
	for field: String in ["army_roster", "military_events", "military_migration"]:
		candidate.set(field, GameState.whole(candidate.get(field)))
	tx.commit(["characters", "army_roster", "military_rosters", "military_import_rosters", "military_cohorts", "military_import_cohorts",
		"military_events", "military_migration", "battles"])
	return {"status": "main_v7_imported", "organization_pending": candidate.military_migration["organization_pending"]}


static func _main_receipt(id: String, receipt: Variant) -> Dictionary:
	if id.strip_edges().is_empty():
		return {"error": Msg.diag("military_bootstrap.military_receipt_needs_event_id")}
	if not receipt is Dictionary:
		return {"error": Msg.diag("military_bootstrap.military_receipt_record", {"detail": id})}
	if receipt.has("request") or receipt.has("request_digest") or receipt.has("result"):
		var receipt_err: Variant = _receipt_error(receipt)
		return {"error": Msg.diag("military_bootstrap.receipt_invalid", {"detail": receipt_err, "id": id})} if not Msg.is_blank(receipt_err) else receipt.duplicate(true)
	if not receipt.get("kind", null) is String or not receipt.get("reason", null) is String:
		return {"error": Msg.diag("military_bootstrap.military_receipt_needs_kind_reason", {"detail": id})}
	var kind := String(receipt.get("kind", ""))
	var reason := String(receipt.get("reason", ""))
	if id.is_empty() or kind.is_empty() or reason.strip_edges().is_empty():
		return {"error": Msg.diag("military_bootstrap.malformed_historical_military_receipt", {"detail": id})}
	if not kind in ["transition", "mobilize", "initialize_historical", "bind_person", "organization"]:
		return {"error": Msg.diag("military_bootstrap.unknown_historical_military_receipt", {"detail": id})}
	if kind != "organization" and not receipt.get("payload", null) is Array:
		return {"error": Msg.diag("military_bootstrap.historical_military_payload_array", {"detail": id})}
	var request := {"kind": kind, "reason": reason}
	var result := {"status": "applied", "event_id": id}
	if kind == "transition":
		var normalized := Roster.normalize_rows(receipt.get("payload", []), ["cohort_id", "from", "to"])
		if normalized.has("error") or normalized.get("rows", []).is_empty():
			return {"error": Msg.diag("military_bootstrap.malformed_historical_personnel_transition_receipt", {"detail": id})}
		request["changes"] = normalized["rows"]
		result["changes"] = normalized["rows"].duplicate(true)
	elif kind == "mobilize":
		var recruits: Array = []
		for old: Variant in receipt.get("payload", []):
			if not old is Dictionary:
				return {"error": Msg.diag("military_bootstrap.historical_recruit_record", {"detail": id})}
			var row: Dictionary = old.duplicate(true)
			row["count"] = old.get("initial", 0)
			if row.get("stage", "") == "mustering":
				row["stage"] = "assembling"
			recruits.append(row)
		var normalized := Roster.normalize_rows(recruits, ["id", "unit_code", "source_province", "source_population_field", "identity", "family_name", "stage", "person_id"])
		if normalized.has("error") or normalized.get("rows", []).is_empty():
			return {"error": Msg.diag("military_bootstrap.malformed_historical_personnel_mobilization_receipt", {"detail": id})}
		request["recruits"] = normalized["rows"]
		result["cohort_ids"] = recruits.map(func(row: Dictionary) -> String: return String(row["id"]))
	else:
		request["legacy_payload"] = receipt.duplicate(true)
	var converted := {"request": request, "result": result, "legacy_evidence": receipt.duplicate(true)}
	var error: Variant = _receipt_error(converted)
	return {"error": Msg.diag("military_bootstrap.receipt_invalid", {"detail": error, "id": id})} if not Msg.is_blank(error) else converted


## Validate saved replay data structurally, without replaying historical losses or
## requiring historical units to remain live. Every supported kind has a schema.
static func _receipt_error(receipt: Dictionary) -> Variant:
	if receipt.has("request_digest"):
		# a mobilization saved since version 8 (MilitaryRoster.receipt): its digest and result
		var result_d: Variant = receipt.get("result", null)
		if not receipt["request_digest"] is String or String(receipt["request_digest"]).length() != 64 \
				or not result_d is Dictionary or result_d.get("status") != "applied" \
				or not _receipt_ids(result_d.get("cohort_ids"), false):
			return Msg.diag("military_bootstrap.invalid_recruitment_receipt_digest")
		return ""
	if not receipt.get("request", null) is Dictionary or not receipt.get("result", null) is Dictionary:
		return Msg.diag("military_bootstrap.military_receipt_request_result_records")
	var request: Dictionary = receipt["request"]
	var result: Dictionary = receipt["result"]
	if not request.get("kind", null) is String:
		return Msg.diag("military_bootstrap.military_receipt_kind_text")
	var kind: String = request["kind"]
	if kind != "military_wages" and not _receipt_reason(request.get("reason")):
		return Msg.diag("military_bootstrap.military_receipt_needs_reason")
	match kind:
		"transition", "transfer_units", "mobilize":
			var field := "changes" if kind == "transition" else ("orders" if kind == "transfer_units" else "recruits")
			var error: Variant = _receipt_rows_error(request.get(field), kind)
			if not Msg.is_blank(error):
				return error
			if result.get("status") != "applied":
				return Msg.diag("military_bootstrap.personnel_receipt_result_applied")
			if kind == "mobilize":
				if not _receipt_ids(result.get("cohort_ids"), false) or result["cohort_ids"] != request["recruits"].map(func(row: Dictionary) -> String: return row["id"]):
					return Msg.diag("military_bootstrap.recruitment_receipt_needs_original_cohort")
			elif result.has("changes"):
				if not Msg.is_blank(_receipt_rows_error(result["changes"], "transition")) or (kind == "transition" and result["changes"] != request["changes"]):
					return Msg.diag("military_bootstrap.personnel_receipt_invalid_result_changes")
			elif not _receipt_lines(result.get("population")):
				return Msg.diag("military_bootstrap.personnel_receipt_needs_population_results")
		"activate":
			if not _receipt_ids(request.get("cohort_ids"), false) or result.get("status") != "active" or result.get("cohort_ids") != request["cohort_ids"]:
				return Msg.diag("military_bootstrap.invalid_activation_receipt")
		"legacy_personnel_import":
			if result.get("status") != "personnel_migrated" or not _receipt_count(result.get("units", -1)):
				return Msg.diag("military_bootstrap.invalid_personnel_import_receipt")
		"military_wages":
			if not _receipt_count(request.get("tick", -1)) or result.get("status") != "applied" or not _receipt_count(result.get("monthly_wages", -1)) or not result.get("breakdown", null) is Array or not _receipt_lines(result.get("lines")) or not _receipt_text(result.get("reason")):
				return Msg.diag("military_bootstrap.invalid_wage_receipt")
		"battle_round":
			if not _receipt_ids(request.get("att"), true) or not _receipt_ids(request.get("def"), true) or not request.get("tier", null) is Dictionary:
				return Msg.diag("military_bootstrap.invalid_battle_round_request")
			for code: Variant in result:
				var loss: Variant = result[code]
				if not code is String or not loss is Dictionary or not code in request["att"] + request["def"]:
					return Msg.diag("military_bootstrap.invalid_battle_round_result")
				if not _receipt_count(loss.get("dead", -1)) or not _receipt_count(loss.get("wounded", -1)) or not _receipt_integer(loss.get("morale")) or not _receipt_text(loss.get("reason")):
					return Msg.diag("military_bootstrap.invalid_battle_casualty_result")
		"initialize_historical", "bind_person", "organization":
			var legacy: Variant = request.get("legacy_payload")
			if not legacy is Dictionary or legacy.get("kind") != kind or legacy.get("reason") != request["reason"] or result.get("status") != "applied":
				return Msg.diag("military_bootstrap.invalid_historical_military_receipt")
			if kind == "organization":
				if not legacy.get("aliases", null) is Dictionary:
					return Msg.diag("military_bootstrap.invalid_historical_organization_aliases")
				for code: Variant in legacy["aliases"]:
					if not _receipt_text(code) or not _receipt_ids(legacy["aliases"][code], false):
						return Msg.diag("military_bootstrap.invalid_historical_organization_alias")
			else:
				if not legacy.get("payload", null) is Array or legacy["payload"].is_empty():
					return Msg.diag("military_bootstrap.invalid_historical_personnel_payload")
				for row: Variant in legacy["payload"]:
					if not row is Dictionary:
						return Msg.diag("military_bootstrap.historical_personnel_entry_record")
					if kind == "bind_person":
						if not _receipt_text(row.get("source_id")) or not _receipt_text(row.get("cohort_id")):
							return Msg.diag("military_bootstrap.invalid_historical_named_person_binding")
					elif not _receipt_count(row.get("initial", -1)) or not _receipt_text(row.get("id")) or not _receipt_text(row.get("unit_code")):
						return Msg.diag("military_bootstrap.invalid_historical_personnel_initialization")
		_:
			return Msg.diag("military_bootstrap.unknown_military_receipt_kind")
	return ""

static func _receipt_rows_error(rows: Variant, kind: String) -> Variant:
	if not rows is Array or rows.is_empty():
		return Msg.diag("military_bootstrap.personnel_receipt_needs_entries")
	for row: Variant in rows:
		if not row is Dictionary or not _receipt_count(row.get("count", -1)) or int(row["count"]) <= 0:
			return Msg.diag("military_bootstrap.personnel_receipt_needs_positive_whole")
		if kind == "mobilize":
			for field: String in ["id", "unit_code", "source_province", "source_population_field", "identity", "family_name", "stage", "person_id"]:
				if not row.get(field, null) is String:
					return Msg.diag("military_bootstrap.invalid_recruitment_receipt_text")
			if not _receipt_text(row["id"]) or not _receipt_text(row["unit_code"]) or not _receipt_text(row["source_province"]) or not row["source_population_field"] in Population.FIELDS or not row["identity"] in ["commoner", "noble"] or not row["stage"] in ["active", "assembling"]:
				return Msg.diag("military_bootstrap.invalid_recruitment_receipt_origin_identity")
		else:
			var id_field := "cohort_id" if kind == "transition" else "unit_code"
			if not _receipt_text(row.get(id_field)) or not row.get("from", null) is String or not row.get("to", null) is String or not row["to"] in Roster.TRANSITIONS.get(row["from"], []):
				return Msg.diag("military_bootstrap.invalid_personnel_receipt_transition")
	return ""

static func _receipt_text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()

## A receipt's reason: text (an older save's) or a message, never blank.
static func _receipt_reason(value: Variant) -> bool:
	return _receipt_text(value) or (Msg.is_message(value) and not Msg.is_blank(value))

static func _receipt_ids(value: Variant, allow_empty: bool) -> bool:
	if not value is Array or (not allow_empty and value.is_empty()):
		return false
	var seen: Dictionary = {}
	for id: Variant in value:
		if not _receipt_text(id) or seen.has(id):
			return false
		seen[id] = true
	return true

static func _receipt_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))

static func _receipt_count(value: Variant) -> bool:
	return _receipt_integer(value) and float(value) >= 0

static func _receipt_lines(value: Variant) -> bool:
	if not value is Array:
		return false
	for line: Variant in value:
		if not line is Dictionary or not _receipt_text(line.get("path")) or not _receipt_text(line.get("reason")) or not _receipt_integer(line.get("delta")) or not _receipt_integer(line.get("value")):
			return false
	return true
