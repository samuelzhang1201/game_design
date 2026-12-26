class_name MapDetailPanel
extends PanelContainer
## The fact card for what the player clicked on the map. Towns, provinces,
## manors, regiments, couriers, houses and realms get a CARD — heraldry,
## fields under their headings, features, goods and purses, and a preview
## of the map around a place; other objects (kingdoms, roads, rivers,
## points of interest) get their lines. ASK THE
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
## A regiment's card's THE HOST button: the screen puts the
## MilitaryPanel in the left column.
signal host_requested
## The name of a person on a card was pressed: the shell opens their page.
signal person_requested(id: String)
## A row of a LEDGER instance list was chosen (show_list).
signal list_row_chosen(id: String)
## An army's SELECT ARMY: the map selects these units.
signal armies_requested(codes: Array)

## The facts of an army's card that an icon beside them says already: they have no row.
const ARMY_FACTS_AN_ICON_SAYS := ["under_arms", "quartered_in"]
## Sized for the left column's content width (ScreenLayout.LEFT_WIDTH less
## the column panel's margins).
const PREVIEW_SIZE := Vector2(208, 118)
## How much of the world the preview shows, in native map px.
const PREVIEW_SPAN := Vector2(90, 51)

## Screens with an input box turn this on.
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
var _scroll: ScrollContainer
var _stats: GridContainer
var _rates: VBoxContainer
## The stat grid's width: 4 columns = 2 icon+value pairs a row.
const STAT_COLUMNS := 4
## The manor's building slots row (CardSlots fills it).
var _slots: HBoxContainer
var _shown_manor := -1
## The card's facts, its slots and build menu, its painting (components).
var card_stats: CardStats
var card_slots: CardSlots
var card_painting: CardPainting
var _hint: Label
var _ask: Button
var _close: Button
var _ask_text := ""
var _shown_province := ""
## The page shown (a house's, a realm's or a faction's), null while the panel shows
## anything else (_clear and _close_panel forget it).
var _page: MapTarget
## Who was at court and who was held (__whereabouts) as the page was drawn.
var __people_were := 0
## The shown regiment as the map selected it, with the units selected with it (the army
## block's FORM ARMY reads them; a group change draws the card again).
var _army: MapTarget
## Whether a card is open (distinct from `visible`, which the left column
## sets: a hovered country never closes the card, it only covers it).
var _open := false
## What the panel shows, to word it again in another language: a card of facts or one of
## plain lines, the other null.
var _card: FactCard
var _line_card: LineCard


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
	card_painting = CardPainting.new(self, $Col/Painting, $Col/Painting/PaintingImage)
	var fade: Control = $Col/Painting/PaintingFade
	# Its paper edges fade into the card (a cream rectangle on dark
	# leather is a hard-edged tray).
	fade.draw.connect(func() -> void: card_painting.draw_fade(fade))
	fade.resized.connect(fade.queue_redraw)
	resized.connect(card_painting.fit)
	# The column is narrow and no taller than the screen, so a full town card
	# does not fit: the body scrolls and ASK / CLOSE stay pinned at the bottom.
	_scroll = $Col/CardScroll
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
	card_stats = CardStats.new(self, _stats, _rates)
	card_slots = CardSlots.new(self, _slots, _give_order)
	_ask = $Col/DetailAsk
	_ask.pressed.connect(func() -> void: ask_requested.emit(_ask_text))
	_close = $Col/Commands/DetailClose
	_close.pressed.connect(func() -> void:
		_close_panel()
		closed.emit())
	# Nothing is selected when a screen opens: the card is closed and the
	# column shows its own content.
	_close_panel()
	# A page names people by where they are, and the king moves them from their own pages.
	session.on(&"revision", func() -> void:
		if _page != null and __people_were != __whereabouts():
			show_page(_page))


## The card as the game makes it: its scene.
static func create() -> MapDetailPanel:
	return (load("res://scenes/panels/map_detail_panel.tscn") as PackedScene).instantiate()


## Whether a card is open. The screen's left column asks this rather than
## reading `visible`, which it owns.
func has_content() -> bool:
	return _open


