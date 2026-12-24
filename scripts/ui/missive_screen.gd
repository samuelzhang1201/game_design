class_name MissiveScreen
extends Control
## The Missive board (layout B): four credibility columns on the left
## two-thirds, the reading desk on the right third. Letters come from
## MissiveLog; selecting one reads it; Show on map hands the subject to
## the shell. Columns are the letters' own — nothing is dragged.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal show_requested(subject: MapTarget)
## A letter that tells a battle's end asks for its result.
signal result_requested(battle_id: int)
## A note's press on the WAR ROOM's easel (board-only mode): the room opens
## the letter on the full board; the easel's own board never reads it.
signal note_chosen(id: int)

const HEADERS := ["truth", "credible", "consult", "rumour"]
## An empty column is simply empty: no column carries a description.

## The pin astride a note's top edge, design px (at 12 it reads as a speck).
const PIN_PX := 18.0
## A note's width, design px: a slip pinned in its column, not the column's
## full width.
const NOTE_WIDTH := 150.0

## The frame's fixed corner margin (left/right/bottom, and the floor for its
## top edge before any screen's top bar height is known).
const FRAME_MARGIN := 48.0
## Clearance kept between the top bar's bottom edge and the frame.
const FRAME_TOP_GAP := 8.0

## A note's slips (aged, ruled, the desk's ruled in gold)
## and the pin astride it — edited in the inspector.
const NOTE := preload("res://assets/2D/ui/missive_board/styles/note.tres")
const NOTE_LIT := preload("res://assets/2D/ui/missive_board/styles/note_lit.tres")
const NOTE_HOVER := preload("res://assets/2D/ui/missive_board/styles/note_hover.tres")
const NOTE_PRESSED := preload("res://assets/2D/ui/missive_board/styles/note_pressed.tres")
const PIN := preload("res://assets/2D/ui/missive_board/pin.png")

var _selected := -1
var _board_only := false

@onready var _columns: Dictionary = {
	"truth": %TruthNotes, "credible": %CredibleNotes, "consult": %ConsultNotes, "rumour": %RumourNotes}


func _enter_tree() -> void:
	session = Session.of(self)


## The board's look is scenes/screens/missive_screen.tscn (the look
## lives in the editor): the carved frame over the wood (frame.tres, its fill
## board_wood.tres), the plaques, the desk's parchment casting its shadow
## (desk.tres), the letter's ink (the MissiveLetter* kinds); the notes made
## here wear note*.tres and the MissiveNote kind, the desk's facts MissiveFact.
func _ready() -> void:
	%Close.pressed.connect(func() -> void: visible = false)
	%ShowOnMap.pressed.connect(_show_on_map)
	%OpenResult.pressed.connect(func() -> void:
		result_requested.emit(int(MissiveLog.find(session.kernel.state, _selected)["battle_id"])))
	# The desk's painting follows its OWN width at
	# ui_missive_desk_painting_aspect, recomputed live as the column changes.
	%DeskPainting.resized.connect(_fit_desk_painting)
	%Letter.resized.connect(_fit_desk_painting)
	visibility_changed.connect(func() -> void:
		if visible:
			refresh())
	# the bond's page tells the realm as it stands (MissiveLog.facts_of)
	session.on(&"revision", func() -> void:
		if visible and session.kernel.state != null and MissiveLog.find(session.kernel.state, _selected).has("bond"):
			_fill_desk())


