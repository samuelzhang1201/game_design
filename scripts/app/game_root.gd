class_name GameRoot
extends GameShell
## Flow state machine. Owns exactly one screen scene at a time; screens
## signal upward, GameRoot decides what comes next. R restarts.
## Also owns the pause menu: the TopBar's MENU
## button (via session.menu_requested) or Esc opens Resume / Save / Load /
## Restart / Quit to Desktop.
##
## Read in this order: Boot (the launch up to the title and the overlays),
## Entering a reign (the four ways a reign starts or ends: begin_new_reign,
## continue_saved_reign, load_saved_reign, restart_reign), Overlays (each made
## with its rule for a screen switch), the clock (_process steps a PlayClock;
## DayNews words each day), Settings (GameSettings keeps them, this applies
## them), the tools over the map (one door, one at a time), then the screens.
##
## This is the flow (layer 4): the launch, the title, entering and
## leaving a reign, the play clock's frame, the pause menu, the settings and the
## music. The in-game shell it runs is GameShell (scripts/ui/game_shell.gd), which
## it extends; the shell's hooks (toggle_pause_menu, quit_button, _apply_dev_mode,
## _build_pause_menu) are overridden here.

const BGM_PATH := "res://assets/audio/BGM.mp3"
const BGM_VOLUME_DB := -12.0

var _pause_status: Label
var _pause_said := Msg.ok()
## The pause menu's row for the council's help. No setting of the player's file: it belongs to the
## reign and is saved with it (GameState.council_phase_kept).
var __council_help: Button
var _bgm: AudioStreamPlayer
## The design viewport (project.godot window/size): all UI is authored
## against this and scaled to the player's screen by the canvas_items+expand
## stretch. The OS window may never shrink below it, or panels would clip.
const MIN_WINDOW_SIZE := Vector2i(1280, 720)

## The kept 3D world (Map3DWorldCache) outlives the screens, not the game:
## the showing screen's world is handed back first so the clear frees it
## (a world still lent would be kept by its view's own teardown, and leak).
func _exit_tree() -> void:
	if reign_screen() != null and reign_screen().map3d_view() != null:
		reign_screen().map3d_view().release_world()
	Map3DWorldCache.clear()
	# a session handed in outlives this root, its share does not
	if session != null and session.frame_share != null and session.frame_share.get_parent() == self:
		session.frame_share = null

func _enter_tree() -> void:
	# every scene that enters reads its own texts in the current language
	# (SceneWords), before its script's _ready
	if not get_tree().node_added.is_connected(__scene_entered):
		get_tree().node_added.connect(__scene_entered)
		SceneWords.apply(self)
	if session != null:
		return
	session = Session.of(self)
	if session == null:
		var repo := DataRepository.load_all("res://data")
		if repo == null:
			__stop_without_data()
			return
		session = Session.new(repo)
		add_child(session)
	Session.provide(self, session)
	if session.frame_share == null:
		session.frame_share = FrameShare.new(session.kernel.data)
		add_child(session.frame_share)

## The tables did not load (a build without its files, a damaged install): nothing of the game
## can be right without them. Says why in a window of the system's and ends the game.
func __stop_without_data() -> void:
	push_error("the game's data did not load: " + DataRepository.last_error)
	process_mode = Node.PROCESS_MODE_DISABLED
	OS.alert(Words.say(null, null, "ui.launch.no_data", {"why": DataRepository.last_error}),
		String(ProjectSettings.get_setting("application/config/name")))
	get_tree().quit(1)

## A scene root entering the tree reads its texts from the table (SceneWords).
func __scene_entered(node: Node) -> void:
	if node.scene_file_path != "":
		SceneWords.apply(node)

