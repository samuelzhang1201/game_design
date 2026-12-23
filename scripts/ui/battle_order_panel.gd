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
## The battle shown, a row of BattlePresentation.view's `battles`; its messages not yet worded.
var __battle: Dictionary = {}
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
		order_requested.emit(String(__row()["regiment"]), battle_id(), __chosen))


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and not __battle.is_empty():
		__fill()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		__close()
		get_viewport().set_input_as_handled()


## Shows `battle`. The same battle again keeps the chosen order; another starts on what its men do now.
func show_battle(battle: Dictionary) -> void:
	if battle_id() != int(battle["id"]):
		__chosen = String(battle["action"])
		__say_status("")
	__battle = battle
	__fill()
	show()


## The battle shown (-1 before the first).
func battle_id() -> int:
	return int(__battle.get("id", -1))


## Why the order given was not taken; one that was shows in what the men do now, or rides.
func show_result(result: Dictionary) -> void:
	__say_status("" if bool(result.get("ok", false)) else Words.text(session.kernel.data, session.kernel.state, result.get("error", "")))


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
	return Words.data_line(session.kernel.data, session.kernel.data.battle_orders[kind], "label")


func __fill() -> void:
	%Title.text = Words.text(session.kernel.data, session.kernel.state, __battle["place"])
	%Terms.visible = not Msg.is_blank(__battle["agreements"])
	%Terms.tooltip_text = Words.text(session.kernel.data, session.kernel.state, __battle["agreements"])
	# an order this battle does not offer (its units' tactics say it) can neither stand chosen nor be pressed
	var offered: Array = __battle["orders"].map(func(row: Dictionary) -> String: return row["id"])
	if not __chosen in offered:
		__chosen = String(offered[0])
	var action := String(__battle["action"])
	%Current.text = __say("ui.battle.current", {"order": __order_name(action)}) if action in offered or not action in ["attack", "hold"] \
		else __say("ui.battle.by_tactics")
	for made: Button in %Choices.get_children():
		made.visible = String(made.name) in offered
	for row: Dictionary in __battle["orders"]:
		var kind := String(row["id"])
		var button := __button(kind)
		button.text = Words.text(session.kernel.data, session.kernel.state, row["label"])
		button.set_pressed_no_signal(kind == __chosen)
	var riding: PackedStringArray = []
	for row: Dictionary in __riding():
		riding.append(__say("ui.battle.riding", {"order": __order_name(String(row["kind"]))}))
	var last: Dictionary = {} if (__battle["warrants"] as Array).is_empty() else __battle["warrants"][-1]
	if String(last.get("status", "")) in ["refused", "invalid"]:
		riding.append(__say("ui.battle.order_failed", {"order": __order_name(String(last["kind"])),
			"status_lower": Words.word("battle.warrant_status", String(last["status"])), "why": last["reason"]}))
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
	%Effects.text = Words.text(session.kernel.data, session.kernel.state, row["effects_text"])
	var costs: Array = []
	if int(row["courier_gold"]) > 0:
		costs.append(__say("ui.battle.cost_courier", {"gold": int(row["courier_gold"])}))
	if int(row["filing_gold"]) > 0:
		costs.append(__say("ui.battle.cost_writ", {"gold": int(row["filing_gold"])}))
	if int(row["reserved_gold"]) > 0:
		costs.append(__say("ui.battle.cost_reward", {"gold": int(row["reserved_gold"])}))
	var when := __say("ui.battle.executed_here" if bool(row["local"]) else "ui.battle.on_arrival")
	# the last order given is what the men do, or what a courier brings them: it is not given again
	var riding := __riding()
	var stands := __chosen == String(__battle["action"] if riding.is_empty() else riding[-1]["kind"])
	%Cost.visible = not stands
	%Cost.text = __say("ui.battle.costs_nothing", {"when": when}) if costs.is_empty() \
		else __say("ui.battle.costs", {"items": costs, "when": when})
	var why := Words.text(session.kernel.data, session.kernel.state, row["reason"])
	if int(row["cooldown_days"]) > 0:
		why = __say("ui.battle.cooldown", {"n": int(row["cooldown_days"])})
	%Refusal.text = why
	%Refusal.visible = why != "" and not stands
	%Send.disabled = why != "" or stands


## The chosen order's row.
func __row() -> Dictionary:
	for row: Dictionary in __battle["orders"]:
		if String(row["id"]) == __chosen:
			return row
	return __battle["orders"][0]


## The orders a courier still carries to this battle.
func __riding() -> Array:
	return (__battle["warrants"] as Array).filter(func(row: Dictionary) -> bool: return String(row["status"]) == "pending")