func _open_panel() -> void:
	# An empty section takes no room: the empty boxes' spacing
	# pushes a foreign card's orders below the scroll's fold.
	for box: Control in [_fields, _stats, _rates, _slots, _features, _production, _money, _actions, _lines]:
		box.visible = box.get_child_count() > 0
	_open = true
	show()


func _close_panel() -> void:
	_open = false
	_page = null
	hide()


## Follow a map: the card of whatever it selects.
func follow(map: Map3DView) -> void:
	map.object_selected.connect(show_target)


## The card of a thing on the map; null hides the panel.
func show_target(target: MapTarget) -> void:
	if target == null:
		_close_panel()
		return
	_shown_province = ""
	var repo := session.kernel.data
	var state := session.kernel.state
	match target.kind:
		MapTarget.Kind.BURG:
			show_card(MapCards.burg_card(repo, state, target.code))
		MapTarget.Kind.MANOR:
			show_manor(target.cell)
		MapTarget.Kind.PROVINCE:
			show_province(target.code)
		MapTarget.Kind.HOUSE, MapTarget.Kind.REALM, MapTarget.Kind.FACTION:
			show_page(target)
		MapTarget.Kind.REGIMENT:
			_army = target
			show_card(MapRegiments.army_card(repo, target.code, state))
		MapTarget.Kind.COURIER:
			show_card(CourierCard.card(repo, state, target.id))
		MapTarget.Kind.KING:
			show_lines(LineCard.new(Msg.make("ui.king.title"), MapObjects.king_lines(repo, state)))
		MapTarget.Kind.LANDMARK:
			show_lines(LineCard.new(MapTargets.label(repo, target, state), MapObjects.landmark_lines(repo, state, target.cell)))


## A card of plain lines.
func show_lines(card: LineCard) -> void:
	_shown_province = ""
	_card = null
	_line_card = card
	_clear()
	_shield.visible = false
	_title.text = Words.text(session.kernel.data, session.kernel.state, card.title)
	_subtitle.visible = false
	for line in card.lines:
		_lines.add_child(card_line(Words.text(session.kernel.data, session.kernel.state, line), &"CardText"))
	_set_ask("")
	_open_panel()


## A clickable list in the left column (the LEDGER's instances of a type):
## each row a flat button that ellipsises rather than widening the fixed
## column.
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
	var card := MapCards.province_card(session.kernel.data, session.kernel.state, province_code) \
		if province_code != "" else null
	if card == null:
		_shown_province = ""
		_close_panel()
		return
	show_card(card)


## The manor card, redrawn from the live state (a bought manor shows the
## crown at once); -1 hides.
func show_manor(cell: int) -> void:
	_shown_manor = cell
	var card := MapCards.manor_card(session.kernel.data, session.kernel.state, cell) if cell >= 0 else null
	if card == null:
		_shown_manor = -1
		_close_panel()
		return
	show_card(card)


## The page of a house, of a realm (ECONOMY_SYSTEM.md §7, §9) or of a faction
## (FactionCards), drawn from the live state in this LEFT column: the talk stays where it
## is (invariant 10). One without a page hides the panel.
func show_page(target: MapTarget) -> void:
	_shown_manor = -1
	_shown_province = ""
	var data := session.kernel.data
	var state := session.kernel.state
	var card: FactCard
	match target.kind:
		MapTarget.Kind.HOUSE: card = MapCards.house_card(data, state, target.code)
		MapTarget.Kind.REALM: card = RealmCards.card(data, state, target.code)
		MapTarget.Kind.FACTION: card = FactionCards.card(data, state, target.code)
	show_card(card)
	_page = target if card != null else null
	__people_were = __whereabouts()


## A figure that changes when somebody leaves the court, comes back, or is held or let go.
func __whereabouts() -> int:
	return session.kernel.state.characters.values().map(func(who: Character) -> Array: return who.flags).hash()


func show_house(family: String) -> void:
	show_page(MapTarget.house(family))


func show_realm(kingdom: String) -> void:
	show_page(MapTarget.realm(kingdom))


func show_faction(faction: String) -> void:
	show_page(MapTarget.faction(faction))


