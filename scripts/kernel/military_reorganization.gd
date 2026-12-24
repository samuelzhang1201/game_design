class_name MilitaryReorganization
extends RefCounted
## Saved living-cap migration is planned on one private, wholly disposable candidate.
const Roster := preload("res://scripts/kernel/military_roster.gd")
## The migration note written on each partitioned unit, a developer diagnostic.
static func partition_reason() -> Dictionary:
	return Msg.diag("military_reorganization.partitioned_by_living_personnel")
const Commanders := preload("res://scripts/kernel/military_commanders.gd")
const COUNTS := ["fit", "wounded", "captured_current", "dead", "released"]

static func reconcile(repo: DataRepository, state: GameState) -> Dictionary:
	# a destroyed or lost regiment leaves its army
	ArmyGroups.reconcile(repo, state)
	var living_complete := int(state.military_migration.get("living_cap_version", 0)) == 2 \
		and not bool(state.military_migration.get("organization_pending", false))
	var ground_pending := false
	for battle: Dictionary in state.battles:
		if not bool(battle.get("ended", false)) and not bool(battle.get("finished", false)) \
				and not battle.has("cells_version"):
			ground_pending = true
	if living_complete and not ground_pending:
		return {"status": "complete"}
	if not state.day_resolution.is_empty():
		return {"status": "deferred", "reason": Msg.diag("military_reorganization.day_transaction_running")}
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var result := {"status": "complete"} if living_complete else _reconcile(repo, candidate)
	if result.status == "error":
		return result
	for battle: Dictionary in candidate.battles:
		if bool(battle.get("ended", false)) or bool(battle.get("finished", false)): continue
		if BattleCellsMigration.lay_out_old(repo, candidate, battle).status == "deferred":
			result.status = "deferred"
	tx.commit(["army_roster", "military_rosters", "military_cohorts", "military_migration",
		"regiments", "foes", "supply_lines", "recruitment_projects", "battles", "ai_hosts", "unit_prize_gold",
		"army_groups", "army_group_log"])
	LawSystem.commit_scopes(state, candidate)
	return result

