class_name BattleReportPanel
extends Control
## The result of a battle, the one window for it: who holds the field, what each side brought and
## what became of it, the foe's figures as the crown reckons them (KnownStrength.of_record), and the
## full account folded under them. It opens by itself when a battle the king attended ends, from the
## letter of a battle he did not, and from the host's page, where a menu chooses among them all.

## Closed by the player; `from` is where the window stood, for its letter's flight.
signal closed(from: Rect2)
## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). It words the messages a report holds.
var session: Session
## The view as it was handed over, its messages not yet worded.
var _handed: BattleView
var _reports: Array[BattlePresentation.Result] = []
var _report: KingReport.Told   ## the battle picked
var _result: BattlePresentation.Result
## The battle the window was opened for; -1 when the menu chooses.
var __battle := -1
## The rows of the table: the figure's key in a report's `personnel`, and the name its two labels end in.
const ROWS := {"brought": "Brought", "dead": "Dead", "wounded": "Wounded", "captured": "Captured", "fled": "Fled"}

func _enter_tree() -> void:
	session = Session.of(self)

func _ready() -> void:
	%Close.pressed.connect(close)
	%Account.toggled.connect(func(on: bool) -> void: %Scroll.visible = on)
	%Report.item_selected.connect(_selected)

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open report in the current language.
func reword() -> void:
	if visible:
		show_view(_handed, __battle)


## The battle the window was opened for, -1 for a menu of them all.
func battle_id() -> int:
	return __battle


## Esc closes the window before it reaches the pause menu (Godot asks the last child first).
func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit(%Window.get_global_rect())
	hide()


## The results in `view` (the kernel's battle view), battle `only` alone or, without one, a
## menu of them all.
func show_view(view: BattleView, only := -1) -> void:
	var opened := not visible or only != __battle
	if opened:
		%Account.button_pressed = false
	_handed = view
	__battle = only
	_reports.assign(view.detailed_reports.filter(func(result: BattlePresentation.Result) -> bool:
		return only < 0 or result.told.battle_id == only))
	var previous: int = -1 if opened else %Report.selected
	%Report.clear()
	for result in _reports:
		%Report.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.report.item", {"place": result.told.place, "day": _number(result.told.end_day)}))
	%Report.visible = _reports.size() > 1
	for part: Control in [%Verdict, %When, %Losses, %Account]:
		part.visible = not _reports.is_empty()
	%Scroll.visible = _reports.is_empty() or %Account.button_pressed
	if _reports.is_empty():
		%Title.text = Words.say(session.kernel.data, session.kernel.state, "ui.report.title")
		%Summary.text = Words.say(session.kernel.data, session.kernel.state, "ui.report.none")
	else:
		%Report.select(_reports.size() - 1 if previous < 0 else mini(previous, _reports.size() - 1))
		_selected(%Report.selected)
	show()

func _selected(index: int) -> void:
	if index < 0 or index >= _reports.size(): return
	_result = _reports[index]
	_report = _result.told
	__fill_result()
	var lines: PackedStringArray = [__line("ui.report.snapshot")]
	if _result.received_day > 0: lines.append(__line("ui.report.received", {"date": Calendar.date_of_day(_result.received_day)}))
	var freed := _report.personnel.own.released
	if freed > 0: lines.append(__line("ui.report.released", {"count": freed}))
	lines.append_array(__foe_tactics())
	lines.append(__line("ui.report.section.participants"))
	for unit in _report.participants:
		lines.append(__line("ui.report.participant", {"who": unit.label if unit.holds("label") else __line("ui.report.the_regiment"),
			"commander": unit.commander if unit.holds("commander") else __line("ui.report.field_officers"), "day": _number(unit.day)}))
		if unit.tactic != "": lines[-1] += " " + __line("ui.report.tactic", {"how": Msg.make("battle.tactic.name." + unit.tactic)})
	for arrival in _report.reinforcements:
		lines.append(__line("ui.report.reinforcement", {"who": _unit(arrival.unit), "day": _number(arrival.day), "why": arrival.reason}))
	lines.append(__line("ui.report.section.command"))
	for order in _report.orders:
		lines.append(__line("ui.report.order", {"order": _order_name(order.request.kind),
			"status": Words.word("battle.warrant_status", order.status if order.status != "" else "unreported"), "why": order.reason}))
	for event in _report.events:
		lines.append(__line("ui.report.event", {"event": event.title, "choice": event.choice, "why": event.receipt.reason if event.receipt != null else ""}))
	lines.append(__line("ui.report.section.prisoners"))
	for batch in _report.prisoners:
		lines.append(__line("ui.report.captured", {"count": _number(batch.initial_count),
			"holder": batch.holder_label if batch.holds("holder_label") else _unit(batch.holder_code), "wounded": _number(batch.wounded_subset)}))
		for person in batch.named: lines.append(__line("ui.report.named_captive", {"name": person.name}))
	for gear in _report.equipment:
		for kind: String in gear.equipment:
			lines.append(__line("ui.report.equipment", {"count": _number(gear.equipment[kind]), "kind": Words.icon_label(session.kernel.data, kind, _words(kind)), "why": gear.reason}))
	for stores in _report.supplies:
		lines.append(__line("ui.report.supplies", {"who": _unit(stores.unit_code), "before": _number(stores.before), "after": _number(stores.after)}))
	lines.append(__line("ui.report.section.outcome"))
	var outcome := _report.outcome
	lines.append(_said(outcome.reason) if outcome.holds("reason") else outcome.why if outcome.why != "" else __line("ui.report.no_result"))
	if outcome.holds("winner_label"): lines.append(__line("ui.report.victorious", {"who": outcome.winner_label}))
	if outcome.town_label != "": lines.append(__line("ui.report.town", {"name": outcome.town_label}))
	for change in _report.family_changes: lines.append(__line("ui.report.family_change", {"name": __line("ui.report.family_standing"), "delta": _number(change.delta), "why": change.reason}))
	lines.append(__line("ui.report.section.settlements"))
	for settlement in _result.settlements:
		lines.append(__line("ui.report.settlement", {"kind": __settlement(settlement.kind), "why": settlement.reason}))
		if settlement.holds("released"): lines.append(__line("ui.report.released", {"count": _number(settlement.released)}))
		if settlement.holds("strategic"): lines.append(__line("ui.report.spoils", {"count": _number(settlement.strategic)}))
		for payment in settlement.payments: lines.append(__line("ui.report.payment", {"who": _unit(payment.holder_code), "captor": _number(payment.captor_gold), "crown": _number(payment.crown_gold), "why": payment.reason}))
	%Summary.text = "\n\n".join(lines)

