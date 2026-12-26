class_name ConversationScene
extends ReignScreen
## VN stage. Layout (ScreenLayout): the LEFT column is FACTS — the realm dashboard, the hovered country, the host,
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


signal finished
## A councillor's miniature by the seal was clicked: the shell gives them an
## audience (GameShell.audience_with).
signal audience_requested(id: String)

## The answer just given sends the player to a manor on the map (an event's
## `show_manor` op): emitted right after `finished`.
signal manor_requested(cell: int)

var _beats: Array[ConversationBeats.Beat] = []
var _index := -1
## The opening narration's two busts: Lord Malvern's over the
## sheet's left end, the player's over its right. Each is a holder the editor
## places in the scene (shown only while the narration is up) holding a box
## Control that SpeakerDossier.fill_figure lays the figure into; unset, the
## pages still read, just without the busts. The text is the narrator's, not a speaker's, so BOTH
## are lit; `narration_dim` is the tint of the side that is not speaking and
## is white by default (an editor choice, never a colour in code).
@export var narration_left_frame: Control
@export var narration_right_frame: Control
@export var narration_left: Control
@export var narration_right: Control
@export var narration_dim: Color = Color(1, 1, 1)
## Running transcript of the conversation, newest last — each entry
## {"speaker": name, "line": bbcode, "n": serial}. The right column's record
## shows the whole exchange, not just the latest line;
## when the player has singled people out, only lines between
## them and the player are shown. Reset per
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
## Whether a minister has explained an order on the page that is up (__explain).
var __explained := false
var _text_label: RichTextLabel
var _speech_label: RichTextLabel
var _replies_box: VBoxContainer
var _free_text: LineEdit
## The hovered country's card, overlaying the minister column.
var _country_panel: CountryPanel
## The clicked map element's fact card, in the left column (MapDetailPanel).
var _detail: MapDetailPanel
## The realm's card in the left column, up while the Crown asks for it.
var _dashboard: RealmDashboard
## Whether the Crown has asked for the realm's card (session.realm_card_requested).
var _realm_view := false
## What the left column showed last, kept on it while it slides out.
var _left_shown: Control
var _continue_btn: Button
var _panel: PanelContainer
var _scroll: ScrollContainer
var _resolved_event := false     ## whether the event or the debate on the stage has had its answer
## The council debates' part of the stage.
var _debate := TalkDebate.new(self)
var _speech_to_newest := false  ## the sheet keeps to its newest line (_render_history), not to a scene's first word
## The manor the answer just given sends the player to (manor_requested), -1 for none.
var _manor_to_show := -1
## The person on the sheet: the left column's card (plate, skills and the
## BIO / SKILLS / TIES pages).
var dossier: SpeakerDossier
## Whether the player opened that card (a click on the name on the sheet).
var _person_view := false

## Seconds between reply buttons appearing (orders
## and suggestions surface in sequence, not all at once).
const REPLY_REVEAL_STEP := 0.3
## How tall the talk box stands, design px: a minister's beat and the narration
## (one height, so it never jumps between pages), and the most an event's may
## grow to with its longer prose, which scrolls from there on. How wide it lies
## at most, centred on the map so that the map shows on every side of it. The
## scene's values (the layout is edited in the editor).
@export var sheet_height := 224.0
@export var event_sheet_height := 300.0
@export var sheet_width := 950.0
## The least of the map left free at the box's sides, and beside the facts
## column while that lies over the map, design px.
@export var sheet_margin := 10.0
## Seconds the sheet takes to be laid down when the stage opens.
const SHEET_LAY_TIME := 0.2


## The screen's look lives in scenes/screens/conversation.tscn and is edited in the
## editor: THE WAR TABLE's oak, sheet, report and seal
## as on the court, the talk's sheet and its ink kinds (paper_theme.tres), the
## person card, the council column. _ready fetches
## the nodes and wires signals; dynamic content (the figure, trait chips,
## options) is spawned at runtime below.
func _ready() -> void:
	# The council column is hidden until the player enters it:
	# the seal opens it, LEAVE closes it.
	_handle = %CouncilHandle
	var seal := _handle as WaxSeal
	seal.council_requested.connect(enter_council)
	seal.councillor_chosen.connect(func(id: String) -> void: audience_requested.emit(id))
	%LeaveButton.pressed.connect(leave_council)
	# %MinisterPanel is the LEFT column — the facts column.
	# Hovering a country swaps the column to its card and back
	# again.
	_country_panel = CountryPanel.attach(%MinisterPanel.get_node("MVBox"))
	# The realm at a glance, when the Crown asks for it.
	_dashboard = RealmDashboard.attach(%MinisterPanel.get_node("MVBox"))
	# The rest of the facts column: the host while
	# it is open, and the card of whatever was clicked.
	_military = MilitaryPanel.attach(%MinisterPanel.get_node("MVBox"))
	_detail = MapDetailPanel.create()
	_detail.name = "DetailPanel"
	%MinisterPanel.get_node("MVBox").add_child(_detail)
	_detail.ask_enabled = true
	_detail.ask_requested.connect(ask_about)
	# The world map fills the middle zone on every gameplay screen — the 3D
	# map, the only one — and the audience window draws above it; a click
	# opens the fact card in the left column, whose Ask pre-fills the talk
	# box and never sends.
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
	%SpeechScroll.get_v_scroll_bar().changed.connect(_on_speech_grew)
	%SpeechLabel.resized.connect(_fit_sheet)
	%AudienceLayer.resized.connect(__place_stage)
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
			_refresh_location()
			_refresh_event_costs()
			if person_card_open():
				dossier.orders.refresh()
			_debate.check.call_deferred())   # a ruling in the king's own words is told first
	_refresh_location()
	_map_right = %MapPanel.offset_right
	_set_right("")
	%MinisterPanel.visible = false   # nothing is chosen yet: no slide out at the start
	_refresh_left()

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

