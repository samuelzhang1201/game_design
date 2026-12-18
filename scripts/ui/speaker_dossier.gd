class_name SpeakerDossier
extends RefCounted
## The person who holds the audience window: the portrait before the room, the
## name plate with the house's arms, seat, opinion and its reasons, trait chips,
## skill badges and bars, and the BIO / SKILLS / TIES pages, which take the
## speech's room while one is open. ConversationScene and CharacterDossier make
## one in _ready over their own nodes (`host`).

## Dossier tabs: tabbed info about whoever you're talking with. The codes of the
## pages; a tab's words are ui.dossier.tab.<code>.
const TAB_NAMES := ["BIO", "SKILLS", "TIES"]
## Tall figure art is cut to its upper part — head to waist, CK3's framing —
## rather than showing the whole figure small; these are shares of its height.
const PORTRAIT_TOP := 0.03
const PORTRAIT_HEIGHT := 0.56

## The scene whose nodes the dossier fills (and whose session it reads).
var host: ConversationScene
var plate_arms: HeraldicShield
var skill_bars: Dictionary = {}
var skill_values: Dictionary = {}
## Each skill's name in its row and its badge under the portrait.
var skill_names: Dictionary = {}
var skill_badges: Dictionary = {}
var tab_pages: Array = []
var tab_buttons: Array = []
## Which page is open, or -1 when they are all closed — the resting state,
## so the speech has the room until the player asks for a page.
var tab_index := -1
## Whether a person holds the stage (the plate and the tabs show).
var up := false


func _init(scene: ConversationScene) -> void:
	host = scene
	plate_arms = scene.get_node("%PlateArms")


## Makes the skill rows and badges and the tab strip.
func build() -> void:
	__build_skill_rows()
	__build_tabs()
	reword()


## The skills' and the tabs' names in the current language.
func reword() -> void:
	for sk: String in skill_names:
		(skill_names[sk] as Label).text = Words.word("ui.skill", sk).to_upper()
		(skill_badges[sk] as Control).tooltip_text = Words.word("ui.skill", sk)
		((skill_badges[sk] as Control).find_child("Abbr", true, false) as Label).text = Words.word("ui.skill_short", sk)
	for i in tab_buttons.size():
		(tab_buttons[i] as Button).text = Words.word("ui.dossier.tab", String(TAB_NAMES[i]).to_lower())


func __build_skill_rows() -> void:
	for sk in CharacterFactory.SKILLS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name_l := Label.new()
		name_l.add_theme_color_override("font_color", UiPalette.TEXT_MUTED)
		name_l.add_theme_font_size_override("font_size", 16)
		name_l.custom_minimum_size = Vector2(110, 0)
		row.add_child(name_l)
		skill_names[sk] = name_l
		var bar := ProgressBar.new()
		bar.max_value = UiPalette.SKILL_MAX
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 10)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UiPalette.bar_bg())
		bar.add_theme_stylebox_override("fill",
			UiPalette.bar_fill(UiPalette.skill_color(sk)))
		row.add_child(bar)
		skill_bars[sk] = bar
		var value_l := Label.new()
		value_l.add_theme_font_size_override("font_size", 18)
		value_l.add_theme_color_override("font_color", UiPalette.skill_color(sk))
		row.add_child(value_l)
		skill_values[sk] = value_l
		host.get_node("%SkillRows").add_child(row)
		# CK3's row of five under the portrait: short name and value in the
		# skill's colour, the full name on hover.
		# Two lines a badge (second critique: "ADM 18" in
		# one small run was hard to read on the dark): the short name small
		# over the value large in the book face's tabular figures, the chip
		# edged in the skill's colour.
		var badge := PanelContainer.new()
		badge.name = "Skill_" + String(sk)
		badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# No box of its own: the colour is the abbreviation's, and a hairline
		# parts one badge from the next.
		var chip := StyleBoxFlat.new()
		chip.bg_color = Color(0, 0, 0, 0)
		chip.content_margin_left = 4.0
		chip.content_margin_right = 4.0
		if CharacterFactory.SKILLS.find(sk) > 0:
			chip.border_color = Color(UiPalette.EDGE, 0.9)
			chip.border_width_left = 1
		badge.add_theme_stylebox_override("panel", chip)
		skill_badges[sk] = badge
		badge.mouse_filter = Control.MOUSE_FILTER_STOP
		var pair := VBoxContainer.new()
		pair.add_theme_constant_override("separation", -3)
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(pair)
		var abbr := Label.new()
		abbr.name = "Abbr"
		abbr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		abbr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiPalette.style_header(abbr, 11, UiPalette.skill_color(sk).lightened(0.15))
		pair.add_child(abbr)
		var num := Label.new()
		num.name = "Value"
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		num.add_theme_font_override("font", UiPalette.figures_font())
		num.add_theme_font_size_override("font_size", 19)
		num.add_theme_color_override("font_color", UiPalette.TEXT_SOFT)
		pair.add_child(num)
		host.get_node("%SkillBadges").add_child(badge)


