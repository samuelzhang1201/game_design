class_name WarSiegeOrders
extends VBoxContainer
## The siege's block on the docked folio of a unit that lies before an enemy town (SiegePage): how it
## stands, the men's work with a figure each and what it buys, and the three orders, to divide the men
## so, to storm and to lift the siege. What the player has set but not sent is kept while the days go by.
## Its look is scenes/war_room/war_siege_orders.tscn.

## This view's session: the nearest provider above it (Session.of).
var session: Session

@onready var _title: Label = %SiegeTitle
@onready var _stands: Label = %Stands
@onready var _works: VBoxContainer = %Works
@onready var _proto: HBoxContainer = %WorkProto
@onready var _idle: Label = %Idle
@onready var _riding: Label = %Riding
@onready var _divide: Button = %Divide
@onready var _storm: Button = %Storm
@onready var _lift: Button = %Lift
@onready var _quote: Label = %SiegeQuote

var _town := ""
var _shown: Array = []                    # the words last laid
var _set: Dictionary[String, int] = {}    # tactic -> the men the player gave it; empty: as they are divided now


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	_proto.visible = false
	_divide.pressed.connect(func() -> void: __send(__plan()))
	_storm.pressed.connect(func() -> void: __send(SiegePage.storm_quote(__data(), __state(), _town)))
	_lift.pressed.connect(func() -> void: __send(SiegePage.lift_quote(__data(), __state(), _town)))


func __data() -> DataRepository:
	return session.kernel.data


func __state() -> GameState:
	return session.kernel.state


func __words(message: Variant) -> String:
	return Words.text(__data(), __state(), message)


func __say(key: String, params := {}) -> String:
	return Words.say(__data(), __state(), key, params)


## Shows the siege `code` lies in, or hides the block; false when it would be what stands already.
func show_for(code: String) -> bool:
	var page := SiegePage.of(__data(), __state(), code)
	var town := page.town if page != null else ""
	if town != _town:
		_set.clear()
	_town = town
	visible = page != null
	if page == null:
		var was_shown := not _shown.is_empty()
		_shown = []
		return was_shown
	__lay(page)
	var now := [_title.text, _stands.text, _riding.text]
	var moved := now != _shown
	_shown = now
	return moved


func __lay(page: SiegePage) -> void:
	_title.text = __say("ui.war.siege.title", {"town": page.town})
	_stands.text = " ".join(page.stands.map(__words))
	_riding.text = "\n".join(page.riding.map(__words))
	_riding.visible = not page.riding.is_empty()
	for i in page.works.size():
		var work := page.works[i]
		var row := __row(i)
		row.set_meta("tactic", work.tactic)
		(row.get_node("Work") as Label).text = __words(work.label)
		var men := row.get_node("Men") as SpinBox
		men.max_value = page.men
		men.set_value_no_signal(_set.get(work.tactic, work.men))
	__price()


## The row of the `i`-th work, made once.
func __row(i: int) -> HBoxContainer:
	if i + 1 < _works.get_child_count():
		return _works.get_child(i + 1) as HBoxContainer
	var row := _proto.duplicate() as HBoxContainer
	row.visible = true
	_works.add_child(row)
	var men := row.get_node("Men") as SpinBox
	men.get_line_edit().theme_type_variation = &"FolioFigure"   # its own child, which no scene holds
	men.value_changed.connect(func(_men: float) -> void: __on_set())
	return row


func __rows() -> Array[Node]:
	return _works.get_children().slice(1)


## The men as the figures stand.
func division() -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for row in __rows():
		out[String(row.get_meta("tactic"))] = int((row.get_node("Men") as SpinBox).value)
	return out


func __on_set() -> void:
	_set = division()
	__price()


func __plan() -> SiegePage.Quote:
	return SiegePage.plan_quote(__data(), __state(), _town, division())


## What the figures buy, who is left idle, and what each order costs or why it cannot be given.
func __price() -> void:
	var given := 0
	var men := 0
	for row in __rows():
		var spin := row.get_node("Men") as SpinBox
		given += int(spin.value)
		men = int(spin.max_value)
		(row.get_node("Buys") as Label).text = __words(SiegePage.buys(__data(), __state(), _town, String(row.get_meta("tactic")), int(spin.value)))
	_idle.text = __say("ui.war.siege.idle", {"idle": maxi(men - given, 0), "men": men})
	var plan := __plan()
	__offer(_divide, plan)
	__offer(_storm, SiegePage.storm_quote(__data(), __state(), _town))
	__offer(_lift, SiegePage.lift_quote(__data(), __state(), _town))
	_quote.text = _divide.tooltip_text


func __offer(button: Button, quote: SiegePage.Quote) -> void:
	button.disabled = not Msg.is_ok(quote.reason)
	button.tooltip_text = __words(quote.reason) if button.disabled else WarFolioPanel.cost_words(session, quote)


func __send(quote: SiegePage.Quote) -> void:
	var why: Variant = quote.reason
	for request in quote.requests:
		if not Msg.is_ok(why):
			break
		var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
		why = outcome.error
	if not Msg.is_ok(why):
		_quote.text = __words(why)
		return
	_set.clear()
	if _town != "":
		_shown = []   # laid afresh with the folio's next refresh
