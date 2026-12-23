class_name ScreenLayout
extends RefCounted
## The gameplay screens' shared frame: a left
## column laid over the map while something is chosen, the map filling the middle, and ONE right slot
## that is empty by default — the council column takes it when the player
## enters the council (the ENTER THE COUNCIL handle on the right edge) — and
## the map widens to the edge when the slot is empty.
##
## The columns divide by kind: the left column is
## the FACTS column (the realm dashboard, the dossier on the stage, the
## hovered country, the host, the fact card of a clicked map element) and
## the right slot is PEOPLE AND TALK. Each screen orders its own left column
## (_refresh_left); this only places the two of them. LEFT_WIDTH is fixed,
## so what goes in the column wraps and scrolls rather than widening it.
##
## Everything is placed in the 1280x720 design viewport. On THE WAR TABLE the
## scenes carry the layout and call `open_right` whenever the slot changes; the
## leather (balance ui_war_table 0) is laid out in code by `apply`. Stateless.

const MARGIN := 8.0
const GAP := 8.0

## The screen's edge margin and the gap between its columns: THE WAR TABLE
## spreads its papers apart so the table shows between them (balance
## ui_table_margin_px / ui_table_gap_px); leather keeps MARGIN / GAP.
static func margin() -> float:
	return WarTable.num("ui_table_margin_px", MARGIN) if UiPalette.war_table() else MARGIN

static func gap() -> float:
	return WarTable.num("ui_table_gap_px", GAP) if UiPalette.war_table() else GAP

## The gap between the map and the council column when it is open: the column
## is leather held up to the eye, not paper on the table, and the audience
## window needs the map's width (ui_table_right_gap_px).
static func right_gap() -> float:
	return WarTable.num("ui_table_right_gap_px", GAP) if UiPalette.war_table() else GAP
const LEFT_WIDTH := 240.0
## The council and dialogue column. At 300 the talk is a narrow strip when the
## transcript has a readable size.
const RIGHT_WIDTH := 400.0
## The conversation stage's council column: the talk is
## on the sheet over the map and the column holds the room and the
## record, so it is 80 px narrower.
const TALK_WIDTH := 320.0
const HANDLE_LENGTH := 192.0
const HANDLE_THICKNESS := 28.0
## How far in from the map panel's top-right corner the council button sits.
const HANDLE_INSET := 14.0

## Room the bottom chrome needs: the news strip and the tab bar.
static func bottom_inset() -> float:
	# On THE WAR TABLE the news is a slip between the bookmarks, which hang
	# straight from under the sheet: only the bookmarks' band is kept.
	if UiPalette.war_table():
		return BottomBar.BAR_HEIGHT
	return NewsTicker.STRIP_HEIGHT + BottomBar.BAR_HEIGHT + 6.0

## Lay out one screen. `top` is where the columns start (below the top bar);
## `right_panels` are every control that can occupy the right slot (they are
## placed alike; the screen decides which one is visible); `right_open` says
## whether the slot is taken, which narrows the map; `right_width` is the
## slot's width on this screen.
static func apply(top: float, left: Control, map: Control, right_panels: Array,
		right_open: bool, right_width: float = RIGHT_WIDTH) -> void:
	var bottom := bottom_inset()
	var m := margin()
	var right_inset := m + (right_width + right_gap() if right_open else 0.0)
	# the map runs to the screen's margin: the facts column lies over it,
	# shown only while something is chosen
	var middle_left := m
	if left != null:
		_place(left, Vector2(0, 0), Vector2(0, 1), m, top, m + LEFT_WIDTH, -bottom)
	if map != null:
		# on THE WAR TABLE the bookmarks hang from under the map sheet: the
		# sheet alone reaches down over their tops (ui_bookmark_tuck_px)
		var tuck := WarTable.num("ui_bookmark_tuck_px", 8.0) if UiPalette.war_table() else 0.0
		_place(map, Vector2(0, 0), Vector2(1, 1), middle_left, top, -right_inset, -(bottom - tuck))
	for panel in right_panels:
		if panel != null:
			_place(panel, Vector2(1, 0), Vector2(1, 1), -(m + right_width), top, -m, -bottom)

## A screen whose layout is AUTHORED in its scene (the
## editor's layout is the game's): the columns, the map, the seal and the
## right slot keep the places the scene gives them, and opening the slot only
## brings the map's right edge in to `gap` short of the panel's left edge;
## `closed_right` is the map's own offset_right from the scene.
static func open_right(map: Control, closed_right: float, panel: Control, gap_px: float,
		open: bool) -> void:
	map.offset_right = panel.offset_left - gap_px if open else closed_right

