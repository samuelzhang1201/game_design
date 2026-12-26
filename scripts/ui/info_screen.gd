class_name InfoScreen
extends Control
## Centered overlay for the bottom bar's CHRONICLE / RELIGION / FAMILIES tabs
## (LAWS is its own screen, LawsScreen), refreshed live on each new kernel
## revision while visible. RELIGION and FAMILIES are a titled table of kernel
## truth (metrics and office holders); CHRONICLE is a column for each story of
## the chapter that has opened (Chronicle).

const STORY := preload("res://scenes/panels/chronicle_story.tscn")

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

var _title: Label
var _grid: GridContainer
var __stories: HBoxContainer
var __nothing_yet: Label
var _current_tab := ""

func _enter_tree() -> void:
	session = Session.of(self)


## Its look is scenes/screens/info_screen.tscn (the look lives in
## the editor); its rows wear the theme's InfoHead / InfoLabel kinds.
func _ready() -> void:
	_title = $Panel/Col/Title
	_grid = $Panel/Col/Table
	__stories = $Panel/Col/Stories
	__nothing_yet = $Panel/Col/NothingYet
	($Panel/Col/CloseButton as Button).pressed.connect(func() -> void: hide())
	session.on(&"revision", func() -> void:
		if visible and _current_tab != "":
			_render())
	hide()

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open tab in the current language; a tab opened later is worded as it opens.
func reword() -> void:
	if visible and _current_tab != "":
		_render()

func show_tab(tab: String) -> void:
	_current_tab = tab
	_render()
	show()

func _render() -> void:
	if session.kernel.state == null:
		return
	_title.text = Words.say(session.kernel.data, session.kernel.state, "ui.scene.hud.bottom_bar.bar.row." + _current_tab.to_lower() + ".text")
	_grid.visible = _current_tab != "CHRONICLE"
	__stories.visible = not _grid.visible
	__nothing_yet.visible = false
	if __stories.visible:
		__show_stories()
		return
	for child in _grid.get_children():
		child.queue_free()
	# Most tabs are a name/value pair; a tab that needs more (FAMILIES) says
	# so with a header row, and the grid widens to match.
	var headers := _headers_for(_current_tab)
	_grid.columns = headers.size() if not headers.is_empty() else 2
	if not headers.is_empty():
		for h: String in headers:
			var label := Label.new()
			label.text = h
			label.theme_type_variation = &"InfoHead"
			_grid.add_child(label)
	for row in _rows_for(_current_tab):
		_add_row_cells(row)

## A column a story. A story never leaves the CHRONICLE once it has opened, so a column is
## filled again rather than made again, and its list stays where the player scrolled it.
func __show_stories() -> void:
	var stories := Chronicle.stories(session.kernel.data, session.kernel.state)
	__stories.visible = not stories.is_empty()
	__nothing_yet.visible = stories.is_empty()
	while __stories.get_child_count() > stories.size():
		var spare := __stories.get_child(-1)
		__stories.remove_child(spare)
		spare.queue_free()
	for i in stories.size():
		if i == __stories.get_child_count():
			__stories.add_child(STORY.instantiate())
		(__stories.get_child(i) as ChronicleStory).fill(session.kernel.data, session.kernel.state, stories[i])


func _add_row_cells(row: Array) -> void:
	for i in row.size():
		var l := Label.new()
		l.text = String(row[i])
		if i == 0:
			l.theme_type_variation = &"InfoLabel"
		_grid.add_child(l)

## Column headings for tabs that are wider than name/value; [] for the rest.
func _headers_for(tab: String) -> Array:
	if tab == "FAMILIES":
		return ["ui.info.house", "ui.info.members", "ui.info.seats", "ui.info.standing"].map(
			func(key: String) -> String: return Words.say(session.kernel.data, session.kernel.state, key))
	return []

func _seat_holder(seat: String) -> Character:
	var id := String(session.kernel.state.council.get(seat, ""))
	return session.kernel.state.characters.get(id)

## Table content per tab — all kernel truth, nothing invented.
func _rows_for(tab: String) -> Array:
	var m: Dictionary = session.kernel.state.metrics
	match tab:
		"FAMILIES":
			return _family_rows()
		"RELIGION":
			var rows2 := [[Words.say(session.kernel.data, session.kernel.state, "ui.info.church_opinion"), str(int(m["church_opinion"]))]]
			var chaplain := _seat_holder("chaplain")
			if chaplain != null:
				rows2.append([Words.say(session.kernel.data, session.kernel.state, "ui.info.chaplain"), Words.say(session.kernel.data, session.kernel.state, "ui.info.chaplain_line", {"name": Msg.person(chaplain.id), "piety": int(chaplain.attributes["piety"])})])
			var cassian: Character = session.kernel.state.characters.get("char_prophet_cassian")
			if cassian != null:
				rows2.append([Words.say(session.kernel.data, session.kernel.state, "ui.info.street_preacher"), Words.say(session.kernel.data, session.kernel.state, "ui.info.preacher_line", {"name": Msg.person(cassian.id), "opinion": cassian.opinion})])
			return rows2
	return []

## The noble houses of the player's own realm, richest first, then by name so
## the order is stable. A house is a family_name shared by living characters
## of the realm the pack binds player_realm to — no separate table to keep in
## step with the roster.
##
## Standing is the mean opinion of the members who have one; the player has no
## opinion of himself, so his own house shows "—" unless a relative is at
## court. Seats come from the live council, not from the roster's ambitions.
func _family_rows() -> Array:
	var realm := session.kernel.data.resolve_realm("player_realm")
	var houses: Dictionary = {}
	for id: String in session.kernel.state.characters:
		var c: Character = session.kernel.state.characters[id]
		if c.kingdom != realm or c.family_name == "" or MilitaryIndex.is_dead(session.kernel.state, id):
			continue
		if not houses.has(c.family_name):
			houses[c.family_name] = {"members": 0, "seats": [], "opinion": 0, "rated": 0}
		var h: Dictionary = houses[c.family_name]
		h["members"] = int(h["members"]) + 1
		if id != "you":
			h["opinion"] = int(h["opinion"]) + c.opinion
			h["rated"] = int(h["rated"]) + 1
		for seat: String in session.kernel.state.council:
			if String(session.kernel.state.council[seat]) == id:
				(h["seats"] as Array).append(Words.text(session.kernel.data, session.kernel.state, session.kernel.data.seats[seat].named()) if session.kernel.data.seats.has(seat) else seat)
		if id == "you":
			(h["seats"] as Array).append(Words.say(session.kernel.data, session.kernel.state, "ui.info.crown"))
	var names := houses.keys()
	names.sort()
	names.sort_custom(func(a, b): return int(houses[a]["members"]) > int(houses[b]["members"]))
	var rows: Array = []
	for house_name: String in names:
		var h: Dictionary = houses[house_name]
		var seats: Array = h["seats"]
		var rated := int(h["rated"])
		rows.append([house_name, str(int(h["members"])),
			", ".join(seats) if not seats.is_empty() else "—",
			"—" if rated == 0 else "%+d" % roundi(float(h["opinion"]) / float(rated))])
	return rows

## Test seams.
func current_tab() -> String:
	return _current_tab

func table() -> GridContainer:
	return _grid

func stories() -> Array[ChronicleStory]:
	var out: Array[ChronicleStory] = []
	out.assign(__stories.get_children())
	return out
