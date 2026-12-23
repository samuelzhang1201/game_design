extends SessionTest
## The parley's window through a real GameRoot (docs/design/BATTLE_PARLEY.md §6): the day
## stops once the lines stand, the window opens in the lower third of the map without
## dimming it and turns the camera to the field, a champion's button answers it, the
## result stays up with the clock stopped, and "To battle" runs the clock on.

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")
const RunDir := preload("res://tests/run_dir.gd")

## A world the size of the pack, empty: the map view loads it headless.
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}
var _fixture := RunDir.dir("battle_parley_panel").path_join("world.tscn")
var old_data: DataRepository
var _locale := ""


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	Map3DView.world_override = _fixture


func after_all() -> void:
	Map3DView.world_override = ""
	Map3DWorldCache.clear()


## The stand-off on, the king beside the crown's line (his command radius takes in the
## line it deploys to), so the parley stops for the player.
func before_each() -> void:
	_locale = TranslationServer.get_locale()
	old_data = session.kernel.data
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	repo.balance["king_command_radius_m"] = 10000
	repo.balance["map3d_default"] = 1.0
	repo.balance["time_day_seconds"] = 8.0
	session.use_data(repo)
	session.run(&"restart")
	session.run(&"adopt_state", [Scenario.contact(repo, 10)])
	session.run(&"adopt_state", [session.kernel.state])
	var at := Units.at_m(repo, session.kernel.state, String(Play.land_regiments(repo, 400)[0]))
	session.fixture(func(s: GameState) -> void:
		s.king_state["x_m"] = at.x
		s.king_state["y_m"] = at.y)


func after_each() -> void:
	TranslationServer.set_locale(_locale)
	session.run(&"restart")
	session.use_data(old_data)


## A GameRoot on the court whose clock runs at `speed` until the parley opens: every
## face-off notice is answered with its Continue button, as the player would.
func _to_parley(speed: int) -> GameRoot:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.force_map3d_scene(true)
	root._switch_to(GameShell.State.COURT)
	await wait_process_frames(2)
	session.clock.set_speed(speed)
	var parley := _parley(root)
	var encounter: BattleEncounterPanel = root.get_node("BattleEncounterPanel")
	for i: int in 12:
		if parley == null:
			break
		if parley.visible:
			break
		if encounter.visible:
			(encounter.find_child("Continue", true, false) as Button).pressed.emit()
		root._process(8.0)
	return root


## The shell's parley window; null (and a failed assert) when it has none.
func _parley(root: GameRoot) -> BattleParleyPanel:
	var parley := root.get_node_or_null("BattleParleyPanel") as BattleParleyPanel
	assert_not_null(parley, "the shell makes the parley's window")
	return parley


func _pending() -> Dictionary:
	return BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision"))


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
	assert_eq(String(_pending()["kind"]), "parley")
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
		var detail := String((champion.get_parent().get_child(1) as Label).text)
		assert_false(detail.contains("{"), "his odds and worst fate are filled in: " + detail)
		# his price, as the kernel's view carries it, worded before the choice
		for option: Dictionary in _pending()["options"]:
			if "champion_" + String(option["choice"]).trim_prefix("champion:") == String(champion.name):
				for price: Variant in option.get("price", []):
					assert_string_contains(detail, Words.text(session.kernel.data, session.kernel.state, price), "his price is shown")


