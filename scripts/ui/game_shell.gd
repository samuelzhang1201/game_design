class_name GameShell
extends Control
## The in-game shell (layer 3): everything a reign's screens stand in.
## It makes the overlays and keeps their stacking, switches the screens, routes the
## bottom bar, holds the map view switches and opens audiences; its components do the
## rest: the tools over the map (`tools`, ShellTools), the battles (`battles`,
## ShellBattles), the day's news and the clock's gate (`day`, ShellDay), the spy
## reports (`reports`, ShellReports) and the chapter's cards (`cards`, ShellCards). It runs under the flow, GameRoot
## (scripts/app/game_root.gd), which extends it: the flow says which top-level
## state the game is in, and the shell never names it (its hooks, at the end).


## Time runs on the clock in COURT and CONVERSATION; there is no end-turn screen.
enum State {MENU, CONVERSATION, COURT}

const MENU_SCENE := preload("res://scenes/screens/main_menu.tscn")
const CONVERSATION_SCENE := preload("res://scenes/screens/conversation.tscn")
const COURT_SCENE := preload("res://scenes/screens/court.tscn")

## The overlays made at launch and the first screen's panels, read on
## worker threads (BootLoads).
const OVERLAY_SCENES := ["res://scenes/screens/ledger_screen.tscn", "res://scenes/screens/war_room_screen.tscn",
	"res://scenes/screens/missive_screen.tscn", "res://scenes/screens/laws_screen.tscn",
	"res://scenes/panels/missive_report_popup.tscn", "res://scenes/screens/info_screen.tscn",
	"res://scenes/hud/bottom_bar.tscn", "res://scenes/hud/news_ticker.tscn", "res://scenes/screens/pause_menu.tscn",
	# and the first screen's panels, made as the reign begins
	"res://scenes/panels/country_panel.tscn", "res://scenes/panels/realm_dashboard.tscn",
	"res://scenes/panels/military_panel.tscn", "res://scenes/panels/map_detail_panel.tscn"]

var state: State = State.MENU
var current_screen: Control
var _pause_menu: Control
var _graphics_page: GraphicsPage  ## null until it is first opened
var _ledger_screen: LedgerScreen
var _war_room_screen: WarRoomScreen
var _missive_screen: MissiveScreen
var _recruitment_panel: Control
## The laws: toggled by its tab; it never
## holds the clock.
var _laws_screen: LawsScreen
var _report_popup: MissiveReportPopup
## The spy reports waiting to open (ShellReports).
var reports := ShellReports.new(self)
## The battles' panels, the prisoners, the reports and a man's record (ShellBattles).
var battles := ShellBattles.new(self)
## The clock's gate and the day's and the month's news (ShellDay).
var day := ShellDay.new(self)
## The chapter's full-screen cards over the court (ShellCards).
var cards := ShellCards.new(self)
## The tools over the map and their door (ShellTools).
var tools := ShellTools.new(self)
var _bottom_bar: BottomBar
var _news_ticker: NewsTicker
## The frame counter, top-right over every screen, shown
## by the menus' FPS row whatever DEV MODE says.
var _fps_counter: FpsCounter
var _info_screen: InfoScreen
## The HEIGHTS and MANORS tabs' states, owned here so they
## survive moving between screens, applied to whichever screen's map shows.
var _height_view := false
var _manor_view := false
## Whether the army layer is on, owned here for the
## same reason: the layer follows the player from screen to screen.
var _army_view := false
## Which map the panel shows (the 3D map is the default):
## the last result of sync_map_view, never set by hand.
var _map3d_view := false
## Test/tool seam for "the pack has a built 3D scene": -1 asks the disk.
var _map3d_scene := -1

## Whether the overlays are made one per process frame after the title shows
## (the launch black's loading wheel turns over the wait). The suite's pre-run
## hook and the tools clear it, so a test or a shot finds every overlay made by
## the end of _ready.
static var stepwise_overlays := true

## The overlays are all made (the title shows before they are).
signal overlays_ready

var _overlays_made := false

## The overlay steps in the order they were always made; each is one frame
## when stepwise. Heavy ones stand alone (measured).
func overlay_steps() -> Array[Callable]:
	return [_make_ledger, _make_war_room, _make_missive, _make_laws, _make_report_popup, _make_info,
		_make_bottom_bar, _make_news_ticker, _make_fps_counter, _build_pause_menu, _finish_overlays]

