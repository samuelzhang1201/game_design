class_name GameRoot
extends Control
## Flow state machine (spec §2). Owns exactly one screen scene at a time;
## screens signal upward, GameRoot decides what comes next. R restarts (R12).
## Also owns the pause menu (user ruling 2026-08-31): the TopBar's MENU
## button (via session.menu_requested) or Esc opens Resume / Save / Load /
## Restart / Quit to Desktop.
##
## Read in this order: Boot (the launch up to the title and the overlays),
## Entering a reign (the four ways a reign starts or ends: begin_new_reign,
## continue_saved_reign, load_saved_reign, restart_reign), Overlays (each made
## with its rule for a screen switch), the clock (_process steps a PlayClock;
## DayNews words each day), Settings (GameSettings keeps them, this applies
## them), the tools over the map (one door, one at a time), then the screens.

## DAY_RUN (the end-turn calendar screen) was removed 2026-09-18 (owner):
## time runs on the clock in COURT and CONVERSATION, and nothing led there.
enum State {MENU, CONVERSATION, COURT}

const MENU_SCENE := preload("res://scenes/screens/main_menu.tscn")
const CONVERSATION_SCENE := preload("res://scenes/screens/conversation.tscn")
const COURT_SCENE := preload("res://scenes/screens/court.tscn")

## The overlays GameRoot makes at launch and the first screen's panels, read on
## worker threads (BootLoads).
const OVERLAY_SCENES := ["res://scenes/screens/ledger_screen.tscn", "res://scenes/screens/war_room_screen.tscn",
	"res://scenes/screens/missive_screen.tscn", "res://scenes/screens/laws_screen.tscn",
	"res://scenes/panels/missive_report_popup.tscn", "res://scenes/screens/info_screen.tscn",
	"res://scenes/hud/bottom_bar.tscn", "res://scenes/hud/news_ticker.tscn", "res://scenes/screens/pause_menu.tscn",
	# and the first screen's panels, made as the reign begins
	"res://scenes/panels/country_panel.tscn", "res://scenes/panels/realm_dashboard.tscn",
	"res://scenes/panels/military_panel.tscn", "res://scenes/panels/map_detail_panel.tscn"]

const BGM_PATH := "res://assets/audio/BGM.mp3"
const BGM_VOLUME_DB := -12.0

var state: State = State.MENU
var current_screen: Node
var _pending_report: TickReport
var _pause_menu: Control
var _pause_status: Label
var _battle_encounter: BattleEncounterPanel
var _battle_panel: BattlePanel
var _prisoner_panel: Control
var _battle_report_panel: Control
var _character_dossier: Control
var _battle_view_revision := 0
var _ledger_screen: LedgerScreen
var _war_room_screen: WarRoomScreen
var _missive_screen: MissiveScreen
var _recruitment_panel: Control
## The laws (spec 2026-10-08-laws-tab-design §5): toggled by its tab; it never
## holds the clock.
var _laws_screen: LawsScreen
var _report_popup: MissiveReportPopup
## Spy report ids waiting to open, oldest first (a new letter's id is always
## the newest, so appending keeps them in arrival order); the dialog opens
## them one at a time, on the seal of the one before.
var _pending_reports: Array = []
var _bottom_bar: BottomBar
var _news_ticker: NewsTicker
## The frame counter, top-right over every screen (owner 2026-09-30), shown
## by the menus' FPS row whatever DEV MODE says (owner 2026-10-10).
var _fps_counter: FpsCounter
var _info_screen: InfoScreen
var _bgm: AudioStreamPlayer
## The PROVINCES tab's state (user request 2026-09-09): root-owned so it
## survives moving between screens, applied to whichever screen's map shows.
var _height_view := false
var _manor_view := false
## The MILITARY tab's state (user request 2026-09-10), owned here for the
## same reason: the layer follows the player from screen to screen.
var _army_view := false
## Which map the panel shows (owner 2026-09-18: the 3D map is the default):
## the last result of _sync_map_view, never set by hand.
var _map3d_view := false
## Test/tool seam for "the pack has a built 3D scene": -1 asks the disk.
var _map3d_scene := -1

## The design viewport (project.godot window/size): all UI is authored
## against this and scaled to the player's screen by the canvas_items+expand
## stretch. The OS window may never shrink below it, or panels would clip.
const MIN_WINDOW_SIZE := Vector2i(1280, 720)

## The kept 3D world (Map3DWorldCache) outlives the screens, not the game:
## the showing screen's world is handed back first so the clear frees it
## (a world still lent would be kept by its view's own teardown, and leak).
func _exit_tree() -> void:
	if current_screen != null and current_screen.has_method("map3d_view") \
			and current_screen.map3d_view() != null:
		(current_screen.map3d_view() as Map3DView).release_world()
	Map3DWorldCache.clear()

## Whether the overlays are made one per process frame after the title shows
## (the launch black's loading wheel turns over the wait). The suite's pre-run
## hook and the tools clear it, so a test or a shot finds every overlay made by
## the end of _ready.
static var stepwise_overlays := true

## The overlays are all made (the title shows before they are).
signal overlays_ready

var _overlays_made := false

## The overlay steps in the order they were always made; each is one frame
## when stepwise. Heavy ones stand alone (measured, see the spec's Task 4).
const OVERLAY_STEPS: Array[StringName] = [&"_make_ledger", &"_make_war_room", &"_make_missive",
	&"_make_laws", &"_make_report_popup", &"_make_info", &"_make_bottom_bar", &"_make_news_ticker",
	&"_make_fps_counter", &"_build_pause_menu", &"_finish_overlays"]

## The step -> its scene, for the steps that read a big one (BootLoads asked for it).
const OVERLAY_SCENE_OF := {&"_make_ledger": "res://scenes/screens/ledger_screen.tscn",
	&"_make_war_room": "res://scenes/screens/war_room_screen.tscn",
	&"_make_missive": "res://scenes/screens/missive_screen.tscn",
	&"_make_laws": "res://scenes/screens/laws_screen.tscn"}

# --- Boot -------------------------------------------------------------------
# The launch, in order: the heavy art starts loading on worker threads; the
# window, theme, session wiring and saved settings are set; a frame later the
# title shows (the launch black's wheel turns over the wait); then the
# overlays are made one per frame. Nothing reign-related happens here: a reign
# enters only through the next section.

## The session this root runs: the one provided above it (a test, a tool),
## else its own, made before any child enters the tree (Session.of).
var session: Session

func _enter_tree() -> void:
	if session != null:
		return
	session = Session.of(self)
	if session == null:
		session = Session.new()
		add_child(session)
	Session.provide(self, session)

func _ready() -> void:
	if OS.get_environment("CC_FORCE_OFFLINE") != "1":
		# the player's files from before the user folder's rename
		UserDirMigration.copy_missing(UserDirMigration.legacy_dir(), OS.get_user_data_dir(),
			PackedStringArray(["save.json", "config.json", "settings.cfg"]))
	__prepare()
	if stepwise_overlays:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	__show_title()
	await __make_overlays()

## Everything the first frame needs, before any screen.
func __prepare() -> void:
	# the heavy art on worker threads first (BootLoads): the overlays' load()
	# then waits on threads running side by side, and the title's living map
	# opens once the world is in
	BootLoads.start(session.kernel.data, OVERLAY_SCENES)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Fit-any-screen guarantee: fullscreen scales the whole UI to the monitor
	# (stretch settings in project.godot); a windowed player cannot drag the
	# window smaller than the design size.
	get_window().min_size = MIN_WINDOW_SIZE
	# One game-wide Theme, inherited by every screen (see UiPalette).
	theme = UiPalette.build_theme()
	session.menu_requested.connect(toggle_pause_menu)
	session.on(&"decision", _on_battle_decision_changed)
	session.on(&"day_stopped", __on_day_stopped)
	__settings.load_saved(session.kernel.data.balance)
	__settings.changed.connect(__on_setting_changed)
	Intel.dev_all = __settings.dev_mode()