func test_choosing_a_champion_shows_the_result_and_holds_the_clock() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return
	var battle_id := int(_pending()["battle_id"])
	button.pressed.emit()
	var to_battle: Button = parley.find_child("ToBattle", true, false)
	await wait_until(func() -> bool: return to_battle.visible, 3.0)
	assert_true(parley.visible, "the window stays for the result")
	assert_true(to_battle.visible)
	var duel: Dictionary = {}
	for battle: Dictionary in session.kernel.query(&"battle_view")["battles"]:
		if int(battle["id"]) == battle_id:
			duel = battle["duel"]
	assert_ne(String(duel.get("winner", "")), "", "the fixture's champions fight")
	if String(duel.get("winner", "")) == "":
		return
	var winner: Dictionary = duel["crown"] if String(duel["winner"]) == String(duel["crown_side"]) else duel["enemy"]
	var text := String((parley.find_child("Call", true, false) as Label).text)
	assert_string_contains(text, String(winner["name"]), "the result names the winner")
	assert_string_contains(text, tr("battle.duel.fate." + String(duel["fate"])), "and the loser's fate")
	assert_eq(session.clock.speed, 0, "the clock waits on the result")
	# whatever befalls the loser is told: a harm by its effect, a fall that harms nobody all the same
	var loser: Dictionary = duel["enemy"] if winner == duel["crown"] else duel["crown"]
	for fate: String in ["unhorsed", "wounded", "captured", "killed"]:
		var told := duel.duplicate(true)
		told["fate"] = fate
		told["effects"] = [] if fate == "unhorsed" else [{"kind": fate, "who": loser["id"], "delta": -1,
			"reason": Msg.make("battle.reason.duel_fate", {"character": loser["id"], "fate": fate})}]
		parley.show_result(told)
		assert_string_contains(String((parley.find_child("Call", true, false) as Label).text),
			tr("battle.duel.fate." + fate), "the loser's fate: " + fate)


func test_to_battle_resumes_at_the_remembered_speed() -> void:
	var root: GameRoot = await _to_parley(4)
	var parley := _parley(root)
	var button := _first_champion(parley)
	assert_not_null(button)
	if button == null:
		return
	assert_eq(session.clock.speed, 0, "the parley stopped the clock")
	button.pressed.emit()
	var to_battle: Button = parley.find_child("ToBattle", true, false)
	await wait_until(func() -> bool: return to_battle.visible, 3.0)
	assert_eq(session.clock.speed, 0)
	to_battle.pressed.emit()
	assert_false(parley.visible, "To battle closes the window")
	assert_eq(session.clock.speed, 4, "and runs the clock on at the speed it had")


func test_opening_frames_the_field() -> void:
	var root: GameRoot = await _to_parley(1)
	var parley := _parley(root)
	assert_true(parley != null and parley.visible)
	if parley == null or not parley.visible:
		return
	var view: Map3DView = root.current_screen.map3d_view()
	assert_true(view.is_loaded(), "the fixture world loads")
	var want := Map3DGeometry.pack_to_world(WORLD, _pending()["place_pack"])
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
	var to_battle: Button = parley.find_child("ToBattle", true, false)
	await wait_until(func() -> bool: return to_battle.visible, 3.0)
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
	session.fixture(func(s: GameState) -> void: (s.military_rosters[code] as UnitRoster).vacate(Msg.make("test")))
	button.pressed.emit()
	var status: Label = parley.find_child("Status", true, false)
	await wait_until(func() -> bool: return status.text != "", 3.0)
	assert_eq(status.text, tr("battle.duel.champion_gone"), "the window says why the answer was refused")
	assert_true(parley.visible, "and the choice still waits")
	assert_false((parley.find_child("ToBattle", true, false) as Button).visible)