## A line of the report: the screen's `key` with `params`, their messages worded.
func __line(key: String, params := {}) -> String:
	return Words.say(session.kernel.data, session.kernel.state, key, params)

## The tactics the foe was seen to use, and whether the commander's word before the battle was right.
func __foe_tactics() -> PackedStringArray:
	var lines := PackedStringArray()
	for tactic in _report.foe_tactics:
		lines.append(__line("ui.report.foe_tactic", {"how": Msg.make("battle.tactic.name." + tactic)}))
	var hint := _report.hint
	if hint != null:
		var expected := {"name": hint.name, "how": Msg.make("battle.tactic.name." + hint.tactic)}
		lines.append(__line("ui.report.hint_right" if hint.tactic == hint.did else "ui.report.hint_wrong", expected))
	return lines


## Who holds the field, when it was fought, and the table.
func __fill_result() -> void:
	%Title.text = __line("ui.report.battle_at", {"place": _report.place})
	%Verdict.text = __line(__verdict())
	%When.text = __line("ui.report.when", {"days": _report.duration_days, "from": Calendar.date_of_day(_report.start_day),
		"to": Calendar.date_of_day(_report.end_day)})
	%When.visible = true
	var own := _report.personnel.own
	var foe := _report.personnel.enemy
	var ours := {"brought": own.participants, "dead": own.dead, "wounded": own.wounded, "captured": own.captured, "fled": own.fled}
	var theirs := {"brought": foe.brought, "dead": foe.dead, "wounded": foe.wounded, "captured": foe.captured, "fled": foe.fled}
	for row: String in ROWS:
		get_node("%Own" + ROWS[row]).text = __figure(ours[row])
		var his: Variant = theirs[row]
		# what he brought and who fled are reckoned in whole steps; a span says so itself
		get_node("%Foe" + ROWS[row]).text = ("≈ " if row in ["brought", "fled"] and his is int and his > 0 else "") + __figure(his)


func __figure(value: Variant) -> String:
	if value is KingReport.Bounds and (value as KingReport.Bounds).hi == 0:
		return "0"
	return _number(value)


## The line that says whose the field is.
func __verdict() -> String:
	var winner := _report.outcome.winner
	if winner == "" or _report.participants.is_empty():
		return "ui.report.field.none"
	return "ui.report.field.own" if _report.participants[0].side == winner else "ui.report.field.foe"


func _unit(code: String) -> String:
	for unit in _report.participants:
		if unit.code == code:
			return Words.text(session.kernel.data, session.kernel.state, unit.label) if unit.holds("label") \
				else __line("ui.report.the_regiment")
	return __line("ui.report.reported_regiment")

func _number(value: Variant) -> String:
	if value is KingReport.Bounds:
		return "≈ %s–%s" % [_number((value as KingReport.Bounds).lo), _number((value as KingReport.Bounds).hi)]
	return UiPalette.format_int(int(value)) if value is int or value is float else __line("ui.report.not_reported")

## A reason as words: a message (a refused warrant) or a sentence an older
## report holds.
func _said(reason: Variant) -> String:
	return Words.text(session.kernel.data, session.kernel.state, reason) if session != null else str(reason)

## An order's name, its kind as words for one the table does not hold.
func _order_name(kind: String) -> String:
	var orders := session.kernel.data.battle_orders
	return Words.text(session.kernel.data, session.kernel.state, orders[kind].named()) if orders.has(kind) \
		else _words(kind if kind != "" else "Order")

## A settlement's kind: its term's label, "Settlement" for one that names none.
func __settlement(kind: String) -> String:
	if kind == "":
		return __line("ui.report.settlement_kind")
	var term: PrisonerTerm = session.kernel.data.prisoner_terms.get(kind)
	return _said(term.named()) if term != null else _words(kind)

func _words(value: String) -> String:
	return value.replace("_", " ").capitalize()
