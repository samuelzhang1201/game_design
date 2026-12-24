class_name MilitaryPanel
extends VBoxContainer
## THE HOST: the realm's host by arm with
## an icon per type and a bar for its size, every regiment with the arm it
## is mostly made of, and the neighbours' strength as far as it is commonly
## known. Kernel truth through the ledger and the pack; refreshed on show.
##
## It lives in the LEFT column (the left column is
## the facts column) while it is open, in place of the realm
## dashboard, with the regiments themselves drawn on the map beside it.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

## Its × was pressed (it is opened from a regiment's card).
signal closed
signal recruitment_requested
signal prisoners_requested
signal battle_reports_requested

var _title: Label
var _summary: Label
var _arms: BarChart
var _regiments: BarChart
## Text rows, not a bar (a neighbour's strength is fogged —
## Intel — and a bar chart cannot draw an estimate's WORDS instead of a
## number).
var _neighbours: VBoxContainer
var _officers: Label

func _enter_tree() -> void:
	session = Session.of(self)


## Put the panel in a screen's left column, hidden until the host is asked for.
static func attach(column: BoxContainer) -> MilitaryPanel:
	var p: MilitaryPanel = create()
	column.add_child(p)
	return p

## The host as the game makes it: scenes/panels/military_panel.tscn 
## (the look lives in the editor), its lines theme kinds the
## column's theme inks; hidden until the host is asked for.
static func create() -> MilitaryPanel:
	return (load("res://scenes/panels/military_panel.tscn") as PackedScene).instantiate()

func _ready() -> void:
	%Prisoners.pressed.connect(func() -> void: prisoners_requested.emit())
	%BattleReports.pressed.connect(func() -> void: battle_reports_requested.emit())
	$Scroll/Body/Recruit.pressed.connect(func() -> void: recruitment_requested.emit())
	_title = $Head/Title
	($Head/Close as Button).pressed.connect(func() -> void: closed.emit())
	_summary = $Scroll/Body/Summary
	_arms = $Scroll/Body/Arms
	_regiments = $Scroll/Body/Regiments
	_neighbours = $Scroll/Body/Neighbours
	_officers = $Scroll/Body/Officers
	# It refreshes live while it is up, so a battle or a muster shows in
	# the column as it happens.
	session.on(&"revision", func() -> void:
		if visible:
			refresh())

func refresh() -> void:
	if session.kernel.state == null:
		return
	var data := session.kernel.data
	var state := session.kernel.state
	var mine := data.resolve_realm("player_realm")
	# By arm: one bar per unit type, its glyph in front, categorical colours in
	# the unit_types order.
	var units: Array = data.world_table("military", "unit_types").keys()
	var counts: Dictionary = {}
	var total := 0.0
	var top := 1.0
	var unknown := 0
	var dated := false
	var readings := {}
	var unknown_arms := {}
	for u: String in units:
		counts[u] = 0
	for row: Dictionary in _regiments_of(mine):
		var code := String(row["regiment_code"])
		var reading := BattlePresentation.known_unit(data, state, code)
		readings[code] = reading
		if reading.is_empty():
			unknown += 1
			unknown_arms[MapRegiments.regiment_arm(data, row)] = true
			continue
		dated = dated or BattlePresentation.awaits_report(data, state, code)
		var count := int(reading.fit) + int(reading.wounded)
		counts[MapRegiments.regiment_arm(data, row)] += count
		total += count
	for u: String in units:
		top = maxf(top, float(counts[u]))
	var arm_rows: Array[BarChart.Row] = []
	for i in units.size():
		var u: String = units[i]
		var said := Words.say(data, state, "ui.military.unknown") if unknown_arms.has(u) else RealmDashboard.compact(counts[u])
		var arm_row := BarChart.Row.new(_label(u), counts[u], said, UiPalette.chart_color("cat_%d" % (i + 1)))
		arm_row.dimension = u
		arm_rows.append(arm_row)
	_arms.set_rows(arm_rows, top)
	var total_text := Words.say(data, state, "ui.military.unknown") if unknown > 0 else RealmDashboard.compact(total)
	_summary.text = Words.say(data, state, "ui.military.summary", {"total": total_text, "n": _regiments_of(mine).size()}) + (Words.say(data, state, "ui.military.latest_readings") if dated or unknown > 0 else "")
	var strength: Variant = WorldLedger.value_of(data, state, "military.kingdoms.%s.strength" % mine)
	if dated or unknown > 0:
		_summary.text += Words.say(data, state, "ui.military.strength_awaiting")
	elif strength != null:
		_summary.text += Words.say(data, state, "ui.military.strength", {"value": RealmDashboard.compact(float(strength))})
	# Regiments: a bar for each, its size, and the arm it is mostly made of.
	var reg_rows: Array[BarChart.Row] = []
	var reg_top := 1.0
	var mine_codes: Array = _regiments_of(mine).map(
		func(r: Dictionary) -> String: return String(r["regiment_code"]))
	for code: String in ArmySystem.ordered(data, state, mine_codes):
		var r := Units.row(data, code, state)
		var reading: Dictionary = readings[code]
		var reg_size := 0 if reading.is_empty() else int(reading.fit) + int(reading.wounded)
		var main_arm := MapRegiments.regiment_arm(data, r)
		reg_top = maxf(reg_top, reg_size)
		var said := Words.say(data, state, "ui.military.awaiting")
		if not reading.is_empty():
			said = Words.say(data, state, "ui.military.people", {"count": RealmDashboard.compact(reg_size)})
			if BattlePresentation.awaits_report(data, state, code):
				said += Words.say(data, state, "ui.military.observed", {"day": int(reading.day)})
			else:
				said += _equipment_note(data, r, main_arm)
		var reg_row := BarChart.Row.new(short(String(r["label"])), reg_size, said,
			UiPalette.chart_color("cat_%d" % (units.find(main_arm) + 1)))
		reg_row.glyph = _glyph(main_arm)
		reg_rows.append(reg_row)
	_regiments.set_rows(reg_rows, reg_top)
	# Neighbours: only what may be SAID of them (Intel) — their strength in
	# common talk, and beneath it the newest spy sighting inside the kingdom
	# (a local count, never the kingdom's strength); text rows,
	# since a bar chart can only draw a number and the true total must never appear.
	# Own remote losses require a received reading too.
	for c in _neighbours.get_children():
		c.free()
	for code: String in String(data.kingdoms[mine].get("neighbor_codes", "")).split("|", false):
		var theirs := 0.0
		for u: String in units:
			var v: Variant = WorldLedger.value_of(data, state, "military.kingdoms.%s.%s" % [code, u])
			theirs += float(v) if v != null else 0.0
		_neighbours.add_child(_row(Words.say(data, state, "ui.military.neighbour", {"realm": String(data.kingdoms[code]["label"]),
			"strength": Intel.magnitude(data, int(theirs))})))
		var seen := sighting(data, state, code)
		if seen != "":
			_neighbours.add_child(_row(seen))
	_neighbours.add_child(_row(Words.say(data, state, "ui.military.yours", {"realm": String(data.kingdoms[mine]["label"]),
		"strength": total_text})))
	# Officers: the marshal and the captain of the guard.
	var lines: Array[String] = []
	var marshal_id := String(state.council.get("marshal", ""))
	if state.characters.has(marshal_id):
		var m: Character = state.characters[marshal_id]
		lines.append(Words.say(data, state, "ui.military.marshal", {"name": m.display_name,
			"martial": int(m.skills["sk_martial"]), "quality": int(state.metrics["army_quality"])}))
	var hale: Character = state.characters.get("char_captain_hale")
	if hale != null:
		lines.append(Words.say(data, state, "ui.military.guard_captain", {"name": hale.display_name}))
	# The threat: the raider king's opinion of us.
	var osric: Character = state.characters.get("char_king_osric")
	if osric != null:
		lines.append(Words.say(data, state, "ui.military.hostile", {"realm": data.realm_label("raider_realm"), "opinion": osric.opinion}))
	_officers.text = "\n".join(lines)