# --- Boot -------------------------------------------------------------------
# The launch, in order: the window, theme, session wiring and saved settings are
# set; a frame later the title shows (the launch black's wheel turns over the
# wait) and the heavy art starts loading on worker threads (BootLoads); when all
# of it is in, the overlays are made one per frame. Nothing reign-related happens here: a reign
# enters only through the next section.

## The session this root runs: the one provided above it (a test, a tool),
## else its own, made before any child enters the tree (Session.of).
var session: Session

## The overlays in overlay_steps() order: one per frame when stepwise, all at once
## otherwise. The flow calls it when nothing is loading on a worker thread (BootLoads).
## Ends with overlays_ready.
func make_overlays() -> void:
	for step: Callable in overlay_steps():
		if stepwise_overlays:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		step.call()
	_overlays_made = true
	overlays_ready.emit()

## Whether every overlay is made (they come one per frame after the title shows).
func overlays_are_ready() -> bool:
	return _overlays_made


# --- Overlays ---------------------------------------------------------------
# The panels that live above whichever screen shows, made once (most at
# launch, overlay_steps(); a few on first use) and kept across screen swaps.
# Each is made by new_overlay and placed by place_overlay, which records
# what it does when the screen beneath it changes (its switch rule, used by
# _settle_overlay); the stacking order is _overlays_in_order.

## Overlay -> its switch rule, func(new_state: State).
var __on_switch: Dictionary = {}

## An overlay's scene instanced and named, hidden when `hidden`, not yet in the tree.
func new_overlay(path: String, node_name := "", hidden := false) -> Node:
	var o: Node = load(path).instantiate()
	if node_name != "":
		o.name = node_name
	if hidden:
		o.visible = false
	return o

## Records `rule`, func(new_state: State), as what `o` does when the screen
## beneath it changes (an overlay made on first use, already in the tree).
func set_switch_rule(o: Node, rule: Callable) -> void:
	__on_switch[o] = rule

## Puts `o` in the tree with its switch rule (none: it is only raised) and
## settles it for the screen now showing.
func place_overlay(o: Node, on_switch: Callable = Callable()) -> void:
	add_child(o)
	if on_switch.is_valid():
		set_switch_rule(o, on_switch)
	_settle_overlay(o, state)

func __shown_off_title(o: CanvasItem) -> Callable:
	return func(new_state: State) -> void: o.visible = new_state != State.MENU

## The overlays bottom to top: the stacking order every raise restores.
func _overlays_in_order() -> Array[Node]:
	return [_bottom_bar, _news_ticker, battles.strip, battles.orders, _info_screen, _ledger_screen, _war_room_screen,
		_missive_screen, _laws_screen, _recruitment_panel, battles.encounter, battles.parley, battles.tactics, battles.panel, battles.report_panel, battles.prisoner_panel, battles.dossier, cards.card(), _report_popup, _pause_menu, _graphics_page]

## Puts the overlays back in their stacking order, topmost last.
func raise_overlays() -> void:
	for o: Node in _overlays_in_order():
		if o != null:
			move_child(o, get_child_count() - 1)

## `o` over the screens, and over it again what stands above it in the order.
func raise_from(o: Node) -> void:
	var order := _overlays_in_order()
	for above: Node in order.slice(order.find(o)):
		if above != null:
			move_child(above, get_child_count() - 1)

## Whether something stands over the reign's screen that the player reads, answers or works in: any
## overlay but those that always lie beside the map, a report still to open, a battle's question
## (its window may be put away for a look at the field), or the map on its way to the table.
func is_covered() -> bool:
	var beside: Array[Node] = [_bottom_bar, _news_ticker, battles.strip, battles.orders]
	return _overlays_in_order().any(func(o: Node) -> bool: return o != null and not o in beside and (o as CanvasItem).visible) \
		or not reports.none_waiting() or not session.kernel.query(&"pending_decision").is_empty() \
		or get_children().any(func(o: Node) -> bool: return o is TableLanding)