## Dossier tab strip: BIO | SKILLS | TIES, clicked to swap pages.
func __build_tabs() -> void:
	tab_pages = [host.get_node("%BioTab"), host.get_node("%SkillsTab"), host.get_node("%TiesTab")]
	for i in TAB_NAMES.size():
		var btn := Button.new()
		btn.name = "Tab" + TAB_NAMES[i]
		btn.focus_mode = Control.FOCUS_NONE
		# Words with an underline, like the bottom bar's tabs 
		# (a boxed tab inside the window was a frame in a frame).
		btn.toggle_mode = true
		UiPalette.flat_tab(btn, 12, 8.0)
		btn.pressed.connect(select_tab.bind(i))
		host.get_node("%TabsRow").add_child(btn)
		tab_buttons.append(btn)
	refresh()


## Pressing a tab opens its page in the speech's place; pressing the open one
## closes it again and hands the room back to the words.
func select_tab(index: int) -> void:
	tab_index = -1 if index == tab_index else index
	for i in tab_pages.size():
		(tab_buttons[i] as Button).set_pressed_no_signal(i == tab_index)
	refresh()


func tab_page(index: int) -> Control:
	return tab_pages[index]


## Put `portrait_id`'s art in `box`. Same queue_free() reasoning as _advance:
## the replacement is added immediately, the outgoing node is pending-delete
## for one frame. Rename it first so the incoming node can take the "FullArt"
## name instead of being auto-renamed around the still-pending sibling.
##
## `whole` shows the entire figure (the BIO page); otherwise tall figure art
## is cut head to waist at the box's aspect (the audience window's portrait),
## and wide or square art (the council medallion) is cover-cropped centred.
static func fill_portrait(box: Control, portrait_id: String, whole: bool = false) -> void:
	for child in box.get_children():
		child.name = "OutgoingPortrait"
		child.queue_free()
	var box_size: Vector2 = box.custom_minimum_size
	if box_size.y <= 0.0 or box_size.x <= 0.0:
		box_size = box.size
	if box_size.y <= 0.0 or box_size.x <= 0.0:
		return
	var full := CharacterPortrait.full_texture_for(portrait_id)
	if full != null:
		var pic := TextureRect.new()
		pic.name = "FullArt"
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		if whole:
			pic.texture = full
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		else:
			var atlas := AtlasTexture.new()
			atlas.atlas = full
			atlas.region = portrait_region(Vector2(full.get_width(), full.get_height()),
				box_size.x / box_size.y)
			pic.texture = atlas
			pic.stretch_mode = TextureRect.STRETCH_SCALE
		box.add_child(pic)
	else:
		var p := CharacterPortrait.instantiate_for(portrait_id, false)
		var scale_factor := box_size.y / CharacterPortrait.PORTRAIT_SIZE.y
		var side := CharacterPortrait.PORTRAIT_SIZE.x * scale_factor
		p.scale = Vector2(scale_factor, scale_factor)
		p.position = Vector2((box_size.x - side) / 2.0, 0)
		box.add_child(p)


## The part of an image of size `img` shown in a box of aspect `box_aspect`
## (width / height): the upper PORTRAIT_HEIGHT of a figure taller than the box
## is wide, else the centred cover crop.
static func portrait_region(img: Vector2, box_aspect: float) -> Rect2:
	if img.x / img.y < box_aspect and img.y * PORTRAIT_HEIGHT * box_aspect <= img.x:
		var h := img.y * PORTRAIT_HEIGHT
		var w := h * box_aspect
		return Rect2((img.x - w) / 2.0, img.y * PORTRAIT_TOP, w, h)
	if img.x / img.y > box_aspect:
		var rw := img.y * box_aspect
		return Rect2((img.x - rw) / 2.0, 0, rw, img.y)
	return Rect2(0, 0, img.x, img.x / box_aspect)


