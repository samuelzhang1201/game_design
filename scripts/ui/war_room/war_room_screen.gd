class_name WarRoomScreen
extends Control
## The WAR ROOM screen:
## laid over the left column and the map panel (ShellTools.fit_war_room), so
## the right column keeps the council (invariant 10).
## It binds the view, redraws it
## after a state change (at most once a frame), opens a chosen regiment's
## folio docked in its upper-left, and runs orders through the map's own
## ArmyOrderMenu — an order is a blue arrow drawn for the selected regiments:
## the stroke is fitted into a route
## (WarOrderSketch) and the march's confirm opens with it.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal closed

var _bound := false
var _dirty := false
var _board_vp: SubViewport
var _board_screen: MissiveScreen
var _margin_sig: Array = []   # [sheet, the off-sheet (code, sheet) pairs, none on this sheet] last filled
## Where the 3D map DRAWS each regiment, pack px (Map3DView.unit_pack_positions):
## the room's pieces stand there. Read on open and after each state change; the
## clock is held while the room is open, so no day moves it in between.
var _drawn: Dictionary = {}
## Where `_drawn` comes from: the map under the room (_map_drawn); a test hands
## in its own (the suite has no 3D map).
var drawn_source := Callable()
## The plans' menus, form, name box, tool roll and keys.
var _plans := WarPlanDesk.new()

@onready var _view: WarRoomView = %View
@onready var _orders: ArmyOrderMenu = %Orders
@onready var _folio: WarFolioPanel = %Folio


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	# its look is scenes/screens/war_room_screen.tscn: the frame and
	# the paper slips (war_slip.tres; the margin slip headed by the sheet's title), each under the paper's theme so their words write in its ink; the leather of
	# ui_war_table 0 is put on in code (_dress_leather)
	visible = false
	if not UiPalette.war_table():
		_dress_leather()
	%Close.pressed.connect(request_close)
	(%LeavePrompt as WarLeavePrompt).chosen.connect(_on_leave)
	(%Deploy as WarDeployScroll).sealed.connect(_on_sealed)
	(%Deploy as WarDeployScroll).withdrawn.connect(func() -> void:
		_deploy_leaving = false   # Not yet: the player stays in the room
		_deploy_then = Callable())
	%BackToTable.pressed.connect(func() -> void: _view.board.leave())
	_view.board_entered.connect(_show_board_chrome.bind(true))
	_view.board_left.connect(_show_board_chrome.bind(false))
	_view.piece_selected.connect(_on_piece)
	_view.selection_cleared.connect(_folio.close)   # the docked book is the chosen piece's
	_view.sheet_rolling.connect(_orders.withdraw_aim)   # a pending march does not follow the table up
	# a march re-drawn from its pennant (Edit route…) is the selection: its
	# regiment alone wears the ring (the menu's own handler has armed it first)
	_orders.id_pressed.connect(func(id: int) -> void:
		if id == ArmyOrderMenu.EDIT and _orders.aiming() != "":
			_view.plan_input().select("blue", [_orders.aiming()]))
	_orders.drafting = true   # orders given in the room are drafts until sealed
	_view.sheet_requested.connect(_view.swap_to)
	_view.sheet_laid.connect(_on_laid)
	_folio.escape_closes = false   # Esc is the desk's: the stick, a chosen stroke, the selection, then the book
	_folio.closed.connect(func() -> void:
		if _view.selected_army() != "":   # a side change already let go of ours; its clear must stay
			_view.clear_selection())
	_folio.closed.connect(_make_way)
	_folio.placed.connect(_make_way)


func view() -> WarRoomView:
	return _view


## Freed while open (the game quits, a test ends): the clock is let go, never
## left held for whatever comes next.
func _exit_tree() -> void:
	if visible:
		session.clock.release("war_room")


func _read_drawn() -> Dictionary:
	return (drawn_source.call() if drawn_source.is_valid() else _map_drawn()) as Dictionary


## Where the 3D map under the room draws each regiment, pack px; {} when there
## is no map (none built, the suite): the pieces then stand at the kernel's spot.
func _map_drawn() -> Dictionary:
	var root := get_parent() as GameShell
	var screen := root.reign_screen() if root != null else null
	if screen == null:
		return {}
	var map := screen.map3d_view()
	return map.unit_pack_positions() if map != null else {}


## Test seam: the drawn places the room reads.
func drawn() -> Dictionary:
	return _drawn


