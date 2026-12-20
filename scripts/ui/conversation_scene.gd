class_name ConversationScene
extends Control
## VN stage (R3/R4/R5). Layout (user rulings 2026-09-09, ScreenLayout): the
## LEFT column is FACTS — the realm dashboard, the hovered country, the host,
## a clicked map element's card; the MAP fills the middle; the RIGHT slot is
## empty by default and the council column (where you stand, who is present,
## MOVE, and the full record of what was said) opens from the ENTER THE
## COUNCIL handle on the right edge.
##
## The AUDIENCE WINDOW is a sheet on the table: while a beat holds the stage a
## sheet of paper lies along the foot of the map, and the speaker stands at its
## left behind it, cut at the waist by its top edge, with no frame. On the
## sheet: their name (its first letter in rubric) with seat and house, one ink
## line for their opinion (its reasons on hover), their words, the options as
## written ¶ lines each with its cost under it, and the typed order as a ruled
## line in the king's own hand. Their record (traits, skills, the BIO / SKILLS /
## TIES pages) is the LEFT column's person card, opened by a click on the name.
## An event's illustration is a painting laid above the sheet beside its
## presenter; the opening narration's two busts stand over its two ends.
## Beats advance on Continue / reply / choice.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal finished
## A councillor's miniature by the seal was clicked while they bring an event
##GameRoot opens it in an audience with them.
signal audience_requested(id: String)

var _beats: Array = []
var _index := -1
## The opening narration's two busts: Lord Malvern's over the
## sheet's left end, the player's over its right. Each is a holder the editor
## places in the scene (shown only while the narration is up) holding a box
## Control that SpeakerDossier.fill_figure lays the figure into; unset, the
## pages still read, just without the busts. The text is the narrator's, not a speaker's, so BOTH
## are lit (R2); `narration_dim` is the tint of the side that is not speaking and
## is white by default (an editor choice, never a colour in code).
@export var narration_left_frame: Control
@export var narration_right_frame: Control
@export var narration_left: Control
@export var narration_right: Control
@export var narration_dim: Color = Color(1, 1, 1)
## Running transcript of the conversation, newest last — each entry
## {"speaker": name, "line": bbcode, "n": serial}. The right column's record
## shows the whole exchange, not just the latest line (user requirement);
## when the player has singled people out, only lines between
## them and the player are shown (user request 2026-08-31). Reset per
## conversation, capped.
var _history: Array = []
const HISTORY_CAP := 60
## Serial of the next line said, and of the first line of the current beat:
## the audience window shows only this beat's exchange (the record keeps it
## all). Serials, not indices, because the cap drops lines off the front.
var _said := 0
var _beat_start := 0
var _report: TickReport
## Who the sheet's name line names (a speaker's name or code, as said lines
## carry it): their lines on the sheet need no name before them.
var _sheet_speaker := ""
var _text_label: RichTextLabel
var _speech_label: RichTextLabel
var _replies_box: VBoxContainer
var _free_text: LineEdit
var _map3d: Map3DView
var _map3d_theme := ""
var _map3d_military := false
## The hovered country's card, overlaying the minister column.
var _country_panel: CountryPanel
## The clicked map element's fact card, in the left column (MapDetailPanel).
var _detail: MapDetailPanel
## The left column's default content.
var _dashboard: RealmDashboard
## The realm's host, in the left column while the MILITARY layer is on.
var _military: MilitaryPanel
## Whether the MILITARY tab is lit (GameRoot owns the state; this follows).
var _military_view := false
## Whether the Crown has asked for the realm's card (session.realm_card_requested).
var _realm_view := false
## What the left column showed last, kept on it while it slides out.
var _left_shown: Control
var _continue_btn: Button
var _panel: PanelContainer
var _scroll: ScrollContainer
var _resolved_event := false
## The person on the sheet: the left column's card (plate, skills and the
## BIO / SKILLS / TIES pages).
var dossier: SpeakerDossier
## Whether the player opened that card (a click on the name on the sheet).
var _person_view := false

## Seconds between reply buttons appearing (user ruling 2026-08-30: orders
## and suggestions surface in sequence, not all at once).
const REPLY_REVEAL_STEP := 0.3
## How tall the sheet lies, design px: a minister's beat and the narration
## (one height, so the sheet never jumps between pages), and an event, whose
## authored prose runs longer. The scene's values (the layout is edited in the
## editor).
@export var sheet_height := 224.0
@export var event_sheet_height := 330.0
## Seconds the sheet takes to be laid down when the stage opens.
const SHEET_LAY_TIME := 0.2

func _enter_tree() -> void:
	session = Session.of(self)


## The screen's look lives in scenes/screens/conversation.tscn and is edited in the
## editor: THE WAR TABLE's oak, sheet, report and seal
## as on the court, the talk's sheet and its ink kinds (paper_theme.tres), the
## person card, the council column. _ready fetches
## the nodes and wires signals; dynamic content (the figure, trait chips,
## options) is spawned at runtime below. Under balance ui_war_table 0
## it puts the 2026-09-28 leather on instead (_dress_leather).
func _ready() -> void:
	# The council column is hidden until the player enters it (user ruling):
	# the seal opens it, LEAVE closes it.
	if UiPalette.war_table():
		_handle = %CouncilHandle
		var seal := _handle as WaxSeal
		seal.council_requested.connect(enter_council)
		seal.councillor_chosen.connect(func(id: String) -> void:
			if session.kernel.state != null and id == ConversationBeats.event_presenter(session.kernel.state, session.kernel.data):
				audience_requested.emit(id)
			else:
				seek(id))
	else:
		_dress_leather()
		_handle.pressed.connect(enter_council)
	%LeaveButton.pressed.connect(leave_council)
	# %MinisterPanel is the LEFT column — the facts column (ruling).
	# Hovering a country swaps the column to its card and back
	# again (user request 2026-09-09).
	_country_panel = CountryPanel.attach(%MinisterPanel.get_node("MVBox"))
	# The left column shows the realm at a glance by default (user ruling).
	_dashboard = RealmDashboard.attach(%MinisterPanel.get_node("MVBox"))
	# The rest of the facts column: the host while
	# the military layer is on, and the card of whatever was clicked.
	_military = MilitaryPanel.attach(%MinisterPanel.get_node("MVBox"))
	_detail = MapDetailPanel.create()
	_detail.name = "DetailPanel"
	%MinisterPanel.get_node("MVBox").add_child(_detail)
	_detail.ask_enabled = true
	_detail.ask_requested.connect(_fill_talk_box)
	# The world map fills the middle zone on every gameplay screen (user
	# ruling 2026-09-03) — the 3D map, the only one — and the
	# audience window draws above it; a click opens the fact card in the left
	# column (user ruling 2026-09-09), whose Ask pre-fills the talk box and
	# never sends (spec 2026-09-08).
	_map3d = MapScreen.attach(%MapPanel, _detail, _country_panel, _refresh_left, %ArmyOrders,
		TitleRealm.take_handed(session))  # the title's live map, as the reign begins
	%SpyOrders.follow(_map3d, %ArmyOrders)
	_detail.visibility_changed.connect(_refresh_left)
	# The host opens from a regiment's card and closes back (
	# the MILITARY tab is gone; the regiments are always on the map).
	_detail.host_requested.connect(func() -> void:
		_detail.show_card({})
		set_military_view(true))
	_military.closed.connect(func() -> void: set_military_view(false))
	session.realm_card_requested.connect(toggle_realm_card)
	if UiPalette.war_table():
		# the report writes in paper ink and is drawn only as tall as the
		# realm's card (the compass is the map's own, at its top-left)
		WarTable.ink_column(%MinisterPanel)
		WarTable.fit_report(%MinisterPanel, _dashboard)
	dossier = SpeakerDossier.new(self)
	dossier.pages_take_speech = false
	dossier.show(false)
	dossier.build()
	%NameLine.gui_input.connect(_on_name_input)
	_panel = %DialoguePanel
	_scroll = %DialogueScroll
	_text_label = %TextLabel
	_speech_label = %SpeechLabel
	_replies_box = %RepliesBox
	_free_text = %FreeText
	_free_text.max_length = int(session.kernel.data.bal("prompt_max_chars"))
	_free_text.text_submitted.connect(_on_free_text)
	_continue_btn = %ContinueButton
	_continue_btn.pressed.connect(_on_continue)
	%MoveButton.pressed.connect(_open_move_popup)
	%AudienceLayer.visible = false
	%AudienceLayer.visibility_changed.connect(_render_history)
	session.on(&"revision", func() -> void:
		if is_inside_tree():
			_refresh_location())
	_refresh_location()
	_map_right = %MapPanel.offset_right
	_set_right("")
	%MinisterPanel.visible = false   # nothing is chosen yet: no slide out at the start
	_refresh_left()

