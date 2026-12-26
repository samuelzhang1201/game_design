class_name WarFolioPanel
extends Control
## The open folio in the war room: a two-page manuscript. The book is a
## dark-leather window (the war table's rule: windows stay leather); its PAGES
## are vellum with ink text. The right page is WarFolio.sections laid dense in
## `columns` columns — rubric small-capital headers, the reading
## face beneath; the left page is the ink figure
## (WarInkFigure). It opens DOCKED: %Docket, a small book of ONE page in the
## room's upper-left where the scene puts it — the figure beside the regiment's
## name and WarFolio.brief's rows — no dim, the room around it still taking the
## camera, the pieces and the rake. Its + (or a click on it) holds the whole
## two-page book (%Folder) up full size and centred over a dim; the book's − or a
## click on the dim lays it back. The ink figure is ONE: it moves between the two
## books' slots (%DockFigSlot, %FigSlot). × or Escape closes it; another piece
## swaps it. While it is open the screen asks it to refresh as the clock runs, so
## the page never goes stale.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal closed
## The book was laid in its corner or held up (WarFolioPanel._place): the
## screen moves its margin slip out of the docked book's way (book_rect).
signal placed

## The folio's look is scenes/war_room/war_folio.tscn (the
## look lives in the editor): the leather book (folio_book.tres), its vellum
## pages (folio_page.tres), the gutter, the figure's and the formation's room,
## the ×, and the docked page. The rows made here wear the theme's FolioHeader / FolioLabel /
## FolioValue kinds and the tabs FolioTab; their spacing is below.

## Columns the right page lays its sections in, balanced by weight: dense, so
## that all of them show without scrolling at 1512x982.
@export var columns := 2
## The label column's fixed width; a longer label wraps.
@export var label_w_px := 88.0
## The gaps: between rows, between sections, and a row's label and value.
@export var row_sep := 1
@export var section_sep := 6
@export var label_gap := 6

## False when the room owns Esc (it closes the book itself after the desk's chain).
var escape_closes := true
var _code := ""
var _shown: Array = []   # the sections last laid, so a refresh that changes nothing rebuilds nothing
var _arm := ""           # the arm the figure shows
var _inked: Dictionary = {}   # arm -> its icon redrawn in ink
var _left_key: Array = []   # [order, figures, arms] the left page was last laid for
var _apart := false         # the figure shows the kit taken apart, not the drill
var _fly: Tween
var _full := false
var _brief: Dictionary = {}   # the docked page last laid
var _task_shown: Array = []   # what was last laid in %TaskOrders, worded


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	visible = false
	%Close.pressed.connect(close)
	%DockClose.pressed.connect(close)
	%Enlarge.pressed.connect(set_full.bind(false))   # the held-up book's − lays it back
	%DockEnlarge.pressed.connect(set_full.bind(true))
	(%DockBook as Control).gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
				and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			set_full(true))   # a click on the docked page holds the book up
	(%TakeApart as Button).pressed.connect(toggle_take_apart)
	for pick: OptionButton in [%Task, %Target]:
		pick.item_selected.connect(func(_i: int) -> void: _quote_task())
	(%SendTask as Button).pressed.connect(send_task.bind(false))
	(%CancelTask as Button).pressed.connect(send_task.bind(true))
	(%Figure as WarInkFigure).label_font = UiPalette.role_font("body_italic")
	(%Dim as ColorRect).gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			set_full(false))   # a click beside the held-up book lays it back in its corner
	resized.connect(_place)
	# a wrapped row knows its height only once its column has a width: the page
	# settles a frame after it is laid, and the docked book follows it
	(%DockBook as Control).minimum_size_changed.connect(_place, CONNECT_DEFERRED)
	set_full(false)


## Held up full size over a dim (true), or docked in the room's corner (false).
## The figure moves to the book now shown (before the books' visibility turns,
## so it hears it); the kit taken apart goes back together when it docks.
func set_full(on: bool) -> void:
	_full = on
	if not on:
		_set_apart(false)
	var fig: Control = %Figure
	var slot: Control = %FigSlot if on else %DockFigSlot
	if fig.get_parent() != slot:
		fig.reparent(slot, false)
	(%Folder as Control).visible = on
	(%Docket as Control).visible = not on
	(%Dim as Control).visible = on
	_place()