func _ready() -> void:
	if session == null:   # __stop_without_data
		return
	if OS.get_environment("CC_FORCE_OFFLINE") != "1":
		# the player's files from before the user folder's rename
		UserDirMigration.copy_missing(UserDirMigration.legacy_dir(), OS.get_user_data_dir(),
			PackedStringArray(["save.json", "config.json", "settings.cfg"]))
	__prepare()
	overlays_ready.connect(_start_bgm, CONNECT_ONE_SHOT)   # the music starts once the overlays stand
	if stepwise_overlays:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	__show_title()
	if stepwise_overlays:   # made at once, each overlay reads its own scene instead
		BootLoads.start(session.kernel.data, OVERLAY_SCENES)
		while not BootLoads.step():
			await get_tree().process_frame
			if not is_inside_tree():
				return
	await make_overlays()

## Everything the first frame needs, before any screen.
func __prepare() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Fit-any-screen guarantee: fullscreen scales the whole UI to the monitor
	# (stretch settings in project.godot); a windowed player cannot drag the
	# window smaller than the design size.
	get_window().min_size = MIN_WINDOW_SIZE
	# One game-wide Theme, inherited by every screen (see UiPalette).
	theme = UiPalette.build_theme()
	session.menu_requested.connect(toggle_pause_menu)
	session.on(&"decision", battles.on_decision_changed)
	session.on(&"day_stopped", day.on_day_stopped)
	game_settings.load_saved(session.kernel.data.balance)
	game_settings.changed.connect(__on_setting_changed)
	game_settings.graphics_asked.connect(open_graphics_page)
	EffectsLoudness.apply(game_settings.effects_percent())
	DevMode.on = game_settings.dev_mode()
	Map3DDaylight.mode = game_settings.daylight()
	Map3DFireShadows.on = game_settings.fire_shadows()

## The title, and the title's own curtain (and its wheel) takes the launch
## black over.
func __show_title() -> void:
	_switch_to(State.MENU)
	var black := get_node_or_null("PreMenuBlack")
	if black != null:
		black.queue_free()

# --- Entering a reign ---------------------------------------------------------
# Four ways a reign replaces whatever ran before, each a public entry:
#   begin_new_reign       the title's Take the Throne
#   continue_saved_reign  the title's Continue the Chronicle
#   load_saved_reign      the pause menu's Load Game
#   restart_reign         the pause menu's Restart / the R key (back to the title)
# The title's two are guarded: one entry per launch black, and a click in the
# launch's first frames waits for the overlays. The three that open a reign
# clear the old one's panels (__reign_replaced) and end on the table
# (__lay_reign); restart only clears and returns to the title.

var __entering := false

## Whether a title entry is under way (waiting for the overlays, or making
## the campaign): a second Start or Continue meanwhile is dropped.
func is_entering_reign() -> bool:
	return __entering

## Takes the title's entry guard, waiting for the overlays if they are still
## being made. False when another entry already holds it.
func __claim_entry() -> bool:
	if __entering:
		return false
	__entering = true
	if not _overlays_made:
		await overlays_ready
	return true

## Whatever the old reign left in the panels goes: the spy reports waiting or
## open, the missive badge.
func __reign_replaced() -> void:
	reports.reset()
	tools.refresh_missive_badge()

## The reign laid on the table (the title's map goes with it: _switch_to); the opening
## narration (when `story` has beats) or the court; the matter waiting is
## announced; the map is laid from the title's last frame when the title
## swept into it; a card of the chapter that is due stands over the court (ShellCards).
func __lay_reign(story: Array[ConversationBeats.Beat] = []) -> void:
	if not story.is_empty():
		_switch_to(State.CONVERSATION)
		(current_screen as ConversationScene).start(story, session.kernel.current_report)
	else:
		_switch_to(State.COURT)
		(current_screen as CourtScreen).enter_court(session.kernel.current_report)
	day.announce_waiting_matter()
	_land_on_table()
	cards.show_due()