## The leather chrome (balance ui_war_table 0): no table, no seal;
## the map and the facts column in the 2026-09-28 dark leather, and ENTER THE
## COUNCIL the screen's primary button. The audience window, the popup and
## the council column are leather either way (scenes/screens/conversation.tscn).
func _dress_leather() -> void:
	_leather = true
	%Bg.color = UiPalette.BG_SCREEN
	%Bg.z_index = 0
	%Table.queue_free()
	%CouncilHandle.queue_free()
	%MapPanel.add_theme_stylebox_override("panel",
		UiPalette.panel_style(UiPalette.BORDER_GOLD, 2, 4, "map"))
	%MinisterPanel.add_theme_stylebox_override("panel",
		UiPalette.panel_style(UiPalette.BORDER_GOLD, 2, 16, "column"))
	%MinisterPanel.theme = null
	%MinisterPanel.remove_meta("paper_ground")
	_handle = ScreenLayout.make_handle(Words.say(session.kernel.data, session.kernel.state, "ui.court.enter"))
	add_child(_handle)

## What holds the right slot: "" (nothing, the map runs to the edge) or
## "council". The fact card lives in the left column, so it never competes
## for this slot (left = facts, right = people).
var _right := ""
var _handle: Button
## The table between the map and the council column while it is open, design
## px — the scene's (the layout is edited in the editor).
@export var council_gap := 8.0
## The map's right edge with the council column shut, from the scene.
var _map_right := 0.0
## The 2026-09-28 leather (ui_war_table 0) lays itself out in code.
var _leather := false

func _set_right(mode: String) -> void:
	_right = mode
	%DialoguePanel.visible = mode == "council"
	_handle.visible = mode == ""
	_layout()

## Who holds the left column, highest claim first: the card of a clicked
## object, the person on the sheet once their name is clicked, the country
## under the cursor, the host while the military layer is on, then the realm's
## card the Crown asked for. With none of them chosen the column is hidden and
## the map shows whole; a hover alone never opens it. A map click puts the
## person's card away again.
func _refresh_left() -> void:
	if _detail == null:
		return
	var card := _detail.has_content()
	if card:
		_person_view = false
	var person := _person_view and dossier != null and dossier.up
	var open := card or person or _military_view or _realm_view
	if not open and %MinisterPanel.visible:
		# laid back off the map: what it showed stays on it until it is out
		if _left_shown != null and is_instance_valid(_left_shown):
			_left_shown.visible = true
		ScreenLayout.slide_column(%MinisterPanel, false, _refresh_left)
		return
	var country := open and not card and not person and _country_panel.has_content()
	_detail.visible = card
	%PersonCard.visible = person and not card
	_country_panel.visible = country
	_military.visible = _military_view and not (card or person or country)
	_dashboard.visible = _realm_view and not (card or person or country or _military_view)
	_left_shown = null
	for c: Control in [_detail, %PersonCard, _country_panel, _military, _dashboard]:
		if c.visible:
			_left_shown = c
	ScreenLayout.slide_column(%MinisterPanel, open)
	# the column lies over the place the speaker stands: they step out of it
	# rather than show a sliver at its edge
	%FigureArt.visible = not open

## The person on the sheet's card in the left column, opened and put away by a
## click on their name.
func toggle_person_card() -> void:
	show_person_card(not _person_view)

func show_person_card(on: bool) -> void:
	_person_view = on and dossier.up
	if _person_view and _detail.has_content():
		_detail.show_card({})
	_refresh_left()

func person_card_open() -> bool:
	return %PersonCard.is_visible_in_tree()

func _on_name_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		toggle_person_card()

## The realm's card in the column, opened and closed by the top bar's Crown.
func toggle_realm_card() -> void:
	_realm_view = not _realm_view
	_refresh_left()

## The host in the left column (opened from a regiment's
## card, closed by its own ×; the regiments are always on the map).
func set_military_view(on: bool) -> void:
	_military_view = on
	if on:
		_military.refresh()
	_refresh_left()

## The map shown or put away (GameRoot): it loads the built world the first
## time it is shown, and shows the notice naming build_pack.sh without one.
func set_map3d_view(on: bool) -> void:
	if on:
		_map3d.activate()
		_map3d.set_manor_theme(_map3d_theme)
		_map3d.set_military(_map3d_military)
	else:
		_map3d.deactivate()

## The theme on the 3D ground ("", "manors" or "heights"; ECONOMY was folded
## into MANORS, 2026-09-19; HEIGHTS joined it the same day, spec
## 2026-09-19-map3d-heights) and the MILITARY counters (GameRoot); kept for a
## view made later.
func set_map3d_theme(theme_name: String, military := false) -> void:
	_map3d_theme = theme_name
	_map3d_military = military
	if _map3d != null:
		_map3d.set_manor_theme(theme_name)
		_map3d.set_military(military)

## Test seam: the 3D view, or null until the tab was first lit.
func map3d_view() -> Map3DView:
	return _map3d

## Columns, map, and whichever panel holds the right slot (ScreenLayout). The
## council column is narrower here than on the court (TALK_WIDTH): the talk
## itself lies on the sheet, so the map — and the sheet over it — gets the
## room back. The audience layer lies exactly over the map.
func _layout() -> void:
	if _leather:
		var top: float = %TopBar.bar_height() + 3.0
		ScreenLayout.apply(top, %MinisterPanel, %MapPanel, [%DialoguePanel], _right != "",
			ScreenLayout.TALK_WIDTH)
		ScreenLayout.place_handle(_handle, top)
	else:
		# where the scene puts them, the map's right edge
		# brought in while the council is open
		ScreenLayout.open_right(%MapPanel, _map_right, %DialoguePanel, council_gap, _right != "")
	# the audience window lies exactly over the map, wherever it is
	var map: Control = %MapPanel
	var layer: Control = %AudienceLayer
	layer.anchor_left = map.anchor_left
	layer.anchor_top = map.anchor_top
	layer.anchor_right = map.anchor_right
	layer.anchor_bottom = map.anchor_bottom
	layer.offset_left = map.offset_left
	layer.offset_top = map.offset_top
	layer.offset_right = map.offset_right
	layer.offset_bottom = map.offset_bottom

