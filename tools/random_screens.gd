extends SceneTree
## Walks the screens at random and looks for what a written test would not think of: a script error,
## a screen the player cannot leave, a panel left over the title, nodes that pile up, and, while the
## game is in Chinese, English that is no proper name (I18N.md). The real GameRoot runs headless on a
## reign aged by random orders (tools/random_orders.gd); then buttons the pointer can reach are
## pressed, Esc among them, and days pass. Not a CI check: run it after a change to a screen.
##
##   Godot --headless --fixed-fps 60 --path . -s tools/random_screens.gd [-- --seed 1 --steps 300 --days 20 --lang zh]
##
## With `--fixed-fps` the same seed walks the same way, so a finding can be played again; without it
## the rolls and fades run in real seconds and the walks drift apart. Run it in both languages
## (`--lang en`, the default, and `--lang zh`) and with a few seeds; the walk may press the language
## row itself. What a finding looks like:
##
##   SCRIPT ERROR: ...                 from Godot, with its backtrace; the walk goes on, so search for it
##   FAULT nothing a player presses closes MissiveScreen on COURT
##       COURT day 21: press BottomBar/... 'MISSIVE'        the steps before it, the last one nearest
##   ENGLISH Choose a letter   at MissiveScreen/Frame/...   a text on a Chinese screen, and its node
##
## The last lines are the walk's summary, its faults and its English; it exits 1 when there was a
## FAULT. "SaveLoad: cannot read" is no finding: the walk pressed Load before anything was saved.
##
## The 3D map stays unloaded, unless the walk is given `--map 1`: then most steps go to the map
## (tools/random_map.gd says what is done and checked there), and two more kinds of line come out:
##
##   ORDER SpyOrders 'Send a spy here ...' | gold -9 | couriers ["spy 7"] | the news it made
##   SPY promised 7 days, back within 9    compare each order with what its menu said
##
## The look and the frame times are never judged: nothing is drawn headless.

const RandomOrders := preload("res://tools/random_orders.gd")
const RandomMap := preload("res://tools/random_map.gd")
const PackNames := preload("res://tests/pack_names.gd")

## Words a screen shows as they are, in every language.
const AS_THEY_ARE := ["FPS", "CLAUDE"]
const MAP_SHARE := 0.7  ## of the steps, with --map 1, that go to the map while it is open
const HOME_EVERY := 25  ## steps between two ways back to the court (__home)
const ENGLISH_EVERY := 3  ## steps between two readings of a Chinese screen
const ORDERS_A_DAY := 4  ## while the reign is aged
const NODES_MORE := 2000  ## how far the node count may grow from the first way back
const NODES_MORE_MAP := 8000  ## the same with the map: figures come and go with what stands near the capital
const STEPS_SHOWN := 12  ## how many steps a fault prints
## A screen's node -> the tab that opens and closes it.
const TABS := {"WarRoomScreen": "WAR ROOM", "LedgerScreen": "LEDGER", "MissiveScreen": "MISSIVE", "LawsScreen": "LAWS"}
## What always stands over the screen, and is no overlay to close.
const ALWAYS_THERE := ["BottomBar", "NewsTicker", "BattleStrip", "FpsCounter", "Session"]

var __rng := RandomNumberGenerator.new()
var __orders: RandomOrders
var __session: Session
var __root: GameRoot
var __map: RandomMap = null  ## the 3D map's part of the walk (--map 1)
var __steps: Array[String] = []  ## every step so far, in words
var __faults := {}  ## what -> the steps before it, the first time only
var __names: Array = []  ## PackNames.of the reign
var __english := {}  ## text -> where it was seen
var __nodes: Array[int] = []  ## the node count at each way back


func _initialize() -> void:
	__walk.call_deferred()