## The room's furniture the march's confirm keeps off, in global px: the key
## slip and tool roll while shown, the docked book. (The margin slip is not
## here: it makes way for the confirm, `_make_way`.)
func blocked_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c: Control in [%KeySlip, %ToolRoll]:
		if c.visible:
			out.append(c.get_global_rect())
	if _folio.visible:
		out.append(Rect2(_folio.get_global_rect().position + _folio.book_rect().position, _folio.book_rect().size))
	return out


func orders() -> ArmyOrderMenu:
	return _orders


func open() -> void:
	if not _bound:
		_bound = true
		_view.bind(session.kernel.data, func() -> GameState: return session.kernel.state,
			func() -> bool: return session.clock.speed <= 0, func() -> Dictionary: return _drawn)
		_view.set_font(UiPalette.role_font("body_italic"))
		_build_board()
		_orders.follow(_view)
		_orders.blocked_rects = blocked_rects
		var confirm := _orders.confirm_panel()
		confirm.placed.connect(_make_way)
		confirm.visibility_changed.connect(_make_way)
		session.on(&"revision", refresh)
		(%Key as WarMarginKey).setup(session.kernel.data, _view)
		_folio.set_tier(session.kernel.data, Map3DQuality.resolve_here(GameSettings.path))
		_view.camera_moved.connect((%Key as WarMarginKey).queue_redraw)
		(%Key as WarMarginKey).north_pressed.connect(_view.start_north)
		var slip := %HoverSlip as WarHoverSlip
		slip.setup(session.kernel.data)
		_view.ground_hovered.connect(_on_ground_hovered)
		_view.piece_hovered.connect(_on_piece_hovered)
		_view.order_aimed.connect(_on_order_aimed)
		_view.hover_cleared.connect(slip.hide_slip)
		_view.plan_input().order_drawn.connect(_on_order_drawn)
		_view.plan_input().refused.connect(session.publish_news)
		_view.set_caps_font(UiPalette.role_font("header"))
		session.on(&"plans_changed", _view.refresh_plans)
		_plans.bind(self, _view, %GroundMenu, %PlanForm, %PlanName, %ToolRoll, slip, _orders)
	# the clock stops and nothing starts it while the room is open
	session.clock.hold("war_room")
	_drawn = _read_drawn()
	visible = true
	_view.set_active(true)
	if _view.sheet_index() < 0:
		lay_sheet(_home_sheet())
	else:
		_view.refresh()
		_fill_margin()   # the regiments moved while the room was shut
	(%Deploy as WarDeployScroll).refresh()   # kept drafts light it at once
	refresh_board()   # the letters that came while the room was shut


## Facing the easel, the margin's slips would lie over the board: they make
## way, and Back to the table stands in the top row.
func _show_board_chrome(on: bool) -> void:
	if on:
		# an armed march (MARCH… from the menu, or a destination waiting for
		# COMMIT) is given up: its arrow must not wait behind the board
		_orders.withdraw_aim()
		(%HoverSlip as WarHoverSlip).hide_slip()
	if on:
		session.send(&"mark_missives_seen")   # the easel faced: its letters are seen
	%BackToTable.visible = on
	_make_way()   # the margin slip makes way for the board (and for a docked book)
	%KeySlip.visible = not on
	%ToolRoll.visible = not on


## Whether the camera faces the easel's board (or is flying to it): the
## letters on it count as seen (ShellTools.missive_board_shown).
func facing_board() -> bool:
	return visible and _view != null and _view.board.mode in ["to_board", "board"]


func board_screen() -> MissiveScreen:
	return _board_screen


## The easel's board: the Missive screen,
## board-only, in its own SubViewport whose texture the panel wears; rendered
## only while it is seen (_process).
func _build_board() -> void:
	_board_vp = SubViewport.new()
	_board_vp.name = "BoardViewport"
	var w := int(session.kernel.data.bal("war_board_px"))
	_board_vp.size = Vector2i(w, int(round(float(w) * 0.8 / 1.2)))
	# laid out at war_board_layout_px, drawn at war_board_px: larger type, still sharp
	var lw := int(session.kernel.data.bal("war_board_layout_px"))
	_board_vp.size_2d_override = Vector2i(lw, int(round(float(lw) * 0.8 / 1.2)))
	_board_vp.size_2d_override_stretch = true
	_board_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_board_vp.gui_embed_subwindows = true
	add_child(_board_vp)
	_board_screen = load("res://scenes/screens/missive_screen.tscn").instantiate()
	_board_screen.theme = UiPalette.build_theme()
	_board_vp.add_child(_board_screen)
	_board_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board_screen.set_board_only(true)
	_board_screen.visible = true
	_board_screen.note_chosen.connect(_on_note)
	_view.board.set_texture(_board_vp.get_texture())
	_view.board_clicked.connect(_push_board_click)
	_view.board_hovered.connect(_push_board_hover)


