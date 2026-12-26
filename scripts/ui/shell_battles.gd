class_name ShellBattles
extends RefCounted
## The battles over the screens: the encounter that asks for a decision, the
## battle's questions, the side's orders at the map's edge, the prisoners' and the reports' panels, a man's record and the slips over the map.
## GameShell makes one (`battles`) and lends it its tree and its overlays
## through `host`.

## The shell these stand in.
var host: GameShell
## The decision over the map (a test hands its double before the overlays are made).
var encounter: BattleEncounterPanel
## The parley's window (BATTLE_PARLEY.md §6): the champion's choice, then its result.
var parley: BattleParleyPanel
## The stand-off's choice of tactics.
var tactics: BattleTacticsPanel
var panel: BattlePanel
## The order for the crown's whole side, at the map's right edge.
var orders: BattleOrderPanel
## The battles' slips at the map's top edge.
var strip: BattleStrip
## Made on first use, as are the reports' panel and the record.
var prisoner_panel: PrisonerPanel
var report_panel: BattleReportPanel
var dossier: Control
## Counts the kernel's revisions seen, so the map takes a new battle snapshot only on a change.
var view_revision := 0
## The token of the decision whose deployment the player is looking at, its notice put away: "" none.
var __reviewed := ""
## The battle whose orders stand open: -1 none. A decision covers them until it is answered.
var __ordering := -1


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


## The parley's window, made over the encounter's place.
func make_parley() -> void:
	parley = host.new_overlay("res://scenes/panels/battle_parley_panel.tscn", "BattleParleyPanel")
	parley.decision_selected.connect(__on_parley_selected)
	parley.to_battle.connect(__on_parley_read)
	parley.go_on.connect(__on_parley_read)
	# the result holds the clock while it stands; however it closes, the hold goes with it
	parley.visibility_changed.connect(func() -> void:
		if not parley.visible:
			host.session.clock.release("parley_result"))
	host.place_overlay(parley, func(new_state: GameShell.State) -> void: if new_state == GameShell.State.MENU: parley.hide())


## The choice of tactics, made after the parley's window.
func make_tactics() -> void:
	tactics = host.new_overlay("res://scenes/panels/battle_tactics_panel.tscn", "BattleTacticsPanel")
	tactics.decision_selected.connect(__on_tactics_selected)
	tactics.weighed.connect(__on_tactics_weighed)
	host.place_overlay(tactics, func(new_state: GameShell.State) -> void: if new_state == GameShell.State.MENU: tactics.hide())


## The battle's questions and its orders, made with the last overlays: a question opens by itself,
## the orders from the map.
func make_panel() -> void:
	panel = host.new_overlay("res://scenes/panels/battle_panel.tscn")
	host.add_child(panel)
	host.set_switch_rule(panel, __panel_on_switch)
	panel.decision_selected.connect(__on_decision_selected)
	orders = host.new_overlay("res://scenes/panels/battle_order_panel.tscn")
	host.place_overlay(orders, func(_s: GameShell.State) -> void: __end_orders())
	orders.order_requested.connect(on_order)
	orders.closed.connect(__end_orders)
	host.session.battle_view_requested.connect(open_for)
	host.session.on(&"revision", refresh_panel)


## The battles' slips over the map of whichever screen shows.
func make_strip() -> void:
	strip = host.new_overlay("res://scenes/hud/battle_strip.tscn", "BattleStrip", true)
	strip.battle_chosen.connect(__look_at)
	strip.notice_requested.connect(__end_review)
	host.place_overlay(strip, func(new_state: GameShell.State) -> void:
		strip.visible = new_state != GameShell.State.MENU
		__fit_encounter())


## The battles the crown knows, whenever the map takes a new snapshot of them (ShellDay).
func show_fields(fields: Array[BattleMapView.Site]) -> void:
	if strip != null:
		strip.show_fields(fields)
		__fit_encounter()


## Turns the camera to a battle; the orders, when they stand open, turn to it too.
func __look_at(battle_id: int) -> void:
	if __ordering >= 0:
		__ordering = battle_id
		__show_orders()
	var screen := host.reign_screen()
	if screen != null and screen.map3d_view() != null:
		screen.map3d_view().look_at_battle(battle_id)