## Whether the facts column lies over the map: the talk box stands beside it then.
var __column_open := false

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
	__column_open = open
	__place_stage()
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

## The person on the sheet's card in the left column, opened and put away by a
## click on their name.
func toggle_person_card() -> void:
	show_person_card(not _person_view)

func show_person_card(on: bool) -> void:
	_person_view = on and dossier.up
	if _person_view and _detail.has_content():
		_detail.show_card(null)
	if _person_view:
		dossier.orders.refresh()   # it is not kept up while the card is shut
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


## Columns, map, and whichever panel holds the right slot (ScreenLayout). The
## council column is narrower here than on the court (TALK_WIDTH): the talk
## itself lies on the sheet, so the map — and the sheet over it — gets the
## room back. The audience layer lies exactly over the map.
func _layout() -> void:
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

## The talk box and who stands behind it, centred on the map at the box's width,
## or beside the facts column while that is laid over the map.
func __place_stage() -> void:
	var layer: Control = %AudienceLayer
	var free_from := sheet_margin
	if __column_open:
		free_from += %MinisterPanel.size.x
	var room := layer.size.x - free_from - sheet_margin
	var width := minf(sheet_width, room)
	var left := maxf(free_from, (layer.size.x - width) * 0.5)
	var stage: Control = layer.get_node("Stage")
	stage.offset_left = left
	stage.offset_right = left + width - layer.size.x

## The talk box's height: the one height on every page, but an event's, or one on which an
## order is explained, grows with what is said on it, from there to event_sheet_height, and a debate's whose
## words are still to come has that height from the start. The answers make it as
## tall as they all need, seen or not (_add_reply).
func _fit_sheet() -> void:
	var sheet: Control = %TalkSheet
	var height := sheet_height
	if _debate.waited_for_words():
		height = event_sheet_height
	elif __explained or current_beat() is ConversationBeats.OfEvent or current_beat() is ConversationBeats.OfDebate:
		var round_the_words: float = sheet.size.y - %SpeechScroll.size.y
		height = clampf(ceilf(round_the_words + _speech_label.get_content_height()), sheet_height, event_sheet_height)
	sheet.custom_minimum_size = Vector2(0.0, height)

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
func ask_about(text: String) -> void:
	_map3d.clear_selection()
	_set_right("council")
	_free_text.text = text
	_free_text.caret_column = text.length()
	_free_text.grab_focus()

## `report` is the TickReport the beats were built from - kept so the summary
## beat can compose its text at display time (see ConversationBeats.summary_lines)
## rather than baking it in at build time, since a quick-reply/free-text order
## taken earlier in THIS conversation can change what "resolved this session"
## means by the time the player reaches the summary.
func start(beats: Array[ConversationBeats.Beat], report: TickReport) -> void:
	_beats = beats
	_report = report
	_index = -1
	_history = []
	_said = 0
	_beat_start = 0
	_debate.begin()
	__hear(beats)
	_advance()

## An audience with `id` while the talk is open: the player goes to them and
## `beats`, theirs, are taken up next, before what was still to be heard. With
## their matter already on the sheet, and no event or quarrel new to it, the talk only turns
## back to them.
func take_up(id: String, beats: Array[ConversationBeats.Beat]) -> void:
	var on_sheet := current_beat() as ConversationBeats.OfMinister
	var turns_back := on_sheet != null and on_sheet.portrait_id == id and beats[0] is ConversationBeats.OfMinister
	await seek(id)
	if turns_back:
		__explain(id)
		return
	for i in range(_beats.size() - 1, _index, -1):
		if (_beats[i] is ConversationBeats.OfMinister and _beats[i].portrait_id == id) \
				or (_beats[i] is ConversationBeats.OfDebate and beats.any(func(b: ConversationBeats.Beat) -> bool: return b is ConversationBeats.OfDebate)):
			_beats.remove_at(i)
	for i in beats.size():
		_beats.insert(_index + 1 + i, beats[i])
	__hear(beats)
	_advance()

## The ministers of `beats` are heard, however the talk came to them, so the
## seal stops marking them as waiting.
func __hear(beats: Array[ConversationBeats.Beat]) -> void:
	if session.kernel.state == null:
		return
	var spoke: Array = []
	for b in beats:
		if b is ConversationBeats.OfMinister:
			spoke.append(b.portrait_id)
	if not spoke.is_empty():
		session.send(&"mark_matters_heard", [spoke])

## Appends one line to the transcript and re-renders it, scrolled to the
## newest line. Every piece of dialogue routes through here. Speaker names
## render in per-speaker colors in the record; on the
## sheet, which is paper, in its rubric. `said` is a message, a list of them said
## together, or words already written: the model's and the player's own.
func _say(speaker: String, said: Variant) -> void:
	if __worded(said).strip_edges() == "":
		return
	var entry := {"speaker": speaker, "said": said, "n": _said}
	__word_entry(entry)
	_history.append(entry)
	_said += 1
	while _history.size() > HISTORY_CAP:
		_history.pop_front()
	_render_history()

## What was said, in the current language; words already written stay as they are.
func __worded(said: Variant) -> String:
	return " ".join(Words.each(session.kernel.data, session.kernel.state, said if said is Array else [said]))


## What a speaker's colour is picked by: a person's saved name, else the code itself.
func __painted_as(speaker: String) -> String:
	var state := session.kernel.state
	return (state.characters[speaker] as Character).display_name if state != null and state.characters.has(speaker) else speaker