## What a link to a page is called by its node and says in its tooltip.
const PAGE_LINKS := {
	MapTarget.Kind.HOUSE: ["HouseLink_", "ui.map.card.house_page"],
	MapTarget.Kind.REALM: ["RealmLink_", "ui.map.card.realm_page"],
	MapTarget.Kind.FACTION: ["FactionLink_", "ui.map.card.faction_page"],
	MapTarget.Kind.PERSON: ["PersonLink_", "ui.map.card.person_page"]}


## A value that names a house, a realm, a faction or a person and opens its page (a person's
## stands over the map, and the card stays): a button in the
## value's place, with no face but a line under it (CardLink), ellipsising within the
## fixed column; its tooltip says the fact (`tip`, else the text) and what a click does.
## `code` is the fact's.
func page_link(code: String, text: String, page: MapTarget, tip := "") -> Button:
	var b := Button.new()
	b.name = PAGE_LINKS[page.kind][0] + code
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.tooltip_text = Words.say(session.kernel.data, session.kernel.state, PAGE_LINKS[page.kind][1],
		{"what": tip if tip != "" else text})
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.theme_type_variation = &"CardLink"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void:
		if page.kind == MapTarget.Kind.PERSON:
			person_requested.emit(page.code)
			return
		show_page(page)
		_scroll.scroll_vertical = 0)   # the new page from its top, however far down the link stood
	return b


## Render a card (MapCards', RealmCards', FactionCards', CourierCard's, a regiment's);
## null hides the panel.
func show_card(card: FactCard) -> void:
	if card == null:
		_close_panel()
		return
	_card = card
	_line_card = null
	_clear()
	__show_head(card)
	var painting := CardArt.painting(card)
	card_painting.show(painting)
	var land := card as FactCard.Land
	if card is FactCard.Army:
		# A regiment's facts are named rows under the sections like a province's
		# (an icon and a bare figure do not read), below its army.
		var army: FactCard.Army = card
		_fill_army_group(army)
		var facts: Array = []   # untyped: a stat and a fact both
		facts.append_array(army.stats)
		facts.append_array(army.facts.filter(func(f: FactCard.Fact) -> bool: return not f.code in ARMY_FACTS_AN_ICON_SAYS))
		_fill_fields(card, facts)
		__add_host_button()
	elif card is FactCard.Manor:
		# A manor's card reads as icons: its painting over the card, its facts as
		# icon + short value with the whole in the tooltip, and what it makes a month.
		__show_stats(card)
		_fill_fields(card, [])
	elif land != null and land.is_full():
		_fill_fields(card, card.facts + __trade_facts(land))
	else:
		_fill_fields(card, card.facts)
	if land != null and land.is_full():
		if card is FactCard.Manor:
			_fill_boxes(land)
		# A manor's painting is its picture; the map window
		# is for cards without one.
		if painting == "" or UiPalette.load_art(painting) == null:
			_set_preview(land.center)
		if card is FactCard.Manor:
			card_slots.fill(card)
	elif land != null:
		# The estimates above stand in for the hint once there is something
		# to report; only a card with nothing at all still says so.
		_hint.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.card.little_known")
		_hint.visible = land.estimates.is_empty()
	_fill_orders(card)


## The card's shield, name and place.
func __show_head(card: FactCard) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	_shield.visible = true
	_shield.set_arms(MapPalette.color_of(data, card.kingdom_code), card.initial)
	# a regiment, and the courier riding with its orders, fly the kingdom's arms
	_shield.set_texture(HouseArms.texture_of_kingdom(data, card.kingdom_code) if card.kind in ["army", "courier", "realm"]
		else HouseArms.texture_of_house(data, state, card.house))
	_title.text = Words.text(data, state, card.title)
	_subtitle.text = Words.text(data, state, card.subtitle)
	_subtitle.visible = _subtitle.text != ""


## A manor's facts, as named rows or as an icon grid (CardStats.as_rows). The grid is
## reused across cards, so its columns and spacing are set again for each.
func __show_stats(card: FactCard.Manor) -> void:
	_stats.columns = STAT_COLUMNS
	_stats.add_theme_constant_override("v_separation", 4)
	if card_stats.as_rows():
		card_stats.fill_rows(card.stats, card.rates)
	else:
		card_stats.fill_grid(card.stats)
		card_stats.fill_rates(card.rates)


