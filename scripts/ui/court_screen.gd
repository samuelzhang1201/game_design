class_name CourtScreen
extends ReignScreen
## Court screen: the order screen. The ministers speak and events are told on
## the conversation stage — this screen is
## numbers + orders only. Layout (ScreenLayout): the realm's
## own information in the LEFT column, the BRIGHT map in the middle, and a
## RIGHT slot that is empty by default — the council column (the court
## record, the order box, the lettered suggestions) opens from the
## ENTER THE COUNCIL handle on the right edge.
##
## The columns divide by kind: the LEFT column
## holds FACTS — the realm dashboard, the hovered country, the host while
## it is open, the Manor Master, and the card of whatever the player clicks on
## the map — and the RIGHT slot holds PEOPLE AND TALK, the council. So a
## map click never displaces the council, and _refresh_left decides which
## of them holds the left column.


## A councillor's miniature by the seal was clicked: the shell
## takes the player to the conversation stage for an audience with them.
signal audience_requested(id: String)

## There is no End Turn: the top bar's play button is the
## only thing that moves time, and the month's end comes on its own.

## Log cap: keeps the court log short since it only ever holds order results, not a
## full conversation transcript.
const LOG_CAP := 8

var log_box: VBoxContainer
var suggestions_box: VBoxContainer
var free_text: LineEdit

var _log_scroll: ScrollContainer
var _suggestion_buttons: Array = []
## The hovered country's card, overlaying the left column.
var _country_panel: CountryPanel
## The clicked map element's fact card, in the left column.
var _detail: MapDetailPanel
## The realm's card in the left column, up while the Crown asks for it.
var _dashboard: RealmDashboard
var _manor_master: ManorMasterPanel
var _manor_view := false
## Whether the Crown has asked for the realm's card (session.realm_card_requested).
var _realm_view := false
## What the left column showed last, kept on it while it slides out.
var _left_shown: Control


## The screen's look lives in scenes/screens/court.tscn and is edited in the
## editor: THE WAR TABLE's oak (%Table), the map's vellum sheet,
## the steward's report, the council's wax seal,
## the council column's leather. _ready fetches the nodes and wires signals;
## log lines and suggestion buttons are spawned at runtime below. The TopBar
## instance wires itself to the session's notifications.
func _ready() -> void:
	_handle = %CouncilHandle
	var seal := _handle as WaxSeal
	seal.council_requested.connect(enter_council)
	seal.councillor_chosen.connect(func(id: String) -> void: audience_requested.emit(id))
	%LeaveButton.pressed.connect(leave_council)
	# Hovering a country swaps the left column to its card and back again;
	# the column's own content returns when it leaves.
	_country_panel = CountryPanel.attach(%LogPanel.get_node("LVBox"))
	# The left column's own content: the realm at a glance.
	_dashboard = RealmDashboard.attach(%LogPanel.get_node("LVBox"))
	# The rest of the facts column: the host while the military layer is on,
	# and the card of whatever was clicked on the map.
	_military = MilitaryPanel.attach(%LogPanel.get_node("LVBox"))
	# The Manor Master (MANOR_SYSTEM.md §6): the manors table while the
	# MANORS layer is lit. A row centres and rings the manor; activating it
	# opens the card, which then takes the column until it closes.
	_manor_master = ManorMasterPanel.attach(%LogPanel.get_node("LVBox"))
	_manor_master.manor_chosen.connect(func(cell: int) -> void:
		_map3d.look_at_pack(MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells[cell])))
	_manor_master.manor_activated.connect(__open_manor)
	_detail = MapDetailPanel.create()
	_detail.name = "DetailPanel"
	%LogPanel.get_node("LVBox").add_child(_detail)
	_detail.ask_enabled = true
	_detail.ask_requested.connect(ask_about)
	# The world map fills the middle zone — the 3D
	# map, the only one; a click opens its fact card in the
	# left column, whose Ask drops the question into
	# the order box and the player still presses Enter.
	_map3d = MapScreen.attach(%MapPanel, _detail, _country_panel, _refresh_left, %ArmyOrders,
		TitleRealm.take_handed(session))  # the title's live map, as the reign begins
	%SpyOrders.follow(_map3d, %ArmyOrders)
	%ArmyOrders.blocked_rects = map_furniture
	_detail.visibility_changed.connect(_refresh_left)
	# The host opens from a regiment's card and closes back
	# (the regiments are always on the map).
	_detail.host_requested.connect(func() -> void:
		_detail.show_card(null)
		set_military_view(true))
	_military.closed.connect(func() -> void: set_military_view(false))
	session.realm_card_requested.connect(toggle_realm_card)
	session.on(&"month_closed", func(report: TickReport) -> void:
		if is_inside_tree():
			_render_suggestions(report))
	# the report writes in paper ink and is drawn only as tall as the
	# realm's card (the compass is the map's own, at its top-left)
	WarTable.ink_column(%LogPanel)
	WarTable.fit_report(%LogPanel, _dashboard)
	_log_scroll = %LogScroll
	log_box = %LogBox
	suggestions_box = %SuggestionsBox
	free_text = %FreeText
	free_text.max_length = int(session.kernel.data.bal("prompt_max_chars"))
	free_text.text_submitted.connect(_on_free_text_submitted)
	_map_right = %MapPanel.offset_right
	_set_right("")
	%LogPanel.visible = false   # nothing is chosen yet: no slide out at the start
	_refresh_left()