## One overlay as a screen switch leaves it: its switch rule (shut, hidden,
## the bar shown off the title — see place_overlay), then raised over the
## screens. A null overlay (not made yet) is skipped.
func _settle_overlay(o: Node, new_state: State) -> void:
	if o == null:
		return
	var rule: Callable = __on_switch.get(o, Callable())
	if rule.is_valid():
		rule.call(new_state)
	move_child(o, get_child_count() - 1)


func _make_ledger() -> void:
	_ledger_screen = new_overlay("res://scenes/screens/ledger_screen.tscn", "LedgerScreen")
	_ledger_screen.show_requested.connect(tools.on_ledger_show)
	_ledger_screen.closed.connect(sync_map_view)
	_ledger_screen.ask_requested.connect(tools.on_ledger_ask)
	_ledger_screen.host_requested.connect(tools.on_ledger_host)
	_ledger_screen.person_requested.connect(battles.open_character_record)
	place_overlay(_ledger_screen, func(_s: State) -> void: _ledger_screen.close())
	get_viewport().size_changed.connect(tools.fit_ledger)

func _make_war_room() -> void:
	_war_room_screen = new_overlay("res://scenes/screens/war_room_screen.tscn", "WarRoomScreen")
	_war_room_screen.closed.connect(sync_map_view)
	_war_room_screen.closed.connect(battles.refresh_encounter)
	place_overlay(_war_room_screen, tools.war_room_on_switch)
	get_viewport().size_changed.connect(tools.fit_war_room)


func _make_missive() -> void:
	_missive_screen = new_overlay("res://scenes/screens/missive_screen.tscn", "MissiveScreen", true)
	_missive_screen.show_requested.connect(tools.on_missive_show)
	_missive_screen.result_requested.connect(battles.open_result)
	# the board shown marks every letter seen
	_missive_screen.visibility_changed.connect(tools.mark_seen_if_shown)
	session.on(&"missives_seen", tools.refresh_missive_badge.bind(false))
	place_overlay(_missive_screen, func(_s: State) -> void: _missive_screen.visible = false)

func _make_laws() -> void:
	_laws_screen = new_overlay("res://scenes/screens/laws_screen.tscn", "LawsScreen", true)
	place_overlay(_laws_screen, func(_s: State) -> void: _laws_screen.close())

func _make_report_popup() -> void:
	_report_popup = new_overlay("res://scenes/panels/missive_report_popup.tscn", "MissiveReportPopup", true)
	_report_popup.sealed.connect(reports.on_sealed)
	place_overlay(_report_popup, __report_popup_on_switch)

## Only a switch to MENU forces the report shut (a reset already emptied
## ShellReports.pending there, or the campaign is being left outright): any other
## target keeps an actively-open report visible — on_new_missives
## can open one and, in the very same stepped day, the tick can still roll a
## pending event into CONVERSATION, and that report must not vanish with
## nothing left in ShellReports.pending to reopen it.
func __report_popup_on_switch(new_state: State) -> void:
	if new_state == State.MENU:
		_report_popup.visible = false

func _make_info() -> void:
	_info_screen = new_overlay("res://scenes/screens/info_screen.tscn", "InfoScreen")
	place_overlay(_info_screen, func(_s: State) -> void: _info_screen.hide())

func _make_bottom_bar() -> void:
	_bottom_bar = new_overlay("res://scenes/hud/bottom_bar.tscn", "BottomBar", true)
	_bottom_bar.tab_selected.connect(_on_bottom_tab)
	place_overlay(_bottom_bar, __shown_off_title(_bottom_bar))

## The persistent transparent news strip: pinned
## just above the bottom tab bar on every gameplay screen; on THE WAR TABLE the
## slip lies between the bookmark groups.
func _make_news_ticker() -> void:
	_news_ticker = new_overlay("res://scenes/hud/news_ticker.tscn", "NewsTicker", true)
	place_overlay(_news_ticker, __shown_off_title(_news_ticker))
	_bottom_bar.slip_moved.connect(_news_ticker.place_on_table)

func _make_fps_counter() -> void:
	_fps_counter = load("res://scenes/hud/fps_counter.tscn").instantiate()
	add_child(_fps_counter)
	_fps_counter.visible = game_settings.show_fps()