## The way from a regiment to the whole host.
func __add_host_button() -> void:
	var host := Button.new()
	host.name = "TheHost"
	host.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.card.the_host")
	host.focus_mode = Control.FOCUS_NONE
	host.theme_type_variation = &"CardCommandSmall"
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host.pressed.connect(func() -> void: host_requested.emit())
	_actions.add_child(host)


## The manor card's features, goods and purses in their own boxes below its rows.
func _fill_boxes(card: FactCard.Land) -> void:
	if not card.features.is_empty():
		_features.add_child(card_line(Words.say(session.kernel.data, session.kernel.state, "card.field.features"), &"CardLabel"))
		for key in card.features:
			_features.add_child(ResourceIcon.create(key))
	if not card.production.is_empty():
		_production.add_child(card_line(Words.say(session.kernel.data, session.kernel.state, "card.field.production"), &"CardLabel"))
		for i in mini(card.production.size(), int(session.kernel.data.bal("province_card_max_goods"))):
			var p := card.production[i]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			if p.tag != "":
				row.add_child(ResourceIcon.create(p.tag))
			row.add_child(__good_line(p))
			_production.add_child(row)
	# One row per sum, never two labels squeezed into one line (they wrap
	# letter by letter).
	for sum: Array in [["wealth", "wealth", card.wealth], ["town_treasury", "treasury", card.treasury]]:
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		cell.add_child(ResourceIcon.create(String(sum[0])))
		var text := card_line("%s %s" % [
			Words.icon_label(session.kernel.data, String(sum[0]), sum[1]),
			UiPalette.format_int(roundi(float(sum[2])))])
		text.autowrap_mode = TextServer.AUTOWRAP_OFF
		cell.add_child(text)
		_money.add_child(cell)


## A good a place makes and how much of it.
func __good_line(good: FactCard.Good) -> Label:
	return card_line("%s %s" % [Words.text(session.kernel.data, session.kernel.state, good.label), _num(good.units)])


## A town's or province's features (named), goods (drawn by __goods_box) and purses as
## facts, for the rows of fact_card_sections.csv that name them.
func __trade_facts(card: FactCard.Land) -> Array[FactCard.Fact]:
	var out: Array[FactCard.Fact] = []
	if not card.features.is_empty():
		# named, not bare glyphs (never make the player hover)
		var names: Array[String] = []
		for key in card.features:
			names.append(Words.icon_label(session.kernel.data, key, key))
		out.append(FactCard.Fact.new("features", Msg.make("words.items", {"items": names})))
	if not card.production.is_empty():
		out.append(FactCard.Fact.new("production", ""))
	out.append(FactCard.Fact.new("wealth", UiPalette.format_int(roundi(card.wealth))))
	out.append(FactCard.Fact.new("treasury", UiPalette.format_int(roundi(card.treasury))))
	return out


## The goods a town or a province makes: art, name and units, a row each.
func __goods_box(card: FactCard.Land) -> VBoxContainer:
	var goods := VBoxContainer.new()
	goods.add_theme_constant_override("separation", 2)
	for i in mini(card.production.size(), int(session.kernel.data.bal("province_card_max_goods"))):
		var p := card.production[i]
		var row := HBoxContainer.new()
		row.name = "Good_" + p.good
		row.add_theme_constant_override("separation", 6)
		if p.tag != "":
			var icon := ResourceIcon.create(p.tag)
			icon.custom_minimum_size = Vector2(CardStats.ICON_PX - 2.0, CardStats.ICON_PX - 2.0)
			row.add_child(icon)
		row.add_child(__good_line(p))
		goods.add_child(row)
	return goods


