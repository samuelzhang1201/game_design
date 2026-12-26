class_name RealmDashboard
extends VBoxContainer
## The realm's card in the left column (the top bar's Crown asks for it): the player's
## own realm at a glance — resources as icons with tooltips, the temper of
## the realm as tally marks, the people and the host in a sentence each, and the
## largest provinces — all kernel truth, refreshed on every state change.
## Charts follow the dataviz rules: thin marks, text in text ink, categorical
## colours in fixed order from data/screens/ui/chart_palette.csv.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

const RESOURCES := ["treasury", "grain", "population", "army"]
## The realm's temper, the army's drill among it (the top bar holds only the
## purses).
const TEMPER := ["unrest", "legitimacy", "army_quality", "peasant_contentment", "church_opinion"]

var _title: Label
var _resource_values: Dictionary = {}
var _temper: BarChart
var _provinces: BarChart
## The steward's line under the title, and the people and the host as sentences.
var _sub: Label
var _people_line: Label
var _host_line: Label
## The card scrolls inside the column (it is taller than it), so its sections
## live in _body under _scroll.
var _scroll: ScrollContainer
var _body: VBoxContainer
## Emitted when what is written on the card grows or shrinks (the war table
## sizes the report's paper to it).
signal content_resized

func _enter_tree() -> void:
	session = Session.of(self)


## The card is scenes/panels/realm_dashboard.tscn (the look lives
## in the editor): its lines name Dash* theme kinds, which the report's paper
## theme writes in the paper's ink and size.
static func attach(column: BoxContainer) -> RealmDashboard:
	var d: RealmDashboard = (load("res://scenes/panels/realm_dashboard.tscn") as PackedScene).instantiate()
	column.add_child(d)
	column.move_child(d, 0)
	return d

func _ready() -> void:
	_scroll = $Scroll
	_body = $Scroll/Body
	_body.minimum_size_changed.connect(func() -> void: content_resized.emit())
	_title = _body.get_node("Title")
	_sub = _body.get_node("Sub")
	var named_figures: bool = session.kernel.data != null and float(session.kernel.data.balance.get("ui_dimension_labels", 0.0)) > 0.0
	for key in RESOURCES:
		_resource_values[key] = _body.get_node("Resources/Pair_%s/Value_%s" % [key, key])
		var cap: Label = _body.get_node("Resources/Pair_%s/Name_%s" % [key, key])
		# Each figure names itself under it; on the report in
		# the paper's lower case
		cap.visible = named_figures
		var word := Words.icon_label(session.kernel.data, key, key)
		cap.text = word.to_lower()
	_temper = _body.get_node("Temper")
	_people_line = _body.get_node("PeopleLine")
	_host_line = _body.get_node("HostLine")
	_provinces = _body.get_node("Provinces")
	_temper.tally = true
	# The gauges name themselves unless the balance keeps
	# the icons-only card.
	var named: bool = session.kernel.data != null and float(session.kernel.data.balance.get("ui_dimension_labels", 0.0)) > 0.0
	_temper.named = named
	session.on(&"revision", func() -> void:
		if is_inside_tree():
			FrameShare.soon(session.frame_share, __refresh_later))
	refresh()


var __refresh_later := FrameWork.new(FrameWork.For.DAY, __refresh_step)


func __refresh_step() -> bool:
	if is_inside_tree():
		refresh()
	return true


