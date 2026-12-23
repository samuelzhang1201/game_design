extends SessionTest
## The detail column's cards (after Azgaar's burg
## editor): heraldry, a field grid, feature and goods glyphs, money, and a
## preview of the map around the place — for towns and the player's own
## provinces; lines for everything else and only the basics abroad.

func _panel() -> MapDetailPanel:
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	p.ask_enabled = true
	return p

func _grid_texts(p: MapDetailPanel) -> Array[String]:
	var out: Array[String] = []
	for l in p.fields().find_children("*", "Label", true, false):
		out.append((l as Label).text)
	return out

func test_a_town_gets_a_card() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var realm: Dictionary = session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]
	var code := String(realm["capital_burg"])
	p.show_entry({"title": "x", "lines": ["y"], "ask": "?", "obj": {"kind": "burg", "code": code}})
	await wait_process_frames(1)
	assert_true(p.visible)
	assert_eq(p.title_label().text, String(session.kernel.data.burgs[code]["label"]))
	assert_true(p.subtitle_label().visible, "the province and kingdom line")
	var texts := _grid_texts(p)
	assert_has(texts, "Population")
	assert_has(texts, "Culture")
	# features, goods and purses are rows under their
	# sections, not loose boxes below the card
	assert_false(p.features_row().visible, "no loose feature row")
	assert_false(p.production_box().visible, "no loose goods box")
	var features: HBoxContainer = p.fields().find_child("Field_features", false, false)
	assert_not_null(features, "a Features row")
	assert_ne((features.get_child(1) as Label).text, "", "its features named beside its label")
	var trade := p.fields().get_node_or_null("Section_trade")
	assert_not_null(trade, "a Trade heading")
	var goods: HBoxContainer = p.fields().find_child("Field_production", false, false)
	assert_not_null(goods, "a Production row")
	assert_gt(goods.get_index(), trade.get_index(), "under the Trade heading")
	assert_gt((goods.get_child(1) as Control).get_child_count(), 0, "a line a good")
	assert_has(texts, "Wealth")
	assert_has(texts, "Treasury")
	assert_true(p.preview().visible, "a window onto the map")
	assert_not_null(p.preview().mesh, "drawn from the terrain mesh, not a picture")
	assert_true(p.ask_button().visible)
	assert_eq(p.rows().get_child_count(), 0, "no plain lines on a card")

func test_own_province_gets_a_card_and_foreign_land_the_basics() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	# The crown's OWN province (not merely any province of the realm — the
	# fog reads "full" only where the crown itself controls,
	# MapManors.home_province).
	var mine := MapManors.home_province(session.kernel.data, session.kernel.state)
	p.show_province(mine)
	await wait_process_frames(1)
	assert_true(p.visible)
	assert_has(_grid_texts(p), "Held by")
	assert_has(_grid_texts(p), "Towns")
	assert_true(p.preview().visible)
	assert_false(p.hint_label().visible)
	var foreign := ""
	for code: String in session.kernel.data.provinces:
		if String(session.kernel.data.provinces[code]["kingdom_code"]) != session.kernel.data.resolve_realm("player_realm"):
			foreign = code
			break
	p.show_province(foreign)
	await wait_process_frames(1)
	var texts := _grid_texts(p)
	assert_has(texts, "Held by")
	assert_false(texts.has("Population"), "no details abroad")
	assert_false(p.preview().visible, "no window onto foreign land")
	# The intel rows (People, Wealth, Stance) stand in place of the blanket
	# hint, which shows only when there is nothing at all to report.
	assert_false(p.hint_label().visible, "the intel rows replace the hint")
	assert_has(texts, "People", "the fogged row instead of an exact figure")

## The card's shield wears generated arms: a province its
## house's, a manor its holding house's, a town its province's house's.
func test_a_card_wears_the_arms_of_its_house() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var mine := MapOwnership.provinces_of(session.kernel.data, session.kernel.state, session.kernel.data.resolve_realm("player_realm"))[0]
	p.show_province(mine)
	await wait_process_frames(1)
	var house := MapObjects.house_name_of(session.kernel.data, mine)
	assert_not_null(p.shield().texture)
	assert_same(p.shield().texture, HouseArms.texture_of_house(session.kernel.data, session.kernel.state, house))
	var cell: int = MapManors.manors_of_province(session.kernel.data, mine, session.kernel.state)[0]
	p.show_manor(cell)
	await wait_process_frames(1)
	assert_same(p.shield().texture,
		HouseArms.texture_of_house(session.kernel.data, session.kernel.state, MapManors.owner_of(session.kernel.data, session.kernel.state, cell)))
	var town := String(session.kernel.data.provinces[mine]["capital_burg"])
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "burg", "code": town}})
	await wait_process_frames(1)
	assert_same(p.shield().texture, HouseArms.texture_of_house(session.kernel.data, session.kernel.state, house))

