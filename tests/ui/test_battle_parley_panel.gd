extends "res://tests/ui/battle_window_test.gd"
## The parley's window through a real GameRoot (docs/design/BATTLE_PARLEY.md §6): the day
## stops once the lines stand, the window opens in the lower third of the map without
## dimming it and turns the camera to the field, a champion's button answers it, the
## result stays up with the clock stopped, and "Go on" runs the clock on to the king's rite, whose
## result ends in "To battle".
const Rows := preload("res://tests/view_rows.gd")


func _first_champion(parley: BattleParleyPanel) -> Button:
	if parley == null:
		return null
	for button: Node in parley.find_children("champion_*", "Button", true, false):
		return button as Button
	return null


func test_parley_opens_in_the_lower_third_without_dimming() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	assert_true(parley != null and parley.visible, "the parley opens once the lines stand")
	if parley == null or not parley.visible:
		return
	assert_eq(_pending().kind, "parley")
	await wait_process_frames(1)
	var window := (parley.get_node("Window") as Control).get_global_rect()
	var map := (root.current_screen.map_panel() as Control).get_global_rect()
	assert_gte(window.position.y, map.position.y + map.size.y * 2.0 / 3.0 - 0.5, "the window stands in the map's lower third")
	assert_lte(window.end.y, map.end.y)
	assert_gte(window.position.x, map.position.x)
	assert_lte(window.end.x, map.end.x)
	assert_eq(parley.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the field takes the clicks around it")
	assert_null(parley.get_node_or_null("Dim"), "the map is not dimmed")
	assert_false((root.get_node("BattleEncounterPanel") as Control).visible)
	var champion := _first_champion(parley)
	assert_not_null(champion, "a champion of the crown may ride")
	if champion != null:
		champion.mouse_entered.emit()
		var detail := String((parley.find_child("Detail", true, false) as Label).text)
		assert_false(detail.contains("{"), "his odds and worst fate are filled in: " + detail)
		# his price, as the kernel's view carries it, worded before the choice
		for option in (_pending() as DecisionView.Parley).options:
			if "champion_" + option.choice.trim_prefix("champion:") == String(champion.name):
				for price: Variant in option.price:
					assert_string_contains(detail, Words.text(session.kernel.data, session.kernel.state, price), "his price is shown")


func test_choosing_a_champion_shows_the_result_and_holds_the_clock() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return
	var battle_id := _pending().battle_id
	button.pressed.emit()
	var go_on: Button = parley.find_child("GoOn", true, false)
	await wait_until(func() -> bool: return go_on.visible, 3.0)
	assert_true(parley.visible, "the window stays for the result")
	assert_true(go_on.visible)
	var duel := (session.kernel.query(&"battle_view") as BattleView).field_of(battle_id).duel
	assert_ne(duel.winner, "", "the fixture's champions fight")
	if duel.winner == "":
		return
	var winner := duel.crown if duel.winner == duel.crown_side else duel.enemy
	var text := String((parley.find_child("Call", true, false) as Label).text)
	assert_string_contains(text, Words.text(session.kernel.data, session.kernel.state, winner.name), "the result names the winner")
	assert_string_contains(text, tr("battle.duel.fate." + duel.fate), "and the loser's fate")
	assert_eq(session.clock.speed, 0, "the clock waits on the result")
	# whatever befalls the loser is told: a harm by its effect, a fall that harms nobody all the same
	var loser := duel.enemy if winner == duel.crown else duel.crown
	for fate: String in ["unhorsed", "wounded", "captured", "killed"]:
		duel.fate = fate
		duel.effects.clear()
		if fate != "unhorsed":
			duel.effects.append(BattleView.Moved.of({"kind": fate, "who": loser.id, "delta": -1,
				"reason": Msg.make("battle.reason.duel_fate", {"character": loser.id, "fate": fate})}))
		parley.show_result(duel)
		assert_string_contains(String((parley.find_child("Call", true, false) as Label).text),
			tr("battle.duel.fate." + fate), "the loser's fate: " + fate)


func test_the_result_read_resumes_at_the_remembered_speed() -> void:
	var root: GameRoot = await _to_parley(4)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return
	assert_eq(session.clock.speed, 0, "the parley stopped the clock")
	button.pressed.emit()
	var go_on: Button = parley.find_child("GoOn", true, false)
	await wait_until(func() -> bool: return go_on.visible, 3.0)
	assert_eq(session.clock.speed, 0)
	go_on.pressed.emit()
	assert_false(parley.visible, "Go on closes the window")
	assert_eq(session.clock.speed, 4, "and runs the clock on at the speed it had")


func test_opening_frames_the_field() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	assert_true(parley != null and parley.visible)
	if parley == null or not parley.visible:
		return
	var view: Map3DView = root.current_screen.map3d_view()
	assert_true(view.is_loaded(), "the fixture world loads")
	var want := Map3DGeometry.pack_to_world(WORLD, (_pending() as DecisionView.Called).place_pack)
	assert_almost_eq(view.context().cam.target, want, Vector2(1.0, 1.0), "the camera looks at the field between the lines")
	assert_almost_eq(view.context().cam.distance, session.kernel.data.bal("map3d_parley_camera_m"), 1.0, "from the parley's distance")


## The window after its first champion's button was pressed and the result came back.
func _to_result(speed: int) -> GameRoot:
	var root: GameRoot = await _to_parley(speed)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return root
	button.pressed.emit()
	var go_on: Button = parley.find_child("GoOn", true, false)
	await wait_until(func() -> bool: return go_on.visible, 3.0)
	return root


## Space pressed as the player presses it.
func _space() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	get_viewport().push_input(key)
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	get_viewport().push_input(up)


func test_an_answer_the_kernel_refuses_says_why() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return
	# the champion's unit loses its commander while the choice waits
	var code := String(Play.land_regiments(session.kernel.data, 400)[0])
	session.fixture(func(s: GameState) -> void: UnitRoster.edit_of(s, code).vacate(Msg.make("test")))
	button.pressed.emit()
	var status: Label = parley.find_child("Status", true, false)
	await wait_until(func() -> bool: return status.text != "", 3.0)
	assert_eq(status.text, tr("battle.duel.champion_gone"), "the window says why the answer was refused")
	assert_true(parley.visible, "and the choice still waits")
	assert_false((parley.find_child("ToBattle", true, false) as Button).visible)


func test_the_result_holds_the_clock_until_it_is_read() -> void:
	var root: GameRoot = await _to_result(2)
	var parley := _parley(root)
	assert_true(session.clock.is_holding("parley_result"), "the result holds the clock")
	_space()
	await wait_process_frames(2)
	assert_eq(session.clock.speed, 0, "Space does not run the day under the window")
	(parley.find_child("GoOn", true, false) as Button).pressed.emit()
	assert_false(session.clock.is_holding("parley_result"), "Go on lets the hold go")
	assert_eq(session.clock.speed, 2)


func test_the_war_room_closes_the_result() -> void:
	var root: GameRoot = await _to_result(1)
	var parley := _parley(root)
	assert_true(parley.visible)
	root.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	assert_true(root.war_room_screen().visible, "the room opens")
	assert_false(parley.visible, "the result does not stand over the room")
	assert_false(session.clock.is_holding("parley_result"), "and its hold goes with it")


func test_showing_the_same_parley_again_leaves_the_camera_where_the_player_put_it() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	var view: Map3DView = root.current_screen.map3d_view()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	view._gui_input(wheel)
	var moved := view.context().cam.distance
	assert_ne(moved, session.kernel.data.bal("map3d_parley_camera_m"), "the player zoomed")
	root.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	assert_false(parley.visible, "the waiting choice steps aside for the room")
	(root.war_room_screen().get_node("%Close") as Button).pressed.emit()
	await wait_process_frames(3)
	assert_true(parley.visible, "the waiting choice opens again as the room closes")
	assert_almost_eq(view.context().cam.distance, moved, 1.0, "the camera stays where the player put it")


## The refusal and the passed parley each have their line (the kernel's duel view as the
## window gets it, worded).
func test_a_refusal_and_a_passed_parley_each_have_their_line() -> void:
	var panel: BattleParleyPanel = load("res://scenes/panels/battle_parley_panel.tscn").instantiate()
	add_child_autofree(panel)
	var ids: Array = session.kernel.state.characters.keys()
	ids.sort()
	var crown := BattlePresentation.man_view(session.kernel.data, session.kernel.state, String(ids[0]))
	var enemy := BattlePresentation.man_view(session.kernel.data, session.kernel.state, String(ids[1]))
	var code := String(Play.land_regiments(session.kernel.data, 400)[0])
	var reason := Words.text(session.kernel.data, session.kernel.state, Msg.make("battle.reason.duel_refused", {"character": enemy.id}))
	panel.show_result(_duel({"crown_side": "def", "called_by": "att", "refused_by": "def",
		"enemy": enemy}, [{"kind": "morale", "who": code, "delta": -5, "reason": reason}]))
	var call: Label = panel.find_child("Call", true, false)
	assert_string_contains(call.text, Words.text(session.kernel.data, session.kernel.state, enemy.name), "the refusal names the caller")
	assert_string_contains(call.text, reason, "and its price, with its reason")
	assert_string_contains(call.text, "−5")
	panel.show_result(_duel({"crown_side": "def", "crown": crown}))
	assert_eq(call.text, tr("ui.battle.parley.no_duel"), "a passed parley sends the lines on")


## Every answer stands in sight in both languages, without scrolling: a champion or six, and the one
## that sends nobody with its price; the champion pointed at is told over them, and no button moves
## for it.
func test_every_answer_to_a_challenge_is_in_sight() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		var asked := _pending() as DecisionView.Parley
		var men := asked.options.filter(func(o: DecisionView.Champion) -> bool: return o.man != null)
		while men.size() < 6:
			var more := DecisionView.Champion.new()
			more.choice = "champion:more_%d" % men.size()
			more.man = men[0].man
			more.odds_word = men[0].odds_word
			more.worst = men[0].worst
			more.price = men[0].price
			men.append(more)
			asked.options.append(more)
		var nobody := asked.options.filter(func(o: DecisionView.Champion) -> bool: return o.man == null)
		assert_eq(nobody.size(), 1)
		nobody[0].choice = "refuse"
		nobody[0].price = [Msg.make("battle.reason.duel_won", {"character": men[0].man.id})]
		parley.show_parley(asked)
		await wait_process_frames(3)
		var window := (parley.get_node("Window") as Control).get_global_rect()
		var scroll := (parley.find_child("Scroll", true, false) as Control).get_global_rect()
		var refuse: Button = parley.find_child("refuse", true, false)
		assert_true(refuse.is_visible_in_tree() and window.encloses(refuse.get_global_rect()), locale + ": the refusal")
		assert_ne((parley.find_child("Price", true, false) as Label).text, "", "with its price")
		var buttons := parley.find_children("champion_*", "Button", true, false)
		assert_eq(buttons.size(), 6)
		for button: Button in buttons:
			assert_true(scroll.encloses(button.get_global_rect()), "%s: %s" % [locale, button.text])
		var detail: Label = parley.find_child("Detail", true, false)
		var last := buttons[-1] as Button
		var stood := last.get_global_rect()
		var called := detail.text
		last.mouse_entered.emit()
		await wait_process_frames(2)
		assert_ne(detail.text, called, "he is told of")
		assert_true(scroll.encloses(detail.get_global_rect()), locale + ": what is told of him")
		assert_eq(last.get_global_rect(), stood)
		last.mouse_exited.emit()
		assert_eq(detail.text, called)


## Regiments whose morale moved alike share a line; a man's own line stays his.
func test_a_duels_morale_is_told_once_a_side() -> void:
	var root: GameRoot = await _to_result(1)
	var parley := _parley(root)
	var codes: Array = Play.land_regiments(session.kernel.data, 400).slice(0, 3)
	var won := Msg.make("battle.reason.duel_won", {"character": "char_lady_corina"})
	var effects: Array = codes.map(func(code: String) -> Dictionary: return {"kind": "morale", "who": code, "delta": 10.0, "reason": won})
	effects.append({"kind": "prestige", "who": "char_lady_corina", "delta": 8.0, "reason": won})
	parley.show_result(_duel({"crown_side": "att", "winner": ""}, effects))
	var said := (parley.find_child("Call", true, false) as Label).text
	assert_eq(said.count("\n"), 2, said)
	assert_string_contains(said, Words.say(session.kernel.data, session.kernel.state, "ui.battle.parley.effect_morale_many",
		{"n": 3, "delta_signed": 10, "reason": won}))


## The notice of the contact says whose the troops on each side are, and who attacks.
func test_the_contact_names_the_realms_and_who_attacks() -> void:
	var root: GameRoot = await _to_parley(1)
	var d := session.kernel.data
	var battle: Battle = session.kernel.state.battles[0]
	var contact: DecisionView.Encounter = Rows.fill(DecisionView.Encounter.new(),
		{"token": "1:encounter:1", "kind": "encounter", "battle_id": battle.id})
	var notice := root.battles.encounter
	var foe := MarketSystem.label_of(d, d.resolve_realm("raider_realm"))
	for ours_attack: bool in [true, false]:
		var turned := battle.clone() as Battle
		if session.kernel.state.regiments.has(battle.att.units[0]) != ours_attack:
			turned.att.units.assign(battle.def.units)
			turned.def.units.assign(battle.att.units)
		session.fixture(func(st: GameState) -> void: st.battles.assign([turned]))
		notice.open(session.kernel.data, session.kernel.state, contact)
		assert_string_contains((notice.find_child("OwnHeading", true, false) as Label).text, MarketSystem.label_of(d, d.resolve_realm("player_realm")))
		assert_string_contains((notice.find_child("EnemyHeading", true, false) as Label).text, foe)
		assert_eq((notice.find_child("Notice", true, false) as Label).text, Words.say(d, session.kernel.state,
			"ui.battle.contact_we_attack" if ours_attack else "ui.battle.contact_they_attack", {"items": [foe]}))


## The usual result (the fight's line, the fate, two morale and two prestige lines) stands in the
## lower third with every line in view; the fate is told once, by its ledger line.
func test_the_usual_result_fits_the_lower_third_in_chinese() -> void:
	await _usual_result_fits("zh")


func test_the_usual_result_fits_the_lower_third_in_english() -> void:
	await _usual_result_fits("en")


func _usual_result_fits(locale: String) -> void:
	TranslationServer.set_locale(locale)
	var root: GameRoot = await _to_result(1)
	var parley := _parley(root)
	if parley == null:
		return
	var d := session.kernel.data
	var s := session.kernel.state
	var code := String(Play.land_regiments(d, 400)[0])
	var crown := BattlePresentation.man_view(d, s, "char_lady_corina")
	var enemy := BattlePresentation.man_view(d, s, "char_lord_malvern")
	var won := Msg.make("battle.reason.duel_won", {"character": crown.id})
	var lost := Msg.make("battle.reason.duel_lost", {"character": enemy.id})
	var effects: Array = [
		{"kind": "wounded", "who": enemy.id, "delta": -1, "reason": Msg.make("battle.reason.duel_fate", {"character": enemy.id, "fate": "wounded"})},
		{"kind": "morale", "who": code, "delta": 5.0, "reason": won}, {"kind": "morale", "who": code, "delta": -5.0, "reason": lost},
		{"kind": "prestige", "who": crown.id, "delta": 3.0, "reason": won}, {"kind": "prestige", "who": enemy.id, "delta": -3.0, "reason": lost}]
	parley.show_result(_duel({"crown_side": "att", "winner": "att", "fate": "wounded", "crown": crown, "enemy": enemy}, effects))
	await wait_process_frames(3)
	var scroll := parley.find_child("Scroll", true, false) as ScrollContainer
	var call := parley.find_child("Call", true, false) as Label
	assert_gte(call.get_line_count(), 6, "the fight's line, the fate, two morale and two prestige lines")
	assert_eq(call.text.count(tr("battle.duel.fate.wounded")), 1, "the fate is told once")
	assert_lte(scroll.get_v_scroll_bar().max_value, scroll.get_v_scroll_bar().page + 0.5, "nothing is left to scroll to")
	assert_lte(call.get_global_rect().end.y, scroll.get_global_rect().end.y + 0.5, "the last line is inside the visible rect")
	var window := (parley.get_node("Window") as Control).get_global_rect()
	var map := (root.current_screen.map_panel() as Control).get_global_rect()
	assert_lte(window.size.y, map.size.y / 3.0 + 0.5, "the window is no taller than a third of the map")
	assert_gte(window.position.y, map.position.y + map.size.y * 2.0 / 3.0 - 0.5, "and stands in the lower third")
	var to_battle := parley.find_child("ToBattle", true, false) as Control
	assert_true(to_battle.visible and window.encloses(to_battle.get_global_rect()), "To battle stays inside the window")


## The settings open over a battle's windows too: a language chosen there leaves each window
## as if it had been opened in that language, not with its scene's stand-in lines or in the
## language it was opened in.
func test_an_open_battle_window_follows_a_change_of_language() -> void:
	TranslationServer.set_locale("en")
	var root: GameRoot = await _to_parley(1)
	var battles := root.battles
	var pending: Dictionary = session.kernel.query(&"pending_decision")
	var parley := _parley(root)
	assert_true(parley.visible, "the parley stands")
	await _follows(parley, func() -> void: battles.show_decision(pending))
	_first_champion(parley).pressed.emit()
	var go_on: Button = parley.find_child("GoOn", true, false)
	await wait_until(func() -> bool: return go_on.visible, 3.0)
	var battle := (session.kernel.query(&"battle_view") as BattleView).battles[0]
	await _follows(parley, func() -> void: parley.show_result(battle.duel))
	assert_true(go_on.visible, "the result stays the result")
	parley.hide()
	var contact: DecisionView.Encounter = Rows.fill(DecisionView.Encounter.new(),
		{"token": "1:encounter:1", "kind": "encounter", "battle_id": battle.id})
	await _follows(battles.encounter, func() -> void:
		battles.encounter.open(session.kernel.data, session.kernel.state, contact))
	battles.encounter.hide()
	await _follows(battles.orders, func() -> void: battles.orders.show_battle(battle))
	battles.orders.hide()
	battles.open_prisoners()
	var held: PrisonerView = Rows.fill(PrisonerView.new(), {"player_realm": "home",
		"current_count": 60, "historical_captured": 100, "batches": [_batch()]})
	await _follows(battles.prisoner_panel, func() -> void: battles.prisoner_panel.show_view(held))
	battles.prisoner_panel.hide()
	battles.open_reports()
	var result := BattleView.Result.new()
	result.told = KingReport.Told.new()
	result.told.battle_id = 7
	result.told.place = Msg.make("letter.the_field")
	result.told.duration_days = 3
	var reported: BattleView = Rows.fill(BattleView.new(), {"detailed_reports": [result]})
	await _follows(battles.report_panel, func() -> void: battles.report_panel.show_view(reported))


static func _batch() -> KingReport.CustodyReading:
	var out := KingReport.CustodyReading.new()
	out.read({"id": "batch", "holder_label": "H", "holder_realm": "home", "origin_realm": "away", "count": 60,
		"wounded_count": 20, "current_verified": true})
	return out


## A duel's view as the panel is handed it, with what it moved.
static func _duel(row: Dictionary, effects: Array = []) -> BattleView.Duel:
	var duel: BattleView.Duel = Rows.fill(BattleView.Duel.new(), row)
	duel.effects.assign(effects.map(BattleView.Moved.of))
	return duel


## Opens `window` in English, switches to Chinese, and compares it with one opened in Chinese.
func _follows(window: Control, open: Callable) -> void:
	TranslationServer.set_locale("en")
	open.call()
	var english := _texts(window)
	TranslationServer.set_locale("zh")
	await wait_process_frames(1)
	var switched := _texts(window)
	open.call()
	assert_ne(switched, english, "%s changes its language" % window.name)
	assert_eq(switched, _texts(window), "%s reads as if opened in it" % window.name)


## Every text standing in `window`, a menu's entries with it.
func _texts(window: Control) -> Array:
	var out: Array = []
	for n: Node in window.find_children("*", "Control", true, false):
		if n.is_queued_for_deletion() or not (n as Control).is_visible_in_tree():
			continue
		if n is OptionButton:
			for i: int in (n as OptionButton).item_count:
				out.append((n as OptionButton).get_item_text(i))
		elif "text" in n:
			out.append(str(n.get("text")))
	return out


## The fixture's enemy given a host of its own (`role`), so envoys ride before the champions; it opens
## with no terms and takes (`takes`) or refuses what the king offers.
func _with_envoys(role: String, takes: bool) -> void:
	var repo := session.kernel.data
	repo.balance["envoys_open_truce"] = 9999
	repo.balance["envoys_open_defiance"] = 9999
	repo.balance["envoys_take_truce"] = -9999 if takes else 9999
	var host := Play.host(repo, role)
	session.fixture(func(s: GameState) -> void:
		for code: String in s.foes:
			Regiment.edit_of(s, code).host = host
		s.ai_hosts[host] = HostMind.from_dict({"mode": HostMind.MODE_ADVANCE, "target_kind": "", "target_id": "", "think_day": 0, "plunder": 0}))


## Presses the envoys' answer `choice` and waits for the talk's result; the "Go on" button.
func _tell_envoys(parley: BattleParleyPanel, choice: String) -> Button:
	var answer := parley.find_child(choice.replace(":", "_"), true, false) as Button
	assert_not_null(answer, "the king may answer " + choice)
	var go_on: Button = parley.find_child("GoOn", true, false)
	if answer != null:
		answer.pressed.emit()
		await wait_until(func() -> bool: return go_on.visible, 3.0)
	return go_on


func test_the_envoys_part_and_the_champions_step_follows() -> void:
	_with_envoys(RaidHost.ROLE_MAIN, false)
	var root: GameRoot = await _to_parley(2)
	var parley := _parley(root)
	assert_null(_first_champion(parley), "the envoys come before the champions")
	var go_on := await _tell_envoys(parley, "offer:truce")
	assert_true(go_on.visible)
	assert_true(session.clock.is_holding("parley_result"), "the clock waits until the answer is read")
	assert_false((parley.find_child("ToBattle", true, false) as Button).visible)
	go_on.pressed.emit()
	assert_eq(session.clock.speed, 2, "the clock runs on")
	for i: int in 4:
		if parley.visible:
			break
		root._process(8.0)
	assert_true(parley.visible, "and stops on the champions")
	assert_not_null(_first_champion(parley))
	assert_false(go_on.visible)


func test_no_terms_go_to_the_champions_in_one_click() -> void:
	_with_envoys(RaidHost.ROLE_MAIN, false)
	var root: GameRoot = await _to_parley(2)
	var parley := _parley(root)
	assert_true((parley.find_child("Customs", true, false) as Label).visible, "the customs both sides keep are shown")
	(parley.find_child("refuse", true, false) as Button).pressed.emit()
	await wait_until(func() -> bool: return session.clock.speed == 2, 3.0)
	for i: int in 4:
		if _first_champion(parley) != null:
			break
		root._process(8.0)
	assert_true(parley.visible)
	assert_not_null(_first_champion(parley), "the champions' step, with nothing between")


func test_an_agreed_truce_is_told_though_the_battle_is_gone() -> void:
	_with_envoys(RaidHost.ROLE_MAIN, true)
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	var go_on := await _tell_envoys(parley, "offer:truce")
	assert_eq(session.kernel.query(&"battle_view")["battles"], [], "there is no battle left to ask")
	assert_true(parley.visible, "the result stays")
	var call: Label = parley.find_child("Call", true, false)
	assert_string_contains(call.text, "Agreed.")
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	assert_string_contains(call.text, "谈成了", "and follows a change of language")
	go_on.pressed.emit()
	assert_false(parley.visible)
	assert_eq(session.clock.speed, 1)


## Every line the envoys may say, in the window and in the letter, has its words in both languages.
func test_every_answer_and_every_end_has_its_words() -> void:
	var repo := session.kernel.data
	var s := session.kernel.state
	var enemy := String(s.characters.keys()[0])
	var said: Array = []
	for opened: String in ["pay:100", "truce", "leave", "defiance"]:
		said.append(BattleEnvoysView.opening_words("battle.envoys.opening.", opened, enemy))
		for ended: Array in [["", ""], ["refuse", ""], ["offer:pay:50", ""], ["offer:truce", ""], ["offer:leave", ""],
				["accept", "paid_home"], ["accept", "paid_truce"], ["accept", "truce"], ["offer:leave", "foe_leaves"], ["accept", "crown_leaves"]]:
			var talk := {"crown": enemy, "enemy": enemy, "opening": opened, "choice": ended[0], "agreed": ended[1], "gold": 100, "effects": []}
			said.append(BattleEnvoysView.letter(talk, "the ford"))
			if ended[0] != "":
				said.append_array(BattleEnvoysView.result(repo, s, talk)["said"])
	for end: String in BattleEnvoys.ENDS.values():
		said.append(Msg.make(BattleSystem.ENDS[end]))
		said.append(MissiveLog.letter_words("battle_end_" + end, {"place": "the ford"}))
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		for message: Dictionary in said:
			var text := Words.text(repo, s, message)
			assert_false(text.contains("{") or text.contains(String(message["key"])), "%s: %s: %s" % [locale, message["key"], text])


## The rite's step: the champions passed over, the clock run on until it opens.
func _to_rite(speed: int) -> GameRoot:
	var root: GameRoot = await _to_parley(speed)
	var parley := _parley(root)
	(parley.find_child("pass", true, false) as Button).pressed.emit()
	await wait_until(func() -> bool: return session.clock.speed == speed, 3.0)
	for i: int in 4:
		if parley.visible:
			break
		root._process(8.0)
	assert_eq(_pending().get("step"), "rite", "passed over, the champions leave the king's own step, with nothing between")
	return root


func test_every_rite_is_in_sight_with_its_price() -> void:
	var root: GameRoot = await _to_rite(1)
	var parley := _parley(root)
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		parley.show_parley(_pending() as DecisionView.Called)
		await wait_process_frames(3)
		var window := (parley.get_node("Window") as Control).get_global_rect()
		var scroll := parley.find_child("Scroll", true, false) as ScrollContainer
		for name: String in ["raise", "pray", "banner", "strike"]:
			var button: Button = parley.find_child(name, true, false)
			assert_true(button != null and scroll.get_global_rect().encloses(button.get_global_rect()), "%s: %s" % [locale, name])
		assert_true(window.encloses((parley.find_child("pass", true, false) as Control).get_global_rect()), locale + ": nothing at all")
		assert_lte(scroll.get_v_scroll_bar().max_value, scroll.get_v_scroll_bar().page + 0.5, locale + ": every price without scrolling")
		for option in (_pending() as DecisionView.Rite).options:
			if option.man == null:
				for line: Variant in option.gains + option.price:
					assert_true(_texts(parley).any(func(t: String) -> bool: return t.contains(Words.text(session.kernel.data, session.kernel.state, line))),
						"%s: %s says what it gives and costs" % [locale, option.choice])


func test_a_banneret_is_chosen_among_the_men_and_the_last_result_ends_in_battle() -> void:
	var root: GameRoot = await _to_rite(2)
	var parley := _parley(root)
	(parley.find_child("raise", true, false) as Button).pressed.emit()
	var men := parley.find_children("raise_*", "Button", true, false)
	assert_eq(men.size(), 1, "the one man who commands there")
	(parley.find_child("back", true, false) as Button).pressed.emit()
	assert_not_null(parley.find_child("pray", true, false), "back to the rites")
	(parley.find_child("raise", true, false) as Button).pressed.emit()
	var man: Button = parley.find_children("raise_*", "Button", true, false)[0]
	var told := (parley.find_child("Detail", true, false) as Label).text
	assert_string_contains(told, "prestige +", "what it gives stands there before he is pointed at")
	assert_false(told.contains("{"))
	var to_battle: Button = parley.find_child("ToBattle", true, false)
	man.pressed.emit()
	await wait_until(func() -> bool: return to_battle.visible, 3.0)
	assert_true(session.clock.is_holding("parley_result"), "the clock waits until it is read")
	assert_string_contains((parley.find_child("Call", true, false) as Label).text, "banneret")
	assert_string_contains((parley.find_child("Call", true, false) as Label).text, "people: opinion +4 each", "a whole house is counted, not named")
	to_battle.pressed.emit()
	assert_false(parley.visible)
	assert_eq(session.clock.speed, 2, "to battle")


func test_a_few_people_are_named_and_many_are_counted() -> void:
	var root: GameRoot = await _to_rite(1)
	var ids: Array = session.kernel.state.characters.keys().filter(func(id: String) -> bool: return id != "you")
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		for many: int in [2, 5]:
			var effects: Array = ids.slice(0, many).map(func(id: String) -> Dictionary:
				return {"kind": "opinion", "who": id, "delta": 4, "reason": Msg.make("battle.reason.rite_prayed")})
			_parley(root).show_rite({"rite": "pray", "man": "", "effects": effects, "town": "", "place_x_m": 0, "place_y_m": 0})
			var told := (_parley(root).find_child("Call", true, false) as Label).text
			assert_false(told.contains("effect_opinion") or told.contains("{"), "%s: %s" % [locale, told])
			var name := Words.text(session.kernel.data, session.kernel.state, Msg.person(ids[0]))
			assert_eq(told.contains(name), many == 2, "%s: %d" % [locale, many])


func test_a_barred_strike_says_why() -> void:
	session.fixture(func(s: GameState) -> void: DevelopmentSystem.move(session.kernel.data, s,
		session.kernel.data.resolve_realm("player_realm"), "chivalry", 1000, Msg.make("test")))
	var root: GameRoot = await _to_rite(1)
	var parley := _parley(root)
	assert_true((parley.find_child("strike", true, false) as Button).disabled)
	assert_has(_texts(parley), tr("battle.rite.refused.honour_bound"))


func test_doing_nothing_closes_the_window_at_once() -> void:
	var root: GameRoot = await _to_rite(2)
	var parley := _parley(root)
	(parley.find_child("pass", true, false) as Button).pressed.emit()
	await wait_until(func() -> bool: return session.clock.speed == 2, 3.0)
	assert_false(parley.visible)