## Take the Throne. The reign begins over two frames (no
## stall as the game opens): the campaign and its opening month are made in
## this one, under the title as it lies; the title hands its map over and the
## screen is laid in the next, so no single frame does both. It opens with the
## game background as a nameless narration beat —
## and only that: the first event of the main story opens behind it (ShellDay.bring_story), and the
## council's other matters wait on the table by the seal until the player
## clicks that minister (audience_with).
func begin_new_reign() -> void:
	var claimed: bool = await __claim_entry()
	if not claimed:
		return
	# The reign and its opening month go in one step: the month runs only on a
	# reign that started (the kernel's next_tick does nothing without one).
	var started := {}
	session.send(&"start_campaign", [int(session.kernel.data.bal("ui_title_seed"))], func(r: Kernel.Result) -> void: started["result"] = r)
	await session.ask(&"next_tick")   # the opening month
	if started["result"] != Kernel.Result.OK:
		__entering = false
		if current_screen is MainMenu:
			(current_screen as MainMenu).show_load_failed(CampaignMessages.message(started["result"], session.kernel.last_error_detail))
		return
	__reign_replaced()
	var began := Hazards.opening_news(session.kernel.data, session.kernel.state)
	began.reverse()   # the strip reads the newest first, so the worst is published last
	for said: Dictionary in began:
		session.publish_news(said)
	await get_tree().process_frame
	__entering = false
	__lay_reign(OpeningNarration.beats(session.kernel.data))

## Continue the Chronicle: the save is read first (a missing one says so and
## the title stays), then the title leaves exactly as Take the Throne does —
## the sweep to the loaded reign's home, the map laid on the table.
## A save of another pack swaps the world under the title, so
## that one goes straight in. An event still pending opens or waits as it does in play.
func continue_saved_reign() -> void:
	var claimed: bool = await __claim_entry()
	if not claimed:
		return
	__entering = false
	var pack := session.kernel.data.map_id
	var loaded: Kernel.Result = await session.ask(&"load_campaign", [session.save_path])
	if loaded != Kernel.Result.OK:
		if current_screen is MainMenu:
			(current_screen as MainMenu).show_load_failed(CampaignMessages.message(loaded, session.kernel.last_error_detail))
		return
	__reign_replaced()
	var menu := current_screen as MainMenu
	if menu != null and session.kernel.data.map_id == pack and menu.leave(__lay_reign, session.kernel.state):
		return
	__lay_reign()

## Load Game from the pause menu: the court reconvenes on the loaded state,
## suggestions returning next tick; an event still pending opens or waits as it does in play.
func load_saved_reign() -> void:
	var loaded: Kernel.Result = await session.ask(&"load_campaign", [session.save_path])
	if loaded != Kernel.Result.OK:
		__say_in_pause(CampaignMessages.message(loaded, session.kernel.last_error_detail))
		return
	_pause_menu.visible = false
	__reign_replaced()
	__lay_reign()

## Restart: back to the title with a clean campaign and LLM seam.
func restart_reign() -> void:
	reports.reset()
	_pause_menu.visible = false
	session.send(&"restart")
	_switch_to(State.MENU)

## THE MAP LAID ON THE TABLE: from the title's last frame,
## when the title left through its sweep (Take the Throne or Continue the
## Chronicle); nothing otherwise.
func _land_on_table() -> void:
	var frame := session.landing_frame
	session.landing_frame = null
	var table_pieces: Array[Control] = [_bottom_bar, _news_ticker]
	var landing := TableLanding.play(self, reign_screen(), frame, table_pieces)
	if landing != null and _pause_menu != null:
		move_child(_pause_menu, get_child_count() - 1)


## The frame: the king's map, the main story's event, then the play clock while time may run.
func _process(delta: float) -> void:
	day.refresh_king_map()
	day.bring_story()
	if day.time_may_run():
		session.clock.step(delta, reports.none_waiting, day.on_day_ended)

## The play clock (session.clock): days run only through it.
func play_clock() -> PlayClock:
	return session.clock