func _regiments_of(kingdom_code: String) -> Array:
	return MapRegiments.regiments_of(session.kernel.data, kingdom_code, session.kernel.state)

## A plain text row for the neighbours block.
func _row(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"CardText"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## The newest spy sighting inside kingdom `code`, or "". A spy counts heads within spy_radius_km of ONE point — every
## foreign regiment near it, whoever's — so it is never the kingdom's
## strength: the kingdom's row keeps its common-talk magnitude, and this
## line beneath says what was seen, where and when. This is a KINGDOM-level
## match (any missive whose subject's province belongs to `code`), which
## Intel.estimate() cannot express; text_of() renders the fact the same way.
static func sighting(repo: DataRepository, state: GameState, code: String) -> String:
	var best: Dictionary = {}
	for m: Dictionary in state.missives:
		if not best.is_empty() and int(m["id"]) < int(best["id"]):
			continue
		if String(m["kind"]) != "spy":
			continue
		var about := MissiveLog.subject_of(m)
		var prov := about.province_in(repo, state)
		if prov == "" or MapOwnership.owner_of(repo, state, prov) != code:
			continue
		for f: Dictionary in m["facts"]:
			if String(f["key"]) == "troops_foreign":
				best = {"id": int(m["id"]), "fact": f, "day": int(m["day"]), "at": about.at}
	if best.is_empty():
		return ""
	var place := Words.text(repo, state, Intel.place_label(repo, state, Vector2(best["at"])))
	var f: Dictionary = best["fact"]
	var count := Words.say(repo, state, "ui.military.no_count") if int(f.get("hi", -1)) == 0 else Words.text(repo, state, Intel.text_of(f))
	return Words.say(repo, state, "ui.military.spy_seen", {"count": count, "place": place, "date": Calendar.date_of_day(int(best["day"]))})

func _label(unit: String) -> String:
	return Words.icon_label(session.kernel.data, unit, unit.capitalize())

func _glyph(unit: String) -> String:
	return String((session.kernel.data.resource_icons.get(unit, {}) as Dictionary).get("icon", ""))

## "3rd (Stotreso) Regiment" -> "3rd Stotreso".
static func short(label: String) -> String:
	return label.replace(" Regiment", "").replace("(", "").replace(")", "")

## Test seams.
func arms_chart() -> BarChart:
	return _arms

func regiments_chart() -> BarChart:
	return _regiments

func neighbours_chart() -> VBoxContainer:
	return _neighbours


## Ships and guns remain equipment, separately named from their crews.
func _equipment_note(repo: DataRepository, row: Dictionary, arm: String) -> String:
	if arm == "fleet":
		return Words.say(repo, null, "ui.military.ships", {"count": UiPalette.format_int(int(row.get(arm, 0)))})
	if int(repo.world_table("military", "unit_types").get(arm, {}).get("crew", 1)) > 1:
		return Words.say(repo, null, "ui.military.equipment", {"count": UiPalette.format_int(int(row.get(arm, 0)))})
	return ""