## A ray's hit on the panel, pushed into the board's viewport as real input.
func _push_board_click(uv: Vector2, mb: InputEventMouseButton) -> void:
	var e := mb.duplicate() as InputEventMouseButton
	e.position = uv * _board_input_size()
	e.global_position = e.position
	_board_vp.push_input(e, true)


## The board's input space: its layout size when overridden, else its size.
func _board_input_size() -> Vector2:
	return Vector2(_board_vp.size_2d_override) if _board_vp.size_2d_override != Vector2i.ZERO else Vector2(_board_vp.size)


func _push_board_hover(uv: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = uv * _board_input_size()
	e.global_position = e.position
	_board_vp.push_input(e, true)


## A note on the easel: the full Missive board opens on it, over the room.
func _on_note(id: int) -> void:
	var root := get_parent() as GameShell
	if root != null:
		root.tools.open_missive_over_war_room(id)


func refresh_board() -> void:
	if _board_screen != null:
		_board_screen.refresh()


## Escape in the board's view flies back to the table (before GameRoot's
## pause menu, which takes it in its own _unhandled_input).
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key != null and _view.board.mode == "table" and _plans.key(key):
		get_viewport().set_input_as_handled()
		return
	if not visible or key == null or not key.pressed or key.keycode != KEY_ESCAPE:
		return
	if _view.board.mode == "table" and _folio.visible:
		_folio.close()
		get_viewport().set_input_as_handled()
		return
	if _view.board.mode == "board" or _view.board.mode == "to_board":
		_view.board.leave()
		get_viewport().set_input_as_handled()


func _home_sheet() -> int:
	var home := MapManors.home_province(session.kernel.data, session.kernel.state)
	var row: Dictionary = session.kernel.data.provinces.get(home, {})
	return maxi(0, WarSheets.sheet_of(session.kernel.data, Vector2(
		float(row.get("center_x", 0)), float(row.get("center_y", 0)))))


## A new graphics tier (the menu's Graphics button): the room and the folio's figure.
func set_tier(tier: String) -> void:
	if not _bound:
		return   # bind reads the tier itself
	_view.set_tier(tier)
	_folio.set_tier(session.kernel.data, tier)


func lay_sheet(index: int) -> void:
	var series: Array = WarSheets.series(session.kernel.data)
	if index < 0 or index >= series.size():
		return
	_view.lay_sheet(index)


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The sheet's title, the margin, the folio and the board in the current language; a room
## that is shut is worded as it opens.
func reword() -> void:
	if _view.sheet_index() >= 0:
		__word_title(_view.sheet_index())
	_margin_sig = []
	refresh()


## A sheet was laid (at once, or at the roll-up's midpoint): its title, and
## the margin of the regiments standing on the others.
func _on_laid(index: int) -> void:
	__word_title(index)
	_fill_margin()
	%Key.queue_redraw()   # a new sheet, a new scale


## The laid sheet's title; `index` names it while the view has no sheet of its own yet.
func __word_title(index: int) -> void:
	var s: Dictionary = _view.laid_sheet() if not _view.laid_sheet().is_empty() else WarSheets.series(session.kernel.data)[index]
	%Title.text = Words.say(session.kernel.data, session.kernel.state, "ui.war.sheet", {"id": s["id"], "name": s["name"]}) if String(s["name"]) != "" \
		else Words.say(session.kernel.data, session.kernel.state, "ui.war.sheet_plain", {"id": s["id"]})


## The leather (`ui_war_table` 0): the margin's slips are dark cards with
## light type (the game theme's), not paper. The slips stand in the screen's
## top-left and top-right corners, never over the sheet.
func _dress_leather() -> void:
	for slip: PanelContainer in [%Slip, %KeySlip]:
		slip.add_theme_stylebox_override("panel", UiPalette.panel_style(UiPalette.BORDER_GOLD, 1, 8, "column"))
		slip.theme = null


## One flat button per regiment off this sheet ("label → numeral") that lays
## its sheet; an empty sheet says so.
func _fill_margin() -> void:
	var series := WarSheets.series(session.kernel.data)
	var sheet := _view.sheet_key()
	var split := WarRoom.partition(session.kernel.data, session.kernel.state, _view.laid_sheet(), _drawn)
	var off: Array = split["off"]
	var sig: Array = [sheet, off.map(func(p: Dictionary) -> String: return "%s@%d" % [p["code"], int(p["sheet"])]),
		(split["on"] as Array).is_empty()]
	if sig == _margin_sig:
		return   # the same list: its buttons stand (a click mid-refresh is not lost)
	_margin_sig = sig
	var box: VBoxContainer = %Margin
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	for p: Dictionary in off:
		var to := int(p["sheet"])
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		var reg := Units.row(session.kernel.data, String(p["code"]), session.kernel.state)
		b.text = "%s → %s" % [reg.get("label", p["code"]), series[to]["id"]]
		# a slip of tight rows in the slip's ink (the WarMarginRow kind)
		b.theme_type_variation = &"WarMarginRow"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _view.swap_to(to))
		box.add_child(b)
	# at most war_margin_rows rows show; a longer list scrolls, so the slip never
	# grows down over the sheet's corner and its pieces
	var rows := box.get_child_count()
	var scroll: ScrollContainer = %MarginScroll
	var cap := int(session.kernel.data.bal("war_margin_rows"))
	var row_h := (box.get_child(0) as Control).get_combined_minimum_size().y if rows > 0 else 0.0
	var height := row_h * float(mini(rows, cap))
	if bool(sig[2]):
		var none := Label.new()
		none.text = Words.say(session.kernel.data, session.kernel.state, "ui.war.screen.none_on_sheet")
		none.theme_type_variation = &"WarMarginNone"
		box.add_child(none)
		box.move_child(none, 0)
		height += none.get_combined_minimum_size().y
	scroll.custom_minimum_size.y = height