## The ENTER THE COUNCIL handle: a tab standing on the right edge, its text
## running upward, shown only while the right slot is empty.
static func make_handle(text: String) -> Button:
	if UiPalette.war_table() and _handle_is_button():
		# THE WAR TABLE: the order as the council's wax seal
		# (its look scenes/war_table/council_seal.tscn).
		var seal: Button = (load("res://scenes/war_table/council_seal.tscn") as PackedScene).instantiate()
		seal.text = text
		return seal
	var b := Button.new()
	b.name = "CouncilHandle"
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	if _handle_is_button():
		# The game's core move as its one primary button, level, over the
		# map's top-right corner (balance ui_council_button).
		UiPalette.primary_button(b, 15)
		UiPalette.command_button(b)
		return b
	UiPalette.style_tab(b, 14)
	b.size = Vector2(HANDLE_LENGTH, HANDLE_THICKNESS)
	b.pivot_offset = Vector2.ZERO
	b.rotation = -PI / 2.0
	return b

static func _handle_is_button() -> bool:
	var repo := UiPalette.data()
	return repo != null and float(repo.balance.get("ui_council_button", 0.0)) > 0.0

static func place_handle(handle: Control, top: float) -> void:
	if _handle_is_button():
		var w := handle.get_combined_minimum_size().x
		var h := handle.get_combined_minimum_size().y
		handle.anchor_left = 1.0
		handle.anchor_right = 1.0
		var inset := (WarTable.num("ui_seal_inset_px", HANDLE_INSET) + WarTable.num("ui_sheet_margin_px", 13.0)) \
			if UiPalette.war_table() else HANDLE_INSET
		handle.offset_right = -margin() - inset
		handle.offset_left = handle.offset_right - w
		handle.offset_top = top + inset
		handle.offset_bottom = handle.offset_top + h
		return
	# Rotated -90° about its top-left corner, a (length x thickness) button
	# occupies x in [0, thickness] and y in [-length, 0] from its position.
	handle.anchor_left = 1.0
	handle.anchor_right = 1.0
	handle.offset_left = -margin() - HANDLE_THICKNESS
	handle.offset_top = top + HANDLE_LENGTH + 12.0
	handle.offset_right = handle.offset_left + HANDLE_LENGTH
	handle.offset_bottom = handle.offset_top + HANDLE_THICKNESS

static func _place(c: Control, anchor_min: Vector2, anchor_max: Vector2,
		left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_left = anchor_min.x
	c.anchor_top = anchor_min.y
	c.anchor_right = anchor_max.x
	c.anchor_bottom = anchor_max.y
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


## `column` moved along to `x`. Its offsets move, not its position: a position is written with the size
## of the moment, and while a card's text is being laid out that is thousands of px high and stays.
static func __put_at_x(x: float, column: Control) -> void:
	var by := x - column.position.x
	column.offset_left += by
	column.offset_right += by


## The left column laid down on the map: it
## slides in from the screen's left edge, its shadow with it, eased out over
## `ui_column_slide_seconds`, and back out eased in when nothing is chosen;
## `done` runs once it is out and hidden (at once with no slide). A slide
## the other way is turned round where it is.
static func slide_column(column: Control, open: bool, done := Callable()) -> void:
	var data := Session.of(column).kernel.data  # once a slide: a lookup walks the tree
	var secs := data.bal("ui_column_slide_seconds")
	var tw: Tween = column.get_meta("slide_tween") if column.has_meta("slide_tween") else null
	var sliding := tw != null and tw.is_valid()
	if sliding and bool(column.get_meta("slide_open")) == open:
		return
	if not sliding and column.visible == open:
		if done.is_valid():
			done.call()
		return
	var rest: float = float(column.get_meta("slide_rest_x")) if sliding else column.position.x
	if sliding:
		tw.kill()
		column.remove_meta("slide_tween")
	if secs <= 0.0 or not column.is_inside_tree():
		__put_at_x(rest, column)
		column.visible = open
		if done.is_valid():
			done.call()
		return
	var away := -(column.size.x + data.bal("ui_column_slide_clear_px"))
	if open and not column.visible:
		__put_at_x(away, column)
		column.visible = true
	tw = column.create_tween()
	column.set_meta("slide_tween", tw)
	column.set_meta("slide_open", open)
	column.set_meta("slide_rest_x", rest)
	tw.tween_method(__put_at_x.bind(column), column.position.x, rest if open else away, secs) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if open else Tween.EASE_IN)
	tw.finished.connect(func() -> void:
		column.remove_meta("slide_tween")
		if open:
			return
		column.visible = false
		__put_at_x(rest, column)
		if done.is_valid():
			done.call())
