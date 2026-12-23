class_name BattleReportPanel
extends Control

signal closed
## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). It words the messages a report holds.
var session: Session
## The view as it was handed over, its messages not yet worded.
var _handed: Dictionary = {}
var _reports: Array = []
var _report: Dictionary = {}

func _enter_tree() -> void:
	session = Session.of(self)

func _ready() -> void:
	%Close.pressed.connect(func() -> void: hide(); closed.emit())
	%Report.item_selected.connect(_selected)

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open report in the current language.
func reword() -> void:
	if visible:
		show_view(_handed)

func show_view(view: Dictionary) -> void:
	_handed = view
	# the battle view holds messages: worded once here
	view = Words.worded(session.kernel.data, session.kernel.state, view)
	_reports = view.get("detailed_reports", [])
	var previous: int = %Report.selected
	%Report.clear()
	for report: Dictionary in _reports:
		%Report.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.report.item", {"place": report.get("place", ""), "day": _number(report.get("end_day"))}))
	if _reports.is_empty(): %Summary.text = Words.say(session.kernel.data, session.kernel.state, "ui.report.none")
	else:
		%Report.select(clampi(previous, 0, _reports.size() - 1))
		_selected(%Report.selected)
	show()

func _selected(index: int) -> void:
	if index < 0 or index >= _reports.size(): return
	_report = _reports[index]
	var lines: PackedStringArray = [Words.say(session.kernel.data, session.kernel.state, "ui.report.head", {"place": _report.get("place", ""), "days": _number(_report.get("duration_days")), "from": _number(_report.get("start_day")), "to": _number(_report.get("end_day"))}), Words.say(session.kernel.data, session.kernel.state, "ui.report.snapshot")]
	if _report.has("received_day"): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.received", {"date": Calendar.date_of_day(int(_report.received_day))}))
	var personnel: Dictionary = _report.get("personnel", {})
	var own: Dictionary = personnel.get("own", {})
	if not own.is_empty():
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.own", {"participants": _number(own.get("participants")), "fit": _number(own.get("fit")), "wounded": _number(own.get("wounded")), "dead": _number(own.get("dead")), "captured": _number(own.get("captured")), "released": _number(own.get("released"))}))
	var enemy: Dictionary = personnel.get("enemy", {})
	if not enemy.is_empty(): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.enemy", {"dead": _number(enemy.get("dead")), "wounded": _number(enemy.get("wounded"))}))
	lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.section.participants"))
	for unit: Dictionary in _report.get("participants", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.participant", {"who": unit.get("label", Words.say(session.kernel.data, session.kernel.state, "ui.report.the_regiment")), "commander": unit.get("commander", Words.say(session.kernel.data, session.kernel.state, "ui.report.field_officers")), "day": _number(unit.get("day"))}))
		if unit.has("tactic"): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.tactic", {"who": _unit(String(unit.get("code", ""))), "how": Msg.make("battle.tactic.name." + String(unit["tactic"]))}))
	lines.append_array(__foe_tactics())
	for unit: Dictionary in _report.get("reinforcements", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.reinforcement", {"who": _unit(String(unit.get("unit", ""))), "day": _number(unit.get("day")), "why": unit.get("reason", "")}))
	lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.section.command"))
	for order: Dictionary in _report.get("orders", []):
		var request: Dictionary = order.get("request", {})
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.order", {"order": order.get("label", _label(session.kernel.data.battle_orders, String(request.get("kind", "Order")))), "status": Words.word("battle.warrant_status", String(order.get("status", "unreported"))), "why": order.get("reason", "")}))
	for event: Dictionary in _report.get("events", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.event", {"event": event.get("title", Words.say(session.kernel.data, session.kernel.state, "ui.report.battlefield_event")), "choice": event.get("choice", Words.say(session.kernel.data, session.kernel.state, "battle.report.ended")), "why": event.get("reason", event.get("why", event.get("receipt", {}).get("reason", "")))}))
	lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.section.prisoners"))
	for batch: Dictionary in _report.get("prisoners", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.captured", {"count": _number(batch.get("initial_count", batch.get("count"))), "holder": batch.get("holder_label", _unit(String(batch.get("holder_code", "")))), "wounded": _number(batch.get("wounded_subset", batch.get("wounded_count")))}))
		for person: Dictionary in batch.get("named", []): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.named_captive", {"name": String(person.get("name", ""))}))
	for equipment: Dictionary in _report.get("equipment", []):
		for kind: String in equipment.get("equipment", {}):
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.equipment", {"count": _number(equipment.equipment[kind]), "kind": Words.icon_label(session.kernel.data, kind, _words(kind)), "why": equipment.get("reason", "")}))
	for supply: Dictionary in _report.get("supplies", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.supplies", {"who": _unit(String(supply.get("unit_code", ""))), "before": _number(supply.get("before")), "after": _number(supply.get("after"))}))
	lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.section.outcome"))
	var outcome: Dictionary = _report.get("outcome", {})
	lines.append(_said(outcome.get("reason", outcome.get("why", outcome.get("result", Words.say(session.kernel.data, session.kernel.state, "ui.report.no_result"))))))
	if String(outcome.get("winner_label", "")) != "": lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.victorious", {"who": String(outcome.winner_label)}))
	if String(outcome.get("town_label", "")) != "": lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.town", {"name": String(outcome.town_label)}))
	for change: Dictionary in _report.get("family_changes", []): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.family_change", {"name": change.get("name", Words.say(session.kernel.data, session.kernel.state, "ui.report.family_standing")), "delta": _number(change.get("delta")), "why": change.get("reason", "")}))
	lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.section.settlements"))
	for settlement: Dictionary in _report.get("settlements", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.settlement", {"kind": __settlement(String(settlement.get("kind", ""))), "why": settlement.get("reason", "")}))
		if settlement.has("released"): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.released", {"count": _number(settlement.released)}))
		if settlement.has("strategic"): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.spoils", {"count": _number(settlement.strategic)}))
		for payment: Dictionary in settlement.get("payments", []): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.report.payment", {"who": _unit(String(payment.get("holder_code", ""))), "captor": _number(payment.get("captor_gold")), "crown": _number(payment.get("crown_gold")), "why": payment.get("reason", "")}))
	%Summary.text = "\n\n".join(lines)

## The tactics the foe was seen to use, and whether the commander's word before the battle was right.
func __foe_tactics() -> PackedStringArray:
	var d := session.kernel.data
	var s := session.kernel.state
	var lines := PackedStringArray()
	for tactic: String in _report.get("foe_tactics", []):
		lines.append(Words.say(d, s, "ui.report.foe_tactic", {"how": Msg.make("battle.tactic.name." + tactic)}))
	var hint: Dictionary = _report.get("hint", {})
	if not hint.is_empty():
		var expected := {"name": hint["name"], "how": Msg.make("battle.tactic.name." + String(hint["tactic"]))}
		if hint["tactic"] == hint["did"]:
			lines.append(Words.say(d, s, "ui.report.hint_right", expected))
		else:
			lines.append(Words.say(d, s, "ui.report.hint_wrong", expected))
	return lines

func _unit(code: String) -> String:
	for unit: Dictionary in _report.get("participants", []):
		if String(unit.get("code", "")) == code: return String(unit.get("label", Words.say(session.kernel.data, session.kernel.state, "ui.report.the_regiment")))
	return Words.say(session.kernel.data, session.kernel.state, "ui.report.reported_regiment")

func _number(value: Variant) -> String:
	if value is Dictionary and value.has("lo") and value.has("hi"): return "≈ %s–%s" % [_number(value.lo), _number(value.hi)]
	return UiPalette.format_int(int(value)) if value is int or value is float else Words.say(session.kernel.data, session.kernel.state, "ui.report.not_reported")

## A reason as words: a message (a refused warrant) or a sentence an older
## report holds.
func _said(reason: Variant) -> String:
	return Words.text(session.kernel.data, session.kernel.state, reason) if session != null else str(reason)

## A code's mirrored label from its table, the code as words for one it does not hold.
func _label(rows: Dictionary, code: String) -> String:
	return Words.data_line(session.kernel.data, rows[code], "label") if rows.has(code) else _words(code)

## A settlement's kind: its term's label, "Settlement" for one that names none.
func __settlement(kind: String) -> String:
	return _label(session.kernel.data.prisoner_terms, kind) if kind != "" else Words.say(session.kernel.data, session.kernel.state, "ui.report.settlement_kind")

func _words(value: String) -> String:
	return value.replace("_", " ").capitalize()