## The title, and the title's own curtain (and its wheel) takes the launch
## black over.
func __show_title() -> void:
	_switch_to(State.MENU)
	var black := get_node_or_null("PreMenuBlack")
	if black != null:
		black.queue_free()

## The overlays in OVERLAY_STEPS order: one per frame when stepwise (a scene
## still on its worker thread is waited for in frames), all at once otherwise.
## Ends with overlays_ready.
func __make_overlays() -> void:
	for step: StringName in OVERLAY_STEPS:
		if stepwise_overlays:
			await get_tree().process_frame
			while is_inside_tree() and OVERLAY_SCENE_OF.has(step) \
					and ResourceLoader.load_threaded_get_status(OVERLAY_SCENE_OF[step]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				await get_tree().process_frame
			if not is_inside_tree():
				return
		call(step)
	_overlays_made = true
	overlays_ready.emit()

## Whether every overlay is made (they come one per frame after the title shows).
func overlays_are_ready() -> bool:
	return _overlays_made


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
## open, the month's report, the missive badge.
func __reign_replaced(report: TickReport) -> void:
	_reset_reports()
	_pending_report = report
	refresh_missive_badge()

## The reign laid on the table: the title hands its map over; the opening
## narration (when `story` has beats) or the court; the matter waiting is
## announced; the map is laid from the title's last frame when the title
## swept into it.
func __lay_reign(story: Array = []) -> void:
	if current_screen is MainMenu:
		(current_screen as MainMenu).hand_over()
	if not story.is_empty():
		_switch_to(State.CONVERSATION)
		current_screen.start(story, _pending_report)
	else:
		_switch_to(State.COURT)
		current_screen.enter_court(_pending_report)
		_pending_report = null
	_announce_waiting_matter()
	_land_on_table()

## Take the Throne. The reign begins over two frames (owner 2026-10-10: no
## stall as the game opens): the campaign and its opening month are made in
## this one, under the title as it lies; the title hands its map over and the
## screen is laid in the next, so no single frame does both. It opens with the
## game background as a nameless narration beat (user ruling 2026-08-30) —
## and only that (owner 2026-10-02: 背景介绍之后，不要立即开始剧情): the
## council's matters then wait on the table by the seal until the player
## clicks that minister (audience_with).
func begin_new_reign() -> void:
	var claimed: bool = await __claim_entry()
	if not claimed:
		return
	# The reign and its opening month go in one step: the month runs only on a
	# reign that started (the kernel's next_tick does nothing without one).
	var started := {}
	session.send(&"start_campaign", [44], func(r: Kernel.Result) -> void: started["result"] = r)
	var opening: TickReport = await session.ask(&"next_tick")   # the opening month
	if started["result"] != Kernel.Result.OK:
		__entering = false
		if current_screen is MainMenu:
			current_screen.show_load_failed(CampaignMessages.text(started["result"], session.kernel.last_error_detail))
		return
	__reign_replaced(opening)
	await get_tree().process_frame
	__entering = false
	__lay_reign(OpeningNarration.beats(session.kernel.data))

## Continue the Chronicle: the save is read first (a missing one says so and
## the title stays), then the title leaves exactly as Take the Throne does —
## the sweep to the loaded reign's home, the map laid on the table (owner
## 2026-10-01). A save of another pack swaps the world under the title, so
## that one goes straight in. A decision still pending waits on the table with
## its presenter, as it does in play (owner 2026-10-02).
func continue_saved_reign() -> void:
	var claimed: bool = await __claim_entry()
	if not claimed:
		return
	__entering = false
	var pack := session.kernel.data.map_id
	var loaded: Kernel.Result = await session.ask(&"load_campaign", [session.save_path])
	if loaded != Kernel.Result.OK:
		if current_screen is MainMenu:
			current_screen.show_load_failed(CampaignMessages.text(loaded, session.kernel.last_error_detail))
		return
	__reign_replaced(null)
	var menu := current_screen as MainMenu
	if menu != null and session.kernel.data.map_id == pack and menu.leave(__lay_reign, session.kernel.state):
		return
	__lay_reign()

## Load Game from the pause menu: the court reconvenes on the loaded state,
## suggestions returning next tick; a decision still pending waits on the
## table with its presenter (owner 2026-10-02).
func load_saved_reign() -> void:
	var loaded: Kernel.Result = await session.ask(&"load_campaign", [session.save_path])
	if loaded != Kernel.Result.OK:
		_pause_status.text = CampaignMessages.text(loaded, session.kernel.last_error_detail)
		return
	_pause_menu.visible = false
	__reign_replaced(null)
	__lay_reign()

## Restart (R12): back to the title with a clean campaign and LLM seam.
func restart_reign() -> void:
	_reset_reports()
	_pending_report = null
	_pause_menu.visible = false
	session.send(&"restart")
	_switch_to(State.MENU)

## The news bar names who waits with the event on the table (owner
## 2026-10-02), once a month while it waits.
var _announced_event := ""
func _announce_waiting_matter() -> void:
	if session.kernel.state == null or session.kernel.state.pending_event.is_empty():
		return
	var key := "%d|%s" % [session.kernel.state.tick, String(session.kernel.state.pending_event.get("event_id", ""))]
	if key == _announced_event:
		return
	_announced_event = key
	var p := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	if p != "":
		session.publish_news("%s waits to put a matter before you." % session.kernel.state.characters[p].display_name)

## THE MAP LAID ON THE TABLE (owner 2026-10-01): from the title's last frame,
## when the title left through its sweep (Take the Throne or Continue the
## Chronicle); nothing otherwise.
func _land_on_table() -> void:
	var frame := MainMenu.landing_frame
	MainMenu.landing_frame = null
	var table_pieces: Array[Control] = [_bottom_bar, _news_ticker]
	var landing := TableLanding.play(self, current_screen, frame, table_pieces)
	if landing != null and _pause_menu != null:
		move_child(_pause_menu, get_child_count() - 1)


# --- Overlays ---------------------------------------------------------------
# The panels that live above whichever screen shows, made once (most at
# launch, OVERLAY_STEPS; a few on first use) and kept across screen swaps.
# Each is made by __new_overlay and placed by __place_overlay, which records
# what it does when the screen beneath it changes (its switch rule, used by
# _settle_overlay); the stacking order is _overlays_in_order.

## Overlay -> its switch rule, func(new_state: State).
var __on_switch: Dictionary = {}

## An overlay's scene instanced and named, hidden when `hidden`, not yet in the tree.
func __new_overlay(path: String, node_name := "", hidden := false) -> Node:
	var o: Node = load(path).instantiate()
	if node_name != "":
		o.name = node_name
	if hidden:
		o.visible = false
	return o

## Puts `o` in the tree with its switch rule (none: it is only raised) and
## settles it for the screen now showing.
func __place_overlay(o: Node, on_switch: Callable = Callable()) -> void:
	add_child(o)
	if on_switch.is_valid():
		__on_switch[o] = on_switch
	_settle_overlay(o, state)

func __shown_off_title(o: CanvasItem) -> Callable:
	return func(new_state: State) -> void: o.visible = new_state != State.MENU

## The overlays bottom to top: the stacking order every raise restores.
func _overlays_in_order() -> Array[Node]:
	return [_bottom_bar, _news_ticker, _info_screen, _ledger_screen, _war_room_screen,
		_missive_screen, _laws_screen, _recruitment_panel, _battle_encounter, _battle_panel, _battle_report_panel, _prisoner_panel, _character_dossier, _report_popup, _pause_menu]

## Puts the overlays back in their stacking order, topmost last.
func _raise_overlays() -> void:
	for o: Node in _overlays_in_order():
		if o != null:
			move_child(o, get_child_count() - 1)

## One overlay as a screen switch leaves it: its switch rule (shut, hidden,
## the bar shown off the title — see __place_overlay), then raised over the
## screens. A null overlay (not made yet) is skipped.
func _settle_overlay(o: Node, new_state: State) -> void:
	if o == null:
		return
	var rule: Callable = __on_switch.get(o, Callable())
	if rule.is_valid():
		rule.call(new_state)
	move_child(o, get_child_count() - 1)

## The battle panel stays over a switch while a decision is pending.
func __battle_panel_on_switch(_s: State) -> void:
	var pending: Dictionary = session.kernel.query(&"battle_view")["decision"]
	if pending.is_empty():
		_battle_panel.hide()

## The encounter closes with the old screen and reopens over the new one
## (not the title) while a decision is still pending.
func __battle_encounter_on_switch(new_state: State) -> void:
	_battle_encounter.hide()
	if new_state != State.MENU and not session.kernel.query(&"pending_decision").is_empty():
		_show_battle_decision(session.kernel.query(&"pending_decision"))

func _make_ledger() -> void:
	_ledger_screen = __new_overlay("res://scenes/screens/ledger_screen.tscn", "LedgerScreen")
	_ledger_screen.show_requested.connect(_on_ledger_show)
	_ledger_screen.closed.connect(_sync_map_view)
	__place_overlay(_ledger_screen, func(_s: State) -> void: _ledger_screen.close())
	get_viewport().size_changed.connect(_fit_ledger)

func _make_war_room() -> void:
	_war_room_screen = __new_overlay("res://scenes/screens/war_room_screen.tscn", "WarRoomScreen")
	_war_room_screen.closed.connect(_sync_map_view)
	_war_room_screen.closed.connect(_refresh_battle_encounter)
	__place_overlay(_war_room_screen, __war_room_on_switch)
	get_viewport().size_changed.connect(_fit_war_room)

## A screen switch shuts the room (the old column is gone: nothing to unroll
## over the new screen); its drafts are kept and the news says so (an event's
## switch never asks).
func __war_room_on_switch(_s: State) -> void:
	if _war_room_screen.visible and session.kernel.state != null and WarDrafts.any(session.kernel.state):
		session.publish_news("The war room's drafts are kept on the table.")
	_war_room_screen.close(false)

func _make_missive() -> void:
	_missive_screen = __new_overlay("res://scenes/screens/missive_screen.tscn", "MissiveScreen", true)
	_missive_screen.show_requested.connect(_on_missive_show)
	# the board shown marks every letter seen (owner 2026-10-10)
	_missive_screen.visibility_changed.connect(_mark_seen_if_shown)
	session.on(&"missives_seen", refresh_missive_badge.bind(false))
	__place_overlay(_missive_screen, func(_s: State) -> void: _missive_screen.visible = false)

func _make_laws() -> void:
	_laws_screen = __new_overlay("res://scenes/screens/laws_screen.tscn", "LawsScreen", true)
	__place_overlay(_laws_screen, func(_s: State) -> void: _laws_screen.close())

func _make_report_popup() -> void:
	_report_popup = __new_overlay("res://scenes/panels/missive_report_popup.tscn", "MissiveReportPopup", true)
	_report_popup.sealed.connect(_on_report_sealed)
	__place_overlay(_report_popup, __report_popup_on_switch)

## Only a switch to MENU forces the report shut (a reset already emptied
## _pending_reports there, or the campaign is being left outright): any other
## target (fix round 2) keeps an actively-open report visible — on_new_missives
## can open one and, in the very same stepped day, the tick can still roll a
## pending event into CONVERSATION, and that report must not vanish with
## nothing left in _pending_reports to reopen it.
func __report_popup_on_switch(new_state: State) -> void:
	if new_state == State.MENU:
		_report_popup.visible = false

func _make_info() -> void:
	_info_screen = __new_overlay("res://scenes/screens/info_screen.tscn", "InfoScreen")
	__place_overlay(_info_screen, func(_s: State) -> void: _info_screen.hide())

func _make_bottom_bar() -> void:
	_bottom_bar = __new_overlay("res://scenes/hud/bottom_bar.tscn", "BottomBar", true)
	_bottom_bar.tab_selected.connect(_on_bottom_tab)
	__place_overlay(_bottom_bar, __shown_off_title(_bottom_bar))

## The persistent transparent news strip (user request 2026-08-31): pinned
## just above the bottom tab bar on every gameplay screen; on THE WAR TABLE the
## slip lies between the bookmark groups.
func _make_news_ticker() -> void:
	_news_ticker = __new_overlay("res://scenes/hud/news_ticker.tscn", "NewsTicker", true)
	__place_overlay(_news_ticker, __shown_off_title(_news_ticker))
	_bottom_bar.slip_moved.connect(_news_ticker.place_on_table)

func _make_fps_counter() -> void:
	_fps_counter = load("res://scenes/hud/fps_counter.tscn").instantiate()
	add_child(_fps_counter)
	_fps_counter.visible = __settings.show_fps()

## The last step: what needs several overlays, the music, the canonical order.
func _finish_overlays() -> void:
	_make_battle_encounter()
	_battle_panel = __new_overlay("res://scenes/panels/battle_panel.tscn")
	add_child(_battle_panel)
	__on_switch[_battle_panel] = __battle_panel_on_switch
	_battle_panel.decision_selected.connect(_on_battle_decision_selected)
	_battle_panel.order_requested.connect(_on_battle_order)
	session.battle_view_requested.connect(_open_battle_for)
	session.on(&"revision", _refresh_battle_panel)
	_laws_screen.above = [_report_popup, _pause_menu]
	_start_bgm()
	_raise_overlays()

func _make_battle_encounter() -> void:
	if _battle_encounter == null:
		_battle_encounter = load("res://scenes/panels/battle_encounter_panel.tscn").instantiate()
	if _battle_encounter.is_inside_tree():
		return
	_battle_encounter.name = "BattleEncounterPanel"
	_battle_encounter.decision_selected.connect(_on_battle_decision_selected)
	_battle_encounter.deployment_requested.connect(_on_battle_deployment)
	add_child(_battle_encounter)
	__on_switch[_battle_encounter] = __battle_encounter_on_switch
	if not get_viewport().size_changed.is_connected(_fit_battle_encounter):
		get_viewport().size_changed.connect(_fit_battle_encounter)

func _fit_battle_encounter() -> void:
	if _battle_encounter == null or not _battle_encounter.visible \
			or current_screen == null or not current_screen.has_method("map_panel"):
		return
	var map: Control = current_screen.map_panel()
	if not map.item_rect_changed.is_connected(_fit_battle_encounter):
		map.item_rect_changed.connect(_fit_battle_encounter)
	_battle_encounter.center_on(map.get_global_rect())

func _on_battle_deployment() -> void:
	if not session.kernel.query(&"pending_decision").is_empty():
		toggle_war_room()

func _show_battle_decision(decision: Dictionary) -> void:
	if state == State.MENU or _battle_encounter == null or session.kernel.state == null:
		return
	decision = BattlePresentation.decision(session.kernel.data, session.kernel.state, decision)  # the session hands the raw pending decision
	var view: Dictionary = session.kernel.query(&"battle_view")
	if String(decision.get("kind", "")) == "battle_event":
		_battle_encounter.hide()
		_battle_panel.show_view(view, int(decision["battle_id"]))
	else:
		for battle: Dictionary in view["battles"]:
			if int(battle["id"]) == int(decision["battle_id"]):
				_battle_panel.hide()
				_battle_encounter.open(session.kernel.data, session.kernel.state, decision)
				_fit_battle_encounter()
	_raise_overlays()

func _on_battle_decision_selected(token: String, choice: String) -> void:
	var result: Dictionary = await session.ask(&"resolve_battle_decision", [token, choice])
	var view: Dictionary = session.kernel.query(&"battle_view")
	var pending: Dictionary = view["decision"]
	if not pending.is_empty():
		_show_battle_decision(pending)
		if result["status"] == "invalid": _battle_panel.show_result(result)
	else:
		_battle_encounter.hide()
		_battle_panel.hide()

func _open_battle_for(code: String) -> void:
	var view: Dictionary = session.kernel.query(&"battle_view")
	for battle: Dictionary in view["battles"]:
		for unit: Dictionary in battle["units"]:
			if unit["code"] == code:
				_battle_panel.show_view(view, int(battle["id"]))
				_raise_overlays()
				return

func _refresh_battle_panel() -> void:
	_battle_view_revision += 1
	if session.kernel.state != null:
		if _prisoner_panel != null and _prisoner_panel.visible:
			_prisoner_panel.show_view(session.kernel.query(&"battle_view").get("prisoners", {}))
		if _battle_report_panel != null and _battle_report_panel.visible:
			_battle_report_panel.show_view(session.kernel.query(&"battle_view"))
	if _battle_panel != null and _battle_panel.visible and session.kernel.state != null:
		_battle_panel.show_view(session.kernel.query(&"battle_view"), _battle_panel.battle_id())

func open_prisoners() -> void:
	if _prisoner_panel == null:
		_prisoner_panel = __new_overlay("res://scenes/panels/prisoner_panel.tscn")
		add_child(_prisoner_panel)
		__on_switch[_prisoner_panel] = func(_s: State) -> void: _prisoner_panel.hide()
		_prisoner_panel.action_requested.connect(_on_prisoner_action)
		_prisoner_panel.character_selected.connect(_open_character_record)
	_prisoner_panel.show_view(session.kernel.query(&"battle_view").get("prisoners", {}))
	_raise_overlays()

func open_battle_reports() -> void:
	if _battle_report_panel == null:
		_battle_report_panel = __new_overlay("res://scenes/panels/battle_report_panel.tscn")
		add_child(_battle_report_panel)
		__on_switch[_battle_report_panel] = func(_s: State) -> void: _battle_report_panel.hide()
	_battle_report_panel.show_view(session.kernel.query(&"battle_view"))
	_raise_overlays()

func _open_character_record(id: String) -> void:
	if _character_dossier == null:
		_character_dossier = __new_overlay("res://scenes/panels/character_dossier.tscn")
		add_child(_character_dossier)
		__on_switch[_character_dossier] = func(_s: State) -> void: _character_dossier.hide()
	_character_dossier.show_character(id)
	_raise_overlays()

func _on_prisoner_action(code: String, params: Dictionary) -> void:
	var result: Dictionary = await session.ask(&"try_execute", [ActionRequest.make(code, params)])
	_prisoner_panel.show_view(session.kernel.query(&"battle_view").get("prisoners", {}))
	_prisoner_panel.show_result(result)

func _on_battle_order(code: String, id: int, kind: String) -> void:
	var request_id := "battle-ui:%d:%d:%s" % [id, session.kernel.state.next_courier_id + 1, kind]
	var result: Dictionary = await session.ask(&"try_execute", [ActionRequest.make("BATTLE_ORDER", {"regiment": code, "battle_id": id, "kind": kind, "request_id": request_id})])
	_refresh_battle_panel()
	_battle_panel.show_result(result)

## The clock (owner 2026-09-13): at session.clock.speed, a day passes every
## time_day_seconds / speed. Works finish, the thirtieth day runs the tick,
## and an event that the tick rolls waits as its presenter's matter by the
## seal while time runs on (owner 2026-10-02: 玩家不点开的话，游戏照样继续). Real time lives here
## and nowhere lower: the kernel only ever sees advance_day.
## PLAY IS THE ONLY SWITCH (owner 2026-09-14): the clock runs on the council
## stage as well as the court, so nobody has to wave the ministers on before
## time will move.
var _king_bridge := KingMapBridge.new()

func _refresh_king_map() -> void:
	if session.kernel.state == null or current_screen == null or not current_screen.has_method("map3d_view"):
		return
	var view: Map3DView = current_screen.map3d_view()
	if view == null: return
	if not view.has_meta("king_orders_bound"):
		var menu := load("res://scenes/panels/king_order_menu.tscn").instantiate() as KingOrderMenu
		current_screen.add_child(menu)
		menu.follow(view, current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu,
			current_screen.find_child("SpyOrders", true, false) as SpyOrderMenu)
		view.set_meta("king_orders_bound", true)
	if int(view.get_meta("battle_snapshot_revision", -1)) != _battle_view_revision:
		view.apply_battle_snapshot(BattlePresentation.map_snapshot(session.kernel.data, session.kernel.state, session.kernel.data.resolve_realm("player_realm")))
		view.set_meta("battle_snapshot_revision", _battle_view_revision)
	var snapshot := _king_bridge.make(session.kernel.data, session.kernel.state, __settings.dev_mode())
	if int(view.get_meta("king_snapshot_revision", -1)) != _king_bridge.revision:
		view.call("apply_snapshot", snapshot)
		view.set_meta("king_snapshot_revision", _king_bridge.revision)

## The frame: the king's map, then the play clock while time may run.
func _process(delta: float) -> void:
	_refresh_king_map()
	if __time_may_run():
		session.clock.step(delta, __no_report_waiting, __on_day_ended)

## The play clock (session.clock): days run only through it.
func play_clock() -> PlayClock:
	return session.clock

## Time runs on the court or the conversation, on a running clock, with the
## pause menu shut and no spy's report open or waiting (a sealed one may still
## be flying to the tab): no time banks behind it, or the days it held back
## would all run the frame after its Seal (final review M6).
func __time_may_run() -> bool:
	if not state in [State.COURT, State.CONVERSATION] or session.kernel.state == null or session.clock.speed <= 0:
		return false
	if _pause_menu != null and _pause_menu.visible:
		return false
	return __no_report_waiting()

## Asked again before each day of a frame: a spy's arrival (on_new_missives)
## can leave a report waiting mid-loop, and no further day runs once it does
## (spec 2026-09-28 §2 — the two-spies-in-one-frame case).
func __no_report_waiting() -> bool:
	return _pending_reports.is_empty() and not _report_popup.visible

## One completed day, for the player: its news (dated the day that ended, not
## the one begun), its new letters, and on the month's end the report and the
## waiting matter.
func __on_day_ended(out: Dictionary) -> void:
	var notices: Dictionary = out["day_start"]
	var before := works_progress(notices)
	var missives_before := int(notices["missive_id"])
	NewsDate.dated_to(int(out["ended"]))
	# The news bar (owner 2026-09-14): a work's progress at each milestone,
	# then the day's own lines.
	announce_milestones(before, works_progress())
	for line: String in DayNews.lines(session.kernel.data, session.kernel.state, out):
		session.publish_news(line)
	var new_ids: Array = []
	for id in range(int(out.get("missives_from", missives_before)) + 1, session.kernel.state.next_missive_id + 1):
		new_ids.append(id)
	on_new_missives(new_ids)
	if bool(out["ticked"]):
		_pending_report = session.kernel.current_report
		announce_month(_pending_report)
		if not session.kernel.state.pending_event.is_empty():
			# The event WAITS on the table as its presenter's matter (owner
			# 2026-10-02: 统一改成由大臣头像提示): the screen stays, the
			# presenter's miniature is marked and the bubble rises under it;
			# a click on them brings it on. Time runs on — an unheard matter
			# never stops the clock (owner the same day: 玩家不点开的话，
			# 游戏照样继续); the kernel holds it, and any chapter beat behind
			# it, until it is heard.
			if current_screen != null and current_screen.has_method("council_handle"):
				var seal := current_screen.council_handle() as WaxSeal
				if seal != null:
					seal.nudge()
	NewsDate.dated_to(-1)

## The kernel stopped the day on an error: the news bar says so (the session holds
## the clock until the player restarts or loads).
func __on_day_stopped(error: String) -> void:
	session.publish_news("The day's resolution stopped: " + error)

## The kernel's `decision` event: the clock has already stopped for it (the session
## holds it, and a hold forgets the banked time); the encounter is redrawn.
func _on_battle_decision_changed(_decision: Dictionary) -> void:
	_refresh_battle_encounter()

func _refresh_battle_encounter() -> void:
	if _battle_encounter == null:
		return
	var decision: Dictionary = session.kernel.query(&"pending_decision")
	if state == State.MENU or decision.is_empty() \
			or (_war_room_screen != null and _war_room_screen.visible):
		_battle_encounter.hide()
		return
	_show_battle_decision(decision)

## Every work in progress's share done: "cell|building" -> 0..1.
func works_progress(snapshot: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	if session.kernel.state == null:
		return out
	var observed: GameState = session.kernel.state
	if not snapshot.is_empty():
		observed = GameState.new()
		observed.tick = int(snapshot["tick"])
		observed.day = int(snapshot["day"])
		observed.manor_works = snapshot["works"]
	for key: String in observed.manor_works:
		for w: Dictionary in observed.manor_works[key]:
			out["%s|%s" % [key, String(w["building"])]] = MapManors.work_progress(observed, int(key), String(w["building"]))
	return out

## A headline for every work that crossed a milestone (screens/ui/balance.csv
## news_build_milestone_1 and _2, owner: 30% and 70%) between two readings;
## completion has its own line.
func announce_milestones(before: Dictionary, now: Dictionary) -> void:
	var marks := [session.kernel.data.bal("news_build_milestone_1"), session.kernel.data.bal("news_build_milestone_2")]
	var keys: Array = now.keys()
	keys.sort()
	for key: String in keys:
		var was := float(before.get(key, 0.0))
		var is_now := float(now[key])
		for mark: float in marks:
			if was < mark and is_now >= mark and is_now < 1.0:
				var cell := int(key.get_slice("|", 0))
				var code := key.get_slice("|", 1)
				session.publish_news("The %s at %s is %d%% done." % [
					String((session.kernel.data.manor_buildings.get(code, {}) as Dictionary).get("label", code)).to_lower(),
					MapManors.label_of(session.kernel.data, cell), roundi(mark * 100.0)])

## The month's close as news: what the crown's treasury and the lord's purse
## took, and an event if one waits. (Other important news is a placeholder
## for now: this is where it will go.)
func announce_month(report: TickReport) -> void:
	if report == null:
		return
	var crown := 0.0
	var lord := 0.0
	for d in report.metric_deltas:
		match String(d["metric"]):
			"treasury":
				crown += float(d["delta"])
			"lord_gold":
				lord += float(d["delta"])
	session.publish_news("The month closes: the crown's treasury %+d gold, your purse %+d gold." % [roundi(crown), roundi(lord)])
	_announce_waiting_matter()

## Space pauses and resumes the game (owner 2026-09-30: 空格键可以暂停或者继续
## 游戏) on every screen of play — taken in _input, before a focused button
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
## that survives _switch_to's screen swaps). Its look is scenes/screens/pause_menu.tscn
## (owner 2026-10-02): the same window as the title's leather menu — the
## window leather, the width, the primary first row (owner 2026-09-30:
## 游戏开始的UI和游戏内的menu功能要一致); the settings rows and Quit, made here
## for both menus, stand before its status line.
func _build_pause_menu() -> void:
	_pause_menu = load("res://scenes/screens/pause_menu.tscn").instantiate()
	var col := _pause_menu.get_node("Panel/Col")
	(col.get_node("Resume") as Button).pressed.connect(toggle_pause_menu)
	(col.get_node("SaveGame") as Button).pressed.connect(_on_menu_save)
	(col.get_node("LoadGame") as Button).pressed.connect(load_saved_reign)
	(col.get_node("Restart") as Button).pressed.connect(restart_reign)
	_pause_status = col.get_node("Status")
	for b: Button in __settings.buttons() + [quit_button()]:
		col.add_child(b)
		col.move_child(b, _pause_status.get_index())
	__place_overlay(_pause_menu)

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
	_bgm.play()
	_bgm.stream_paused = not __settings.music_on()

# --- Settings ---------------------------------------------------------------
# The values, their file and the menu rows are GameSettings'; what a turned
# setting changes in the running game is here.

var __settings := GameSettings.new()

## The player's settings (the title's and the pause menu's rows).
func settings() -> GameSettings:
	return __settings

func __on_setting_changed(kind: String) -> void:
	match kind:
		"music":
			if _bgm != null:
				_bgm.stream_paused = not __settings.music_on()
		"fps":
			if _fps_counter != null:
				_fps_counter.visible = __settings.show_fps()
		"dev":
			_apply_dev_mode()
		"quality":
			# worn at once by the showing 3D map and the war room
			if current_screen != null and current_screen.has_method("map3d_view"):
				var v: Map3DView = current_screen.map3d_view()
				if v != null:
					v.set_quality(__settings.quality_here())
			if _war_room_screen != null:
				_war_room_screen.set_tier(__settings.quality_here())

## DEV MODE: the showing map follows at once, a map made later on its first
## sync; the LEDGER's fog lifts on its next snapshot.
func _apply_dev_mode() -> void:
	Intel.dev_all = __settings.dev_mode()
	if current_screen != null and current_screen.has_method("map3d_view"):
		var v: Map3DView = current_screen.map3d_view()
		if v != null:
			v.set_dev_mode(__settings.dev_mode())
	if _ledger_screen != null:
		_ledger_screen.refresh()

## Test seam.
func fps_counter() -> FpsCounter:
	return _fps_counter

## Test seam.
func bgm_player() -> AudioStreamPlayer:
	return _bgm

## Both menus' last row, the same words in both.
func quit_button() -> Button:
	var b := GameSettings.menu_button("Quit to Desktop", func() -> void: leave_war_room(get_tree().quit))
	b.name = "Quit"
	return b

func toggle_pause_menu() -> void:
	if state == State.MENU or _pause_menu == null:
		return
	_pause_status.text = ""
	_pause_menu.visible = not _pause_menu.visible

func pause_menu() -> Control:
	return _pause_menu

# --- The tools over the map --------------------------------------------------
# LEDGER, WAR ROOM, MISSIVE and LAWS lie over the map one at a time: each
# toggle passes the same door and puts the others (and the info screen) away.

## The door every tool but the room itself passes: not on the title, and out
## of the WAR ROOM first — when the room must ask, `retry` runs once it is left.
func __tool_door(retry: Callable) -> bool:
	if state == State.MENU:
		return false
	if _room_must_ask():
		leave_war_room(retry)
		return false
	return true

## Puts every tool but `keep` away, and the info screen.
func __step_aside_for(keep: Node) -> void:
	if keep != _missive_screen:
		_missive_screen.visible = false
	if keep != _laws_screen:
		_laws_screen.close()
	_info_screen.hide()
	if keep != _ledger_screen:
		_ledger_screen.close()
	if keep != _war_room_screen:
		_war_room_screen.close()

## LEDGER (spec 2026-09-30-ledger-ontology-design §6.1): the realm's ontology,
## laid exactly over the map panel so both columns keep their kinds; the map
## stops rendering underneath it and resumes when it closes. It sits below
## the pause menu, above screens.
func toggle_ledger() -> void:
	if not __tool_door(toggle_ledger):
		return
	__step_aside_for(_ledger_screen)
	if _ledger_screen.visible:
		_ledger_screen.close()
		return
	if current_screen == null or not current_screen.has_method("map_panel"):
		return
	var map: Control = current_screen.map_panel()
	# The map panel narrows for the council column and moves with the left
	# column: the LEDGER follows it (the connection dies with the screen).
	if not map.item_rect_changed.is_connected(_fit_ledger):
		map.item_rect_changed.connect(_fit_ledger)
	_fit_ledger()
	# The map stops rendering under the LEDGER. map3d_view() is null until the
	# map was first shown (and always in the suite, map3d_default 0), so the
	# view is put away directly rather than through set_map3d_view.
	var map_view: Map3DView = current_screen.map3d_view() if current_screen.has_method("map3d_view") else null
	if map_view != null:
		map_view.deactivate()
	_ledger_screen.open(current_screen.detail_panel())

func _fit_ledger() -> void:
	if current_screen == null or not current_screen.has_method("map_panel"):
		return
	var map: Control = current_screen.map_panel()
	_ledger_screen.position = map.global_position
	_ledger_screen.size = map.size

func ledger_screen() -> LedgerScreen:
	return _ledger_screen

## The one door out of the WAR ROOM (spec 2026-10-02-war-room-v2 §3.2):
## with drafts on the table the room asks first (Deploy / Discard / Keep /
## Stay); `then` runs once it is left — never if the player stays.
func leave_war_room(then: Callable) -> void:
	if _war_room_screen == null or not _war_room_screen.visible:
		if then.is_valid():
			then.call()
		return
	if session.kernel.state == null or not WarDrafts.any(session.kernel.state):
		_war_room_screen.close()
		if then.is_valid():
			then.call()
		return
	# the question must be seen: what lies over the room steps aside
	if _pause_menu != null and _pause_menu.visible:
		toggle_pause_menu()
	_missive_screen.visible = false
	_laws_screen.close()
	_war_room_screen.ask_leave(then)

## True when leaving the room must ask first: every door checks it and goes
## round through leave_war_room.
func _room_must_ask() -> bool:
	return _war_room_screen != null and _war_room_screen.visible and session.kernel.state != null \
		and WarDrafts.any(session.kernel.state)

## WAR ROOM (spec 2026-10-01-war-room-design §1): the plotting room, laid over
## the map panel like the LEDGER; the map stops rendering under it.
func toggle_war_room() -> void:
	if state == State.MENU:
		return
	if _war_room_screen.visible:
		leave_war_room(Callable())
		return
	__step_aside_for(_war_room_screen)
	if current_screen == null or not current_screen.has_method("map_panel"):
		return
	var map: Control = current_screen.map_panel()
	if not map.item_rect_changed.is_connected(_fit_war_room):
		map.item_rect_changed.connect(_fit_war_room)
	var wide := war_room_rect()
	var map_view: Map3DView = current_screen.map3d_view() if current_screen.has_method("map3d_view") else null
	# the screen as it lies now: the scroll covers it as it comes down
	var cover := WarScrollReveal.capture(get_viewport(), wide)
	if map_view != null:
		map_view.deactivate()
	# An aim armed on the map's own menu (piece, MARCH…) must not survive into
	# the room: both menus would hold one.
	var map_orders := current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu
	if map_orders != null:
		map_orders.withdraw_aim()
	# The room is laid over the map and the left column at once and comes down
	# over them like a hanging scroll (owner 2026-10-02: 从上往下的卷轴拉下来).
	_war_room_screen.position = wide.position
	_war_room_screen.size = wide.size
	_war_room_screen.open()
	_refresh_battle_encounter()
	WarScrollReveal.play(self, wide, cover, true, session.kernel.data.bal("war_unroll_s"), session.kernel.data.bal("war_unroll_roller_px"))

func _fit_war_room() -> void:
	if current_screen == null or not current_screen.has_method("map_panel"):
		return
	var r := war_room_rect()
	_war_room_screen.position = r.position
	_war_room_screen.size = r.size

## The WAR ROOM's rect (spec 2026-10-02-war-room-v2 §1.2): from the left
## column's left edge to the map's right edge, the map's height; the map's own
## rect on a screen without a left column.
func war_room_rect() -> Rect2:
	var map: Control = current_screen.map_panel()
	var r := Rect2(map.global_position, map.size)
	if current_screen.has_method("left_column"):
		var col: Control = current_screen.left_column()
		r = Rect2(Vector2(col.global_position.x, map.global_position.y),
			Vector2(map.global_position.x + map.size.x - col.global_position.x, map.size.y))
	return r

func war_room_screen() -> WarRoomScreen:
	return _war_room_screen

## An order that needs the map (LedgerScreen.show_requested): the LEDGER has
## already closed, and its `closed` ran _sync_map_view, which brought the map
## back before this centres it and opens the subject's card.
func _on_ledger_show(subject: Dictionary) -> void:
	_on_missive_show(subject)

## The Missive board overlay (spec 2026-09-28 §2): a screen of its own, like
## the LEDGER, toggled by its tab.
func missive_screen() -> MissiveScreen:
	return _missive_screen

func toggle_missives() -> void:
	if not __tool_door(toggle_missives):
		return
	__step_aside_for(_missive_screen)
	_missive_screen.visible = not _missive_screen.visible
	if _missive_screen.visible:
		# The frame must clear the active screen's own top bar (fix round 1
		# finding 5): it used to sit under the fixed 48 px margin alone.
		_missive_screen.set_top_inset(_active_top_bar_height())

## The active screen's own TopBar height, or 0.0 before one exists (MENU) —
## the Missive board's frame (fix round 1 finding 5) must never sit under it.
func _active_top_bar_height() -> float:
	if current_screen != null and current_screen.has_method("top_bar"):
		var tb: TopBar = current_screen.top_bar()
		if tb != null:
			return tb.bar_height()
	return 0.0

## The MISSIVE tab's badge: how many letters the player has not yet SEEN
## (owner 2026-10-10: 玩家看过了信息就不算新的了; MissiveLog.unseen). A letter
## landing calls it, so an OPEN board takes the letter in too (final review
## M4) and sees it — unless the board itself asked, having just redrawn.
func refresh_missive_badge(and_board := true) -> void:
	if session.kernel.state != null and missive_board_shown():
		session.send(&"mark_missives_seen")   # its signal comes back here once, then finds nothing new
	if _bottom_bar != null and session.kernel.state != null:
		_bottom_bar.set_badge("MISSIVE", MissiveLog.unseen(session.kernel.state))
	if and_board and _missive_screen != null and _missive_screen.visible and session.kernel.state != null:
		_missive_screen.refresh()
	if and_board and _war_room_screen != null and _war_room_screen.visible:
		_war_room_screen.refresh_board()

## Whether a Missive board is in front of the player: the overlay, or the
## WAR ROOM's easel faced (WarRoomScreen.facing_board).
func missive_board_shown() -> bool:
	if _missive_screen != null and _missive_screen.is_visible_in_tree():
		return true
	return _war_room_screen != null and _war_room_screen.facing_board()

func _mark_seen_if_shown() -> void:
	if _missive_screen.is_visible_in_tree():
		session.send(&"mark_missives_seen")

## A note on the WAR ROOM's easel (spec 2026-10-02-war-room-v2 §1.3): the
## Missive board opens on that letter OVER the room, which stays open, so
## closing the board returns to the easel.
func open_missive_over_war_room(id: int) -> void:
	_info_screen.hide()
	_laws_screen.close()
	_missive_screen.visible = true
	_missive_screen.set_top_inset(_active_top_bar_height())
	_missive_screen.select(id)

## LAWS (spec 2026-10-08-laws-tab-design §5): the laws screen over the map,
## a toggle like MISSIVE; the other overlays step aside. It holds no clock.
func toggle_laws() -> void:
	if not __tool_door(toggle_laws):
		return
	__step_aside_for(_laws_screen)
	if _laws_screen.visible:
		_laws_screen.close()
	else:
		_laws_screen.open()

func laws_screen() -> LawsScreen:
	return _laws_screen

## Test/tool seam.
func report_popup() -> MissiveReportPopup:
	return _report_popup

## Spy reports waiting to open, oldest first.
func pending_reports() -> Array:
	return _pending_reports

## The MISSIVE tab's own rect, for both the receipt and the seal flight.
func _missive_tab_rect() -> Rect2:
	return _bottom_bar.button("MISSIVE").get_global_rect()

## New letters from a day's step (spec 2026-09-28 §2): a spy's report stops the
## clock and opens the dialog (one at a time, in id order); a receipt or a
## monthly report flies a small envelope from the news bar and interrupts
## nothing. Nothing here ever restarts the clock.
func on_new_missives(ids: Array) -> void:
	for id: int in ids:
		var m := MissiveLog.find(session.kernel.state, id)
		if m.is_empty():
			continue
		if String(m["kind"]) == "spy":
			session.clock.set_speed(0)
			session.clock.forget_banked()  # a stop banks no time (final review M6)
			_pending_reports.append(id)
		else:
			if String(m["kind"]) == "monthly":
				# The writer titles it "Steward's report — <month>, Year N".
				session.publish_news("The steward's report for %s is in." % String(m["title"]).get_slice(" — ", 1))
			var from: Rect2 = _news_ticker.get_global_rect() if _news_ticker != null \
				else Rect2(get_viewport_rect().size * 0.5, Vector2.ZERO)
			EnvelopeFlight.fly(self, from, _missive_tab_rect(), false, session.kernel.data) \
				.landed.connect(refresh_missive_badge)
	if not _report_popup.visible:
		_next_report()

## Opens the oldest waiting report, if any; a sealed report calls back here.
## A restart or a fresh load (fix round 1) can leave a stale id queued whose
## letter no longer exists, or exists under a coincidentally-reused id in a
## brand new state — skip any id that does not resolve, and do nothing at all
## once the state itself is gone (a reset always clears _pending_reports too,
## but this guard holds even if a caller somehow doesn't).
func _next_report() -> void:
	if session.kernel.state == null:
		return
	while not _pending_reports.is_empty():
		var m := MissiveLog.find(session.kernel.state, int(_pending_reports.pop_front()))
		if not m.is_empty():
			# Centred on the map panel, not the window (spec §2, fix round 1
			# finding 4) — the active screen's own %MapPanel rect.
			if current_screen != null and current_screen.has_method("map_panel"):
				_report_popup.center_on(current_screen.map_panel().get_global_rect())
			# Play may have been pressed while the last one flew to the tab
			# (final review M6): a report always opens on a stopped clock.
			session.clock.set_speed(0)
			session.clock.forget_banked()
			_report_popup.open(m)
			session.send(&"mark_missives_seen", [int(m["id"])])   # seen in its dialog (owner 2026-10-10)
			return

## Seal (spec 2026-09-28 §2): the dialog shrinks into an envelope and flies to
## the tab, then the next waiting report (if any) opens.
func _on_report_sealed(from: Rect2) -> void:
	var f := EnvelopeFlight.fly(self, from, _missive_tab_rect(), true, session.kernel.data)
	f.landed.connect(func() -> void:
		refresh_missive_badge()
		_next_report())

## A restart, a load or a fresh campaign discards any spy report waiting or
## open (fix round 1, spec 2026-09-28 §2): its id may no longer exist in the
## new state, or a fresh state's own id could coincidentally collide with a
## stale pending one. Called from every handler that replaces session.kernel.state.
func _reset_reports() -> void:
	_pending_reports = []
	if _report_popup != null:
		_report_popup.visible = false

## Show on map (spec 2026-09-28 §2): the view looks at the letter's place and
## the left column opens its card, through the view's own signals.
func _on_missive_show(subject: Dictionary) -> void:
	if String(subject.get("kind", "")) == "ledger":
		_open_ledger_on(String(subject.get("code", "")))
		return
	if _room_must_ask():
		_missive_screen.visible = false   # the question is asked in the room, over nothing
		leave_war_room(_on_missive_show.bind(subject))
		return
	if _war_room_screen != null and _war_room_screen.visible:
		_war_room_screen.close(false)   # the board opened over the room: the place is on the map, not under the room (and the last frame is the board, not the room: no scroll)
		_sync_map_view()
	var view: Map3DView = current_screen.map3d_view() if current_screen != null and current_screen.has_method("map3d_view") else null
	if view == null:
		return
	view.look_at_pack(Vector2(float(subject["x"]), float(subject["y"])))
	match String(subject["kind"]):
		"manor":
			view.object_selected.emit({"title": MapManors.label_of(session.kernel.data, int(subject["cell"])),
				"obj": {"kind": "manor", "cell": int(subject["cell"])}})
		"province":
			view.province_selected.emit(String(subject["code"]))
		"burg":
			var code := String(subject["code"])
			view.object_selected.emit({"title": String((session.kernel.data.burgs.get(code, {}) as Dictionary).get("label", code)),
				"obj": {"kind": "burg", "code": code}})
		"regiment":  # a receipt: its regiment's card (final review M3)
			var code := String(subject["code"])
			if not Units.row(session.kernel.data, code, session.kernel.state).is_empty():
				var picked := {"kind": "army", "code": code}
				view.object_selected.emit({"title": MapObjects.label_of(session.kernel.data, picked), "obj": picked})

## An audit letter's "Open the LEDGER" (final review M1): the LEDGER opens
## on the cluster that holds the audited flow's type.
func _open_ledger_on(flow: String) -> void:
	if _room_must_ask():
		leave_war_room(_open_ledger_on.bind(flow))
		return
	if not _ledger_screen.visible:
		toggle_ledger()
	if not _ledger_screen.visible:
		return
	var cluster := String(Ledger.type_row(session.kernel.data, flow).get("cluster", ""))
	for c: Dictionary in session.kernel.data.ledger_clusters:
		if String(c["cluster"]) == cluster:
			_ledger_screen.set_lens(String(c["lens"]))
			break

## Bottom bar routing: MAP is the default view (close every overlay — the
## live world map sits in the court screen's middle zone, user ruling
## 2026-09-03), LEDGER, MISSIVE and LAWS toggle their screens, the rest open
## their info table.
func _on_bottom_tab(tab: String) -> void:
	if tab != "WAR ROOM" and _room_must_ask():
		leave_war_room(_on_bottom_tab.bind(tab))
		return
	match tab:
		"HEIGHTS":
			_info_screen.hide()
			_laws_screen.close()
			_ledger_screen.close()
			_war_room_screen.close()
			_missive_screen.visible = false
			set_height_view(not _height_view)
		"MANORS":
			_info_screen.hide()
			_laws_screen.close()
			_ledger_screen.close()
			_war_room_screen.close()
			_missive_screen.visible = false
			set_manor_view(not _manor_view)
		"LEDGER":
			_info_screen.hide()
			_missive_screen.visible = false
			toggle_ledger()
		"WAR ROOM":
			_info_screen.hide()
			_missive_screen.visible = false
			toggle_war_room()
		"MISSIVE":
			_info_screen.hide()
			toggle_missives()
		"LAWS":
			toggle_laws()
		_:
			_ledger_screen.close()
			_war_room_screen.close()
			_missive_screen.visible = false
			_laws_screen.close()
			_info_screen.show_tab(tab)

## Turn the relief view on or off everywhere (owner request 2026-09-12): the
## tab lights up and the current screen's map ramps the land by height. The
## default sheet stays flat — height is a layer you ask for, not a tint
## baked into the land.
func set_height_view(on: bool) -> void:
	_height_view = on
	if on and _manor_view:
		set_manor_view(false)
	if _bottom_bar != null:
		_bottom_bar.set_toggled("HEIGHTS", on)
	_sync_map_view()

func height_view() -> bool:
	return _height_view

## Turn the MANORS view on or off everywhere (MANOR_SYSTEM.md §6): the tab
## lights up, the map colours every manor by the house that holds it, and
## the screen's LEFT column lists the manors (the Manor Master), with each
## working manor's output badge on the map (ECONOMY was folded in, owner
## 2026-09-19). A theme like HEIGHTS, so lighting it puts that out, and it
## this.
func set_manor_view(on: bool) -> void:
	_manor_view = on
	if on:
		if _height_view:
			set_height_view(false)
	if _bottom_bar != null:
		_bottom_bar.set_toggled("MANORS", on)
	if current_screen != null and current_screen.has_method("set_manor_view"):
		current_screen.set_manor_view(on)
	_sync_map_view()

func manor_view() -> bool:
	return _manor_view

## The host in the current screen's LEFT column (the MILITARY tab that lit
## it is gone, owner 2026-09-27: the regiments are always on the map and the
## host opens from a regiment's card). Kept as the root's switch for it.
func set_army_view(on: bool) -> void:
	_army_view = on
	if current_screen != null and current_screen.has_method("set_military_view"):
		current_screen.set_military_view(on)

func army_view() -> bool:
	return _army_view

## The one rule for the map panel (the 2D map was deleted 2026-09-24): the
## 3D map is shown on every screen with a map, handed the theme and the
## counters; without a built scene it shows its notice naming build_pack.sh.
## balance map3d_default 0 holds it unloaded — the test suite does, since a
## headless run cannot render Terrain3D (tests/session_test.gd). Runs on every
## layer change and every screen swap.
func _sync_map_view() -> void:
	var on := session.kernel.data.bal("map3d_default") > 0.0
	_map3d_view = on and map3d_available()
	if current_screen != null and current_screen.has_method("set_map3d_theme"):
		var theme_name := "manors" if _manor_view else ("heights" if _height_view else "")
		current_screen.set_map3d_theme(theme_name, true)   # the regiments always show
	if current_screen != null and current_screen.has_method("set_map3d_view"):
		# The map stays put away under an open LEDGER (a theme, DEV MODE or a
		# screen swap must not wake it); the LEDGER's `closed` syncs it back.
		var covered := (_ledger_screen != null and _ledger_screen.visible) \
			or (_war_room_screen != null and _war_room_screen.visible)
		current_screen.set_map3d_view(on and not covered)
	_apply_dev_mode()

func map3d_available() -> bool:
	if _map3d_scene >= 0:
		return _map3d_scene == 1
	return Map3DView.has_scene(session.kernel.data.map_id)

## Test/tool seam: pretend the pack's 3D scene is (or is not) built.
func force_map3d_scene(has: bool) -> void:
	_map3d_scene = 1 if has else 0
	_sync_map_view()

func map3d_view() -> bool:
	return _map3d_view

## Tools only: keep the clock short of the month's end (tools/map3d/bench.gd
## runs the clock for real per-frame cost, but a completed month can roll a
## random event mid-bench, which stops the clock and swaps the screen to the
## council — freeing whatever the caller is timing). The kernel rolls the day back
## to 1 once it passes `day_ceiling` (session.hold_day_before_month_end — the
## state is the kernel's to write); the root forgets its own accumulated clock
## seconds with it.
func hold_clock_before_month_end(day_ceiling: int) -> void:
	session.send(&"hold_day_before_month_end", [day_ceiling], func(rolled: bool) -> void:
		if rolled:
			session.clock.forget_banked())

func bottom_bar() -> BottomBar:
	return _bottom_bar

func news_ticker() -> NewsTicker:
	return _news_ticker

func info_screen() -> InfoScreen:
	return _info_screen

func _on_menu_save() -> void:
	if session.kernel.state == null:
		_pause_status.text = "No realm to preserve."
		return
	_pause_status.text = "The realm is preserved." if session.save_campaign(session.save_path) \
		else "The scribes failed us."

func _switch_to(new_state: State) -> void:
	if current_screen != null:
		# the old screen dies at the frame's end, the new one loads now: its
		# 3D world goes back to Map3DWorldCache first, to be re-parented
		if current_screen.has_method("map3d_view") and current_screen.map3d_view() != null:
			(current_screen.map3d_view() as Map3DView).release_world()
		current_screen.queue_free()
		current_screen = null
	state = new_state
	match new_state:
		State.MENU:
			current_screen = MENU_SCENE.instantiate()
			current_screen.start_requested.connect(begin_new_reign)
			current_screen.load_requested.connect(continue_saved_reign)
			current_screen.settings = __settings.buttons()
			current_screen.quit = quit_button()
		State.CONVERSATION:
			current_screen = CONVERSATION_SCENE.instantiate()
			current_screen.finished.connect(_on_conversation_finished)
			current_screen.audience_requested.connect(audience_with)
		State.COURT:
			current_screen = COURT_SCENE.instantiate()
			current_screen.audience_requested.connect(audience_with)
	add_child(current_screen)
	if current_screen.has_method("military_panel"):
		current_screen.military_panel().recruitment_requested.connect(open_recruitment)
		current_screen.military_panel().prisoners_requested.connect(open_prisoners)
		current_screen.military_panel().battle_reports_requested.connect(open_battle_reports)
	if current_screen != null and current_screen.has_method("set_military_view"):
		current_screen.set_military_view(_army_view)
	_sync_map_view()
	# Overlays stay above screens across swaps: bottom bar, then info and
	# the LEDGER, with the pause menu topmost.
	for o: Node in _overlays_in_order():
		_settle_overlay(o, new_state)
	_refresh_battle_encounter()

## An audience with councillor `id` from the court (owner 2026-10-02: a click
## on their miniature by the seal): the conversation stage opens on them —
## their own matter from this month's report if they have one (then they are
## heard), else they greet the crown — and the player is taken to where they
## stand. Waving them on returns to the court.
func audience_with(id: String) -> void:
	if session.kernel.state == null or not session.kernel.state.characters.has(id):
		return
	if _room_must_ask():
		leave_war_room(audience_with.bind(id))
		return
	var c: Character = session.kernel.state.characters[id]
	var beats: Array = []
	# The event waiting on the table is the presenter's matter (owner
	# 2026-10-02): it stands in the window first, their own matter after.
	if not session.kernel.state.pending_event.is_empty() and id == ConversationBeats.event_presenter(session.kernel.state, session.kernel.data):
		beats.append({"kind": "event", "portrait_id": "round_table",
			"speaker": "The Council", "event": session.kernel.state.pending_event.duplicate(true)})
	if session.kernel.current_report != null:
		for b: Dictionary in ConversationBeats.build(session.kernel.current_report, session.kernel.state, session.kernel.data):
			if String(b.get("kind", "")) == "minister" and String(b.get("portrait_id", "")) == id:
				beats.append(b)
	if beats.is_empty():
		beats.append({"kind": "minister", "portrait_id": id, "speaker": c.display_name,
			"text": TemplateVoicer.line_for(session.kernel.data, "audience_open", c.traits, session.kernel.state.tick),
			"suggestions": []})
	_pending_report = null
	_switch_to(State.CONVERSATION)
	var stage := current_screen as ConversationScene
	stage.seek(id, String(beats[0]["kind"]) != "event")
	stage.start(beats, session.kernel.current_report if session.kernel.current_report != null else TickReport.new())

## The conversation stage already spoke the event/concerns/pitches/outcomes
## (spec §3, R2); COURT re-entered after it shows only the order-bar state
## (metrics + suggestions), not a re-rendered briefing/outcome transcript.
func _on_conversation_finished() -> void:
	_switch_to(State.COURT)
	current_screen.enter_court(_pending_report)
	_pending_report = null


## The paid recruitment window is created only when the host asks for it.
func open_recruitment() -> void:
	if _recruitment_panel == null:
		_recruitment_panel = __new_overlay("res://scenes/panels/army_recruitment_panel.tscn")
		add_child(_recruitment_panel)
		__on_switch[_recruitment_panel] = func(_s: State) -> void: _recruitment_panel.close()
		_recruitment_panel.above.append(_report_popup)
		_recruitment_panel.above.append(_pause_menu)
		_laws_screen.above.append(_recruitment_panel)
	_recruitment_panel.open()
	_raise_overlays()

func recruitment_panel() -> Control:
	return _recruitment_panel