func refresh() -> void:
	if session.kernel.state == null:
		return
	var data := session.kernel.data
	var state := session.kernel.state
	var mine := data.resolve_realm("player_realm")
	_title.text = data.kingdoms[mine].label if data.kingdoms.has(mine) else Words.say(session.kernel.data, session.kernel.state, "ui.dashboard.the_realm")
	_sub.text = Words.say(session.kernel.data, session.kernel.state, "ui.dashboard.account", {"season": Calendar.season_name(state.tick),
		"year": Calendar.year_of(state.tick)})
	var m := state.metrics
	var pop := _people_of_crown()
	_resource_values["treasury"].text = UiPalette.format_int(int(m["treasury"]))
	_resource_values["grain"].text = UiPalette.format_int(int(m["grain"]))
	_resource_values["population"].text = compact(pop["urban"] + pop["rural"])
	var host := _host_of()
	var troops := 0.0
	for u in host:
		troops += float(host[u])
	_resource_values["army"].text = compact(troops)
	# Temper: 0-100 gauges in one hue; unrest reads red as it climbs.
	var temper: Array[BarChart.Row] = []
	for key in TEMPER:
		var label := Words.icon_label(data, key, key)
		var value := float(m.get(key, 0.0))
		var color := UiPalette.ink("soft")
		if key == "unrest" and ConcernScanner.worries(state, data, key, value):
			color = UiPalette.ink("bad")
		# The dimension's art stands for the label on the card; the label is
		# the tooltip.
		var row := BarChart.Row.new(label, value, str(int(value)), color)
		row.dimension = key
		temper.append(row)
	_temper.set_rows(temper, 100.0)
	_people_line.text = _people_sentence(pop)
	var parts: Array[String] = []
	for u in host:
		parts.append("%s\u00a0%s" % [Words.icon_label(data, u, u), compact(float(host[u]))])
	_host_line.text = " · ".join(parts)
	var provs: Array[BarChart.Row] = []
	for code in MapManors.controlled_provinces(data, state):
		var v: Variant = WorldFigures.value_of(data, state, "economy.provinces.%s.rural_population" % code)
		var w: Variant = WorldFigures.value_of(data, state, "economy.provinces.%s.urban_population" % code)
		var people := (float(v) if v != null else 0.0) + (float(w) if w != null else 0.0)
		if people <= 0.0:
			people = float(data.provinces[code].population)
		provs.append(BarChart.Row.new(data.province_label(code), people, compact(people), UiPalette.ink("fill")))
	provs.sort_custom(func(a: BarChart.Row, b: BarChart.Row) -> bool: return a.value > b.value)
	provs = provs.slice(0, int(data.bal("dashboard_max_provinces")))
	_provinces.set_rows(provs, 1.0 if provs.is_empty() else maxf(1.0, provs[0].value))

## "Of every hundred souls, N live in towns and M keep the land." — the two
## shares, whole, summing to a hundred.
static func _people_sentence(pop: Dictionary) -> String:
	var total := float(pop["urban"]) + float(pop["rural"])
	if total <= 0.0:
		return Words.say(null, null, "ui.dashboard.no_souls")
	var towns := roundi(100.0 * float(pop["urban"]) / total)
	return Words.say(null, null, "ui.dashboard.souls", {"towns": towns, "rural": 100 - towns})

## Urban and rural population of the provinces the crown controls 
## (the crown's economy is its own land, not the kingdom's),
## live through the ledger.
func _people_of_crown() -> Dictionary:
	var out := {"urban": 0.0, "rural": 0.0}
	for province: String in MapManors.controlled_provinces(session.kernel.data, session.kernel.state):
		for key in ["urban", "rural"]:
			var v: Variant = WorldFigures.value_of(session.kernel.data, session.kernel.state,
				"economy.provinces.%s.%s_population" % [province, key])
			out[key] += float(v) if v != null else 0.0
	return out

## The same live personnel counts as the full host panel, in unit_types order.
func _host_of() -> Dictionary:
	return ArmySystem.personnel_by_arm(session.kernel.data, session.kernel.state, session.kernel.data.resolve_realm("player_realm"))

## 1234567 -> "1.2M", 45678 -> "46k", 512 -> "512".
static func compact(v: float) -> String:
	if v >= 1000000.0:
		return "%.1fM" % (v / 1000000.0)
	if v >= 10000.0:
		return "%dk" % roundi(v / 1000.0)
	if v >= 1000.0:
		return "%.1fk" % (v / 1000.0)
	return str(roundi(v))

## The height of what is written on the card, in design px.
func content_height() -> float:
	return _body.get_combined_minimum_size().y

## Test seams.
func title_label() -> Label:
	return _title

func resource_text(key: String) -> String:
	return String((_resource_values.get(key, Label.new()) as Label).text)

func temper_chart() -> BarChart:
	return _temper

func host_line() -> Label:
	return _host_line

func provinces_chart() -> BarChart:
	return _provinces
