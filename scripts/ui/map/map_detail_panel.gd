class_name MapDetailPanel
extends PanelContainer
## The fact card for what the player clicked on the map. Towns and the
## player's own provinces get a CARD after Azgaar's burg editor — heraldry, a
## field grid, feature and goods glyphs, wealth and treasury, and a preview
## of the map around the place; other objects (kingdoms, roads, rivers,
## points of interest, regiments, foreign provinces) get their lines. ASK THE
## COUNCIL and CLOSE below. Content comes from MapObjects; this renders.
##
## It lives in the screen's LEFT column (the left
## column holds the facts of an object, the right column holds characters and
## conversations), taking the column from whatever it normally shows until
## CLOSE. The column draws the frame, so the card itself has no border.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal ask_requested(text: String)
signal closed
## A regiment's card's THE HOST button (the MILITARY tab is
## gone and the host overview opens from a regiment): the screen puts the
## MilitaryPanel in the left column.
signal host_requested
## A row of a LEDGER instance list was chosen (show_list).
signal list_row_chosen(id: String)
## An army's SELECT ARMY (spec 2026-11-27-army-groups-design): the map selects these units.
signal armies_requested(codes: Array)

## Sized for the left column's content width (ScreenLayout.LEFT_WIDTH less
## the column panel's margins).
const PREVIEW_SIZE := Vector2(208, 118)
## How much of the world the preview shows, in native map px.
const PREVIEW_SPAN := Vector2(90, 51)

## Screens with an input box turn this on; the day run has none.
var ask_enabled := false:
	set(on):
		ask_enabled = on
		_ask.visible = on and _ask_text != ""

var _shield: HeraldicShield
var _title: Label
var _subtitle: Label
var _fields: GridContainer
var _features: HBoxContainer
var _production: VBoxContainer
var _money: VBoxContainer
var _preview: TerrainPreview
var _lines: VBoxContainer
## The manor card's orders (MANOR_SYSTEM.md §3): one button per action the
## card offers, dim with ActionSystem's reason as its tooltip when it cannot
## be given. A click runs the order through the kernel's try_execute — never the
## model — and redraws the card from the new state.
var _actions: VBoxContainer
## The manor card's face: its estate's painting pinned
## over the card at a third of its height, its facts as icon + short value
## with the whole in each tooltip, and its output a month good by good.
var _painting_box: Control
var _painting: TextureRect
## The painting's own texture; `_painting` shows a band of it (_fit_painting).
var _painting_source: Texture2D
var _scroll: ScrollContainer
var _scroll_fade: Control
var _stats: GridContainer
var _rates: VBoxContainer
var _stat_cells: Dictionary = {}
## The build dropdown and its button: one menu of the
## buildings the manor may raise instead of a button apiece.
var _build_menu: OptionButton
var _build_button: Button
## A stat's or a rate's icon, design px.
const STAT_ICON_PX := 20.0
## The stat grid's default width: 4 columns = 2 icon+value pairs a row. A
## card may ask for fewer (`stat_columns`, 2026-09-17 review) when its
## values are too wide for a pair to fit the fixed left column.
const DEFAULT_STAT_COLUMNS := 4
## The manor's building slots: one box per slot — a
## building's icon, a work's icon dimmed with its days left, or an empty
## "+" — each standing building or work with a cross beneath it that
## pulls it down through MANOR_DEMOLISH.
var _slots: HBoxContainer
var _shown_manor := -1
## A slot box's side, design px.
const SLOT_PX := 34.0
## A slot's box, and a work in progress's see-through box (its dashes are
## drawn over it, _draw_dashed_edge) — edited in the inspector.
const SLOT_STYLE := preload("res://assets/2D/ui/panels/styles/card_slot.tres")
const SLOT_WORK_STYLE := preload("res://assets/2D/ui/panels/styles/card_slot_work.tres")
var _hint: Label
var _ask: Button
var _close: Button
var _ask_text := ""
var _shown_province := ""
## The shown regiment's map entry and the units selected with it (the army
## block's FORM ARMY reads them; a group change draws the card again).
var _army_entry: Dictionary = {}
var _army_codes: Array = []
## Whether a card is open (distinct from `visible`, which the left column
## sets: a hovered country never closes the card, it only covers it).
var _open := false


func _enter_tree() -> void:
	session = Session.of(self)


## The card's frame is scenes/panels/map_detail_panel.tscn (the
## look lives in the editor): the painting band, the scrolling body and its
## sections, the map window, ASK and CLOSE. Its rows are made here as cards
## are shown, each a theme kind (CardText, CardLabel, CardStatName,
## CardFigure, …) that game_theme.tres writes in the leather's ink and the
## paper column's paper_theme.tres in the paper's — so the same card reads
## on leather and on paper with no colour set in code.
func _ready() -> void:
	_painting_box = $Col/Painting
	_painting = $Col/Painting/PaintingImage
	var fade: Control = $Col/Painting/PaintingFade
	# Its paper edges fade into the card (second critique:
	# a cream rectangle on dark leather was a hard-edged tray).
	fade.draw.connect(func() -> void: _draw_painting_fade(fade))
	fade.resized.connect(fade.queue_redraw)
	resized.connect(_fit_painting)
	# The column is narrow and no taller than the screen, so a full town card
	# does not fit: the body scrolls and ASK / CLOSE stay pinned at the bottom.
	_scroll = $Col/CardScroll
	# More lies below: the last row fades into the card instead of being cut
	# through its middle (critic 2026-09-28); top level, placed each frame over
	# the scroll's foot.
	_scroll_fade = $Col/CardScroll/ScrollFade
	_scroll_fade.draw.connect(func() -> void:
		var r := Rect2(Vector2.ZERO, _scroll_fade.size)
		var solid := UiPalette.card_ground(self)
		_scroll_fade.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end,
			Vector2(r.position.x, r.end.y)]), PackedColorArray([Color(solid, 0.0), Color(solid, 0.0), solid, solid])))
	var body := $Col/CardScroll/CardBody
	_shield = body.get_node("Head/Shield")
	_title = body.get_node("Head/Titles/Title")
	_subtitle = body.get_node("Head/Titles/Subtitle")
	_fields = body.get_node("Fields")
	_stats = body.get_node("Stats")
	_rates = body.get_node("Rates")
	_slots = body.get_node("Slots")
	_features = body.get_node("Features")
	_production = body.get_node("Production")
	_money = body.get_node("Money")
	_actions = body.get_node("Actions")
	_lines = body.get_node("Rows")
	_hint = body.get_node("Hint")
	_preview = body.get_node("Preview")
	_ask = $Col/DetailAsk
	_ask.pressed.connect(func() -> void: ask_requested.emit(_ask_text))
	_close = $Col/Commands/DetailClose
	_close.pressed.connect(func() -> void:
		_close_panel()
		closed.emit())
	# Nothing is selected when a screen opens: the card is closed and the
	# column shows its own content (user ruling 2026-09-09).
	_close_panel()


## The card as the game makes it: its scene.
static func create() -> MapDetailPanel:
	return (load("res://scenes/panels/map_detail_panel.tscn") as PackedScene).instantiate()


## Whether a card is open. The screen's left column asks this rather than
## reading `visible`, which it owns.
## The card's whole height with its body unscrolled: the pinned parts plus the
## scroll's content (the WAR ROOM's roll unrolls exactly this far).
func content_height() -> float:
	var h := get_combined_minimum_size().y
	if _scroll == null:
		return h
	var body := 0.0
	for c in _scroll.get_children():
		if c is Control and not (c as Control).top_level:   # the ScrollFade floats over the foot
			body = maxf(body, (c as Control).get_combined_minimum_size().y)
	return h + body - _scroll.get_combined_minimum_size().y