## The last step: what needs several overlays, then the canonical order.
func _finish_overlays() -> void:
	battles.make_encounter()
	battles.make_parley()
	battles.make_tactics()
	battles.make_panel()
	battles.make_strip()
	_laws_screen.above = [_report_popup, _pause_menu]
	raise_overlays()


# --- Settings ---------------------------------------------------------------
# The values, their file and the menu rows are GameSettings'; what a turned
# setting changes in the running game is here.

var game_settings := GameSettings.new()

## The player's settings (the title's and the pause menu's rows).
func settings() -> GameSettings:
	return game_settings

## Test seam.
func fps_counter() -> FpsCounter:
	return _fps_counter

# --- The tools over the map --------------------------------------------------
# LEDGER, WAR ROOM, MISSIVE and LAWS lie over the map one at a time: each
# toggle passes the same door and puts the others (and the info screen) away.


func ledger_screen() -> LedgerScreen:
	return _ledger_screen


func war_room_screen() -> WarRoomScreen:
	return _war_room_screen


## The Missive board overlay: a screen of its own, like
## the LEDGER, toggled by its tab.
func missive_screen() -> MissiveScreen:
	return _missive_screen


func laws_screen() -> LawsScreen:
	return _laws_screen

## Test/tool seam.
func report_popup() -> MissiveReportPopup:
	return _report_popup


## Bottom bar routing: HEIGHTS and MANORS switch the map's view (closing
## every overlay); LEDGER, WAR ROOM, MISSIVE and LAWS toggle their screens;
## the rest open their info table.
func _on_bottom_tab(tab: String) -> void:
	if tab != "WAR ROOM" and tools.room_must_ask():
		tools.leave_war_room(_on_bottom_tab.bind(tab))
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
			tools.toggle_ledger()
		"WAR ROOM":
			_info_screen.hide()
			_missive_screen.visible = false
			tools.toggle_war_room()
		"MISSIVE":
			_info_screen.hide()
			tools.toggle_missives()
		"LAWS":
			tools.toggle_laws()
		_:
			_ledger_screen.close()
			_war_room_screen.close()
			_missive_screen.visible = false
			_laws_screen.close()
			_info_screen.show_tab(tab)

## Turn the relief view on or off everywhere: the
## tab lights up and the current screen's map ramps the land by height. The
## default sheet stays flat — height is a layer you ask for, not a tint
## baked into the land.
func set_height_view(on: bool) -> void:
	_height_view = on
	if on and _manor_view:
		set_manor_view(false)
	if _bottom_bar != null:
		_bottom_bar.set_toggled("HEIGHTS", on)
	sync_map_view()

func height_view() -> bool:
	return _height_view

## Turn the MANORS view on or off everywhere (MANOR_SYSTEM.md §6): the tab
## lights up, the map colours every manor by the house that holds it, and
## the screen's LEFT column lists the manors (the Manor Master), with each
## working manor's output badge on the map (ECONOMY is folded in).
## A theme like HEIGHTS, so lighting it puts that out, and it
## this.
func set_manor_view(on: bool) -> void:
	_manor_view = on
	if on:
		if _height_view:
			set_height_view(false)
	if _bottom_bar != null:
		_bottom_bar.set_toggled("MANORS", on)
	if current_screen is CourtScreen:
		(current_screen as CourtScreen).set_manor_view(on)
	sync_map_view()

func manor_view() -> bool:
	return _manor_view

## Take the player to a manor: the MANORS layer lit and its card open.
func show_manor(cell: int) -> void:
	set_manor_view(true)
	if current_screen is CourtScreen:
		(current_screen as CourtScreen).show_manor(cell)

## The host in the current screen's LEFT column (the regiments are always on
## the map and the host opens from a regiment's card): the root's switch for it.
func set_army_view(on: bool) -> void:
	_army_view = on
	if reign_screen() != null:
		reign_screen().set_military_view(on)

func army_view() -> bool:
	return _army_view

