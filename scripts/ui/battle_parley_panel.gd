class_name BattleParleyPanel
extends Control
## The parley's window (docs/design/BATTLE_PARLEY.md §6): it stands in the lower third of
## the map and leaves the field in view, undimmed. The crown's man is on the left, the
## enemy's on the right; between them what was said and one button per answer. The envoys'
## step comes first: each answer has what follows from it and its price, the customs the law
## settles stand under them, and the talk's result ends in "Go on". Then the champions': each
## man has his odds, his worst fate and his price, and the duel's result ends in "To battle".
## Every effect is shown with its reason. It asks and shows; the kernel decides.

signal decision_selected(token: String, choice: String)
signal to_battle
## The envoys' result is read: on to the champions, or to the field with no battle on it.
signal go_on

const WIDTH := 1120.0  ## the window's, at most: five answers stand side by side in it

## This view's session (Session.of), found as it enters the tree.
var session: Session
var _token := ""
var _battle_id := -1
## The first champion offered: the left column shows him when no other is hovered.
var _first_man: Dictionary = {}
var _map_rect := Rect2()
## The choice shown last and, once it is answered, its result, as they were handed over:
## their messages not yet worded.
var _asked: Dictionary = {}
var _result: Dictionary = {}
## The envoys' talk whose result is shown, as the kernel replied it; {} for none.
var _talk: Dictionary = {}
## Where the lines stand, a message: the battle is gone once the envoys agree.
var _where: Variant = ""

func _enter_tree() -> void:
	session = Session.of(self)

func _ready() -> void:
	%ToBattle.pressed.connect(func() -> void: to_battle.emit())
	%GoOn.pressed.connect(func() -> void: go_on.emit())
	# new lines wrap only once laid out: the window is fitted again as its content settles
	%Window.minimum_size_changed.connect(func() -> void: fit_to(_map_rect))

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open parley, or its result, in the current language.
func reword() -> void:
	if not visible:
		return
	var result := _result
	var talk := _talk
	if not _asked.is_empty():
		show_parley(_asked)
	if not result.is_empty():
		show_result(result)
	elif not talk.is_empty():
		show_talk(talk)

## The token of the parley shown last.
func token() -> String:
	return _token

## The battle of the parley shown last.
func battle_id() -> int:
	return _battle_id

## A line under the answers: why an answer was refused.
func show_status(text: String) -> void:
	%Status.text = text
	%Status.visible = text != ""

## Stands the window in the lower third of `map_rect` (global), centred.
func fit_to(map_rect: Rect2) -> void:
	_map_rect = map_rect
	if map_rect.size == Vector2.ZERO:
		return
	var margin := 16.0
	var map := get_global_transform().affine_inverse() * map_rect   # in this panel's own units
	var window: Control = %Window
	window.size = Vector2(minf(map.size.x - 2.0 * margin, WIDTH), floorf(map.size.y / 3.0) - margin)
	window.position = map.position + Vector2((map.size.x - window.size.x) / 2.0, map.size.y - window.size.y - margin)

