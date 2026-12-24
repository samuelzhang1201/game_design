extends SceneTree
## Opens every screen, panel and menu at the window sizes players have, in one language, and measures
## them (tools/screens/screen_measure.gd says what for). The realm is some months old, aged by random orders,
## so its lists are full. Not a CI check: run it after a change to a screen, once with each language.
##
##   Godot --headless --path . -s tools/screens/screen_sizes.gd [-- --lang zh --sizes 1280x720,3440x1440 --months 6 --days 20]
##
## The game scales its 1280x720 design to the window and lets it grow on one side (project.godot,
## `stretch`), so sizes of one shape lay out alike: the defaults are one of each shape and 1366x768,
## whose scale is a fraction. It prints one line per finding, with the sizes it was seen at:
##
##   CUT  LAWS  LawsScreen/Panel/...  140 px in 120 'A long name'  [1280x720 1366x768]
##
## With a renderer, `--shots "LAWS,COURT" --to <folder>` saves pictures of the
## screens named, and measures only those.
##
## It opens the battle meeting, its deployment, the battle and its result, not the parley between them.
##
## A finding is something to look at, not yet a fault. Known and meant: a text `(whole in its tooltip)`,
## the title's lines in their own masks, the compass and scale in the margin of the war room's key,
## what lies under the folio held up, and a march's confirm over the column when its route fills the map.

const RandomOrders := preload("res://tools/random_orders.gd")
const Measure := preload("res://tools/screens/screen_measure.gd")
const InvasionPlay := preload("res://tests/invasion_play.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")

const SIZES := "1280x720,1366x768,1440x900,3024x1964,3440x1440"

var __session: Session
var __root: GameRoot
var __measure: Measure
var __found := {}  ## finding -> the sizes
var __size := ""
var __shot := 0
var __seen: Array[String] = []


func _initialize() -> void:
	__go.call_deferred()


func __arg(name: String, default: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else default


func __frames(n: int) -> void:
	for i in n:
		await process_frame


func __go() -> void:
	GameShell.stepwise_overlays = false
	var dir := OS.get_user_data_dir().path_join("screen_sizes_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	GameSettings.path = dir.path_join("settings.cfg")
	var holder := Node.new()
	root.add_child(holder)
	__session = Session.make_on(holder)
	__session.save_path = dir.path_join("save.json")
	__root = load("res://scenes/game_root.tscn").instantiate()
	holder.add_child(__root)
	await __frames(3)
	__root.game_settings.set_language(__arg("--lang", "en"))
	__measure = Measure.new(__root)
	DrawText.listening = true
	var sizes := __arg("--sizes", SIZES).split(",")
	for s: String in sizes:
		await __resize(s)
		await create_timer(2.5).timeout   # its lines rise into place
		await __open("TITLE", func() -> void: pass)
	__root.begin_new_reign()
	await __frames(4)
	for s: String in sizes:
		await __resize(s)
		await __open("NARRATION", func() -> void: pass)
	__age()
	for s: String in sizes:
		await __resize(s)
		await __tour()
	for s: String in sizes:
		await __resize(s)
		await __events()
	await __battle(sizes)
	for f: String in __found:
		print(f, "\t", "[", " ".join(__found[f]), "]")
	print("%d findings on %d screens: %s" % [__found.size(), __seen.size(), " ".join(__seen)])
	holder.queue_free()
	await __frames(2)
	for file: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
	quit()


func __resize(s: String) -> void:
	__size = s
	root.size = Vector2i(int(s.get_slice("x", 0)), int(s.get_slice("x", 1)))
	await __frames(4)


## Opens a screen by `how`, lets it settle and measures it.
func __open(name: String, how: Callable) -> void:
	how.call()
	if __arg("--shots", "") != "" and not name in __arg("--shots", "").split(","):
		await __frames(1)
		return
	await create_timer(0.4).timeout   # a roll or a fade runs in real seconds
	await __frames(6)
	DrawText.places.clear()
	__redraw(__root)
	await __frames(3)
	if not name in __seen:
		__seen.append(name)
	__shoot(name)
	for f: String in __measure.look(DrawText.places):
		var line := "%s\t%s\t%s" % [f.get_slice("\t", 0), name, f.substr(f.find("\t") + 1)]
		if not __found.has(line):
			__found[line] = []
		if not __size in __found[line]:
			__found[line].append(__size)


## A picture of the screens `--shots` names, when there is a renderer.
func __shoot(name: String) -> void:
	if not name in __arg("--shots", "").split(",") or DisplayServer.get_name() == "headless":
		return
	__shot += 1
	root.get_texture().get_image().save_png(__arg("--to", OS.get_user_data_dir()).path_join("%s_%s_%s_%d.png" % [name.to_lower().replace(" ", "_"), __size, __arg("--lang", "en"), __shot]))


func __redraw(n: Node) -> void:
	if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
		(n as CanvasItem).queue_redraw()
		for c: Node in n.get_children():
			__redraw(c)


## Months by their ends, then days, with random orders and answers.
func __age() -> void:
	var orders := RandomOrders.new(__session.kernel.data, 77)
	for month in int(__arg("--months", "6")):
		__answer(orders)
		orders.look_round(__session.kernel.state)
		for i in 12:
			__session.run(&"try_execute", [orders.order(__session.kernel.state, __session.kernel.engine.actions)])
		__session.run(&"next_tick")
	for day in int(__arg("--days", "20")):
		__answer(orders)
		for i in 5:
			__session.run(&"try_execute", [orders.order(__session.kernel.state, __session.kernel.engine.actions)])
		for asked in 50:
			var out: Dictionary = __session.run(&"advance_day")
			if out.get("status", "") != "blocked":
				break
			var decision: Dictionary = out["decision"]
			__session.run(&"resolve_battle_decision", [String(decision["token"]), orders.of(decision["choices"])])


func __answer(orders: RandomOrders) -> void:
	while not __session.kernel.state.pending_event.is_empty():
		__session.run(&"apply_event_choice", [orders.of(__session.kernel.state.pending_event["choices"])["choice_id"]])


func __court() -> void:
	__root._switch_to(GameShell.State.COURT)
	__root.current_screen.enter_court(null)
	__session.clock.set_speed(0)
	await __frames(6)


func __units() -> Array:
	var repo := __session.kernel.data
	return MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), __session.kernel.state)