func is_full() -> bool:
	return _full


## The rect on this panel of the book shown now: the docked page, or the
## whole book held up.
func book_rect() -> Rect2:
	var c: Control = %Folder if _full else %Docket
	return Rect2(c.position, c.size * c.scale)


## Each book takes its content's size: the docked one stands where the scene
## puts it, the held-up one is centred at full size.
func _place() -> void:
	var docket: Control = %Docket
	docket.size = (%DockBook as Control).get_combined_minimum_size()
	var folder: Control = %Folder
	folder.size = (%Book as Control).get_combined_minimum_size()
	folder.position = ((size - folder.size) * 0.5).max(Vector2.ZERO)
	placed.emit()


## The graphics tier reaches the figure's own viewport.
func set_tier(repo: DataRepository, tier: String) -> void:
	(%Figure as WarInkFigure).set_tier_row(Map3DQuality.row(repo, tier))


func code() -> String:
	return _code


func open_for(code_id: String) -> void:
	_code = code_id
	_shown = []
	_brief = {}
	_task_shown = []
	_fill_brief()
	_fill_task()
	(%SiegeOrders as WarSiegeOrders).show_for(_code)
	_fill_right()
	_fill_left()
	(%RightScroll as ScrollContainer).scroll_vertical = 0
	visible = true
	_place.call_deferred()   # the new rows' size is known once they are laid out


func close() -> void:
	if not visible:
		return
	visible = false
	set_full(false)   # it opens docked again
	_set_apart(false)   # the kit goes back together, its tween stopped
	(%Figure as WarInkFigure).set_active(false)
	closed.emit()


## Lay the page again from the live state if anything on it changed (the clock
## runs under the folio), keeping the reader's place.
func refresh() -> void:
	if not visible or _code == "":
		return
	_refresh_left()
	var scroll: ScrollContainer = %RightScroll
	var at := scroll.scroll_vertical
	var moved := _fill_brief()
	if _fill_task():
		moved = true
	if (%SiegeOrders as WarSiegeOrders).show_for(_code):
		moved = true
	if _fill_right():
		scroll.set_deferred("scroll_vertical", at)   # the new rows lay out next frame
		moved = true
	if moved:
		_place.call_deferred()


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()


## The open book in the current language, on the arm it shows; a kit taken apart goes back
## together. A shut book is worded as it opens.
func reword() -> void:
	if not visible or _code == "":
		return
	_shown = []
	_brief = {}
	_task_shown = []
	refresh()
	_show_arm(_arm)
	_fill_arms()


## The section boxes of the right page, in order, whatever column holds them.
func section_nodes() -> Array[Node]:
	var out: Array[Node] = []
	for col in (%Right as HBoxContainer).get_children():
		out.append_array(col.get_children())
	return out


func _unhandled_input(event: InputEvent) -> void:
	if escape_closes and is_visible_in_tree() and event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		if is_inside_tree():
			get_viewport().set_input_as_handled()


static func _px(data: DataRepository, key: String) -> float:
	return data.bal(key)


## Lay the docked page: the regiment's name and WarFolio.brief's rows, a label
## and its value to a line; false when it would be the page already shown.
func _fill_brief() -> bool:
	var b := WarFolio.brief(session.kernel.data, session.kernel.state, _code)
	if b == _brief:
		return false
	_brief = b
	(%DockTitle as Label).text = String(b["title"])
	var rows: GridContainer = %DockRows
	for c in rows.get_children():
		rows.remove_child(c)
		c.queue_free()
	for row: Dictionary in b["rows"]:
		var l := Label.new()
		l.text = Words.text(session.kernel.data, session.kernel.state, row["label"])
		l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		l.theme_type_variation = &"FolioLabel"
		var v := Label.new()
		v.text = Words.text(session.kernel.data, session.kernel.state, row["text"])
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.theme_type_variation = &"FolioValue"
		rows.add_child(l)
		rows.add_child(v)
	return true