## Fills the window's person for this beat's speaker: portrait before the
## room, name plate, seat, opinion (its reasons on hover), trait chips and
## skill badges, and the SKILLS / TIES pages. Non-character beats (round
## table, herald) show the portrait and the speaker's name only.
func show_speaker(b: Dictionary) -> void:
	var portrait_id := String(b["portrait_id"])
	for chip in host.get_node("%TraitChips").get_children():
		chip.queue_free()
	fill_portrait(host.get_node("%PortraitBox"), portrait_id)
	fill_portrait(host.get_node("%BioArt"), portrait_id, true)
	var c: Character = null
	if host.session.kernel.state != null and host.session.kernel.state.characters.has(portrait_id):
		c = host.session.kernel.state.characters[portrait_id]
	show(c != null)
	host.get_node("%MinisterName").text = c.display_name if c != null else ConversationScene.speaker_name(host.session.kernel.data, host.session.kernel.state, String(b.get("speaker", "")))
	var arms := HouseArms.texture_of_house(host.session.kernel.data, host.session.kernel.state, c.family_name) if c != null else null
	plate_arms.set_texture(arms)
	plate_arms.visible = arms != null
	host.get_node("%MinisterTitle").visible = c != null
	host.get_node("%OpinionRow").visible = c != null
	host.get_node("%SkillRows").visible = c != null
	host.get_node("%ToolsTitle").visible = c != null
	host.get_node("%ToolsList").visible = c != null
	for child in host.get_node("%ToolsList").get_children():
		child.queue_free()
	# TIES tab: who this person loves and hates, live from the graph.
	host.get_node("%TiesText").text = "\n".join(Words.each(host.session.kernel.data, host.session.kernel.state,
		RelationshipGraph.ties_for(host.session.kernel.state, portrait_id))) \
		if c != null and host.session.kernel.state != null else ""
	if c == null:
		return
	host.get_node("%MinisterTitle").text = Words.data_line(host.session.kernel.data, host.session.kernel.data.seats[c.seat], "label") \
		if host.session.kernel.data.seats.has(c.seat) else String(c.seat).capitalize()
	host.get_node("%OpinionBar").value = c.opinion
	var tone: Color = UiPalette.good_color() if c.opinion >= 0 else UiPalette.bad_color()
	host.get_node("%OpinionBar").add_theme_stylebox_override("fill", UiPalette.bar_fill(tone))
	host.get_node("%OpinionValue").text = "%+d" % c.opinion
	host.get_node("%OpinionValue").add_theme_color_override("font_color", tone)
	# Readable causality (invariant 4), where CK3 puts it: hover the number
	# and read why.
	var why := CharacterPortrait.opinion_summary(c, host.session.kernel.data, host.session.kernel.state)
	host.get_node("%OpinionValue").tooltip_text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.talk.opinion", {"opinion_signed": c.opinion}) + (why if why != "" else "\n" + Words.say(host.session.kernel.data, host.session.kernel.state, "ui.talk.opinion_still"))
	for sk in CharacterFactory.SKILLS:
		var value := int(c.skills.get(sk, 0))
		skill_bars[sk].value = value
		skill_values[sk].text = str(value)
		var badge := host.get_node("%SkillBadges").get_node("Skill_" + String(sk)) as Control
		(badge.find_child("Value", true, false) as Label).text = str(value)
	for t in c.traits:
		var row: Dictionary = host.session.kernel.data.traits.get(t, {})
		var chip := Label.new()
		chip.text = Words.data_line(host.session.kernel.data, row, "label") if row.has("label") else String(t)
		chip.tooltip_text = Words.data_line(host.session.kernel.data, row, "notes")
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		chip.add_theme_font_size_override("font_size", 14)
		chip.add_theme_color_override("font_color", UiPalette.GOLD)
		var style := UiPalette.chip_style(UiPalette.CHIP_BG, UiPalette.BORDER_GOLD)
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 2.0
		style.content_margin_bottom = 2.0
		chip.add_theme_stylebox_override("normal", style)
		host.get_node("%TraitChips").add_child(chip)
	# SKILLS tab tools (user request 2026-08-31): the calls this courtier can
	# be asked to make, by their human-readable labels — seat-bound kingdom
	# operations in gold, person-to-person tools in teal (CharacterTools).
	for entry in CharacterTools.kingdom_tools(host.session.kernel.data, c):
		host.get_node("%ToolsList").add_child(__tool_row(Words.text(host.session.kernel.data, host.session.kernel.state, entry["label"]), UiPalette.TOOL_KINGDOM))
	for entry in CharacterTools.personal_tools(host.session.kernel.data, c):
		host.get_node("%ToolsList").add_child(__tool_row(Words.text(host.session.kernel.data, host.session.kernel.state, entry["label"]), UiPalette.TOOL_PERSONAL))


func __tool_row(label_text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", color)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


## The name plate, opinion, traits, skills and the tabs stand in the audience
## window while a person holds the stage. Everything else (the round table,
## the herald, narration) has no dossier: the portrait and the name only.
func show(person: bool) -> void:
	up = person
	refresh()


## The head is up whenever a person is; the BIO / SKILLS / TIES pages are
## closed until a tab is pressed, and an open page takes the speech's room
## and gives it straight back — nobody reads a skill table and a speech at
## once.
func refresh() -> void:
	host.get_node("%DossierHead").visible = up
	host.get_node("%TabsRow").visible = up
	var page_open := up and tab_index >= 0
	host.get_node("%DossierPages").visible = page_open
	host.get_node("%SpeechScroll").visible = not page_open
	# A person's name is on the plate under their portrait; the heading over
	# the words names only who has no plate (the council, an event). The
	# narration has no speaker at all.
	host.get_node("%NameLabel").visible = not up \
		and String(host.current_beat().get("kind", "")) != "narration"
	for i in tab_pages.size():
		tab_pages[i].visible = up and i == tab_index

## Test seam and GameRoot's handle on this screen's map.