## Clicking a regiment opens its painted card: its arms as
## icons, the kingdom's arms on the shield, no town sums or map window.
func test_a_regiment_opens_its_painted_card() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var r: Dictionary = MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "army", "code": String(r["regiment_code"])}})
	await wait_process_frames(1)
	assert_true(p.visible)
	assert_eq(p.title_label().text, String(r["label"]))
	assert_eq(p.rows().get_child_count(), 0, "no plain lines")
	assert_false(p.preview().visible, "no window onto the map")
	assert_same(p.shield().texture, HouseArms.texture_of_kingdom(session.kernel.data, mine))
	# its facts are named rows under the sections, as a
	# province's are, with no bare icon grid; each keeps its tooltip.
	assert_false(p.card_stats.grid_node.visible, "no icon grid")
	for sec in ["ranks", "ground", "supply"]:
		assert_not_null(p.fields().get_node_or_null("Section_" + sec), sec)
	var morale: HBoxContainer = p.fields().find_child("Field_army_morale", false, false)
	assert_not_null(morale, "a Morale row")
	var label: Label = morale.get_meta("field_label")
	assert_eq(label.text, "Morale")
	assert_eq(label.theme_type_variation, &"CardStatName")
	assert_string_ends_with(p.card_stats.text_of("army_morale"), " of 100")
	assert_string_starts_with(p.card_stats.tooltip_of("army_morale"), "Morale — ")
	for key in ["army_height", "army_supply", "army_supply_line"]:
		assert_false("×" in p.card_stats.text_of(key), key + " shows no multiplier")
		assert_false("≈" in p.card_stats.text_of(key), key + " shows no estimate mark")

## A broken supply line: the card's Line row is written in
## CardWarn, the paper's rubric red; a flowing line in the card's own ink.
func test_a_broken_supply_line_is_written_in_the_warning_ink() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and session.kernel.state.regiments.has(String(r["regiment_code"])):
			code = String(r["regiment_code"])
			break
	var town := String(TownStores.realm_towns(session.kernel.data, session.kernel.state)[0])
	var rec := SupplyLines.new_record(town, 1000, 1)
	rec["state"] = SupplyLines.FRONT
	session.fixture(func(s: GameState) -> void: s.supply_lines[code] = rec)
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "army", "code": code}})
	await wait_process_frames(1)
	var cell: Label = p.fields().find_child("Stat_army_supply_line", true, false)
	assert_not_null(cell)
	assert_eq(cell.theme_type_variation, &"CardWarn")
	session.fixture(func(_s: GameState) -> void: rec["state"] = SupplyLines.FLOWING)   # rec is the state's own line
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "army", "code": code}})
	await wait_process_frames(1)
	cell = p.fields().find_child("Stat_army_supply_line", true, false)
	assert_eq(cell.theme_type_variation, &"CardFigure", "a flowing line in the card's own ink")


## A courier's card flies his kingdom's arms, as his regiment's does.
func test_a_courier_flies_his_kingdoms_arms() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state):
		if String(r.get("is_naval", "0")) != "1":
			code = String(r["regiment_code"])
			break
	var c: Dictionary = session.fixture(func(st: GameState) -> Variant: return CourierSystem.dispatch(session.kernel.data, st, CourierSystem.ORDINARY, code,
		{"action_code": "ARMY_GARRISON"}))
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "courier", "id": int(c["id"])}})
	await wait_process_frames(1)
	assert_true(p.visible)
	assert_eq(p.title_label().text, Words.text(session.kernel.data, session.kernel.state, CourierCard.title(session.kernel.data, session.kernel.state, int(c["id"]))))
	assert_not_null(HouseArms.texture_of_kingdom(session.kernel.data, mine), "the realm has arms to fly")
	assert_same(p.shield().texture, HouseArms.texture_of_kingdom(session.kernel.data, mine))

func test_other_objects_keep_their_lines() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var route: String = session.kernel.data.routes.keys()[0]
	p.show_entry({"title": "A road", "lines": ["Road", "Length: 3 km"], "ask": "?",
		"obj": {"kind": "route", "code": route}})
	await wait_process_frames(1)
	assert_eq(p.title_label().text, "A road")
	assert_eq(p.rows().get_child_count(), 2)
	assert_eq(p.fields().get_child_count(), 0)
	assert_false(p.preview().visible)
	p.show_entry({})
	assert_false(p.visible)