## Space pauses and resumes the game on every screen of play — taken in _input, before a focused button
## could read it as ui_accept, but never from a text box (the talk box) and
## never under the pause menu.
func _input(event: InputEvent) -> void:
	if state == State.MENU or not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.keycode != KEY_SPACE \
			or key.ctrl_pressed or key.alt_pressed or key.meta_pressed or key.shift_pressed:
		return
	if _pause_menu != null and _pause_menu.visible:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	ClockControls.toggle(session.clock)
	get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if state == State.MENU:
		return
	if not _overlays_made:
		return
	if event.is_action_pressed("restart") and not _pause_menu.visible:
		restart_reign()
	elif event.is_action_pressed("ui_cancel"):
		toggle_pause_menu()

## The pause menu lives above every screen (built last, kept as a sibling
## that survives _switch_to's screen swaps). Its look is scenes/screens/pause_menu.tscn:
## a window of dark leather, the primary row first; the settings rows and Quit, made here
## for both menus, stand before its status line.
func _build_pause_menu() -> void:
	_pause_menu = load("res://scenes/screens/pause_menu.tscn").instantiate()
	var col := _pause_menu.get_node("Panel/Col")
	(col.get_node("Resume") as Button).pressed.connect(toggle_pause_menu)
	(col.get_node("SaveGame") as Button).pressed.connect(_on_menu_save)
	(col.get_node("LoadGame") as Button).pressed.connect(load_saved_reign)
	(col.get_node("Restart") as Button).pressed.connect(restart_reign)
	_pause_status = col.get_node("Status")
	__council_help = GameSettings.menu_button("", __turn_council_help, "CouncilHelp")
	for b: Button in [__council_help] + game_settings.buttons() + [quit_button()]:
		col.add_child(b)
		col.move_child(b, _pause_status.get_index())
	place_overlay(_pause_menu)

## The Graphics page over the title or the pause menu, whose window waits hidden meanwhile
## (the menu itself stays open, and the clock with it). Made at its first opening.
func open_graphics_page() -> void:
	if _graphics_page == null:
		_graphics_page = new_overlay("res://scenes/screens/graphics_page.tscn", "GraphicsPage")
		_graphics_page.take_rows(game_settings.buttons(GameSettings.GRAPHICS))
		_graphics_page.closed.connect(__show_pause_window.bind(true))
		place_overlay(_graphics_page, func(_new_state: State) -> void: _graphics_page.close())
	_graphics_page.open()
	__show_pause_window(false)

func __show_pause_window(shown: bool) -> void:
	if _pause_menu != null:
		for part: CanvasItem in [_pause_menu.get_node("Dim"), _pause_menu.get_node("Panel")]:
			part.visible = shown

## Background music from app start, looping across every screen (GameRoot
## outlives all screen swaps, so the track never restarts on navigation).
## Loads via the import pipeline with a raw-file fallback (same reasoning as
## UiPalette.load_art: exported builds pack imports, fresh checkouts and
## headless runs may not have imported yet). Missing file = silent, no error.
func _start_bgm() -> void:
	var stream: AudioStream = null
	if ResourceLoader.exists(BGM_PATH):
		stream = load(BGM_PATH) as AudioStream
	elif FileAccess.file_exists(BGM_PATH):
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(BGM_PATH)
		stream = mp3
	if stream == null:
		return
	if stream is AudioStreamMP3:
		stream.loop = true
	_bgm = AudioStreamPlayer.new()
	_bgm.name = "Bgm"
	_bgm.stream = stream
	_bgm.volume_db = BGM_VOLUME_DB
	add_child(_bgm)
	move_child(_bgm, 0)   # it starts after the overlays; it draws nothing, and the pause menu stays topmost
	_bgm.play()
	_bgm.stream_paused = not game_settings.music_on()