## The sheet's height for a beat of `kind`: an event's prose gets the taller
## sheet; everything else the one height, the same on every page.
func _fit_sheet(kind: String) -> void:
	%TalkSheet.custom_minimum_size = Vector2(0.0,
		event_sheet_height if kind == "event" else sheet_height)

## The sheet is laid down when the stage opens: it settles from a breath
## above its place as it comes into full view (no cut-in, no bounce).
func _lay_sheet() -> void:
	var sheet: Control = %TalkSheet
	sheet.modulate.a = 0.0
	sheet.pivot_offset = Vector2(sheet.size.x * 0.5, sheet.size.y)
	sheet.scale = Vector2(1.01, 1.01)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(sheet, "modulate:a", 1.0, SHEET_LAY_TIME)
	tw.tween_property(sheet, "scale", Vector2.ONE, SHEET_LAY_TIME)

func enter_council() -> void:
	_set_right("council")

func leave_council() -> void:
	if _right == "council":
		_set_right("")

func council_open() -> bool:
	return _right == "council"

func council_handle() -> Button:
	return _handle

## Ask on a card pre-fills the talk box and brings the council up so the
## player can send it.
func _fill_talk_box(text: String) -> void:
	_map3d.clear_selection()
	_set_right("council")
	_free_text.text = text
	_free_text.caret_column = text.length()
	_free_text.grab_focus()

## `report` is the TickReport the beats were built from - kept so the summary
## beat can compose its text at display time (see ConversationBeats.summary_text)
## rather than baking it in at build time, since a quick-reply/free-text order
## taken earlier in THIS conversation can change what "resolved this session"
## means by the time the player reaches the summary (FIX 2, post-Task-5 review).
func start(beats: Array, report: TickReport) -> void:
	_beats = beats
	_report = report
	_index = -1
	_history = []
	_said = 0
	_beat_start = 0
	# A council the game opens by itself (the reign's first, the summary
	# beats) hears its ministers as surely as one entered through the seal,
	# so the seal stops marking them as waiting.
	if session.kernel.state != null:
		var spoke: Array = []
		for b: Dictionary in beats:
			if String(b.get("kind", "")) == "minister":
				spoke.append(String(b.get("portrait_id", "")))
		if not spoke.is_empty():
			WaxSeal.hear(session, session.kernel.state.tick, spoke)
	_advance()

## Appends one line to the transcript and re-renders it, scrolled to the
## newest line. Every piece of dialogue routes through here. Speaker names
## render in per-speaker colors in the record (user ruling 2026-08-30); on the
## sheet, which is paper, in its rubric.
func _say(speaker: String, text: String) -> void:
	if text.strip_edges() == "":
		return
	var escaped := text.replace("[", "[lb]")
	var who := speaker_name(session.kernel.data, session.kernel.state, speaker)
	var line := "[i]%s[/i]" % escaped if speaker == "" else \
		"[color=#%s]%s:[/color] %s" % [speaker_color(speaker).to_html(false), who, escaped]
	var sheet := "[i]%s[/i]" % escaped if speaker == "" else \
		"[color=#%s]%s:[/color] %s" % [UiPalette.ink("rubric").to_html(false), who, escaped]
	_history.append({"speaker": speaker, "line": line, "sheet": sheet, "n": _said,
		"plain": escaped if speaker != "" else ""})
	_said += 1
	while _history.size() > HISTORY_CAP:
		_history.pop_front()
	_render_history()

## Renders the record and the window's speech. With people singled out, both
## show only the conversation between the player and them (user request)
## — other speakers, herald notes and narration step aside until
## the selection is cleared. The speech keeps to this beat's lines.
func _render_history() -> void:
	var allowed := {}
	if not _selected_ids.is_empty():
		# The Herald stays: he narrates the outcome of orders the player just
		# typed — hiding him would swallow the response to your own words
		# (the exact bug class fixed 2026-08-30).
		allowed = {"You": true, "herald": true, "Ledger": true}
		for id in _selected_ids:
			if session.kernel.state != null and session.kernel.state.characters.has(id):
				allowed[session.kernel.state.characters[id].display_name] = true
	var shown: Array = []
	var speech: Array = []
	# The record holds what has PASSED (second critique: it
	# repeated in full the line the window was showing): while the audience
	# window is up, this beat's lines are the window's, and they join the
	# record when the next beat takes the stage.
	var window_up: bool = %AudienceLayer.visible
	for e in _history:
		if not allowed.is_empty() and not allowed.has(e["speaker"]):
			continue
		if not (window_up and int(e["n"]) >= _beat_start):
			shown.append(e["line"])
		if int(e["n"]) >= _beat_start:
			# The sheet already names who speaks (its name line, or the
			# event's title): the speech does not say it again.
			var plain := String(e.get("plain", ""))
			speech.append(plain if plain != "" and String(e["speaker"]) == _sheet_speaker \
				else String(e.get("sheet", e["line"])))
	# An empty record says why, in the game's voice (the first beat is still
	# on the stage).
	_text_label.text = "\n".join(shown) if not shown.is_empty() else \
		"[i][color=#%s]%s[/color][/i]" % [UiPalette.TEXT_DIM.to_html(false), Words.say(session.kernel.data, session.kernel.state, "ui.talk.nothing_yet")]
	_speech_label.text = "\n\n".join(speech)
	_scroll.set_deferred("scroll_vertical", 1000000)
	# The record keeps growing and reads from its newest line. The audience
	# window does too — EXCEPT while an event or the opening narration is on
	# stage: that is ONE block of authored prose, and it is read from its
	# first word, not from its last. The scene arrives deferred through the
	# voicer, so this has to be decided here rather than at the end of
	# _render_beat, which has already run by the time the words land.
	var kind := String(current_beat().get("kind", ""))
	%SpeechScroll.set_deferred("scroll_vertical",
		0 if kind in ["event", "narration"] else 1000000)

## Deterministic per-speaker name color: fixed for You/Herald, hashed into a
## small palette for everyone else so each courtier keeps one color.
## Picked to read on the dark panel; the bright theme's
## were 2f8a3e c43c3c 6d42c8 2468c0 b86e0e 11806f b3367f.
const SPEAKER_PALETTE := [Color("7fcf6e"), Color("ec6f5e"), Color("a383ee"),
	Color("5aa2ec"), Color("e6a04a"), Color("4cc3b0"), Color("e07bb5")]

## The dossier's own words in the current language (GameRoot calls it when the
## language changes).
func reword() -> void:
	dossier.reword()

## The speakers that are codes, not a character's name.
const SPEAKER_CODES := ["herald", "council", "You", "Ledger"]

