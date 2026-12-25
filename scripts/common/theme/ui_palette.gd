class_name UiPalette
extends RefCounted
## Single source of UI colors, shared styles, and chrome art. Screens own their structure; every color, panel style,
## and the map backdrop come from here. Stateless statics on purpose - no
## autoload, no tree presence needed.
##
## The dark theme: light parchment ink on dark leather cards, a
## gold accent for headers and names, and the ornament drawn in gold.

const BG_SCREEN := Color("0f0d0b")     # the desk behind the panels
const PANEL_BG := Color("1f1a15")      # panel body — dark leather
const CHIP_BG := Color("2d251d")       # buttons, trait chips
const CHIP_HOVER := Color("342a20")    # a button under the cursor
const CHIP_PRESSED := Color("3c3024")  # a button held or lit
const INPUT_BG := Color("15110d")      # text inputs, sunk into the card
const TROUGH := Color("14110d")        # the empty part of a bar
const GOLD := Color("e0bb6a")          # ACCENT: headers, names, dates
const BORDER_GOLD := Color("a88a4c")   # thin panel/button trim
const TEXT_SOFT := Color("eee3cb")     # body ink
const TEXT_MUTED := Color("bfae8f")    # secondary text, labels
const TEXT_DIM := Color("8a7d68")      # de-emphasized hints
const POSITIVE := Color("7fcf6e")      # metric gains, opinion up
const NEGATIVE := Color("ec6f5e")      # metric losses, opinion down
## Translucent ground: the screen stays visible through it.
const GLASS_BG := Color(0.09, 0.075, 0.06, 0.9)
## Softer glass for the always-on bottom news strip: the ticker is
## transparent, the screen stays visible under it.
const GLASS_BG_SOFT := Color(0.09, 0.075, 0.06, 0.72)
## The quiet edge of a panel or chip, under the gold trim's weight.
const EDGE := Color("4b3e30")

## Per-skill bar colors (diplomacy green, martial red, stewardship gold,
## intrigue purple, admin/learning blue), light enough to read on the dark card.
const SKILL_COLORS := {
	"sk_diplomacy": Color("7fcf6e"), "sk_martial": Color("ec6f5e"),
	"sk_steward": Color("e6b43a"), "sk_intrigue": Color("a383ee"),
	"sk_admin": Color("5aa2ec"),
}
const SKILL_MAX := 20.0  # CharacterFactory clamps skills to 0..20

## The look's own tables (DataRepository.load_look: palettes, fonts and the
## ui_* balance values), loaded once. The look is the same for every session,
## so it is read here and not from a session: static helpers have no node to
## find one from, and the @tool look classes draw the same scenes in the
## editor. A test that changes a look value changes it here.
static func data() -> DataRepository:
	if __look == null:
		__look = DataRepository.load_look("res://data")
	return __look

static var __look: DataRepository = null

## A gain, a rising opinion (chart_palette.csv positive; POSITIVE the fallback).
static func good_color() -> Color:
	return _chart_or("positive", POSITIVE)

## A loss, a falling opinion, unrest past its mark (chart_palette.csv negative).
static func bad_color() -> Color:
	return _chart_or("negative", NEGATIVE)

static func _chart_or(key: String, fallback: Color) -> Color:
	if data() != null:
		var hex := String(data().chart_palette.get(key, ""))
		if hex != "":
			return Color(hex)
	return fallback

## The ground a card is drawn on: the war table's paper when an ancestor is a
## paper column (meta "paper_ground"), else the leather (PANEL_BG) — for fades
## that melt a card's edge into what lies under it.
static func card_ground(n: Node) -> Color:
	var p := n
	while p != null:
		if p.has_meta("paper_ground"):
			return p.get_meta("paper_ground")
		p = p.get_parent()
	return PANEL_BG