## The encounter, the parley, the tactics, the slips and the orders stand over the active map: fitted to its bounds.
func __fit_encounter() -> void:
	if encounter == null or host.reign_screen() == null:
		return
	var map: Control = host.reign_screen().map_panel()
	if not map.item_rect_changed.is_connected(__fit_encounter):
		map.item_rect_changed.connect(__fit_encounter)
	if encounter.visible:
		encounter.center_on(map.get_global_rect())
	if parley != null and parley.visible:
		parley.fit_to(map.get_global_rect())
	if tactics != null and tactics.visible:
		tactics.fit_to(map.get_global_rect())
	if strip != null:
		strip.place_over(map.get_global_rect())
	if orders != null and orders.visible:
		orders.place_over(map.get_global_rect())


## "Review deployment": the notice is put away and the camera frames both lines. The decision still
## waits, so the clock stays held; the strip's button brings the notice back.
func __on_deployment() -> void:
	var decision: Dictionary = host.session.kernel.query(&"pending_decision")
	if decision.is_empty():
		return
	__reviewed = String(decision["token"])
	encounter.hide()
	strip.review(true)
	__look_at(int(decision["battle_id"]))


func __end_review() -> void:
	__reviewed = ""
	strip.review(false)
	refresh_encounter()


func show_decision(pending: Dictionary) -> void:
	if host.state == GameShell.State.MENU or encounter == null or host.session.kernel.state == null:
		return
	# the session hands the raw pending decision; each window words what it shows
	var decision := BattlePresentation.decision(host.session.kernel.data, host.session.kernel.state, pending)
	var view := __battle_view()
	if orders != null:
		orders.hide()
	if decision.kind != BattleTacticChoice.KIND:
		tactics.hide()
	if decision is DecisionView.Tactics:
		encounter.hide()
		panel.hide()
		parley.hide()
		__open_tactics(decision)
	elif decision is DecisionView.Called:
		encounter.hide()
		panel.hide()
		__open_parley(decision)
	elif decision is DecisionView.Event:
		encounter.hide()
		parley.hide()
		panel.show_view(view)
	elif view.field_of(decision.battle_id) != null:
		panel.hide()
		parley.hide()
		encounter.open(host.session.kernel.data, host.session.kernel.state, decision)
		__fit_encounter()
	host.raise_overlays()


func __battle_view() -> BattleView:
	return host.session.kernel.query(&"battle_view")


## A new parley turns the camera to the field between the lines (the player may move it
## after: showing the same parley again, or its next step, leaves the camera
## where he put it).
func __open_parley(decision: DecisionView.Called) -> void:
	if __parley_of(parley.token()) != __parley_of(decision.token):
		__look_at_field(decision.place_pack, "map3d_parley_camera_m")
	parley.show_parley(decision)
	__fit_encounter()


## The parley a step's token belongs to: the token without the step's name.
static func __parley_of(token: String) -> String:
	return token.trim_suffix(":" + BattleEnvoys.STEP).trim_suffix(":" + BattleKingsRite.STEP)


## A new choice of tactics turns the camera as a new parley does, with the field beside the panel.
func __open_tactics(decision: DecisionView.Tactics) -> void:
	var is_new := tactics.token() != decision.token
	tactics.show_choice(decision)
	__fit_encounter()
	if is_new:
		__look_at_field(decision.place_pack, "map3d_tactics_camera_m", Vector2(tactics.aside(), 0))


func __look_at_field(place_pack: Vector2, distance_key: String, aside := Vector2.ZERO) -> void:
	var view := __map3d()
	if view != null:
		view.look_at_pack(place_pack, host.session.kernel.data.bal(distance_key), aside)


func __map3d() -> Map3DView:
	var screen := host.reign_screen()
	return screen.map3d_view() if screen != null else null


func __on_tactics_weighed(weighed: Dictionary, pointed: Dictionary) -> void:
	var view := __map3d()
	if view != null:
		view.weigh_tactics(weighed, pointed)


## "To battle": an accepted answer closes the window and the clock runs on at the speed the player
## had; a refused one says why.
func __on_tactics_selected(token: String, choice: String) -> void:
	var result := await __on_decision_selected(token, choice)
	if result.status == DecisionReply.INVALID:
		tactics.show_status(Words.text(host.session.kernel.data, host.session.kernel.state, result.error))
	elif result.is_ok():
		tactics.hide()
		host.session.clock.set_speed(host.session.clock.resume_speed)