## A speaker's name: a character's as it stands, a code's in words
## (ui.speaker.<code in lower case>).
static func speaker_name(data: DataRepository, state: GameState, speaker: String) -> String:
	return Words.say(data, state, "ui.speaker." + speaker.to_lower()) if speaker in SPEAKER_CODES else speaker


static func speaker_color(speaker: String) -> Color:
	if speaker == "You":
		return UiPalette.GOLD
	if speaker == "herald" or speaker == "council":
		return UiPalette.TEXT_MUTED
	return SPEAKER_PALETTE[speaker.hash() % SPEAKER_PALETTE.size()]


func current_beat() -> Dictionary:
	return {} if _index < 0 or _index >= _beats.size() else _beats[_index]

func continue_button() -> Button:
	return _continue_btn

func reply_buttons() -> Array:
	# The beat's options and an event's choices are written on the sheet, each
	# a line with its cost under it; the MOVE list lives in the small centred
	# popup — one seam covers both.
	return _replies_box.find_children("*", "Button", true, false) + %PopupChoices.get_children()

## The record as drawn: what has passed, not this beat while the window shows it.
func dialogue_text() -> String:
	return _text_label.get_parsed_text()

## Everything said this council, the record and the window's beat together —
## what a test asks when it means "was it said", wherever it now stands.
func said_text() -> String:
	return _text_label.get_parsed_text() + "\n" + _speech_label.get_parsed_text()

## Events and the opening narration lie on the same sheet as a person's talk.
func event_popup() -> Control:
	return %TalkSheet

func audience_window() -> PanelContainer:
	return %TalkSheet

## The cost line written under the option `btn` ("" when it has none).
func option_cost(btn: Button) -> String:
	var under := btn.get_parent().get_node_or_null("Cost") as Label
	return under.text if under != null else ""

## The name line as the sheet writes it ("" when it names nobody).
func sheet_name() -> String:
	return (%NameInitial.text + %NameRest.text) if %NameRow.visible else ""

func speech_scroll() -> ScrollContainer:
	return %SpeechScroll

## This beat's words, as the audience window shows them.
func speech_text() -> String:
	return _speech_label.get_parsed_text()

## --- Location panel (the council column, upper container) --------------
## Where the player stands, who is present (click a face to seek them out),
## and MOVE — free movement within the region (LocationSystem).

## Who the player is addressing (user request 2026-08-31). Empty means the
## whole room: speaking with nobody selected addresses everyone present.
## Clicking a portrait toggles membership; the window follows the most
## recent click. Cleared on a move, since a selection cannot outlive being
## in the same place as the people in it.
var _selected_ids: Array = []

## Tracks where the panel last rendered, so a location change can clear the
## address list wherever the move came from — the move popup, an event, or a
## script. Clearing only in the popup handler would leave stale targets on
## every other path.
var _last_location := ""

func _refresh_location() -> void:
	if session.kernel.state == null:
		return
	if session.kernel.state.current_location != _last_location:
		_last_location = session.kernel.state.current_location
		_selected_ids.clear()
		# The cleared selection widens the transcript back to the whole room
		# and restores the beat's reply options.
		_render_history()
		_update_reply_relevance()
	_refresh_heading()
	# Same rename-then-free dance as _show_speaker: replacements arrive this
	# frame while the outgoing nodes are still pending delete, and a name
	# collision would permanently auto-rename the new nodes.
	for child in %LocationSlot.get_children():
		child.name = "OutgoingLocation"
		child.queue_free()
	%LocationSlot.add_child(LocationView.instantiate_for(session.kernel.state.current_location))
	for child in %OccupantsRow.get_children():
		child.name = "OutgoingOccupant" + str(child.get_index())
		child.queue_free()
	for id in LocationSystem.occupants(session.kernel.data, session.kernel.state, session.kernel.state.current_location):
		var btn := Button.new()
		btn.name = "Occupant_" + String(id)
		# 40px keeps a full council on ONE row of the right column 
		# (ruling 2026-09-10).
		btn.custom_minimum_size = Vector2(40, 40)
		btn.focus_mode = Control.FOCUS_NONE
		btn.tooltip_text = session.kernel.state.characters[id].display_name
		btn.toggle_mode = true
		btn.button_pressed = String(id) in _selected_ids
		btn.add_theme_stylebox_override("pressed",
			UiPalette.chip_style(UiPalette.CHIP_PRESSED, UiPalette.GOLD))
		btn.pressed.connect(_toggle_target.bind(String(id)))
		var chip := CharacterPortrait.instantiate_for(id, false)
		chip.scale = Vector2(0.38, 0.38)
		chip.position = Vector2(1, 1)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(chip)
		%OccupantsRow.add_child(btn)
	_refresh_target_hint()

## The sheet's name line: the person who speaks, their name's first letter
## in rubric, seat and house after it and their opinion of the crown in one ink
## line (its reasons on hover); an event's own title, its presenter's name and
## seat after it; the council or the herald by name; nothing for the
## narration.
func _refresh_heading() -> void:
	var b := current_beat()
	var kind := String(b.get("kind", ""))
	var data := session.kernel.data
	var state := session.kernel.state
	var heading := ""
	var seat := ""
	var who := _sheet_person()
	match kind:
		"event":
			# The title is the story document's own heading (StorySource),
			# not a template key: templates.csv deliberately carries no
			# event_<id> row — a scene and its title must not be able to
			# drift from the document the game reads them out of.
			heading = Words.story_title(data, String(b["event"]["event_id"]))
			if heading == "":
				heading = TemplateVoicer.line_for(data, String(b["event"]["title_key"]), [], state.tick)
			if who != null:
				seat = _seat_and_house(who, true)
			who = null
		"narration":
			heading = ""
		_:
			heading = who.display_name if who != null else speaker_name(data, state, String(b.get("speaker", "")))
			if who != null:
				seat = _seat_and_house(who, false)
	%NameRow.visible = heading != ""
	%NameInitial.text = heading.left(1)
	%NameRest.text = heading.substr(1)
	%NameLine.mouse_filter = Control.MOUSE_FILTER_STOP if who != null else Control.MOUSE_FILTER_IGNORE
	%NameSeat.text = seat
	%NameSeat.visible = seat != ""
	_refresh_opinion_line(who)

## One ink line for the person's opinion of the crown, its value and its word,
## in rubric when it runs cold; its reasons on hover (readable causality,
## invariant 4). Empty when nobody stands at the sheet.
func _refresh_opinion_line(who: Character) -> void:
	var line: Label = %OpinionLine
	if who == null:
		line.text = ""
		line.tooltip_text = ""
		return
	var data := session.kernel.data
	var state := session.kernel.state
	var band := opinion_band(data, who.opinion)
	line.text = Words.say(data, state, "ui.talk.opinion_line", {"opinion_signed": who.opinion,
		"word": Words.say(data, state, "ui.talk.opinion_word." + band)})
	line.theme_type_variation = &"TalkOpinionLow" if band in ["cold", "hostile"] else &"TalkOpinion"
	var reasons := CharacterPortrait.opinion_summary(who, data, state)
	line.tooltip_text = Words.say(data, state, "ui.talk.opinion", {"opinion_signed": who.opinion}) + \
		(reasons if reasons != "" else "\n" + Words.say(data, state, "ui.talk.opinion_still"))