## A transcript entry's lines in the current language: `line` for the record,
## `sheet` for the sheet and `plain` for the sheet that already names the speaker.
func __word_entry(entry: Dictionary) -> void:
	var speaker := String(entry["speaker"])
	var escaped := __worded(entry["said"]).replace("[", "[lb]")
	var who := speaker_name(session.kernel.data, session.kernel.state, speaker)
	entry["line"] = "[i]%s[/i]" % escaped if speaker == "" else \
		"[color=#%s]%s:[/color] %s" % [speaker_color(__painted_as(speaker)).to_html(false), who, escaped]
	entry["sheet"] = "[i]%s[/i]" % escaped if speaker == "" else \
		"[color=#%s]%s:[/color] %s" % [UiPalette.ink("rubric").to_html(false), who, escaped]
	entry["plain"] = escaped if speaker != "" else ""

## Renders the record and the window's speech. With people singled out, both
## show only the conversation between the player and them
## — other speakers, herald notes and narration step aside until
## the selection is cleared. The speech keeps to this beat's lines.
func _render_history() -> void:
	var allowed := {}
	if not _selected_ids.is_empty():
		# The Herald stays: he narrates the outcome of orders the player just
		# typed — hiding him would swallow the response to your own words.
		allowed = {"You": true, "herald": true, "Ledger": true}
		for id in _selected_ids:
			if session.kernel.state != null and session.kernel.state.characters.has(id):
				allowed[id] = true
	var shown: Array = []
	var speech: Array = []
	# The record holds what has PASSED: while the audience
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
	# _render_beat, which has already run by the time the words land. What is
	# said after that block (an answer's outcome, a typed word) is the newest
	# line again.
	var beat := current_beat() as ConversationBeats.OfEvent
	var debate := current_beat() as ConversationBeats.OfDebate
	# an event's note stands over its scene, and who has fallen out over the first one's words
	var block := 2 if (beat != null and not beat.event.note.is_empty()) or (debate != null and not debate.is_answer) else 1
	var one_block := speech.size() <= block and authored_scene_on()
	_speech_to_newest = not one_block
	%SpeechScroll.set_deferred("scroll_vertical", 0 if one_block else 1000000)

## The sheet has laid out the lines just said and is longer for it: it goes on
## to the newest of them.
func _on_speech_grew() -> void:
	_fit_sheet()
	if _speech_to_newest:
		%SpeechScroll.scroll_vertical = int(%SpeechScroll.get_v_scroll_bar().max_value)

## Deterministic per-speaker name color: fixed for You/Herald, hashed into a
## small palette for everyone else so each courtier keeps one color.
## Picked to read on the dark panel.
const SPEAKER_PALETTE := [Color("7fcf6e"), Color("ec6f5e"), Color("a383ee"),
	Color("5aa2ec"), Color("e6a04a"), Color("4cc3b0"), Color("e07bb5")]

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The stage in the current language (again on a language change): the dossier, the
## heading, the talk box's hint, the move list, and what the beat on the sheet says
## and offers. A line the model or the player wrote stays as written, and the record
## keeps every line that has passed as it was heard (docs/design/I18N.md §4).
func reword() -> void:
	dossier.reword()
	__word_continue()
	if session.kernel.state == null:
		return
	var page := current_beat() as OpeningNarration.Page
	if page != null:
		page.reword(session.kernel.data)
	for entry: Dictionary in _history:
		if int(entry["n"]) < _beat_start:
			continue
		if page != null and int(entry["n"]) == _beat_start:
			entry["said"] = page.text   # the page's own line, before anything said over it
		__word_entry(entry)
	_render_history()
	for option: Node in _replies_box.get_children():
		__word_option(option)
	_refresh_location()   # the occupants' tooltips name them; it words the heading too
	_refresh_target_hint()
	if %EventPopup.visible:
		__word_move_list()

## The speakers that are codes, not a character's name.
const SPEAKER_CODES := ["herald", "council", "You", "Ledger"]

## A speaker's name: a person's (by id) in the current language, a code's in words
## (ui.speaker.<code in lower case>), anything else as it stands.
static func speaker_name(data: DataRepository, state: GameState, speaker: String) -> String:
	if speaker in SPEAKER_CODES:
		return Words.say(data, state, "ui.speaker." + speaker.to_lower())
	return Words.person_name(data, state, speaker) if state != null and state.characters.has(speaker) else speaker


static func speaker_color(speaker: String) -> Color:
	if speaker == "You":
		return UiPalette.GOLD
	if speaker == "herald" or speaker == "council":
		return UiPalette.TEXT_MUTED
	return SPEAKER_PALETTE[speaker.hash() % SPEAKER_PALETTE.size()]


## The beat on the stage, null before the first and after the last.
func current_beat() -> ConversationBeats.Beat:
	return null if _index < 0 or _index >= _beats.size() else _beats[_index]

## Whether an event, a debate or the opening narration is on the stage.
func authored_scene_on() -> bool:
	var b := current_beat()
	return b != null and b.is_authored()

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

## Who the player is addressing. Empty means the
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
	# Renamed, then freed: the replacements arrive this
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
		# 40px keeps a full council on ONE row of the right column.
		btn.custom_minimum_size = Vector2(40, 40)
		btn.focus_mode = Control.FOCUS_NONE
		btn.tooltip_text = Words.person_name(session.kernel.data, session.kernel.state, id)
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
	var data := session.kernel.data
	var state := session.kernel.state
	var heading := ""
	var seat := ""
	var who := _sheet_person()
	if b is ConversationBeats.OfEvent:
		# The title is the story document's own heading (StorySource),
		# not a template key: templates.csv deliberately carries no
		# event_<id> row — a scene and its title must not be able to
		# drift from the document the game reads them out of.
		var event := (b as ConversationBeats.OfEvent).event
		heading = Words.story_title(data, event.event_id)
		if heading == "":
			heading = TemplateVoicer.line_for(data, event.title_key, [], state.tick)
		if who != null:
			seat = _presenter_line(who)
		who = null
	elif b != null and not b is OpeningNarration.Page:
		heading = Words.person_name(data, state, who.id) if who != null else speaker_name(data, state, b.speaker)
		if who != null:
			seat = _seat_and_house(who)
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