## A WAR TABLE colour from data/screens/ui/ui_table_palette.csv (#rrggbb or #rrggbbaa).
static func table_color(key: String, fallback := Color.MAGENTA) -> Color:
	if data() != null:
		var hex := String(data().ui_table_palette.get(key, ""))
		if hex != "":
			return Color(hex)
	return fallback

## The INK a left-column card writes in, by role: the column is paper, so dark
## ink (ui_table_palette.csv). Roles: soft (body), muted (labels), dim (hints),
## accent (names, the title), rubric (section headers), track / fill (a bar),
## good / bad.
static func ink(role: String) -> Color:
	match role:
		"muted": return table_color("ink_muted", TEXT_MUTED)
		"dim": return table_color("ink_dim", TEXT_DIM)
		"accent", "rubric": return table_color("rubric", GOLD)
		"track": return table_color("track", TROUGH)
		"fill": return table_color("fill", GOLD)
		"good": return table_color("good", POSITIVE)
		"bad": return table_color("bad", NEGATIVE)
	return table_color("ink", TEXT_SOFT)

## A skill's colour: data/screens/ui/chart_palette.csv skill_<key> (the
## colours are data, muted to the heraldic set), SKILL_COLORS the fallback.
static func skill_color(sk: String) -> Color:
	return _chart_or("skill_" + sk, SKILL_COLORS.get(sk, TEXT_MUTED))

## Dossier SKILLS-tab tool colors: the accent for a
## seat's kingdom operations, teal for person-to-person tools, so the two
## kinds read apart at a glance.
const TOOL_KINGDOM := GOLD
const TOOL_PERSONAL := Color("4cc3b0")

## OFL-licensed faces (assets/fonts/, licenses alongside), divided by job.
## Which file plays which role is its FontVariation (see role_font below):
## Crimson Pro for everything read, Alegreya SC
## for headers and tabs, and the blackletter only for titles. These paths are
## used only when a role's file is missing.
const TITLE_FONT_PATH := "res://assets/fonts/UnifrakturMaguntia-Book.ttf"
const TAB_FONT_PATH := "res://assets/fonts/CinzelDecorative-Regular.ttf"
const CONTENT_FONT_PATH := "res://assets/fonts/Cinzel.ttf"
const MAP_FONT_PATH := "res://assets/fonts/Cinzel.ttf"
const BODY_FONT_SIZE := 18
## The conversation transcript.
const DIALOGUE_FONT_SIZE := 18
## Blackletter reads a size smaller than a Roman face at the same px, so
## every header and tab is drawn this much larger than its caller asks.
const TITLE_SIZE_SCALE := 1.2
const LINE_SPACING := 0