static func _reconcile(repo: DataRepository, state: GameState) -> Dictionary:
	var cap := int(repo.bal("army_living_cap_men"))
	if cap <= 0:
		return {"status": "error", "error": Msg.diag("military_reorganization.living_personnel_capacity_positive")}
	var mapping: Dictionary = state.military_migration.get("living_unit_mapping", {}).duplicate(true)
	var cohorts: Dictionary = state.military_migration.get("living_cohort_mapping", {}).duplicate(true)
	var codes := state.army_roster.keys()
	codes.sort()
	var deferred: Array = []
	var changed := false
	# The ground held and the officers spoken for, found at the first split and kept up by each.
	var taken := {}
	var serving := {}
	var pending := RecruitmentSystem.pending_new_units(repo, state)
	if pending.has("error"): return {"status": "error", "error": pending.error}
	var pending_codes: Array = pending.units.keys()
	pending_codes.sort()
	for code: String in pending_codes:
		if state.army_roster.has(code): continue
		var project: Dictionary = state.recruitment_projects[pending.units[code]]
		var arm := String(project.quote.get("arm", ""))
		var types := repo.world_table("military", "unit_types")
		if not types.has(arm) or not ArmySplit.is_whole_count(types[arm].get("crew", 0)) or int(types[arm].get("crew", 0)) <= 0:
			return {"status": "error", "error": Msg.diag("military_reorganization.saved_new_assembly_needs_valid")}
		var equipment := 0
		for kind: String in project.equipment:
			if kind != arm or not ArmySplit.is_whole_count(project.equipment[kind]):
				return {"status": "error", "error": Msg.diag("military_reorganization.saved_new_assembly_invalid_paid")}
			equipment += int(project.equipment[kind])
		if equipment <= 0: return {"status": "error", "error": Msg.diag("military_reorganization.saved_new_assembly_no_paid")}
		for id: String in state.military_rosters[code].cohort_ids:
			var cohort: MilitaryCohort = state.military_cohorts[id]
			var cohort_err: Variant = Roster.cohort_error(repo, cohort)
			if not Msg.is_blank(cohort_err) or (cohort.has_person() and cohort.initial != 1):
				return {"status": "error", "error": Msg.diag("military_reorganization.invalid_reserved_new_personnel", {"detail": id})}
		var living := Roster.assigned_living(state, code)
		if living <= cap: continue
		var targets := ArmySplit.halves(living, cap)
		var paths: Array[String] = []
		collect_paths(living, cap, "", paths)
		var children: Array = [code]
		for i: int in range(1, targets.size()):
			var child := code + ":living:v2:" + paths[i]
			if state.army_roster.has(child) or state.military_rosters.has(child):
				return {"status": "error", "error": Msg.diag("military_reorganization.unit_id_already_exists", {"detail": child})}
			children.append(child)
		# Future units have no camp or active equipment yet; split only their paid reservation.
		var error: Variant = _personnel(state, code, children, targets, paths, cohorts)
		if Msg.is_blank(error): error = _projects(repo, state, code, children, targets, cohorts)
		if not Msg.is_blank(error): return {"status": "error", "error": error}
		mapping[code] = children
		changed = true
	for code: String in codes:
		var validation := _validate(repo, state, code)
		if validation.has("error"):
			return {"status": "error", "error": validation.error}
		var living := int(validation.living)
		if living <= cap:
			continue
		if _frozen(state, code):
			deferred.append(code)
			continue
		if taken.is_empty():
			taken = ArmyGround.held_taken(repo, state, "")
			serving = Commanders.serving(state)
		var targets := ArmySplit.halves(living, cap)
		var paths: Array[String] = []
		collect_paths(living, cap, "", paths)
		var error: Variant = _split(repo, state, code, targets, paths, validation.parts, mapping, cohorts, taken, serving)
		if not Msg.is_blank(error):
			return {"status": "error", "error": error}
		ArmyGroups.leave(repo, state, code, Msg.make("army.group.reason.split_by_cap"))
		changed = true
	if changed:
		state.military_migration.living_unit_mapping = mapping
		state.military_migration.living_cohort_mapping = cohorts
		state.military_migration.living_reason = partition_reason()
	if deferred.is_empty():
		state.military_migration.organization_pending = false
		state.military_migration.organization_version = 1
		state.military_migration.living_cap_version = 2
	elif changed:
		state.military_migration.organization_pending = true
	return {"status": "complete" if deferred.is_empty() else "deferred", "deferred": deferred}

## The parts of a split regiment still under one name (a save from before they were numbered) are
## numbered as a split numbers them. Asked once, when a save is loaded (Kernel.load_campaign).
static func ensure_part_labels(state: GameState) -> void:
	for children: Array in state.military_migration.get("living_unit_mapping", {}).values():
		var names := {}
		var standing := 0
		for child: String in children:
			if state.army_roster.has(child):
				standing += 1
				names[state.army_roster[child].label] = true
		if names.size() == standing:
			continue
		for i: int in children.size():
			if state.army_roster.has(children[i]):
				var row: Dictionary = state.army_roster[children[i]]
				row.label = ArmySplit.part_label(String(row.label), i)


