class_name RecruitmentSystem
extends RefCounted
const Quality := preload("res://scripts/kernel/military_quality.gd")
const Request := RecruitmentProject.Request
const Quote := RecruitmentProject.Quote
const People := RecruitmentProject.People
## Quotes are read-only. A paid project reserves people and equipment together;
## only effective day-ends activate them, through the same personnel ledger.
## The record is RecruitmentProject. A levy whose regiment is lost for good ends (__lost).


## The regiments that are assembling and have no equipment yet.
class Pending:
	extends Answer

	## Unit code -> the id of its levy.
	var units: Dictionary[String, String] = {}


	static func broken(why: Dictionary) -> Pending:
		var pending := Pending.new()
		pending.error = why
		return pending


## The levy `request` has already paid for, null when it is a new order.
static func paid_for(state: GameState, request: Request) -> RecruitmentProject:
	return state.recruitment_projects.get(request.request_id)

## Msg.ok(), or why the order cannot be taken as it is written: a form that cannot be read, or
## one that comes under the id of another levy.
static func form_refusal(state: GameState, request: Request) -> Dictionary:
	if not Msg.is_ok(request.error):
		return request.error
	var paid := paid_for(state, request)
	return Msg.ok() if paid == null or paid.request.says_the_same_as(request) \
		else Msg.make("order.refused.recruit_request_reused")

## The new units still assembling, or what is wrong with one a save holds: it has people before any
## equipment, so what was paid for must account for every one of them.
static func pending_new_units(repo: DataRepository, state: GameState) -> Pending:
	var pending := Pending.new()
	for id: String in state.recruitment_projects:
		var project := state.recruitment_projects[id]
		if not project.is_open(): continue
		var request := project.request
		if not request.is_new(): continue
		var quoted := project.quote
		var codes := project.units()
		if request.request_id != id or quoted.unit_code == "" or not quoted.unit_code in codes or project.cohort_ids.is_empty():
			return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_needs_original"))
		var types := repo.world_table("military", "unit_types")
		if not project.status in [RecruitmentProject.ASSEMBLING, RecruitmentProject.PAUSED] or not types.has(request.arm) \
				or not ArmySplit.is_whole_count(types[request.arm].get("crew", 0)) or int(types[request.arm].get("crew", 0)) <= 0 \
				or quoted.arm != request.arm or not quoted.needs_commander or request.commander_id == "" \
				or quoted.equipment <= 0 or not quoted.is_priced() or quoted.build_days <= 0 or project.worked_days < 0:
			return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_needs_complete"))
		if (codes.size() > 1 or project.holds("equipment_by_unit")) and project.equipment_by_unit.size() != codes.size():
			return Pending.broken(Msg.diag("recruitment_system.saved_split_assembly_needs_paid"))
		var equipment := 0
		for code in codes:
			equipment += project.equipment_of(code)
		if equipment != quoted.equipment:
			return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_conserve_paid"))
		var referenced: Dictionary = {}
		var total := 0
		var officers := 0
		for code in codes:
			if code == "" or pending.units.has(code) or not state.military_rosters.has(code):
				return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_invalid_multiply"))
			var roster: UnitRoster = state.military_rosters[code]
			if roster.cohort_ids.is_empty():
				return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_no_reserved"))
			for cohort_id: String in roster.cohort_ids:
				var cohort: MilitaryCohort = state.military_cohorts.get(cohort_id)
				if referenced.has(cohort_id) or not cohort_id in project.cohort_ids or cohort == null or cohort.id != cohort_id \
						or cohort.unit_code != code or cohort.stage != "assembling" or cohort.initial < 0:
					return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_inconsistent_reserved"))
				if cohort.source_province != request.source_province or cohort.source_population_field != request.source_population_field:
					return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_changed_paid"))
				if cohort.person_id != "":
					if cohort.person_id != request.commander_id or cohort.initial != 1:
						return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_changed_named"))
					officers += 1
				referenced[cohort_id] = true
				total += cohort.initial
			pending.units[code] = id
		if referenced.size() != project.cohort_ids.size() or total != request.total or officers != 1:
			return Pending.broken(Msg.diag("recruitment_system.saved_new_assembly_conserve_paid_2"))
	return pending

