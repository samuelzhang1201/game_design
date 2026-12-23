class_name ArmyRecruitmentPanel
extends Control
## The scene owns the form; the kernel owns every qualification and quote.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session
signal closed
signal recruited(result: Dictionary)
var above: Array[Control] = []
var _quote: Dictionary = {}
var _request_id := ""
var _serial := 0
var _filling := false

func _enter_tree() -> void:
	session = Session.of(self)


func _service() -> GDScript:
	return load("res://scripts/kernel/recruitment_system.gd")

func _ready() -> void:
	%Close.pressed.connect(close)
	%Confirm.pressed.connect(confirm)
	for menu: OptionButton in [%Town, %Origin, %Target, %Arm]:
		menu.item_selected.connect(_selection_changed)
	%Commander.item_selected.connect(func(_i: int) -> void: refresh_quote())
	%People.value_changed.connect(func(_v: float) -> void: refresh_quote())
	%Nobles.value_changed.connect(func(_v: float) -> void: refresh_quote())
	session.on(&"revision", func() -> void:
		if visible and not _filling:
			refresh_quote())

func open() -> void:
	_filling = true
	_request_id = _next_id()
	%Town.clear()
	%Target.clear()
	%Arm.clear()
	%Origin.clear()
	_add(%Origin, "", "rural_population")
	_add(%Origin, "", "urban_population")
	var realm := session.kernel.data.resolve_realm("player_realm")
	var towns: Array = session.kernel.data.burgs.keys()
	towns.sort()
	for code: String in towns:
		if ArmyGround.holds(session.kernel.data, session.kernel.state, realm, code):
			_add(%Town, String(session.kernel.data.burgs[code]["label"]), code)
	_add(%Target, "", "")
	for row: Dictionary in MapRegiments.regiments_of(session.kernel.data, realm, session.kernel.state):
		_add(%Target, "", String(row["regiment_code"]))
	for arm: String in session.kernel.data.recruitment:
		_add(%Arm, "", arm)
	__word_menus()
	%People.value = session.kernel.data.bal("army_split_cap_men")
	%Nobles.max_value = session.kernel.data.bal("army_noble_cap_permille")
	%Nobles.value = 0
	_filling = false
	visible = true
	session.clock.hold("recruitment")
	_selection_changed(0)

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The menus and the quote in the current language, every choice kept.
func reword() -> void:
	if visible:
		__word_menus()
		refresh_quote()


## The menus' entries in words; the towns' names are the same in every language.
func __word_menus() -> void:
	var repo := session.kernel.data
	var state := session.kernel.state
	%Origin.set_item_text(0, Words.say(repo, state, "ui.recruit.rural"))
	%Origin.set_item_text(1, Words.say(repo, state, "ui.recruit.urban"))
	%Target.set_item_text(0, Words.say(repo, state, "ui.recruit.new_unit"))
	for i in range(1, %Target.item_count):
		%Target.set_item_text(i, Words.say(repo, state, "ui.recruit.reinforce", {"regiment": String(%Target.get_item_metadata(i))}))
	for i in %Arm.item_count:
		%Arm.set_item_text(i, Words.data_line(repo, repo.world_table("military", "unit_types")[String(%Arm.get_item_metadata(i))], "label"))


func close() -> void:
	if not visible:
		return
	visible = false
	session.clock.release("recruitment")
	closed.emit()

func _exit_tree() -> void:
	session.clock.release("recruitment")

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		for overlay: Control in above:
			if is_instance_valid(overlay) and overlay.visible:
				return
		close()
		get_viewport().set_input_as_handled()

func _next_id() -> String:
	var id := ""
	while id == "" or session.kernel.state.recruitment_projects.has(id) or session.kernel.state.army_roster.has("recruited:" + id):
		id = "ui:%d:%d:%d" % [session.kernel.state.absolute_day(), session.kernel.state.recruitment_projects.size(), _serial]
		_serial += 1
	return id

func _selection_changed(_index: int) -> void:
	if _filling:
		return
	_filling = true
	var code := _chosen(%Target)
	%Arm.disabled = code != ""
	if code != "":
		var arm := MapRegiments.regiment_arm(session.kernel.data, session.kernel.state.army_roster[code])
		for i: int in %Arm.item_count:
			if String(%Arm.get_item_metadata(i)) == arm:
				%Arm.select(i)
	var previous := _chosen(%Commander)
	%Commander.clear()
	var ids: Array = _service().available_commanders(session.kernel.data, session.kernel.state, _chosen(%Arm), code)
	for id: String in ids:
		var person: Character = session.kernel.state.characters[id]
		_add(%Commander, "%s · %s" % [person.display_name, person.family_name], id)
		if id == previous:
			%Commander.select(%Commander.item_count - 1)
	var serving := UnitRoster.commander_of(session.kernel.state, code)
	%Commander.disabled = serving != ""
	for i: int in %Commander.item_count:
		if String(%Commander.get_item_metadata(i)) == serving:
			%Commander.select(i)
	_filling = false
	refresh_quote()

func _add(menu: OptionButton, label: String, value: String) -> void:
	menu.add_item(label)
	menu.set_item_metadata(menu.item_count - 1, value)

func _chosen(menu: OptionButton) -> String:
	return String(menu.get_item_metadata(menu.selected)) if menu.selected >= 0 else ""

