class_name BattleTacticsPanel
extends Control
## The stand-off's choice of tactics: it stands at the left edge of the map and leaves the field in
## view. A row for each regiment of the crown with its arm's tactics as pictures, each starting with
## its commander's own pick, so "To battle" is one click. The tactic pointed at is told below, and why
## it cannot be taken; the map lays its places on the ground and walks the men into a chosen one. It
## asks and shows; the kernel decides.

signal decision_selected(token: String, choice: String)
## The tactics as they stand chosen, unit -> tactic, and the one pointed at, {unit, tactic} or {}.
signal weighed(tactics: Dictionary, pointed: Dictionary)

## This view's session (Session.of), found as it enters the tree.
var session: Session
var __view: Dictionary = {}
var __token := ""
var __chosen: Dictionary = {}  ## unit -> its tactic
var __buttons: Dictionary = {}  ## unit -> {tactic: its Button}
var __told: Array = []  ## [unit, tactic] the lines below tell of
var __map_rect := Rect2()


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	%ToBattle.pressed.connect(func() -> void: decision_selected.emit(__token, answer()))
	%AllAttack.pressed.connect(set_all.bind("attack"))
	%AllHold.pressed.connect(set_all.bind("hold"))
	for box: Control in [%Window, %Rows]:   # lines wrap only once laid out: fitted again when they have settled
		box.minimum_size_changed.connect(func() -> void: fit_to(__map_rect), CONNECT_DEFERRED)
	visibility_changed.connect(func() -> void: if not visible: weighed.emit({}, {}))


## A language change words this again: Godot tells every node in the tree.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and visible:
		__word()


func token() -> String:
	return __token


## The answer the kernel takes (BattleTacticChoice.choose): every regiment's tactic.
func answer() -> String:
	return ",".join(PackedStringArray(__chosen.keys().map(func(code: String) -> String: return "%s=%s" % [code, __chosen[code]])))


## Why the kernel refused the answer; "" clears it.
func show_status(said: String) -> void:
	%Status.text = said
	%Status.visible = said != ""


## How far to the right of the map's middle the ground still in view beside the window has its own.
func aside() -> float:
	return (%Window.position.x + %Window.size.x - __map_rect.position.x) / 2.0


## Stands the window at the left edge of `map_rect` (global), as tall as it needs and the map allows.
func fit_to(map_rect: Rect2) -> void:
	__map_rect = map_rect
	if map_rect.size == Vector2.ZERO:
		return
	var margin := 16.0
	var map := get_global_transform().affine_inverse() * map_rect   # in this panel's own units
	var window: Control = %Window
	var room := map.size.y - 2.0 * margin
	var rows: float = %Rows.get_combined_minimum_size().y
	var rest: float = window.get_combined_minimum_size().y - (%Scroll as Control).custom_minimum_size.y
	(%Scroll as Control).custom_minimum_size.y = maxf(60.0, minf(rows, room - rest))
	window.size = Vector2(window.custom_minimum_size.x, 0)
	window.position = map.position + Vector2(margin, maxf(margin, (map.size.y - window.size.y) / 2.0))


## The waiting choice (BattlePresentation.decision for kind "tactics"). The same one shown again
## keeps what the player has chosen.
func show_choice(view: Dictionary) -> void:
	__view = view
	if __token != String(view["token"]):
		__token = String(view["token"])
		__chosen = {}
		for unit: Dictionary in view["units"]:
			__chosen[unit["code"]] = unit["pick"]
		__told = [view["units"][0]["code"], view["units"][0]["pick"]] if not (view["units"] as Array).is_empty() else []
	show_status("")
	__word()
	show()
	fit_to(__map_rect)
	weighed.emit(__chosen.duplicate(), {})


## Every regiment takes the tactic of its arm that attacks, or that holds: its commander's own pick
## where that is one, else the first it can take. One with none keeps what it has.
func set_all(stance: String) -> void:
	for unit: Dictionary in __view["units"]:
		var open := (unit["options"] as Array).filter(func(row: Dictionary) -> bool:
			return row["stance"] == stance and Msg.is_ok(row["reason"]))
		if not open.is_empty():
			var own := open.any(func(row: Dictionary) -> bool: return row["tactic"] == unit["pick"])
			__chosen[unit["code"]] = unit["pick"] if own else open[0]["tactic"]
	__mark()
	weighed.emit(__chosen.duplicate(), {})


