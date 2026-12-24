extends GutTest
## Armies as selection groups: forming,
## names from data, one group per regiment, dissolving, the day's reconcile
## and the save round-trip.
const SuiteData := preload("res://tests/suite_data.gd")
var repo: DataRepository
var state: GameState
var land: Array = []


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	land = []
	var codes := state.regiments.keys()
	codes.sort()
	for c: String in codes:
		if ArmyGroups.eligible(repo, state, c):
			land.append(c)
	assert_gt(land.size(), 4, "the campaign has enough land regiments")


func test_form_names_and_summary() -> void:
	var out := ArmyGroups.form(repo, state, [land[0], land[1]], "test")
	assert_true(out.is_ok(), str(out.error))
	var g := state.army_groups[out.id]
	assert_eq(g.name, repo.army_group_names[0])
	assert_eq(g.name, "1st Army")
	assert_eq(g.members, [land[0], land[1]] as Array[String])
	var second := ArmyGroups.form(repo, state, [land[2], land[3]], "test")
	assert_eq(state.army_groups[second.id].name, "2nd Army")
	var s := ArmyGroups.summary(repo, state, out.id)
	assert_eq(s.men, ArmySystem.living_count(repo, state, land[0]) + ArmySystem.living_count(repo, state, land[1]))
	assert_eq(s.slowest_km, minf(ArmyRoute.speed_km_per_day(repo, state, land[0]),
		ArmyRoute.speed_km_per_day(repo, state, land[1])))
	assert_eq(String(state.army_group_log[0].reason), "test")


func test_too_few_and_ineligible_refused() -> void:
	var refused := ArmyGroups.form(repo, state, [land[0]], "test")
	assert_false(refused.is_ok())
	assert_eq(refused.error, Msg.make("order.refused.army_too_small", {"need": int(repo.bal("army_group_min_members"))}))
	assert_false(ArmyGroups.form(repo, state, [land[0], "no_such_unit", land[0]], "test").is_ok())
	assert_true(state.army_groups.is_empty())


func test_joining_leaves_old_group_which_dissolves() -> void:
	var first := ArmyGroups.form(repo, state, [land[0], land[1]], "test").id
	var second := ArmyGroups.form(repo, state, [land[1], land[2]], "test").id
	assert_false(state.army_groups.has(first), "1st Army fell below two and dissolved")
	assert_eq(ArmyGroups.group_of(state, land[1]), second)
	assert_eq(ArmyGroups.group_of(state, land[0]), "")
	var tail := state.army_group_log.slice(state.army_group_log.size() - 3)
	assert_eq(tail.map(func(e: Change.Entry) -> Variant: return e.reason), [
		Msg.make("army.group.reason.joined", {"army": "2nd Army"}), Msg.make("army.group.reason.too_few"), "test"],
		"the kernel's own reasons are messages; a caller's are kept as given")
	# the freed name is used again
	var third := ArmyGroups.form(repo, state, [land[3], land[4]], "test").id
	assert_eq(state.army_groups[third].name, "1st Army")


func test_disband() -> void:
	var id := ArmyGroups.form(repo, state, [land[0], land[1], land[2]], "test").id
	assert_true(ArmyGroups.disband(repo, state, id, "test"))
	assert_true(state.army_groups.is_empty())
	assert_false(ArmyGroups.disband(repo, state, id, "test"))


func test_destroyed_member_drops_out_on_reconcile() -> void:
	var id := ArmyGroups.form(repo, state, [land[0], land[1], land[2]], "test").id
	state.regiments.erase(land[2])
	MilitaryReorganization.reconcile(repo, state)
	assert_eq(state.army_groups[id].members, [land[0], land[1]] as Array[String])
	state.regiments.erase(land[1])
	MilitaryReorganization.reconcile(repo, state)
	assert_true(state.army_groups.is_empty(), "a group left with one dissolves")


func test_split_leaves() -> void:
	var id := ArmyGroups.form(repo, state, [land[0], land[1], land[2]], "test").id
	ArmyGroups.leave(repo, state, land[0], "split")
	assert_eq(state.army_groups[id].members, [land[1], land[2]] as Array[String])


func test_save_round_trip() -> void:
	var id := ArmyGroups.form(repo, state, [land[0], land[1]], "test").id
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(StateRecord.save_table(back.army_groups), StateRecord.save_table(state.army_groups))
	assert_eq(back.army_group_next_id, 1)
	assert_eq(StateRecord.save_list(back.army_group_log), StateRecord.save_list(state.army_group_log))
	assert_eq(ArmyGroups.group_of(back, land[1]), id)