func __tour() -> void:
	await __court()
	var repo := __session.kernel.data
	var state := __session.kernel.state
	var mine := repo.resolve_realm("player_realm")
	var home := MapManors.home_province(repo, state)
	var foreign := ""
	for code: String in repo.provinces:
		if foreign == "" and String(repo.provinces[code]["kingdom_code"]) != mine:
			foreign = code
	var land := __units().filter(func(r: Dictionary) -> bool: return String(r.get("is_naval", "0")) != "1")
	var sea := __units().filter(func(r: Dictionary) -> bool: return String(r.get("is_naval", "0")) == "1")
	var tab := func(name: String) -> void: __root.bottom_bar().button(name).pressed.emit()
	var card := __root.reign_screen().detail_panel()
	var court := __root.current_screen as CourtScreen
	await __open("COURT", func() -> void: pass)
	await __open("REALM CARD", court.toggle_realm_card)
	court.toggle_realm_card()
	for code: String in [home, foreign]:
		await __open("PROVINCE", card.show_province.bind(code))
		await __open("MANOR", card.show_manor.bind(int(MapManors.manors_of_province(repo, code, state)[0])))
	for realm: String in [mine, String(repo.provinces[foreign]["kingdom_code"])]:
		await __open("REALM", card.show_realm.bind(realm))
		await __open("TOWN", card.show_card.bind(MapCards.burg_card(repo, state, String(repo.kingdoms[realm]["capital_burg"]))))
	for house: String in repo.house_bindings.values().slice(0, 3):
		await __open("HOUSE", card.show_house.bind(house))
	for r: Dictionary in land.slice(0, 2) + sea.slice(0, 1):
		await __open("REGIMENT", card.show_entry.bind({"title": "", "lines": [], "ask": "", "obj": {"kind": "army", "code": String(r["regiment_code"])}}))
	card.close_button().pressed.emit()
	await __open("COUNCIL", court.enter_council)
	court.leave_council()
	for name: String in ["HEIGHTS", "MANORS"]:
		await __open(name, tab.bind(name))
		tab.call(name)
	__root.set_army_view(true)
	await __open("ARMIES", func() -> void: pass)
	await __menus(land)
	__root.set_army_view(false)
	for name: String in ["FAMILIES", "RELIGION"]:
		await __open(name, tab.bind(name))
	tab.call("RELIGION")
	tab.call("LAWS")
	for b: Node in __root.laws_screen().find_children("*", "Button", true, false):
		if (b as Button).toggle_mode and is_instance_valid(b) and (b as Button).is_visible_in_tree():
			(b as Button).pressed.emit()
			await __open("LAWS", func() -> void: pass)
	if not __root.laws_screen().rows().is_empty():
		await __open("LAW", (__root.laws_screen().rows()[0] as LawRow).pressed.emit if __root.laws_screen().rows()[0].has_signal("pressed") else func() -> void: pass)
	tab.call("LAWS")
	await __open("MISSIVE", tab.bind("MISSIVE"))
	for m: Dictionary in state.missives.slice(-3):
		await __open("LETTER", __root.missive_screen().select.bind(int(m["id"])))
	tab.call("MISSIVE")
	if not state.missives.is_empty():
		await __open("REPORT POPUP", __root.report_popup().open.bind(state.missives[-1]))
		__root.report_popup().hide()
	await __open("WAR ROOM", __root.tools.toggle_war_room)
	await __open("FOLIO", func() -> void: __root.war_room_screen().view().piece_selected.emit(String(land[0]["regiment_code"])))
	await __open("FOLIO HELD UP", func() -> void: (__root.war_room_screen().get_node("%Folio") as WarFolioPanel).set_full(true))
	__root.war_room_screen().close()
	await create_timer(1.5).timeout
	await __open("LEDGER", __root.tools.toggle_ledger)
	__root.tools.toggle_ledger()
	await __frames(10)
	await __open("PRISONERS", __root.battles.open_prisoners)
	__root.battles.prisoner_panel.hide()
	await __open("REPORTS", __root.battles.open_reports)
	__root.battles.report_panel.hide()
	await __open("RECORD", __root.battles.open_character_record.bind(String(state.characters.keys()[0])))
	__root.battles.dossier.hide()
	await __open("RECRUIT", __root.open_recruitment)
	__root.recruitment_panel().hide()
	await __open("NEWS", (__root.find_child("NewsTicker", true, false) as NewsTicker).show_history.bind(true))
	(__root.find_child("NewsTicker", true, false) as NewsTicker).show_history(false)
	await __open("PAUSE", __root.toggle_pause_menu)
	__root.toggle_pause_menu()
	if not state.pending_event.is_empty():
		await __open("EVENT", __root.audience_with.bind(ConversationBeats.event_presenter(state, repo)))
	var stage := __root.current_screen as ConversationScene
	if stage != null:
		await __open("PERSON CARD", stage.show_person_card.bind(true))
		stage.show_person_card(false)
		await __open("STAGE COUNCIL", stage.enter_council)
	elif not state.council.is_empty():
		await __open("AUDIENCE", __root.audience_with.bind(String(state.council.values()[0])))
		stage = __root.current_screen as ConversationScene
		if stage != null:
			await __open("PERSON CARD", stage.show_person_card.bind(true))
			await __open("STAGE COUNCIL", stage.enter_council)