## A manor gets a card with its orders (MANOR_SYSTEM.md §3): a BUY button
## for another house's manor, which runs the order through the session and redraws
## the card as the crown's, with SELL and BUILD buttons in its place.
func test_a_manor_card_buys_the_manor_from_its_button() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 100000.0)
	# A manor the lord may buy: another house's, in a
	# province bordering the crown's own, paid from the lord's purse.
	session.fixture(func(s: GameState) -> void: s.metrics["lord_gold"] = 100000.0)
	session.fixture(func(s: GameState) -> void: s.metrics["lord_civil"] = 100000.0)
	var p := _panel()
	await wait_process_frames(1)
	var realm := session.kernel.data.resolve_realm("player_realm")
	var cell := -1
	for province: String in MapOwnership.provinces_of(session.kernel.data, session.kernel.state, realm):
		for c: int in MapManors.manors_of_province(session.kernel.data, province):
			if not MapManors.is_crowns(session.kernel.data, session.kernel.state, c) \
					and String(MapManors.purchase_kind(session.kernel.data, session.kernel.state, c)["kind"]) == "domestic":
				cell = c
				break
		if cell >= 0:
			break
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(1)
	assert_true(p.visible)
	assert_eq(p.shown_manor(), cell)
	assert_eq(p.title_label().text, MapManors.label_of(session.kernel.data, cell))
	# Fog: this manor is
	# "general" — a house's, in a realm province the crown does not
	# control — but the price is not one of the fogged figures, so it still
	# carries the exact asking price beside the BUY button that names it.
	assert_string_contains(p.card_stats.tooltip_of("manor_price"), "Asking price", "the price is an icon with its tooltip")
	var buttons := p.actions_box().get_children()
	# BUY, seizing off, and every land card's spy button.
	assert_eq(buttons.size(), 2, "BUY and Send a spy, seizing off")
	var buy := buttons[0] as Button
	assert_false(buy.disabled)
	assert_true(buy.text.begins_with("Buy"), "a command, in title case (ui_command_style)")
	buy.pressed.emit()
	await wait_process_frames(1)
	assert_true(MapManors.is_crowns(session.kernel.data, session.kernel.state, cell), "the order ran")
	assert_eq(p.card_stats.text_of("manor_owner"), "The crown", "the card redrew from the new state")
	# The purchase alone does not hand the crown the whole province (its
	# house still holds the rest), so the card stays "general" — but its
	# orders stand exactly as a full card's would: SELL is always the
	# crown's to give, and BUILD (which needs the province itself, not just
	# the manor) still offers its dropdown, disabled with the reason.
	var after: Array[String] = []
	for b in p.actions_box().get_children():
		after.append((b as Button).text.get_slice(" ", 0) if b is Button else String(b.name))
	assert_has(after, "Sell")
	assert_has(after, "BuildRow", "the buildings are one dropdown (2026-09-14)")

## A spy the treasury cannot afford is disabled too
## — the same treatment as every other card button, shown here
## on the simplest land card there is.
func test_a_towns_spy_button_is_disabled_when_the_treasury_cannot_pay() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0.0)
	var p := _panel()
	await wait_process_frames(1)
	# A town outside the crown's controlled provinces (those are refused before the purse is asked).
	var code := ""
	var burgs := session.kernel.data.burgs.keys()
	burgs.sort()
	for b: String in burgs:
		if not SpySystem.province_controlled(session.kernel.data, session.kernel.state, String(session.kernel.data.burgs[b].get("province_code", ""))):
			code = b
			break
	assert_ne(code, "", "a town the crown does not control")
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "burg", "code": code}})
	await wait_process_frames(1)
	var spy: Button = null
	for b in p.actions_box().get_children():
		if b is Button and String((b as Button).name).begins_with("SPY_SEND"):
			spy = b as Button
	assert_not_null(spy, "the town card offers a spy button")
	assert_true(spy.disabled, "the treasury cannot pay for the spy")
	assert_string_contains(spy.tooltip_text, "afford")