func request() -> Dictionary:
	var town := _chosen(%Town)
	return {"request_id": _request_id, "mode": "new" if _chosen(%Target) == "" else "reinforce",
		"unit_code": _chosen(%Target), "arm": _chosen(%Arm), "assembly_town": town,
		"source_province": String(session.kernel.data.burgs.get(town, {}).get("province_code", "")),
		"source_population_field": _chosen(%Origin), "total": int(%People.value),
		"noble_permille": int(%Nobles.value), "commander_id": _chosen(%Commander)}

func refresh_quote() -> void:
	if _filling or session.kernel.state == null:
		return
	_quote = _service().quote(session.kernel.data, session.kernel.state, request())
	%Share.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.share", {"share": str(%Nobles.value / 10.0)})
	%Confirm.disabled = _quote.has("error")
	%Refusal.visible = _quote.has("error")
	%Refusal.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.cannot", {"why": _quote.get("error", "")}) if _quote.has("error") else ""
	if not _quote.has("composition"):
		%Quote.text = ""
	else:
		var c: Dictionary = _quote["composition"]
		var quality: Dictionary = _quote["quality"]
		var food := int(_quote["food_per_month"])
		var food_low := floori(food / float(Calendar.DAYS_PER_TICK))
		var food_high := ceili(food / float(Calendar.DAYS_PER_TICK))
		var daily_food := str(food_low) if food_low == food_high else "%d–%d" % [food_low, food_high]
		var final: Dictionary = _quote["final_composition"]
		var final_nobles := int(final["noble_troops"]) + int(final["commander"])
		var final_total := int(final["commoners"]) + final_nobles
		%Share.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.share_final", {"share": str(%Nobles.value / 10.0), "final": "%.2f" % (100.0 * final_nobles / final_total)})
		%Quote.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.quote", {"gold": UiPalette.format_int(int(_quote["gold"])), "people": int(%People.value), "commoners": int(c["commoners"]), "nobles": int(c["noble_troops"]), "commander": int(c["commander"]), "food": food, "daily": daily_food, "wages": UiPalette.format_int(int(quality["monthly_wages"])), "power_tenths": int(quality["power_permille"]) - 1000, "discipline_tenths": int(quality["discipline_permille"]) - 1000, "days": int(_quote["build_days"]), "date": Calendar.date_of_day(int(_quote["earliest_completion_day"]))})
		if request()["mode"] == "reinforce":
			%Quote.text += "\n" + Words.say(session.kernel.data, session.kernel.state, "ui.recruit.final_unit", {"commoners": int(final["commoners"]), "nobles": int(final["noble_troops"]), "commander": int(final["commander"])})
	var lines: Array[String] = []
	for project: Dictionary in session.kernel.state.recruitment_projects.values():
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.recruit.project", {"name": _project_name(project), "status": Words.word("ui.recruit.status", String(project["status"])), "worked": int(project["worked_days"]), "days": int(project["build_days"])}) + ("\n" + Words.text(session.kernel.data, session.kernel.state, project["pause_reason"]) if not Msg.is_ok(project.get("pause_reason", "")) else ""))
		if project.has("completion_composition"):
			var people := 0
			var nobles := 0
			for composition: Dictionary in project["completion_composition"].values():
				var unit_nobles := int(composition["noble_troops"]) + int(composition["commander"])
				people += int(composition["commoners"]) + unit_nobles
				nobles += unit_nobles
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.recruit.survivors", {"people": UiPalette.format_int(people),
				"nobles": UiPalette.format_int(nobles), "share": "%.2f" % (100.0 * nobles / people if people > 0 else 0.0)}))
	%Projects.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.no_projects") if lines.is_empty() else "\n".join(lines)

func confirm() -> void:
	if not visible:
		return
	refresh_quote()
	if _quote.has("error"):
		return
	var result: Dictionary = await session.ask(&"try_execute", [ActionRequest.make("ARMY_RECRUIT", request())])
	if bool(result.get("ok", false)):
		session.publish_news(Words.say(session.kernel.data, session.kernel.state, "ui.recruit.paid", {"gold": UiPalette.format_int(int(_quote["gold"]))}))
		recruited.emit(result)
		close()
	else:
		%Refusal.text = Words.text(session.kernel.data, session.kernel.state, result["error"])
		%Refusal.visible = true
		%Confirm.disabled = true

func offer() -> Dictionary:
	return _quote.duplicate(true)

func quote_text() -> String:
	return %Quote.text + ("\n" + %Refusal.text if %Refusal.visible else "")


func _project_name(project: Dictionary) -> String:
	var code := String(project["unit_code"])
	if session.kernel.state.army_roster.has(code):
		return String(session.kernel.state.army_roster[code]["label"])
	var req: Dictionary = project.get("request", {})
	var town: Dictionary = session.kernel.data.burgs.get(req.get("assembly_town", ""), {})
	var arm: Dictionary = session.kernel.data.world_table("military", "unit_types").get(req.get("arm", ""), {})
	return "%s · %s" % [String(town.get("label", Words.say(session.kernel.data, session.kernel.state, "ui.recruit.assembly"))), String(arm.get("label", Words.say(session.kernel.data, session.kernel.state, "ui.recruit.new_unit_short")))]