## The orders the card offers, a button each (the buildings one dropdown).
func _fill_orders(card: FactCard) -> void:
	# The orders the card offers stand outside the full/basic split: a foreign
	# manor on the border offers its BUY. The buildings
	# are one dropdown, not a button apiece.
	var builds: Array[OrderOffer] = []
	var data := session.kernel.data
	var state := session.kernel.state
	for offer in card.actions:
		var code := offer.request.action_code
		if code == "MANOR_BUILD":
			builds.append(offer)
			continue
		var button := Button.new()
		# named by what tells two orders of one code apart on a card
		var p := offer.request.params
		button.name = code + "_" + str(p.get("building", p.get("focus",
			p.get("occasion", p.get("loan", p.get("character", p.get("terms", p.get("project", ""))))))))
		button.text = Words.text(data, state, offer.short)
		button.focus_mode = Control.FOCUS_NONE
		button.theme_type_variation = &"CardCommandSmall"
		button.disabled = not offer.allowed()
		button.tooltip_text = Words.text(data, state, offer.error)
		if offer.short != offer.label and offer.allowed():
			# The full label ("BUY — 1,234 gold from the crown's
			# treasury") runs past two lines of the fixed 240 px column:
			# a short button, the whole line as
			# its tooltip when it is not disabled — the BUILD button's
			# own pattern (CardSlots.add_menu).
			button.tooltip_text = Words.text(data, state, offer.label)
		button.text = UiPalette.command_label(button.text)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# The column's width is fixed (CLAUDE.md invariant 10): a long
		# order wraps rather than pushing the column over the map.
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func() -> void: _give_order(offer.request))
		_actions.add_child(button)
		# Foreign land's facts read "—", and the way to learn them stands
		# close by: the spy is its first order.
		if card is FactCard.Land and (card as FactCard.Land).known == "basic" and code == "SPY_SEND" \
				and card.kingdom_code != data.resolve_realm("player_realm"):
			_actions.move_child(button, 0)
	if not builds.is_empty():
		card_slots.add_menu(builds, _actions)
	_set_ask(Words.text(data, state, card.ask))
	_open_panel()


## The card's facts as rows under short ruled headings
## (after CK3, not one long grid): the rows of
## data/screens/ui/fact_card_sections.csv that name this card's kind, each a
## CardSection heading over its fields in the table's order; a `list` field's
## items one line each with no label; a `sentences` field's rows whole across the
## column, with no label, or a link where it names a page; a section `at the foot` below the orders and the log
## (__add_foot); the estimates under the
## `intel` heading; a field no row names last, headed by nothing, but one named
## by a message is told below the orders (_tell). Each row is
## its label (top-aligned, as wide as the card's widest label) and its value,
## which takes the rest of the fixed column and wraps.
func _fill_fields(card: FactCard, facts: Array) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var estimates: Array[FactCard.Estimate] = []
	if card is FactCard.Land:
		estimates = (card as FactCard.Land).estimates
	var placed := {}
	var intel_done := false
	var foot := {}
	for sec in data.fact_card_sections:
		if not sec.cards.has(card.kind):
			continue
		if sec.section == "intel":
			if not estimates.is_empty():
				_section_head(sec.section, Words.text(data, state, sec.named()))
				__fill_estimates(estimates)
			intel_done = true
			continue
		var mine: Array[FactCard.Fact] = []
		for want: String in sec.fields:
			for f: FactCard.Fact in facts:
				# a fact with no code is matched by its label's message key
				if (f.code if f.code != "" else Msg.key_of(f.label)) == want and not placed.has(f):
					mine.append(f)
					placed[f] = true
		if mine.is_empty():
			continue
		if sec.list == FactCardSection.AT_THE_FOOT:
			foot[sec] = mine
			continue
		var head := _section_head(sec.section, Words.text(data, state, sec.named()))
		if sec.list == FactCardSection.SENTENCES:   # one a row, the whole of it across the column
			for f in mine:
				if f.leads_to != null:
					_fields.add_child(page_link(f.leads_to.code, Words.text(data, state, f.text), f.leads_to))
					continue
				var told := card_line(Words.text(data, state, f.text))
				told.name = "Item_%d" % _fields.get_child_count()
				_fields.add_child(told)
			continue
		if sec.list == FactCardSection.EACH_ON_A_LINE and mine.size() == 1:
			# how many, so a list longer than the card's fold says so
			head.text += " (%d)" % Words.text(data, state, mine[0].text).split(MapCards.LIST_SEP, false).size()
		for f in mine:
			if sec.list != FactCardSection.EACH_ON_A_LINE:
				_fields.add_child(_fact_row(f, card))
				continue
			var items := Words.text(data, state, f.text).split(MapCards.LIST_SEP, false)
			for n in items.size():
				var item := items[n]
				var l := card_line(item)
				l.name = "Item_%d" % n
				l.autowrap_mode = TextServer.AUTOWRAP_OFF
				l.clip_text = true
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				l.tooltip_text = item
				l.mouse_filter = Control.MOUSE_FILTER_PASS
				_fields.add_child(l)
	for f: FactCard.Fact in facts:
		if placed.has(f):
			continue
		if f.code != "":
			_fields.add_child(_fact_row(f, card))
		else:
			_tell(f)
	for sec: FactCardSection in foot:
		__add_foot(sec, foot[sec])
	if not intel_done:
		__fill_estimates(estimates)
	# one label column for the whole card: as wide as its widest label
	var widest := 0.0
	for row in _fields.get_children():
		if row.has_meta("field_label"):
			widest = maxf(widest, (row.get_meta("field_label") as Label).get_minimum_size().x)
	for row in _fields.get_children():
		if row.has_meta("field_label"):
			(row.get_meta("field_label") as Label).custom_minimum_size.x = widest