## The unit's battle task: the block shows only while the unit is on a
## battlefield; the drop-downs keep their picks across a refresh. False when
## it would be the block already shown.
func _fill_task() -> bool:
	var view := BattlePresentation.task_view(session.kernel.data, session.kernel.state, _code)
	var shown := _task_shown_by(view)
	if shown == _task_shown:
		if view != null:
			_quote_task()   # the purse or the king's range may have moved the price
		return false
	_task_shown = shown
	(%TaskOrders as Control).visible = view != null
	if view == null:
		return true
	_fill_pick(%Task, shown[0], [])
	_fill_pick(%Target, shown[1], [["", Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.any_enemy")]])
	(%TaskStatus as Label).text = shown[2]
	(%CancelTask as Button).visible = shown[3]
	_quote_task()
	return true


## The block of `view`, worded: [the tasks and the targets as [id, name], the status lines, whether
## a task can be cancelled]; [] for none.
func _task_shown_by(view: TaskView) -> Array:
	if view == null:
		return []
	var pairs := func(picks: Array[TaskView.Pick]) -> Array:
		return picks.map(func(pick: TaskView.Pick) -> Array: return [pick.id, __words(pick.label)])
	var lines: PackedStringArray = []
	if view.current != null:
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.task_received", {"task": _task_words(view.current)}))
	for row in view.pending:
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.task_pending", {"task": _task_words(row)}))
	if view.refused != null:
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.task_failed", {"task": _task_words(view.refused),
			"why": view.refused.reason}))
	if lines.is_empty():
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.no_task"))
	return [pairs.call(view.tasks), pairs.call(view.targets), "\n".join(lines), view.current != null or not view.pending.is_empty()]


func _fill_pick(pick: OptionButton, rows: Array, first: Array) -> void:
	var was: Variant = pick.get_selected_metadata() if pick.selected >= 0 else null
	pick.clear()
	for pair: Array in first + rows:
		pick.add_item(String(pair[1]))
		pick.set_item_metadata(pick.item_count - 1, pair[0])
	pick.select(0)
	for i in pick.item_count:
		if pick.get_item_metadata(i) == was:
			pick.select(i)


func _task_words(row: TaskView.Task) -> String:
	var out := __words(row.task)
	var target := __words(row.target)
	if target != "":
		out = Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.task_against", {"task": out, "target": target})
	return out


func __words(message: Variant) -> String:
	return Words.text(session.kernel.data, session.kernel.state, message)


## The quote for the picks: ActionSystem's refusal, else what it costs and
## where it takes effect.
func task_quote(cancel := false) -> TaskView.Quote:
	if cancel:
		return BattlePresentation.task_quote(session.kernel.data, session.kernel.state, _code, "cancel")
	return BattlePresentation.task_quote(session.kernel.data, session.kernel.state, _code, String((%Task as OptionButton).get_selected_metadata()),
		String((%Target as OptionButton).get_selected_metadata()))


func _quote_task() -> void:
	var q := task_quote()
	var why := __words(q.reason)
	(%SendTask as Button).disabled = why != ""
	if why != "":
		(%TaskQuote as Label).text = why
		return
	(%TaskQuote as Label).text = cost_words(session, q)


## What an order costs and where it takes effect.
static func cost_words(of_session: Session, q: OrderQuote) -> String:
	var data := of_session.kernel.data
	var state := of_session.kernel.state
	var cost := Words.say(data, state, "ui.war.folio.cost_filing", {"gold": q.filing_gold})
	if q.courier_gold > 0:
		cost += Words.say(data, state, "ui.war.folio.cost_courier", {"gold": q.courier_gold})
	if q.local:
		return cost + Words.say(data, state, "ui.war.folio.delivered_here")
	return cost + Words.say(data, state, "ui.war.folio.rides_with_waiting" if q.courier_gold == 0 else "ui.war.folio.on_arrival")


## Send the picked task (or cancel the unit's task) through the session; a refusal is
## written in the quote line, a sent task shows as pending once the page refreshes.
func send_task(cancel: bool) -> void:
	var q := task_quote(cancel)
	var why := __words(q.reason)
	if why == "":
		var outcome: OrderOutcome = await session.ask(&"try_execute", [q.request])
		why = __words(outcome.error)
	if why != "":
		(%TaskQuote as Label).text = why


## The docked page's rows as {label: text}, in the order laid.
func brief_rows() -> Dictionary:
	var out := {}
	var cells := (%DockRows as GridContainer).get_children()
	for i in range(0, cells.size() - 1, 2):
		out[(cells[i] as Label).text] = (cells[i + 1] as Label).text
	return out