## The price of a levy, or why it is refused; an order paid for already has the price it was given at.
static func quote(repo: DataRepository, state: GameState, request: Request) -> Quote:
	var refusal := form_refusal(state, request)
	if not Msg.is_ok(refusal):
		return Quote.refused(refusal)
	var paid := paid_for(state, request)
	return paid.quote if paid != null else __quote_anew(repo, state, request)

static func __quote_anew(repo: DataRepository, state: GameState, request: Request) -> Quote:
	if not state.day_resolution.is_empty():
		return Quote.refused(Msg.make("order.refused.recruit_day_pending"))
	if bool(state.military_migration.get("recruitment_blocked", false)) or bool(state.military_migration.get("organization_pending", false)):
		return Quote.refused(Msg.make("order.refused.recruit_migration_pending"))
	var realm := repo.resolve_realm("player_realm")
	var province := request.source_province
	var town := request.assembly_town
	if not repo.provinces.has(province) or not request.source_population_field in MilitaryPopulation.FIELDS:
		return Quote.refused(Msg.make("order.refused.recruit_bad_origin"))
	if MapOwnership.owner_of(repo, state, province) != realm or not repo.burgs.has(town) \
			or String(repo.burgs[town]["province_code"]) != province or not ArmyGround.holds(repo, state, realm, town):
		return Quote.refused(Msg.make("order.refused.recruit_town_not_held"))
	# ECONOMY_SYSTEM.md §5.1: in a house's province the crown recruits only at its regard
	var holder := MapManors.controller_of(repo, state, province)
	if holder in HouseContract.houses(repo, state) and HouseContract.regard(repo, state, holder) < int(repo.bal("recruit_house_min_regard")):
		return Quote.refused(Msg.make("order.refused.recruit_house_regard", {"house": holder, "province": province}))
	var code := "recruited:" + request.request_id if request.is_new() else request.unit_code
	var unit: Dictionary = state.army_roster.get(code, {})
	var arm := request.arm
	var living := 0
	var existing_nobles := 0
	var needs_officer := true
	if request.is_new():
		if state.army_roster.has(code) or state.military_rosters.has(code):
			return Quote.refused(Msg.make("order.refused.recruit_identity_in_use"))
	else:
		if unit.is_empty() or String(unit.get("kingdom_code", "")) != realm or not state.regiments.has(code) or state.regiments[code].tie.captured:
			return Quote.refused(Msg.make("order.refused.recruit_no_unit"))
		arm = MapRegiments.regiment_arm(repo, unit)
		if request.arm != "" and request.arm != arm:
			return Quote.refused(Msg.make("order.refused.recruit_wrong_arm"))
		living = MilitaryRoster.living(state, code)
		# a regiment with nobody left is raised anew where it stands: nobody could bring it to the town
		if living == 0:
			var elsewhere := __place_refusal(repo, state, code, town)
			if not Msg.is_ok(elsewhere): return Quote.refused(elsewhere)
		existing_nobles = _nobles(state, code)
		var current := UnitRoster.commander_of(state, code)
		needs_officer = current == ""
		if not needs_officer and request.commander_id != current:
			return Quote.refused(Msg.make("order.refused.recruit_replaces_commander"))
	var cap_refusal := MilitaryRoster.capacity_error(repo, state, code, request.total)
	if not Msg.is_ok(cap_refusal): return Quote.refused(cap_refusal)
	for project: RecruitmentProject in state.recruitment_projects.values():
		if project.is_open() and code in project.units():
			return Quote.refused(Msg.make("order.refused.recruit_already_assembling"))
	var types := repo.world_table("military", "unit_types")
	if not types.has(arm) or not repo.recruitment.has(arm):
		return Quote.refused(Msg.make("order.refused.recruit_no_contract"))
	var row: Dictionary = repo.recruitment[arm]
	var crew := int(types[arm].get("crew", 0))
	var total := request.total
	if crew <= 0 or (request.is_new() and total % crew != 0):
		return Quote.refused(Msg.make("order.refused.recruit_partial_crew"))
	if int(row.get("requires_port", 0)) != 0 and String(repo.burgs[town].get("is_port", "0")) != "1":
		return Quote.refused(Msg.make("order.refused.recruit_needs_port"))
	if arm == "fleet" and _port_berth(repo, town) == ArmyGround.NONE:
		return Quote.refused(Msg.make("order.refused.recruit_port_no_water"))
	var pooled := false
	for split: Dictionary in repo.army_split:
		if split["arm"] == arm:
			pooled = bool(split.get("pooled", false))
	if request.is_new() and pooled:
		for other: Dictionary in state.army_roster.values():
			if String(other["kingdom_code"]) == realm and MapRegiments.regiment_arm(repo, other) == arm:
				return Quote.refused(Msg.make("order.refused.recruit_reinforce_train"))
	var capacity := MilitaryRoster.personnel_capacity(repo, unit)
	@warning_ignore("integer_division")
	var equipment := maxi(0, (living + total - capacity + crew - 1) / crew)
	var composition := MilitaryRoster.composition(living + total, request.noble_permille, int(repo.bal("army_noble_cap_permille")))
	if not Msg.is_ok(composition.error):
		return Quote.refused(composition.error)
	var added_nobles := composition.nobles() - existing_nobles
	if added_nobles < (1 if needs_officer else 0) or added_nobles > total:
		return Quote.refused(Msg.make("order.refused.recruit_noble_share_unreachable"))
	var officer := request.commander_id
	var refusal := MilitaryCommanders.candidate_error(repo, state, officer)
	if not Msg.is_ok(refusal) or not repo.commanders.has(officer):
		return Quote.refused(refusal if not Msg.is_ok(refusal) else Msg.make("order.refused.recruit_choose_commander"))
	if (state.characters[officer] as Character).kingdom != realm or not arm in String(repo.commanders[officer]["unit_kinds"]).split("|"):
		return Quote.refused(Msg.make("order.refused.recruit_commander_unqualified"))
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.person_id == officer and cohort.released != 1:
			if needs_officer or cohort.unit_code != code or cohort.fit != 1 or cohort.stage != "active":
				return Quote.refused(Msg.make("order.refused.recruit_commander_busy"))
	var available := MilitaryPopulation.available(repo, state, province, request.source_population_field)
	for key: String in ["commoner_gold", "noble_gold", "commander_gold", "equipment_gold_per_element", "build_days"]:
		var raw := String(row.get(key, ""))
		if not raw.is_valid_int() or int(raw) < 0:
			return Quote.refused(Msg.make("order.refused.recruit_bad_contract", {"field": key}))
	var gold := (total - added_nobles) * int(row["commoner_gold"]) + added_nobles * int(row["noble_gold"]) \
		+ (int(row["commander_gold"]) if needs_officer else 0) + equipment * int(row["equipment_gold_per_element"])
	if gold <= 0 or int(row["build_days"]) <= 0:
		return Quote.refused(Msg.make("order.refused.recruit_no_price"))
	var old_quality := Quality.profile(repo, state, code)
	var fit: Dictionary = old_quality["fit_by_identity"]
	var alive: Dictionary = old_quality["living_by_identity"]
	var quality := Quality.from_counts(repo, int(fit["commoner"]) + total - added_nobles, int(fit["noble"]) + added_nobles,
		int(alive["commoner"]) - int(fit["commoner"]), int(alive["noble"]) - int(fit["noble"]))
	var at := {"regiment_code": code, "x": repo.burgs[town]["x"], "y": repo.burgs[town]["y"], "is_naval": "1" if arm == "fleet" else "0"}
	var food_product := int(quality["supply_milli"]) * int(repo.bal("army_supply_per_head_permille")) * int(ArmyTerrain.height_tier(repo, at)["supply_permille"])
	@warning_ignore("integer_division")
	var food_month := maxi(1, food_product / 1_000_000_000) if food_product > 0 else 0
	var offer := Quote.new()
	offer.gold = gold
	offer.unit_code = code
	offer.arm = arm
	offer.equipment = equipment
	offer.needs_commander = needs_officer
	var officers := 1 if needs_officer else 0
	offer.composition = People.of(total - added_nobles, added_nobles - officers, officers)
	offer.final_composition = composition
	offer.build_days = int(row["build_days"])
	offer.earliest_completion_day = state.absolute_day() + offer.build_days - 1
	offer.quality = quality
	offer.food_per_month = food_month
	offer.available_population = available
	var refusals: Array = []
	if available < total:
		refusals.append(Msg.make("order.refused.recruit_short_civilians", {"available": available}))
	if BattleOrders.available_gold(state) < gold:
		refusals.append(Msg.make("order.refused.recruit_short_gold", {"gold": gold}))
	if refusals.size() == 1:
		offer.error = refusals[0]
	elif refusals.size() > 1:
		offer.error = Msg.make("order.refused.recruit_short_both", {"first": refusals[0], "second": refusals[1]})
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