## Flat bar styles for attribute/opinion bars (no chip margins).
static func bar_fill(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(3)
	return style

static func bar_bg() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = TROUGH
	style.border_color = EDGE
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style

static var art_cache: Dictionary = {}

## Rounded corners on the chips, in design px. Tight: the frames are cut, not pillowed.
const CHIP_RADIUS := 3

static func bal_or(key: String, fallback: float) -> float:
	if data() == null or not data().balance.has(key):
		return fallback
	return data().bal(key)

## A tab without a box (a boxed tab
## inside the bar's own rules is a frame inside a frame): the word alone, a
## gold rule under it on hover, a thicker one while it is lit.
static func flat_tab(button: Button, size: int, pad := 10.0) -> void:
	style_tab(button, size)
	var looks := {}
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0, 0, 0, 0)
		box.content_margin_left = pad
		box.content_margin_right = pad
		box.content_margin_top = 4.0
		box.content_margin_bottom = 4.0
		looks[state] = box
	(looks["hover"] as StyleBoxFlat).border_color = Color(GOLD, 0.45)
	(looks["hover"] as StyleBoxFlat).border_width_bottom = 1
	for lit: String in ["pressed", "hover_pressed"]:
		(looks[lit] as StyleBoxFlat).border_color = GOLD
		(looks[lit] as StyleBoxFlat).border_width_bottom = 2
	for state: String in looks:
		button.add_theme_stylebox_override(state, looks[state])
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", TEXT_MUTED)
	button.add_theme_color_override("font_hover_color", GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_hover_pressed_color", GOLD)

## A COMMAND ("Start Game", "Ask the Council", "Wave Them On"): a verb the player gives —
## as against an option or reply, which is a sentence he says and stays in
## the book face — is set in the tab's tracked small capitals, in title case
## whatever case it was written in. `size` 0 keeps the button's size.
## ui_command_style 0 leaves every button as it was written.
static func command_button(button: Button, size: int = 0) -> void:
	if data() != null and data().bal("ui_command_style") <= 0.0:
		return
	if size > 0:
		button.add_theme_font_size_override("font_size", size)
	var font := tab_font()
	if font != null:
		button.add_theme_font_override("font", font)
	button.text = command_text(button.text)

## A command's words as the command style writes them (a scene's button
## already wears its face; this is only the text).
static func command_label(text: String) -> String:
	if data() != null and data().bal("ui_command_style") <= 0.0:
		return text
	return command_text(text)

## "ASK THE COUNCIL" / "ask the council" -> "Ask the Council"; "BUY — 3508
## gold" -> "Buy — 3,508 Gold"; a word with a figure in it ("20g", "5d") is
## left as written but for its grouping, and so is a word with Chinese in it
## ("召集Harrow家族").
static func command_text(text: String) -> String:
	var small := ["of", "the", "and", "a", "an", "as", "by", "in", "on", "to", "at", "or", "for", "from", "with"]
	var words := text.split(" ")
	for i in words.size():
		var w: String = words[i]
		if w == "":
			continue
		if w.is_valid_int():
			words[i] = format_int(w.to_int())
			continue
		var as_written := false
		for c in w:
			# a figure with its unit ("20g"), or Chinese (from U+2E80 on), which
			# has no title case and no spaces round the Latin names inside it
			if (c >= "0" and c <= "9") or c.unicode_at(0) >= 0x2E80:
				as_written = true
				break
		if as_written:
			continue
		var lw := w.to_lower()
		# A small word stays small but first and last (title case).
		var inner := i > 0 and i < words.size() - 1
		words[i] = lw if inner and small.has(lw) else lw.substr(0, 1).to_upper() + lw.substr(1)
	return " ".join(words)

## An option as CK3 draws one: a full-width dark bar, text from the left,
## a gold rule down its left edge that brightens and thickens under the
## cursor.
static func option_button(button: Button) -> void:
	var rest := chip_style(Color("241d17"), EDGE)
	var hover := chip_style(CHIP_HOVER, GOLD)
	var pressed := chip_style(CHIP_PRESSED, GOLD)
	for box: StyleBoxFlat in [rest, hover, pressed]:
		box.content_margin_left = 14.0
		box.content_margin_right = 12.0
		box.content_margin_top = 7.0
		box.content_margin_bottom = 7.0
	rest.border_width_left = 3
	rest.border_color = Color(BORDER_GOLD, 0.7)
	hover.border_width_left = 5
	pressed.border_width_left = 5
	button.add_theme_stylebox_override("normal", rest)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", TEXT_SOFT)
	button.add_theme_color_override("font_hover_color", GOLD)

static func chip_style(bg: Color = CHIP_BG, border: Color = EDGE) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(CHIP_RADIUS)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style

## Loads a texture, preferring the import pipeline (exported builds pack only
## imported resources) with a raw-file fallback for art dropped in without an
## editor import yet and for headless runs. Cached; null when absent.
static func load_art(path: String) -> Texture2D:
	if art_cache.has(path):
		_art_lru.erase(path)
		_art_lru.append(path)
		return art_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null:
			tex = ImageTexture.create_from_image(img)
	art_cache[path] = tex
	_keep_art(path, tex)
	return tex


## The art load_art keeps, least recently asked first, and its bytes: every
## portrait, painting and icon of a session is ~330 MB of video memory if
## all are kept. Past ui_art_cache_mb the oldest go; one
## still on screen lives on through its own references, and asked again it
## is loaded again.
static var _art_lru: Array[String] = []
static var _art_bytes: Dictionary = {}
static var _art_total := 0


static func _keep_art(path: String, tex: Texture2D) -> void:
	var bytes := tex.get_width() * tex.get_height() * 4 if tex != null else 0
	_art_total += bytes - int(_art_bytes.get(path, 0))  # counted once, though it left `art_cache` another way
	_art_bytes[path] = bytes
	_art_lru.erase(path)
	_art_lru.append(path)
	var cap := int(bal_or("ui_art_cache_mb", 160.0) * 1048576.0)
	while _art_total > cap and _art_lru.size() > 1:
		var old: String = _art_lru.pop_front()
		_art_total -= int(_art_bytes.get(old, 0))
		_art_bytes.erase(old)
		art_cache.erase(old)

## The faces are RESOURCES: one FontVariation per role in assets/fonts/roles/<role>.tres —
## title (the game's name, window and screen titles, the map's kingdom names),
## header (section headers, names, the date), body (the theme default and the
## transcript) with its bold and italic, tab, display (the scale bar, ruler,
## landmark metres, shield letters), figures — opened and changed in the
## editor (its base font, weight, slant, tracking, OpenType features, and the
## Chinese face behind it: I18N.md §4). What
## stays in data/screens/ui/ui_fonts.csv is a role's size_scale and title_case. The
## constants above are the fallback when a role file is missing.
const FONT_DIR := "res://assets/fonts/"
const ROLE_FONT_DIR := "res://assets/fonts/roles/"
const _FALLBACK_FONTS := {
	"title": TITLE_FONT_PATH, "header": TITLE_FONT_PATH, "body": CONTENT_FONT_PATH,
	"body_bold": CONTENT_FONT_PATH, "body_italic": CONTENT_FONT_PATH,
	"tab": TAB_FONT_PATH, "display": MAP_FONT_PATH,
}

## The ui_fonts.csv row for a role, or {}.
static func font_row(role: String) -> Dictionary:
	var repo := data()
	if repo == null:
		return {}
	return repo.ui_fonts.get(role, {})

## The face for a role: its saved FontVariation.
static func role_font(role: String) -> Font:
	var key := "role:" + role
	if art_cache.has(key):
		return art_cache[key]
	var path := ROLE_FONT_DIR + role + ".tres"
	var font: Font = load(path) as Font if ResourceLoader.exists(path) else null
	if font == null:
		font = _load_font(String(_FALLBACK_FONTS.get(role, CONTENT_FONT_PATH)))
	art_cache[key] = font
	return font

## A role's size multiplier (blackletter reads a size small).
static func role_scale(role: String) -> float:
	var row := font_row(role)
	if row.is_empty():
		return TITLE_SIZE_SCALE if role == "title" or role == "header" else 1.0
	return float(row.get("size_scale", "1"))

static func _role_title_case(role: String) -> bool:
	var row := font_row(role)
	if row.is_empty():
		return role == "title" or role == "header"
	return int(float(row.get("title_case", "0"))) == 1

## Window and screen titles, the game's name.
static func title_font() -> Font:
	return role_font("title")

## Section headers, names, the date.
static func header_font() -> Font:
	return role_font("header")

## Tab buttons.
static func tab_font() -> Font:
	return role_font("tab")

## The kingdom names lettered across the map.
static func map_label_font() -> Font:
	return title_font()

## Dialogue, options, long text — and the theme default.
static func content_font() -> Font:
	return role_font("body")

static func content_bold_font() -> Font:
	return role_font("body_bold")

static func content_italic_font() -> Font:
	return role_font("body_italic")

## What text drawn by hand uses: numbers on map counters and badges, chart
## labels. The content face, so they match the panels around them.
static func body_font() -> Font:
	return content_font()

## Values in a column: the body face in
## tabular lining figures, so a right-aligned column reads straight down.
static func figures_font() -> Font:
	return role_font("figures")

## The scale bar's distance, the ruler, landmark metres, the shield's letters.
static func display_font() -> Font:
	return role_font("display")

static func _load_font(path: String) -> Font:
	if art_cache.has(path):
		return art_cache[path]
	var font: Font = null
	if ResourceLoader.exists(path):
		font = load(path) as Font
	elif FileAccess.file_exists(path):
		var file_font := FontFile.new()
		if file_font.load_dynamic_font(path) == OK:
			font = file_font
	art_cache[path] = font
	return font

## A chart colour by key (data/screens/ui/chart_palette.csv); cat_N falls back to the
## last categorical step rather than a made-up hue.
static func chart_color(key: String) -> Color:
	var hex := String(data().chart_palette.get(key, ""))
	if hex == "" and key.begins_with("cat_"):
		var n := 1
		while data().chart_palette.has("cat_%d" % (n + 1)):
			n += 1
		hex = String(data().chart_palette.get("cat_%d" % n, ""))
	return Color(hex) if hex != "" else TEXT_MUTED

## A whole number with its thousands grouped ("13,272": "13272" beside "179k" would read as two different kinds of
## figure).
static func format_int(v: int) -> String:
	var digits := str(absi(v))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if v < 0 else "") + digits + out