func __arg(name: String, default: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else default


func __walk() -> void:
	var seed_value := int(__arg("--seed", "1"))
	var lang := __arg("--lang", "en")
	__rng.seed = seed_value * 104729
	GameShell.stepwise_overlays = false
	var dir := OS.get_user_data_dir().path_join("random_screens_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	GameSettings.path = dir.path_join("settings.cfg")
	var holder := Node.new()
	root.add_child(holder)
	__session = Session.make_on(holder)
	var with_map := __arg("--map", "0") == "1"
	if not with_map:
		__session.kernel.data.balance["map3d_default"] = 0.0   # the 3D map stays unloaded
	__session.save_path = dir.path_join("save.json")
	__orders = RandomOrders.new(__session.kernel.data, seed_value * 7919)
	__root = load("res://scenes/game_root.tscn").instantiate()
	holder.add_child(__root)
	await __frames(3)
	if with_map:
		__map = RandomMap.new(__root, __session, __rng, __note, __fault)
	__root.game_settings.set_language(lang)
	await __frames(2)
	await __root.begin_new_reign()   # the opening plays first, over a living title
	await __frames(4)
	await __through_the_narration()
	__age(int(__arg("--days", "20")))
	await __frames(2)
	__names = PackNames.of(__session.kernel.data, __session.kernel.state)
	var steps := int(__arg("--steps", "300"))
	for step in steps:
		if __map == null or __rng.randf() > MAP_SHARE or not (await __map.confirm() if __rng.randf() < 0.4 else await __map.step()):
			await __step()
		if TranslationServer.get_locale() != "en" and step % ENGLISH_EVERY == 0:
			await __listen()
		if __map != null:
			await __map.check()
		if step % HOME_EVERY == HOME_EVERY - 1:
			await __home(step)
	await __home(steps)
	print("walk %d (%s): %d steps, %d faults, nodes %s" % [seed_value, lang, steps, __faults.size(), __nodes])
	for what: String in __faults:
		print("FAULT ", what, "\n    ", "\n    ".join(__faults[what]))
	for text: String in __english:
		print("ENGLISH ", text, "   at ", __english[text])
	holder.queue_free()
	await __frames(2)
	for file: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
	quit(1 if not __faults.is_empty() else 0)


func __frames(n: int) -> void:
	for i in n:
		await process_frame


func __fault(what: String) -> void:
	if not __faults.has(what):
		__faults[what] = __steps.slice(-STEPS_SHOWN)


func __note(text: String) -> void:
	__steps.append("%s day %d: %s" % [__where(), __session.kernel.state.absolute_day() if __session.kernel.state != null else -1, text])


func __where() -> String:
	return String(GameShell.State.keys()[__root.state]) if __root.current_screen != null else "-"


## The opening narration, page by page, as the player turns it.
func __through_the_narration() -> void:
	for i in 40:
		var stage := __root.current_screen as ConversationScene
		if stage == null or not stage.current_beat() is OpeningNarration.Page:
			return
		var options := stage.reply_buttons()
		if options.is_empty():
			await __frames(1)
			continue
		(options[0] as Button).pressed.emit()
		await __frames(2)


## Days of random orders, each day's decisions taken at random.
func __age(days: int) -> void:
	for day in days:
		if day % 5 == 0:
			__orders.look_round(__session.kernel.state)
		for i in ORDERS_A_DAY:
			__session.run(&"try_execute", [__orders.order(__session.kernel.state, __session.kernel.engine.actions)])
		__day()


## One day, its decisions taken at random.
func __day() -> void:
	for asked in 50:
		var out: DayReply = __session.run(&"advance_day")
		if out.status != Progress.BLOCKED:
			return
		var decision := out.decision
		__session.run(&"resolve_battle_decision", [String(decision["token"]), __orders.of(decision["choices"])])


## One step: Esc, a day, or a button.
func __step() -> void:
	var roll := __rng.randf()
	if roll < 0.08:
		__note("Esc")
		__esc()
	elif roll < 0.14 and __session.kernel.state != null:
		__note("a day passes")
		__day()
	else:
		var buttons := __buttons()
		if buttons.is_empty():
			__note("nothing to press")
		else:
			var b: BaseButton = null
			for tries in 40:
				var c: Variant = buttons[__rng.randi() % buttons.size()]
				if is_instance_valid(c) and await __reach(c):
					b = c
					break
			if b == null:
				__note("nothing within reach")
				return
			__note("press %s '%s'" % [__root.get_path_to(b), b.text if b is Button else ""])
			if b.toggle_mode:
				b.button_pressed = not b.button_pressed
			b.pressed.emit()
	await __frames(6)


## English on the screen, while the game is in Chinese: heard anew, so nothing drawn before a
## change of language counts.
func __listen() -> void:
	DrawText.heard.clear()
	DrawText.listening = true
	await __frames(4)
	DrawText.listening = false
	__read_english()


## Whether the pointer can rest on `b`: nothing stands over it, and it is not in a closed screen's
## own viewport (whose controls count as visible whatever the screen does).
func __reach(b: BaseButton) -> bool:
	var up: Node = b
	while up != null and up != __root:
		if up is CanvasItem and not (up as CanvasItem).visible:
			return false
		if up is SubViewport:
			return __root.war_room_screen().facing_board()
		if up is ScrollContainer:
			(up as ScrollContainer).ensure_control_visible(b)
		up = up.get_parent()
	await process_frame
	if not is_instance_valid(b) or not b.is_visible_in_tree():
		return false
	var move := InputEventMouseMotion.new()
	move.position = b.get_global_transform_with_canvas() * (b.size * 0.5)
	move.global_position = move.position
	b.get_viewport().push_input(move, true)
	var under := b.get_viewport().gui_get_hovered_control()
	return under != null and (under == b or b.is_ancestor_of(under))


func __esc() -> void:
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.pressed = true
	__root.get_viewport().push_input(k)
	var up := InputEventKey.new()
	up.keycode = KEY_ESCAPE
	__root.get_viewport().push_input(up)


## Every button the player could press now: in the tree, visible, enabled, not one that quits.
func __buttons() -> Array:
	var out: Array = []
	for n: Node in __root.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if b.is_visible_in_tree() and not b.disabled and not String(b.name) in RandomMap.NEVER \
				and not (__map != null and String(b.name) == RandomMap.DEV_ROW) \
				and b.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			out.append(b)
	return out


## Back to the court or the stage with nothing over it, the way a player gets there: Resume on
## the pause menu, a screen's own tab, a window's close button, else Esc; a fault when nothing a
## player can press does it. Also where the node count is read, and the title's overlays.
func __home(step: int) -> void:
	for i in 10:
		var open := __open_overlays()
		if __root.state == GameShell.State.MENU:
			if open.has("GraphicsPage"):
				__way_out("GraphicsPage")
			elif not open.is_empty():
				__fault("over the title: %s" % ", ".join(open))
			return
		if open.is_empty():
			if __map != null:
				await __map.home()
			__nodes.append(get_node_count())
			if __nodes.size() >= 4 and __nodes[-1] > __nodes[0] + (NODES_MORE if __map == null else NODES_MORE_MAP):
				__fault("the nodes pile up: %s" % [__nodes])
			return
		var top := String(open[-1])
		var how := __way_out(top)
		__note("going home at step %d: %s on %s" % [step, how, top])
		await create_timer(0.5).timeout   # a roll or a fade runs in real seconds
		await __frames(2)
	__fault("nothing a player presses closes %s on %s" % [", ".join(__open_overlays()), __where()])


## Presses what a player would to close the overlay `name`; returns what it pressed.
func __way_out(name: String) -> String:
	if name == "PauseMenu":
		(__root.pause_menu().get_node("Panel/Col/Resume") as Button).pressed.emit()
		return "Resume"
	if TABS.has(name):
		__root.bottom_bar().button(TABS[name]).pressed.emit()
		return "its tab"
	var node := __root.get_node(NodePath(name))
	for n: Node in node.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		var label := String(b.name).to_lower()
		if b.is_visible_in_tree() and not b.disabled and (label.contains("close") or label.contains("back") or label.contains("done") or label in ["seal", "continue"]):
			b.pressed.emit()
			return "its %s" % b.name
	if name == "InfoScreen":
		for tab: String in ["FAMILIES", "RELIGION"]:
			if (__root.bottom_bar().button(tab) as Button).button_pressed:
				__root.bottom_bar().button(tab).pressed.emit()
				return "its tab " + tab
	__esc()
	return "Esc"


## The overlays now showing that stand over the screen: the shell's own panels and screens.
func __open_overlays() -> Array:
	var out: Array = []
	for n: Node in __root.get_children():
		var c := n as Control
		if c == null or c == __root.current_screen or not c.visible:
			continue
		if String(c.name) in ALWAYS_THERE:
			continue
		out.append(String(c.name))
	return out


## English words on the visible controls, once each, names taken out first.
func __read_english() -> void:
	var word := RegEx.create_from_string("[A-Za-z]{3,}")
	for n: Node in __root.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or (c.get_viewport() is SubViewport and not __root.war_room_screen().visible):
			continue
		var text := ""
		if c is Label:
			text = (c as Label).text
		elif c is Button:
			text = (c as Button).text
		elif c is RichTextLabel:
			text = (c as RichTextLabel).get_parsed_text()
		__read(word, text, String(__root.get_path_to(c)))
	for text: String in DrawText.heard:
		__read(word, text, "drawn")


func __read(word: RegEx, said: String, where: String) -> void:
	var text := said.strip_edges().substr(0, 120).replace("\n", " / ")
	if text == "" or __english.has(text):
		return
	var left := text.to_lower()
	for name: String in __names:
		if name.length() >= 3 and left.contains(name):
			left = left.replace(name, " ")
	for w: String in AS_THEY_ARE:
		left = left.replace(w.to_lower(), " ")
	if word.search(left) != null:
		__english[text] = where

