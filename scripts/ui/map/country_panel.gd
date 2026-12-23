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
## Content is MapObjects.describe's kingdom entry, so this renders exactly
## what the click-through card would, and follows live ownership.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

const SWATCH := 12.0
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

## The shown country's lines in the current language.
func reword() -> void:
	var code := _shown_code
	_shown_code = ""
	show_country(code)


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
	var row: Dictionary = session.kernel.data.kingdoms.get(kingdom_code, {})
	if row.is_empty():
		_clear()
		return
	var entry: Dictionary = Words.worded(session.kernel.data, session.kernel.state, MapObjects.describe(session.kernel.data,
		{"kind": "kingdom", "state_id": int(row["state_id"])}, session.kernel.state))
	if entry.is_empty():
		_clear()
		return
	_title.text = String(entry["title"])
	_swatch.color = MapPalette.color_of(session.kernel.data, kingdom_code)
	_refresh_realm()
	for child in _rows.get_children():
		child.queue_free()
	for line: Variant in entry["lines"]:
		var l := Label.new()
		l.text = Words.text(session.kernel.data, session.kernel.state, line)
		l.theme_type_variation = &"CardText"
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_rows.add_child(l)
	visible = true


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