## What holds the right slot: "" (nothing) or "council". The detail card
## lives in the left column, so it never competes for this.
var _right := ""
var _handle: Button
## The table between the map and the council column while it is open, design
## px — the scene's (the layout is edited in the editor).
@export var council_gap := 8.0
## The map's right edge with the council column shut, from the scene.
var _map_right := 0.0

func _set_right(mode: String) -> void:
	_right = mode
	%SidePanel.visible = mode == "council"
	_handle.visible = mode == ""
	_layout()

## Who holds the left column, highest claim first: the card of a clicked
## object, the country under the cursor, the host while the military layer
## is on, the Manor Master, then the realm's card the Crown asked for. With
## none of them chosen the column is hidden and the map shows whole;
## a hover alone never opens it. A deliberate click outranks a
## hover, so moving the mouse never takes the card away.
func _refresh_left() -> void:
	if _detail == null:
		return
	var card := _detail.has_content()
	var open := card or _military_view or _manor_view or _realm_view
	if not open and %LogPanel.visible:
		# laid back off the map: what it showed stays on it until it is out
		if _left_shown != null and is_instance_valid(_left_shown):
			_left_shown.visible = true
		ScreenLayout.slide_column(%LogPanel, false, _refresh_left)
		return
	var country := open and not card and _country_panel.has_content()
	_detail.visible = card
	_country_panel.visible = country
	_military.visible = _military_view and not card and not country
	_manor_master.visible = _manor_view and not _military_view and not card and not country
	_dashboard.visible = _realm_view and not (card or country or _military_view or _manor_view)
	_left_shown = null
	for c: Control in [_detail, _country_panel, _military, _dashboard, _manor_master]:
		if c.visible:
			_left_shown = c
	ScreenLayout.slide_column(%LogPanel, open)

## The realm's card in the column, opened and closed by the top bar's Crown.
func toggle_realm_card() -> void:
	_realm_view = not _realm_view
	_refresh_left()


## The MANORS tab (GameShell): the Manor Master takes the left column while
## the manors are coloured by house on the map (MANOR_SYSTEM.md §6).
func set_manor_view(on: bool) -> void:
	_manor_view = on
	if on:
		_manor_master.refresh()
	_refresh_left()


## The map brought to a manor, ringed, with its card in the left column.
func show_manor(cell: int) -> void:
	_map3d.look_at_pack(MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells[cell]))
	__open_manor(cell)


func __open_manor(cell: int) -> void:
	_detail.show_manor(cell)
	_map3d.select_object(MapTarget.manor(cell))


func manor_master() -> ManorMasterPanel:
	return _manor_master

func manor_view() -> bool:
	return _manor_view

## Columns, map, and whichever panel holds the right slot: where the scene
## puts them, the map's right edge brought in while the
## council is open.
func _layout() -> void:
	ScreenLayout.open_right(%MapPanel, _map_right, %SidePanel, council_gap, _right != "")

func enter_council() -> void:
	_set_right("council")

func leave_council() -> void:
	if _right == "council":
		_set_right("")