## The slot row: one box per slot; a BUILD fills one with
## the work's icon and its days, and the cross beneath it pulls it down.
func test_a_manor_card_shows_its_slots_and_a_build_fills_one() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 100000.0)
	session.fixture(func(s: GameState) -> void: s.metrics["lord_gold"] = 100000.0)
	session.fixture(func(s: GameState) -> void: s.metrics["lord_civil"] = 100000.0)
	var p := _panel()
	await wait_process_frames(1)
	var cell := -1
	for c: int in MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
			session.kernel.data.resolve_realm("player_realm")):
		cell = c
		break
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(1)
	var slots := ManorBuildings.slots_of(session.kernel.data, cell)
	assert_eq(p.card_slots.slots_node.get_child_count(), slots, "one box per slot")
	assert_not_null(p.card_slots.slots_node.find_child("Slot_empty_0", true, false), "all empty")
	assert_null(p.card_slots.slots_node.find_child("DEMOLISH_mill", true, false))
	# The buildings are ONE dropdown: pick the first one the
	# manor may raise now, and BUILD it.
	assert_not_null(p.card_slots.menu, "a build dropdown")
	var code := ""
	for i in p.card_slots.menu.item_count:
		if not p.card_slots.menu.is_item_disabled(i):
			code = String(p.card_slots.menu_codes()[i])
			break
	assert_ne(code, "", "something can be built on the crown's manor")
	var row: Dictionary = session.kernel.data.manor_buildings[code]
	assert_true(p.card_slots.select(code))
	assert_true(p.card_slots.menu.get_item_text(p.card_slots.menu.selected).ends_with("d"), "the days are on the entry")
	assert_string_contains(p.card_slots.menu.get_item_tooltip(p.card_slots.menu.selected), String(row["label"]),
		"the entry says what the building yields")
	assert_eq(p.card_slots.menu.tooltip_text, p.card_slots.menu.get_item_text(p.card_slots.menu.selected),
		"the whole entry is in the tooltip where the column cuts it")
	assert_false(p.card_slots.button.disabled)
	p.card_slots.button.pressed.emit()
	await wait_process_frames(1)
	assert_true(ManorBuildings.is_building(session.kernel.state, cell, code), "the order ran")
	var ghost: Control = p.card_slots.slots_node.find_child("Slot_" + code, true, false)
	assert_not_null(ghost, "the slot took the work")
	var ghost_style := ghost.get_theme_stylebox("panel") as StyleBoxFlat
	assert_not_null(ghost_style)
	assert_lt(ghost_style.bg_color.a, 0.5, "a work is a see-through box")
	assert_eq(ghost_style.border_width_left, 0, "its edge is the drawn dashes, not a solid border")
	var days: Label = p.card_slots.slots_node.find_child("Days", true, false)
	assert_not_null(days, "a work shows its days")
	assert_eq(days.text, "%dd" % int(float(row["build_days"])))
	# Gold hurries the masons: one HURRY button per work.
	var hurry: Button = p.actions_box().find_child("MANOR_RUSH_" + code, true, false)
	assert_not_null(hurry, "a work in progress offers to be hurried")
	var per_click := int(session.kernel.data.bal("manor_rush_days_per_click"))
	assert_eq(hurry.text, UiPalette.command_text("HURRY %s — %dg" % [String(row["label"]).to_upper(),
		per_click * int(session.kernel.data.bal("build_rush_gold_per_day"))]))
	assert_false(hurry.disabled)
	hurry.pressed.emit()
	await wait_process_frames(1)
	assert_eq(ManorBuildings.work_days_left(session.kernel.data, session.kernel.state, cell, code),
		int(float(row["build_days"])) - per_click, "the days came off")
	assert_eq(p.card_slots.slots_node.get_child_count(), slots)
	assert_false(p.card_slots.menu_codes().has(code), "no second one offered")
	var cross: Button = p.card_slots.slots_node.find_child("DEMOLISH_" + code, true, false)
	assert_not_null(cross)
	assert_false(cross.disabled)
	cross.pressed.emit()
	await wait_process_frames(1)
	assert_false(ManorBuildings.is_building(session.kernel.state, cell, code), "stopped")
	assert_null(p.card_slots.slots_node.find_child("Slot_" + code, true, false))
	assert_true(p.card_slots.menu_codes().has(code), "offered again")
	# A finished building fills its slot with its art, solid, not a ghost.
	assert_true(session.fixture(func(st: GameState) -> Variant: return ManorBuildings.build(session.kernel.data, st, cell, code, "test: stood")))
	p.show_manor(cell)
	await wait_process_frames(1)
	var done: Control = p.card_slots.slots_node.find_child("Slot_" + code, true, false)
	assert_not_null(done)
	assert_null(done.find_child("Days", true, false), "no days on a standing building")
	var icon: ResourceIcon = done.find_child("*", true, false) as ResourceIcon
	if icon == null:
		for n in done.find_children("*", "", true, false):
			if n is ResourceIcon:
				icon = n
				break
	assert_not_null(icon, "the building's icon stands in its slot")
	assert_eq(icon.modulate.a, 1.0, "solid, not a ghost")