static func _validate(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var provenance := ArmySplit.saved_sources(repo, state.army_roster[code])
	if provenance.has("error"):
		return provenance
	if not state.military_rosters.has(code):
		return {"error": Msg.diag("military_reorganization.saved_unit_no_personnel_roster", {"detail": code})}
	var living := 0
	var ids: Dictionary = {}
	var people: Dictionary = {}
	for id: String in state.military_rosters[code].cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if ids.has(id) or cohort == null or cohort.id != id or cohort.unit_code != code \
				or not repo.provinces.has(cohort.source_province) \
				or not cohort.source_population_field in ["rural_population", "urban_population"] \
				or not cohort.stage in ["active", "assembling"]:
			return {"error": Msg.diag("military_reorganization.invalid_saved_personnel_origin_reference", {"detail": id})}
		ids[id] = true
		var total := 0
		for count: String in COUNTS:
			if cohort.count_of(count) < 0:
				return {"error": Msg.diag("military_reorganization.invalid_saved_personnel_count", {"detail": id})}
			total += cohort.count_of(count)
		if total != cohort.initial or (cohort.has_person() and total != 1):
			return {"error": Msg.diag("military_reorganization.invalid_saved_personnel_identity", {"detail": id})}
		if cohort.has_person() and cohort.released != 1:
			var person := cohort.person_id
			if people.has(person):
				return {"error": Msg.diag("military_reorganization.duplicate_saved_named_person", {"detail": person})}
			people[person] = true
		var promised := 0
		for promise: Dictionary in cohort.civilian_promises:
			if not ArmySplit.is_whole_count(promise.get("count", -1)):
				return {"error": Msg.diag("military_reorganization.invalid_saved_civilian_promise", {"detail": id})}
			promised += int(promise.count)
		if promised > cohort.released:
			return {"error": Msg.diag("military_reorganization.civilian_promises_exceed_released_personnel", {"detail": id})}
		living += cohort.fit + cohort.wounded
		if cohort.stage == "assembling":
			var owners := 0
			for project: Dictionary in state.recruitment_projects.values():
				if RecruitmentSystem.is_open(project) and id in project.get("cohort_ids", []):
					owners += 1
			if owners != 1:
				return {"error": Msg.diag("military_reorganization.assembling_personnel_need_one_saved", {"detail": id})}
	return {"living": living, "parts": provenance.parts}

static func _frozen(state: GameState, code: String) -> bool:
	for battle: Dictionary in state.battles:
		if code in battle.get("att", []) or code in battle.get("def", []):
			if not (battle.get("pending_round", {}) as Dictionary).is_empty():
				return true
	return false

static func _in_battle(state: GameState, code: String) -> bool:
	for battle: Dictionary in state.battles:
		if not bool(battle.get("ended", false)) and not bool(battle.get("finished", false)) \
				and (code in battle.get("att", []) or code in battle.get("def", [])):
			return true
	return false

static func collect_paths(living: int, cap: int, path: String, out: Array[String]) -> void:
	if living <= cap:
		out.append(path)
		return
	@warning_ignore("integer_division")
	var small := living / 2
	collect_paths(living - small, cap, path + "0", out)
	collect_paths(small, cap, path + "1", out)

## `taken` is the ground every unit holds (ArmyGround.held_taken) and `serving` the officers spoken
## for (MilitaryCommanders.serving); both hold for the state after the split when it returns.
static func _split(repo: DataRepository, state: GameState, code: String, targets: Array[int],
		paths: Array[String], parts: Array, mapping: Dictionary, cohort_mapping: Dictionary,
		taken: Dictionary, serving: Dictionary) -> Variant:
	var parent: Dictionary = state.army_roster[code]
	var arm := MapRegiments.regiment_arm(repo, parent)
	var units: Array = []
	var children: Array = [code]
	for i: int in range(1, targets.size()):
		var child := code + ":living:v2:" + paths[i]
		if state.army_roster.has(child) or state.military_rosters.has(child):
			return Msg.diag("military_reorganization.unit_id_already_exists", {"detail": child})
		children.append(child)
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, parent))
	var town := ArmyGround.camped_by(repo, state, code)
	var battle := _in_battle(state, code)
	var naval := String(parent.get("is_naval", "0")) == "1"
	if naval:
		var point := ArmyRoute.metres_to_pack(repo, at)
		if point.x < 0 or point.y < 0 or point.x > float(repo.map_info.get("width", 0)) \
				or point.y > float(repo.map_info.get("height", 0)) or MapEconomy.contains_land(repo, point):
			return Msg.diag("military_reorganization.saved_fleet_no_legal_water", {"detail": code})
		arm = "fleet"
	var camps: Array[Vector2i] = []   # held for this split alone, by the parent's arm
	var centre := ArmyGround.town_point_m(repo, town) if town != "" else at
	for i: int in children.size():
		var unit := parent.duplicate(true)
		unit.regiment_code = children[i]
		unit.label = ArmySplit.part_label(String(parent.label), i)
		unit.organization_parent = code
		unit.organization_reason = partition_reason()
		unit.organization_arm = arm
		unit.source_parts = []
		if i > 0:
			unit.is_royal = "0"
			var point := at
			if not naval and not battle:
				point = ArmyGround.free_slot(repo, centre, arm, taken, town)
				if point == ArmyGround.NONE:
					return Msg.diag("military_reorganization.no_legal_neighboring_camp", {"detail": String(children[i])})
				ArmyGround.take(taken, point, ArmyGround.arm_radius(repo, arm))
				camps.append(point)
			ArmySplit.put(repo, unit, point)
			unit.camp_town = town if not battle else ""
		units.append(unit)
	for kind: String in repo.world_table("military", "unit_types"):
		var amounts := BattleRounds.apportion(targets, int(parent.get(kind, 0)))
		for i: int in children.size():
			units[i][kind] = str(amounts[i])
	for part: Dictionary in parts:
		var left := int(part.equipment_count)
		var kind := String(part.arm)
		for unit: Dictionary in units:
			var used := 0
			for assigned: Dictionary in unit.source_parts:
				if assigned.arm == kind: used += int(assigned.equipment_count)
			var take := mini(left, int(unit[kind]) - used)
			if take > 0:
				var fragment := part.duplicate(true)
				fragment.equipment_count = take
				unit.source_parts.append(fragment)
				left -= take
		if left != 0:
			return Msg.diag("military_reorganization.saved_equipment_source_could_not", {"detail": code})
	var error: Variant = _personnel(state, code, children, targets, paths, cohort_mapping)
	if not Msg.is_blank(error): return error
	for i: int in children.size():
		state.army_roster[children[i]] = units[i]
	error = _appoint(repo, state, children, cohort_mapping, serving)
	if not Msg.is_blank(error): return error
	for field: String in ["regiments", "foes"]:
		var table: Dictionary = state.get(field)
		if not table.has(code): continue
		var old: Regiment = table[code]
		for i: int in children.size():
			var entry := old.clone() as Regiment
			entry.touch()
			_regiment_quantities(entry, old, targets, i)
			if i > 0:
				_drop_received(entry)
				entry.order = ArmySystem.ORDER_STANDBY
				var point := ArmyRoute.pack_to_metres(repo, Vector2(float(units[i].x), float(units[i].y)))
				entry.x_m = point.x
				entry.y_m = point.y
				entry.camp_town = String(units[i].get("camp_town", ""))
				entry.organization_reason = partition_reason()
			table[children[i]] = entry
	if state.supply_lines.has(code):
		var old: Dictionary = state.supply_lines[code].duplicate(true)
		for i: int in children.size():
			var entry := old.duplicate(true)
			_quantities(entry, old, targets, i)
			if i > 0:
				entry.erase("pending")
			state.supply_lines[children[i]] = entry
	if state.unit_prize_gold.has(code):
		var prizes := BattleRounds.apportion(targets, int(state.unit_prize_gold[code]))
		for i: int in children.size(): state.unit_prize_gold[children[i]] = int(prizes[i])
	LawSystem.inherit_unit_scopes(state, code, children)
	for current: Dictionary in state.battles:
		if bool(current.get("ended", false)) or bool(current.get("finished", false)): continue
		if not code in current.get("att", []) and not code in current.get("def", []): continue
		_battle(state, current, code, children)
	for host: String in state.ai_hosts:
		var kept: Dictionary = state.ai_hosts[host].extra
		if kept.has("unit_codes"):
			HostMind.edit_of(state, host).set_unit_codes(_expanded_codes(kept.unit_codes, code, children))
	error = _projects(repo, state, code, children, targets, cohort_mapping)
	if not Msg.is_blank(error): return error
	mapping[code] = children
	for point: Vector2i in camps:
		ArmyGround.give_back(taken, point, ArmyGround.arm_radius(repo, arm))
	if not naval:
		ArmyGround.give_back(taken, at, ArmyGround.unit_radius(repo, parent))
	for child: String in children:
		ArmyGround.take_unit(repo, state, taken, state.army_roster[child])
	return ""