func council_open() -> bool:
	return _right == "council"

func council_handle() -> Button:
	return _handle

## Test seam.

func detail_panel() -> MapDetailPanel:
	return _detail


func dashboard() -> RealmDashboard:
	return _dashboard

## Court entry: numbers + orders only, speech
## happens on the conversation stage. `report` is the kernel's current one,
## whose suggestions stand until the next month closes (_ready renders those);
## it is null after loading a save (no report survives a save: the court
## reconvenes without suggestions until the month closes).
func enter_court(report: TickReport) -> void:
	if report == null:
		for child in suggestions_box.get_children():
			child.queue_free()
		_suggestion_buttons = []
		_log("herald", Words.say(session.kernel.data, session.kernel.state, "ui.court.reconvenes"))
		return
	_render_suggestions(report)

func top_bar() -> TopBar:
	return %TopBar

## The left column (the FACTS column, invariant 10): the WAR ROOM widens over it.
func left_column() -> PanelContainer:
	return %LogPanel

func map_panel() -> PanelContainer:
	return %MapPanel

func suggestion_buttons() -> Array:
	return _suggestion_buttons

## Natural-language suggestion buttons: the pitch template IS the
## label - traits are passed as [] so labels stay generic (court has no
## on-screen speaker left to tint them for; that nuance lives on the
## conversation stage's pitch beats instead). {tradeoff} is stripped from
## the label itself (passed empty + strip_edges) since the tooltip already
## carries the tradeoff text in full, with the whole price under it (OfferButton).
func _render_suggestions(report: TickReport) -> void:
	for child in suggestions_box.get_children():
		child.queue_free()
	_suggestion_buttons = []
	var kernel := session.kernel
	var today := SuggestionGenerator.today(kernel.data, kernel.state, report, ConcernScanner.today(kernel.state, kernel.data, report))
	for made: Dictionary in report.suggestions:
		var taken := __taken(made["request"])   # one given stands, shown as taken
		var key := SuggestionGenerator.order_key(made["request"])
		if not taken and not today.has(key):
			continue
		var sug: Dictionary = made if taken else today[key]
		var i := _suggestion_buttons.size()
		var b := OfferButton.new()
		b.offer = sug
		b.focus_mode = Control.FOCUS_NONE
		# A lettered response ("A. Raise the levies"), left-aligned.
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = taken
		__word_suggestion(b, i)
		b.pressed.connect(_on_suggestion.bind(sug, b))
		# Suggestions surface in sequence, not all at once;
		# hidden buttons still answer pressed() in tests.
		# weakref: freed buttons must not leave dangling lambda captures.
		b.visible = false
		var ref: WeakRef = weakref(b)
		get_tree().create_timer(0.3 * i).timeout.connect(func() -> void:
			var btn: Button = ref.get_ref()
			if btn != null:
				btn.visible = true)
		suggestions_box.add_child(b)
		_suggestion_buttons.append(b)

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The suggestions in the current language; the log keeps the words it was written in.
func reword() -> void:
	if session.kernel.state == null:
		return
	for i in _suggestion_buttons.size():
		if is_instance_valid(_suggestion_buttons[i]):
			__word_suggestion(_suggestion_buttons[i], i)


func __word_suggestion(b: OfferButton, i: int) -> void:
	b.text = "%s.  %s" % [char(65 + i), TemplateVoicer.line_for(session.kernel.data,
		"pitch_" + String(b.offer["pitch_key"]), [],
		session.kernel.state.tick, {"tradeoff": ""}).strip_edges()]


## Whether this order was already given this month, here or in a talk: its
## suggestion shows as taken, for whatever gold it was given: the sum follows the purse and
## the stores through the month. The kernel keeps the month's orders.
func __taken(request: ActionRequest) -> bool:
	var but_the_gold := func(params: Dictionary) -> Dictionary:
		var rest := params.duplicate()
		rest.erase("gold")
		return rest
	return session.kernel.state.recent_outcomes.any(func(o: OrderOutcome) -> bool:
		return o.action_code == request.action_code and but_the_gold.call(o.params) == but_the_gold.call(request.params))