func __on_setting_changed(kind: String) -> void:
	match kind:
		"music":
			if _bgm != null:
				_bgm.stream_paused = not game_settings.music_on()
		"effects":
			EffectsLoudness.apply(game_settings.effects_percent())
		"fps":
			if _fps_counter != null:
				_fps_counter.visible = game_settings.show_fps()
		"daylight":
			Map3DDaylight.mode = game_settings.daylight()
		"fire_shadows":
			Map3DFireShadows.on = game_settings.fire_shadows()
		"dev":
			_apply_dev_mode()
		"quality":
			# worn at once by the showing 3D map and the war room
			if reign_screen() != null:
				var v := reign_screen().map3d_view()
				if v != null:
					v.set_quality(game_settings.quality_here())
			if _war_room_screen != null:
				_war_room_screen.set_tier(game_settings.quality_here())

## A language change (GameSettings.set_language sets the locale, and Godot
## tells every node in the tree, a parent before its children) re-words what is
## open: here every scene's own texts (SceneWords) and the menu rows, then each
## node that says its own lines words them in its own `_notification` (the top
## bar, the bottom bar's badges, the title), after the scene texts it builds on.
## A screen built later is worded when it is built.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		__reword_scenes()

func __reword_scenes() -> void:
	game_settings.reword()
	var nodes: Array[Node] = [self]
	nodes.append_array(find_children("*", "", true, false))
	for n: Node in nodes:
		if n.scene_file_path != "":
			SceneWords.apply(n)
	if _pause_status != null:
		__say_in_pause(_pause_said)
		__word_council_help()

## DEV MODE: the showing map follows at once, a map made later on its first
## sync; the LEDGER's fog lifts on its next snapshot.
func _apply_dev_mode() -> void:
	DevMode.on = game_settings.dev_mode()
	if reign_screen() != null:
		var v := reign_screen().map3d_view()
		if v != null:
			v.set_dev_mode(game_settings.dev_mode())
	if _ledger_screen != null:
		_ledger_screen.refresh()

## Test seam.
func bgm_player() -> AudioStreamPlayer:
	return _bgm

## Both menus' last row, the same words in both.
func quit_button() -> Button:
	return game_settings.quit_button(func() -> void: tools.leave_war_room(get_tree().quit))

func toggle_pause_menu() -> void:
	if state == State.MENU or _pause_menu == null:
		return
	__say_in_pause(Msg.ok())
	__word_council_help()
	_pause_menu.visible = not _pause_menu.visible


## The council proposes orders for ever, or only in its first year.
func __turn_council_help() -> void:
	var kept := session.kernel.state.council_phase_kept
	var reminded := not CouncilPhase.of(session.kernel.data, session.kernel.state).proposes
	await session.ask(&"keep_council_phase", ["" if kept != "" else CouncilPhase.GUIDED])
	__word_council_help()
	if current_screen is CourtScreen and session.kernel.current_report != null:   # its column shows what may be proposed now
		(current_screen as CourtScreen).enter_court(session.kernel.current_report)
	# the proposals are made at a month's close: past the first year they come back with the next
	__say_in_pause(Msg.make("ui.menu.council_help_next_month") if reminded else Msg.ok())


func __word_council_help() -> void:
	var state_now := session.kernel.state
	if state_now != null:
		__council_help.text = Words.say(null, null, "ui.settings.council_help_first_year" if state_now.council_phase_kept == "" \
			else "ui.settings.council_help_always")


func _on_menu_save() -> void:
	if session.kernel.state == null:
		__say_in_pause(Msg.make("ui.menu.nothing_to_save"))
		return
	__say_in_pause(Msg.make("ui.menu.saved") if session.save_campaign(session.save_path) else Msg.make("ui.menu.save_failed"))


## The pause menu's status line: `said`, worded again when the language changes.
func __say_in_pause(said: Dictionary) -> void:
	_pause_said = said
	_pause_status.text = Words.text(session.kernel.data, session.kernel.state, said)

## The title's two doors into a reign (the shell's hook, called as it shows the title).
func _wire_title(menu: Node) -> void:
	(menu as MainMenu).world_ready = overlays_are_ready   # by then nothing is loading (BootLoads)
	menu.start_requested.connect(begin_new_reign)
	menu.load_requested.connect(continue_saved_reign)