func test_the_result_holds_the_clock_until_to_battle() -> void:
	var root: GameRoot = await _to_result(2)
	var parley := _parley(root)
	assert_true(session.clock.is_holding("parley_result"), "the result holds the clock")
	_space()
	await wait_process_frames(2)
	assert_eq(session.clock.speed, 0, "Space does not run the day under the window")
	(parley.find_child("ToBattle", true, false) as Button).pressed.emit()
	assert_false(session.clock.is_holding("parley_result"), "To battle lets the hold go")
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
	var reason := Words.text(session.kernel.data, session.kernel.state, Msg.make("battle.reason.duel_refused", {"character": enemy["id"]}))
	panel.show_result({"winner": "", "crown_side": "def", "called_by": "att", "refused_by": "def", "lapsed": false,
		"crown": {}, "enemy": enemy, "fate": "", "effects": [{"kind": "morale", "who": code, "delta": -5, "reason": reason}]})
	var call: Label = panel.find_child("Call", true, false)
	assert_string_contains(call.text, String(enemy["name"]), "the refusal names the caller")
	assert_string_contains(call.text, reason, "and its price, with its reason")
	assert_string_contains(call.text, "−5")
	panel.show_result({"winner": "", "crown_side": "def", "called_by": "", "refused_by": "", "lapsed": false,
		"crown": crown, "enemy": {}, "fate": "", "effects": []})
	assert_eq(call.text, tr("ui.battle.parley.no_duel"), "a passed parley sends the lines on")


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
	var won := Msg.make("battle.reason.duel_won", {"character": crown["id"]})
	var lost := Msg.make("battle.reason.duel_lost", {"character": enemy["id"]})
	var effects: Array = [
		{"kind": "wounded", "who": enemy["id"], "delta": -1, "reason": Msg.make("battle.reason.duel_fate", {"character": enemy["id"], "fate": "wounded"})},
		{"kind": "morale", "who": code, "delta": 5.0, "reason": won}, {"kind": "morale", "who": code, "delta": -5.0, "reason": lost},
		{"kind": "prestige", "who": crown["id"], "delta": 3.0, "reason": won}, {"kind": "prestige", "who": enemy["id"], "delta": -3.0, "reason": lost}]
	parley.show_result({"crown_side": "att", "winner": "att", "refused_by": "", "fate": "wounded", "crown": crown, "enemy": enemy, "effects": effects})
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
	var to_battle: Button = parley.find_child("ToBattle", true, false)
	await wait_until(func() -> bool: return to_battle.visible, 3.0)
	var view: Dictionary = session.kernel.query(&"battle_view")
	var battle: Dictionary = view["battles"][0]
	await _follows(parley, func() -> void: parley.show_result(battle["duel"]))
	assert_true(to_battle.visible, "the result stays the result")
	parley.hide()
	var contact := {"token": "1:encounter:1", "kind": "encounter", "battle_id": int(battle["id"])}
	await _follows(battles.encounter, func() -> void:
		battles.encounter.open(session.kernel.data, session.kernel.state, contact))
	battles.encounter.hide()
	await _follows(battles.panel, func() -> void: battles.panel.show_view(view, int(battle["id"])))
	battles.panel.hide()
	battles.open_prisoners()
	await _follows(battles.prisoner_panel, func() -> void: battles.prisoner_panel.show_view({"player_realm": "home",
		"current_count": 60, "historical_captured": 100, "proposals": [], "batches": [{"id": "batch", "holder_label": "H",
		"holder_realm": "home", "origin_realm": "away", "count": 60, "wounded_count": 20, "named": [], "current_verified": true}]}))
	battles.prisoner_panel.hide()
	battles.open_reports()
	await _follows(battles.report_panel, func() -> void: battles.report_panel.show_view({"detailed_reports": [
		{"battle_id": 7, "place": Msg.make("ui.battle.the_field"), "duration_days": 3, "outcome": {}}]}))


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
			s.foes[code]["host"] = host
		s.ai_hosts[host] = {"mode": EnemyAi.MODE_ADVANCE, "target_kind": "", "target_id": "", "think_day": 0, "plunder": 0})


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
	_with_envoys(EnemyAi.ROLE_MAIN, false)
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
	_with_envoys(EnemyAi.ROLE_MAIN, false)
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
	_with_envoys(EnemyAi.ROLE_MAIN, true)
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
		said.append(MissiveWriter.letter_words("battle_end_" + end, {"place": "the ford"}))
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		for message: Dictionary in said:
			var text := Words.text(repo, s, message)
			assert_false(text.contains("{") or text.contains(String(message["key"])), "%s: %s: %s" % [locale, message["key"], text])