## A fact's name in words: its own label, else its icon's (resource_icons.csv) for a
## stat, else its code's (`card.field.<code>`).
func __name_of(f: FactCard.Fact) -> String:
	var data := session.kernel.data
	if not Msg.is_blank(f.label):
		return Words.text(data, session.kernel.state, f.label)
	if f is FactCard.Stat:
		return Words.icon_label(data, f.code, f.code)
	return Words.say(data, session.kernel.state, "card.field." + f.code)


## One fact's row: a value that names a page leads to it; the goods are a box of their
## own; a stat keeps its tooltip on label and value and writes a warning in CardWarn.
func _fact_row(f: FactCard.Fact, card: FactCard) -> HBoxContainer:
	var data := session.kernel.data
	var text := Words.text(data, session.kernel.state, f.text)
	if f.leads_to != null:
		return _field_row(__name_of(f), page_link(f.code, text, f.leads_to), f.code)
	if f.code == "production":
		return _field_row(__name_of(f), __goods_box(card), f.code)
	if not f is FactCard.Stat:
		return _field_row(__name_of(f), card_line(text), f.code)
	var st: FactCard.Stat = f
	var tip := Words.text(data, session.kernel.state, st.tooltip)
	# figures right-aligned in the manor card's face (the sibling cards are one set)
	var value := card_line(text, &"CardWarn" if st.warns else &"CardFigure")
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.name = "Stat_" + st.code
	value.tooltip_text = tip
	value.mouse_filter = Control.MOUSE_FILTER_PASS
	card_stats.cells[st.code] = value
	var row := _field_row(__name_of(f), value, st.code)
	var l: Label = row.get_meta("field_label")
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return row


