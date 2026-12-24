class_name CountryPanel
extends VBoxContainer
## The hovered kingdom's basic facts, shown in a screen's left column while
## the cursor is over that country's terrain.
##
## It overlays what the open column holds — the host, the realm's card, the
## Manor Master — and gets out of the way the
## moment the cursor leaves, so nothing is lost and the column needs no extra
## room. `attach` puts it in a column, `follow` on a map; the host screen decides what
## it covers (a card the player CLICKED outranks the
## country the cursor happens to be over, so the screen orders the column).
##
## Content is MapObjects.kingdom_card, so this renders exactly
## what the click-through card would, and follows live ownership.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

const SWATCH := 12.0
## The roles of data/council/roles.csv who rule a court.
const RULER_CATEGORIES := ["player", "foreign"]
## The realm's temper shown on the player's own country's card.
const REALM_METRICS := ["unrest", "legitimacy", "army_quality", "church_opinion"]

var _title: Label
var _realm_grid: GridContainer
var _realm_values: Dictionary = {}
var _rows: VBoxContainer
var _swatch: ColorRect
var _shown_code := ""
## How many provinces had changed hands when the card was last drawn: a
## conquest redraws the card of a country still under the cursor.
var _shown_version := -1
## What the card's text was last written from (__write).
var __written: Array = []


func _enter_tree() -> void:
	session = Session.of(self)


## The card is scenes/panels/country_panel.tscn (the look lives in
## the editor), its lines theme kinds the column's theme inks.
func _ready() -> void:
	_swatch = $Head/Swatch
	_title = $Head/Title
	_realm_grid = $RealmTemper
	for key: String in REALM_METRICS:
		_realm_values[key] = _realm_grid.get_node("Value_" + key)
	_rows = $Rows
	session.on(&"revision", func() -> void:
		if is_inside_tree() and visible:
			_refresh_realm())


## The card as the game makes it: its scene.
static func create() -> CountryPanel:
	return (load("res://scenes/panels/country_panel.tscn") as PackedScene).instantiate()


## Put the panel in `column`; MapScreen.attach has it follow the map's hover.
static func attach(column: BoxContainer) -> CountryPanel:
	var panel: CountryPanel = create()
	column.add_child(panel)
	return panel


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		__write()

## The shown country's lines in the current language.
func reword() -> void:
	__written = []
	__write()


## Follow a map's hover: its `country_hovered(kingdom_code)` signal.
func follow(map: Map3DView) -> void:
	map.country_hovered.connect(show_country)


## Show the kingdom with this code, or clear when it is "" / unknown. Safe to
## call every mouse move: repeats on the same country are ignored.
func show_country(kingdom_code: String) -> void:
	var version := 0 if session.kernel.state == null else session.kernel.state.province_owner.size()
	if kingdom_code == _shown_code and version == _shown_version:
		return
	_shown_code = kingdom_code
	_shown_version = version
	if not session.kernel.data.kingdoms.has(kingdom_code):
		_clear()
		return
	visible = true
	__write()


## The shown country's facts put on the card. While nobody sees it (its column is
## closed) it waits; written already from this very state, it stands as it is: under
## a dragged map the countries change every few frames.
func __write() -> void:
	if _shown_code == "" or not is_visible_in_tree():
		return
	var data := session.kernel.data
	var state := session.kernel.state
	var from := [_shown_code, session.kernel.revision, state, Intel.dev_all]
	if from == __written:
		return
	__written = from
	var card := MapObjects.kingdom_card(data, _shown_code, state)
	_title.text = Words.text(data, state, card.title)
	_swatch.color = MapPalette.color_of(data, _shown_code)
	_refresh_realm()
	for i: int in card.lines.size():
		if i == _rows.get_child_count():
			var made := Label.new()
			made.theme_type_variation = &"CardText"
			made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_rows.add_child(made)
		(_rows.get_child(i) as Label).text = Words.text(data, state, __shortened(card.lines[i]))
	for i: int in range(_rows.get_child_count() - 1, card.lines.size() - 1, -1):
		var spare := _rows.get_child(i)
		_rows.remove_child(spare)
		spare.queue_free()


## The court's line cut to what fits on the screen: the ruler and the holders of
## the great offices, the others counted. A court with neither names its first few
## (country_card_court_names). Every other line is as it came.
func __shortened(line: Variant) -> Variant:
	if not Msg.is_message(line) or String((line as Dictionary)["key"]) != "card.kingdom.court":
		return line
	var data := session.kernel.data
	var state := session.kernel.state
	var court: Array = (line as Dictionary)["params"]["items"]
	var roles: Array = data.roles.filter(func(role: Dictionary) -> bool: return String(role.get("kingdom", "")) == _shown_code)
	var principals: Array = roles.filter(func(role: Dictionary) -> bool: return String(role.get("category", "")) in RULER_CATEGORIES) \
		.map(func(role: Dictionary) -> String: return String(role["id"]))
	# the council sits at the player's court, on the roster or not
	if state != null and _shown_code == data.resolve_realm("player_realm"):
		for seat: String in state.council:
			if not state.council[seat] in principals:
				principals.append(state.council[seat])
	var named: Array = principals.map(func(id: String) -> String:
		if state != null and state.characters.has(id):
			return (state.characters[id] as Character).display_name
		return String((roles.filter(func(role: Dictionary) -> bool: return String(role["id"]) == id)[0] as Dictionary)["display_name"]))
	var others := court.size() - roles.filter(func(role: Dictionary) -> bool: return String(role["id"]) in principals).size()
	if principals.is_empty():
		named = court.slice(0, int(data.bal("country_card_court_names")))
		others = court.size() - named.size()
	if others <= 0:
		return line
	return Msg.make("card.kingdom.court_more", {"items": named, "n": others})


## The temper grid: shown, and filled from the live metrics, only while the
## card is the player's own realm — a foreign court's mood is not known.
func _refresh_realm() -> void:
	var mine := session.kernel.state != null and _shown_code == session.kernel.data.resolve_realm("player_realm")
	_realm_grid.visible = mine
	if not mine:
		return
	for key: String in _realm_values:
		(_realm_values[key] as Label).text = str(int(session.kernel.state.metrics.get(key, 0.0)))



## Test seam: the temper grid's value for a metric ("" when hidden).
func realm_metric_text(key: String) -> String:
	if not _realm_grid.visible or not _realm_values.has(key):
		return ""
	return String((_realm_values[key] as Label).text)


## Whether a country is under the cursor right now. The screen's left column
## asks this to decide who holds the column.
func has_content() -> bool:
	return _shown_code != ""


func _clear() -> void:
	_shown_code = ""
	visible = false


## Test seam.
func title_label() -> Label:
	return _title


func rows() -> VBoxContainer:
	return _rows


func shown_country() -> String:
	return _shown_code