func has_content() -> bool:
	return _open


func _open_panel() -> void:
	# An empty section takes no room: five empty boxes' spacing
	# pushed a foreign card's orders below the scroll's fold.
	for box: Control in [_fields, _stats, _rates, _slots, _features, _production, _money, _actions, _lines]:
		box.visible = box.get_child_count() > 0
	_open = true
	show()


func _close_panel() -> void:
	_open = false
	hide()


## Follow a map: pins, lines, and kingdoms through object_selected; provinces
## through province_selected. An empty selection hides the panel. Any map
## with those two signals: the 2D WorldMapView and the 3D Map3DView.
func follow(map: Control) -> void:
	map.connect("object_selected", show_entry)
	map.connect("province_selected", show_province)


## entry = {title, lines, ask, obj?} from the map; a town gets its card,
## everything else its lines; {} hides.
func show_entry(entry: Dictionary) -> void:
	if entry.is_empty():
		_close_panel()
		return
	_shown_province = ""
	var obj: Dictionary = entry.get("obj", {})
	if String(obj.get("kind", "")) == "burg":
		show_card(MapObjects.burg_card(session.kernel.data, session.kernel.state, String(obj["code"])))
		return
	if String(obj.get("kind", "")) == "manor":
		show_manor(int(obj.get("cell", -1)))
		return
	if String(obj.get("kind", "")) == "army":
		_army_entry = entry
		_army_codes = obj.get("codes", [String(obj["code"])])
		show_card(MapObjects.army_card(session.kernel.data, String(obj["code"]), session.kernel.state))
		return
	if String(obj.get("kind", "")) == "courier":
		show_card(CourierCard.card(session.kernel.data, session.kernel.state, int(obj.get("id", -1))))
		return
	_clear()
	_shield.visible = false
	_title.text = Words.text(session.kernel.data, session.kernel.state, entry.get("title", ""))
	_subtitle.visible = false
	for line in entry.get("lines", []):
		_lines.add_child(_line(Words.text(session.kernel.data, session.kernel.state, line), &"CardText"))
	_set_ask(Words.text(session.kernel.data, session.kernel.state, entry.get("ask", "")))
	_open_panel()


## A clickable list in the left column (the LEDGER's instances of a type,
## spec 2026-09-30 §6.1): each row a flat button that ellipsises rather than
## widening the fixed column.
func show_list(title: String, entries: Array) -> void:
	_shown_province = ""
	_clear()
	_shield.visible = false
	_title.text = title
	_subtitle.visible = false
	for row: Dictionary in entries:
		var b := Button.new()
		b.text = String(row["text"])
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.set_meta("ledger_id", String(row["id"]))
		b.theme_type_variation = &"CardRow"
		var id := String(row["id"])
		b.pressed.connect(func() -> void: list_row_chosen.emit(id))
		_lines.add_child(b)
	_set_ask("")
	_open_panel()


## The province card: full for the player's own land, basic abroad; "" hides.
func show_province(province_code: String) -> void:
	_shown_province = province_code
	var card := MapObjects.province_card(session.kernel.data, session.kernel.state, province_code) \
		if province_code != "" else {}
	if card.is_empty():
		_shown_province = ""
		_close_panel()
		return
	show_card(card)


## The manor card, redrawn from the live state (a bought manor shows the
## crown at once); -1 hides.
func show_manor(cell: int) -> void:
	_shown_manor = cell
	var card := MapObjects.manor_card(session.kernel.data, session.kernel.state, cell) if cell >= 0 else {}
	if card.is_empty():
		_shown_manor = -1
		_close_panel()
		return
	show_card(card)

## Whose arms a card wears: a manor its holding house's,
## a province its house's, a town the house of its province.
static func house_of_card(data: DataRepository, state: GameState, card: Dictionary) -> String:
	var code := String(card.get("code", ""))
	match String(card.get("kind", "")):
		"manor":
			return MapManors.owner_of(data, state, int(card.get("cell", -1)))
		"province":
			return MapObjects.house_name_of(data, code)
		"burg":
			return MapObjects.house_name_of(data,
				String(data.burgs.get(code, {}).get("province_code", "")))
	return ""

## Render a MapObjects card (burg_card / province_card / manor_card).
func show_card(card: Dictionary) -> void:
	if card.is_empty():
		_close_panel()
		return
	# a MapObjects card holds messages (I18N.md §9, step 21a): worded once here
	card = Words.worded(session.kernel.data, session.kernel.state, card)
	_clear()
	_shield.visible = true
	_shield.set_arms(MapPalette.color_of(session.kernel.data, String(card.get("kingdom_code", ""))),
		String(card.get("initial", "")))
	_shield.set_texture(HouseArms.texture_of_house(session.kernel.data, session.kernel.state, house_of_card(session.kernel.data, session.kernel.state, card)))
	# a regiment, and the courier riding with its orders, fly the kingdom's arms
	if String(card.get("kind", "")) in ["army", "courier"]:
		_shield.set_texture(HouseArms.texture_of_kingdom(session.kernel.data, String(card.get("kingdom_code", ""))))
	_title.text = String(card.get("title", ""))
	_subtitle.text = String(card.get("subtitle", ""))
	_subtitle.visible = _subtitle.text != ""
	# A manor's card reads as icons: its painting over the
	# card, its facts as icon + short value with the whole in the tooltip,
	# and what it makes a month. Every other card keeps its fields.
	# The grid is reused across cards, so its column count must be reset
	# per card — a regiment's card asks for fewer, wider pairs.
	_stats.columns = int(card.get("stat_columns", DEFAULT_STAT_COLUMNS))
	_stats.add_theme_constant_override("v_separation", 4)
	var stats: Array = card.get("stats", [])
	# A regiment's facts are named rows under the sections like a province's
	# (AR-4: an icon and a bare figure did not read), below its army.
	var army := String(card.get("kind", "")) == "army"
	if army:
		_fill_army_group(card)
	elif stats.is_empty():
		pass   # the fields below are its facts
	elif _as_rows(card):
		_fill_stat_rows(stats, card.get("rates", []))
	else:
		_fill_stats(stats)
		_fill_rates(card.get("rates", []))
	var painting := CardArt.painting(card)
	_show_painting(painting)
	var known := String(card.get("known", "full"))
	var basic := known in ["basic", "general"]
	var facts: Array = _stat_fields(stats) if army else _worded_fields(session.kernel.data, session.kernel.state, card.get("fields", [])) if stats.is_empty() else []
	# a town's and a province's features, goods and purses are fields under
	# their sections like the rest (AR-4: they sat loose below the card); the
	# manor card keeps its own boxes
	var trade := not basic and known != "courier" and not army and String(card.get("kind", "")) != "manor"
	if trade:
		facts = facts + _trade_fields(card)
	_fill_fields(card, facts)
	if known == "army":
		# an army card is its painting and its icons, and
		# the way to the whole host
		var host := Button.new()
		host.name = "TheHost"
		host.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.card.the_host")
		host.focus_mode = Control.FOCUS_NONE
		host.theme_type_variation = &"CardCommandSmall"
		host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		host.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		host.pressed.connect(func() -> void: host_requested.emit())
		_actions.add_child(host)
	elif known == "courier":
		pass  # a courier's card is his painting and his fields; no land sections
	elif not basic:
		if not trade:
			_fill_boxes(card)
		# A manor's painting is its picture; the map window
		# is for cards without one.
		if painting == "" or UiPalette.load_art(painting) == null:
			_set_preview(card.get("center", Vector2.ZERO))
		_fill_slots(card)
	else:
		# The intel rows above stand in for the hint once there is something
		# to report; only a card with nothing at all still says so.
		_hint.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.card.little_known")
		_hint.visible = (card.get("intel", []) as Array).is_empty()
	_fill_orders(card, known)