## The manor card's face: the estate's painting pinned over
## the card at a third of its height (when its file is installed), the facts
## as icons with a short value and a full tooltip, and the output a month
## good by good — the same line the month's settlement reads.
func test_a_manor_card_shows_its_painting_its_facts_as_icons_and_its_output_rates() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	p.size = Vector2(240, 600)
	await wait_process_frames(1)
	var cell := -1
	for c: int in MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
			session.kernel.data.resolve_realm("player_realm")):
		cell = c
		break
	assert_gt(cell, -1)
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(2)
	var card := MapCards.manor_card(session.kernel.data, session.kernel.state, cell)
	var path := CardArt.painting(card)
	assert_string_contains(path, "res://assets/2D/paintings/estates/", "every manor names its painting")
	assert_eq(p.card_painting.box.visible, UiPalette.load_art(path) != null, "shown when the art is installed")
	if p.card_painting.box.visible:
		# Cut to its scene: a band ui_manor_painting_aspect wide
		# to 1 high, never over ui_manor_painting_max_share of the card.
		var h := p.card_painting.box.custom_minimum_size.y
		assert_lte(h, maxf(p.size.y * session.kernel.data.bal("ui_manor_painting_max_share"), 72.0) + 1.0,
			"at most its share of the card")
		assert_almost_eq(h, maxf(minf(p.card_painting.box.size.x / session.kernel.data.bal("ui_manor_painting_aspect"),
			p.size.y * session.kernel.data.bal("ui_manor_painting_max_share")), 72.0), 1.0, "its scene's band")
	assert_eq(p.fields().get_child_count(), 0, "a manor has no text rows, only icons")
	# Named rows in sections (ui_manor_card_rows): one column.
	assert_eq(p.card_stats.grid_node.columns, 1, "a manor's facts are named rows")
	assert_not_null(p.card_stats.grid_node.get_node_or_null("Section_holding"), "grouped under their sections")
	for key in ["manor_owner", "manor_province", "manor_people", "manor_tax", "manor_focus",
			"manor_defence", "manor_slots", "manor_value", "manor_price"]:
		assert_ne(p.card_stats.text_of(key), "", key)
		assert_ne(p.card_stats.tooltip_of(key), "", "%s explains itself" % key)
	assert_string_contains(p.card_stats.tooltip_of("manor_tax"), "gold a month")
	var line := ManorEconomy.line_of(session.kernel.data, session.kernel.state, cell, session.kernel.state.tick)
	var units: Dictionary = line["units"]
	assert_false(units.is_empty(), "the crown's manor makes something")
	for good: String in units:
		var row := p.card_stats.rates_box().find_child("Rate_" + good, true, false)
		assert_not_null(row, "%s has its rate" % good)
		if row != null:
			# Under "Each Month" the figure alone (the heading says it).
			assert_eq((row.find_child("Rate", true, false) as Label).text, UiPalette.format_int(int(units[good])))
			var icon_path := GameArt.path(GameArt.GOODS_ICONS, good)
			if icon_path != "" and ResourceLoader.exists(icon_path):
				var pic := row.get_child(0) as TextureRect
				assert_not_null(pic, "%s draws its art" % good)
				if pic != null:
					assert_eq(pic.texture.resource_path, icon_path, "%s wears its colour icon" % good)
					assert_eq(pic.modulate, Color.WHITE, "a colour icon is not tinted")

## A reported fact on a card: in the fixed 240 px column "≈ 9,600–18,800
## (spy · Spring 5, Year 1)" would wrap over four lines beside a label column
## as wide as itself. So the estimate stands alone, the tag under it small and
## in its column's colour, and the label column only as wide as its words.
func test_a_reported_fact_wears_a_small_tag_under_its_estimate() -> void:
	session.run(&"start_campaign", [42])
	Intel.dev_all = false
	var p := _panel()
	p.size = Vector2(240, 600)
	await wait_process_frames(1)
	var realm := session.kernel.data.resolve_realm("player_realm")
	var cell := -1
	var ids := session.kernel.data.manors.keys()
	ids.sort()
	for c: int in ids:
		var prov := MapManors.province_of(session.kernel.data, c, session.kernel.state)
		if prov != "" and MapOwnership.owner_of(session.kernel.data, session.kernel.state, prov) != realm:
			cell = c
			break
	var at := MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells[cell])
	session.fixture(func(st: GameState) -> void: MissiveLog.add(session.kernel.data, st, SpySystem.report(session.kernel.data, st, at, 900, 0)))
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(2)
	var row := p.fields().get_node_or_null("Field_People") as HBoxContainer
	assert_not_null(row, "the People row")
	if row == null:
		return
	var label := row.get_child(0) as Label
	var cell_box := row.get_child(1) as VBoxContainer
	assert_not_null(cell_box, "the estimate and its tag stand in one cell")
	if cell_box == null:
		return
	var value := cell_box.get_child(0) as Label
	var tag := cell_box.get_child(1) as Label
	assert_true(value.text.begins_with("≈") and not value.text.contains("("), "the estimate alone: " + value.text)
	assert_string_contains(tag.text, "spy")
	assert_lt(tag.get_theme_font_size("font_size"), value.get_theme_font_size("font_size"), "the tag is small")
	assert_eq(tag.get_theme_color("font_color"), MapPalette.named(session.kernel.data, "intel_credible"))
	assert_lt(label.size.x, cell_box.size.x, "the label column is only as wide as its words")
	# one letter's facts name it once, under the first
	var tags := p.fields().find_children("Estimate", "VBoxContainer", true, false).size()
	assert_eq(tags, 1, "one tag for one letter's run of facts")