## Take the payment and call the people up; the levy then stands under its id. An order paid for
## already changes nothing.
static func recruit(repo: DataRepository, state: GameState, request: Request) -> Answer:
	var offer := quote(repo, state, request)
	if not Msg.is_ok(offer.error):
		return Answer.refused(offer.error)
	if paid_for(state, request) != null:
		return Answer.new()
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var id := request.request_id
	var family := (state.characters[request.commander_id] as Character).family_name
	var recruits: Array[MilitaryCohort] = []
	for kind: String in People.ALWAYS:
		var count: int = offer.composition.get(kind)
		if count == 0:
			continue
		recruits.append(MilitaryCohort.of("recruit:" + id + ":" + kind, offer.unit_code, request.source_province,
			request.source_population_field, "commoner" if kind == "commoners" else "noble", count, "assembling",
			"" if kind == "commoners" else family, request.commander_id if kind == "commander" else ""))
	var enlisted := MilitaryRoster.mobilize(repo, candidate, "recruit:" + id, recruits, Msg.make("army.personnel.assembly_enlisted", {"town": request.assembly_town}))
	if not enlisted.is_ok():
		return enlisted
	# a new unit has no name before it is mustered: the town stands for it
	var why := Msg.make("world.reason.recruitment_paid_new", {"town": request.assembly_town}) if request.is_new() \
		else Msg.make("world.reason.recruitment_paid", {"regiment": offer.unit_code})
	var paid := WorldLedger.apply(repo, candidate, "metrics.treasury", -offer.gold, why, "recruit:" + id, true)
	if not paid.moved() or int(paid.delta) != -offer.gold:
		return Answer.refused(Msg.make("order.refused.recruit_treasury_failed"))
	candidate.recruitment_projects[id] = RecruitmentProject.of(request, offer,
		recruits.map(func(cohort: MilitaryCohort) -> String: return cohort.id), state.absolute_day(),
		Change.OfMetric.new("treasury", -offer.gold, paid.reason, true))
	_commit(tx)
	return Answer.new()