## The waiting choice (BattlePresentation.decision for kind "parley").
func show_parley(view: Dictionary) -> void:
	var d := session.kernel.data
	var s := session.kernel.state
	_asked = view
	_result = {}
	_talk = {}
	_token = String(view["token"])
	_battle_id = int(view["battle_id"])
	_where = view["place"]
	view = Words.worded(d, s, view)
	if String(view["step"]) == BattleEnvoys.STEP:
		__show_envoys(view)
		return
	%Title.text = Words.say(d, s, "ui.battle.parley.title", {"place": _place()})
	var enemy: Dictionary = view.get("enemy", {})
	%Call.text = Words.say(d, s, "ui.battle.parley.called", {"name": enemy["name"], "house": enemy["house"]}) \
		if not enemy.is_empty() else Words.say(d, s, "ui.battle.parley.uncalled")
	_clear_options()
	show_status("")
	%Options.show()
	_first_man = {}
	for option: Dictionary in view.get("options", []):
		var choice := String(option["choice"])
		var man: Dictionary = option.get("man", {})
		var row := __add_option(choice)
		var button: Button = row[0]
		var detail: Label = row[1]
		if man.is_empty():
			button.text = Words.say(d, s, "ui.battle.parley.refuse" if choice == "refuse" else "ui.battle.parley.pass")
			detail.text = " ".join(PackedStringArray(option.get("price", [])))
		else:
			button.text = Words.say(d, s, "ui.battle.parley.send", {"name": man["name"]})
			detail.text = Words.say(d, s, "ui.battle.parley.man", {"house": man["house"], "martial": int(man["martial"]),
				"boldness": int(man["boldness"]), "odds": option["odds_word"], "worst_lower": option["worst"]})
			if not (option.get("price", []) as Array).is_empty():
				detail.text += " " + " ".join(PackedStringArray(option["price"]))
			button.mouse_entered.connect(_show_man.bind(%Ours, man))
			button.focus_entered.connect(_show_man.bind(%Ours, man))
			button.mouse_exited.connect(_show_first)
			button.focus_exited.connect(_show_first)
			if _first_man.is_empty():
				_first_man = man
	_show_first()
	_show_man(%Theirs, enemy)
	%ToBattle.hide()
	%GoOn.hide()
	show()
	fit_to(_map_rect)

## The envoys' step, worded (BattleEnvoysView.asked): what the enemy opened with, the two sides'
## strength as the king knows it, and the answers side by side, so that all of them are in sight.
func __show_envoys(view: Dictionary) -> void:
	%Title.text = Words.say(session.kernel.data, session.kernel.state, "ui.battle.parley.title_envoys", {"place": _place()})
	%Call.text = " ".join(PackedStringArray(view["said"]))
	_clear_options()
	show_status("")
	%Options.hide()
	%Answers.show()
	for option: Dictionary in view["options"]:
		__add_answer(option)
	%Customs.text = Words.say(session.kernel.data, session.kernel.state, "ui.battle.agreements", {"agreements": view["customs"]})
	%Customs.visible = String(view["customs"]) != ""
	_first_man = view["crown"]
	_show_first()
	_show_man(%Theirs, view["enemy"])
	%ToBattle.hide()
	%GoOn.hide()
	show()
	fit_to(_map_rect)

## How the envoys' talk ended (`talk` of resolve_battle_decision's reply).
func show_talk(talk: Dictionary) -> void:
	_talk = talk
	var view: Dictionary = Words.worded(session.kernel.data, session.kernel.state,
		BattleEnvoysView.result(session.kernel.data, session.kernel.state, talk))
	var lines := PackedStringArray(view["said"])
	for e: Dictionary in view["effects"]:
		lines.append(_effect_line(e))
	%Call.text = "\n".join(lines)
	show_status("")
	_clear_options()
	%Options.hide()   # an empty box would still take its gap
	_show_man(%Ours, view["crown"])
	_show_man(%Theirs, view["enemy"])
	%GoOn.show()
	show()

## One of the king's answers to the envoys: its button over what follows from it and its price.
func __add_answer(option: Dictionary) -> void:
	var button := __answer_button(String(option["choice"]))
	button.text = String(option["label"])
	var detail := Label.new()
	detail.theme_type_variation = &"CardText"
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.text = "\n".join(PackedStringArray([option["detail"]] + (option["price"] as Array)))
	var card := VBoxContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(button)
	card.add_child(detail)
	%Answers.add_child(card)

## The button that gives the answer `choice`, still blank.
func __answer_button(choice: String) -> Button:
	var button := Button.new()
	button.name = choice.replace(":", "_")
	button.theme_type_variation = &"CardCommand"
	button.pressed.connect(func() -> void: decision_selected.emit(_token, choice))
	return button