## The manor card's features, goods and purses in their own boxes below its rows.
func _fill_boxes(card: Dictionary) -> void:
	var features: Array = card.get("features", [])
	if not features.is_empty():
		_features.add_child(_line(Words.say(session.kernel.data, session.kernel.state, "card.field.features"), &"CardLabel"))
		for key in features:
			_features.add_child(ResourceIcon.create(String(key)))
	var production: Array = card.get("production", [])
	if not production.is_empty():
		_production.add_child(_line(Words.say(session.kernel.data, session.kernel.state, "card.field.production"), &"CardLabel"))
		for i in mini(production.size(), int(session.kernel.data.bal("province_card_max_goods"))):
			var p: Dictionary = production[i]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			if String(p.get("tag", "")) != "":
				row.add_child(ResourceIcon.create(String(p["tag"])))
			row.add_child(_line("%s %s" % [String(p["label"]), _num(float(p["units"]))]))
			_production.add_child(row)
	# One row per sum, never two labels squeezed into one line (user report
	# they wrapped letter by letter).
	for spec in [["wealth", "wealth"], ["town_treasury", "treasury"]]:
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		cell.add_child(ResourceIcon.create(String(spec[0])))
		var text := _line("%s %s" % [
			String((session.kernel.data.resource_icons.get(String(spec[0]), {}) as Dictionary).get("label", spec[1])),
			UiPalette.format_int(roundi(float(card.get(String(spec[1]), 0.0))))])
		text.autowrap_mode = TextServer.AUTOWRAP_OFF
		cell.add_child(text)
		_money.add_child(cell)


## A town's or province's features (named), goods (art, name and units)
## and purses as fields, for the rows of fact_card_sections.csv that name them.
func _trade_fields(card: Dictionary) -> Array:
	var out: Array = []
	var features: Array = card.get("features", [])
	if not features.is_empty():
		# named, not bare glyphs (critic 2026-11-27: never make the player hover)
		var names: Array[String] = []
		for key in features:
			names.append(String((session.kernel.data.resource_icons.get(String(key), {}) as Dictionary).get("label", key)))
		out.append(["features", ", ".join(names)])
	var production: Array = card.get("production", [])
	if not production.is_empty():
		var goods := VBoxContainer.new()
		goods.add_theme_constant_override("separation", 2)
		for i in mini(production.size(), int(session.kernel.data.bal("province_card_max_goods"))):
			var p: Dictionary = production[i]
			var row := HBoxContainer.new()
			row.name = "Good_" + String(p["good"])
			row.add_theme_constant_override("separation", 6)
			if String(p.get("tag", "")) != "":
				var icon := ResourceIcon.create(String(p["tag"]))
				icon.custom_minimum_size = Vector2(STAT_ICON_PX - 2.0, STAT_ICON_PX - 2.0)
				row.add_child(icon)
			row.add_child(_line("%s %s" % [String(p["label"]), _num(float(p["units"]))]))
			goods.add_child(row)
		out.append(["production", "", goods])
	for spec in [["wealth", "wealth"], ["town_treasury", "treasury"]]:
		out.append([String(spec[1]),
			UiPalette.format_int(roundi(float(card.get(String(spec[1]), 0.0))))])
	return out


## The orders the card offers, a button each (the buildings one dropdown).
func _fill_orders(card: Dictionary, known: String) -> void:
	# The orders the card offers stand outside the full/basic split: a foreign
	# manor on the border offers its BUY. The buildings
	# are one dropdown, not a button apiece.
	var builds: Array = []
	for a: Dictionary in card.get("actions", []):
		if String(a["action_code"]) == "MANOR_BUILD":
			builds.append(a)
			continue
		var button := Button.new()
		button.name = String(a["action_code"]) + "_" + String((a["params"] as Dictionary).get("building",
			(a["params"] as Dictionary).get("focus", "")))
		button.text = String(a["label"])
		button.focus_mode = Control.FOCUS_NONE
		button.theme_type_variation = &"CardCommandSmall"
		button.disabled = Words.refuses(a.get("error", ""))
		button.tooltip_text = Words.text(session.kernel.data, session.kernel.state, a.get("error", ""))
		if String(a["action_code"]) == "MANOR_BUY":
			# The full label ("BUY — 1,234 gold from the crown's
			# treasury") ran past two lines of the fixed 240 px column
			# (fix round 1 finding 1): a short button, the whole line as
			# its tooltip when it is not disabled — the BUILD button's
			# own pattern (_add_build_menu below).
			button.text = String(a["label"]).get_slice(" from ", 0)
			if not button.disabled:
				button.tooltip_text = String(a["label"])
		button.text = UiPalette.command_label(button.text)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# The column's width is fixed (CLAUDE.md invariant 10): a long
		# order wraps rather than pushing the column over the map.
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var request := ActionRequest.make(String(a["action_code"]), (a["params"] as Dictionary).duplicate())
		button.pressed.connect(func() -> void: _give_order(request))
		_actions.add_child(button)
		# Foreign land's facts read "—", and the way to learn them stands
		# close by (spec 2026-09-28 §2): the spy is its first order.
		if known == "basic" and String(a["action_code"]) == "SPY_SEND":
			_actions.move_child(button, 0)
	if not builds.is_empty():
		_add_build_menu(builds)
	_set_ask(String(card.get("ask", "")))
	_open_panel()


## The card's facts as rows under short ruled headings (
## AR-4 step 2: CK3 as the reference, not one long grid): the rows of
## data/screens/ui/fact_card_sections.csv that name this card's kind, each a
## CardSection heading over its fields in the table's order; a `list` field's
## items one line each with no label; the letters' rows (`intel`) under the
## `intel` heading; a field no row names last, headed by nothing. Each row is
## its label (top-aligned, as wide as the card's widest label) and its value,
## which takes the rest of the fixed column and wraps.
func _fill_fields(card: Dictionary, field_rows: Array) -> void:
	var kind := String(card.get("kind", ""))
	var intel: Array = card.get("intel", [])
	var placed := {}
	var intel_done := false
	for sec: Dictionary in session.kernel.data.fact_card_sections:
		if not (sec["cards"] as Array).has(kind):
			continue
		if String(sec["section"]) == "intel":
			if not intel.is_empty():
				_section_head(sec)
				_fill_intel(intel)
			intel_done = true
			continue
		var mine: Array = []
		for want: String in sec["fields"]:
			for i in field_rows.size():
				if not placed.has(i) and field_rows[i][0] is String and field_rows[i][0] == want:
					mine.append(field_rows[i])
					placed[i] = true
		if mine.is_empty():
			continue
		var head := _section_head(sec)
		if sec["list"] and mine.size() == 1:
			# how many, so a list longer than the card's fold says so (critic 2026-11-27)
			head.text += " (%d)" % String(mine[0][1]).split(MapObjects.LIST_SEP, false).size()
		for f: Array in mine:
			if not sec["list"]:
				_fields.add_child(_fact_row(f))
				continue
			var items := String(f[1]).split(MapObjects.LIST_SEP, false)
			for n in items.size():
				var item := items[n]
				var l := _line(item)
				l.name = "Item_%d" % n
				l.autowrap_mode = TextServer.AUTOWRAP_OFF
				l.clip_text = true
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				l.tooltip_text = item
				l.mouse_filter = Control.MOUSE_FILTER_PASS
				_fields.add_child(l)
	for i in field_rows.size():
		if not placed.has(i):
			_fields.add_child(_fact_row(field_rows[i]))
	if not intel_done:
		_fill_intel(intel)
	# one label column for the whole card: as wide as its widest label
	var widest := 0.0
	for row in _fields.get_children():
		if row.has_meta("field_label"):
			widest = maxf(widest, (row.get_meta("field_label") as Label).get_minimum_size().x)
	for row in _fields.get_children():
		if row.has_meta("field_label"):
			(row.get_meta("field_label") as Label).custom_minimum_size.x = widest