## A change with its sign and grouping ("+1,597").
static func format_delta(v: int) -> String:
	return ("+" if v >= 0 else "-") + format_int(absi(v))

static func title_size(size: int, role: String = "header") -> int:
	return int(round(float(size) * role_scale(role)))

## Blackletter capitals set in a row cannot be read ("TEMPER OF THE REALM"
## came out as a picket fence), so text that is ALL capitals when
## it is given the title face is set in title case instead: "Temper of the
## Realm". Mixed-case text is left exactly as written.
static func readable_title(text: String) -> String:
	if text == "" or text != text.to_upper() or text == text.to_lower():
		return text
	var small := ["of", "the", "and", "a", "an", "as", "by", "in", "on", "to", "at"]
	var words := text.to_lower().split(" ")
	for i in words.size():
		var w: String = words[i]
		if w == "" or (i > 0 and small.has(w)):
			continue
		words[i] = w.substr(0, 1).to_upper() + w.substr(1)
	return " ".join(words)

## Title treatment: the title face (blackletter) in the accent — the game's
## name, window and screen titles only (a blackletter on
## every header is the template look).
static func style_title(label: Label, size: int, color: Color = GOLD) -> void:
	_style_role(label, size, color, "title")

## Header treatment: the header face in the accent (or the given color) — for
## speaker names, dates, section headers, card titles.
static func style_header(label: Label, size: int, color: Color = GOLD) -> void:
	_style_role(label, size, color, "header")

static func _style_role(label: Label, size: int, color: Color, role: String) -> void:
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", title_size(size, role))
	var font := role_font(role)
	if font != null:
		label.add_theme_font_override("font", font)
		if _role_title_case(role):
			label.text = readable_title(label.text)

## Tab treatment: tab buttons read in the tab face (tab_font).
static func style_tab(button: Button, size: int) -> void:
	button.add_theme_font_size_override("font_size", size)
	var font := tab_font()
	if font != null:
		button.add_theme_font_override("font", font)

## The game's Theme: assets/2D/ui/theme/game_theme.tres,
## the project's own theme (project.godot gui/theme/custom), so the editor
## draws every scene in it too. Edit it in the editor's theme editor: the
## content face in light ink, dark cut buttons, sunk inputs, dark tooltips,
## and the label kinds the scenes name by theme_type_variation (HeaderLabel,
## TitleLabel, SectionLabel). An empty Theme when the file is missing.
const THEME_PATH := "res://assets/2D/ui/theme/game_theme.tres"

static func build_theme() -> Theme:
	if ResourceLoader.exists(THEME_PATH):
		return load(THEME_PATH) as Theme
	return Theme.new()