## A foreign manor's card: the facts read "—", and Send a spy must stand
## close by them — the FIRST order, with no empty section's spacing
## between the facts and the orders: behind BUY and five empty sections'
## separations the spy button would sit below the card's scroll fold.
func test_a_foreign_manor_card_offers_its_spy_first_and_wastes_no_room() -> void:
	session.run(&"start_campaign", [42])
	Intel.dev_all = false
	var p := _panel()
	await wait_process_frames(1)
	var realm := session.kernel.data.resolve_realm("player_realm")
	var cell := -1
	var ids := session.kernel.data.manors.keys()
	ids.sort()
	for c: int in ids:
		var prov := MapManors.province_of(session.kernel.data, c, session.kernel.state)
		if prov != "" and MapOwnership.owner_of(session.kernel.data, session.kernel.state, prov) != realm \
				and String(MapManors.purchase_kind(session.kernel.data, session.kernel.state, c)["kind"]) != "":
			cell = c
			break
	assert_gt(cell, -1, "a foreign manor with an order besides the spy")
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(1)
	var buttons := p.actions_box().get_children()
	assert_gt(buttons.size(), 1, "the spy and at least one other order")
	assert_true(String(buttons[0].name).begins_with("SPY_SEND"), "the spy is the first order on foreign land")
	for box: Control in [p.card_stats.rates_box(), p.features_row(), p.production_box(), p.rows()]:
		assert_false(box.visible, "an empty section takes no room: " + String(box.name))
	# ...and a full card keeps its own sections and order.
	var home := MapManors.manors_of_province(session.kernel.data, MapManors.home_province(session.kernel.data, session.kernel.state))
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": int(home[0])}})
	await wait_process_frames(1)
	assert_true(p.card_stats.rates_box().visible, "a manor the crown controls shows its output")
	assert_false(String(p.actions_box().get_child(0).name).begins_with("SPY_SEND"))


## The BUY button's full label ("BUY — 1,234 gold from the crown's
## treasury") would run past two lines of the fixed 240 px left column
## (ScreenLayout.LEFT_WIDTH), so it reads short,
## like the BUILD button beside it, with the whole line as its tooltip.
func test_the_buy_button_fits_the_column_and_keeps_its_full_text_as_a_tooltip() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 100000.0)
	var p := _panel()
	await wait_process_frames(1)
	var realm := session.kernel.data.resolve_realm("player_realm")
	var cell := -1
	var ids := session.kernel.data.manors.keys()
	ids.sort()
	for c: int in ids:
		var prov := MapManors.province_of(session.kernel.data, c, session.kernel.state)
		if prov != "" and MapOwnership.owner_of(session.kernel.data, session.kernel.state, prov) != realm \
				and String(MapManors.purchase_kind(session.kernel.data, session.kernel.state, c)["kind"]) == "foreign":
			cell = c
			break
	assert_gt(cell, -1, "a manor the crown may buy across the border")
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
	await wait_process_frames(1)
	var buy: Button = null
	for b in p.actions_box().get_children():
		if b is Button and String(b.name).begins_with("MANOR_BUY"):
			buy = b as Button
	assert_not_null(buy, "the card offers BUY")
	assert_false(buy.disabled, "the treasury can pay")
	assert_true(buy.text.begins_with("Buy"), "a command, in title case (ui_command_style)")
	assert_string_contains(buy.tooltip_text, "from the crown's treasury",
		"the full line survives as the button's tooltip")
	var font := buy.get_theme_font("font")
	var px := buy.get_theme_font_size("font_size")
	var width := font.get_string_size(buy.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	assert_lt(width, ScreenLayout.LEFT_WIDTH,
		"BUY's short text fits the fixed column on one line (%d of %d px)" % [width, ScreenLayout.LEFT_WIDTH])


## A report on the same spot as the card's subject, so Intel._latest's
## tier-3 "point" match hits a manor, province or burg query alike (distance
## 0, same province).
func _point_report(centre: Vector2) -> void:
	session.fixture(func(st: GameState) -> void: MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", st.absolute_day(),
		MissiveLog.subject("point", "", -1, centre), "A spy report",
		[MissiveLog.span("people", "People", 9600, 18800)])))