## The regiment's army, a selection group:
## its men, its slowest march (information only) and its members, with SELECT
## and DISBAND; FORM ARMY while 2+ of the crown's land units are selected that
## are not already exactly one army. With the army itself selected the card is
## the ARMY's: its name is the
## title and the regiment shown is named over its own stats below.
func _fill_army_group(card: FactCard.Army) -> void:
	var group := card.group
	# the selection only belongs to the card the map just showed (a card shown otherwise has none)
	var picked: Array = _army.codes if _army != null and _army.code == card.code else []
	var mine := picked.filter(func(c: String) -> bool: return ArmyGroups.eligible(session.kernel.data, session.kernel.state, c))
	var same := group != null and mine.size() == group.codes.size() \
		and mine.all(func(c: String) -> bool: return c in group.codes)
	if mine.size() >= int(session.kernel.data.bal("army_group_min_members")) and not same:
		_army_button("FormArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.form", {"n": mine.size()}), func() -> void:
			var out: ArmyGroups.Formed = await session.ask(&"form_army_group", [mine])
			if not out.is_ok():
				_hint.text = Words.text(session.kernel.data, session.kernel.state, out.error)
				_hint.visible = true
				return
			_redraw_army(card.code), _fields)   # at the top, by the selection it acts on
	if group == null:
		return
	if same:
		_title.text = group.name
		_subtitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.army_of", {"name": Words.realm_name(session.kernel.data, card.kingdom_code)})
		_subtitle.visible = true
	var head := _section_head("army_group", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.regiments") if same else group.name)
	head.text += " (%d)" % group.codes.size()
	_fields.add_child(_field_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.men"), card_line(UiPalette.format_int(group.men)), "men"))
	_fields.add_child(_field_row(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.slowest"), card_line(Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.km_day", {"km": roundi(group.slowest_km)})), "slowest"))
	for n in group.labels.size():
		var l := card_line(group.labels[n])
		l.name = "Member_%d" % n
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_fields.add_child(l)
	# its two commands side by side under it, not below the regiment's stats,
	# set apart from the list above and the regiment's block below
	_army_gap()
	var row := HBoxContainer.new()
	row.name = "ArmyCommands"
	_fields.add_child(row)
	var codes := group.codes
	_army_button("SelectArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.select"), func() -> void: armies_requested.emit(codes), row)
	var id := group.id
	_army_button("DisbandArmy", Words.say(session.kernel.data, session.kernel.state, "ui.map.army_group.disband"), func() -> void:
		session.send(&"disband_army_group", [id])
		_redraw_army(card.code), row)
	if same:
		# the stats below are the clicked regiment's: named, now the title is the army's
		_army_gap()
		_section_head("army_regiment", Words.text(session.kernel.data, session.kernel.state, card.title))


func _army_gap() -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = float(session.kernel.data.bal("ui_card_army_gap_px"))
	_fields.add_child(gap)


## The regiment's card again after its army changed: with the map's selection
## when the map showed it, else alone.
func _redraw_army(code: String) -> void:
	if _army != null and _army.code == code:
		show_target(_army)
	else:
		show_card(MapRegiments.army_card(session.kernel.data, code, session.kernel.state))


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


## A fact named by a message (an entry of a house's log) is told, not
## labelled: below the card's orders under one heading, the message across the
## column and its value under it.
func _tell(f: FactCard.Fact) -> void:
	if _lines.get_child_count() == 0:
		var head := card_line(Words.say(session.kernel.data, session.kernel.state, "ui.map.card.of_late"), &"CardSection")
		head.name = "Section_of_late"
		_lines.add_child(head)
	var told := VBoxContainer.new()
	told.name = "Told_%d" % _lines.get_child_count()
	told.add_theme_constant_override("separation", 0)
	told.add_child(card_line(__name_of(f), &"CardValue"))
	told.add_child(card_line(Words.text(session.kernel.data, session.kernel.state, f.text), &"CardTag"))
	_lines.add_child(told)


## A section below the orders and the log, its facts a line each across the column, linked
## where one leads to a page.
func __add_foot(sec: FactCardSection, facts: Array) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var head := card_line(Words.text(data, state, sec.named()), &"CardSection")
	head.name = "Section_" + sec.section
	_lines.add_child(head)
	for f: FactCard.Fact in facts:
		var words := Words.text(data, state, f.text)
		_lines.add_child(page_link(f.leads_to.code, words, f.leads_to) if f.leads_to != null else card_line(words))


func _section_head(section: String, title: String) -> Label:
	var head := Label.new()
	head.name = "Section_" + section
	head.text = title
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.theme_type_variation = &"CardSection"
	_fields.add_child(head)
	return head