static func _personnel(state: GameState, code: String, children: Array, targets: Array[int],
		paths: Array[String], mapping: Dictionary) -> Variant:
	var old := state.military_rosters[code].clone()
	var ids: Array = old.cohort_ids.duplicate()
	ids.sort()
	var ordered: Array = []
	var incumbent := old.commander_cohort_id
	if incumbent in ids: ordered.append(incumbent)
	# Paid commanders complete against the original unit, like the incumbent.
	for project: Dictionary in state.recruitment_projects.values():
		if not RecruitmentSystem.is_open(project) or not bool(project.get("quote", {}).get("needs_commander", false)): continue
		for id: String in ids:
			if id in project.get("cohort_ids", []) and state.military_cohorts[id].has_person() and not id in ordered:
				ordered.append(id)
	for id: String in ids:
		if state.military_cohorts[id].has_person() and not id in ordered: ordered.append(id)
	for id: String in ids:
		if not id in ordered: ordered.append(id)
	var room := targets.duplicate()
	var named_recipients: Dictionary = {}
	var allocations: Dictionary = {}
	for id: String in ordered:
		var source: MilitaryCohort = state.military_cohorts[id]
		if not source.has_person():
			allocations[id] = {}
			continue
		var living := source.fit + source.wounded
		var recipient := 0
		if living > 0:
			while recipient < room.size() and int(room[recipient]) == 0: recipient += 1
			if recipient >= room.size(): return Msg.diag("military_reorganization.no_room_named_saved_person", {"detail": id})
			room[recipient] -= living
		named_recipients[id] = recipient
	# All anonymous fit precede all anonymous wounded, in cohort-ID order.
	for count: String in ["fit", "wounded"]:
		for id: String in ordered:
			if named_recipients.has(id): continue
			var left := state.military_cohorts[id].count_of(count)
			var amounts: Array[int] = []
			for i: int in room.size():
				var take := mini(left, int(room[i]))
				amounts.append(take)
				room[i] -= take
				left -= take
			if left != 0: return Msg.diag("military_reorganization.saved_living_allocation_exceeds_targets", {"detail": id})
			allocations[id][count] = amounts
	for child: String in children:
		var roster := old.clone()
		roster.set_cohorts([])
		if child != code:
			roster.vacate(Msg.make("army.personnel.awaiting_noble"))
		state.military_rosters[child] = roster
	for id: String in ordered:
		var source: MilitaryCohort = state.military_cohorts[id].clone()
		var pieces: Array[MilitaryCohort] = []
		for i: int in children.size():
			var piece := source.clone()
			piece.unit_code = children[i]
			for count: String in COUNTS: piece.set_count(count, 0)
			if i > 0: piece.clear_promises()
			pieces.append(piece)
		if source.has_person():
			var recipient := int(named_recipients[id])
			var named := source.clone()
			named.unit_code = children[recipient]
			state.military_cohorts[id] = named
			MilitaryIndex.added(state, id)
			UnitRoster.edit_of(state, children[recipient]).add_cohort(id)
			mapping[id] = [id]
			continue
		for count: String in ["captured_current", "dead", "released"]: pieces[0].set_count(count, source.count_of(count))
		for count: String in ["fit", "wounded"]:
			for i: int in children.size(): pieces[i].set_count(count, int(allocations[id][count][i]))
		var fragment_ids: Array = []
		for i: int in children.size():
			var piece: MilitaryCohort = pieces[i]
			piece.initial = 0
			for count: String in COUNTS: piece.initial += piece.count_of(count)
			if i > 0 and piece.initial == 0: continue
			var fragment_id := id if i == 0 else id + ":living:v2:" + paths[i]
			if i > 0 and state.military_cohorts.has(fragment_id): return Msg.diag("military_reorganization.living_cohort_id_already_exists", {"detail": fragment_id})
			piece.id = fragment_id
			piece.extra["organization_reason"] = partition_reason()
			state.military_cohorts[fragment_id] = piece
			MilitaryIndex.added(state, fragment_id)
			UnitRoster.edit_of(state, children[i]).add_cohort(fragment_id)
			fragment_ids.append(fragment_id)
		mapping[id] = fragment_ids
	return ""