## The one rule for the map panel: the 3D map is shown on every screen with a map, handed the theme and the
## counters; without a built scene it shows its notice naming build_pack.sh.
## balance map3d_default 0 holds it unloaded — the test suite does, since a
## headless run cannot render Terrain3D (tests/session_test.gd). Runs on every
## layer change and every screen swap.
func sync_map_view() -> void:
	var on := session.kernel.data.bal("map3d_default") > 0.0
	_map3d_view = on and map3d_available()
	var screen := reign_screen()
	if screen != null:
		var theme_name := "manors" if _manor_view else ("heights" if _height_view else "")
		screen.set_map3d_theme(theme_name, true)   # the regiments always show
	if screen != null:
		# The map stays put away under an open LEDGER (a theme, DEV MODE or a
		# screen swap must not wake it); the LEDGER's `closed` syncs it back.
		var covered := (_ledger_screen != null and _ledger_screen.visible) \
			or (_war_room_screen != null and _war_room_screen.visible)
		screen.set_map3d_view(on and not covered)
	_apply_dev_mode()

func map3d_available() -> bool:
	if _map3d_scene >= 0:
		return _map3d_scene == 1
	return Map3DView.has_scene(session.kernel.data.map_id)

## Test/tool seam: pretend the pack's 3D scene is (or is not) built.
func force_map3d_scene(has: bool) -> void:
	_map3d_scene = 1 if has else 0
	sync_map_view()

func map3d_view() -> bool:
	return _map3d_view


func bottom_bar() -> BottomBar:
	return _bottom_bar

func news_ticker() -> NewsTicker:
	return _news_ticker

func info_screen() -> InfoScreen:
	return _info_screen

## The pause menu (made by the flow, GameRoot), or null before it is.
func pause_menu() -> Control:
	return _pause_menu

## The Graphics page of the settings, or null before its first opening.
func graphics_page() -> GraphicsPage:
	return _graphics_page

## The showing screen when it is one of a reign's (the court, the conversation
## stage), else null (the title, or between screens).
func reign_screen() -> ReignScreen:
	return current_screen as ReignScreen

func _switch_to(new_state: State) -> void:
	if current_screen != null:
		# the old screen dies at the frame's end, the new one loads now: its
		# 3D world goes back to Map3DWorldCache first, to be re-parented
		if reign_screen() != null and reign_screen().map3d_view() != null:
			reign_screen().map3d_view().release_world()
		# the title's goes whole to the reign's first screen, which takes it as it is made
		if current_screen is MainMenu and new_state != State.MENU:
			(current_screen as MainMenu).hand_over()
		current_screen.queue_free()
		current_screen = null
	state = new_state
	match new_state:
		State.MENU:
			var menu := MENU_SCENE.instantiate() as MainMenu
			_wire_title(menu)
			menu.settings = game_settings.buttons()
			menu.quit = quit_button()
			current_screen = menu
		State.CONVERSATION:
			var stage := CONVERSATION_SCENE.instantiate() as ConversationScene
			stage.finished.connect(_on_conversation_finished)
			stage.manor_requested.connect(show_manor)
			stage.audience_requested.connect(audience_with)
			current_screen = stage
		State.COURT:
			var court := COURT_SCENE.instantiate() as CourtScreen
			court.audience_requested.connect(audience_with)
			current_screen = court
	add_child(current_screen)
	var screen := reign_screen()
	if screen != null:
		screen.military_panel().recruitment_requested.connect(open_recruitment)
		screen.military_panel().prisoners_requested.connect(battles.open_prisoners)
		screen.military_panel().battle_reports_requested.connect(battles.open_reports)
		screen.detail_panel().person_requested.connect(battles.open_character_record)
		screen.set_military_view(_army_view)
	sync_map_view()
	# Overlays stay above screens across swaps: bottom bar, then info and
	# the LEDGER, with the pause menu topmost.
	for o: Node in _overlays_in_order():
		_settle_overlay(o, new_state)
	battles.refresh_encounter()

