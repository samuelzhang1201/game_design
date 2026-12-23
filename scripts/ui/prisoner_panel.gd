class_name PrisonerPanel
extends Control

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session
## The Kind menu's entries in order: prisoner_terms.csv kinds.
const KINDS := ["ransom", "exchange", "release"]

signal action_requested(code: String, params: Dictionary)
signal character_selected(id: String)
signal closed
var _view: Dictionary = {}
## The view as it was handed over, its messages not yet worded.
var _handed: Dictionary = {}

func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	%Close.pressed.connect(func() -> void: hide(); closed.emit())
	%Batch.item_selected.connect(_batch_selected)
	%Reciprocal.item_selected.connect(_reciprocal_selected)
	%Kind.item_selected.connect(_kind_selected)
	reword()
	%Proposal.item_selected.connect(_proposal_selected)
	%People.meta_clicked.connect(func(meta: Variant) -> void: character_selected.emit(String(meta)))
	for list: ItemList in [%Names, %OtherNames]:
		list.item_activated.connect(func(index: int) -> void: character_selected.emit(String(list.get_item_metadata(index))))
	%Propose.pressed.connect(_propose)
	%Accept.pressed.connect(_respond.bind(true))
	%Reject.pressed.connect(_respond.bind(false))
	%Settle.pressed.connect(func() -> void:
		if not %Settle.disabled: action_requested.emit("PRISONER_SETTLE", {"proposal_id":_proposal_id()}))

func show_view(view: Dictionary) -> void:
	_handed = view
	# the battle view's prisoners hold messages: worded once here
	view = Words.worded(session.kernel.data, session.kernel.state, view)
	_view = view
	%Summary.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.summary", {"held": UiPalette.format_int(int(view.get("current_count", 0))), "captured": UiPalette.format_int(int(view.get("historical_captured", 0)))})
	var selected := _selected(%Batch)
	var old_id := String(selected.get("id", ""))
	var remembered := _remember(%Batch, %Count, %Wounded, %Names)
	var reciprocal := _remember(%Reciprocal, %OtherCount, %OtherWounded, %OtherNames)
	%Batch.clear()
	%Reciprocal.clear()
	for batch: Dictionary in view.get("batches", []):
		%Batch.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.batch", {"holder": batch.get("holder_label", Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.holding_regiment")), "people": _people(int(batch.get("count", 0))), "origin": batch.get("origin_label", batch.get("origin_realm", ""))}))
		%Batch.set_item_metadata(%Batch.item_count - 1, batch)
		if String(batch.get("id", "")) == old_id: %Batch.select(%Batch.item_count - 1)
	if %Batch.item_count > 0:
		_batch_selected(%Batch.selected)
		_restore(remembered, %Batch, %Count, %Wounded, %Names)
	else:
		%BatchDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.none")
		%People.clear()
	if %Reciprocal.item_count > 0:
		for i: int in %Reciprocal.item_count:
			if String(_selected_at(%Reciprocal, i).get("id", "")) == String(reciprocal.get("id", "")): %Reciprocal.select(i)
		_reciprocal_selected(%Reciprocal.selected)
		_restore(reciprocal, %Reciprocal, %OtherCount, %OtherWounded, %OtherNames)
	var previous := _proposal_id()
	%Proposal.clear()
	for proposal: Dictionary in view.get("proposals", []):
		%Proposal.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.proposal_item", {
			"kind": _kind_label(String(proposal.get("kind", ""))), "gold": UiPalette.format_int(int(proposal.get("request", {}).get("money", 0))),
			"status": Words.word("prisoner.status", String(proposal.get("status", "proposed")))}))
		%Proposal.set_item_metadata(%Proposal.item_count - 1, proposal)
		if String(proposal.get("id", "")) == previous: %Proposal.select(%Proposal.item_count - 1)
	_proposal_selected(%Proposal.selected)
	_kind_selected(%Kind.selected)
	%Status.text = ""
	show()

func _selected_at(picker: OptionButton, index: int) -> Dictionary:
	return picker.get_item_metadata(index)

func _selected(picker: OptionButton) -> Dictionary:
	return picker.get_item_metadata(picker.selected) if picker.selected >= 0 else {}