## Every event of the pool in the audience window, with all its answers.
func __events() -> void:
	var repo := __session.kernel.data
	for id: String in repo.events_by_id:
		var row: Dictionary = repo.events_by_id[id]
		var choices: Array = []
		for c: Dictionary in repo.event_choices_all():
			if String(c["event_id"]) == id:
				choices.append({"choice_id": String(c["choice_id"]), "label": DataRepository.authored(c, "label")})
		if choices.is_empty():
			continue
		await __court()
		__session.fixture(func(st: GameState) -> void: st.pending_event = {"event_id": id, "title_key": String(row["title_key"]),
			"voice": String(row["voice"]), "choices": choices})
		await __open("EVENT " + id, __root.audience_with.bind(ConversationBeats.event_presenter(__session.kernel.state, repo)))
	__session.fixture(func(st: GameState) -> void: st.pending_event = {})


## The order menus and the march's confirm over the map, near each corner of it.
func __menus(land: Array) -> void:
	var v := __root.reign_screen().map3d_view()
	if v == null:
		print("NOTE no map: its menus were not opened")
		return
	var code := String(land[0]["regiment_code"])
	var here := ArmyRoute.position_of(__session.kernel.data, __session.kernel.state, land[0])
	v.look_at_pack(here, 20000.0)
	await __frames(20)
	for part: Vector2 in [Vector2(0.03, 0.03), Vector2(0.97, 0.03), Vector2(0.03, 0.97), Vector2(0.97, 0.97)]:
		var at := v.size * part
		for opened: Array in [["ARMY MENU", v.army_menu_requested.emit.bind(code, at)], ["KING MENU", v.king_menu_requested.emit.bind(at)],
				["SPY MENU", v.ground_menu_requested.emit.bind(here + Vector2(40, 10), at)]]:
			(opened[1] as Callable).call()
			await __frames(6)
			__popup(String(opened[0]))
	v.army_menu_requested.emit(code, v.size * 0.5)
	await __frames(6)
	for n: Node in __root.find_children("*", "PopupMenu", true, false):
		if n is ArmyOrderMenu and (n as ArmyOrderMenu).visible and not (n as ArmyOrderMenu).is_item_disabled(0):
			(n as ArmyOrderMenu).hide()
			(n as ArmyOrderMenu).id_pressed.emit((n as ArmyOrderMenu).get_item_id(0))
	var free := ScreenLayout.LEFT_WIDTH + 40.0   # the map right of the open column
	for at: Vector2 in [Vector2(free, v.size.y * 0.03), v.size * 0.97]:
		v.ground_clicked.emit(here + Vector2(6, 3), at)
		await __open("MARCH", func() -> void: pass)
		for n: Node in __root.find_children("*", "Control", true, false):
			if n is MarchConfirmPanel and (n as Control).is_visible_in_tree():
				(n as MarchConfirmPanel).add_button().pressed.emit()
	v.ground_menu_requested.emit(here, v.size * 0.5)
	await __frames(3)
	for n: Node in __root.find_children("*", "PopupMenu", true, false):
		(n as PopupMenu).hide()