func _on_suggestion(sug: Dictionary, btn: Button) -> void:
	var outcome: OrderOutcome = await session.ask(&"try_execute", [sug["request"]])
	if not outcome.ok:
		_log("herald", Words.text(session.kernel.data, session.kernel.state, outcome.error))
		if session.kernel.current_report != null:   # one that no longer holds leaves the column
			_render_suggestions(session.kernel.current_report)
		return
	var line: String = TemplateVoicer.line_for(session.kernel.data,
		"outcome_" + String(sug["request"].action_code), [], session.kernel.state.tick)
	_log("herald", line + _promise_kept_suffix(outcome))
	__explain()
	if is_instance_valid(btn):  # a month closed meanwhile brought new ones
		btn.disabled = true  # only this button - the rest are still valid orders

func _on_free_text_submitted(text: String) -> void:
	if text.strip_edges() == "":
		return
	free_text.editable = false
	_log("You", text)
	session.submit_free_text(text, func(res: Session.OrderReply) -> void:
		# The order box always re-enables once the order is answered.
		free_text.editable = true
		free_text.clear()
		_told_ms = Time.get_ticks_msec()
		if not res.is_ok():
			_log("herald", Words.say(session.kernel.data, session.kernel.state, "ui.court.cannot", {"why": res.error}))
		else:
			for done in res.done.executed:
				if done is OrderOutcome.OfEvent:
					_log("herald", Words.text(session.kernel.data, session.kernel.state, done.notes))
					continue
				# The in-character reply IS the consult's voice — skip its
				# canned outcome template.
				if res.said != null and done.action_code == "COUNCIL_CONSULT":
					continue
				var line: String = TemplateVoicer.line_for(session.kernel.data,
					"outcome_" + done.action_code, [], session.kernel.state.tick)
				_log("herald", line + _promise_kept_suffix(done))
			for refused in res.done.rejected:
				_log("herald", Words.say(session.kernel.data, session.kernel.state, "ui.court.cannot", {"why": refused.error}))
			# The speaker's narrative, then the ledger lines that actually
			# applied: what the court said and what the
			# record shows sit together, so an overreaching narrative is
			# visible as such.
			if res.said != null:
				_log(res.said.speaker, Words.text(session.kernel.data, session.kernel.state, res.said.text))
			for line: Variant in res.done.ledger:
				_log("Ledger", Words.text(session.kernel.data, session.kernel.state, line))
			__explain())

## The ministers explain what is new to the king in the orders he has given.
func __explain() -> void:
	for lesson in session.take_lessons(func(_id: String) -> bool: return true):
		_log(lesson.speaker, " ".join(Words.each(session.kernel.data, session.kernel.state,
			ConversationBeats.lesson_lines(lesson, session.kernel.state, session.kernel.data))))

func text_box() -> LineEdit:
	return free_text

## Ask on a card pre-fills the order box and brings the council up so the
## player can send it.
func ask_about(text: String) -> void:
	_map3d.clear_selection()
	_set_right("council")
	free_text.text = text
	free_text.caret_column = text.length()
	free_text.grab_focus()

## As ConversationScene's: a kept promise rides along as a
## pseudo-effect on the outcome (metric == "promise" - see
## ActionSystem.execute's promise loop), with no template lookup of its own;
## its reason string IS the line ("a promise kept: <label>"), so it's
## appended verbatim rather than routed through TemplateVoicer.line_for.
func _promise_kept_suffix(outcome: OrderOutcome) -> String:
	var suffix := ""
	for reason: Variant in outcome.reasons_under("promise"):
		suffix += " " + Words.text(session.kernel.data, session.kernel.state, reason)
	return suffix

## Plain-Label log line, newest last, capped at LOG_CAP (no portraits, no
## per-speaker frames - just the order/result text).
func _log(speaker: String, text: String) -> void:
	var l := Label.new()
	l.text = "%s: %s" % [ConversationScene.speaker_name(session.kernel.data, session.kernel.state, speaker), text]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_box.add_child(l)
	while log_box.get_child_count() > LOG_CAP:
		var oldest := log_box.get_child(0)
		log_box.remove_child(oldest)
		oldest.queue_free()
	_scroll_log_to_bottom.call_deferred()

func _scroll_log_to_bottom() -> void:
	await get_tree().process_frame
	_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)

## Test seam.
func country_panel() -> CountryPanel:
	return _country_panel
