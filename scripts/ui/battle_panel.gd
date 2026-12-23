class_name BattlePanel
extends Control

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

signal decision_selected(token: String, choice: String)
signal order_requested(regiment: String, battle_id: int, kind: String)
signal closed
var _view: Dictionary = {}
## The view as it was handed over, its messages not yet worded.
var _handed: Dictionary = {}
var _battle_id := -1
var _decision: Dictionary = {}

func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	%Close.pressed.connect(func() -> void: hide(); closed.emit())
	%Send.pressed.connect(_send)
	%Order.item_selected.connect(_order_selected)
	%Battle.item_selected.connect(func(index: int) -> void: show_view(_handed, int(%Battle.get_item_metadata(index))))
	for index: int in %Choices.get_child_count():
		get_node("%%Choice%d" % (index + 1)).pressed.connect(_choose.bind(index))

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open battle in the current language, the chosen order kept.
func reword() -> void:
	if not visible:
		return
	var order: int = %Order.selected
	show_view(_handed, _battle_id)
	if order >= 0 and order < %Order.item_count:
		%Order.select(order)
		_order_selected(order)

func show_view(view: Dictionary, for_battle := -1) -> void:
	_handed = view
	# the battle view holds messages: worded once here
	view = Words.worded(session.kernel.data, session.kernel.state, view)
	_view = view
	_decision = view.get("decision", {})
	var event := String(_decision.get("kind", "")) == "battle_event"
	_battle_id = int(_decision.get("battle_id", for_battle)) if event else for_battle
	%Battle.clear()
	var chosen: Dictionary = {}
	for battle: Dictionary in view.get("battles", []):
		%Battle.add_item(String(battle["place"]))
		%Battle.set_item_metadata(%Battle.item_count - 1, int(battle["id"]))
		if int(battle["id"]) == _battle_id or chosen.is_empty():
			chosen = battle
			%Battle.select(%Battle.item_count - 1)
	if not chosen.is_empty(): _battle_id = int(chosen["id"])
	%Battle.visible = not event and %Battle.item_count > 1
	%Close.visible = not event
	%Orders.visible = not event and not chosen.is_empty()
	%Choices.visible = event
	%Illustration.visible = event
	%Title.text = String(_decision.get("title", Words.say(session.kernel.data, session.kernel.state, "ui.battle.decision"))) if event else Words.say(session.kernel.data, session.kernel.state, "ui.battle.command_at", {"place": String(chosen.get("place", Words.say(session.kernel.data, session.kernel.state, "ui.battle.the_field")))})
	%Summary.text = String(_decision.get("scene", "")) if event else _summary(chosen)
	if event:
		var path := GameArt.path(GameArt.BATTLE_EVENTS, String(_decision.get("art_key", "")))
		%Illustration.texture = load(path) if path != "" else null
		for index: int in %Choices.get_child_count():
			var button: Button = get_node("%%Choice%d" % (index + 1))
			var options: Array = _decision.get("options", [])
			button.get_parent().visible = index < options.size()
			if index >= options.size(): continue
			var row: Dictionary = options[index]
			var gold := int(row.get("gold", 0))
			button.text = Words.text(session.kernel.data, session.kernel.state, row["label"]) if gold == 0 \
				else Words.say(session.kernel.data, session.kernel.state, "ui.battle.choice_gold", {"choice": row["label"], "gold": gold})
			var detail: Label = get_node("%%ChoiceDetails%d" % (index + 1))
			detail.text = Words.text(session.kernel.data, session.kernel.state, row.get("effects_text", ""))
			var why := Words.text(session.kernel.data, session.kernel.state, row.get("reason", ""))
			button.disabled = why != "" or not bool(row.get("legal", true))
			if why != "": detail.text += "\n" + why
	else:
		%Order.clear()
		for row: Dictionary in chosen.get("orders", []):
			%Order.add_item(Words.text(session.kernel.data, session.kernel.state, row["label"]))
			%Order.set_item_metadata(%Order.item_count - 1, row)
		if %Order.item_count > 0:
			%Order.select(0)
			_order_selected(0)
	%Status.text = ""
	show()

## A code's mirrored label from its table, the code for one the table does not hold.
func __label(rows: Dictionary, code: String) -> String:
	return Words.data_line(session.kernel.data, rows[code], "label") if rows.has(code) else code


func _summary(battle: Dictionary) -> String:
	if battle.is_empty(): return Words.say(session.kernel.data, session.kernel.state, "ui.battle.none")
	var lines: PackedStringArray = [Words.say(session.kernel.data, session.kernel.state, "ui.battle.current", {"order": __label(session.kernel.data.battle_orders, String(battle.get("action", "hold")))})]
	for unit: Dictionary in battle.get("units", []):
		if not bool(unit.get("known", true)):
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.battle.unit_unknown", {"who": unit["label"], "commander": unit["commander"]}))
			continue
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.battle.unit", {"who": unit["label"], "commander": unit["commander"], "fit": UiPalette.format_int(int(unit["fit"])), "wounded": UiPalette.format_int(int(unit["wounded"])), "morale": int(unit["morale"]), "supplies": UiPalette.format_int(int(unit["supplies"])), "day": int(unit.get("observed_day", 0))}))
	lines.append(String(battle.get("agreements", "")))
	for row: Dictionary in battle.get("warrants", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.battle.warrant", {"kind": __label(session.kernel.data.battle_orders, String(row["kind"])), "status_lower": Words.word("battle.warrant_status", String(row["status"])), "gold": int(row["reserved_gold"]),
			"why": row["reason"]}))
	for report: Dictionary in _view.get("reports", []):
		if int(report.get("battle_id", -1)) == _battle_id:
			lines.append("\n".join(Words.each(session.kernel.data, session.kernel.state, report.get("lines", []))))
	return "\n\n".join(lines)

func _order_selected(index: int) -> void:
	var row: Dictionary = %Order.get_item_metadata(index)
	var why := Words.text(session.kernel.data, session.kernel.state, row.get("reason", ""))
	%Send.disabled = why != ""
	%OrderDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.battle.order_details", {"effects": row.get("effects_text", ""), "courier": int(row.get("courier_gold", 0)), "warrant": int(row.get("filing_gold", 0)), "reserved": int(row.get("reserved_gold", 0)), "when": Words.say(session.kernel.data, session.kernel.state, "ui.battle.executed_here") if bool(row.get("local", false)) else Words.say(session.kernel.data, session.kernel.state, "ui.battle.on_arrival")})
	if int(row.get("cooldown_days", 0)) > 0: %OrderDetails.text += Words.say(session.kernel.data, session.kernel.state, "ui.battle.cooldown", {"n": int(row["cooldown_days"])})
	if why != "": %OrderDetails.text += "\n" + why

func _choose(index: int) -> void:
	var options: Array = _decision.get("options", [])
	if index < options.size() and bool(options[index].get("legal", true)) and not Words.refuses(options[index].get("reason", "")):
		decision_selected.emit(String(_decision["token"]), String(options[index]["id"]))

func _send() -> void:
	if %Order.selected < 0 or %Send.disabled: return
	var row: Dictionary = %Order.get_item_metadata(%Order.selected)
	order_requested.emit(String(row["regiment"]), _battle_id, String(row["id"]))

func show_result(result: Dictionary) -> void:
	%Status.text = Words.text(session.kernel.data, session.kernel.state, result.get("reason", result.get("error", Words.say(session.kernel.data, session.kernel.state, "ui.battle.order_issued"))))

func battle_id() -> int:
	return _battle_id