## The person the sheet stands up: for an event its presenter; otherwise the
## one the player singled out, else the beat's speaker; null for the round
## table, the herald and the narration.
func _sheet_person() -> Character:
	var state := session.kernel.state
	if state == null:
		return null
	var b := current_beat()
	var kind := String(b.get("kind", ""))
	var id := ""
	match kind:
		"narration", "":
			return null
		"event":
			id = ConversationBeats.event_presenter(state, session.kernel.data)
		_:
			id = focused_id()
			if id == "":
				id = String(b.get("portrait_id", ""))
	return state.characters.get(id) as Character

## "Chancellor · House Reeve": the seat they hold and their house.
## `name_first` puts their own name before the seat instead of the house (an
## event's presenter, under the event's title).
func _seat_and_house(c: Character, name_first: bool) -> String:
	var data := session.kernel.data
	var parts: Array = []
	if name_first:
		parts.append(c.display_name)
	if data.seats.has(c.seat):
		parts.append(Words.data_line(data, data.seats[c.seat], "label"))
	if c.family_name != "" and not name_first:
		parts.append(Words.say(data, session.kernel.state, "card.house", {"house": c.family_name}))
	return " · ".join(parts)

## The opinion bands the sheet names, coldest first (ui.talk.opinion_word.<band>).
const OPINION_BANDS := ["hostile", "cold", "civil", "warm", "devoted"]

## The word for an opinion on the sheet: one of OPINION_BANDS, by the bands
## in data/screens/ui/balance.csv (ui_opinion_*).
static func opinion_band(data: DataRepository, opinion: int) -> String:
	if opinion <= int(data.bal("ui_opinion_hostile_max")):
		return "hostile"
	if opinion <= int(data.bal("ui_opinion_cold_max")):
		return "cold"
	if opinion >= int(data.bal("ui_opinion_devoted_min")):
		return "devoted"
	if opinion >= int(data.bal("ui_opinion_warm_min")):
		return "warm"
	return "civil"

## The event's own illustration, a painting laid above the sheet beside its
## presenter (chapter 0): assets/2D/events/illustrations/<event_id>.png,
## installed from the art library's V- chapter by install_map_art.py events. An
## event with no art installed simply has none — the sheet is complete without
## it, so a fresh checkout is never broken by a missing render.
const EVENT_ART_DIR := "res://assets/2D/events/illustrations/"

func _show_narration_busts(b: Dictionary) -> void:
	var on := String(b.get("kind", "")) == "narration" and b.has("side")
	for pair: Array in [[narration_left, narration_left_frame, "left", "left_id"],
			[narration_right, narration_right_frame, "right", "right_id"]]:
		var box := pair[0] as Control
		var frame := pair[1] as Control
		if frame != null:
			frame.visible = on
		if box == null:
			continue
		box.visible = on
		if on:
			SpeakerDossier.fill_figure(box, String(b[pair[3]]))
			box.modulate = Color.WHITE if String(b["side"]) == pair[2] else narration_dim

func _show_event_art(b: Dictionary) -> void:
	var art: Texture2D = null
	if String(b.get("kind", "")) == "event":
		var path := EVENT_ART_DIR + String(b["event"].get("event_id", "")) + ".png"
		if ResourceLoader.exists(path):
			art = load(path) as Texture2D
	%EventArt.texture = art
	%EventPainting.visible = art != null

## Who stands at the sheet (_sheet_person's id as the beat opened, "" for
## nobody), the pose the beat gives them (TalkPose) and the pose whose
## picture is drawn (that pose, or where its fallback led).
var _figure_id := ""
var _figure_pose := ""
var _figure_drawn := ""

## The person standing over the sheet's left end (_sheet_person), head to
## waist, speaking as their beat opens (TalkPose.opening); nobody for the
## round table, the herald and the narration.
func _show_figure() -> void:
	var who := _sheet_person()
	_figure_id = who.id if who != null else ""
	_figure_pose = ""
	_figure_drawn = ""
	SpeakerDossier.fill_figure(%FigureArt, "")
	var shown := who != null and pose_figure(TalkPose.opening(session.kernel.data, who), false)
	%Figure.visible = shown

## Stands the person at the sheet in `pose` (TalkPose): its picture, or the one
## its fallback leads to, cross-fades in over ui_talk_pose_fade_s while both
## pictures move to the new pose's place (a bow sinks, a lean comes in) when
## `fade`, else cuts in. False when they have no picture to stand in.
func pose_figure(pose: String, fade := true) -> bool:
	var data := session.kernel.data
	var pic := TalkPose.picture(data, _figure_id, pose)
	_figure_pose = pose
	var tex := pic["texture"] as Texture2D
	if tex == null:
		return false
	var drawn := String(pic["pose"])
	if drawn == _figure_drawn:
		return true
	var box: Control = %FigureArt
	var outgoing := box.get_children()
	for child in outgoing:
		child.name = "OutgoingPortrait"
	var art := SpeakerDossier.figure_rect(tex)
	var to := TalkPose.shift(data, drawn)
	var from := TalkPose.shift(data, _figure_drawn) if _figure_drawn != "" else to
	_figure_drawn = drawn
	var secs := data.bal("ui_talk_pose_fade_s")
	if not fade or outgoing.is_empty() or secs <= 0.0:
		for child in outgoing:
			child.queue_free()
		_place_figure(to, art)
		box.add_child(art)
		return true
	_place_figure(from, art)
	art.modulate.a = 0.0
	box.add_child(art)
	# Each picture runs its own tween, so a picture freed mid-fade (a new pose,
	# a new speaker) takes its tween with it.
	_fade_figure(art, from, to, 1.0, secs)
	for child: Control in outgoing:
		_fade_figure(child, from, to, 0.0, secs).tween_callback(child.queue_free)
	return true

## Fades one figure picture to `alpha` while it moves `from` one pose's shift
## `to` the next; the tween is the picture's own.
func _fade_figure(art: Control, from: Vector2, to: Vector2, alpha: float, secs: float) -> Tween:
	var tw := art.create_tween()
	tw.set_parallel().tween_property(art, "modulate:a", alpha, secs)
	tw.tween_method(_place_figure.bind(art), from, to, secs)
	return tw.chain()

## Sets a figure picture `by` its pose's shift off its box (design px).
func _place_figure(by: Vector2, art: Control) -> void:
	if not is_instance_valid(art):
		return
	art.offset_left = by.x
	art.offset_right = by.x
	art.offset_top = by.y
	art.offset_bottom = by.y

## The pose the beat gives the person at the sheet, and the pose drawn.
func figure_pose() -> String:
	return _figure_pose

func figure_drawn_pose() -> String:
	return _figure_drawn

## How long the person at the sheet has their opinion log, taken before the
## player answers so the answer's own changes can be read off it after.
func _opinion_mark() -> int:
	var who := session.kernel.state.characters.get(_figure_id) as Character
	return who.opinion_log.size() if who != null else 0

## The person at the sheet answers the player's answer with their face first
## (TalkPose.after: the choice's `authored` pose, else the change of
## opinion it applied since `since`); returns once the cross-fade is done, so
## the caller's ledger line follows the face. Returns at once when the drawn
## picture does not change.
func _react(since: int, authored := "") -> void:
	var who := session.kernel.state.characters.get(_figure_id) as Character
	if who == null or not %Figure.visible:
		return
	var was := _figure_drawn
	pose_figure(TalkPose.after(session.kernel.data, who, since, authored))
	if _figure_drawn != was:
		await get_tree().create_timer(session.kernel.data.bal("ui_talk_pose_fade_s")).timeout

