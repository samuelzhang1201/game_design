extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const SourceCode := preload("res://tests/source_code.gd")
const Play := preload("res://tests/invasion_play.gd")
## Every code of the action tables is one ActionSystem.execute carries out, or
## one it does not: ActionSystem.executes says which, and nothing offers,
## promises or charges the second kind.

var data: DataRepository

func before_all() -> void:
	data = SuiteData.repo()

## The codes `execute` has a branch for: its match arms, each a code or a class's
## constant holding one, and the prisoner codes it hands on whole.
func _executed_codes() -> Dictionary:
	var source := SourceCode.of("res://scripts/kernel/action_system.gd")
	var body := source.substr(source.find("\nfunc execute("))
	var one := "(?:\"[A-Z_]+\"|[A-Z][A-Za-z0-9]*\\.[A-Z_]+)"
	var arm := RegEx.create_from_string("(?m)^\\t\\t%s(?:, %s)*:\\s*$" % [one, one])
	var code := RegEx.create_from_string("\"([A-Z_]+)\"|([A-Z][A-Za-z0-9]*)\\.([A-Z_]+)")
	var out := {"PRISONER_PROPOSE": true, "PRISONER_RESPOND": true, "PRISONER_SETTLE": true}
	for found: RegExMatch in arm.search_all(body):
		for name: RegExMatch in code.search_all(found.get_string()):
			out[name.get_string(1) if name.get_string(1) != "" else _constant(name.get_string(2), name.get_string(3))] = true
	return out

## The string a class of the project holds under `constant`.
func _constant(of_class: String, constant: String) -> String:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if entry["class"] == of_class:
			return String((load(entry["path"]) as Script).get_script_constant_map()[constant])
	fail_test("no class %s" % of_class)
	return ""

func _not_executed() -> Array:
	return ActionSystem.UNBUILT + ActionSystem.RETIRED

func test_every_code_is_executed_or_listed_as_not() -> void:
	var handled := _executed_codes()
	for code: String in data.actions:
		assert_eq(handled.has(code), ActionSystem.executes(data, code),
			"%s has a branch in execute, or is listed as not executed" % code)

func test_every_listed_code_has_a_row() -> void:
	for code: String in _not_executed():
		assert_true(data.actions.has(code), "%s is a code of the action tables" % code)

func test_an_order_nothing_executes_is_refused_before_any_cost() -> void:
	var engine := TickEngine.new(data)
	for code: String in _not_executed():
		var state := SuiteData.campaign(data, 42)
		var before := SaveLoad.state_hash(state)
		var answer := CourtAnswer.new()
		answer.actions = [ActionRequest.make(code, {}, "char_marshal")]
		var out := OrderPipeline.apply_order(data, state, engine, answer, "order")
		assert_eq(out.executed.size(), 0, code)
		assert_eq(out.rejected.size(), 1, code)
		assert_eq(SaveLoad.state_hash(state), before, "%s charged nothing" % code)

func test_an_unbuilt_order_says_it_cannot_be_done_yet() -> void:
	var state := SuiteData.campaign(data, 42)
	var actions := ActionSystem.new(data)
	for code: String in ActionSystem.UNBUILT:
		assert_eq(Msg.key_of(actions.validate(ActionRequest.make(code, {}, "char_marshal"), state)),
			"order.refused.not_built", code)

## An order for an area task of `kind`, legal in everything but perhaps its kind: one of the king's
## own regiments, and a realm town that stands in the circle and is named, in the enemy's hands.
func _area_task(state: GameState, kind: String) -> ActionRequest:
	var town: String = TownStores.realm_towns(data, state)[0]
	var at := MapManors.town_point_m(data, town)
	state.occupations[town] = Occupation.make(town, data.resolve_realm("raider_realm"), data.resolve_realm("player_realm"),
		"", "", "", state.absolute_day(), {})
	var kings := Play.land_regiments(data).filter(func(c: String) -> bool: return HouseMen.is_kings(data, state, c))
	return ActionRequest.make("ARMY_TASK", {"request_id": "r_" + kind, "kind": kind,
		"unit_codes": [kings[0]], "center_x_m": at.x, "center_y_m": at.y,
		"radius_m": 1000, "known_target_id": town, "encounter_policy": ""})

func test_an_area_task_nothing_carries_out_is_refused_before_any_cost() -> void:
	var engine := TickEngine.new(data)
	for kind: String in ActionSystem.UNBUILT_TASKS:
		assert_true(data.task_kinds.has(kind), "%s is a kind of the table" % kind)
		var state := SuiteData.campaign(data, 42)
		var before := SaveLoad.state_hash(state)
		var order := _area_task(state, kind)
		assert_eq(ActionSystem.new(data).validate(order, state), Msg.make("order.refused.not_built",
			{"action": TaskKind.name_of(data, kind)}), kind)
		var answer := CourtAnswer.new()
		answer.actions = [order]
		var out := OrderPipeline.apply_order(data, state, engine, answer, "order")
		assert_eq([out.executed.size(), out.rejected.size()], [0, 1], kind)
		assert_eq(SaveLoad.state_hash(state), before, "%s charged nothing" % kind)

func test_an_area_task_that_is_carried_out_is_accepted() -> void:
	var kinds := ActionSystem.task_kinds(data)
	assert_eq(kinds, ["search", "siege"], "the kinds ArmyTasks acts on")
	for kind: String in kinds:
		var state := SuiteData.campaign(data, 42)
		assert_eq(ActionSystem.new(data).validate(_area_task(state, kind), state), Msg.ok(), kind)

func test_the_model_is_told_the_kinds_of_area_task_that_are_built() -> void:
	assert_string_contains(PromptBuilder.action_catalog(SuiteData.campaign(data, 42), data),
		"Kinds for ARMY_TASK: search|siege\n")

func test_the_model_is_not_offered_them() -> void:
	var catalog := PromptBuilder.action_catalog(SuiteData.campaign(data, 42), data)
	assert_string_contains(catalog, "- LEVY_RAISE:")
	for code: String in _not_executed():
		assert_false(catalog.contains("- %s:" % code), code)

func test_the_dossier_lists_none_of_them() -> void:
	var state := SuiteData.campaign(data, 42)
	for id: String in state.characters:
		var c: Character = state.characters[id]
		for tool: Dictionary in CharacterTools.kingdom_tools(data, c) + CharacterTools.personal_tools(data, c):
			assert_true(ActionSystem.executes(data, tool["code"]), "%s: %s" % [id, tool["code"]])

func test_no_promise_is_recorded_for_one() -> void:
	var state := SuiteData.campaign(data, 42)
	var actions := ActionSystem.new(data)
	var answer := CourtAnswer.new()
	for code: String in _not_executed() + ["LEVY_RAISE"]:
		answer.promises.append(CourtAnswer.Promise.new("char_marshal", code))
	actions.apply_court_reaction(answer, state)
	assert_eq(state.promises.map(func(p: RoyalPromise) -> String: return p.order), ["LEVY_RAISE"])