## Where to go once the room is left by its leave prompt (ShellTools.leave_war_room).
var _leave_then := Callable()
## Deploy… was chosen on the way out: once the resolutions are sent the room
## is left, and `_deploy_then` (where the player was going) runs.
var _deploy_leaving := false
var _deploy_then := Callable()


## The × button: leave through the shell's one door (ShellTools.leave_war_room;
## it asks when drafts stand).
func request_close() -> void:
	var root := get_parent() as GameShell
	if root != null:
		root.tools.leave_war_room(Callable())
	else:
		close()


## Ask before leaving with drafts on the table; `then` runs once the room
## is left.
func ask_leave(then: Callable) -> void:
	_leave_then = then
	(%LeavePrompt as WarLeavePrompt).open()


func asking_leave() -> bool:
	return (%LeavePrompt as WarLeavePrompt).visible


func _on_leave(choice: String) -> void:
	var then := _leave_then
	_leave_then = Callable()
	match choice:
		"discard":
			session.send(&"discard_drafts")
			close()
		"keep":
			close()
		"deploy":
			_deploy_leaving = true   # the seal closes the room and goes on (_on_sealed)
			_deploy_then = then
			(%Deploy as WarDeployScroll).unroll()
			return
		_:
			return   # stay
	if then.is_valid():
		then.call()


## The resolutions are sent: when they were sealed on the way out (the leave
## prompt's Deploy…), leave and go on.
func _on_sealed(_result: Dictionary) -> void:
	var then := _deploy_then
	var leaving := _deploy_leaving
	_deploy_then = Callable()
	_deploy_leaving = false
	if leaving:
		close()
		if then.is_valid():
			then.call()


## `animate` false when the screen under the room is being replaced: its
## column (and the report captured from it) is gone.
func close(animate := true) -> void:
	if not visible:
		return
	(%HoverSlip as WarHoverSlip).hide_slip()   # not rolled up with the room's picture
	# the room as it hangs now: it rolls back up off the screen beneath 
	# (the hanging scroll); none when the screen beneath is being
	# replaced (nothing is drawn over the new screen)
	var picture := WarScrollReveal.capture(get_viewport(), get_global_rect()) if animate else null
	var rect := get_global_rect()
	(%LeavePrompt as WarLeavePrompt).visible = false   # a forced close answers no question
	_leave_then = Callable()
	(%Deploy as WarDeployScroll).cancel()   # an unrolled scroll is put away, a seal in hand given up: nothing rides behind the player's back
	if _orders.visible:
		_orders.hide()
	_orders.withdraw_aim()
	_view.plan_input().put_down()   # no stick is carried out of the room
	_folio.close()
	visible = false
	_dirty = false
	_view.set_active(false)
	_view.clear_selection()   # a closed room's selection must never take Escape
	# let go, but not restarted: the player starts the clock again
	session.clock.release("war_room")
	closed.emit()
	if animate and get_parent() != null:
		WarScrollReveal.play(get_parent(), rect, picture, false,
			session.kernel.data.bal("war_unroll_s"), session.kernel.data.bal("war_unroll_roller_px"))


