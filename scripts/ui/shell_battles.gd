class_name ShellBattles
extends RefCounted
## The battles over the screens: the encounter that asks for a decision, the
## battle panel, the prisoners' and the reports' panels and a man's record.
## GameShell makes one (`battles`) and lends it its tree and its overlays
## through `host`.

## The shell these stand in.
var host: GameShell
## The decision over the map (a test hands its double before the overlays are made).
var encounter: BattleEncounterPanel
var panel: BattlePanel
## Made on first use, as are the reports' panel and the record.
var prisoner_panel: Control
var report_panel: Control
var dossier: Control
## Counts the kernel's revisions seen, so the map takes a new battle snapshot only on a change.
var view_revision := 0


func _init(shell: GameShell) -> void:
	host = shell


## The encounter panel that asks for a battle's decision over the map.
func make_encounter() -> void:
	if encounter == null:
		encounter = load("res://scenes/panels/battle_encounter_panel.tscn").instantiate()
	if encounter.is_inside_tree():
		return
	encounter.name = "BattleEncounterPanel"
	encounter.decision_selected.connect(__on_decision_selected)
	encounter.deployment_requested.connect(__on_deployment)
	host.add_child(encounter)
	host.set_switch_rule(encounter, __encounter_on_switch)
	if not host.get_viewport().size_changed.is_connected(__fit_encounter):
		host.get_viewport().size_changed.connect(__fit_encounter)


## The battle panel, made with the last overlays: a battle's view and orders,
## opened from the map or a decision.
func make_panel() -> void:
	panel = host.new_overlay("res://scenes/panels/battle_panel.tscn")
	host.add_child(panel)
	host.set_switch_rule(panel, __panel_on_switch)
	panel.decision_selected.connect(__on_decision_selected)
	panel.order_requested.connect(on_order)
	host.session.battle_view_requested.connect(open_for)
	host.session.on(&"revision", refresh_panel)


func __fit_encounter() -> void:
	if encounter == null or not encounter.visible \
			or host.current_screen == null or not host.current_screen.has_method("map_panel"):
		return
	var map: Control = host.current_screen.map_panel()
	if not map.item_rect_changed.is_connected(__fit_encounter):
		map.item_rect_changed.connect(__fit_encounter)
	encounter.center_on(map.get_global_rect())


func __on_deployment() -> void:
	if not host.session.kernel.query(&"pending_decision").is_empty():
		host.tools.toggle_war_room()


func show_decision(decision: Dictionary) -> void:
	if host.state == GameShell.State.MENU or encounter == null or host.session.kernel.state == null:
		return
	# the session hands the raw pending decision; its title may be a message, worded here
	decision = Words.worded(host.session.kernel.data, host.session.kernel.state, BattlePresentation.decision(host.session.kernel.data, host.session.kernel.state, decision))
	var view: Dictionary = host.session.kernel.query(&"battle_view")
	if String(decision.get("kind", "")) == "battle_event":
		encounter.hide()
		panel.show_view(view, int(decision["battle_id"]))
	else:
		for battle: Dictionary in view["battles"]:
			if int(battle["id"]) == int(decision["battle_id"]):
				panel.hide()
				encounter.open(host.session.kernel.data, host.session.kernel.state, decision)
				__fit_encounter()
	host.raise_overlays()


func __on_decision_selected(token: String, choice: String) -> void:
	var result: Dictionary = await host.session.ask(&"resolve_battle_decision", [token, choice])
	var view: Dictionary = host.session.kernel.query(&"battle_view")
	var pending: Dictionary = view["decision"]
	if not pending.is_empty():
		show_decision(pending)
		if result["status"] == "invalid": panel.show_result(result)
	else:
		encounter.hide()
		panel.hide()


func open_for(code: String) -> void:
	var view: Dictionary = host.session.kernel.query(&"battle_view")
	for battle: Dictionary in view["battles"]:
		for unit: Dictionary in battle["units"]:
			if unit["code"] == code:
				panel.show_view(view, int(battle["id"]))
				host.raise_overlays()
				return


