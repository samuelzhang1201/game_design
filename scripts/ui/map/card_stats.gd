class_name CardStats
extends RefCounted
## A map card's facts: a grid of icon and value, or for a manor named rows under
## the sections of data/screens/ui/manor_card_sections.csv, and what it makes a
## month. MapDetailPanel makes one over its Stats grid and Rates box.

## The side of a fact's icon (the trade rows use it too).
const ICON_PX := 20.0

## The panel that holds this component (its session).
var host: MapDetailPanel
var grid_node: GridContainer
var rates_node: VBoxContainer
## key -> the value of each fact shown, a Label or a house's link.
var cells: Dictionary = {}
## The shown card's `links` (MapCards): fact key -> the house its value leads to.
var links: Dictionary = {}


func _init(panel: MapDetailPanel, grid: GridContainer, rates: VBoxContainer) -> void:
	host = panel
	grid_node = grid
	rates_node = rates


## A fact's value as shown; "" when the card shows no such fact.
func text_of(key: String) -> String:
	return String((cells[key] as Control).get("text")) if cells.has(key) else ""


func tooltip_of(key: String) -> String:
	return (cells[key] as Control).tooltip_text if cells.has(key) else ""


## Two facts a row: an icon (its tooltip the whole fact) and a short value
## that clips rather than widen the fixed column.
func fill_grid(stats: Array) -> void:
	for st: Dictionary in stats:
		var key := String(st["key"])
		var tip := Words.text(host.session.kernel.data, host.session.kernel.state, st["tooltip"])
		var icon := ResourceIcon.create(key)
		icon.name = "StatIcon_" + key
		icon.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
		# ResourceIcon sets its own tooltip when it enters the tree; the card's
		# is the fuller one, so it goes on after.
		icon.ready.connect(func() -> void: icon.tooltip_text = tip, CONNECT_ONE_SHOT)
		icon.tooltip_text = tip
		grid_node.add_child(icon)
		if links.has(key):
			cells[key] = host.house_link(key, Words.text(host.session.kernel.data, host.session.kernel.state, st["text"]), links[key], tip)
			grid_node.add_child(cells[key])
			continue
		var value := Label.new()
		value.name = "Stat_" + key
		value.text = Words.text(host.session.kernel.data, host.session.kernel.state, st["text"])
		# a warning fact (a broken or cut supply line) in the card's warning ink
		value.theme_type_variation = &"CardWarn" if String(st.get("tone", "")) == "warn" else &"CardValue"
		value.clip_text = true
		value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.custom_minimum_size = Vector2(56, 0)
		value.mouse_filter = Control.MOUSE_FILTER_PASS
		value.tooltip_text = tip
		grid_node.add_child(value)
		cells[key] = value


## Whether a card's facts are laid out as named rows: a manor's, when the
## balance asks for it (ui_manor_card_rows).
func as_rows(card: Dictionary) -> bool:
	return String(card.get("kind", "")) == "manor" \
		and host.session.kernel.data.bal("ui_manor_card_rows") > 0.0 \
		and not host.session.kernel.data.manor_card_sections.is_empty()


## The manor's facts as NAMED rows in the sections of
## data/screens/ui/manor_card_sections.csv: a muted small-capitals heading over a faint
## rule, then a row a fact — its art, its name, its value on the right, the
## whole fact in the tooltip — and the goods it makes under the section that
## asks for them. A fact no section names falls to the last.
func fill_rows(stats: Array, rates: Array) -> void:
	grid_node.columns = 1
	# Rows sit tighter than the icon grid: more of the card above the fold.
	grid_node.add_theme_constant_override("v_separation", 1)
	var sections: Array = host.session.kernel.data.manor_card_sections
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
			# The goods rows carry what these rows would repeat:
			# each good's tooltip names its worth and pool.
			var dropped: Array = sec.get("drop_if_rates", [])
			mine = mine.filter(func(st: Dictionary) -> bool: return not dropped.has(String(st["key"])))
		if mine.is_empty() and not show_rates:
			continue
		var head := Label.new()
		head.name = "Section_" + String(sec["section"])
		head.text = Words.data_line(host.session.kernel.data, sec, "label")
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.theme_type_variation = &"CardSection"
		grid_node.add_child(head)
		var per_month: bool = sec.get("per_month", false)
		for st: Dictionary in mine:
			grid_node.add_child(__row(st, per_month))
		if show_rates:
			var box := VBoxContainer.new()
			box.name = "SectionRates"
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.add_theme_constant_override("separation", 2)
			grid_node.add_child(box)
			fill_rates(rates, box, false, per_month)