## An audience with councillor `id` (a click on their miniature by the seal):
## they are heard — their own matter from this month's report if they have one,
## else they greet the crown — and the player is taken to where they stand.
## From the court the conversation stage opens on them, and waving them on
## returns to it. A stage already open takes their matter up next. While an
## event, a debate or the narration holds the stage only the event's presenter is heard,
## on a stage of their own.
func audience_with(id: String) -> void:
	if session.kernel.state == null or not session.kernel.state.characters.has(id):
		return
	var stage := current_screen as ConversationScene
	if stage != null and stage.authored_scene_on() \
			and id != ConversationBeats.event_presenter(session.kernel.state, session.kernel.data):
		return
	if tools.room_must_ask():
		tools.leave_war_room(audience_with.bind(id))
		return
	var c: Character = session.kernel.state.characters[id]
	var beats: Array[ConversationBeats.Beat] = []
	# The event waiting on the table is the presenter's matter:
	# it stands in the window first, their own matter after.
	if session.kernel.state.pending_event != null and id == ConversationBeats.event_presenter(session.kernel.state, session.kernel.data):
		beats.append(ConversationBeats.OfEvent.of(session.kernel.state.pending_event))
	# Then the quarrel they have a part in: both come to the sheet for it.
	var debate := CouncilDebates.standing(session.kernel.state)
	if debate != null and debate.has(id):
		beats.append_array(ConversationBeats.of_debate(debate))
	if session.kernel.current_report != null:
		for b in ConversationBeats.build(session.kernel.current_report, session.kernel.state, session.kernel.data):
			if b is ConversationBeats.OfMinister and b.portrait_id == id:
				beats.append(b)
	if beats.is_empty():
		beats.append(ConversationBeats.OfMinister.of(id,
			TemplateVoicer.line(session.kernel.data, "audience_open", c.traits, session.kernel.state.tick)))
	if stage != null and not stage.authored_scene_on():
		stage.take_up(id, beats)
		return
	await __open_stage(id, beats)

## The event that waits before the crown, opened as a click on its presenter would; nobody's to
## bring (its seat and the seats that present events are empty), it opens before the round table.
func bring_event() -> void:
	var id := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	if id != "":
		await audience_with(id)
	else:
		await __open_stage("", [ConversationBeats.OfEvent.of(session.kernel.state.pending_event)])

## The conversation stage opened on `beats`, where `id` stands.
func __open_stage(id: String, beats: Array[ConversationBeats.Beat]) -> void:
	_switch_to(State.CONVERSATION)
	var stage := current_screen as ConversationScene
	# the walk to another room is answered on a later frame: the talk starts there
	await stage.seek(id, beats[0] is ConversationBeats.OfMinister)
	if is_instance_valid(stage) and stage == current_screen:
		stage.start(beats, session.kernel.current_report if session.kernel.current_report != null else TickReport.new())

## The conversation stage already spoke the
## event/concerns/pitches/outcomes; COURT re-entered after it shows only
## the order-bar state (metrics + the month's suggestions), not a
## re-rendered briefing/outcome transcript.
func _on_conversation_finished() -> void:
	tools.refresh_missive_badge()   # an answer may have left a letter (the bond's page)
	_switch_to(State.COURT)
	(current_screen as CourtScreen).enter_court(session.kernel.current_report)
	cards.show_due()


## The paid recruitment window is created only when the host asks for it.
func open_recruitment() -> void:
	if _recruitment_panel == null:
		_recruitment_panel = new_overlay("res://scenes/panels/army_recruitment_panel.tscn")
		add_child(_recruitment_panel)
		set_switch_rule(_recruitment_panel, func(_s: State) -> void: _recruitment_panel.close())
		_recruitment_panel.above.append(_report_popup)
		_recruitment_panel.above.append(_pause_menu)
		_laws_screen.above.append(_recruitment_panel)
	_recruitment_panel.open()
	raise_overlays()

func recruitment_panel() -> Control:
	return _recruitment_panel


# --- The flow's hooks ---------------------------------------------------------
# The shell never names the flow above it (layer 4): what it needs of the
# flow is one of these, overridden there (GameRoot). Each does nothing here.

## Shows or hides the pause menu (GameRoot).
func toggle_pause_menu() -> void:
	pass

## The menus' last row, Quit to Desktop (GameRoot); null without a flow.
func quit_button() -> Button:
	return null

## Applies DEV MODE to the map and the ledger (GameRoot).
func _apply_dev_mode() -> void:
	pass

## Connects the title's Take the Throne and Continue the Chronicle to entering a
## reign (GameRoot).
func _wire_title(_menu: Node) -> void:
	pass

## One of overlay_steps(): the pause menu (GameRoot).
func _build_pause_menu() -> void:
	pass