func refresh_panel() -> void:
	view_revision += 1
	if host.session.kernel.state != null:
		if prisoner_panel != null and prisoner_panel.visible:
			prisoner_panel.show_view(host.session.kernel.query(&"battle_view").get("prisoners", {}))
		if report_panel != null and report_panel.visible:
			report_panel.show_view(host.session.kernel.query(&"battle_view"))
	if panel != null and panel.visible and host.session.kernel.state != null:
		panel.show_view(host.session.kernel.query(&"battle_view"), panel.battle_id())


func open_prisoners() -> void:
	if prisoner_panel == null:
		prisoner_panel = host.new_overlay("res://scenes/panels/prisoner_panel.tscn")
		host.add_child(prisoner_panel)
		host.set_switch_rule(prisoner_panel, func(_s: GameShell.State) -> void: prisoner_panel.hide())
		prisoner_panel.action_requested.connect(__on_prisoner_action)
		prisoner_panel.character_selected.connect(open_character_record)
	prisoner_panel.show_view(host.session.kernel.query(&"battle_view").get("prisoners", {}))
	host.raise_overlays()


func open_reports() -> void:
	if report_panel == null:
		report_panel = host.new_overlay("res://scenes/panels/battle_report_panel.tscn")
		host.add_child(report_panel)
		host.set_switch_rule(report_panel, func(_s: GameShell.State) -> void: report_panel.hide())
	report_panel.show_view(host.session.kernel.query(&"battle_view"))
	host.raise_overlays()


func open_character_record(id: String) -> void:
	if dossier == null:
		dossier = host.new_overlay("res://scenes/panels/character_dossier.tscn")
		host.add_child(dossier)
		host.set_switch_rule(dossier, func(_s: GameShell.State) -> void: dossier.hide())
	dossier.show_character(id)
	host.raise_overlays()


func __on_prisoner_action(code: String, params: Dictionary) -> void:
	var result: Dictionary = await host.session.ask(&"try_execute", [ActionRequest.make(code, params)])
	prisoner_panel.show_view(host.session.kernel.query(&"battle_view").get("prisoners", {}))
	prisoner_panel.show_result(result)


func on_order(code: String, id: int, kind: String) -> void:
	var request_id := "battle-ui:%d:%d:%s" % [id, host.session.kernel.state.next_courier_id + 1, kind]
	var result: Dictionary = await host.session.ask(&"try_execute", [ActionRequest.make("BATTLE_ORDER", {"regiment": code, "battle_id": id, "kind": kind, "request_id": request_id})])
	refresh_panel()
	panel.show_result(result)


## The kernel's `decision` event: the clock has already stopped for it (the session
## holds it, and a hold forgets the banked time); the encounter is redrawn.
func on_decision_changed(_decision: Dictionary) -> void:
	refresh_encounter()


func refresh_encounter() -> void:
	if encounter == null:
		return
	var decision: Dictionary = host.session.kernel.query(&"pending_decision")
	if host.state == GameShell.State.MENU or decision.is_empty() \
			or (host.war_room_screen() != null and host.war_room_screen().visible):
		encounter.hide()
		return
	show_decision(decision)


## The battle panel stays over a switch while a decision is pending.
func __panel_on_switch(_s: GameShell.State) -> void:
	var pending: Dictionary = host.session.kernel.query(&"battle_view")["decision"]
	if pending.is_empty():
		panel.hide()


## The encounter closes with the old screen and reopens over the new one
## (not the title) while a decision is still pending.
func __encounter_on_switch(new_state: GameShell.State) -> void:
	encounter.hide()
	if new_state != GameShell.State.MENU and not host.session.kernel.query(&"pending_decision").is_empty():
		show_decision(host.session.kernel.query(&"pending_decision"))