## A soft shadow cast by a piece lying on the board (drawn under it as its
## ScaledNineSlice.fill): nothing but the shadow — the art covers the rest.
static func _shadow(sz: int, offset: Vector2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.shadow_color = Color(0, 0, 0, 0.55)
	s.shadow_size = sz
	s.shadow_offset = offset
	return s


## width / ui_missive_desk_painting_aspect = height, so a wider desk column
## still shows the whole rider, not a taller crop of the same slice. On a window wide for its
## height it stops at ui_missive_desk_painting_share of the desk's, shown whole in the middle, so
## that the letter under it keeps its room.
func _fit_desk_painting() -> void:
	var aspect := session.kernel.data.bal("ui_missive_desk_painting_aspect")
	if aspect <= 0.0:
		return
	var h: float = %DeskPainting.size.x / aspect
	var most: float = %Letter.size.y * session.kernel.data.bal("ui_missive_desk_painting_share")
	%DeskPainting.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if h > most else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	h = minf(h, most)
	if not is_equal_approx(%DeskPainting.custom_minimum_size.y, h):
		%DeskPainting.custom_minimum_size.y = h


## The board alone, filling this control, for the WAR ROOM's easel: no
## desk, no close, no dim.
func set_board_only(on: bool) -> void:
	_board_only = on
	%Desk.visible = not on
	%Close.visible = not on
	get_node("Dim").visible = not on
	if on:
		%Frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	refresh()


func board_only() -> bool:
	return _board_only


## The frame's top edge, at least the fixed corner margin and never above
## the active screen's own top bar (the fixed 48 px margin alone is shorter
## than a two-line TopBar and sits under the purse row's lower half).
## ShellTools calls this with that screen's TopBar.bar_height() —
## 0.0 before one is known, which keeps the fixed margin.
func set_top_inset(top_bar_bottom: float) -> void:
	%Frame.offset_top = maxf(FRAME_MARGIN, top_bar_bottom + FRAME_TOP_GAP)


func refresh() -> void:
	if MissiveLog.find(session.kernel.state, _selected).is_empty():
		_selected = -1
	for col: String in _columns:
		var box: VBoxContainer = _columns[col]
		for c in box.get_children():
			box.remove_child(c)  # gone now, not at the frame's end
			c.queue_free()
		for m: Dictionary in __board_order(MissiveLog.column(session.kernel.state, col)):
			box.add_child(_note(m))
	_fill_desk()


## A column's notes as they hang: the page of a bond that stands first, so that newer
## letters never sink it; the rest as they came, newest first.
func __board_order(letters: Array) -> Array:
	var standing := func(m: Dictionary) -> bool: return m.has("bond")
	return letters.filter(standing) + letters.filter(func(m: Dictionary) -> bool: return not standing.call(m))


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The notes and the letter on the desk in the current language.
func reword() -> void:
	if visible and session.kernel.state != null:
		refresh()


func notes_in(col: String) -> int:
	return MissiveLog.column(session.kernel.state, col).size()


func select(id: int) -> void:
	_selected = id
	session.send(&"mark_missive_read", [id])
	refresh()
	var root := get_parent() as GameShell
	if root != null:
		root.tools.refresh_missive_badge(false)


func selected() -> int:
	return _selected


func desk_text() -> String:
	var out := String(%LetterTitle.text) + "\n" + String(%LetterMeta.text)
	for c in %LetterFacts.get_children():
		out += "\n" + String((c as Label).text)
	return out


func show_on_map_button() -> Button:
	return %ShowOnMap


func desk_painting() -> TextureRect:
	return %DeskPainting


func _note(m: Dictionary) -> Button:
	var b := Button.new()
	b.name = "Note%d" % int(m["id"])
	# the date is one unbreakable unit: a narrow column breaks it "Year / 1"
	b.text = "%s\n%s" % [Words.text(session.kernel.data, session.kernel.state, m["title"]), Words.text(session.kernel.data, session.kernel.state, Calendar.date_of_day(int(m["day"]))).replace(" ", "\u00a0")]
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size.x = NOTE_WIDTH
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	var id := int(m["id"])
	# Every note is an AGED SLIP with its own ruled border:
	# the one on the desk wears the gold-ruled
	# slip, hover and press a shade darker, all in the letter's dark ink.
	b.theme_type_variation = &"MissiveNote"
	b.add_theme_stylebox_override("normal", NOTE_LIT if id == _selected else NOTE)
	b.add_theme_stylebox_override("hover", NOTE_HOVER)
	b.add_theme_stylebox_override("pressed", NOTE_PRESSED)
	b.pressed.connect(func() -> void:
		if _board_only:
			note_chosen.emit(id)
		else:
			select(id))
	if PIN != null:
		var chip := TextureRect.new()
		chip.texture = PIN
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# anchored top-centre: the pin astride the note's top edge
		chip.anchor_left = 0.5
		chip.anchor_right = 0.5
		chip.anchor_top = 0.0
		chip.anchor_bottom = 0.0
		chip.offset_left = -PIN_PX * 0.5
		chip.offset_right = PIN_PX * 0.5
		chip.offset_top = -PIN_PX * 0.5
		chip.offset_bottom = PIN_PX * 0.5
		b.add_child(chip)
	return b


func _fill_desk() -> void:
	# remove_child() BEFORE queue_free(), as
	# refresh()'s note-clearing loop already does — a queue_free() alone
	# leaves the old label in the tree (and in get_children()) until the
	# deferred free actually runs, so get_child(0) right after a re-fill can
	# still read the PREVIOUS call's label.
	for box: Control in [%LetterFacts, %LetterOrders]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	%LetterHint.visible = false
	var m := MissiveLog.find(session.kernel.state, _selected)
	%ShowOnMap.visible = not m.is_empty()
	%OpenResult.visible = not (m.get("details", {}) as Dictionary).is_empty()
	if m.is_empty():
		%LetterTitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.missive.choose")
		%LetterMeta.text = ""
		%DeskPainting.visible = false
		return
	# A letter about the LEDGER's books (an audit) has no place on the map:
	# its button opens the LEDGER instead; one about a faction, the faction's page.
	var opens := "ui.missive.show_on_map"
	match MissiveLog.subject_of(m).kind:
		MapTarget.Kind.LEDGER:
			opens = "ui.missive.open_ledger"
		MapTarget.Kind.FACTION:
			opens = "ui.missive.open_faction"
	%ShowOnMap.text = Words.say(session.kernel.data, session.kernel.state, opens)
	%LetterTitle.text = Words.text(session.kernel.data, session.kernel.state, m["title"])
	%LetterMeta.text = "%s · %s" % [Words.text(session.kernel.data, session.kernel.state, Calendar.date_of_day(int(m["day"]))), Words.say(session.kernel.data, session.kernel.state, "ui.missive.column." + String(m["column"]))]
	var tex: Texture2D = GameArt.table(GameArt.COURIER_PAINTINGS).of("delivered") as Texture2D \
		if String(m.get("kind", "")) == "receipt" else null
	%DeskPainting.texture = tex
	%DeskPainting.visible = tex != null
	# the facts in the letter's dark ink (the MissiveFact kind)
	for f: Dictionary in MissiveLog.facts_of(session.kernel.data, session.kernel.state, m):
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.text = "%s: %s" % [Words.text(session.kernel.data, session.kernel.state, f["label"]), Words.text(session.kernel.data, session.kernel.state, Intel.text_of(f))]
		l.theme_type_variation = &"MissiveFact"
		%LetterFacts.add_child(l)
	_fill_orders(m)


## The letter's orders (MissiveLog.actions_of), a button each below its facts on the same scroll, as a card's
## orders are drawn (MapDetailPanel._fill_orders): grey with the refusal as its
## tooltip when the kernel would refuse it now.
func _fill_orders(m: Dictionary) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var offers := MissiveLog.actions_of(data, state, m)
	for i in offers.size():
		var offer := offers[i]
		var b := Button.new()
		b.name = "LetterOrder_%d" % i
		b.text = UiPalette.command_label(Words.text(data, state, offer.label))
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = &"Command"
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = not offer.allowed()
		b.tooltip_text = Words.text(data, state, offer.error)
		b.pressed.connect(func() -> void: _give_order(offer.request))
		%LetterOrders.add_child(b)


## A letter's order: through the session to the kernel, which validates and
## executes it; then the desk is drawn again, so an order now refused is grey
## with its reason. A refusal of this one (what refuses it came after the desk
## was drawn) is said under the orders, as a card's is, until the desk is next
## drawn (_fill_desk).
func _give_order(request: ActionRequest) -> void:
	var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
	refresh()
	if not outcome.ok:
		%LetterHint.text = Words.text(session.kernel.data, session.kernel.state, outcome.error)
		%LetterHint.visible = %LetterHint.text != ""


func _show_on_map() -> void:
	var m := MissiveLog.find(session.kernel.state, _selected)
	if m.is_empty():
		return
	visible = false
	show_requested.emit(MissiveLog.subject_of(m))