## Who brings the event on the sheet, and the seat they brought it from, as its beat
## opened ("" for none). They stand there until the player waves them on: the answer
## may open the next event behind it, or take their seat away.
var _presenter_id := ""
var _presenter_seat := ""

func _note_presenter(b: ConversationBeats.Beat) -> void:
	_presenter_id = ""
	_presenter_seat = ""
	var matter := b as ConversationBeats.OfEvent
	if matter == null or session.kernel.state == null:
		return
	_presenter_id = ConversationBeats.presenter_of(matter.event, session.kernel.state, session.kernel.data)
	if _presenter_id != "":
		_presenter_seat = session.kernel.state.characters[_presenter_id].seat

## The person the sheet stands up: for an event its presenter; otherwise the
## one the player singled out, else the beat's speaker; null for the round
## table, the herald and the narration.
func _sheet_person() -> Character:
	var state := session.kernel.state
	var b := current_beat()
	if state == null or b == null or b is OpeningNarration.Page:
		return null
	var id := focused_id() if focused_id() != "" else b.portrait_id
	if b is ConversationBeats.OfEvent:
		id = _presenter_id
	return state.characters.get(id) as Character

## "Mirella of the Weighhouse · Steward": an event's presenter, under its title.
func _presenter_line(c: Character) -> String:
	var data := session.kernel.data
	var parts: Array = [Words.person_name(data, session.kernel.state, c.id)]
	if data.seats.has(_presenter_seat):
		parts.append(Words.text(data, session.kernel.state, data.seats[_presenter_seat].named()))
	return " · ".join(parts)

## "Chancellor · House Reeve": the seat they hold and their house.
func _seat_and_house(c: Character) -> String:
	var data := session.kernel.data
	var parts: Array = []
	if data.seats.has(c.seat):
		parts.append(Words.text(data, session.kernel.state, data.seats[c.seat].named()))
	if c.family_name != "":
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

func _show_narration_busts(b: ConversationBeats.Beat) -> void:
	var page := b as OpeningNarration.Page
	for pair: Array in [[narration_left, narration_left_frame, "left", OpeningNarration.LEFT_ID],
			[narration_right, narration_right_frame, "right", OpeningNarration.RIGHT_ID]]:
		var box := pair[0] as Control
		var frame := pair[1] as Control
		if frame != null:
			frame.visible = page != null
		if box == null:
			continue
		box.visible = page != null
		if page != null:
			SpeakerDossier.fill_figure(box, pair[3])
			box.modulate = Color.WHITE if page.side == pair[2] else narration_dim

func _show_event_art(b: ConversationBeats.Beat) -> void:
	var art: Texture2D = null
	var matter := b as ConversationBeats.OfEvent
	if matter != null:
		var path := EVENT_ART_DIR + matter.event.event_id + ".png"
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

## Who stands at the sheet, the pose the beat gives them, and the pose drawn.
func figure_id() -> String:
	return _figure_id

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

## An audience with `id` (a click on a councillor's
## miniature by the seal): the player goes to where they are, if it is in
## reach, and the window turns to them alone (`address` false: the player only
## goes to them — an event they bring speaks to the whole room, and a narrowed
## transcript would hide its scene). False when they cannot be met.
func seek(id: String, address := true) -> bool:
	if session.kernel.state == null or not session.kernel.state.characters.has(id):
		return false
	# an event or the opening narration holds the stage until it is answered
	if authored_scene_on():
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

## Adds or removes someone from the address list. Selecting nobody means the
## whole room, so deselecting the last target quietly returns to addressing
## everyone. The window follows the click so you still see who you are
## dealing with.
func _toggle_target(id: String) -> void:
	if current_beat() is ConversationBeats.OfDebate:
		_refresh_location()   # the two hold the sheet: nobody else is singled out
		return
	if id in _selected_ids:
		_selected_ids.erase(id)
	else:
		_selected_ids.append(id)
	if not _selected_ids.is_empty():
		var focus := String(_selected_ids[_selected_ids.size() - 1])
		dossier.show_speaker(focus, focus)
		_sheet_speaker = focus
	else:
		var b := current_beat()
		if b != null:
			dossier.show_speaker(b.portrait_id, b.speaker)
			_sheet_speaker = b.speaker
	# the sheet turns to who was picked out (an event keeps its presenter)
	if not authored_scene_on():
		_show_figure()
		_refresh_heading()
	_refresh_left()
	_refresh_target_hint()
	_render_history()
	_update_reply_relevance()

## The beat's default reply options belong to the minister who raised them:
## once the player singles out people that do NOT include that minister, the
## options step aside (no "Raise the levies" while talking to someone else
## about something else). An empty selection means
## the whole room, minister included, so the options stand.
func _update_reply_relevance() -> void:
	var minister := current_beat() as ConversationBeats.OfMinister
	if minister == null:
		return
	_replies_box.visible = _selected_ids.is_empty() or minister.portrait_id in _selected_ids

func _on_continue() -> void:
	__drop_the_answer()   # a quarrel left for now is left whole
	_advance()

## Whether a debate is among what is still to be heard.
func __debate_ahead() -> bool:
	return _beats.slice(_index + 1).any(func(b: ConversationBeats.Beat) -> bool: return b is ConversationBeats.OfDebate)

## Takes the second of a debate's two off the stage's queue when the first is on the sheet.
func __drop_the_answer() -> void:
	while current_beat() is ConversationBeats.OfDebate and _index + 1 < _beats.size() \
			and _beats[_index + 1] is ConversationBeats.OfDebate:
		_beats.remove_at(_index + 1)