## The parley answered: an accepted answer (or one already given) keeps the window, shows
## how the envoys' talk, the duel or the rite ended and holds the clock until it is read; the envoys sent
## back with no terms bring the champions at once, and a step passed over the next; a refused answer says why.
func __on_parley_selected(token: String, choice: String) -> void:
	var battle_id := parley.battle_id()
	var result := await __on_decision_selected(token, choice)
	if result.status == DecisionReply.INVALID:
		parley.show_status(Words.text(host.session.kernel.data, host.session.kernel.state, result.error))
		return
	if not result.is_ok():
		return
	var parley_reply := result as BattleParley.Reply
	if parley_reply != null and not parley_reply.talk.is_empty():
		if choice == BattleEnvoys.REFUSE:   # nothing was asked, so there is nothing to read
			__on_parley_read()
			return
		parley.show_talk(parley_reply.talk)
		host.session.clock.hold("parley_result")
		__fit_encounter()
		return
	if parley_reply != null and choice == BattleKingsRite.PASS and parley_reply.duel == null:
		__on_parley_read()   # the king did nothing: there is nothing to read
		return
	if parley_reply != null and not parley_reply.rite.is_empty():
		parley.show_rite(parley_reply.rite)
		host.session.clock.hold("parley_result")
		__fit_encounter()
		return
	var field := __battle_view().field_of(battle_id)
	if field != null:
		if field.duel != null and field.duel.rite_waits and choice == BattleKingsRite.PASS:
			__on_parley_read()   # no champion rode, and the king's own step comes next
			return
		parley.show_result(field.duel)
		host.session.clock.hold("parley_result")
		__fit_encounter()


## The result is read ("Go on", "To battle"): the window closes (letting the result's hold go)
## and the clock runs on at the speed the player had; the parley's next step stops it again.
func __on_parley_read() -> void:
	parley.hide()
	host.session.clock.set_speed(host.session.clock.resume_speed)


func __on_decision_selected(token: String, choice: String) -> DecisionReply:
	var result: DecisionReply = await host.session.ask(&"resolve_battle_decision", [token, choice])
	if not host.session.kernel.query(&"pending_decision").is_empty():
		show_decision(host.session.kernel.query(&"pending_decision"))
		if result.status == DecisionReply.INVALID and panel.visible: panel.show_refusal(result.error)
	else:
		encounter.hide()
		panel.hide()
	return result


## The orders for the side the regiment `code` fights on.
func open_for(code: String) -> void:
	for field in __battle_view().battles:
		for unit in field.units:
			if unit.code == code:
				__ordering = field.id
				__show_orders()
				return


## The orders as they stand: away while a decision waits, shut when their battle is over.
func __show_orders() -> void:
	var view := __battle_view()
	if view.decision != null:
		orders.hide()
		return
	var field := view.field_of(__ordering)
	if field == null:
		__end_orders()
		return
	orders.show_battle(field)
	host.raise_overlays()
	__fit_encounter()


func __end_orders() -> void:
	__ordering = -1
	orders.hide()


func refresh_panel() -> void:
	view_revision += 1
	if host.session.kernel.state != null:
		if prisoner_panel != null and prisoner_panel.visible:
			prisoner_panel.show_view(__battle_view().prisoners)
		if report_panel != null and report_panel.visible:
			report_panel.show_view(host.session.kernel.query(&"battle_view"), report_panel.battle_id())
	if panel != null and panel.visible and host.session.kernel.state != null:
		panel.show_view(host.session.kernel.query(&"battle_view"))
	if __ordering >= 0 and host.session.kernel.state != null:
		__show_orders()


func open_prisoners() -> void:
	if prisoner_panel == null:
		prisoner_panel = host.new_overlay("res://scenes/panels/prisoner_panel.tscn")
		host.add_child(prisoner_panel)
		host.set_switch_rule(prisoner_panel, func(_s: GameShell.State) -> void: prisoner_panel.hide())
		prisoner_panel.action_requested.connect(__on_prisoner_action)
		prisoner_panel.character_selected.connect(open_character_record)
	prisoner_panel.show_view(__battle_view().prisoners)
	host.raise_overlays()


