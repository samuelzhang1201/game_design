class_name BattleOrderPanel
extends PanelContainer
## The order for the crown's whole side in one battle, at the map's right edge so that the field stays
## in view: what the men are doing, the orders that can be given, what the chosen one does and costs,
## and the orders still riding. ShellBattles hands it the battle and places it.

## The chosen order is given, by the regiment the kernel's row names.
signal order_requested(regiment: String, battle_id: int, kind: String)
signal closed

## The clear room to the map's right edge, and below its top (the council and its seal), design px.
@export var side_px := 12.0
@export var top_px := 76.0

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session
## The battle shown, null before the first; its messages not yet worded.
var __battle: BattleView.Field = null
var __chosen := ""
var __group := ButtonGroup.new()


func _enter_tree() -> void:
	session = Session.of(self)


## The look is scenes/panels/battle_order_panel.tscn; an order's button is a copy of its hidden %Entry.
func _ready() -> void:
	# its wrapped lines know their height only once they have their width
	minimum_size_changed.connect(reset_size)
	%Close.pressed.connect(__close)
	%Send.pressed.connect(func() -> void:
		order_requested.emit(__row().regiment, battle_id(), __chosen))


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and __battle != null:
		__fill()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		__close()
		get_viewport().set_input_as_handled()


## Shows `battle`. The same battle again keeps the chosen order; another starts on what its men do now.
func show_battle(battle: BattleView.Field) -> void:
	if battle_id() != battle.id:
		__chosen = battle.action
		__say_status("")
	__battle = battle
	__fill()
	show()


## The battle shown (-1 before the first).
func battle_id() -> int:
	return __battle.id if __battle != null else -1


## Why the order given was not taken; one that was shows in what the men do now, or rides.
func show_result(outcome: OrderOutcome) -> void:
	__say_status("" if outcome.ok else Words.text(session.kernel.data, session.kernel.state, outcome.error))


## At the right edge of the map, in global coordinates, below the council and its seal.
func place_over(map_rect: Rect2) -> void:
	global_position = Vector2(map_rect.end.x - side_px - size.x, map_rect.position.y + top_px)


func __say_status(words: String) -> void:
	%Status.text = words
	%Status.visible = words != ""


func __close() -> void:
	hide()
	closed.emit()


func __say(key: String, params := {}) -> String:
	return Words.say(session.kernel.data, session.kernel.state, key, params)


func __order_name(kind: String) -> String:
	return Words.text(session.kernel.data, session.kernel.state, session.kernel.data.battle_orders[kind].named())


func __fill() -> void:
	%Title.text = Words.text(session.kernel.data, session.kernel.state, __battle.place)
	%Terms.visible = not Msg.is_blank(__battle.agreements)
	%Terms.tooltip_text = Words.text(session.kernel.data, session.kernel.state, __battle.agreements)
	# an order this battle does not offer (its units' tactics say it) can neither stand chosen nor be pressed
	var offered: Array = __battle.orders.map(func(row: BattleView.SideOrder) -> String: return row.id)
	if not __chosen in offered:
		__chosen = String(offered[0])
	var action := __battle.action
	%Current.text = __say("ui.battle.current", {"order": __order_name(action)}) if action in offered or not action in ["attack", "hold"] \
		else __say("ui.battle.by_tactics")
	for made: Button in %Choices.get_children():
		made.visible = String(made.name) in offered
	for row in __battle.orders:
		var button := __button(row.id)
		button.text = Words.text(session.kernel.data, session.kernel.state, row.label)
		button.set_pressed_no_signal(row.id == __chosen)
	var riding: PackedStringArray = []
	for row in __riding():
		riding.append(__say("ui.battle.riding", {"order": __order_name(row.request.kind)}))
	var last: BattleOrder = null if __battle.warrants.is_empty() else __battle.warrants[-1]
	if last != null and last.status in [BattleOrder.REFUSED, BattleOrder.INVALID]:
		riding.append(__say("ui.battle.order_failed", {"order": __order_name(last.request.kind),
			"status_lower": Words.word("battle.warrant_status", last.status), "why": last.reason}))
	%Riding.text = "\n".join(riding)
	%Riding.visible = not riding.is_empty()
	__fill_chosen()


## The button of the order `kind`, made once and kept: a day that passes under a press does not lose it.
func __button(kind: String) -> Button:
	var made := %Choices.get_node_or_null(kind) as Button
	if made != null:
		return made
	made = %Entry.duplicate() as Button
	made.unique_name_in_owner = false
	made.name = kind
	made.button_group = __group
	made.visible = true
	made.pressed.connect(func() -> void:
		__chosen = kind
		__say_status("")
		__fill_chosen())
	%Choices.add_child(made)
	return made


## The chosen order: what it does, what it costs, when the men take it up, and why it cannot be given.
func __fill_chosen() -> void:
	var row := __row()
	%Effects.text = Words.text(session.kernel.data, session.kernel.state, row.effects_text)
	var costs: Array = []
	if row.courier_gold > 0:
		costs.append(__say("ui.battle.cost_courier", {"gold": row.courier_gold}))
	if row.filing_gold > 0:
		costs.append(__say("ui.battle.cost_writ", {"gold": row.filing_gold}))
	if row.reserved_gold > 0:
		costs.append(__say("ui.battle.cost_reward", {"gold": row.reserved_gold}))
	var when := __say("ui.battle.executed_here" if row.local else "ui.battle.on_arrival")
	# the last order given is what the men do, or what a courier brings them: it is not given again
	var riding := __riding()
	var stands := __chosen == (__battle.action if riding.is_empty() else riding[-1].request.kind)
	%Cost.visible = not stands
	%Cost.text = __say("ui.battle.costs_nothing", {"when": when}) if costs.is_empty() \
		else __say("ui.battle.costs", {"items": costs, "when": when})
	var why := Words.text(session.kernel.data, session.kernel.state, row.reason)
	if row.cooldown_days > 0:
		why = __say("ui.battle.cooldown", {"n": row.cooldown_days})
	%Refusal.text = why
	%Refusal.visible = why != "" and not stands
	%Send.disabled = why != "" or stands


## The chosen order's row.
func __row() -> BattleView.SideOrder:
	for row in __battle.orders:
		if row.id == __chosen:
			return row
	return __battle.orders[0]


## The orders a courier still carries to this battle.
func __riding() -> Array[BattleOrder]:
	return __battle.warrants.filter(func(row: BattleOrder) -> bool: return row.status == BattleOrder.PENDING)