## A row for the champions' answer `choice`: [its button, the words beside it], both still blank.
func __add_option(choice: String) -> Array:
	var button := __answer_button(choice)
	var detail := Label.new()
	detail.theme_type_variation = &"CardText"
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(button)
	row.add_child(detail)
	%Options.add_child(row)
	return [button, detail]

## The answer's result: the battle view's `duel` (BattlePresentation.duel_view).
func show_result(duel: Dictionary) -> void:
	var d := session.kernel.data
	var s := session.kernel.state
	_result = duel
	duel = Words.worded(d, s, duel)
	var crown: Dictionary = duel.get("crown", {})
	var enemy: Dictionary = duel.get("enemy", {})
	var lines: PackedStringArray = []
	var crown_side := String(duel.get("crown_side", ""))
	if String(duel.get("winner", "")) != "":
		var crown_won := String(duel["winner"]) == crown_side
		lines.append(Words.say(d, s, "ui.battle.parley.duel_won", {"character": (crown if crown_won else enemy)["id"],
			"character_to": (enemy if crown_won else crown)["id"]}))
		if String(duel["fate"]) == "unhorsed":   # it costs him nothing, so no effect below tells it
			lines.append(Words.say(d, s, "battle.reason.duel_fate", {"character": (enemy if crown_won else crown)["id"],
				"fate": duel["fate"]}))
	elif String(duel.get("refused_by", "")) == crown_side and crown_side != "":
		lines.append(Words.say(d, s, "letter.battle.duel_refused_crown", {"character": enemy.get("id", ""), "place": _place()}))
	elif String(duel.get("refused_by", "")) != "":
		lines.append(Words.say(d, s, "letter.battle.duel_refused_foe", {"character": enemy.get("id", ""),
			"character_to": crown.get("id", ""), "place": _place()}))
	else:
		lines.append(Words.say(d, s, "ui.battle.parley.no_duel"))
	for e: Dictionary in duel.get("effects", []):
		lines.append(_effect_line(e))
	%Call.text = "\n".join(lines)
	show_status("")
	_clear_options()
	%Options.hide()   # an empty box would still take its gap
	_show_man(%Ours, crown)
	_show_man(%Theirs, enemy)
	%ToBattle.show()
	show()

## One effect with its reason: whose, what moved and by how much, and why.
func _effect_line(e: Dictionary) -> String:
	var d := session.kernel.data
	var s := session.kernel.state
	var p := {"delta_signed": roundi(float(e["delta"])), "reason": e["reason"]}
	match String(e["kind"]):
		"morale":
			p["regiment"] = e["who"]
			return Words.say(d, s, "ui.battle.parley.effect_morale", p)
		"opinion":
			p["character"] = e["who"]
			return Words.say(d, s, "ui.battle.parley.effect_opinion", p)
		"prestige":
			p["character"] = e["who"]
			return Words.say(d, s, "ui.battle.parley.effect_prestige", p)
		"gold":
			return Words.say(d, s, "ui.battle.parley.effect_gold", p)
		"legitimacy":
			return Words.say(d, s, "ui.battle.parley.effect_legitimacy", p)
	# a fate: its reason names the man and what befell him
	return Words.text(d, s, e["reason"])

func _show_first() -> void:
	_show_man(%Ours, _first_man)

func _show_man(column: Control, man: Dictionary) -> void:
	column.modulate.a = 0.0 if man.is_empty() else 1.0
	if man.is_empty():
		return
	(column.get_node("Portrait") as TextureRect).texture = CharacterPortrait.texture_for(String(man["portrait_id"]))
	(column.get_node("Name") as Label).text = String(man["name"])

func _clear_options() -> void:
	%Customs.hide()
	%Answers.hide()
	for row: Node in %Options.get_children() + %Answers.get_children():
		row.get_parent().remove_child(row)
		row.queue_free()

func _place() -> String:
	return Words.text(session.kernel.data, session.kernel.state, _where)