## One fact: its label top-aligned beside its value (a
## label centred against a value of ten lines sits far below where it begins).
func _field_row(label: String, value: Control, code := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Field_" + (code if code != "" else label).validate_node_name()
	# A field of several rows (a realm's loans): each row after the first takes
	# its place among the fields as a suffix, Field_loan, Field_loan_<n>.
	if _fields.has_node(NodePath(row.name)):
		row.name = "%s_%d" % [row.name, _fields.get_child_count()]
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # a card of fields alone has no heading to hold the column open
	row.add_theme_constant_override("separation", int(session.kernel.data.bal("ui_card_field_gap_px")))
	var l := card_line(label, &"CardStatName")
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.size_flags_horizontal = Control.SIZE_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(l)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(value)
	row.set_meta("field_label", l)
	return row


## What is known through the missive board: each row
## its label and its text, and — when it came from a letter rather than
## common knowledge — a tag naming the source and the day under the
## estimate, coloured by the column it stands in. A run of facts from one
## letter names it once, under the first (the colour still marks each).
func __fill_estimates(estimates: Array[FactCard.Estimate]) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var last_tag := ""
	for known in estimates:
		var label := __name_of(known)
		var text := Words.text(data, state, known.text)
		# a stance leads to its realm's page
		var value: Control = page_link(known.code, text, known.leads_to) if known.leads_to != null \
			else card_line(text, &"CardText")
		if Msg.is_blank(known.tag):
			_fields.add_child(_field_row(label, value))
			last_tag = ""
			continue
		var colour := MapPalette.named(data, "intel_" + known.column)
		value.add_theme_color_override("font_color", colour)  # the report's column, data
		var source := Words.text(data, state, known.tag)
		if source == last_tag:
			_fields.add_child(_field_row(label, value))
			continue
		last_tag = source
		var tag := card_line(last_tag, &"CardTag")
		tag.add_theme_color_override("font_color", colour)  # the report's column, data
		var cell := VBoxContainer.new()
		cell.name = "Estimate"
		cell.add_theme_constant_override("separation", 0)
		cell.add_child(value)
		cell.add_child(tag)
		_fields.add_child(_field_row(label, cell))


## A window onto the world map around a place, PREVIEW_SPAN native px
## across, drawn from the same terrain mesh as the map (no render exists).
func _set_preview(center: Vector2) -> void:
	_preview.show_place(center)


## A card button's order: through the session to the kernel, which validates and executes it
## and announces the state change; then the card is drawn again.
func _give_order(request: ActionRequest) -> void:
	var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
	if not outcome.ok:
		if _page != null:
			show_page(_page)   # what refused it has moved since the page was drawn
			if not _open:
				return
		_hint.text = Words.text(session.kernel.data, session.kernel.state, outcome.error)
		_hint.visible = _hint.text != ""
		await get_tree().process_frame   # laid out, then brought into the scroll
		_scroll.ensure_control_visible(_hint)
		return
	if request.action_code == "SPY_SEND":
		# A spy is sent from any land card — manor, province or burg — and
		# _shown_manor may be stale from an earlier manor card, so a refresh
		# here would silently swap the shown card for the wrong manor's.
		for reason: Variant in outcome.reasons_under("intel"):
			session.publish_news(reason)
		return
	if request.action_code == RealmOrders.WORKS:
		session.publish_news(CourtWords.done(session.kernel.data, session.kernel.state, request.action_code))
		show_province(_card.code)
		return
	if _page != null:
		show_page(_page)
	elif _shown_manor >= 0:
		show_manor(_shown_manor)


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The card in the current language.
func reword() -> void:
	if not _open:
		return
	if _page != null:
		show_page(_page)
	elif _line_card != null:
		show_lines(_line_card)
	elif _card != null:
		show_card(_card)



func _clear() -> void:
	_page = null
	for box in [_fields, _stats, _rates, _slots, _features, _production, _money, _lines, _actions]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	card_stats.cells.clear()
	card_slots.menu = null
	card_slots.button = null
	card_painting.clear()
	_hint.visible = false
	_hint.text = ""
	_preview.visible = false


func _set_ask(ask: String) -> void:
	_ask_text = ask
	_ask.visible = ask_enabled and ask != ""


## One line of the card in a theme kind (CardText the body, CardLabel a
## label), written in whichever ink the column's theme gives it.
static func card_line(text: String, kind: StringName = &"CardText") -> Label:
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


func shown_manor() -> int:
	return _shown_manor

func shown_province() -> String:
	return _shown_province


func shown_house() -> String:
	return __page_of(MapTarget.Kind.HOUSE)


func shown_realm() -> String:
	return __page_of(MapTarget.Kind.REALM)


func shown_faction() -> String:
	return __page_of(MapTarget.Kind.FACTION)


func __page_of(kind: MapTarget.Kind) -> String:
	return _page.code if _page != null and _page.kind == kind else ""