## Every battle's result the king has had, the last one open.
func open_reports() -> void:
	__make_report_panel()
	report_panel.show_view(host.session.kernel.query(&"battle_view"))
	host.raise_overlays()


## The result of battle `battle_id`, from its letter.
func open_result(battle_id: int) -> void:
	__make_report_panel()
	report_panel.show_view(host.session.kernel.query(&"battle_view"), battle_id)
	host.raise_overlays()


## The result of a battle the king attended, as the day that ended it closes: the clock is held
## while it stands, and closing it sends its letter to the MISSIVE tab (ShellReports).
func open_result_of_the_day(battle_id: int) -> void:
	open_result(battle_id)
	host.session.clock.hold("battle_result")


## Whether a result opened by the day stands.
func result_of_the_day_stands() -> bool:
	return report_panel != null and report_panel.visible and host.session.clock.is_holding("battle_result")


func __make_report_panel() -> void:
	if report_panel != null:
		return
	report_panel = host.new_overlay("res://scenes/panels/battle_report_panel.tscn")
	host.add_child(report_panel)
	# as a spy's report, a result opened by the day stays over the event that same day may bring
	host.set_switch_rule(report_panel, func(new_state: GameShell.State) -> void:
		if new_state == GameShell.State.MENU or not result_of_the_day_stands():
			report_panel.hide())
	report_panel.closed.connect(func(from: Rect2) -> void:
		if host.session.clock.is_holding("battle_result"):
			host.session.clock.release("battle_result")
			host.reports.on_sealed(from))
	report_panel.visibility_changed.connect(func() -> void:
		if not report_panel.visible:
			host.session.clock.release("battle_result"))


func open_character_record(id: String) -> void:
	if dossier == null:
		dossier = host.new_overlay("res://scenes/panels/character_dossier.tscn")
		host.add_child(dossier)
		host.set_switch_rule(dossier, func(_s: GameShell.State) -> void: dossier.hide())
	dossier.show_character(id)
	host.raise_overlays()


func __on_prisoner_action(code: String, params: Dictionary) -> void:
	var outcome: OrderOutcome = await host.session.ask(&"try_execute", [ActionRequest.make(code, params)])
	prisoner_panel.show_view(__battle_view().prisoners)
	prisoner_panel.show_result(outcome)


func on_order(code: String, id: int, kind: String) -> void:
	var request_id := "battle-ui:%d:%d:%s" % [id, host.session.kernel.state.next_courier_id + 1, kind]
	var outcome: OrderOutcome = await host.session.ask(&"try_execute", [ActionRequest.make("BATTLE_ORDER", {"regiment": code, "battle_id": id, "kind": kind, "request_id": request_id})])
	refresh_panel()
	orders.show_result(outcome)
	__fit_encounter()


## The kernel's `decision` event: the clock has already stopped for it (the session
## holds it, and a hold forgets the banked time); the encounter is redrawn.
func on_decision_changed(_decision: Dictionary) -> void:
	refresh_encounter()


func refresh_encounter() -> void:
	if encounter == null:
		return
	var decision: Dictionary = host.session.kernel.query(&"pending_decision")
	if strip != null and String(decision.get("token", "")) != __reviewed:
		__reviewed = ""
		strip.review(false)
	if host.state == GameShell.State.MENU or decision.is_empty() \
			or (host.war_room_screen() != null and host.war_room_screen().visible) \
			or String(decision["token"]) == __reviewed:
		encounter.hide()
		if not decision.is_empty() and parley != null:
			parley.hide()
		if tactics != null:
			tactics.hide()
		return
	show_decision(decision)


## A battle's question stays over a switch while a decision is pending.
func __panel_on_switch(_s: GameShell.State) -> void:
	if __battle_view().decision == null:
		panel.hide()


## The encounter closes with the old screen and reopens over the new one
## (not the title) while a decision is still pending.
func __encounter_on_switch(new_state: GameShell.State) -> void:
	encounter.hide()
	__reviewed = ""
	if strip != null:
		strip.review(false)
	if new_state != GameShell.State.MENU and not host.session.kernel.query(&"pending_decision").is_empty():
		show_decision(host.session.kernel.query(&"pending_decision"))
