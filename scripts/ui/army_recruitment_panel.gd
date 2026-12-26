class_name ArmyRecruitmentPanel
extends Control
## The scene owns the form; the kernel owns every qualification and quote. Below the form stand the
## companies for hire (Companies), a CompanyOffer each.

const COMPANY := preload("res://scenes/panels/company_offer.tscn")

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session
signal closed
signal recruited(outcome: OrderOutcome)
var above: Array[Control] = []
var _quote := RecruitmentProject.Quote.new()
var _request_id := ""
var _serial := 0
var _filling := false

func _enter_tree() -> void:
	session = Session.of(self)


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
		if ArmySeats.holds(session.kernel.data, session.kernel.state, realm, code):
			_add(%Town, session.kernel.data.burgs[code].label, code)
	_add(%Target, "", "")
	for row: Unit in Units.regiments_of(session.kernel.data, realm, session.kernel.state):
		if row.company == "":
			_add(%Target, "", row.regiment_code)
	for arm in session.kernel.data.arm_rules:
		if session.kernel.data.arm_rules[arm].hire != null:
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
		%Arm.set_item_text(i, Words.text(repo, state, repo.arms[String(%Arm.get_item_metadata(i))].named()))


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
		var arm := Units.arm_of(session.kernel.data, session.kernel.state.army_roster[code])
		for i: int in %Arm.item_count:
			if String(%Arm.get_item_metadata(i)) == arm:
				%Arm.select(i)
	var previous := _chosen(%Commander)
	%Commander.clear()
	var ids: Array = RecruitmentSystem.available_commanders(session.kernel.data, session.kernel.state, _chosen(%Arm), code)
	for id: String in ids:
		var person: Character = session.kernel.state.characters[id]
		_add(%Commander, "%s · %s" % [Words.person_name(session.kernel.data, session.kernel.state, id), person.family_name], id)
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

## The form as the player has filled it in.
func request() -> RecruitmentProject.Request:
	var form := RecruitmentProject.Request.new()
	form.request_id = _request_id
	form.unit_code = _chosen(%Target)
	form.mode = form.NEW if form.unit_code == "" else form.REINFORCE
	form.arm = _chosen(%Arm)
	form.assembly_town = _chosen(%Town)
	form.source_province = session.kernel.data.province_of_burg(form.assembly_town)
	form.source_population_field = _chosen(%Origin)
	form.total = int(%People.value)
	form.noble_permille = int(%Nobles.value)
	form.commander_id = _chosen(%Commander)
	return form

