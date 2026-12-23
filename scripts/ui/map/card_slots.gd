class_name CardSlots
extends RefCounted
## A manor card's slots — a box a building, a work in progress as a ghost with
## its days, an idle building dimmed — and the dropdown of what it may build.
## MapDetailPanel makes one over its Slots row and hands it how to give an order.

const SLOT_PX := 34.0
const SLOT_STYLE := preload("res://assets/2D/ui/panels/styles/card_slot.tres")
const SLOT_WORK_STYLE := preload("res://assets/2D/ui/panels/styles/card_slot_work.tres")

## The panel that holds this component (its session).
var host: MapDetailPanel
var slots_node: HBoxContainer
## The panel's order giver: give.call(request).
var give: Callable
var menu: OptionButton
var button: Button


func _init(panel: MapDetailPanel, row: HBoxContainer, give_order: Callable) -> void:
	host = panel
	slots_node = row
	give = give_order


## One box per slot of a manor card; nothing for cards with no slots.
func fill(card: Dictionary) -> void:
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
			var row: Dictionary = host.session.kernel.data.manor_buildings.get(code, {})
			var label := Words.data_line(host.session.kernel.data, row, "label") if not row.is_empty() else code
			if bool(entry["work"]):
				# A work in progress is a GHOST of the building:
				# a see-through box with a dashed edge and the
				# building's art faint inside it, until the days are up.
				box.add_theme_stylebox_override("panel", SLOT_WORK_STYLE)
				box.draw.connect(__draw_dashed_edge.bind(box))
				icon.modulate.a = host.session.kernel.data.bal("ui_slot_work_alpha")
				var days := Label.new()
				days.name = "Days"
				days.text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.slot.days_short", {"days": int(entry["days_left"])})
				days.theme_type_variation = &"CardSmall"
				days.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				column.add_child(box)
				column.add_child(days)
				var artisan_pct := int(entry.get("artisan_pct", 0))
				box.tooltip_text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.slot.building_artisans", {"name": label, "n": int(entry["days_left"]), "pct": artisan_pct}) if artisan_pct > 0 else Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.slot.building", {"name": label, "n": int(entry["days_left"])})
			elif (card.get("idle", {}) as Dictionary).has(code):
				# An idle building (its inputs went unpaid) is its
				# art dimmed with the word under it, like a work's days, and
				# why in the tooltip ("idle: no iron").
				var why := String(card["idle"][code])
				icon.modulate.a = host.session.kernel.data.bal("ui_slot_idle_alpha")
				var word := Label.new()
				word.name = "Idle"
				word.text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.slot.idle")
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
				cross.tooltip_text = String(a["label"]) if not Words.refuses(a.get("error", "")) else Words.text(host.session.kernel.data, host.session.kernel.state, a["error"])
				cross.disabled = Words.refuses(a.get("error", ""))
				var request := ActionRequest.make("MANOR_DEMOLISH", (a["params"] as Dictionary).duplicate())
				cross.pressed.connect(func() -> void: give.call(request))
				column.add_child(cross)
		else:
			box.name = "Slot_empty_%d" % i
			var plus := Label.new()
			plus.text = "+"
			plus.theme_type_variation = &"CardPlus"
			plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			box.add_child(plus)
			box.tooltip_text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.slot.empty")
			column.add_child(box)
		slots_node.add_child(column)


## The buildings the manor may raise, as ONE dropdown:
## each entry its art, name, civil cost and days; one still waiting on a
## building it needs is disabled with the reason as its tooltip, the others
## say what they yield. BUILD gives the chosen one.
func add_menu(builds: Array, into: Container) -> void:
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
	# and "Stonecutter — 150 civil, 40d" pushes the fixed column over the map
	# (CLAUDE.md invariant 10): it takes the column's width and clips instead.
	menu.fit_to_longest_item = false
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var first_ok := -1
	for i in builds.size():
		var a: Dictionary = builds[i]
		var code := String((a["params"] as Dictionary)["building"])
		var line: Dictionary = host.session.kernel.data.manor_buildings[code]
		var text := Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.build_entry",
			{"building_upper": code, "civil": int(float(line.get("civil_cost", 0))), "days": int(float(line.get("build_days", 0)))})
		var tex := ResourceIcon.texture_of("bld_" + code)
		if tex != null:
			menu.add_icon_item(tex, text, i)
		else:
			menu.add_item(text, i)
		menu.set_item_metadata(i, a)
		var err := Words.text(host.session.kernel.data, host.session.kernel.state, a.get("error", ""))
		menu.set_item_disabled(i, err != "")
		menu.set_item_tooltip(i, err if err != "" else building_tooltip(host.session.kernel.data, code))
		if err == "" and first_ok < 0:
			first_ok = i
	var go := Button.new()
	go.name = "BuildButton"
	go.text = Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.build")
	go.focus_mode = Control.FOCUS_NONE
	go.theme_type_variation = &"CardCommandSmall"
	go.text = UiPalette.command_label(go.text)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sync := func(index: int) -> void:
		menu.tooltip_text = menu.get_item_text(index) if index >= 0 else ""   # whole, where the column cuts it
		var chosen: Dictionary = menu.get_item_metadata(index) if index >= 0 else {}
		var err := Words.text(host.session.kernel.data, host.session.kernel.state, chosen.get("error", "")) if not chosen.is_empty() else Words.say(host.session.kernel.data, host.session.kernel.state, "ui.map.nothing_to_build")
		go.disabled = chosen.is_empty() or err != ""
		go.tooltip_text = err if err != "" else building_tooltip(host.session.kernel.data, String((chosen["params"] as Dictionary)["building"]))
	menu.item_selected.connect(sync)
	menu.select(first_ok if first_ok >= 0 else 0)
	sync.call(menu.selected)
	go.pressed.connect(func() -> void:
		if menu.selected < 0:
			return
		var chosen: Dictionary = menu.get_item_metadata(menu.selected)
		if not chosen.is_empty() and not Words.refuses(chosen.get("error", "")):
			give.call(ActionRequest.make("MANOR_BUILD", (chosen["params"] as Dictionary).duplicate())))
	row.add_child(menu)
	row.add_child(go)
	into.add_child(row)
	self.menu = menu
	button = go


## What a building yields once it stands, for its menu entry and button:
## "Mill — +6 grain a month, tax +5%, output +15%, +2 civil goods a month".
static func building_tooltip(data: DataRepository, code: String) -> String:
	var row: Dictionary = data.manor_buildings.get(code, {})
	var parts: Array = []
	var units := int(float(row.get("produce_units", 0)))
	var good := String(row.get("produce_good", ""))
	if units > 0 and good != "":
		parts.append(Msg.make("ui.map.yield.produce", {"units": units,
			"good": good}))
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
func __draw_dashed_edge(box: Control) -> void:
	var r := Rect2(Vector2(1.0, 1.0), box.size - Vector2(2.0, 2.0))
	var ink := Color(UiPalette.GOLD, 0.75)
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		box.draw_dashed_line(corners[i], corners[(i + 1) % 4], ink, 1.5, 4.0)


## The building codes the dropdown offers, in its order.
func menu_codes() -> Array:
	var out: Array = []
	if menu == null:
		return out
	for i in menu.item_count:
		out.append(String(((menu.get_item_metadata(i) as Dictionary)["params"] as Dictionary)["building"]))
	return out


## Choose a building in the dropdown as a player would; false when it is not
## offered or cannot be built yet.
func select(code: String) -> bool:
	var i := menu_codes().find(code)
	if i < 0 or menu.is_item_disabled(i):
		return false
	menu.select(i)
	menu.item_selected.emit(i)
	return true