## A card's stats as fields: [label, text, stat], the label the stat's own or
## its resource_icons.csv row's.
## A card's fields with a message value worded; a field's name kept, a code
## the sections match or a message (WarFolio's conduct rows), worded by
## _field_name; a field's other entries kept.
static func _worded_fields(data: DataRepository, state: GameState, fields: Array) -> Array:
	var out: Array = []
	for f: Array in fields:
		var row := f.duplicate()
		if row.size() > 1:
			row[1] = Words.text(data, state, row[1])
		out.append(row)
	return out


## A field's name in words: a stat's own (its label, else its resource_icons.csv
## row's), a message's, or a code's (`card.field.<code>`).
static func _field_name(data: DataRepository, state: GameState, f: Array) -> String:
	if f.size() >= 3 and f[2] is Dictionary:
		var st: Dictionary = f[2]
		if st.has("label"):
			return Words.text(data, state, st["label"])
		var key := String(st["key"])
		return String((data.resource_icons.get(key, {}) as Dictionary).get("label", key))
	if f[0] is String:
		return Words.text(data, state, Msg.make("card.field." + String(f[0])))
	return Words.text(data, state, f[0])


## A field's code, for its row's node name; "" for a message's.
static func _code(f: Array) -> String:
	return String(f[0]) if f[0] is String else ""


func _stat_fields(stats: Array) -> Array:
	var out: Array = []
	for st: Dictionary in stats:
		var key := String(st["key"])
		out.append([key, Words.text(session.kernel.data, session.kernel.state, st["text"]), st])
	return out


## One field's row; a stat's (a third element) keeps its tooltip on label and
## value and writes a warning in CardWarn.
func _fact_row(f: Array) -> HBoxContainer:
	var data := session.kernel.data
	if f.size() < 3:
		return _field_row(_field_name(data, session.kernel.state, f), _line(String(f[1])), _code(f))
	if f[2] is Control:
		return _field_row(_field_name(data, session.kernel.state, f), f[2], _code(f))
	var st: Dictionary = f[2]
	var key := String(st["key"])
	var tip := Words.text(session.kernel.data, session.kernel.state, st["tooltip"])
	# figures right-aligned in the manor card's face (critic 2026-11-27: the sibling cards are one set)
	var value := _line(String(f[1]), &"CardWarn" if String(st.get("tone", "")) == "warn" else &"CardFigure")
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.name = "Stat_" + key
	value.tooltip_text = tip
	value.mouse_filter = Control.MOUSE_FILTER_PASS
	_stat_cells[key] = value
	var row := _field_row(_field_name(data, session.kernel.state, f), value, _code(f))
	var l: Label = row.get_meta("field_label")
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return row


## The regiment's army, a selection group (spec 2026-11-27-army-groups-design):
## its men, its slowest march (information only) and its members, with SELECT
## and DISBAND; FORM ARMY while 2+ of the crown's land units are selected that
## are not already exactly one army. With the army itself selected the card is
## the ARMY's: its name is the
## title and the regiment shown is named over its own stats below.
func _fill_army_group(card: Dictionary) -> void:
	var group: Dictionary = card.get("group", {})
	# the selection only belongs to the card the map just showed (a card shown otherwise has none)
	var picked: Array = _army_codes if String((_army_entry.get("obj", {}) as Dictionary).get("code", "")) \
		== String(card.get("code", "")) else []
	var mine := picked.filter(func(c: String) -> bool: return ArmyGroups.eligible(session.kernel.data, session.kernel.state, c))
	var same := not group.is_empty() and mine.size() == (group["codes"] as Array).size() \
		and mine.all(func(c: String) -> bool: return (group["codes"] as Array).has(c))
	if mine.size() >= int(session.kernel.data.bal("army_group_min_members")) and not same:
		_army_button("FormArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.form", {"n": mine.size()}), func() -> void:
			var out: Dictionary = await session.ask(&"form_army_group", [mine])
			if not bool(out["ok"]):
				_hint.text = Words.text(session.kernel.data, session.kernel.state, out["error"])
				_hint.visible = true
				return
			_redraw_army(String(card["code"])), _fields)   # at the top, by the selection it acts on (critic 2026-11-27)
	if group.is_empty():
		return
	if same:
		_title.text = String(group["name"])
		_subtitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.army_of", {"name": String((session.kernel.data.kingdoms.get(String(card.get("kingdom_code", "")), {})
			as Dictionary).get("label", ""))})
		_subtitle.visible = true
	var head := _section_head({"section": "army_group", "label": Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.regiments") if same else String(group["name"])})
	head.text += " (%d)" % (group["codes"] as Array).size()
	_fields.add_child(_field_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.men"), _line(UiPalette.format_int(int(group["men"]))), "men"))
	_fields.add_child(_field_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.slowest"), _line(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.km_day", {"km": roundi(float(group["slowest_km"]))})), "slowest"))
	for n in (group["labels"] as Array).size():
		var l := _line(String(group["labels"][n]))
		l.name = "Member_%d" % n
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_fields.add_child(l)
	# its two commands side by side under it, not below the regiment's stats,
	# set apart from the list above and the regiment's block below (critic 2026-11-27)
	_army_gap()
	var row := HBoxContainer.new()
	row.name = "ArmyCommands"
	_fields.add_child(row)
	var codes: Array = group["codes"]
	_army_button("SelectArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.select"), func() -> void: armies_requested.emit(codes), row)
	var id := String(group["id"])
	_army_button("DisbandArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.disband"), func() -> void:
		session.send(&"disband_army_group", [id])
		_redraw_army(String(card["code"])), row)
	if same:
		# the stats below are the clicked regiment's: named, now the title is the army's
		_army_gap()
		_section_head({"section": "army_regiment", "label": String(card.get("title", ""))})


func _army_gap() -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = float(session.kernel.data.bal("ui_card_army_gap_px"))
	_fields.add_child(gap)


## The regiment's card again after its army changed: with the map's selection
## when the map showed it, else alone.
func _redraw_army(code: String) -> void:
	if String((_army_entry.get("obj", {}) as Dictionary).get("code", "")) == code:
		show_entry(_army_entry)
	else:
		show_card(MapObjects.army_card(session.kernel.data, code, session.kernel.state))


func _army_button(node_name: String, text: String, on_press: Callable, into: Control = null) -> void:
	var b := Button.new()
	b.name = node_name
	b.text = UiPalette.command_label(text)
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"CardCommandSmall"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.pressed.connect(on_press)
	(into if into != null else _actions).add_child(b)


