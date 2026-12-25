extends GutTest
const Commanders := preload("res://scripts/kernel/military_commanders.gd")
const SuiteData := preload("res://tests/suite_data.gd")

func _needs(repo: DataRepository) -> Dictionary:
	var result: Dictionary = {}
	var cap := int(repo.bal("army_split_cap_men"))
	for row: Dictionary in repo.world_table("military", "regiments").values():
		var realm := String(row["kingdom_code"])
		if not result.has(realm): result[realm] = {"new": 0, "legacy": 0, "guns": false}
		if String(row["is_naval"]) == "1":
			result[realm]["new"] += 1
			result[realm]["legacy"] += 1
			continue
		if int(row["artillery"]) > 0: result[realm]["guns"] = true
		for arm: String in ["infantry", "archers", "cavalry"]:
			var crew := repo.arms[arm].crew
			var count := int(row[arm])
			result[realm]["new"] += ArmySplit.shares(count, cap / crew).size()
			# Older saves already split equipment at cap. Re-splitting must
			# preserve every old unit, not repool its elements into fewer units.
			for old_count: int in ArmySplit.shares(count, cap):
				result[realm]["legacy"] += ArmySplit.shares(old_count, cap / crew).size()
	for realm: String in result:
		if result[realm]["guns"]:
			result[realm]["new"] += 1
			result[realm]["legacy"] += 1
	for realm: String in result: result[realm]["new"] = 0
	for unit: Unit in ArmySplit.opening_sources(repo).roster.values():
		result[unit.kingdom_code]["new"] += ArmySplit.halves(MilitaryRoster.unit_capacity(repo, unit), int(repo.bal("army_living_cap_men"))).size()
	return result

func test_every_realm_has_unique_eligible_active_and_reserve_commanders() -> void:
	var repo := SuiteData.repo()
	var people := CharacterFactory.build_roster(repo)
	var needs := _needs(repo)
	var names: Dictionary = {}
	for realm: String in needs:
		var active := 0
		var reserve := 0
		for id: String in repo.commissions:
			var commission := repo.commissions[id]
			if repo.resolve_realm(commission.realm_slot) != realm: continue
			assert_true(repo.realm_bindings.has(commission.realm_slot), "stable realm slot: " + id)
			assert_true(people.has(id), "authored character: " + id)
			if not people.has(id): continue
			var person: Character = people[id]
			assert_eq(person.kingdom, realm)
			assert_ne(person.family_name, "")
			assert_eq(person.seat, "")
			assert_ne(person.category, "player")
			assert_false(person.traits.has("crowned_head"))
			assert_false(names.has(person.display_name), "unique readable name")
			names[person.display_name] = true
			assert_gt(int(person.attributes["age"]), 17)
			assert_gt(int(person.attributes["health"]), 0)
			assert_true(commission.eligible)
			if commission.is_reserve: reserve += 1
			else: active += 1
			if realm in [repo.resolve_realm("player_realm"), repo.resolve_realm("raider_realm")]:
				assert_eq(commission.portrait_key, id)
			else: assert_eq(commission.portrait_key, "")
			for trait_code: String in person.traits: assert_true(repo.traits.has(trait_code))
		assert_gte(active, maxi(needs[realm]["new"], needs[realm]["legacy"]), "full new / saved roster " + realm)
		var expected_reserve := 4
		if realm == repo.resolve_realm("player_realm"): expected_reserve = 64
		elif realm == repo.resolve_realm("raider_realm"): expected_reserve = 84
		assert_eq(reserve, expected_reserve, "explicitly authored replacement officers " + realm)
		# Every slot can be staffed even after all non-specialists are used.
		for arm: String in ["infantry", "archers", "cavalry", "artillery", "fleet"]:
			var count := 0
			for commission: Commission in repo.commissions.values():
				if repo.resolve_realm(commission.realm_slot) == realm and arm in commission.arms:
					count += 1
			var needed := 0
			for unit: Unit in ArmySplit.roster_of(repo).values():
				if unit.kingdom_code == realm and MapRegiments.regiment_arm(repo, unit) == arm: needed += 1
			assert_gte(count, needed, realm + ": " + arm)
		print("COMMANDER_POOL ", realm, " new=", needs[realm]["new"], " legacy=", needs[realm]["legacy"], " active=", active, " reserve=", reserve)

func test_authored_fields_are_valid_and_each_priority_is_stable() -> void:
	var repo := SuiteData.repo()
	var people := CharacterFactory.build_roster(repo)
	var state := GameState.new()
	state.characters = people
	for person in repo.founding: state.council[person.seat] = person.id
	var priorities: Dictionary = {}
	for role in repo.roles:
		var id := role.id
		if not repo.commissions.has(id): continue
		var commission := repo.commissions[id]
		assert_eq(Commanders.candidate_error(repo, state, id), Msg.ok(), id)
		for key: String in role.attributes: assert_between(role.attributes[key], 0, 100, id + " " + key)
		assert_between(role.ideology["policy_sensitivity"], 0, 100, id)
		for key: String in CharacterFactory.SKILLS: assert_between(role.skills[key], 0, 20)
		for key: String in CharacterFactory.AXES: assert_between(role.ideology[key], -100, 100)
		assert_between(role.opinion, -100, 100)
		assert_between(role.attributes["age"], 18, 100)
		var priority_key := "%s:%s" % [commission.realm_slot, commission.priority]
		assert_false(priorities.has(priority_key), "stable unique realm priority")
		priorities[priority_key] = true
		assert_gt(commission.priority, 0)
		for arm: String in commission.arms:
			assert_true(repo.arms.has(arm))

func test_individual_arm_qualifications_cover_legacy_units_without_using_reserves() -> void:
	var repo := SuiteData.repo()
	var cap := int(repo.bal("army_split_cap_men"))
	var needs: Dictionary = {}
	for row: Dictionary in repo.world_table("military", "regiments").values():
		var realm := String(row["kingdom_code"])
		if not needs.has(realm): needs[realm] = {"infantry": 0, "archers": 0, "cavalry": 0, "artillery": 0, "fleet": 0}
		if String(row["is_naval"]) == "1":
			needs[realm]["fleet"] += 1
			continue
		if int(row["artillery"]) > 0: needs[realm]["artillery"] = 1
		for arm: String in ["infantry", "archers", "cavalry"]:
			var crew := repo.arms[arm].crew
			for old_count: int in ArmySplit.shares(int(row[arm]), cap):
				needs[realm][arm] += ArmySplit.shares(old_count, cap / crew).size()
	for realm: String in needs:
		var candidates: Array = []
		for commission: Commission in repo.commissions.values():
			if repo.resolve_realm(commission.realm_slot) == realm and not commission.is_reserve: candidates.append(commission)
		# Narrow specialists are matched first; each id is removed exactly once.
		candidates.sort_custom(func(a: Commission, b: Commission) -> bool:
			return a.arms.size() < b.arms.size() if a.arms.size() != b.arms.size() else a.priority < b.priority)
		for arm: String in needs[realm]:
			for _i: int in int(needs[realm][arm]):
				var found := -1
				for index: int in candidates.size():
					if arm in (candidates[index] as Commission).arms:
						found = index
						break
				assert_gte(found, 0, "unique active specialist " + realm + ": " + arm)
				if found >= 0: candidates.remove_at(found)