## Each split-off leaf takes a free officer of its realm qualified for its arm
## (`MilitaryCommanders.pick`). He is one of the leaf's own fit people named — a noble's place
## before a commoner's, by cohort ID — so no head is added. No free officer, or no fit person,
## leaves the leaf vacant. `taken`: the officers spoken for; those named here join them.
static func _appoint(repo: DataRepository, state: GameState, children: Array, mapping: Dictionary, taken: Dictionary) -> Variant:
	for i: int in range(1, children.size()):
		var child: String = children[i]
		var unit: Dictionary = state.army_roster[child]
		var roster: UnitRoster = state.military_rosters[child]
		var ids: Array = roster.cohort_ids.duplicate()
		ids.sort()
		var donor := ""
		for identity: String in ["noble", "commoner"]:
			for id: String in ids:
				var cohort: MilitaryCohort = state.military_cohorts[id]
				if donor == "" and not cohort.has_person() and cohort.identity == identity \
						and cohort.stage == "active" and cohort.fit > 0:
					donor = id
		if donor == "": continue
		var person := Commanders.pick(repo, state, String(unit.get("kingdom_code", "")), MapRegiments.regiment_arm(repo, unit), taken)
		if person == "": continue
		var named_id := "living:v2:commander:" + child
		if state.military_cohorts.has(named_id): return Msg.diag("military_reorganization.living_cohort_id_already_exists", {"detail": named_id})
		var source := state.military_cohorts[donor].clone()   # replaced, never edited in place
		var named := source.clone()
		for count: String in COUNTS: named.set_count(count, 0)
		named.id = named_id
		named.identity = "noble"
		named.person_id = person
		named.initial = 1
		named.fit = 1
		named.family_name = (state.characters[person] as Character).family_name
		source.fit -= 1
		source.initial -= 1
		state.military_cohorts[named_id] = named
		MilitaryIndex.added(state, named_id)
		UnitRoster.edit_of(state, child).add_cohort(named_id)
		if source.initial > 0:
			state.military_cohorts[donor] = source
		else:
			# his was the fragment's only place: the named cohort stands for it
			state.military_cohorts.erase(donor)
			MilitaryIndex.removed(state)
			UnitRoster.edit_of(state, child).remove_cohort(donor)
			for fragments: Array in mapping.values():
				if donor in fragments: fragments[fragments.find(donor)] = named_id
		taken[person] = true
		var appointed := Commanders.assign(repo, state, child, person, Msg.make("army.personnel.split_appointed"))
		if appointed.has("error"): return "%s: %s" % [child, appointed.error]
		UnitRoster.edit_of(state, child).clear_vacancy()
	return ""