func __word_continue() -> void:
	var leaves := current_beat() is ConversationBeats.OfDebate and matter_open()
	_continue_btn.text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.debate_later" if leaves else "ui.talk.wave_on")

## Whether the event or the debate on the stage still waits for its answer.
func matter_open() -> bool:
	return not _resolved_event

## Whether the king still has to answer what is on the stage: the opening narration, a debate, or
## the event that waits before the crown.
func is_unanswered() -> bool:
	return authored_scene_on() and matter_open() and not is_put_off()

## Whether the event on the stage was put off before its answer: the main story has taken its place
## (EventSystem.roll).
func is_put_off() -> bool:
	var matter := current_beat() as ConversationBeats.OfEvent
	return matter != null and matter_open() \
		and matter.event.event_id != PendingEvent.id_of(session.kernel.state.pending_event)

## Everyone the next typed line reaches: the explicit selection, or the whole
## room when nothing is selected. Filtered against who is actually here, so a
## stale id can never be addressed.
func audience() -> Array:
	if session.kernel.state == null:
		return []
	var present := LocationSystem.occupants(
		session.kernel.data, session.kernel.state, session.kernel.state.current_location)
	# the two of a debate have come before the king, wherever he stands
	var debate := current_beat() as ConversationBeats.OfDebate
	if debate != null:
		for id: String in [debate.debate.favours, debate.debate.opposes]:
			if not id in present:
				present.append(id)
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
			Msg.person(String(who[0]))})
	else:
		_free_text.placeholder_text = Words.say(session.kernel.data, session.kernel.state, "ui.talk.to_many", {"n": who.size()})

func _open_move_popup() -> void:
	%EventPopup.visible = true
	%PopupTitle.visible = true
	for child in %PopupChoices.get_children():
		child.queue_free()
	for code in LocationSystem.reachable(session.kernel.data, session.kernel.state):
		var row := LocationSystem.location(session.kernel.data, code)
		var here: bool = String(code) == session.kernel.state.current_location
		var btn := Button.new()
		btn.name = "Move_" + String(code)
		btn.set_meta("place", String(code))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.disabled = here
		btn.pressed.connect(func() -> void:
			# The address list is cleared by _refresh_location on the location
			# change itself, so every route into move_to is covered.
			session.send(&"move_to", [String(code)])
			%EventPopup.visible = false
			_say("", Msg.make("ui.talk.make_your_way", {"name": row.named()})))
		%PopupChoices.add_child(btn)
	var cancel := Button.new()
	cancel.name = "MoveCancel"
	UiPalette.command_button(cancel)
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(func() -> void: %EventPopup.visible = false)
	%PopupChoices.add_child(cancel)
	__word_move_list()


## The move list's words in the current language: its title, each place with who is
## there, and the way out of it.
func __word_move_list() -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var region: Region = data.regions.get(LocationSystem.region_of(data, state.current_location))
	%PopupTitle.text = Words.say(data, state, "ui.talk.move_title") + (Words.text(data, null, region.named()) if region != null else "")
	%PopupText.text = Words.say(data, state, "ui.talk.move_free")
	for btn: Button in %PopupChoices.get_children():
		if not btn.has_meta("place"):
			btn.text = Words.say(data, state, "ui.talk.stay")
			continue
		var code := String(btn.get_meta("place"))
		btn.text = Words.say(data, state, "ui.talk.place", {"name": Words.text(data, null, LocationSystem.location(data, code).named()),
			"count": LocationSystem.occupants(data, state, code).size()})
		if code == state.current_location:
			btn.text += Words.say(data, state, "ui.talk.you_are_here")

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

func text_box() -> LineEdit:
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


func _advance() -> void:
	if _manor_to_show >= 0:
		# The answer was to go and look: the talk closes on it. What was left to
		# hear waits at the council table, as an unheard matter does.
		var cell := _manor_to_show
		_manor_to_show = -1
		finished.emit()
		manor_requested.emit(cell)
		return
	var opened := _debate.newly_opened()
	if not __debate_ahead():   # their own click may have called them already
		for i in opened.size():
			_beats.insert(_index + 1 + i, opened[i])
	_index += 1
	if _index >= _beats.size():
		finished.emit()
		return
	var b := current_beat()
	if b is ConversationBeats.OfDebate:
		if not _debate.stands(b):   # settled while something else was said
			_advance()
			return
	if b is ConversationBeats.OfMinister:   # an offer may have stopped holding while it waited
		b = ConversationBeats.as_it_stands(b, session.kernel.current_report, session.kernel.state, session.kernel.data)
		if b == null:
			_advance()
			return
		_beats[_index] = b
	# Location gating: a minister who is not where
	# the player stands cannot hold this conversation — their beat is skipped
	# with a note (their advice still waits in the court's side panel).
	# Events and narration always show.
	if b is ConversationBeats.OfMinister and not _speaker_present(b.portrait_id):
		_say("", Msg.make("ui.talk.elsewhere", {"name": Msg.person(b.speaker)}))
		_advance()
		return
	# A new beat opens a new exchange on the sheet; the record keeps the old.
	_beat_start = _said
	__explained = false
	_sheet_speaker = b.speaker
	_note_presenter(b)
	# whoever speaks next is heard: a matter from someone the player had not
	# picked out widens the talk to the whole room again, and so does a quarrel of two
	if not _selected_ids.is_empty() and (b is ConversationBeats.OfDebate or not b.portrait_id in _selected_ids):
		_selected_ids.clear()
		_refresh_location()
	_render_history()
	dossier.show_speaker(b.portrait_id, b.speaker)
	# queue_free(), never free(): a reply button may be the one whose press
	# is running now. The fresh reply buttons added below coexist with
	# the outgoing (pending-delete) ones for at most one frame, so a test
	# awaits a frame before asserting on reply_buttons().
	__clear_answers()
	%EventPopup.visible = false
	_fit_sheet()
	if not %AudienceLayer.visible:
		%AudienceLayer.visible = true
		_lay_sheet()
	_resolved_event = false
	__word_continue()
	_replies_box.visible = true
	# The narration has nobody standing at the sheet; a person or an event's
	# presenter does.
	_show_figure()
	_show_narration_busts(b)
	_refresh_heading()
	_refresh_left()
	# The move popup is no place to be while an event or narration is on stage
	# (resolve or continue first).
	%MoveButton.disabled = b.is_authored()
	_show_event_art(b)
	if b is ConversationBeats.OfEvent:
		_play_event(b as ConversationBeats.OfEvent)
	elif b is ConversationBeats.OfDebate:
		_debate.play(b as ConversationBeats.OfDebate)
	elif b is OpeningNarration.Page:
		_play_page(b as OpeningNarration.Page)
	elif b is ConversationBeats.OfMinister:
		_play_minister(b as ConversationBeats.OfMinister)
	else:
		_continue_btn.visible = true
		__explain()
		_say(b.speaker, ConversationBeats.summary_lines(_report, session.kernel.state, session.kernel.data))
	if not b is ConversationBeats.OfDebate:   # its answers come with its words
		_reveal_replies_staggered()
	# A selection surviving from the previous beat still gates whose reply
	# options may show.
	_update_reply_relevance()
	# Event beats accept free text too: it is the only path back to EVENT_CHOICE
	# via typed orders (OrderPipeline's EVENT_CHOICE branch). The box
	# stays available on
	# EVERY beat where people can be spoken to — minister, event and summary alike.
	# Only the opening narration, which has its own continue option and no one to
	# talk to, hides it.
	%TalkRow.visible = not b is OpeningNarration.Page
	# The transcript keeps growing; a fresh beat reads from its newest line.
	_scroll.set_deferred("scroll_vertical", 1000000)