## The fogged/reported cards' fact LABELS (_intel_rows' row["label"], e.g.
## "People"/"Tax"/"Wealth"/"Stance") are drawn with autowrap OFF ("only as
## wide as their words") — nothing catches a label that runs wide. This
## builds the longest-labelled cards the left column ever shows — a foreign
## manor, province and burg, each fogged and then with a spy report on top
## — and holds the whole card's minimum width under the fixed 240 px column
## (ScreenLayout.LEFT_WIDTH); the panel sits in the column with nothing
## between it and the column's own edge, so this is the real invariant, not
## an approximation of it.
func test_the_longest_fogged_and_reported_fact_labels_never_widen_the_left_column() -> void:
	session.run(&"start_campaign", [42])
	Intel.dev_all = false
	var realm := session.kernel.data.resolve_realm("player_realm")
	var p := _panel()
	await wait_process_frames(1)

	# a foreign manor
	var manor_cell := -1
	var manor_ids := session.kernel.data.manors.keys()
	manor_ids.sort()
	for c: int in manor_ids:
		var prov := MapManors.province_of(session.kernel.data, c, session.kernel.state)
		if prov != "" and MapOwnership.owner_of(session.kernel.data, session.kernel.state, prov) != realm:
			manor_cell = c
			break
	assert_gt(manor_cell, -1, "a foreign manor")
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": manor_cell}})
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a fogged foreign manor's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])
	_point_report(MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells.get(manor_cell, {"vertex_ids": PackedInt32Array()})))
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": manor_cell}})
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a reported foreign manor's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])

	# a foreign province
	var foreign_prov := ""
	var prov_codes := session.kernel.data.provinces.keys()
	prov_codes.sort()
	for code: String in prov_codes:
		if MapOwnership.owner_of(session.kernel.data, session.kernel.state, code) != realm:
			foreign_prov = code
			break
	assert_ne(foreign_prov, "", "a foreign province")
	var prov_row: Dictionary = session.kernel.data.provinces[foreign_prov]
	var prov_centre := Vector2(float(prov_row.get("center_x", 0)), float(prov_row.get("center_y", 0)))
	p.show_province(foreign_prov)
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a fogged foreign province's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])
	_point_report(prov_centre)
	p.show_province(foreign_prov)
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a reported foreign province's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])

	# a foreign burg
	var foreign_burg := ""
	var burg_codes := session.kernel.data.burgs.keys()
	burg_codes.sort()
	for code: String in burg_codes:
		var b: Dictionary = session.kernel.data.burgs[code]
		if MapOwnership.owner_of(session.kernel.data, session.kernel.state, String(b["province_code"])) != realm:
			foreign_burg = code
			break
	assert_ne(foreign_burg, "", "a foreign town")
	var burg_row: Dictionary = session.kernel.data.burgs[foreign_burg]
	var burg_centre := Vector2(float(burg_row["x"]), float(burg_row["y"]))
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "burg", "code": foreign_burg}})
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a fogged foreign town's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])
	_point_report(burg_centre)
	p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "burg", "code": foreign_burg}})
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"a reported foreign town's card fits the column (%d of %d px)" %
		[p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])

	# the kingdom card (CountryPanel), a foreign kingdom with the longest
	# words the fog ever shows ("many thousands", stance, court)
	var country := CountryPanel.create()
	add_child_autofree(country)
	var foreign_kingdom := ""
	var kingdom_codes := session.kernel.data.kingdoms.keys()
	kingdom_codes.sort()
	for code: String in kingdom_codes:
		if code != realm:
			foreign_kingdom = code
			break
	assert_ne(foreign_kingdom, "", "a foreign kingdom")
	country.show_country(foreign_kingdom)
	await wait_process_frames(1)
	assert_lte(country.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"the kingdom card fits the column (%d of %d px)" %
		[country.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH])


## The fogged manor card's output row is named for its chief
## good ("<Good> a month"), and the row's label column never wraps — so the
## pack's LONGEST good, with a wide reported span under it, must still fit
## the fixed left column.
func test_the_longest_chief_good_row_fits_the_left_column() -> void:
	session.run(&"start_campaign", [42])
	Intel.dev_all = false
	var realm := session.kernel.data.resolve_realm("player_realm")
	var longest := ""
	for g: Dictionary in session.kernel.data.world_table("economy", "goods").values():
		if String(g.get("label", "")).length() > longest.length():
			longest = String(g["label"])
	var cell := -1
	var ids := session.kernel.data.manors.keys()
	ids.sort()
	for c: int in ids:
		var prov := MapManors.province_of(session.kernel.data, c, session.kernel.state)
		if prov != "" and MapOwnership.owner_of(session.kernel.data, session.kernel.state, prov) != realm:
			cell = c
			break
	var card := MapCards.manor_card(session.kernel.data, session.kernel.state, cell)
	var found := false
	for row: Dictionary in card["intel"]:
		if Words.text(session.kernel.data, session.kernel.state, row["label"]).ends_with(" a month"):
			row["label"] = "%s a month" % longest
			row["text"] = "≈ 10,000–20,000"
			row["tag"] = "spy · Spring 30, Year 1"
			row["column"] = "rumour"
			found = true
	assert_true(found, "the card has an output row")
	var p := _panel()
	await wait_process_frames(1)
	p.show_card(card)
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH,
		"'%s a month' fits the column (%d of %d px)" % [longest, p.get_combined_minimum_size().x,
		ScreenLayout.LEFT_WIDTH])