## Received intent and receipts belong to the retained source alone: take them off a split-off
## regiment.
static func _drop_received(entry: Regiment) -> void:
	for field: String in ["hold_after", "stance_next", "stance_order_id", "dest_x_m", "dest_y_m",
			"order_id", "carry_order_id", "camp_state", "gait", "follow_foe"]:
		entry.clear(field)
	if entry.march != null:
		for field: String in ["route_m", "waypoints_m", "departure"]:
			entry.march.clear(field)
	if entry.tie != null:
		for field: String in ["charge", "battle_retreat", "withdrawal_reason"]:
			entry.tie.clear(field)
	for key: String in ["last_order_id", "withdrawal_dest", "gait_reason"]:
		entry.extra.erase(key)

## Part `index` of each quantity a regiment holds, apportioned by `weights`, into `out`, a clone
## of `old`.
static func _regiment_quantities(out: Regiment, old: Regiment, weights: Array, index: int) -> void:
	out.supplies = _share(weights, old.supplies, index)
	if old.provisions != null:
		out.provisions.buy_milli = _share(weights, old.provisions.buy_milli, index)   # HOLD? buy_milli
		var month := old.provisions.month
		if month != null:
			var part := out.provisions.month
			part.m_drawn = _share(weights, month.m_drawn, index)   # HOLD? m_drawn
			part.m_arrived = _share(weights, month.m_arrived, index)   # HOLD? m_arrived
			part.m_claimed = _share(weights, month.m_claimed, index)   # HOLD? m_claimed
			part.m_skim = _share(weights, month.m_skim, index)   # HOLD? m_skim
			part.m_fee = _share(weights, month.m_fee, index)   # HOLD? m_fee
			part.m_buy = _share(weights, month.m_buy, index)   # HOLD? m_buy
			part.m_bought = _shares(weights, month.m_bought, index)   # HOLD? m_bought
	if old.desertion != null:
		out.desertion.deserters = _share(weights, old.desertion.deserters, index)   # HOLD? deserters
		out.desertion.desert_rem = _share(weights, old.desertion.desert_rem, index)   # HOLD? desert_rem
	if old.march != null:
		out.march.run_supply_rem = _share(weights, old.march.run_supply_rem, index)   # HOLD? run_supply_rem
	_quantities(out.extra, old.extra, weights, index)