func _play_event(matter: ConversationBeats.OfEvent) -> void:
	_continue_btn.visible = false
	# The authored scene (the story documents, never the model) arrives
	# through the voicer; the choices are the window's options.
	session.voice_event_scene(matter.event, func(res: Dictionary):
		# The choice buttons render at once, while the scene comes
		# deferred: an event answered before it lands must not
		# have its scene told after its outcome.
		if _resolved_event:
			return
		if not matter.event.note.is_empty():   # what decided it, over the scene: the bond's lines (Bond.read)
			_say("herald", matter.event.note)
		_say(matter.speaker, res["said"]))
	for choice in matter.event.choices:
		var line := _add_reply(choice.label, _on_event_choice.bind(choice.choice_id))
		line.set_meta("choice", choice.choice_id)
	_refresh_event_costs()

## The nameless opening narration (game background): no speaker, no title, one option. A page
## a topic, a Continue turns it; the last one begins the reign.
func _play_page(page: OpeningNarration.Page) -> void:
	_continue_btn.visible = false
	_say("", page.text)
	_add_reply(Msg.make("ui.talk.ready") if page.is_last() else Msg.make("ui.talk.continue"), _advance)

func _play_minister(minister: ConversationBeats.OfMinister) -> void:
	_continue_btn.visible = true
	if minister.is_matter:   # his offers stand under his own words
		__explain(minister.speaker)
		_say(minister.speaker, minister.text)
	else:
		_say(minister.speaker, minister.text)
		__explain(minister.speaker)
	for sug: Dictionary in minister.suggestions:
		var label: Variant = TemplateVoicer.line(session.kernel.data,
			"reply_" + String(sug["pitch_key"]), [], session.kernel.state.tick)
		var line := _add_reply(label, _on_quick_reply.bind(sug), _option_cost(sug),
			_costs_their_goodwill(sug))
		line.set_meta("offer", sug)

## The ministers in the room, or the one named, explain what is new to the king in the orders he has
## given (Session.take_lessons). Whoever is elsewhere says it when the king next faces them.
func __explain(only := "") -> void:
	for lesson in session.take_lessons(func(id: String) -> bool: return _speaker_present(id) and only in ["", id]):
		__explained = true
		_say(lesson.speaker, ConversationBeats.lesson_lines(lesson, session.kernel.state, session.kernel.data))


## What an option costs and trades, written under it on the sheet so it is
## read before it is taken. The trade-off is the pitch's own words; what each purse
## pays is the kernel's (its query `order_cost`: the whole price, fees and all). Each is
## a message; [] for an option that costs nothing.
func _option_cost(sug: Dictionary) -> Array:
	var lines: Array = []
	var tradeoff: Variant = sug.get("tradeoff", "")
	if not Msg.is_blank(tradeoff):
		lines.append(tradeoff)
	lines.append_array(CourtWords.paid(session.kernel.query(&"order_cost", [sug["request"]])))
	return lines

## The purses as the event's costs were last worked out (_refresh_event_costs).
var _costed_purses := {}

## The cost line of each choice of the event on the sheet, as the kernel works it out
## (its query `event_costs`: the answer's own effects, tried on a copy). Time runs on
## under an open sheet, so it is worked out again when a purse has changed.
func _refresh_event_costs() -> void:
	var matter := current_beat() as ConversationBeats.OfEvent
	var state := session.kernel.state
	if state == null or matter == null or _resolved_event \
			or PendingEvent.id_of(state.pending_event) != matter.event.event_id:
		return
	var purses := {}
	for pool: String in EventSystem.POOLS:
		purses[pool] = state.metrics.get(pool, 0.0)
	var options := _replies_box.get_children().filter(func(o: Node) -> bool:
		return o.has_meta("choice") and not o.is_queued_for_deletion())
	if options.is_empty() or (purses == _costed_purses and options[0].has_meta("costed")):
		return
	_costed_purses = purses
	var costs: Dictionary = session.kernel.query(&"event_costs")
	for option: Node in options:
		var cost: EventSystem.Cost = costs.get(option.get_meta("choice"))
		option.set_meta("costed", true)
		if cost != null:
			__write_cost(option, _choice_cost(cost), cost.short() > 0)