func _section_head(sec: Dictionary) -> Label:
	var head := Label.new()
	head.name = "Section_" + String(sec["section"])
	head.text = String(sec["label"])
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.theme_type_variation = &"CardSection"
	_fields.add_child(head)
	return head


## One fact: its label top-aligned beside its value (critic 2026-11-26: a
## label centred against a value of ten lines sat far below where it began).
func _field_row(label: String, value: Control, code := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Field_" + (code if code != "" else label).validate_node_name()
	row.add_theme_constant_override("separation", int(session.kernel.data.bal("ui_card_field_gap_px")))
	var l := _line(label, &"CardStatName")
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.size_flags_horizontal = Control.SIZE_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(l)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(value)
	row.set_meta("field_label", l)
	return row


## What is known through the missive board (spec 2026-09-28 §1): each row
## its label and its text, and — when it came from a letter rather than
## common knowledge — a tag naming the source and the day under the
## estimate, coloured by the column it stands in. A run of facts from one
## letter names it once, under the first (the colour still marks each).
func _fill_intel(intel: Array) -> void:
	var last_tag := ""
	for row: Dictionary in intel:
		var value := _line(String(row["text"]), &"CardText")
		if String(row["tag"]) == "":
			_fields.add_child(_field_row(String(row["label"]), value))
			last_tag = ""
			continue
		var colour := MapPalette.named(session.kernel.data, "intel_" + String(row["column"]))
		value.add_theme_color_override("font_color", colour)  # the report's column, data
		if String(row["tag"]) == last_tag:
			_fields.add_child(_field_row(String(row["label"]), value))
			continue
		last_tag = String(row["tag"])
		var tag := _line(last_tag, &"CardTag")
		tag.add_theme_color_override("font_color", colour)  # the report's column, data
		var cell := VBoxContainer.new()
		cell.name = "Estimate"
		cell.add_theme_constant_override("separation", 0)
		cell.add_child(value)
		cell.add_child(tag)
		_fields.add_child(_field_row(String(row["label"]), cell))


## A window onto the world map around a place, PREVIEW_SPAN native px
## across, drawn from the same terrain mesh as the map (no render exists).
func _set_preview(center: Vector2) -> void:
	_preview.show_place(center)


## A card button's order: through the session to the kernel, which validates and executes it
## and announces the state change; then the card is drawn again.
func _give_order(request: ActionRequest) -> void:
	var result: Dictionary = await session.ask(&"try_execute", [request])
	if not bool(result.get("ok", false)):
		_hint.text = Words.text(session.kernel.data, session.kernel.state, result.get("error", ""))
		_hint.visible = _hint.text != ""
		return
	if request.action_code == "SPY_SEND":
		# A spy is sent from any land card — manor, province or burg — and
		# _shown_manor may be stale from an earlier manor card, so a refresh
		# here would silently swap the shown card for the wrong manor's.
		var outcome: Dictionary = result.get("outcome", {})
		for e: Dictionary in outcome.get("effects", []):
			if String(e.get("metric", "")) == "intel":
				session.publish_news(Words.text(session.kernel.data, session.kernel.state, e["reason"]))
		return
	if _shown_manor >= 0:
		show_manor(_shown_manor)

## One box per slot of a manor card; nothing for cards with no slots.
func _fill_slots(card: Dictionary) -> void:
	var total := int(card.get("slots", 0))
	if total <= 0:
		return
	var demolish: Dictionary = {}
	for a: Dictionary in card.get("slot_actions", []):
		demolish[String(a["building"])] = a
	var filled: Array = []
	for b: String in card.get("buildings", []):
		filled.append({"building": b, "work": false})
	for w: Dictionary in card.get("works", []):
		filled.append({"building": String(w["building"]), "work": true, "days_left": int(w["days_left"]),
			"artisan_pct": int(w.get("artisan_pct", 0))})
	for i in total:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		var box := PanelContainer.new()
		box.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
		box.add_theme_stylebox_override("panel", SLOT_STYLE)
		if i < filled.size():
			var entry: Dictionary = filled[i]
			var code := String(entry["building"])
			box.name = "Slot_" + code
			var icon := ResourceIcon.create("bld_" + code)
			icon.custom_minimum_size = Vector2(SLOT_PX - 8.0, SLOT_PX - 8.0)
			var centre := CenterContainer.new()
			centre.add_child(icon)
			box.add_child(centre)
			var row: Dictionary = session.kernel.data.manor_buildings.get(code, {})
			var label := Words.data_line(session.kernel.data, row, "label") if not row.is_empty() else code
			if bool(entry["work"]):
				# A work in progress is a GHOST of the building 
				#a see-through box with a dashed edge and the
				# building's art faint inside it, until the days are up.
				box.add_theme_stylebox_override("panel", SLOT_WORK_STYLE)
				box.draw.connect(_draw_dashed_edge.bind(box))
				icon.modulate.a = session.kernel.data.bal("ui_slot_work_alpha")
				var days := Label.new()
				days.name = "Days"
				days.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.slot.days_short", {"days": int(entry["days_left"])})
				days.theme_type_variation = &"CardSmall"
				days.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				column.add_child(box)
				column.add_child(days)
				var artisan_pct := int(entry.get("artisan_pct", 0))
				box.tooltip_text = Words.say(session.kernel.data, session.kernel.state, "ui.map.slot.building_artisans", {"name": label, "n": int(entry["days_left"]), "pct": artisan_pct}) if artisan_pct > 0 else Words.say(session.kernel.data, session.kernel.state, "ui.map.slot.building", {"name": label, "n": int(entry["days_left"])})
			elif (card.get("idle", {}) as Dictionary).has(code):
				# An idle building (LEDGER M5: its inputs went unpaid) is its
				# art dimmed with the word under it, like a work's days, and
				# why in the tooltip ("idle: no iron").
				var why := String(card["idle"][code])
				icon.modulate.a = session.kernel.data.bal("ui_slot_idle_alpha")
				var word := Label.new()
				word.name = "Idle"
				word.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.slot.idle")
				word.theme_type_variation = &"CardWarn"
				word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				word.tooltip_text = why
				word.mouse_filter = Control.MOUSE_FILTER_PASS
				column.add_child(box)
				column.add_child(word)
				box.tooltip_text = "%s — %s" % [label, why]
			else:
				column.add_child(box)
				box.tooltip_text = label
			if demolish.has(code):
				var a: Dictionary = demolish[code]
				var cross := Button.new()
				cross.name = "DEMOLISH_" + code
				cross.text = "x"
				cross.focus_mode = Control.FOCUS_NONE
				cross.theme_type_variation = &"CardCross"
				cross.custom_minimum_size = Vector2(SLOT_PX, 0)
				cross.tooltip_text = String(a["label"]) if not Words.refuses(a.get("error", "")) else Words.text(session.kernel.data, session.kernel.state, a["error"])
				cross.disabled = Words.refuses(a.get("error", ""))
				var request := ActionRequest.make("MANOR_DEMOLISH", (a["params"] as Dictionary).duplicate())
				cross.pressed.connect(func() -> void: _give_order(request))
				column.add_child(cross)
		else:
			box.name = "Slot_empty_%d" % i
			var plus := Label.new()
			plus.text = "+"
			plus.theme_type_variation = &"CardPlus"
			plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			box.add_child(plus)
			box.tooltip_text = Words.say(session.kernel.data, session.kernel.state, "ui.map.slot.empty")
			column.add_child(box)
		_slots.add_child(column)

## The buildings the manor may raise, as ONE dropdown:
## each entry its art, name, civil cost and days; one still waiting on a
## building it needs is disabled with the reason as its tooltip, the others
## say what they yield. BUILD gives the chosen one.
func _add_build_menu(builds: Array) -> void:
	var row := VBoxContainer.new()
	row.name = "BuildRow"
	row.add_theme_constant_override("separation", 4)
	var menu := OptionButton.new()
	menu.name = "BuildMenu"
	menu.focus_mode = Control.FOCUS_NONE
	menu.theme_type_variation = &"CardMenu"
	menu.get_popup().theme_type_variation = &"CardMenuPopup"
	menu.clip_text = true
	# An OptionButton is as wide as its longest entry unless told otherwise,
	# and "Stonecutter — 150 civil, 40d" pushed the fixed column over the map
	# (CLAUDE.md invariant 10): it takes the column's width and clips instead.
	menu.fit_to_longest_item = false
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var first_ok := -1
	for i in builds.size():
		var a: Dictionary = builds[i]
		var code := String((a["params"] as Dictionary)["building"])
		var text := String(a["label"]).trim_prefix("BUILD ")
		var tex := ResourceIcon.texture_of("bld_" + code)
		if tex != null:
			menu.add_icon_item(tex, text, i)
		else:
			menu.add_item(text, i)
		menu.set_item_metadata(i, a)
		var err := Words.text(session.kernel.data, session.kernel.state, a.get("error", ""))
		menu.set_item_disabled(i, err != "")
		menu.set_item_tooltip(i, err if err != "" else building_tooltip(session.kernel.data, code))
		if err == "" and first_ok < 0:
			first_ok = i
	var go := Button.new()
	go.name = "BuildButton"
	go.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.build")
	go.focus_mode = Control.FOCUS_NONE
	go.theme_type_variation = &"CardCommandSmall"
	go.text = UiPalette.command_label(go.text)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sync := func(index: int) -> void:
		var chosen: Dictionary = menu.get_item_metadata(index) if index >= 0 else {}
		var err := Words.text(session.kernel.data, session.kernel.state, chosen.get("error", "")) if not chosen.is_empty() else Words.say(session.kernel.data, session.kernel.state, "ui.map.nothing_to_build")
		go.disabled = chosen.is_empty() or err != ""
		go.tooltip_text = err if err != "" else building_tooltip(session.kernel.data, String((chosen["params"] as Dictionary)["building"]))
	menu.item_selected.connect(sync)
	menu.select(first_ok if first_ok >= 0 else 0)
	sync.call(menu.selected)
	go.pressed.connect(func() -> void:
		if menu.selected < 0:
			return
		var chosen: Dictionary = menu.get_item_metadata(menu.selected)
		if not chosen.is_empty() and not Words.refuses(chosen.get("error", "")):
			_give_order(ActionRequest.make("MANOR_BUILD", (chosen["params"] as Dictionary).duplicate())))
	row.add_child(menu)
	row.add_child(go)
	_actions.add_child(row)
	_build_menu = menu
	_build_button = go


## What a building yields once it stands, for its menu entry and button:
## "Mill — +6 grain a month, tax +5%, output +15%, +2 civil goods a month".
static func building_tooltip(data: DataRepository, code: String) -> String:
	var row: Dictionary = data.manor_buildings.get(code, {})
	var parts: Array = []
	var units := int(float(row.get("produce_units", 0)))
	var good := String(row.get("produce_good", ""))
	if units > 0 and good != "":
		parts.append(Msg.make("ui.map.yield.produce", {"units": units,
			"good": String(data.world_row("economy", "goods", good).get("label", good)).to_lower()}))
	var pct := func(key: String) -> int: return roundi(float(row.get(key, 0)) * 100.0)
	if pct.call("tax_bonus") != 0:
		parts.append(Msg.make("ui.map.yield.tax", {"pct_signed": pct.call("tax_bonus")}))
	if pct.call("output_bonus") != 0:
		parts.append(Msg.make("ui.map.yield.output", {"pct_signed": pct.call("output_bonus")}))
	if float(row.get("defence_bonus", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.defence", {"value_signed": int(float(row.get("defence_bonus", 0)))}))
	if float(row.get("gold_per_tick", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.gold", {"gold_signed": int(float(row.get("gold_per_tick", 0)))}))
	if float(row.get("grain_per_tick", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.civil", {"units_signed": int(float(row.get("grain_per_tick", 0)))}))
	if float(row.get("church_bonus", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.church", {"value_tenths": roundi(float(row.get("church_bonus", 0)) * 10.0)}))
	if float(row.get("contentment_per_tick", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.contentment", {"value_tenths": roundi(float(row.get("contentment_per_tick", 0)) * 10.0)}))
	if float(row.get("unrest_per_tick", 0)) != 0.0:
		parts.append(Msg.make("ui.map.yield.unrest", {"value_tenths": roundi(float(row.get("unrest_per_tick", 0)) * 10.0)}))
	var needs: Array = []
	for p in ManorBuildings.building_prereqs(data, code):
		needs.append(Words.data_line(data, data.manor_buildings.get(p, {"label": p}), "label").to_lower())
	var name := Words.data_line(data, row, "label") if not row.is_empty() else code
	var text := Words.say(data, null, "ui.map.yield.line", {"name": name, "items": parts}) if not parts.is_empty() else Words.say(data, null, "ui.map.yield.none", {"name": name})
	if not needs.is_empty():
		text += Words.say(data, null, "ui.map.yield.needs", {"items": needs})
	return text


## The dashed edge of a work's ghost box, in the accent at three quarters.
func _draw_dashed_edge(box: Control) -> void:
	var r := Rect2(Vector2(1.0, 1.0), box.size - Vector2(2.0, 2.0))
	var ink := Color(UiPalette.GOLD, 0.75)
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		box.draw_dashed_line(corners[i], corners[(i + 1) % 4], ink, 1.5, 4.0)


func _clear() -> void:
	for box in [_fields, _stats, _rates, _slots, _features, _production, _money, _lines, _actions]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	_stat_cells.clear()
	_build_menu = null
	_build_button = null
	_painting_box.visible = false
	_painting.texture = null
	_painting_source = null
	_hint.visible = false
	_hint.text = ""
	_preview.visible = false


## The painted estate over the card, when the card names one and it is on
## disk; the box is hidden otherwise.
func _show_painting(path: String) -> void:
	var tex: Texture2D = UiPalette.load_art(path) if path != "" else null
	_painting_source = tex
	_painting.texture = tex
	_painting_box.visible = tex != null
	_fit_painting()


func _process(_delta: float) -> void:
	if _scroll_fade == null or _scroll == null:
		return
	var d := session.kernel.data.bal("ui_card_scroll_fade_px")
	var bar := _scroll.get_v_scroll_bar()
	var more := bar.visible and _scroll.scroll_vertical < int(bar.max_value - bar.page) - 1
	_scroll_fade.visible = d > 0.0 and more and _scroll.is_visible_in_tree()
	if not _scroll_fade.visible:
		return
	var w := _scroll.size.x - (bar.size.x if bar.visible else 0.0)
	var at := _scroll.global_position + Vector2(0.0, _scroll.size.y - d)
	if _scroll_fade.global_position != at or _scroll_fade.size != Vector2(w, d):
		_scroll_fade.global_position = at
		_scroll_fade.size = Vector2(w, d)
		_scroll_fade.queue_redraw()


## Four soft edges in the card's own colour, `ui_manor_painting_fade_px` deep.
func _draw_painting_fade(on: Control) -> void:
	var d := session.kernel.data.bal("ui_manor_painting_fade_px")
	var r := Rect2(Vector2.ZERO, on.size)
	if d <= 0.0:
		# Framed like the audience window's portrait: a gilt hairline.
		on.draw_rect(r.grow(-0.5), UiPalette.BORDER_GOLD, false, 1.0)
		return
	var solid := UiPalette.card_ground(self)
	var clear := Color(solid, 0.0)
	var quads := [
		[r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + d), Vector2(r.position.x, r.position.y + d), true],
		[Vector2(r.position.x, r.end.y - d), Vector2(r.end.x, r.end.y - d), r.end, Vector2(r.position.x, r.end.y), false],
	]
	for q: Array in quads:
		var top_solid: bool = q[4]
		on.draw_polygon(PackedVector2Array([q[0], q[1], q[2], q[3]]), PackedColorArray(
			[solid, solid, clear, clear] if top_solid else [clear, clear, solid, solid]))
	on.draw_polygon(PackedVector2Array([r.position, Vector2(r.position.x + d, r.position.y),
		Vector2(r.position.x + d, r.end.y), Vector2(r.position.x, r.end.y)]),
		PackedColorArray([solid, clear, clear, solid]))
	on.draw_polygon(PackedVector2Array([Vector2(r.end.x - d, r.position.y), Vector2(r.end.x, r.position.y),
		r.end, Vector2(r.end.x - d, r.end.y)]), PackedColorArray([clear, solid, solid, clear]))


## The painting cut to its scene (second critique: a third
## of the card, a third of it bare paper, pushed the facts below the fold):
## a band `ui_manor_painting_aspect` wide to 1 high, centred
## `ui_manor_painting_focus_y` down the picture where the estates stand, and
## never more than `ui_manor_painting_max_share` of the card. Was a third of
## the card's height.
func _fit_painting() -> void:
	if _painting_box == null:
		return
	var aspect := maxf(session.kernel.data.bal("ui_manor_painting_aspect"), 0.5)
	var w := _painting_box.size.x if _painting_box.size.x > 0.0 else size.x
	var h := minf(w / aspect, size.y * session.kernel.data.bal("ui_manor_painting_max_share"))
	_painting_box.custom_minimum_size = Vector2(0.0, maxf(h, 72.0))
	if _painting_source == null:
		return
	var tw := float(_painting_source.get_width())
	var th := float(_painting_source.get_height())
	var band := minf(th, tw / aspect)
	var y0 := clampf(th * session.kernel.data.bal("ui_manor_painting_focus_y") - band * 0.5, 0.0, th - band)
	var atlas := _painting.texture as AtlasTexture
	if atlas == null or atlas.atlas != _painting_source:
		atlas = AtlasTexture.new()
		atlas.atlas = _painting_source
		_painting.texture = atlas
	atlas.region = Rect2(0.0, y0, tw, band)


## Two facts a row: an icon (its tooltip the whole fact) and a short value
## that clips rather than widen the fixed column.
func _fill_stats(stats: Array) -> void:
	for st: Dictionary in stats:
		var key := String(st["key"])
		var tip := Words.text(session.kernel.data, session.kernel.state, st["tooltip"])
		var icon := ResourceIcon.create(key)
		icon.name = "StatIcon_" + key
		icon.custom_minimum_size = Vector2(STAT_ICON_PX, STAT_ICON_PX)
		# ResourceIcon sets its own tooltip when it enters the tree; the card's
		# is the fuller one, so it goes on after.
		icon.ready.connect(func() -> void: icon.tooltip_text = tip, CONNECT_ONE_SHOT)
		icon.tooltip_text = tip
		var value := Label.new()
		value.name = "Stat_" + key
		value.text = Words.text(session.kernel.data, session.kernel.state, st["text"])
		# a warning fact (a broken or cut supply line) in the card's warning ink
		value.theme_type_variation = &"CardWarn" if String(st.get("tone", "")) == "warn" else &"CardValue"
		value.clip_text = true
		value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.custom_minimum_size = Vector2(56, 0)
		value.mouse_filter = Control.MOUSE_FILTER_PASS
		value.tooltip_text = tip
		_stats.add_child(icon)
		_stats.add_child(value)
		_stat_cells[key] = value


## Whether a card's facts are laid out as named rows: a manor's, when the
## balance asks for it (ui_manor_card_rows).
func _as_rows(card: Dictionary) -> bool:
	return String(card.get("kind", "")) == "manor" \
		and session.kernel.data.bal("ui_manor_card_rows") > 0.0 \
		and not session.kernel.data.manor_card_sections.is_empty()


## The manor's facts as NAMED rows in the sections of
## data/screens/ui/manor_card_sections.csv: a muted small-capitals heading over a faint
## rule, then a row a fact — its art, its name, its value on the right, the
## whole fact in the tooltip — and the goods it makes under the section that
## asks for them. A fact no section names falls to the last.
func _fill_stat_rows(stats: Array, rates: Array) -> void:
	_stats.columns = 1
	# Rows sit tighter than the icon grid did: more of the card above the fold.
	_stats.add_theme_constant_override("v_separation", 1)
	var sections: Array = session.kernel.data.manor_card_sections
	var placed := {}
	var by_section: Array = []
	for sec: Dictionary in sections:
		var mine: Array = []
		for want: String in sec["keys"]:
			for st: Dictionary in stats:
				var key := String(st["key"])
				if placed.has(key):
					continue
				if key == want or (want.ends_with("_") and key.begins_with(want)):
					mine.append(st)
					placed[key] = true
		by_section.append(mine)
	for st: Dictionary in stats:
		if not placed.has(String(st["key"])):
			(by_section[by_section.size() - 1] as Array).append(st)
	for i in sections.size():
		var sec: Dictionary = sections[i]
		var mine: Array = by_section[i]
		var show_rates: bool = sec["rates"] and not rates.is_empty()
		if show_rates:
			# The goods rows carry what these rows would repeat 
			#each good's tooltip names its worth and pool.
			var dropped: Array = sec.get("drop_if_rates", [])
			mine = mine.filter(func(st: Dictionary) -> bool: return not dropped.has(String(st["key"])))
		if mine.is_empty() and not show_rates:
			continue
		var head := Label.new()
		head.name = "Section_" + String(sec["section"])
		head.text = String(sec["label"])
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.theme_type_variation = &"CardSection"
		_stats.add_child(head)
		var per_month: bool = sec.get("per_month", false)
		for st: Dictionary in mine:
			_stats.add_child(_stat_row(st, per_month))
		if show_rates:
			var box := VBoxContainer.new()
			box.name = "SectionRates"
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.add_theme_constant_override("separation", 2)
			_stats.add_child(box)
			_fill_rates(rates, box, false, per_month)


## One named fact: art, name, value right-aligned in tabular figures. Under a
## heading that says it is a month's (`per_month`), the value drops its /mo.
func _stat_row(st: Dictionary, per_month := false) -> HBoxContainer:
	var key := String(st["key"])
	var tip := Words.text(session.kernel.data, session.kernel.state, st["tooltip"])
	var row := HBoxContainer.new()
	row.name = "Row_" + key
	# A one-column grid sizes its column to the widest child's MINIMUM: the
	# row has to ask to fill it, or the value is squeezed to one letter.
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	var icon := ResourceIcon.create(key)
	icon.name = "StatIcon_" + key
	icon.custom_minimum_size = Vector2(STAT_ICON_PX, STAT_ICON_PX)
	icon.ready.connect(func() -> void: icon.tooltip_text = tip, CONNECT_ONE_SHOT)
	icon.tooltip_text = tip
	# The art is optional here (ui_manor_row_icons): the name already says it.
	icon.visible = session.kernel.data.bal("ui_manor_row_icons") > 0.0
	icon.custom_minimum_size = Vector2(STAT_ICON_PX - 2.0, STAT_ICON_PX - 2.0)
	row.add_child(icon)
	var name_l := Label.new()
	name_l.text = String((session.kernel.data.resource_icons.get(key, {}) as Dictionary).get("label", key))
	if key.begins_with("weather_"):
		name_l.text = Words.say(session.kernel.data, session.kernel.state, "card.field.weather")
	name_l.theme_type_variation = &"CardStatName"
	name_l.custom_minimum_size = Vector2(session.kernel.data.bal("ui_manor_row_label_px"), 0)
	name_l.mouse_filter = Control.MOUSE_FILTER_PASS
	name_l.tooltip_text = tip
	row.add_child(name_l)
	var value := Label.new()
	value.name = "Stat_" + key
	var stat_text := Words.text(session.kernel.data, session.kernel.state, st["text"])
	value.text = stat_text.trim_suffix("/mo") if per_month else stat_text
	value.theme_type_variation = &"CardWarn" if String(st.get("tone", "")) == "warn" else &"CardFigure"
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.clip_text = true
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.mouse_filter = Control.MOUSE_FILTER_PASS
	value.tooltip_text = tip
	row.add_child(value)
	_stat_cells[key] = value
	return row


## What the manor makes a month (the rate of every
## product): one row a good — its art in its category's colour, its name,
## and "+N / mo", the tooltip adding what the units are worth and to which
## pool they go. Under a heading that says it is a month's (`per_month`) the
## rate is the bare figure in the same ink and face as the rows above it
## ("217/mo" beside a green "+217 / mo" was two formats).
func _fill_rates(rates: Array, into: VBoxContainer = null, headed := true, per_month := false) -> void:
	if rates.is_empty():
		return
	var target := into if into != null else _rates
	if headed:
		target.add_child(_line(Words.say(session.kernel.data, session.kernel.state, "ui.map.card.output_month"), &"CardLabel"))
	for r: Dictionary in rates:
		var good := String(r["good"])
		var tip := Words.say(session.kernel.data, session.kernel.state, "ui.map.card.rate_tip", {"name": String(r["label"]),
			"units": int(r["units"]), "gold": int(r["gold"]), "pool_name": String(r["pool"])})
		var row := HBoxContainer.new()
		row.name = "Rate_" + good
		row.add_theme_constant_override("separation", 6)
		# The good's colour icon when it is installed (every
		# icon on the card is game art); else the map's grey art in its
		# category's colour.
		var icon_path := CardArt.good_icon(good)
		var coloured: Texture2D = UiPalette.load_art(icon_path) if icon_path != "" else null
		var tex: Texture2D = coloured
		var mark_path := CardArt.good_mark(good)
		if tex == null and mark_path != "":
			tex = UiPalette.load_art(mark_path)
		if tex != null:
			var pic := TextureRect.new()
			pic.texture = tex
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			pic.custom_minimum_size = Vector2(STAT_ICON_PX, STAT_ICON_PX) - (Vector2(2, 2) if per_month else Vector2.ZERO)
			if coloured == null:
				pic.modulate = ManorBadges.tag_color(session.kernel.data, String(r.get("tag", "")))
			pic.mouse_filter = Control.MOUSE_FILTER_PASS
			pic.tooltip_text = tip
			row.add_child(pic)
		else:
			var glyph := ResourceIcon.create("tag_" + String(r.get("tag", "")))
			glyph.custom_minimum_size = Vector2(STAT_ICON_PX, STAT_ICON_PX)
			row.add_child(glyph)
		var name_l := Label.new()
		name_l.text = String(r["label"])
		# Under a per-month heading the good is one more named row: the rows'
		# muted name and their art's size, so the column lines up.
		name_l.theme_type_variation = &"CardStatName" if per_month else &"CardValue"
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		name_l.tooltip_text = tip
		row.add_child(name_l)
		var rate_l := Label.new()
		rate_l.name = "Rate"
		if per_month:
			rate_l.text = UiPalette.format_int(int(r["units"]))
			rate_l.theme_type_variation = &"CardFigure"
		else:
			rate_l.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.card.rate_short", {"units": int(r["units"])})
			rate_l.theme_type_variation = &"CardGood"
		rate_l.mouse_filter = Control.MOUSE_FILTER_PASS
		rate_l.tooltip_text = tip
		row.add_child(rate_l)
		target.add_child(row)


func _set_ask(ask: String) -> void:
	_ask_text = ask
	_ask.visible = ask_enabled and ask != ""


## One line of the card in a theme kind (CardText the body, CardLabel a
## label), written in whichever ink the column's theme gives it.
func _line(text: String, kind: StringName = &"CardText") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = kind
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func _num(v: float) -> String:
	return str(int(v)) if v == floorf(v) else "%.2f" % v


## Test seams.
func shield() -> HeraldicShield:
	return _shield

func title_label() -> Label:
	return _title


func subtitle_label() -> Label:
	return _subtitle


func fields() -> GridContainer:
	return _fields


func features_row() -> HBoxContainer:
	return _features


func production_box() -> VBoxContainer:
	return _production


func preview() -> TerrainPreview:
	return _preview


func rows() -> VBoxContainer:
	return _lines


func hint_label() -> Label:
	return _hint


func ask_button() -> Button:
	return _ask


func close_button() -> Button:
	return _close


func actions_box() -> VBoxContainer:
	return _actions

## Test seams for the manor card's face.
func stat_text(key: String) -> String:
	return String((_stat_cells[key] as Label).text) if _stat_cells.has(key) else ""

func stat_tooltip(key: String) -> String:
	return String((_stat_cells[key] as Label).tooltip_text) if _stat_cells.has(key) else ""

func build_menu() -> OptionButton:
	return _build_menu

func build_button() -> Button:
	return _build_button

## The building codes the dropdown offers, in its order.
func build_menu_codes() -> Array:
	var out: Array = []
	if _build_menu == null:
		return out
	for i in _build_menu.item_count:
		out.append(String(((_build_menu.get_item_metadata(i) as Dictionary)["params"] as Dictionary)["building"]))
	return out

## Choose a building in the dropdown as a player would; false when it is not
## offered or cannot be built yet.
func select_build(code: String) -> bool:
	var i := build_menu_codes().find(code)
	if i < 0 or _build_menu.is_item_disabled(i):
		return false
	_build_menu.select(i)
	_build_menu.item_selected.emit(i)
	return true

func stats_grid() -> GridContainer:
	return _stats

## Where the output rows are: under the section that asks for them when the
## card is laid out as rows, else the card's own box.
func rates_box() -> VBoxContainer:
	var in_section := _stats.get_node_or_null("SectionRates") as VBoxContainer
	return in_section if in_section != null else _rates

func painting_box() -> Control:
	return _painting_box

func painting_texture() -> Texture2D:
	return _painting_source

func slots_row() -> HBoxContainer:
	return _slots

func shown_manor() -> int:
	return _shown_manor

func shown_province() -> String:
	return _shown_province