func __word() -> void:
	var d := session.kernel.data
	var s := session.kernel.state
	var battle := BattleSystem.battle_by_id(s, int(__view["battle_id"]))
	%Title.text = Words.say(d, s, "ui.battle.tactics.title", {"place": BattleSystem.place_label(d, s, battle.town, battle.at())})
	var hint: Dictionary = __view["hint"]
	%Hint.visible = not hint.is_empty()
	if not hint.is_empty():
		%Portrait.texture = CharacterPortrait.texture_for(String(hint["portrait_id"]))
		%Said.text = Words.say(d, s, "ui.battle.tactics.hint_%d" % int(hint["sure"]),
			{"name": hint["name"], "what": Msg.make("battle.tactic.foe." + String(hint["tactic"]))})
	for row: Node in %Rows.get_children():
		%Rows.remove_child(row)
		row.queue_free()
	__buttons = {}
	for unit: Dictionary in __view["units"]:
		%Rows.add_child(__row(unit))
	__mark()
	__tell()


func __row(unit: Dictionary) -> Control:
	var code := String(unit["code"])
	var row := HBoxContainer.new()
	row.name = "unit_" + code
	row.add_theme_constant_override("separation", 6)
	var label := Label.new()
	label.theme_type_variation = &"CardText"
	label.text = String(unit["label"])
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	__buttons[code] = {}
	var group := ButtonGroup.new()
	for option: Dictionary in unit["options"]:
		var button := __picture_button(option, group)
		var tactic := String(option["tactic"])
		button.pressed.connect(func() -> void: __choose(code, tactic))
		button.mouse_entered.connect(__point.bind(code, tactic))
		button.focus_entered.connect(__point.bind(code, tactic))
		button.mouse_exited.connect(__point_away)
		__buttons[code][tactic] = button
		row.add_child(button)
	return row


func __picture_button(option: Dictionary, group: ButtonGroup) -> Button:
	var button := Button.new()
	button.name = String(option["tactic"])
	button.theme_type_variation = &"CardFilter"
	button.toggle_mode = true
	button.button_group = group
	button.custom_minimum_size = Vector2(52, 44)
	button.disabled = not Msg.is_ok(option["reason"])
	button.accessibility_name = Words.say(session.kernel.data, session.kernel.state, "battle.tactic.name." + String(option["tactic"]))
	var picture := TacticPicture.new()
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.name = "Picture"
	picture.show_tactic(session.kernel.data, String(option["tactic"]), Color.WHITE)   # __mark inks it
	button.add_child(picture)
	return button


func __choose(code: String, tactic: String) -> void:
	__chosen[code] = tactic
	__told = [code, tactic]
	__mark()
	__tell()
	weighed.emit(__chosen.duplicate(), {})


func __point(code: String, tactic: String) -> void:
	__told = [code, tactic]
	__tell()
	weighed.emit(__chosen.duplicate(), {} if __chosen[code] == tactic else {"unit": code, "tactic": tactic})


## Pointing at nothing: the lines go back to what the regiment last told of has chosen.
func __point_away() -> void:
	if not __told.is_empty():
		__told[1] = __chosen[__told[0]]
	__tell()
	weighed.emit(__chosen.duplicate(), {})


## The chosen tactic of each regiment pressed and in gold, the others pale, one it cannot take faint.
func __mark() -> void:
	for code: String in __buttons:
		for tactic: String in __buttons[code]:
			var button: Button = __buttons[code][tactic]
			var chosen: bool = __chosen[code] == tactic
			button.set_pressed_no_signal(chosen)
			(button.get_node("Picture") as TacticPicture).set_ink(get_theme_color("font_color", "CardTitle") if chosen
				else get_theme_color("font_color", "CardHint" if button.disabled else "CardText") * Color(1, 1, 1, 0.4 if button.disabled else 0.7))


## The lines below the rows: the tactic's name, what its men do, its figures, whom it beats and loses
## to, and why it cannot be taken.
func __tell() -> void:
	if __told.is_empty():
		return
	var d := session.kernel.data
	var s := session.kernel.state
	for unit: Dictionary in __view["units"]:
		for option: Dictionary in unit["options"]:
			if unit["code"] != __told[0] or option["tactic"] != __told[1]:
				continue
			var tactic := String(option["tactic"])
			%Name.text = Words.say(d, s, "battle.tactic.name." + tactic)
			%Name.tooltip_text = Words.say(d, s, "ui.battle.tactics.pick") if unit["pick"] == tactic else ""
			%About.text = Words.say(d, s, "battle.tactic.about." + tactic)
			var lines: PackedStringArray = [Words.say(d, s, "ui.battle.tactics.numbers", {
				"attack_signed": __percent(option["attack_permille"]), "defence_signed": __percent(option["defence_permille"])})]
			for side: String in ["strong", "weak"]:
				if not (option[side] as Array).is_empty():
					var names := (option[side] as Array).map(func(other: String) -> Dictionary: return Msg.make("battle.tactic.name." + other))
					lines.append(Words.say(d, s, "ui.battle.tactics." + side, {"items": names}))
			%Figures.text = "\n".join(lines)
			%Refused.visible = not Msg.is_ok(option["reason"])
			%Refused.text = Words.text(d, s, option["reason"]) if %Refused.visible else ""


static func __percent(permille: int) -> int:
	return roundi((permille - 1000) / 10.0)