func refresh_quote() -> void:
	if _filling or session.kernel.state == null:
		return
	var repo := session.kernel.data
	var state := session.kernel.state
	var form := request()
	_quote = RecruitmentSystem.quote(repo, state, form)
	var refused := not Msg.is_ok(_quote.error)
	%Share.text = Words.say(repo, state, "ui.recruit.share", {"share": str(%Nobles.value / 10.0)})
	%Confirm.disabled = refused
	%Refusal.visible = refused
	%Refusal.text = Words.say(repo, state, "ui.recruit.cannot", {"why": _quote.error}) if refused else ""
	if not _quote.is_priced():
		%Quote.text = ""
	else:
		var c := _quote.composition
		var quality := _quote.quality
		var food := _quote.food_per_month
		var food_low := floori(food / float(Calendar.DAYS_PER_TICK))
		var food_high := ceili(food / float(Calendar.DAYS_PER_TICK))
		var daily_food := str(food_low) if food_low == food_high else "%d–%d" % [food_low, food_high]
		var final := _quote.final_composition
		%Share.text = Words.say(repo, state, "ui.recruit.share_final", {"share": str(%Nobles.value / 10.0), "final": "%.2f" % (100.0 * final.nobles() / final.total())})
		%Quote.text = Words.say(repo, state, "ui.recruit.quote", {"gold": UiPalette.format_int(_quote.gold), "people": int(%People.value), "commoners": c.commoners, "nobles": c.noble_troops, "commander": c.commander, "food": food, "daily": daily_food, "wages": UiPalette.format_int(int(quality["monthly_wages"])), "power_tenths": int(quality["power_permille"]) - 1000, "discipline_tenths": int(quality["discipline_permille"]) - 1000, "days": _quote.build_days, "date": Calendar.date_of_day(_quote.earliest_completion_day)})
		if not form.is_new():
			%Quote.text += "\n" + Words.say(repo, state, "ui.recruit.final_unit", {"commoners": final.commoners, "nobles": final.noble_troops, "commander": final.commander})
	__show_companies()
	var lines: Array[String] = []
	for project: RecruitmentProject in state.recruitment_projects.values():
		lines.append(Words.say(repo, state, "ui.recruit.project", {"name": _project_name(project), "status": Words.word("ui.recruit.status", project.status), "worked": project.worked_days, "days": project.quote.build_days}))
		if not Msg.is_ok(project.pause_reason):
			lines.append(Words.text(repo, state, project.pause_reason))
		if not project.completion_composition.is_empty():
			var people := 0
			var nobles := 0
			for there: RecruitmentProject.People in project.completion_composition.values():
				people += there.total()
				nobles += there.nobles()
			lines.append(Words.say(repo, state, "ui.recruit.survivors", {"people": UiPalette.format_int(people),
				"nobles": UiPalette.format_int(nobles), "share": "%.2f" % (100.0 * nobles / people if people > 0 else 0.0)}))
	%Projects.text = Words.say(session.kernel.data, session.kernel.state, "ui.recruit.no_projects") if lines.is_empty() else "\n".join(lines)

## The companies as the crown could hire them now.
func __show_companies() -> void:
	var offers := Companies.offers(session.kernel.data)
	ActionSystem.check_offers(offers, session.kernel.data, session.kernel.state)
	for i in offers.size():
		if i >= %Companies.get_child_count():
			var made := COMPANY.instantiate() as CompanyOffer
			made.chosen.connect(__hire)
			%Companies.add_child(made)
		(%Companies.get_child(i) as CompanyOffer).show_offer(offers[i], session.kernel.data, session.kernel.state)


func __hire(request: ActionRequest) -> void:
	var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
	if outcome.ok:
		session.publish_news(Msg.make("ui.recruit.hired", {"company": session.kernel.data.companies[String(request.params["company"])].named()}))
		recruited.emit(outcome)
		close()
	else:
		__show_companies()


func confirm() -> void:
	if not visible:
		return
	refresh_quote()
	if not Msg.is_ok(_quote.error):
		return
	var outcome: OrderOutcome = await session.ask(&"try_execute", [ActionRequest.make("ARMY_RECRUIT", request().to_dict())])
	if outcome.ok:
		session.publish_news(Msg.make("ui.recruit.paid", {"gold": UiPalette.format_int(_quote.gold)}))
		recruited.emit(outcome)
		close()
	else:
		%Refusal.text = Words.text(session.kernel.data, session.kernel.state, outcome.error)
		%Refusal.visible = true
		%Confirm.disabled = true

func offer() -> RecruitmentProject.Quote:
	return _quote

func quote_text() -> String:
	return %Quote.text + ("\n" + %Refusal.text if %Refusal.visible else "")


func _project_name(project: RecruitmentProject) -> String:
	var repo := session.kernel.data
	var state := session.kernel.state
	var code := project.quote.unit_code
	if state.army_roster.has(code):
		return state.army_roster[code].label
	var town := project.request.assembly_town
	var where := repo.burgs[town].label if repo.burgs.has(town) else Words.say(repo, state, "ui.recruit.assembly")
	var arm: Arm = repo.arms.get(project.request.arm)
	return "%s · %s" % [where, arm.label if arm != null else Words.say(repo, state, "ui.recruit.new_unit_short")]