## An event choice's cost as messages: what each purse pays, how far short that leaves
## the treasury, and that somebody will mind (never who, nor how much).
func _choice_cost(cost: EventSystem.Cost) -> Array:
	var lines := CourtWords.paid(cost)
	if cost.short() > 0:
		lines.append(Msg.make("ui.talk.leaves_short", {"gold": cost.short()}))
	if cost.minds:
		lines.append(Msg.make("ui.talk.somebody_minds"))
	return lines

## Whether the option's cost row takes the opinion of the one who proposes it
## (their seat's opinion op): that cost line is written in rubric.
func _costs_their_goodwill(sug: Dictionary) -> bool:
	var request = sug.get("request")
	return request != null and String(sug.get("seat", "")) in \
		OrderCosts.opinion_seats_of(session.kernel.data, String(request.action_code))

## The answers go. They leave the sheet at once, before they are freed: the next page's take
## their room in the same frame.
func __clear_answers() -> void:
	for child: Control in _replies_box.get_children() + %PopupChoices.get_children():
		child.visible = false
		child.queue_free()


## An option written on the sheet: a ¶ in rubric, the words (`label`, a message) in ink,
## and its cost (messages) in a small line under it when it has one, in rubric when `rubric`
## (it costs the speaker's goodwill, or leaves the treasury short). The look is the sheet's theme
## (TalkOption, TalkMark, TalkCost, TalkCostRubric in paper_theme.tres). The option takes
## its room at once and cannot be seen or clicked until _reveal_replies_staggered surfaces
## it, so the sheet has its height before the first comes and none moves for the next.
## It has the column's width before its words: wrapped words measured at no width stand a
## letter to a line, and the stage, placed in that frame, would keep such a height.
func _add_reply(label: Variant, handler: Callable, cost: Array = [], rubric := false) -> Node:
	var line := VBoxContainer.new()
	line.name = "Option%d" % _replies_box.get_child_count()
	line.add_theme_constant_override("separation", 0)
	line.modulate.a = 0.0
	line.size.x = %ChoicesSide.custom_minimum_size.x
	var btn := Button.new()
	btn.name = "Pick"
	btn.size.x = line.size.x
	btn.set_meta("said", label)
	btn.theme_type_variation = &"TalkOption"
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.pressed.connect(handler)
	line.add_child(btn)
	var mark := Label.new()
	mark.name = "Mark"
	mark.text = "¶"
	mark.theme_type_variation = &"TalkMark"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.position = Vector2(2.0, 2.0)
	btn.add_child(mark)
	__write_cost(line, cost, rubric)
	_replies_box.add_child(line)
	return line


## Writes `cost` under an option in place of what stood there; none, and no line stands.
func __write_cost(option: Node, cost: Array, rubric: bool) -> void:
	var btn := option.get_node("Pick") as Button
	var under := option.get_node_or_null("Cost") as Label
	if under == null and not cost.is_empty():
		under = Label.new()
		under.name = "Cost"
		under.size.x = btn.size.x
		under.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		option.add_child(under)
	if under != null:
		under.set_meta("said", cost)
		under.theme_type_variation = &"TalkCostRubric" if rubric else &"TalkCost"
		under.visible = not cost.is_empty()
	__word_option(option)


## An option's words and its cost line in the current language (_add_reply).
func __word_option(option: Node) -> void:
	var btn := option.get_node("Pick") as Button
	btn.text = __worded(btn.get_meta("said"))
	var under := option.get_node_or_null("Cost") as Label
	if under != null:
		under.text = " · ".join(Words.each(session.kernel.data, session.kernel.state, under.get_meta("said")))

## Whether an answer (one of reply_buttons) has surfaced.
static func surfaced(answer: Button) -> bool:
	return (answer.get_parent() as CanvasItem).modulate.a > 0.0


## Replies surface in sequence (REPLY_REVEAL_STEP apart), not all at once.
## Buttons stay clickable-by-signal for tests before they surface; a freed
## button (beat advanced early) is skipped safely.
func _reveal_replies_staggered() -> void:
	var i := 0
	for btn: Button in reply_buttons():
		if not surfaced(btn):
			# weakref: a freed button (beat advanced early) must not leave a
			# dangling lambda capture behind the pending timer.
			var ref: WeakRef = weakref(btn)
			get_tree().create_timer(REPLY_REVEAL_STEP * i).timeout.connect(
				func() -> void:
					var b: Button = ref.get_ref()
					if b != null:
						(b.get_parent() as CanvasItem).modulate.a = 1.0
						b.mouse_filter = Control.MOUSE_FILTER_STOP)
			i += 1


func _on_quick_reply(sug: Dictionary) -> void:
	var since := _opinion_mark()
	var outcome: OrderOutcome = await session.ask(&"try_execute", [sug["request"]])
	if not outcome.ok:
		_say("herald", outcome.error)
		__drop_stale_offers()
		return
	for child in _replies_box.get_children():
		child.queue_free()
	await _react(since)
	_say("herald", [TemplateVoicer.line(session.kernel.data,
		"outcome_" + String(sug["request"].action_code), [], session.kernel.state.tick)] \
		+ outcome.reasons_under("promise"))
	__explain()

## A refused offer that no longer holds leaves the sheet.
func __drop_stale_offers() -> void:
	for line in _replies_box.get_children():
		if line.has_meta("offer") and not SuggestionGenerator.holds(session.kernel.data, session.kernel.state, line.get_meta("offer")):
			line.queue_free()