func _batch_selected(_index: int) -> void:
	var batch := _selected(%Batch)
	_fill_selection(batch, %Count, %Wounded, %Names)
	%BatchDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.details", {"holder": batch.get("holder_label", ""), "realm": batch.get("holder_realm_label", batch.get("holder_realm", "")), "wounded": UiPalette.format_int(int(batch.get("wounded_count", 0))), "seen": Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.seen_here") if bool(batch.get("current_verified", false)) else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.last_reported", {"date": Calendar.date_of_day(int(batch.get("observed_day", 0)))})})
	if String(batch.get("holder_realm", "")) != String(_view.get("player_realm", "")):
		%BatchDetails.text += "\n" + Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.only_holder")
	%Reciprocal.clear()
	for other: Dictionary in _view.get("batches", []):
		if other.get("holder_realm", "") != batch.get("origin_realm", "") or other.get("origin_realm", "") != _view.get("player_realm", ""): continue
		%Reciprocal.add_item("%s — %s" % [other.get("holder_label", ""), _people(int(other.get("count", 0)))])
		%Reciprocal.set_item_metadata(%Reciprocal.item_count - 1, other)
	if %Reciprocal.item_count > 0: _reciprocal_selected(%Reciprocal.selected)
	_kind_selected(%Kind.selected)
	%People.clear()
	for person: Dictionary in batch.get("named", []):
		%People.push_meta(String(person.id))
		%People.add_text(String(person.name))
		%People.pop()
		%People.add_text("\n")

func _reciprocal_selected(_index: int) -> void:
	_fill_selection(_selected(%Reciprocal), %OtherCount, %OtherWounded, %OtherNames)

func _fill_selection(batch: Dictionary, count: SpinBox, wounded: SpinBox, names: ItemList) -> void:
	count.max_value = int(batch.get("count", 0))
	count.value = count.max_value
	wounded.max_value = int(batch.get("wounded_count", 0))
	wounded.value = wounded.max_value
	names.clear()
	for person: Dictionary in batch.get("named", []):
		names.add_item(String(person.name))
		names.set_item_metadata(names.item_count - 1, String(person.id))
		names.select(names.item_count - 1, false)
	names.visible = names.item_count > 0

func _kind_selected(index: int) -> void:
	%Exchange.visible = index == 1
	%Price.visible = index == 0
	%Propose.disabled = %Batch.item_count == 0 or String(_selected(%Batch).get("holder_realm", "")) != String(_view.get("player_realm", "")) or (index == 1 and %Reciprocal.item_count == 0)

func _selection(batch: Dictionary, count: SpinBox, wounded: SpinBox, names: ItemList) -> Dictionary:
	var ids: Array = []
	for index: int in names.get_selected_items(): ids.append(String(names.get_item_metadata(index)))
	return {"batch_id":String(batch.get("id", "")), "count":int(count.value), "wounded_count":int(wounded.value), "named_ids":ids}

func _remember(picker: OptionButton, count: SpinBox, wounded: SpinBox, names: ItemList) -> Dictionary:
	if picker.selected < 0: return {}
	return _selection(_selected(picker), count, wounded, names).merged({"id":_selected(picker).get("id", "")})

func _restore(previous: Dictionary, picker: OptionButton, count: SpinBox, wounded: SpinBox, names: ItemList) -> void:
	if previous.is_empty() or previous.id != _selected(picker).get("id", ""): return
	count.value = mini(int(previous.count), int(count.max_value))
	wounded.value = mini(int(previous.wounded_count), int(wounded.max_value))
	names.deselect_all()
	for index: int in names.item_count:
		if String(names.get_item_metadata(index)) in previous.named_ids: names.select(index, false)

func _propose() -> void:
	if %Propose.disabled: return
	var batch := _selected(%Batch)
	var kind := KINDS[%Kind.selected] as String
	var reason := String(%Reason.text).strip_edges()
	if reason.is_empty():
		%Status.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.give_reason")
		return
	var batches: Array = [_selection(batch, %Count, %Wounded, %Names)]
	if kind == "exchange": batches.append(_selection(_selected(%Reciprocal), %OtherCount, %OtherWounded, %OtherNames))
	var terms: Dictionary = {}
	if %Promise.button_pressed: terms["no_fighting_until_day"] = int(%Until.value)
	action_requested.emit("PRISONER_PROPOSE", {"id":String(_view.get("next_proposal_id", "")), "kind":kind, "batches":batches,
		"money":int(%Money.value) if kind == "ransom" else 0, "parties":{"proposer":String(_view.get("player_realm", "")), "payer":String(batch.get("origin_realm", "")) if kind == "ransom" else ""}, "terms":terms, "reason":reason})