## One named fact: art, name, value right-aligned in tabular figures. Under a
## heading that says it is a month's (`per_month`), the value drops its /mo.
func __row(st: Dictionary, per_month := false) -> HBoxContainer:
	var key := String(st["key"])
	var tip := Words.text(host.session.kernel.data, host.session.kernel.state, st["tooltip"])
	var row := HBoxContainer.new()
	row.name = "Row_" + key
	# A one-column grid sizes its column to the widest child's MINIMUM: the
	# row has to ask to fill it, or the value is squeezed to one letter.
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	var icon := ResourceIcon.create(key)
	icon.name = "StatIcon_" + key
	icon.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
	icon.ready.connect(func() -> void: icon.tooltip_text = tip, CONNECT_ONE_SHOT)
	icon.tooltip_text = tip
	# The art is optional here (ui_manor_row_icons): the name already says it.
	icon.visible = host.session.kernel.data.bal("ui_manor_row_icons") > 0.0
	icon.custom_minimum_size = Vector2(ICON_PX - 2.0, ICON_PX - 2.0)
	row.add_child(icon)
	var name_l := Label.new()
	name_l.text = Words.icon_label(host.session.kernel.data, key, key)
	if key.begins_with("weather_"):
		name_l.text = Words.say(host.session.kernel.data, host.session.kernel.state, "card.field.weather")
	name_l.theme_type_variation = &"CardStatName"
	name_l.custom_minimum_size = Vector2(host.session.kernel.data.bal("ui_manor_row_label_px"), 0)
	name_l.mouse_filter = Control.MOUSE_FILTER_PASS
	name_l.tooltip_text = tip
	row.add_child(name_l)
	if links.has(key):
		var link := host.house_link(key, Words.text(host.session.kernel.data, host.session.kernel.state, st["text"]), links[key], tip)
		link.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(link)
		cells[key] = link
		return row
	var value := Label.new()
	value.name = "Stat_" + key
	value.text = String(st["bare"]) if per_month and st.has("bare") \
		else Words.text(host.session.kernel.data, host.session.kernel.state, st["text"])
	value.theme_type_variation = &"CardWarn" if String(st.get("tone", "")) == "warn" else &"CardFigure"
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.clip_text = true
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.mouse_filter = Control.MOUSE_FILTER_PASS
	value.tooltip_text = tip
	row.add_child(value)
	cells[key] = value
	return row


## What the manor makes a month (the rate of every
## product): one row a good — its art in its category's colour, its name,
## and "+N / mo", the tooltip adding what the units are worth and to which
## pool they go. Under a heading that says it is a month's (`per_month`) the
## rate is the bare figure in the same ink and face as the rows above it
## ("217/mo" beside a green "+217 / mo" would be two formats).
func fill_rates(rates: Array, into: VBoxContainer = null, headed := true, per_month := false) -> void:
	if rates.is_empty():
		return
	var target := into if into != null else rates_node
	if headed:
		target.add_child(MapDetailPanel.card_line(Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.card.output_month"), &"CardLabel"))
	for r: Dictionary in rates:
		var good := String(r["good"])
		var tip := Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.card.rate_tip", {"name": String(r["label"]),
			"units": int(r["units"]), "gold": int(r["gold"]), "pool_name": Words.word("goods.pool", String(r["pool"]))})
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
			pic.custom_minimum_size = Vector2(ICON_PX, ICON_PX) - (Vector2(2, 2) if per_month else Vector2.ZERO)
			if coloured == null:
				pic.modulate = ManorBadges.tag_color(host.session.kernel.data, String(r.get("tag", "")))
			pic.mouse_filter = Control.MOUSE_FILTER_PASS
			pic.tooltip_text = tip
			row.add_child(pic)
		else:
			var glyph := ResourceIcon.create("tag_" + String(r.get("tag", "")))
			glyph.custom_minimum_size = Vector2(ICON_PX, ICON_PX)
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
			rate_l.text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.card.rate_short", {"units": int(r["units"])})
			rate_l.theme_type_variation = &"CardGood"
		rate_l.mouse_filter = Control.MOUSE_FILTER_PASS
		rate_l.tooltip_text = tip
		row.add_child(rate_l)
		target.add_child(row)


## Where the output rows are: under the section that asks for them when the
## card is laid out as rows, else the card's own box.
func rates_box() -> VBoxContainer:
	var in_section := grid_node.get_node_or_null("SectionRates") as VBoxContainer
	return in_section if in_section != null else rates_node