func refresh() -> void:
	if visible:
		_dirty = true


func _process(_delta: float) -> void:
	if _dirty and visible:
		_dirty = false
		_drawn = _read_drawn()
		_view.refresh()
		_fill_margin()
		_folio.refresh()   # an order changes what the folio reads
		(%Deploy as WarDeployScroll).refresh()
		refresh_board()
	if _board_vp != null:
		var want := SubViewport.UPDATE_ALWAYS if visible and _view.board.visible() else SubViewport.UPDATE_DISABLED
		if _board_vp.render_target_update_mode != want:
			_board_vp.render_target_update_mode = want


## The pointer rested on the table: read the ground for the chosen regiment.
func _on_ground_hovered(pack_px: Vector2, screen_px: Vector2) -> void:
	var r := WarGround.reading(session.kernel.data, session.kernel.state, pack_px, _view.selected_army())
	_show_slip(WarGround.lines(session.kernel.data, r), screen_px)


## The pointer rested on a piece: the one unit it stands for (one piece a
## unit), its combat figures
## (WarPieceSlip).
func _on_piece_hovered(code: String, screen_px: Vector2) -> void:
	_show_slip(WarPieceSlip.lines(session.kernel.data, WarPieceSlip.reading(session.kernel.data, session.kernel.state, [code])), screen_px)


## An order arrow being drawn: read its tip for the selection's first
## regiment, with the days there.
func _on_order_aimed(code: String, pack_px: Vector2, screen_px: Vector2) -> void:
	var r := WarGround.reading(session.kernel.data, session.kernel.state, pack_px, code)
	var lines := WarGround.lines(session.kernel.data, r)
	lines.append_array(_plans.contact_lines(code, pack_px))   # a supposed host within reach of the tip
	_show_slip(lines, screen_px, true)


func _show_slip(lines: Array, view_px: Vector2, left := false) -> void:
	var slip := %HoverSlip as WarHoverSlip
	var origin := _view.get_global_rect().position - get_global_rect().position
	slip.show_lines(lines, origin + view_px, Rect2(origin, _view.size), left)


## A piece picked (no card beside it — the hover slip has said it already): its folio opens docked in the room's
## upper-left, or swaps to it, and the margin slip steps right of the book.
func _on_piece(code: String) -> void:
	(%HoverSlip as WarHoverSlip).hide_slip()
	_folio.open_for(code)
	_make_way()


## The margin slip stands right of the docked book while it is open — or,
## where it would run into the key slip there, is put away until the book
## closes — and is back in its corner when the book closes or is held up.
func _make_way() -> void:
	var slip: Control = %Slip
	var left := 16.0
	var room := true
	if _folio.visible and not _folio.is_full():
		left = _folio.book_rect().end.x + 12.0
		room = left + 236.0 <= (%KeySlip as Control).position.x - 8.0
	var confirm := _orders.confirm_panel() if _orders != null else null
	if room and confirm != null and confirm.visible:
		var mine := get_global_rect().position
		var c := Rect2(confirm.get_global_rect().position - mine, confirm.size)
		var tall := maxf(slip.size.y, 1.0)
		if Rect2(left, slip.offset_top, 236.0, tall).intersects(c):
			left = c.end.x + 12.0
			room = left + 236.0 <= (%KeySlip as Control).position.x - 8.0
	slip.offset_left = left
	slip.offset_right = left + 236.0
	slip.visible = room and _view.board.mode == "table"


## A blue arrow drawn for the selected regiments: the stroke fitted into the
## drawn path, each regiment joining it where it stands nearest, and the
## march's confirm opened with every regiment's route — or the news says why
## not.
func _on_order_drawn(codes: Array, samples: PackedVector2Array, tol: float) -> void:
	var path := WarOrderSketch.fit(session.kernel.data, samples, tol)
	if path.size() < 2:
		session.publish_news(Words.say(session.kernel.data, session.kernel.state, "ui.war.screen.route_longer"))
		return
	var routes := {}
	for c: Variant in codes:
		var code := String(c)
		routes[code] = WarOrderSketch.route_for(session.kernel.data, _view.position_of(code), path)
	var tip: Variant = _view.screen_pos_of_px(path[path.size() - 1])
	var why := _orders.plan_group(codes, routes, path[path.size() - 1], tip if tip != null else Vector2.ZERO)
	if why != "":
		session.publish_news(why)