## An idle building (its inputs went unpaid) says so in its slot:
## the art dimmed, an "idle" word under it, and why in the tooltip.
func test_an_idle_building_says_so_in_its_slot() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var cell := -1
	for c: int in MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
			session.kernel.data.resolve_realm("player_realm")):
		if not (ManorEconomy.line_of(session.kernel.data, session.kernel.state, c, session.kernel.state.tick)["units"] as Dictionary).has("iron"):
			cell = c
			break
	assert_true(session.fixture(func(st: GameState) -> Variant: return ManorBuildings.build(session.kernel.data, st, cell, "smithy", "test: a forge")))
	p.show_manor(cell)
	await wait_process_frames(1)
	var working: Control = p.card_slots.slots_node.find_child("Slot_smithy", true, false)
	assert_not_null(working)
	assert_null(p.card_slots.slots_node.find_child("Idle", true, false), "a working forge is not idle")
	session.fixture(func(s: GameState) -> void: s.idle_buildings[str(cell)] = ["smithy"])
	p.show_manor(cell)
	await wait_process_frames(1)
	var slot: Control = p.card_slots.slots_node.find_child("Slot_smithy", true, false)
	assert_not_null(slot)
	assert_string_contains(slot.tooltip_text, "idle: no iron")
	var word: Label = p.card_slots.slots_node.find_child("Idle", true, false)
	assert_not_null(word, "an idle word under the slot")
	var icon: ResourceIcon = null
	for n: Node in slot.find_children("*", "", true, false):
		if n is ResourceIcon:
			icon = n
	assert_not_null(icon)
	assert_almost_eq(icon.modulate.a, session.kernel.data.bal("ui_slot_idle_alpha"), 0.001, "its art dimmed by the balance row")


## A province's facts
## stand under ruled headings, each label at the top of its row and as wide
## as the card's widest, the regiments one line each under a counted head.
func test_a_province_card_reads_in_sections() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var realm: Dictionary = session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]
	var capital := String(session.kernel.data.burgs[String(realm["capital_burg"])]["province_code"])
	p.show_province(capital)
	await wait_process_frames(2)
	assert_not_null(p.fields().get_node_or_null("Section_holding"), "the holding's heading")
	assert_not_null(p.fields().get_node_or_null("Section_land"), "the land's heading")
	var widths := {}
	for row in p.fields().get_children():
		if row is HBoxContainer:
			var label := row.get_child(0) as Label
			assert_eq(label.size_flags_vertical, Control.SIZE_SHRINK_BEGIN, "top-aligned: " + label.text)
			widths[roundi(label.size.x)] = true
	assert_eq(widths.size(), 1, "one label column: %s" % [widths.keys()])
	var arms := p.fields().get_node_or_null("Section_military") as Label
	if arms != null:
		var items := p.fields().find_children("Item*", "Label", false, false).size()
		assert_gt(items, 0, "the regiments one a line")
		assert_string_contains(arms.text, "(%d)" % items, "the head counts them")
	var pop := p.fields().get_node_or_null("Field_population") as HBoxContainer
	assert_not_null(pop)
	if pop != null:
		assert_false((pop.get_child(1) as Label).text.contains(")"), "no machine brackets")
		assert_string_contains((pop.get_child(1) as Label).text, ",", "grouped thousands")


## An entry of the build menu names the building, in either language: the verb is the button's.
func test_a_build_entry_does_not_say_the_verb() -> void:
	session.run(&"start_campaign", [42])
	var p := _panel()
	await wait_process_frames(1)
	var cell: int = MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
		session.kernel.data.resolve_realm("player_realm"))[0]
	var was := TranslationServer.get_locale()
	for lang: String in ["en", "zh"]:
		TranslationServer.set_locale(lang)
		p.show_entry({"title": "x", "lines": [], "ask": "?", "obj": {"kind": "manor", "cell": cell}})
		await wait_process_frames(1)
		var verb := Words.say(session.kernel.data, session.kernel.state, "ui.map.build")
		assert_gt(p.card_slots.menu.item_count, 0)
		for i in p.card_slots.menu.item_count:
			assert_false(p.card_slots.menu.get_item_text(i).begins_with(verb), "%s: %s" % [lang, p.card_slots.menu.get_item_text(i)])
	TranslationServer.set_locale(was)