func _proposal_id() -> String:
	return String(_selected(%Proposal).get("id", ""))

func _proposal_selected(_index: int) -> void:
	var proposal := _selected(%Proposal)
	var status := String(proposal.get("status", ""))
	var mine := String(_view.get("player_realm", ""))
	var required: Array = proposal.get("required_parties", [])
	var consents: Dictionary = proposal.get("consents", {})
	var pending := status == "proposed" and mine in required and not consents.has(mine)
	%Accept.disabled = not pending
	%Reject.disabled = not pending
	%Settle.disabled = status != "accepted"
	if proposal.is_empty():
		%ProposalDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.no_proposals")
		return
	var request: Dictionary = proposal.get("request", {})
	var lines: PackedStringArray = [Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.agreed_price", {"status": Words.word("prisoner.status", status), "gold": UiPalette.format_int(int(request.get("money", 0)))}), Words.text(session.kernel.data, session.kernel.state, request.get("reason", ""))]
	if status == "fulfilling": lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.riding"))
	if status in ["rejected", "failed", "unconfirmed"]: lines.append(Words.text(session.kernel.data, session.kernel.state, proposal.get("reason", Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.not_fulfilled"))))
	for party: String in required:
		var label := String(_view.get("realm_labels", {}).get(party, party))
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.consent", {"realm": label, "answer": Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.accepted") if bool(consents[party]) else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.rejected")}) if consents.has(party) else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.awaiting", {"realm": label}))
	for selection: Dictionary in request.get("batches", []):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.selected", {"people": _people(int(selection.get("count", 0))), "wounded": UiPalette.format_int(int(selection.get("wounded_count", 0))), "named": UiPalette.format_int(selection.get("named_ids", []).size())}))
	var terms: Dictionary = request.get("terms", {})
	if terms.has("no_fighting_until_day"):
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.promise_forever") if int(terms.no_fighting_until_day) == 0 else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.promise_until", {"date": Calendar.date_of_day(int(terms.no_fighting_until_day))}))
	var valuation: Dictionary = proposal.get("valuation", {})
	if not valuation.is_empty(): lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.valuation", {"asking": UiPalette.format_int(int(valuation.get("asking_gold", 0))), "affordable": UiPalette.format_int(int(valuation.get("affordable_gold", 0)))}))
	if status == "fulfilled":
		var receipt: Dictionary = proposal.get("result", {})
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.fulfilled", {"people": _people(int(receipt.get("released", 0))), "why": receipt.get("reason", "")}))
		for payment: Dictionary in receipt.get("payments", []):
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.payment", {"holder": payment.get("holder_label", Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.holding_regiment")), "captor": UiPalette.format_int(int(payment.get("captor_gold", 0))), "crown": UiPalette.format_int(int(payment.get("crown_gold", 0))), "why": payment.get("reason", "")}))
	%ProposalDetails.text = "\n".join(lines)

func _respond(accepted: bool) -> void:
	if (%Accept.disabled if accepted else %Reject.disabled): return
	action_requested.emit("PRISONER_RESPOND", {"proposal_id":_proposal_id(), "accepted":accepted})

func show_result(result: Dictionary) -> void:
	%Status.text = Words.text(session.kernel.data, session.kernel.state,
		result.get("reason", result.get("error", result.get("status", Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.recorded")))))

static func _people(count: int) -> String:
	return Words.say(null, null, "ui.prisoner.people", {"n": count, "count": UiPalette.format_int(count)})

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The Kind menu's entries by their terms' labels, and the open view, in the current
## language (again on a language change).
func reword() -> void:
	for i: int in KINDS.size():
		%Kind.set_item_text(i, _kind_label(String(KINDS[i])))
	if visible and not _handed.is_empty():
		show_view(_handed)


## A proposal's kind by its authored label (prisoner_terms.csv).
func _kind_label(kind: String) -> String:
	var terms: Dictionary = session.kernel.data.prisoner_terms
	return Words.data_line(session.kernel.data, terms[kind], "label") if terms.has(kind) else kind