## Adds or removes someone from the address list. Selecting nobody means the
## whole room, so deselecting the last target quietly returns to addressing
## everyone. The window follows the click so you still see who you are
## dealing with.
## An audience with `id` (a click on a councillor's
## miniature by the seal): the player goes to where they are, if it is in
## reach, and the window turns to them alone (`address` false: the player only
## goes to them — an event they bring speaks to the whole room, and a narrowed
## transcript would hide its scene). False when they cannot be met.
func seek(id: String, address := true) -> bool:
	if session.kernel.state == null or not session.kernel.state.characters.has(id):
		return false
	# an event or the opening narration holds the stage until it is answered
	if String(current_beat().get("kind", "")) in ["event", "narration"]:
		return false
	if not id in LocationSystem.occupants(session.kernel.data, session.kernel.state, session.kernel.state.current_location):
		var to := ""
		for code: String in LocationSystem.reachable(session.kernel.data, session.kernel.state):
			if id in LocationSystem.occupants(session.kernel.data, session.kernel.state, code):
				to = code
				break
		if to == "" or not await session.ask(&"move_to", [to]):
			return false
	_refresh_location()
	if address:
		_selected_ids.clear()
		_toggle_target(id)
		_refresh_location()
	return true

func _toggle_target(id: String) -> void:
	if id in _selected_ids:
		_selected_ids.erase(id)
	else:
		_selected_ids.append(id)
	if not _selected_ids.is_empty():
		var focus := String(_selected_ids[_selected_ids.size() - 1])
		var c: Character = session.kernel.state.characters[focus]
		dossier.show_speaker({"portrait_id": focus, "speaker": c.display_name})
		_sheet_speaker = c.display_name
	else:
		var b := current_beat()
		if not b.is_empty():
			dossier.show_speaker(b)
			_sheet_speaker = String(b.get("speaker", ""))
	# the sheet turns to who was picked out (an event keeps its presenter)
	if String(current_beat().get("kind", "")) not in ["event", "narration"]:
		_show_figure()
		_refresh_heading()
	_refresh_left()
	_refresh_target_hint()
	_render_history()
	_update_reply_relevance()

## The beat's default reply options belong to the minister who raised them:
## once the player singles out people that do NOT include that minister, the
## options step aside (user request 2026-08-31 — no "Raise the levies" while
## talking to someone else about something else). An empty selection means
## the whole room, minister included, so the options stand.
func _update_reply_relevance() -> void:
	var b := current_beat()
	if String(b.get("kind", "")) != "minister":
		return
	_replies_box.visible = _selected_ids.is_empty() \
		or String(b.get("portrait_id", "")) in _selected_ids

func _on_continue() -> void:
	_advance()

## Everyone the next typed line reaches: the explicit selection, or the whole
## room when nothing is selected. Filtered against who is actually here, so a
## stale id can never be addressed.
func audience() -> Array:
	if session.kernel.state == null:
		return []
	var present := LocationSystem.occupants(
		session.kernel.data, session.kernel.state, session.kernel.state.current_location)
	if _selected_ids.is_empty():
		return present
	var out: Array = []
	for id in _selected_ids:
		if id in present:
			out.append(String(id))
	return out

func selected_ids() -> Array:
	return _selected_ids.duplicate()

## The input box states who it will reach, so the player is never guessing.
func _refresh_target_hint() -> void:
	var who := audience()
	if _selected_ids.is_empty():
		_free_text.placeholder_text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.to_everyone")
	elif who.size() == 1:
		_free_text.placeholder_text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.to_one", {"name":
			session.kernel.state.characters[who[0]].display_name})
	else:
		_free_text.placeholder_text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.to_many", {"n": who.size()})

func _open_move_popup() -> void:
	%EventPopup.visible = true
	%PopupTitle.visible = true
	%PopupTitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.move_title") + Words.data_line(session.kernel.data, session.kernel.data.regions.get(
		LocationSystem.region_of(session.kernel.data, session.kernel.state.current_location), {}), "label")
	%PopupText.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.move_free")
	for child in %PopupChoices.get_children():
		child.queue_free()
	for code in LocationSystem.reachable(session.kernel.data, session.kernel.state):
		var row := LocationSystem.location(session.kernel.data, code)
		var here: bool = String(code) == session.kernel.state.current_location
		var btn := Button.new()
		btn.name = "Move_" + String(code)
		btn.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.place", {"name": Words.data_line(session.kernel.data, row, "label"),
			"count": LocationSystem.occupants(session.kernel.data, session.kernel.state, code).size()}) + (Words.say(session.kernel.data, session.kernel.state, "ui.talk.you_are_here") if here else "")
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.disabled = here
		btn.pressed.connect(func() -> void:
			# The address list is cleared by _refresh_location on the location
			# change itself, so every route into move_to is covered.
			session.send(&"move_to", [String(code)])
			%EventPopup.visible = false
			_say("", Words.say(session.kernel.data, session.kernel.state, "ui.talk.make_your_way", {"name": Words.data_line(session.kernel.data, row, "label")})))
		%PopupChoices.add_child(btn)
	var cancel := Button.new()
	cancel.name = "MoveCancel"
	cancel.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.stay")
	UiPalette.command_button(cancel)
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(func() -> void: %EventPopup.visible = false)
	%PopupChoices.add_child(cancel)

## Test seam: who the dossier is focused on, or "" when it follows the beat.
func focused_id() -> String:
	return String(_selected_ids[_selected_ids.size() - 1]) \
		if not _selected_ids.is_empty() else ""

## True when the beat's speaker stands where the player stands. Non-character
## speakers (the round table, the herald) are location-free.
func _speaker_present(portrait_id: String) -> bool:
	if session.kernel.state == null or not session.kernel.state.characters.has(portrait_id):
		return true
	return portrait_id in LocationSystem.occupants(
		session.kernel.data, session.kernel.state, session.kernel.state.current_location)

func free_text_field() -> LineEdit:
	return _free_text

func dialogue_panel() -> PanelContainer:
	return _panel

func dialogue_scroll() -> ScrollContainer:
	return _scroll

func top_bar() -> TopBar:
	return %TopBar

func minister_panel() -> PanelContainer:
	return %MinisterPanel

## The left column (the FACTS column, invariant 10): the WAR ROOM widens over it.
func left_column() -> PanelContainer:
	return %MinisterPanel

func map_panel() -> PanelContainer:
	return %MapPanel

## One row per council skill, mock-style: muted name, a bar in that skill's
## own color (UiPalette.skill_color), the value. Built once; values set
## per speaker in _show_speaker.