## The day's end for every levy: one more day of mustering, or why it waits.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var today := state.absolute_day()
	var ids := state.recruitment_projects.keys()
	ids.sort()
	for id: String in ids:
		var project := state.recruitment_projects[id]
		if not project.is_open() or project.last_processed_day >= today:
			continue
		var lost := __lost(repo, state, project)
		if not Msg.is_ok(lost) and __end(repo, state, id, lost):
			continue
		var refusal := __progress_refusal(repo, state, project)
		if Msg.is_ok(refusal) and project.worked_days + 1 >= project.quote.build_days:
			# Only the last day changes more than the project itself: a
			# completion that fails must not publish partial units or activation.
			var tx := StateTx.begin(state)
			refusal = __complete(repo, tx.work, id).error
			if Msg.is_ok(refusal):
				_commit(tx)
				continue
			tx.rollback()
		var levy := RecruitmentProject.edit_of(state, id)
		if Msg.is_ok(refusal):
			levy.work_a_day()
		levy.close_day(today, refusal)

## Msg.ok(), or why the assembly pauses, a message.
static func __progress_refusal(repo: DataRepository, state: GameState, project: RecruitmentProject) -> Dictionary:
	var request := project.request
	var realm := repo.resolve_realm("player_realm")
	var town := request.assembly_town
	if not repo.burgs.has(town) or MapOwnership.owner_of(repo, state, request.source_province) != realm \
			or not ArmyGround.holds(repo, state, realm, town):
		return Msg.make("order.refused.recruit_town_lost")
	# only a commander the levy brings is needed: recruits join a regiment whoever commands it, or nobody
	if project.quote.needs_commander:
		var refusal := MilitaryCommanders.candidate_error(repo, state, request.commander_id)
		if not Msg.is_ok(refusal):
			return refusal
	for id in project.cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts.get(id)
		if cohort == null or cohort.stage != "assembling" or cohort.fit != cohort.initial:
			return Msg.make("order.refused.recruit_personnel_gone")
	if not request.is_new():
		for code in project.units():
			if not state.army_roster.has(code) or not state.regiments.has(code) \
					or ArmySystem.realm_of(repo, code, state) != realm:
				return Msg.make("order.refused.recruit_unit_gone")
			var elsewhere := __place_refusal(repo, state, code, town)
			if not Msg.is_ok(elsewhere):
				return elsewhere
			for battle: Battle in state.battles:
				if code in battle.att.units or code in battle.def.units:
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
static func __lost(repo: DataRepository, state: GameState, project: RecruitmentProject) -> Dictionary:
	var request := project.request
	if request.is_new():
		return Msg.ok()
	for code in project.units():
		if not state.army_roster.has(code) or not state.regiments.has(code) \
				or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
			return Msg.make("order.refused.recruit_unit_gone")
		if (state.regiments[code] as Regiment).tie.captured:
			return Msg.make("order.refused.regiment_surrendered")
		# one that brings its own commander may still raise the regiment anew where it stands
		if MilitaryRoster.living(state, code) == 0 and (not project.quote.needs_commander \
				or not Msg.is_ok(__place_refusal(repo, state, code, request.assembly_town))):
			return Msg.make("army.assembly.regiment_destroyed")
	for id in project.cohort_ids:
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
	var project := state.recruitment_projects[id]
	var request := project.request
	var town := request.assembly_town
	var home := request.total
	for cohort_id in project.cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts.get(cohort_id)
		if cohort != null:   # a unit that stood down sent its people home with it (TownMilitia)
			home -= cohort.captured_current + cohort.dead
	if not MilitaryRoster.send_home(repo, state, "recruit:ended:" + id, project.cohort_ids,
			Msg.make("army.personnel.assembly_ended", {"town": town})).is_ok():
		return false
	var gear := project.quote.equipment * int(repo.recruitment[project.quote.arm]["equipment_gold_per_element"])
	var kept := TownStores.is_realm_town(repo, state, town) \
		and ArmyGround.holds(repo, state, repo.resolve_realm("player_realm"), town)
	if kept and gear > 0:
		TownStores.add(state, town, "crown", gear * TownStores.units_per_gold(repo))
		WorldLedger.apply(repo, state, "metrics.strategic", gear, Msg.make("world.reason.levy_gear", {"town": town}), "recruit:ended:" + id)
	var ended := RecruitmentProject.edit_of(state, id)
	ended.end(state.absolute_day(), why)
	MissiveLog.add(repo, state, MissiveWriter.levy_ended(repo, state, ended, home, gear, kept))
	return true