func _on_event_choice(choice_id: String) -> void:
	if is_put_off():   # the answer would go to the event in its place
		return
	var since := _opinion_mark()
	var out: OrderOutcome.OfEvent = await session.ask(&"apply_event_choice", [choice_id])
	if out == null:
		return
	_resolve_event(out, since)

## The event or the debate on the stage has its answer: its options go, and the king may move
## and wave the council on. The talk box stays: he can keep talking to the room before that.
func close_matter() -> void:
	__clear_answers()
	__drop_the_answer()
	_resolved_event = true
	_told_ms = Time.get_ticks_msec()
	__word_continue()
	_continue_btn.visible = true
	%EventPopup.visible = false
	%MoveButton.disabled = false

## Shared by the choice-button path (_on_event_choice) and the free-text path
## (_on_free_text) so both resolve an event
## identically: clear the choice buttons, mark resolved (also guards the
## in-flight scene callback, _advance), re-enable Continue, and speak
## the same per-choice outcome line, after the presenter's face has answered
## (the choice's authored `pose`, else the change of opinion since
## `since`: _react). `out` is the kernel's reply to the answer.
func _resolve_event(out: OrderOutcome.OfEvent, since: int) -> void:
	close_matter()
	for effect in out.effects:
		var deed := effect as Effect.Deed
		if deed != null and deed.kind == "show_manor":
			_manor_to_show = deed.manor
	# A war beat the answer opened is the same council's next matter.
	var next := session.kernel.state.pending_event
	if next != null:
		_beats.insert(_index + 1, ConversationBeats.OfEvent.of(next))
	await _react(since, out.pose)
	_say("herald", TemplateVoicer.line(session.kernel.data,
		"event_%s_%s" % [out.event_id, out.choice_id], [], session.kernel.state.tick))
	# A law the answer decreed: which, how many couriers and how long they ride.
	# A loan it answered: what was paid, or the new terms. The king setting out: to whom.
	# The bond he gave: where its page lies.
	for effect in out.effects:
		var law := effect as EventEffects.LawSet
		var deed := effect as Effect.Deed
		if (law != null and law.decreed) or (deed != null and deed.kind in ["loan", "king_rides", "bond"]):
			_say("herald", effect.reason)

func _on_free_text(text: String) -> void:
	if text.strip_edges() == "":
		return
	_free_text.editable = false
	# The current beat's minister is who the player is facing — conversational
	# text ("who are you") is answered by them unless the parse says the
	# player addressed someone else (see CourtSpeech.speaker_for).
	var facing := ""
	var beat := current_beat()
	if beat is ConversationBeats.OfMinister or beat is ConversationBeats.OfDebate:
		facing = beat.portrait_id
	# An explicit selection overrides the beat's speaker: typed words go to
	# whoever the player picked out of the room.
	var addressed := audience()
	if not _selected_ids.is_empty() and not addressed.is_empty():
		facing = String(addressed[0])
	_say("You", text)
	# Stale-callback bookkeeping: only text aimed at a then-UNRESOLVED event or debate
	# can go stale (a button click resolving it while the parse flies).
	var aimed_at_open_matter := (beat is ConversationBeats.OfEvent or beat is ConversationBeats.OfDebate) and matter_open()
	var since := _opinion_mark()
	session.submit_free_text(text, func(res: Session.OrderReply) -> void:
		_free_text.editable = true
		_free_text.clear()
		_told_ms = Time.get_ticks_msec()
		# Swallow ONLY the genuinely stale case above: chat typed AFTER
		# the event was resolved on this beat must display normally.
		if aimed_at_open_matter and _resolved_event:
			return
		if not res.is_ok():
			_say("herald", Msg.make("ui.talk.not_followed", {"why": res.error}))
			return
		# A free-text reply that parses to EVENT_CHOICE and actually
		# resolves the pending event must resolve it exactly as the button
		# path does (the kernel already applied the choice:
		# OrderPipeline.apply_order). A parse that rejects (no such
		# choice awaits) or resolves to a normal action instead falls through
		# to the existing spoken-outcome loop below, leaving the event
		# pending and the free-text box visible.
		for outcome in res.done.executed:
			if outcome is OrderOutcome.OfEvent:
				_resolve_event(outcome, since)
				return
			if outcome.action_code == CouncilDebates.RULE and current_beat() is ConversationBeats.OfDebate and matter_open():
				await _debate.ruled(outcome, since, res.said)
				for line: Variant in res.done.ledger:
					_say("Ledger", line)
				return
		var spoken: Array = []
		for outcome in res.done.executed:
			# The in-character reply IS the consult's voice — skip its
			# canned "leans in and speaks freely" outcome template.
			if res.said != null and outcome.action_code == "COUNCIL_CONSULT":
				continue
			spoken.append(TemplateVoicer.line(session.kernel.data,
				"outcome_" + outcome.action_code, [], session.kernel.state.tick))
			spoken.append_array(outcome.reasons_under("promise"))
		# The face answers first: the kernel's changes of opinion, else the
		# words' tone (TalkPose.after).
		await _react(since)
		if not spoken.is_empty():
			_say("herald", spoken)
		# Conversational text ("who are you", "how is my army?") gets the
		# role's in-character LLM reply (converse ride-along), spoken under
		# their own name in the transcript.
		if res.said != null:
			_say(res.said.speaker, res.said.text)
		# The ledger lines beneath the narrative.
		for line: Variant in res.done.ledger:
			_say("Ledger", line)
		if res.said == null and spoken.is_empty() and res.done.ledger.is_empty():
			_say("herald", Msg.make("ui.talk.so_noted"))
		__explain()
	, facing, addressed)

## Test seam.
func country_panel() -> CountryPanel:
	return _country_panel

func detail_panel() -> MapDetailPanel:
	return _detail

func dashboard() -> RealmDashboard:
	return _dashboard