func _advance() -> void:
	_index += 1
	if _index >= _beats.size():
		finished.emit()
		return
	var b := current_beat()
	# Location gating (user ruling 2026-08-30): a minister who is not where
	# the player stands cannot hold this conversation — their beat is skipped
	# with a note (their advice still waits in the court's side panel).
	# Events and narration always show.
	if String(b["kind"]) == "minister" and not _speaker_present(String(b["portrait_id"])):
		_say("", Words.say(session.kernel.data, session.kernel.state, "ui.talk.elsewhere", {"name":
			String(b["speaker"])}))
		_advance()
		return
	# A new beat opens a new exchange on the sheet; the record keeps the old.
	_beat_start = _said
	_sheet_speaker = String(b["speaker"])
	_render_history()
	dossier.show_speaker(b)
	_continue_btn.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.wave_on")
	# Deviation from the brief (pre-approved): the brief's literal `child.free()`
	# here frees while iterating the container's own get_children() snapshot -
	# a crash hazard idiom. queue_free() defers the actual removal to end of
	# frame; the fresh reply buttons added just below this block coexist with
	# the outgoing (pending-delete) ones for at most one frame, which is fine
	# since every test awaits frames before asserting on reply_buttons().
	for child in _replies_box.get_children():
		child.queue_free()
	for child in %PopupChoices.get_children():
		child.queue_free()
	%EventPopup.visible = false
	var kind := String(b["kind"])
	_fit_sheet(kind)
	if not %AudienceLayer.visible:
		%AudienceLayer.visible = true
		_lay_sheet()
	_resolved_event = false
	_replies_box.visible = true
	# The narration has nobody standing at the sheet; a person or an event's
	# presenter does.
	_show_figure()
	_show_narration_busts(b)
	_refresh_heading()
	_refresh_left()
	# The move popup is no place to be while an event or narration is on stage
	# (resolve or continue first).
	%MoveButton.disabled = kind in ["event", "narration"]
	_show_event_art(b)
	match kind:
		"event":
			_continue_btn.visible = false
			# The authored scene (RANDOM_EVENTS.md, never the model) arrives
			# through the voicer; the choices are the window's options.
			session.voice_event_scene(b["event"], func(res: Dictionary):
				# F2 (final-review fix wave): choice buttons render immediately
				# while this call is in flight. With real latency the player can
				# resolve the event (via button or free text) before this
				# callback returns; without this guard the late scene-setting
				# narration would land after the outcome line already shown.
				if _resolved_event:
					return
				_say(String(b["speaker"]), String(res["text"])))
			for ch in b["event"]["choices"]:
				_add_reply(Words.text(session.kernel.data, session.kernel.state, ch["label"]),
					_on_event_choice.bind(String(ch["choice_id"])))
		"narration":
			# The nameless opening narration (game background): no speaker, no
			# title, one continue option.
			_continue_btn.visible = false
			_say("", String(b["text"]))
			# one page a topic, a Continue turns it; the last one begins the reign
			var last := int(b.get("page", 1)) >= int(b.get("pages", 1))
			_add_reply(Words.say(session.kernel.data, session.kernel.state, "ui.talk.ready") if last else Words.say(session.kernel.data, session.kernel.state, "ui.talk.continue"), _advance)
		"minister":
			_continue_btn.visible = true
			_say(String(b["speaker"]), String(b["text"]))
			for sug in b["suggestions"]:
				var label := TemplateVoicer.line_for(session.kernel.data,
					"reply_" + String(sug["pitch_key"]), [], session.kernel.state.tick)
				_add_reply(label, _on_quick_reply.bind(sug), _option_cost(sug),
					_costs_their_goodwill(sug))
		"summary":
			_continue_btn.visible = true
			_say(String(b["speaker"]),
				ConversationBeats.summary_text(_report, session.kernel.state, session.kernel.data))
	_reveal_replies_staggered()
	# A selection surviving from the previous beat still gates whose reply
	# options may show (user request 2026-08-31).
	_update_reply_relevance()
	# F1 (final-review fix wave): event beats must accept free text too - it's
	# the only path back to EVENT_CHOICE via typed orders (session.submit_free_text's
	# EVENT_CHOICE branch was otherwise unreachable).
	# User request 2026-08-31 ("the prompt input box disappeared"): the box
	# stays available on EVERY beat where people can be spoken to — minister,
	# event and summary alike. Only the opening narration, which has its own
	# continue option and no one to talk to, hides it.
	%TalkRow.visible = kind != "narration"
	# The transcript keeps growing; a fresh beat reads from its newest line.
	_scroll.set_deferred("scroll_vertical", 1000000)

## What an option costs and trades, written under it on the sheet so it is
## read before it is taken. The trade-off is the pitch's own words; the gold
## is OrderCosts' price for the action, or for a decree LawSystem.preview's
## whole charge (the order, the law's own gold and one fee a courier).
func _option_cost(sug: Dictionary) -> String:
	var lines: Array = []
	var tradeoff := Words.text(session.kernel.data, session.kernel.state, sug.get("tradeoff", ""))
	if tradeoff != "":
		lines.append(tradeoff)
	var request = sug.get("request")
	if request != null:
		var gold := OrderCosts.gold_of(session.kernel.data, String(request.action_code))
		if String(request.action_code) == LawSystem.ACTION:
			var pv := LawSystem.preview(session.kernel.data, session.kernel.state, str(request.params.get("law", "")),
				str(request.params.get("value", "")))
			gold = float(int(pv["gold"]) + int(pv["fee"]))
		if gold > 0.0:
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.talk.costs", {"gold": int(gold)}))
	return " · ".join(lines)

## Whether the option's cost row takes the opinion of the one who proposes it
## (their seat's opinion op): that cost line is written in rubric.
func _costs_their_goodwill(sug: Dictionary) -> bool:
	var request = sug.get("request")
	return request != null and String(sug.get("seat", "")) in \
		OrderCosts.opinion_seats_of(session.kernel.data, String(request.action_code))

## An option written on the sheet: a ¶ in rubric, the words in ink, and its
## cost in a small line under it when it has one, in rubric when `rubric`
## (it costs the speaker's goodwill). The look is the sheet's theme
## (TalkOption, TalkMark, TalkCost, TalkCostRubric in paper_theme.tres). The option
## starts hidden; _reveal_replies_staggered surfaces them one by one, and the
## cost line shows with its option.
func _add_reply(label: String, handler: Callable, cost: String = "", rubric := false) -> void:
	var line := VBoxContainer.new()
	line.name = "Option%d" % _replies_box.get_child_count()
	line.add_theme_constant_override("separation", 0)
	var btn := Button.new()
	btn.name = "Pick"
	btn.text = label
	btn.theme_type_variation = &"TalkOption"
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.focus_mode = Control.FOCUS_NONE
	btn.visible = false
	btn.pressed.connect(handler)
	line.add_child(btn)
	var mark := Label.new()
	mark.name = "Mark"
	mark.text = "¶"
	mark.theme_type_variation = &"TalkMark"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.position = Vector2(2.0, 2.0)
	btn.add_child(mark)
	if cost != "":
		var under := Label.new()
		under.name = "Cost"
		under.text = cost
		under.theme_type_variation = &"TalkCostRubric" if rubric else &"TalkCost"
		under.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		under.visible = false
		line.add_child(under)
		btn.visibility_changed.connect(func() -> void: under.visible = btn.visible)
	_replies_box.add_child(line)