## The levy's last day: its people take up their equipment and stand in their regiments. `state` is
## not to be kept when it is refused.
static func __complete(repo: DataRepository, state: GameState, id: String) -> Answer:
	var project := state.recruitment_projects[id]
	var request := project.request
	var code := project.quote.unit_code
	var town := request.assembly_town
	var arm := project.quote.arm
	var realm := repo.resolve_realm("player_realm")
	var codes := project.units()
	if request.is_new():
		var label := String(repo.burgs[town]["label"]) + " " + String(repo.world_table("military", "unit_types")[arm]["label"])
		for i: int in codes.size():
			var target := codes[i]
			if state.army_roster.has(target):
				return Answer.refused(Msg.make("army.assembly.identity_in_use"))
			var row := {"regiment_code": target, "label": label if codes.size() == 1 else ArmySplit.part_label(label, i),
				"kingdom_code": realm, "province_code": request.source_province, "parent_code": code,
				"organization_arm": arm, "is_royal": "0", "is_naval": "1" if arm == "fleet" else "0", "camp_town": town,
				"x": String(repo.burgs[town]["x"]), "y": String(repo.burgs[town]["y"]), "source_parts": []}
			for kind: String in repo.world_table("military", "unit_types"):
				row[kind] = "0"
			if arm == "fleet":
				var berth := _port_berth(repo, town)
				if berth == ArmyGround.NONE:
					return Answer.refused(Msg.make("army.assembly.no_berth"))
				var at := ArmyRoute.metres_to_pack(repo, berth)
				row["x"] = str(at.x)
				row["y"] = str(at.y)
			state.army_roster[target] = row
			var entry := ArmySystem.starting_state(repo, row)
			entry.supplies = 0
			# a regiment the crown recruited is the king's for good (ECONOMY_SYSTEM.md §5.1)
			var service := entry.house_service
			service.house = MapManors.crown(state)
			service.crown_raised = true
			service.free_days = int(repo.bal("house_free_days"))
			state.regiments[target] = entry
	for target in codes:
		var refusal := MilitaryRoster.capacity_error(repo, state, target)
		if not Msg.is_ok(refusal):
			return Answer.refused(refusal)
		var row: Dictionary = state.army_roster[target]
		var pieces := project.equipment_of(target)
		row[arm] = str(int(row.get(arm, 0)) + pieces)
		if pieces > 0:
			row.get_or_add("source_parts", []).append({"regiment_code": "recruit:" + id, "province_code": request.source_province,
				"arm": arm, "equipment_count": pieces, "crew_per_element": int(repo.world_table("military", "unit_types")[arm]["crew"])})
	var activated := MilitaryRoster.activate(state, "recruit:complete:" + id, project.cohort_ids, Msg.make("army.personnel.assembly_completed", {"town": town}), repo)
	if not activated.is_ok():
		return activated
	if project.quote.needs_commander:
		var appointed := MilitaryRoster.assign_commander(repo, state, code, request.commander_id, Msg.make("army.personnel.assembly_command"))
		if not appointed.is_ok():
			return appointed
	if request.is_new() and arm != "fleet":
		for target in codes:
			var centre := ArmyGround.town_point_m(repo, town)
			var taken := ArmyGround.held_taken(repo, state, target)
			var point := ArmyGround.free_slot(repo, centre, arm, taken, town)
			if point == ArmyGround.NONE:
				return Answer.refused(Msg.make("army.assembly.no_camp_space"))
			ArmyGround.put(Regiment.edit_of(state, target), point)
			Regiment.edit_of(state, target).camp_town = town
			LawSystem.on_settle(repo, state, target)
	# The paid composition stays fixed. Subsequent casualties may change the
	# survivors' ratio; record the actual result rather than the old quote.
	var there: Dictionary[String, People] = {}
	for target in codes:
		var nobles := _nobles(state, target)
		var commander := 1 if state.military_rosters[target].commander_id != "" else 0
		there[target] = People.of(MilitaryRoster.living(state, target) - nobles, nobles - commander, commander)
	var levy := RecruitmentProject.edit_of(state, id)
	levy.work_a_day()
	levy.complete(state.absolute_day(), there)
	return Answer.new()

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
	tx.commit(["military_rosters", "military_cohorts", "military_events", "recruitment_projects", "metrics", "purse_month", "world", "world_log", "army_roster", "regiments", "town_seat"])
	LawSystem.commit_scopes(tx.live, tx.work)