## An open menu is a window of its own: it must lie inside the screen.
func __popup(name: String) -> void:
	if not name in __seen:
		__seen.append(name)
	var any := false
	for n: Node in __root.find_children("*", "PopupMenu", true, false):
		var p := n as PopupMenu
		if p.visible:
			any = true
			var r := Rect2(p.position, p.size)
			var win := root.get_visible_rect()
			if not win.grow(1.5).encloses(r):
				var line := "OUT\t%s\t%s\t%s of %s" % [name, p.name, r, win.size]
				__found[line] = __found.get(line, []) + [__size]
			p.hide()
	if not any:
		print("NOTE no menu opened: ", name)


## The encounter, the parley and the battle's panel, on the tests' own battle.
func __battle(sizes: PackedStringArray) -> void:
	__session.run(&"restart")
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	repo.balance["king_command_radius_m"] = 10000   # he stands by, so the parley asks him
	__session.use_data(repo)
	__session.run(&"adopt_state", [BattleScenario.contact(repo, 10)])
	var beside := Units.at_m(repo, __session.kernel.state, String(InvasionPlay.land_regiments(repo, 400)[0]))
	__session.fixture(func(st: GameState) -> void:
		st.king_state["x_m"] = beside.x
		st.king_state["y_m"] = beside.y)
	await __court()
	var out: Dictionary = {}
	for day in 5:
		out = __session.run(&"advance_day")
		if out.get("status", "") == "blocked":
			break
	print("NOTE battle ", out.get("status"), " ", (out.get("decision", {}) as Dictionary).get("kind", ""))
	for asked in 6:
		var decision: Dictionary = __session.kernel.query(&"pending_decision")
		if decision.is_empty():
			break
		for s: String in sizes:
			await __resize(s)
			await __open("DECISION " + String(decision.get("kind", "encounter")), __root.battles.refresh_encounter)
			if __root.battles.encounter.visible:
				await __open("DEPLOYMENT", func() -> void: __root.battles.encounter.deployment_requested.emit())
				__root.battles.strip.notice_requested.emit()
		__session.run(&"resolve_battle_decision", [String(decision["token"]), String(decision["choices"][0])])
		__session.run(&"advance_day")
	var view: Dictionary = __session.kernel.query(&"battle_view")
	if (view["battles"] as Array).is_empty():
		print("NOTE no battle to show")
		return
	for s: String in sizes:
		await __resize(s)
		await __open("BATTLE", __root.battles.open_for.bind(String(view["battles"][0]["units"][0]["code"])))
	__root.battles.orders.hide()
	var id := int(view["battles"][0]["id"])
	for day in 60:   # fought to its end, every question answered by its first choice
		if __session.kernel.state.battle_records.has(str(id)):
			break
		var asked: Dictionary = __session.kernel.query(&"pending_decision")
		if not asked.is_empty():
			__session.run(&"resolve_battle_decision", [String(asked["token"]), String(asked["choices"][0])])
		__session.run(&"advance_day")
	for s: String in sizes:
		await __resize(s)
		await __open("RESULT", __root.battles.open_result.bind(id))
		await __open("RESULT ACCOUNT", func() -> void: __root.battles.report_panel.get_node("%Account").button_pressed = true)