## Replies surface in sequence (REPLY_REVEAL_STEP apart), not all at once.
## Buttons stay clickable-by-signal for tests even while hidden; a freed
## button (beat advanced early) is skipped safely.
func _reveal_replies_staggered() -> void:
	var i := 0
	for btn in reply_buttons():
		if not btn.visible:
			# weakref: a freed button (beat advanced early) must not leave a
			# dangling lambda capture behind the pending timer.
			var ref: WeakRef = weakref(btn)
			get_tree().create_timer(REPLY_REVEAL_STEP * i).timeout.connect(
				func() -> void:
					var b: Button = ref.get_ref()
					if b != null:
						b.visible = true)
			i += 1



func _on_quick_reply(sug: Dictionary) -> void:
	var since := _opinion_mark()
	var result: Dictionary = await session.ask(&"try_execute", [sug["request"]])
	if not result["ok"]:
		_say("herald", Words.text(session.kernel.data, session.kernel.state, result["error"]))
		return
	for child in _replies_box.get_children():
		child.queue_free()
	await _react(since)
	_say("herald", TemplateVoicer.line_for(session.kernel.data,
		"outcome_" + String(sug["request"].action_code), [], session.kernel.state.tick) \
		+ _promise_kept_suffix(result["outcome"]["effects"]))

## Post-Task-5 review "also": a kept promise rides along as a pseudo-effect
## on the outcome (metric == "promise" - see ActionSystem.execute's promise
## loop), with no template lookup of its own; its reason string IS the line
## ("a promise kept: <label>"), so it's appended verbatim rather than routed
## through TemplateVoicer.line_for like the rest of this file's speech.
func _promise_kept_suffix(effects: Array) -> String:
	var suffix := ""
	for e in effects:
		if String(e.get("metric", "")) == "promise":
			suffix += " " + Words.text(session.kernel.data, session.kernel.state, e["reason"])
	return suffix

func _on_event_choice(choice_id: String) -> void:
	var since := _opinion_mark()
	var out: Dictionary = await session.ask(&"apply_event_choice", [choice_id])
	if out.is_empty():
		return
	_resolve_event(String(out["event_id"]), String(out["choice_id"]), String(out["pose"]), since)

## Shared by the choice-button path (_on_event_choice) and the free-text path
## (_on_free_text, F1 final-review fix wave) so both resolve an event
## identically: clear the choice buttons, mark resolved (also guards the
## in-flight voice callback - see F2 above), re-enable Continue, and speak
## the same per-choice outcome line, after the presenter's face has answered
## (the choice's `authored` pose, else the change of opinion since
## `since`: _react).
func _resolve_event(event_id: String, choice_id: String, authored: String, since: int) -> void:
	for child in _replies_box.get_children():
		child.queue_free()
	for child in %PopupChoices.get_children():
		child.queue_free()
	_resolved_event = true
	_continue_btn.visible = true
	# The box stays after resolution (user request 2026-08-31): the player
	# can keep talking to the room before waving the council on.
	%EventPopup.visible = false
	%MoveButton.disabled = false
	# A war beat the answer opened is the same council's next matter.
	var next: Dictionary = session.kernel.state.pending_event
	if not next.is_empty():
		_beats.insert(_index + 1, {"kind": "event", "portrait_id": "round_table",
			"speaker": "council", "event": next.duplicate(true)})
	await _react(since, authored)
	_say("herald", TemplateVoicer.line_for(session.kernel.data,
		"event_%s_%s" % [event_id, choice_id], [], session.kernel.state.tick))

func _on_free_text(text: String) -> void:
	if text.strip_edges() == "":
		return
	_free_text.editable = false
	# The current beat's minister is who the player is facing — conversational
	# text ("who are you") is answered by them unless the parse says the
	# player addressed someone else (see CourtSpeech.speaker_for).
	var facing := ""
	var beat := current_beat()
	if String(beat.get("kind", "")) == "minister":
		facing = String(beat.get("portrait_id", ""))
	# An explicit selection overrides the beat's speaker: typed words go to
	# whoever the player picked out of the room.
	var addressed := audience()
	if not _selected_ids.is_empty() and not addressed.is_empty():
		facing = String(addressed[0])
	_say("You", text)
	# Stale-callback bookkeeping: only text aimed at a then-UNRESOLVED event
	# can go stale (a button click resolving it while the parse flies).
	var aimed_at_open_event := String(beat.get("kind", "")) == "event" \
		and not _resolved_event
	var since := _opinion_mark()
	session.submit_free_text(text, func(res: Dictionary):
		_free_text.editable = true
		_free_text.clear()
		# Swallow ONLY the genuinely stale case above. The old blanket
		# `if _resolved_event: return` also ate every conversational reply
		# typed AFTER an event was resolved on this beat (user bug
		# greeted Malvern, reply never shown) — chat after
		# resolution must display normally.
		if aimed_at_open_event and _resolved_event:
			return
		if not res["ok"]:
			_say("herald", Words.say(session.kernel.data, session.kernel.state, "ui.talk.not_followed", {"why": CourtWords.error_of(res)}))
			return
		# F1: a free-text reply that parses to EVENT_CHOICE and actually
		# resolves the pending event must resolve it exactly as the button
		# path does (session.submit_free_text already ran apply_event_choice -
		# see game.gd's EVENT_CHOICE branch). A parse that rejects (no such
		# choice awaits) or resolves to a normal action instead falls through
		# to the existing spoken-outcome loop below, leaving the event
		# pending and the free-text box visible.
		for outcome in res["executed"]:
			if String(outcome["action_code"]) == "EVENT_CHOICE":
				_resolve_event(String(outcome["event_id"]), String(outcome["choice_id"]),
					String(outcome["pose"]), since)
				return
		var spoken := ""
		for outcome in res["executed"]:
			# The in-character reply IS the consult's voice — skip its
			# canned "leans in and speaks freely" outcome template.
			if res.has("reply") and String(outcome["action_code"]) == "COUNCIL_CONSULT":
				continue
			spoken += TemplateVoicer.line_for(session.kernel.data,
				"outcome_" + String(outcome["action_code"]), [], session.kernel.state.tick)
			spoken += _promise_kept_suffix(outcome["effects"]) + " "
		# The face answers first: the kernel's changes of opinion, else the
		# words' tone (TalkPose.after).
		await _react(since)
		if spoken != "":
			_say("herald", spoken)
		# Conversational text ("who are you", "how is my army?") gets the
		# role's in-character LLM reply (converse ride-along), spoken under
		# their own name in the transcript.
		if res.has("reply"):
			var said := CourtWords.reply(session.kernel.data, session.kernel.state, res["reply"])
			_say(String(said["speaker"]), String(said["text"]))
		# The ledger lines beneath the narrative (spec 2026-09-09 §4.2).
		var ledger: Array = res.get("ledger", [])
		for line in ledger:
			_say("Ledger", Words.text(session.kernel.data, session.kernel.state, line))
		if not res.has("reply") and spoken == "" and ledger.is_empty():
			_say("herald", Words.say(session.kernel.data, session.kernel.state, "ui.talk.so_noted"))
	, facing, addressed)

## Test seam.
func country_panel() -> CountryPanel:
	return _country_panel

func detail_panel() -> MapDetailPanel:
	return _detail

func dashboard() -> RealmDashboard:
	return _dashboard

func military_panel() -> MilitaryPanel:
	return _military


