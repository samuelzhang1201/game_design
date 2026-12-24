class_name RecruitmentSystem
extends RefCounted
const Quality := preload("res://scripts/kernel/military_quality.gd")
## Quotes are read-only. A paid project reserves people and equipment together;
## only effective day-ends activate them, through the same personnel ledger.
## A project is `assembling`, or `paused` while something that can still change
## stops it; `complete` and `ended` are over (is_open). A levy whose regiment is
## lost for good ends (__lost).

## Whether a project still has its people mustering.
static func is_open(project: Dictionary) -> bool:
	return not project.get("status", "") in ["complete", "ended"]

static func normalize(request: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in ["request_id", "mode", "arm", "unit_code", "source_province", "source_population_field", "assembly_town", "commander_id"]:
		var value: Variant = request.get(key, "new" if key == "mode" else "")
		if not value is String:
			return {"error": Msg.make("order.refused.recruit_field_not_text", {"field": key})}
		out[key] = value
	for key: String in ["total", "noble_permille"]:
		var value: Variant = request.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floor(float(value)):
			return {"error": Msg.make("order.refused.recruit_field_not_whole", {"field": key})}
		out[key] = int(value)
	if String(out["request_id"]).strip_edges().is_empty() or not out["mode"] in ["new", "reinforce"]:
		return {"error": Msg.make("order.refused.recruit_no_request")}
	if int(out["total"]) <= 0:
		return {"error": Msg.make("order.refused.recruit_no_people")}
	if out["mode"] == "new" and out["unit_code"] != "":
		return {"error": Msg.make("order.refused.recruit_new_unit_named")}
	return out

static func replay(state: GameState, request: Dictionary) -> Dictionary:
	var normalized := normalize(request)
	if normalized.has("error"):
		return normalized
	var project: Dictionary = state.recruitment_projects.get(normalized["request_id"], {})
	if project.is_empty():
		return {}
	if project["request"] != normalized:
		return {"error": Msg.make("order.refused.recruit_request_reused")}
	return (project["result"] as Dictionary).duplicate(true)

## Pending new units own assembling personnel before any equipment unit exists.
static func pending_new_units(repo: DataRepository, state: GameState) -> Dictionary:
	var units: Dictionary = {}
	for id: String in state.recruitment_projects:
		var project: Variant = state.recruitment_projects[id]
		if not project is Dictionary: return {"error": Msg.diag("recruitment_system.saved_recruitment_project_record")}
		if not is_open(project): continue
		if not project.get("request", null) is Dictionary: return {"error": Msg.diag("recruitment_system.saved_recruitment_needs_request")}
		var request := normalize(project.request)
		if request.has("error"): return request
		if request.mode != "new": continue
		var root := String(project.get("unit_code", ""))
		var codes: Variant = project.get("unit_codes", [root])
		var ids: Variant = project.get("cohort_ids")
		if request.request_id != id or root == "" or not codes is Array or not root in codes \
				or not ids is Array or ids.is_empty() or not project.get("quote", null) is Dictionary \
				or not project.get("result", null) is Dictionary or not project.get("equipment", null) is Dictionary:
			return {"error": Msg.diag("recruitment_system.saved_new_assembly_needs_original")}
		var quoted: Dictionary = project.quote
		var result: Dictionary = project.result
		var last_day: Variant = project.get("last_processed_day")
		var types := repo.world_table("military", "unit_types")
		var arm := String(request.arm)
		if not project.get("status", "") in ["assembling", "paused"] or not types.has(arm) \
				or not ArmySplit.is_whole_count(types[arm].get("crew", 0)) or int(types[arm].get("crew", 0)) <= 0 \
				or quoted.get("arm", "") != arm or quoted.get("unit_code", "") != root \
				or quoted.get("needs_commander", false) != true or project.get("commander_id", "") != request.commander_id \
				or String(request.commander_id) == "" or not quoted.get("equipment", null) is Dictionary \
				or project.equipment != quoted.equipment or project.equipment.size() != 1 \
				or not ArmySplit.is_whole_count(project.equipment.get(arm, -1)) or int(project.equipment.get(arm, 0)) <= 0 \
				or not ArmySplit.is_whole_count(quoted.get("gold", -1)) or int(quoted.get("gold", 0)) <= 0 \
				or result.get("gold", -1) != quoted.gold or result.get("unit_code", "") != root \
				or result.get("request_id", "") != id or result.get("status", "") != "assembling" \
				or not ArmySplit.is_whole_count(project.get("build_days", -1)) or int(project.get("build_days", 0)) <= 0 \
				or project.get("build_days", -1) != quoted.get("build_days", -2) \
				or not ArmySplit.is_whole_count(project.get("worked_days", -1)) \
				or not (last_day is int or last_day is float) or not is_finite(float(last_day)) or float(last_day) != floor(float(last_day)):
			return {"error": Msg.diag("recruitment_system.saved_new_assembly_needs_complete")}
		if codes.size() > 1 and not project.has("equipment_by_unit"):
			return {"error": Msg.diag("recruitment_system.saved_split_assembly_needs_paid")}
		if project.has("equipment_by_unit"):
			var allocation: Variant = project.equipment_by_unit
			if not allocation is Dictionary or allocation.size() != codes.size():
				return {"error": Msg.diag("recruitment_system.saved_new_assembly_needs_every")}
			var equipment := 0
			for code: Variant in codes:
				var gear: Variant = allocation.get(code)
				if not gear is Dictionary: return {"error": Msg.diag("recruitment_system.saved_new_assembly_invalid_equipment")}
				for kind: Variant in gear:
					if kind != arm or not ArmySplit.is_whole_count(gear[kind]):
						return {"error": Msg.diag("recruitment_system.saved_new_assembly_invalid_equipment")}
					equipment += int(gear[kind])
			if equipment != int(project.equipment[arm]):
				return {"error": Msg.diag("recruitment_system.saved_new_assembly_conserve_paid")}
		var referenced: Dictionary = {}
		var total := 0
		var officers := 0
		for code: Variant in codes:
			if not code is String or code == "" or units.has(code) or not state.military_rosters.has(code):
				return {"error": Msg.diag("recruitment_system.saved_new_assembly_invalid_multiply")}
			var roster: UnitRoster = state.military_rosters[code]
			if roster.cohort_ids.is_empty():
				return {"error": Msg.diag("recruitment_system.saved_new_assembly_no_reserved")}
			for cohort_id: Variant in roster.cohort_ids:
				if not cohort_id is String: return {"error": Msg.diag("recruitment_system.saved_new_assembly_cohort_ids")}
				var cohort: MilitaryCohort = state.military_cohorts.get(String(cohort_id))
				if referenced.has(cohort_id) or not cohort_id in ids or cohort == null or cohort.id != cohort_id \
						or cohort.unit_code != code or cohort.stage != "assembling" or cohort.initial < 0:
					return {"error": Msg.diag("recruitment_system.saved_new_assembly_inconsistent_reserved")}
				if cohort.source_province != request.source_province or cohort.source_population_field != request.source_population_field:
					return {"error": Msg.diag("recruitment_system.saved_new_assembly_changed_paid")}
				if cohort.person_id != "":
					if cohort.person_id != request.commander_id or cohort.initial != 1:
						return {"error": Msg.diag("recruitment_system.saved_new_assembly_changed_named")}
					officers += 1
				referenced[cohort_id] = true
				total += cohort.initial
			units[code] = id
		if referenced.size() != ids.size() or total != int(request.total) or officers != 1:
			return {"error": Msg.diag("recruitment_system.saved_new_assembly_conserve_paid_2")}
	return {"units": units}

static func quote(repo: DataRepository, state: GameState, request: Dictionary) -> Dictionary:
	var req := normalize(request)
	if req.has("error"):
		return req
	var previous := replay(state, req)
	if previous.has("error"):
		return previous
	if not previous.is_empty():
		return (state.recruitment_projects[req["request_id"]]["quote"] as Dictionary).duplicate(true)
	if not state.day_resolution.is_empty():
		return {"error": Msg.make("order.refused.recruit_day_pending")}
	if bool(state.military_migration.get("recruitment_blocked", false)) or bool(state.military_migration.get("organization_pending", false)):
		return {"error": Msg.make("order.refused.recruit_migration_pending")}
	var realm := repo.resolve_realm("player_realm")
	var province := String(req["source_province"])
	var town := String(req["assembly_town"])
	if not repo.provinces.has(province) or not req["source_population_field"] in MilitaryPopulation.FIELDS:
		return {"error": Msg.make("order.refused.recruit_bad_origin")}
	if MapOwnership.owner_of(repo, state, province) != realm or not repo.burgs.has(town) \
			or String(repo.burgs[town]["province_code"]) != province or not ArmyGround.holds(repo, state, realm, town):
		return {"error": Msg.make("order.refused.recruit_town_not_held")}
	# ECONOMY_SYSTEM.md §5.1: in a house's province the crown recruits only at its regard
	var holder := MapManors.controller_of(repo, state, province)
	if holder in HouseContract.houses(repo, state) and HouseContract.regard(repo, state, holder) < int(repo.bal("recruit_house_min_regard")):
		return {"error": Msg.make("order.refused.recruit_house_regard", {"house": holder, "province": province})}
	var code := "recruited:" + String(req["request_id"]) if req["mode"] == "new" else String(req["unit_code"])
	var unit: Dictionary = state.army_roster.get(code, {})
	var arm := String(req["arm"])
	var living := 0
	var existing_nobles := 0
	var needs_officer := true
	if req["mode"] == "new":
		if state.army_roster.has(code) or state.military_rosters.has(code):
			return {"error": Msg.make("order.refused.recruit_identity_in_use")}
	else:
		if unit.is_empty() or String(unit.get("kingdom_code", "")) != realm or not state.regiments.has(code) or (state.regiments[code] as Regiment).tie_read().captured:
			return {"error": Msg.make("order.refused.recruit_no_unit")}
		arm = MapRegiments.regiment_arm(repo, unit)
		if String(req["arm"]) != "" and req["arm"] != arm:
			return {"error": Msg.make("order.refused.recruit_wrong_arm")}
		living = MilitaryRoster.living(state, code)
		# a regiment with nobody left is raised anew where it stands: nobody could bring it to the town
		if living == 0:
			var elsewhere := __place_refusal(repo, state, code, town)
			if not Msg.is_ok(elsewhere): return {"error": elsewhere}
		existing_nobles = _nobles(state, code)
		var current := UnitRoster.commander_of(state, code)
		needs_officer = current == ""
		if not needs_officer and req["commander_id"] != current:
			return {"error": Msg.make("order.refused.recruit_replaces_commander")}
	var cap_refusal := MilitaryRoster.capacity_error(repo, state, code, int(req["total"]))
	if not Msg.is_ok(cap_refusal): return {"error": cap_refusal}
	for project: Dictionary in state.recruitment_projects.values():
		if is_open(project) and code in project.get("unit_codes", [project.get("unit_code", "")]):
			return {"error": Msg.make("order.refused.recruit_already_assembling")}
	var types := repo.world_table("military", "unit_types")
	if not types.has(arm) or not repo.recruitment.has(arm):
		return {"error": Msg.make("order.refused.recruit_no_contract")}
	var row: Dictionary = repo.recruitment[arm]
	var crew := int(types[arm].get("crew", 0))
	var total := int(req["total"])
	if crew <= 0 or (req["mode"] == "new" and total % crew != 0):
		return {"error": Msg.make("order.refused.recruit_partial_crew")}
	if int(row.get("requires_port", 0)) != 0 and String(repo.burgs[town].get("is_port", "0")) != "1":
		return {"error": Msg.make("order.refused.recruit_needs_port")}
	if arm == "fleet" and _port_berth(repo, town) == ArmyGround.NONE:
		return {"error": Msg.make("order.refused.recruit_port_no_water")}
	var pooled := false
	for split: Dictionary in repo.army_split:
		if split["arm"] == arm:
			pooled = bool(split.get("pooled", false))
	if req["mode"] == "new" and pooled:
		for other: Dictionary in state.army_roster.values():
			if String(other["kingdom_code"]) == realm and MapRegiments.regiment_arm(repo, other) == arm:
				return {"error": Msg.make("order.refused.recruit_reinforce_train")}
	var capacity := MilitaryRoster.personnel_capacity(repo, unit)
	@warning_ignore("integer_division")
	var equipment := maxi(0, (living + total - capacity + crew - 1) / crew)
	var composition := MilitaryRoster.composition(living + total, int(req["noble_permille"]), int(repo.bal("army_noble_cap_permille")))
	if composition.has("error"):
		return composition
	var added_nobles := int(composition["noble_troops"]) + 1 - existing_nobles
	if added_nobles < (1 if needs_officer else 0) or added_nobles > total:
		return {"error": Msg.make("order.refused.recruit_noble_share_unreachable")}
	var officer := String(req["commander_id"])
	var refusal := MilitaryCommanders.candidate_error(repo, state, officer)
	if not Msg.is_ok(refusal) or not repo.commanders.has(officer):
		return {"error": refusal if not Msg.is_ok(refusal) else Msg.make("order.refused.recruit_choose_commander")}
	if (state.characters[officer] as Character).kingdom != realm or not arm in String(repo.commanders[officer]["unit_kinds"]).split("|"):
		return {"error": Msg.make("order.refused.recruit_commander_unqualified")}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.person_id == officer and cohort.released != 1:
			if needs_officer or cohort.unit_code != code or cohort.fit != 1 or cohort.stage != "active":
				return {"error": Msg.make("order.refused.recruit_commander_busy")}
	var available := MilitaryPopulation.available(repo, state, province, String(req["source_population_field"]))
	for key: String in ["commoner_gold", "noble_gold", "commander_gold", "equipment_gold_per_element", "build_days"]:
		var raw := String(row.get(key, ""))
		if not raw.is_valid_int() or int(raw) < 0:
			return {"error": Msg.make("order.refused.recruit_bad_contract", {"field": key})}
	var gold := (total - added_nobles) * int(row["commoner_gold"]) + added_nobles * int(row["noble_gold"]) \
		+ (int(row["commander_gold"]) if needs_officer else 0) + equipment * int(row["equipment_gold_per_element"])
	if gold <= 0 or int(row["build_days"]) <= 0:
		return {"error": Msg.make("order.refused.recruit_no_price")}
	var old_quality := Quality.profile(repo, state, code)
	var fit: Dictionary = old_quality["fit_by_identity"]
	var alive: Dictionary = old_quality["living_by_identity"]
	var quality := Quality.from_counts(repo, int(fit["commoner"]) + total - added_nobles, int(fit["noble"]) + added_nobles,
		int(alive["commoner"]) - int(fit["commoner"]), int(alive["noble"]) - int(fit["noble"]))
	var at := {"regiment_code": code, "x": repo.burgs[town]["x"], "y": repo.burgs[town]["y"], "is_naval": "1" if arm == "fleet" else "0"}
	var food_product := int(quality["supply_milli"]) * int(repo.bal("army_supply_per_head_permille")) * int(ArmyTerrain.height_tier(repo, at)["supply_permille"])
	@warning_ignore("integer_division")
	var food_month := maxi(1, food_product / 1_000_000_000) if food_product > 0 else 0
	var offer := {"gold": gold, "unit_code": code, "arm": arm, "equipment": {arm: equipment},
		"added_nobles": added_nobles, "needs_commander": needs_officer,
		"composition": {"commoners": total - added_nobles, "noble_troops": added_nobles - (1 if needs_officer else 0), "commander": 1 if needs_officer else 0},
		"final_composition": composition, "build_days": int(row["build_days"]),
		"earliest_completion_day": state.absolute_day() + int(row["build_days"]) - 1,
		"quality": quality, "food_per_month": food_month, "available_population": available}
	var refusals: Array = []
	if available < total:
		refusals.append(Msg.make("order.refused.recruit_short_civilians", {"available": available}))
	if BattleOrders.available_gold(state) < gold:
		refusals.append(Msg.make("order.refused.recruit_short_gold", {"gold": gold}))
	if refusals.size() == 1:
		offer["error"] = refusals[0]
	elif refusals.size() > 1:
		offer["error"] = Msg.make("order.refused.recruit_short_both", {"first": refusals[0], "second": refusals[1]})
	return offer

## The UI asks for legal choices, never invents a qualification rule.
static func available_commanders(repo: DataRepository, state: GameState, arm: String, code := "") -> Array[String]:
	var ids := repo.commanders.keys()
	ids.sort()
	var out: Array[String] = []
	for id: String in ids:
		if not Msg.is_ok(MilitaryCommanders.candidate_error(repo, state, id)) or (state.characters[id] as Character).kingdom != repo.resolve_realm("player_realm") \
				or not arm in String(repo.commanders[id]["unit_kinds"]).split("|"):
			continue
		var available := true
		for cohort: MilitaryCohort in state.military_cohorts.values():
			if cohort.person_id != id or cohort.released == 1:
				continue
			if code == "" or cohort.unit_code != code or cohort.stage != "active" \
					or cohort.fit != 1 or UnitRoster.commander_of(state, code) != id:
				available = false
		if available:
			out.append(id)
	return out

static func recruit(repo: DataRepository, state: GameState, request: Dictionary) -> Dictionary:
	var previous := replay(state, request)
	if not previous.is_empty():
		return previous
	var req := normalize(request)
	var offer := quote(repo, state, req)
	if offer.has("error"):
		return offer
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var id := String(req["request_id"])
	var code := String(offer["unit_code"])
	var family := (state.characters[req["commander_id"]] as Character).family_name
	var rows: Array = []
	for kind: String in ["commoners", "noble_troops", "commander"]:
		var count := int(offer["composition"][kind])
		if count == 0:
			continue
		rows.append({"id": "recruit:" + id + ":" + kind, "unit_code": code, "count": count,
			"source_province": req["source_province"], "source_population_field": req["source_population_field"],
			"identity": "commoner" if kind == "commoners" else "noble", "stage": "assembling",
			"family_name": "" if kind == "commoners" else family,
			"person_id": req["commander_id"] if kind == "commander" else ""})
	var enlisted := MilitaryRoster.mobilize(repo, candidate, "recruit:" + id, rows, Msg.make("army.personnel.assembly_enlisted", {"town": String(req["assembly_town"])}))
	if enlisted.has("error"):
		return enlisted
	# a new unit has no name before it is mustered: the town stands for it
	var why := Msg.make("world.reason.recruitment_paid", {"regiment": code}) if req["mode"] != "new" \
		else Msg.make("world.reason.recruitment_paid_new", {"town": String(req["assembly_town"])})
	var paid := WorldLedger.apply(repo, candidate, "metrics.treasury", -int(offer["gold"]), why, "recruit:" + id)
	if not paid.moved() or int(paid.delta) != -int(offer["gold"]):
		return {"error": Msg.make("order.refused.recruit_treasury_failed")}
	var result := {"status": "assembling", "request_id": id, "unit_code": code, "gold": int(offer["gold"]),
		"effects": [Change.OfMetric.new("treasury", -int(offer["gold"]), paid.reason, true).to_dict()]}
	candidate.recruitment_projects[id] = {"request": req, "unit_code": code, "cohort_ids": enlisted["cohort_ids"],
		"commander_id": req["commander_id"], "equipment": offer["equipment"], "build_days": offer["build_days"],
		"worked_days": 0, "last_processed_day": state.absolute_day() - 1, "status": "assembling", "pause_reason": "",
		"issued_day": state.absolute_day(), "quote": offer, "result": result}
	_commit(tx)
	return result.duplicate(true)

static func step_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var ids := state.recruitment_projects.keys()
	ids.sort()
	for id: String in ids:
		var original: Dictionary = state.recruitment_projects[id]
		if not is_open(original) or int(original["last_processed_day"]) >= state.absolute_day():
			continue
		var project := original
		var lost := __lost(repo, state, project)
		if not Msg.is_ok(lost) and __end(repo, state, id, lost):
			events.append({"kind": "recruitment", "request_id": id, "status": project["status"],
				"reason": lost, "composition": {}})
			continue
		var refusal: Variant = _progress_refusal(repo, state, project)
		if Msg.is_ok(refusal):
			if int(project["worked_days"]) + 1 < int(project["build_days"]):
				project["worked_days"] = int(project["worked_days"]) + 1
			else:
				# Only the last day changes more than the project itself: a
				# completion that fails must not publish partial units or activation.
				var tx := StateTx.begin(state)
				var done: Dictionary = tx.work.recruitment_projects[id]
				done["worked_days"] = int(done["worked_days"]) + 1
				refusal = _complete(repo, tx.work, id)
				if Msg.is_ok(refusal):
					_commit(tx)
					project = done
				else:
					tx.rollback()
		project["last_processed_day"] = state.absolute_day()
		if not Msg.is_ok(refusal):
			project["status"] = "paused"
			project["pause_reason"] = refusal
		elif project["status"] != "complete":
			project["status"] = "assembling"
			project["pause_reason"] = ""
		events.append({"kind": "recruitment", "request_id": id, "status": project["status"],
			"reason": project.get("completion_reason", project["pause_reason"]),
			"composition": project.get("completion_composition", {}).duplicate(true)})
	return events

## Msg.ok(), or why the assembly pauses, a message.
static func _progress_refusal(repo: DataRepository, state: GameState, project: Dictionary) -> Variant:
	var req: Dictionary = project["request"]
	var realm := repo.resolve_realm("player_realm")
	var town := String(req["assembly_town"])
	if not repo.burgs.has(town) or MapOwnership.owner_of(repo, state, String(req["source_province"])) != realm \
			or not ArmyGround.holds(repo, state, realm, town):
		return Msg.make("order.refused.recruit_town_lost")
	# only a commander the levy brings is needed: recruits join a regiment whoever commands it, or nobody
	if bool(project["quote"]["needs_commander"]):
		var refusal := MilitaryCommanders.candidate_error(repo, state, String(project["commander_id"]))
		if not Msg.is_ok(refusal):
			return refusal
	for id: String in project["cohort_ids"]:
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if cohort == null or cohort.stage != "assembling" or cohort.fit != cohort.initial:
			return Msg.make("order.refused.recruit_personnel_gone")
	if req["mode"] == "reinforce":
		for code: String in project.get("unit_codes", [project["unit_code"]]):
			if not state.army_roster.has(code) or not state.regiments.has(code) \
					or ArmySystem.realm_of(repo, code, state) != realm:
				return Msg.make("order.refused.recruit_unit_gone")
			var elsewhere := __place_refusal(repo, state, code, town)
			if not Msg.is_ok(elsewhere):
				return elsewhere
			for battle: Dictionary in state.battles:
				if code in battle.get("att", []) or code in battle.get("def", []):
					return Msg.make("order.refused.recruit_unit_in_battle")
	return Msg.ok()

## Msg.ok() when the regiment stands where its recruits muster, in `town` or at
## its berth, else why not.
static func __place_refusal(repo: DataRepository, state: GameState, code: String, town: String) -> Dictionary:
	var entry: Regiment = state.regiments[code]
	if entry.order == ArmySystem.ORDER_MARCH:
		return Msg.make("order.refused.recruit_unit_absent")
	if ArmyRoute.is_naval(repo, state, code):
		var berth := _port_berth(repo, town)
		var here := entry.at()
		var reach := int(repo.bal("recruitment_port_reach_m"))
		if berth == ArmyGround.NONE or MarchClearance.dist2(here, berth) > reach * reach:
			return Msg.make("order.refused.recruit_fleet_off_berth")
	elif ArmyGround.garrison_town(repo, state, code) != town:
		return Msg.make("order.refused.recruit_unit_absent")
	return Msg.ok()

## Msg.ok() while a levy may still be finished, else why it never can be: its
## regiment is no more, has surrendered (nothing gives a captured regiment back)
## or has nobody left to come for the recruits, or the recruits themselves were
## sent home with it. A muster town in other hands can be taken back, so it only
## pauses.
static func __lost(repo: DataRepository, state: GameState, project: Dictionary) -> Dictionary:
	var req: Dictionary = project["request"]
	if req["mode"] != "reinforce":
		return Msg.ok()
	for code: String in project.get("unit_codes", [project["unit_code"]]):
		if not state.army_roster.has(code) or not state.regiments.has(code) \
				or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
			return Msg.make("order.refused.recruit_unit_gone")
		if (state.regiments[code] as Regiment).tie_read().captured:
			return Msg.make("order.refused.regiment_surrendered")
		# one that brings its own commander may still raise the regiment anew where it stands
		if MilitaryRoster.living(state, code) == 0 and (not bool(project["quote"]["needs_commander"]) \
				or not Msg.is_ok(__place_refusal(repo, state, code, String(req["assembly_town"])))):
			return Msg.make("army.assembly.regiment_destroyed")
	for id: String in project["cohort_ids"]:
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if cohort == null or cohort.captured_current + cohort.dead + cohort.released > 0:
			return Msg.make("order.refused.recruit_personnel_gone")
	return Msg.ok()

## A levy that can never be finished ends: its people go home to the province
## they came from, the gear goes into the stores of the muster town at its price
## (lost with a town the crown no longer holds), the gold paid stays paid, and
## the marshal writes. False, with nothing changed, when the people cannot be
## released.
static func __end(repo: DataRepository, state: GameState, id: String, why: Dictionary) -> bool:
	var project: Dictionary = state.recruitment_projects[id]
	var req: Dictionary = project["request"]
	var town := String(req["assembly_town"])
	var home := int(req["total"])
	for cohort_id: String in project["cohort_ids"]:
		var cohort: MilitaryCohort = state.military_cohorts.get(cohort_id)
		if cohort != null:   # a unit that stood down sent its people home with it (TownMilitia)
			home -= cohort.captured_current + cohort.dead
	if MilitaryRoster.send_home(repo, state, "recruit:ended:" + id, project["cohort_ids"],
			Msg.make("army.personnel.assembly_ended", {"town": town})).has("error"):
		return false
	var gear := 0
	for arm: String in project["equipment"]:
		gear += int(project["equipment"][arm]) * int(repo.recruitment[arm]["equipment_gold_per_element"])
	var kept := TownStores.is_realm_town(repo, state, town) \
		and ArmyGround.holds(repo, state, repo.resolve_realm("player_realm"), town)
	if kept and gear > 0:
		TownStores.add(state, town, "crown", gear * TownStores.units_per_gold(repo))
		WorldLedger.apply(repo, state, "metrics.strategic", gear, Msg.make("world.reason.levy_gear", {"town": town}), "recruit:ended:" + id)
	project["status"] = "ended"
	project["pause_reason"] = why
	project["ended_day"] = state.absolute_day()
	project["last_processed_day"] = state.absolute_day()
	MissiveLog.add(repo, state, MissiveWriter.levy_ended(repo, state, project,
		{"home": home, "gear": gear, "kept": kept}))
	return true

static func _complete(repo: DataRepository, state: GameState, id: String) -> Variant:
	var project: Dictionary = state.recruitment_projects[id]
	var req: Dictionary = project["request"]
	var code := String(project["unit_code"])
	var town := String(req["assembly_town"])
	var arm := String(project["quote"]["arm"])
	var realm := repo.resolve_realm("player_realm")
	var codes: Array = project.get("unit_codes", [code])
	if req["mode"] == "new":
		var label := String(repo.burgs[town]["label"]) + " " + String(repo.world_table("military", "unit_types")[arm]["label"])
		for i: int in codes.size():
			var target: String = codes[i]
			if state.army_roster.has(target):
				return Msg.make("army.assembly.identity_in_use")
			var row := {"regiment_code": target, "label": label if codes.size() == 1 else ArmySplit.part_label(label, i),
				"kingdom_code": realm, "province_code": req["source_province"], "parent_code": code,
				"organization_arm": arm, "is_royal": "0", "is_naval": "1" if arm == "fleet" else "0", "camp_town": town,
				"x": String(repo.burgs[town]["x"]), "y": String(repo.burgs[town]["y"]), "source_parts": []}
			for kind: String in repo.world_table("military", "unit_types"):
				row[kind] = "0"
			if arm == "fleet":
				var berth := _port_berth(repo, town)
				if berth == ArmyGround.NONE:
					return Msg.make("army.assembly.no_berth")
				var at := ArmyRoute.metres_to_pack(repo, berth)
				row["x"] = str(at.x)
				row["y"] = str(at.y)
			state.army_roster[target] = row
			var entry := ArmySystem.starting_state(repo, row)
			entry.supplies = 0
			# a regiment the crown recruited is the king's for good (ECONOMY_SYSTEM.md §5.1)
			var service := entry.service_part()
			service.house = MapManors.crown(state)   # HOLD? house
			service.crown_raised = true
			service.free_days = int(repo.bal("house_free_days"))   # HOLD? free_days
			state.regiments[target] = entry
	for target: String in codes:
		var refusal := MilitaryRoster.capacity_error(repo, state, target)
		if not Msg.is_ok(refusal): return refusal
		var row: Dictionary = state.army_roster[target]
		var gear: Dictionary = project.get("equipment_by_unit", {}).get(target, project["equipment"] if codes.size() == 1 else {})
		for kind: String in gear:
			row[kind] = str(int(row.get(kind, 0)) + int(gear[kind]))
			if int(gear[kind]) > 0:
				row.get_or_add("source_parts", []).append({"regiment_code": "recruit:" + id, "province_code": req["source_province"],
					"arm": kind, "equipment_count": int(gear[kind]), "crew_per_element": int(repo.world_table("military", "unit_types")[kind]["crew"])})
	var activated := MilitaryRoster.activate(state, "recruit:complete:" + id, project["cohort_ids"], Msg.make("army.personnel.assembly_completed", {"town": town}), repo)
	if activated.has("error"):
		return activated["error"]
	if bool(project["quote"]["needs_commander"]):
		var appointed := MilitaryRoster.assign_commander(repo, state, code, String(project["commander_id"]), Msg.make("army.personnel.assembly_command"))
		if appointed.has("error"):
			return appointed["error"]
	if req["mode"] == "new" and arm != "fleet":
		for target: String in codes:
			var centre := ArmyGround.town_point_m(repo, town)
			var taken := ArmyGround.held_taken(repo, state, target)
			var point := ArmyGround.free_slot(repo, centre, arm, taken, town)
			if point == ArmyGround.NONE:
				return Msg.make("army.assembly.no_camp_space")
			ArmyGround.put(Regiment.edit_of(state, target), point)
			Regiment.edit_of(state, target).camp_town = town
			LawSystem.on_settle(repo, state, target)
	project["status"] = "complete"
	project["pause_reason"] = ""
	project["completed_day"] = state.absolute_day()
	# The paid composition stays fixed. Subsequent casualties may change the
	# survivors' ratio; record the actual result rather than the old quote.
	var composition: Dictionary = {}
	for target: String in codes:
		var nobles := _nobles(state, target)
		var commander := 1 if state.military_rosters[target].commander_id != "" else 0
		composition[target] = {"commoners": MilitaryRoster.living(state, target) - nobles,
			"noble_troops": nobles - commander, "commander": commander}
	project["completion_composition"] = composition
	project["completion_reason"] = Msg.make("army.assembly.completed_with_survivors")
	return ""

## A port's adjoining sea cell, never a teleport to a distant ocean.
static func _port_berth(repo: DataRepository, town: String) -> Vector2i:
	var at := Vector2(float(repo.burgs[town]["x"]), float(repo.burgs[town]["y"]))
	var land := MapEconomy.cell_at(repo, at)
	if land < 0:
		return ArmyRoute.pack_to_metres(repo, at)
	var best := ArmyGround.NONE
	var best_distance := -1
	var neighbors: PackedInt32Array = repo.cells[land].get("neighbor_ids", PackedInt32Array())
	neighbors = neighbors.duplicate()
	neighbors.sort()
	for id: int in neighbors:
		var cell: Dictionary = repo.cells.get(id, {})
		if not MapTerrain.is_sea(cell):
			continue
		var point := ArmyRoute.pack_to_metres(repo, MapTerrain.cell_center(repo, cell))
		var distance := MarchClearance.dist2(point, ArmyRoute.pack_to_metres(repo, at))
		if best_distance < 0 or distance < best_distance:
			best = point
			best_distance = distance
	return best

static func _nobles(state: GameState, code: String) -> int:
	var total := 0
	for id: String in UnitRoster.cohort_ids_of(state, code):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.identity == "noble" and cohort.stage == "active":
			total += cohort.fit + cohort.wounded
	return total

static func _commit(tx: StateTx) -> void:
	tx.commit(["military_rosters", "military_cohorts", "military_events", "recruitment_projects", "metrics", "world", "world_log", "army_roster", "regiments", "town_seat"])
	LawSystem.commit_scopes(tx.live, tx.work)