static func _share(weights: Array, total: int, index: int) -> int:
	return int(BattleRounds.apportion(weights, total)[index])

static func _shares(weights: Array, totals: Dictionary, index: int) -> Dictionary:
	var out: Dictionary = {}
	for key: String in totals: out[key] = _share(weights, int(totals[key]), index)
	return out

## The same for the keys of a row without typed fields: a supply line, a regiment's `extra`.
static func _quantities(out: Dictionary, old: Dictionary, weights: Array, index: int) -> void:
	for key: String in old:
		if key in ["supplies", "spoils", "plunder", "fee_milli", "buy_milli", "arrive_milli", "claim_milli", "skim_milli", "desert_rem", "deserters", "run_supply_rem", "inventory", "inventories"] or key.begins_with("m_") or key.ends_with("_milli"):
			if old[key] is Dictionary:
				out[key] = _shares(weights, old[key], index)
			elif old[key] is int or old[key] is float:
				out[key] = _share(weights, int(old[key]), index)

## The unit that was split keeps its cell and its record in the battle; its children stand by it,
## holding, until a cell is empty (BattleDeployment.lay_out).
static func _battle(state: GameState, battle: Dictionary, code: String, children: Array) -> void:
	for child: String in children:
		if child == code:
			continue
		var held := Regiment.edit_of(state, child)
		if held != null:
			held.tie_part().living_hold_battle = int(battle["id"])
		if battle.get("unit_formations", {}).has(code):
			battle.unit_formations[child] = battle.unit_formations[code].duplicate(true)
	for side: String in BattleSystem.SIDES:
		battle[side] = _expanded_codes(battle[side], code, children)
		if (battle.get("brought", {}).get(side, []) as Array).has(code):
			battle["brought"][side] = _expanded_codes(battle["brought"][side], code, children)


static func _projects(repo: DataRepository, state: GameState, code: String, children: Array,
		weights: Array[int], mapping: Dictionary) -> Variant:
	for project: Dictionary in state.recruitment_projects.values():
		if not RecruitmentSystem.is_open(project): continue
		var codes: Array = project.get("unit_codes", [project.get("unit_code", "")])
		if not code in codes: continue
		var ids: Array = []
		for id: String in project.get("cohort_ids", []): ids.append_array(mapping.get(id, [id]))
		project.cohort_ids = ids
		var gear: Dictionary = project.get("equipment_by_unit", {}).get(code, project.get("equipment", {}) if codes.size() == 1 else {})
		var allocations: Dictionary = project.get("equipment_by_unit", {}).duplicate(true)
		allocations.erase(code)
		for child: String in children: allocations[child] = {}
		for arm: String in gear:
			if not repo.world_table("military", "unit_types").has(arm) or not ArmySplit.is_whole_count(gear[arm]):
				return Msg.diag("military_reorganization.invalid_pending_paid_equipment", {"detail": code})
			var amounts := BattleRounds.apportion(weights, int(gear[arm]))
			for i: int in children.size(): allocations[children[i]][arm] = int(amounts[i])
		project.equipment_by_unit = allocations
		project.unit_codes = _expanded_codes(codes, code, children)
	return ""

static func _expanded_codes(codes: Array, parent: String, children: Array) -> Array:
	var out: Array = []
	for code: String in codes:
		for child: String in children if code == parent else [code]:
			if not child in out: out.append(child)
	return out