## Rebuild the right page; false when it would be the page already shown.
func _fill_right() -> bool:
	var secs := WarFolio.sections(session.kernel.data, session.kernel.state, _code)
	if secs == _shown:
		return false
	_shown = secs
	var right: HBoxContainer = %Right
	for c in right.get_children():
		right.remove_child(c)
		c.queue_free()
	var cols := maxi(1, columns)
	var boxes: Array[Control] = []
	for s: Dictionary in secs:
		boxes.append(_section_box(s))
	for group: Array in _split(session.kernel.data, session.kernel.state, secs, cols):
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", section_sep)
		for i: int in group:
			col.add_child(boxes[i])
		right.add_child(col)
	return true


## The section indices in order, cut into `cols` runs of about equal weight
## (a section weighs its rows and a line for its header, longer texts a little more).
static func _split(data: DataRepository, state: GameState, secs: Array, cols: int) -> Array:
	var weights: Array[float] = []
	var total := 0.0
	for s: Dictionary in secs:
		var w := 1.5
		for row: Dictionary in s["rows"]:
			w += 1.0 + float(Words.text(data, state, row["text"]).length()) / 30.0
		weights.append(w)
		total += w
	var out: Array = []
	var run: Array = []
	var acc := 0.0
	for i in secs.size():
		# a run closes where the running weight is nearest its share of the whole
		if not run.is_empty() and out.size() < cols - 1:
			var share := total / float(cols) * float(out.size() + 1)
			if absf(acc + weights[i] - share) > absf(acc - share):
				out.append(run)
				run = []
		run.append(i)
		acc += weights[i]
	out.append(run)
	return out


func _section_box(s: Dictionary) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = String(s["key"])
	box.add_theme_constant_override("separation", 0)
	var h := Label.new()
	h.name = "Header"
	h.text = Words.text(session.kernel.data, session.kernel.state, s["label"]).to_upper()
	h.theme_type_variation = &"FolioHeader"
	box.add_child(h)
	var rows := GridContainer.new()
	rows.name = "Rows"
	rows.columns = 1
	rows.add_theme_constant_override("v_separation", row_sep)
	for row: Dictionary in s["rows"]:
		var line := HBoxContainer.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # a grid column takes only what its expanders ask for
		line.add_theme_constant_override("separation", label_gap)
		var l := Label.new()
		l.text = Words.text(session.kernel.data, session.kernel.state, row["label"])
		l.custom_minimum_size.x = label_w_px
		l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.theme_type_variation = &"FolioLabel"
		var v := Label.new()
		v.text = Words.text(session.kernel.data, session.kernel.state, row["text"])
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		v.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.theme_type_variation = &"FolioValue"
		line.add_child(l)
		line.add_child(v)
		rows.add_child(line)
	box.add_child(rows)
	return box


## The left page, laid whole: the chief arm's figure and its drills, the arms
## row, the formation. Only open_for lays it whole; refresh moves what changed.
func _fill_left() -> void:
	_show_arm(Units.arm_of(session.kernel.data, Units.row(session.kernel.data, _code, session.kernel.state)))
	_left_key = _left_state()
	_fill_arms()
	_fill_formation()
	(%Figure as WarInkFigure).set_active(true)


## What the left page depends on: the order (which drill plays), the figure
## count (the formation) and the arms with their heads (the row).
func _left_state() -> Array:
	return [ArmyRoute.order_of(session.kernel.data, session.kernel.state, _code),
		WarFolio.figures(session.kernel.data, session.kernel.state, _code), WarFolio.arms_of(session.kernel.data, session.kernel.state, _code)]


## The clock runs under the folio: a new order replays the current drill, a new
## strength redraws the dots, new arms relabel the row — the 3D figure is never
## reloaded here (a new regiment is open_for's).
func _refresh_left() -> void:
	var now := _left_state()
	if now == _left_key:
		return
	var was := _left_key
	_left_key = now
	if now[0] != was[0]:
		_play_current()
	if now[1] != was[1]:
		_fill_formation()
	if now[2] != was[2]:
		_fill_arms()


func _fill_arms() -> void:
	var arms: Container = %Arms
	for c in arms.get_children():
		arms.remove_child(c)
		c.queue_free()
	for a: Dictionary in WarFolio.arms_of(session.kernel.data, session.kernel.state, _code):
		var arm := String(a["arm"])
		var b := Button.new()
		b.toggle_mode = true
		b.set_pressed_no_signal(arm == _arm)
		b.set_meta("arm", arm)
		b.text = "%s %s" % [Words.icon_label(session.kernel.data, arm, arm.capitalize()), UiPalette.format_int(int(a["heads"]))]
		b.theme_type_variation = &"FolioTab"
		b.icon = _ink_icon(arm)
		b.pressed.connect(func() -> void:
			_show_arm(arm)
			for t: Button in arms.get_children():
				t.set_pressed_no_signal(String(t.get_meta("arm")) == arm))
		arms.add_child(b)


func _fill_formation() -> void:
	var form: Control = %Formation
	form.set_meta("figures", WarFolio.figures(session.kernel.data, session.kernel.state, _code))
	form.queue_redraw()


func _show_arm(arm: String) -> void:
	_arm = arm
	_set_apart(false)
	(%TakeApart as Button).visible = WarFolio.modelled(session.kernel.data, arm) \
		and ResourceLoader.exists(WarExplode.parts_path(arm))
	var fig: WarInkFigure = %Figure
	var drills := WarFolio.drills_for(session.kernel.data, arm, fig.show_arm(session.kernel.data, arm))
	var tabs: Container = %Drills
	for c in tabs.get_children():
		tabs.remove_child(c)
		c.queue_free()
	for d: Dictionary in drills:
		var clip := String(d["clip_name"])
		var b := Button.new()
		b.toggle_mode = true
		b.text = Words.text(session.kernel.data, session.kernel.state, d["label"])
		b.set_meta("clip", clip)
		b.theme_type_variation = &"FolioTab"
		b.pressed.connect(func() -> void:
			fig.play(clip)
			_light_tab(clip))
		tabs.add_child(b)
	_play_current()


## The Take apart button: the drill's figure gives way to the arm's kit flying
## apart, each part named; pressed again, it comes back. `scene` is a seam for
## tests (and any other source of a parts model); the game reads the arm's file.
func toggle_take_apart(scene: PackedScene = null) -> void:
	var fig: WarInkFigure = %Figure
	if _apart:
		_set_apart(false)
		return
	var ok := fig.show_parts_from(session.kernel.data, _arm, scene) if scene != null else fig.show_parts(session.kernel.data, _arm)
	if not ok:
		return
	_set_apart(true, false)
	_fly = create_tween()
	_fly.tween_method(fig.explode, 0.0, 1.0, _px(session.kernel.data, "war_explode_s"))


## Switch the figure between the drill and the exploded kit (the drill tabs
## make way for the kit); `reset` also puts the figure itself back.
func _set_apart(on: bool, reset := true) -> void:
	if _fly != null:
		_fly.kill()
		_fly = null
	_apart = on
	(%Drills as Control).visible = not on
	(%TakeApart as Button).text = Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.put_together") if on else Words.say(session.kernel.data, session.kernel.state, "ui.war.folio.take_apart")
	if reset and not on:
		(%Figure as WarInkFigure).show_drill()


## Play the drill the regiment's order calls for, and light its tab.
func _play_current() -> void:
	var fig: WarInkFigure = %Figure
	var drills := WarFolio.drills_for(session.kernel.data, _arm, fig.clips())
	if drills.is_empty():
		return
	var cur := WarFolio.current_drill(drills, ArmyRoute.order_of(session.kernel.data, session.kernel.state, _code))
	fig.play(String(drills[cur]["clip_name"]))
	_light_tab(String(drills[cur]["clip_name"]))


func _light_tab(clip: String) -> void:
	for t: Button in (%Drills as Container).get_children():
		t.set_pressed_no_signal(String(t.get_meta("clip")) == clip)


## The arm's resource icon redrawn as sepia ink (WarInkIcon), once.
func _ink_icon(arm: String) -> Texture2D:
	if not _inked.has(arm):
		_inked[arm] = WarInkIcon.inked(ResourceIconSet.texture_of(arm),
			session.kernel.data.war_palette["ink"], _px(session.kernel.data, "war_ink_icon_light_keep"))
	return _inked[arm]
