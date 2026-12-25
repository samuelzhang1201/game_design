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
## The view shown; its messages not yet worded.
var _view: PrisonerView = null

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

func show_view(view: PrisonerView) -> void:
	if view == null:
		view = PrisonerView.new()
	_view = view
	%Summary.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.summary", {"held": UiPalette.format_int(view.current_count), "captured": UiPalette.format_int(view.historical_captured)})
	var old_id := _id_of(_batch(%Batch))
	var remembered := _remember(%Batch, %Count, %Wounded, %Names)
	var reciprocal := _remember(%Reciprocal, %OtherCount, %OtherWounded, %OtherNames)
	%Batch.clear()
	%Reciprocal.clear()
	for batch in view.batches:
		%Batch.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.batch", {"holder": _words(batch.holder_label), "people": _people(batch.count), "origin": _words(batch.origin_label)}))
		%Batch.set_item_metadata(%Batch.item_count - 1, batch)
		if batch.id == old_id: %Batch.select(%Batch.item_count - 1)
	if %Batch.item_count > 0:
		_batch_selected(%Batch.selected)
		_restore(remembered, %Batch, %Count, %Wounded, %Names)
	else:
		%BatchDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.none")
		%People.clear()
	if %Reciprocal.item_count > 0:
		for i: int in %Reciprocal.item_count:
			if (%Reciprocal.get_item_metadata(i) as KingReport.CustodyReading).id == String(reciprocal.get("id", "")): %Reciprocal.select(i)
		_reciprocal_selected(%Reciprocal.selected)
		_restore(reciprocal, %Reciprocal, %OtherCount, %OtherWounded, %OtherNames)
	var previous := _proposal_id()
	%Proposal.clear()
	for proposal in view.proposals:
		%Proposal.add_item(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.proposal_item", {
			"kind": _kind_label(proposal.request.kind), "gold": UiPalette.format_int(proposal.request.money),
			"status": Words.word("prisoner.status", proposal.status)}))
		%Proposal.set_item_metadata(%Proposal.item_count - 1, proposal)
		if proposal.id == previous: %Proposal.select(%Proposal.item_count - 1)
	_proposal_selected(%Proposal.selected)
	_kind_selected(%Kind.selected)
	%Status.text = ""
	show()

## The agreement the picker stands on; null for none.
func _proposal() -> PrisonerView.Proposal:
	return %Proposal.get_item_metadata(%Proposal.selected) as PrisonerView.Proposal if %Proposal.selected >= 0 else null

## The captives the picker stands on; null for none.
func _batch(picker: OptionButton) -> KingReport.CustodyReading:
	return picker.get_item_metadata(picker.selected) as KingReport.CustodyReading if picker.selected >= 0 else null

static func _id_of(batch: KingReport.CustodyReading) -> String:
	return batch.id if batch != null else ""

## A message of the view, in words.
func _words(message: Variant) -> String:
	return Words.text(session.kernel.data, session.kernel.state, message)

func _batch_selected(_index: int) -> void:
	var batch := _batch(%Batch)
	_fill_selection(batch, %Count, %Wounded, %Names)
	var seen := Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.seen_here") if batch.current_verified \
		else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.last_reported", {"date": Calendar.date_of_day(batch.observed_day)})
	%BatchDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.details", {"holder": _words(batch.holder_label), "realm": _words(batch.holder_realm_label), "wounded": UiPalette.format_int(batch.wounded_count), "seen": seen})
	if batch.holder_realm != _view.player_realm:
		%BatchDetails.text += "\n" + Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.only_holder")
	%Reciprocal.clear()
	for other in _view.batches:
		if other.holder_realm != batch.origin_realm or other.origin_realm != _view.player_realm: continue
		%Reciprocal.add_item("%s — %s" % [_words(other.holder_label), _people(other.count)])
		%Reciprocal.set_item_metadata(%Reciprocal.item_count - 1, other)
	if %Reciprocal.item_count > 0: _reciprocal_selected(%Reciprocal.selected)
	_kind_selected(%Kind.selected)
	%People.clear()
	for person in batch.named:
		%People.push_meta(person.id)
		%People.add_text(_words(person.name))
		%People.pop()
		%People.add_text("\n")

func _reciprocal_selected(_index: int) -> void:
	_fill_selection(_batch(%Reciprocal), %OtherCount, %OtherWounded, %OtherNames)

func _fill_selection(batch: KingReport.CustodyReading, count: SpinBox, wounded: SpinBox, names: ItemList) -> void:
	count.max_value = batch.count
	count.value = count.max_value
	wounded.max_value = batch.wounded_count
	wounded.value = wounded.max_value
	names.clear()
	for person in batch.named:
		names.add_item(_words(person.name))
		names.set_item_metadata(names.item_count - 1, person.id)
		names.select(names.item_count - 1, false)
	names.visible = names.item_count > 0

func _kind_selected(index: int) -> void:
	%Exchange.visible = index == 1
	%Price.visible = index == 0
	%Propose.disabled = %Batch.item_count == 0 or _batch(%Batch) == null \
		or _batch(%Batch).holder_realm != _view.player_realm or (index == 1 and %Reciprocal.item_count == 0)

func _selection(batch: KingReport.CustodyReading, count: SpinBox, wounded: SpinBox, names: ItemList) -> Dictionary:
	var ids: Array = []
	for index: int in names.get_selected_items(): ids.append(String(names.get_item_metadata(index)))
	return {"batch_id":_id_of(batch), "count":int(count.value), "wounded_count":int(wounded.value), "named_ids":ids}

func _remember(picker: OptionButton, count: SpinBox, wounded: SpinBox, names: ItemList) -> Dictionary:
	if picker.selected < 0: return {}
	return _selection(_batch(picker), count, wounded, names).merged({"id":_id_of(_batch(picker))})

func _restore(previous: Dictionary, picker: OptionButton, count: SpinBox, wounded: SpinBox, names: ItemList) -> void:
	if previous.is_empty() or previous.id != _id_of(_batch(picker)): return
	count.value = mini(int(previous.count), int(count.max_value))
	wounded.value = mini(int(previous.wounded_count), int(wounded.max_value))
	names.deselect_all()
	for index: int in names.item_count:
		if String(names.get_item_metadata(index)) in previous.named_ids: names.select(index, false)

func _propose() -> void:
	if %Propose.disabled: return
	var batch := _batch(%Batch)
	var kind := KINDS[%Kind.selected] as String
	var reason := String(%Reason.text).strip_edges()
	if reason.is_empty():
		%Status.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.give_reason")
		return
	var batches: Array = [_selection(batch, %Count, %Wounded, %Names)]
	if kind == "exchange": batches.append(_selection(_batch(%Reciprocal), %OtherCount, %OtherWounded, %OtherNames))
	var terms: Dictionary = {}
	if %Promise.button_pressed: terms["no_fighting_until_day"] = int(%Until.value)
	action_requested.emit("PRISONER_PROPOSE", {"id":_view.next_proposal_id, "kind":kind, "batches":batches,
		"money":int(%Money.value) if kind == "ransom" else 0, "parties":{"proposer":_view.player_realm, "payer":batch.origin_realm if kind == "ransom" else ""}, "terms":terms, "reason":reason})

func _proposal_id() -> String:
	var proposal := _proposal()
	return proposal.id if proposal != null else ""

func _proposal_selected(_index: int) -> void:
	var proposal := _proposal()
	var status := proposal.status if proposal != null else ""
	var pending := status == "proposed" and _view.player_realm in proposal.required_parties and not proposal.consents.has(_view.player_realm)
	%Accept.disabled = not pending
	%Reject.disabled = not pending
	%Settle.disabled = status != "accepted"
	if proposal == null:
		%ProposalDetails.text = Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.no_proposals")
		return
	var request := proposal.request
	var lines: PackedStringArray = [Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.agreed_price", {"status": Words.word("prisoner.status", status), "gold": UiPalette.format_int(request.money)}), _words(request.reason)]
	if status == "fulfilling": lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.riding"))
	if status in ["rejected", "failed", "unconfirmed"]: lines.append(_words(proposal.reason))
	for party in proposal.required_parties:
		var label := _words(_view.realm_labels.get(party, party))
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.consent", {"realm": label, "answer": Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.accepted") if proposal.consents[party] else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.rejected")}) if proposal.consents.has(party) else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.awaiting", {"realm": label}))
	for selection in request.batches:
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.selected", {"people": _people(selection.count), "wounded": UiPalette.format_int(selection.wounded_count), "named": UiPalette.format_int(selection.named_ids.size())}))
	if request.binds_them():
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.promise_forever") if request.no_fighting_until_day == 0 else Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.promise_until", {"date": Calendar.date_of_day(request.no_fighting_until_day)}))
	var valuation := proposal.valuation
	if valuation != null: lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.valuation", {"asking": UiPalette.format_int(valuation.asking_gold), "affordable": UiPalette.format_int(valuation.affordable_gold)}))
	if status == "fulfilled" and proposal.result != null:
		var receipt := proposal.result
		lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.fulfilled", {"people": _people(receipt.released), "why": receipt.reason}))
		for payment in receipt.payments:
			lines.append(Words.say(session.kernel.data, session.kernel.state, "ui.prisoner.payment", {"holder": proposal.holder_labels[payment.holder_code], "captor": UiPalette.format_int(payment.captor_gold), "crown": UiPalette.format_int(payment.crown_gold), "why": payment.reason}))
	%ProposalDetails.text = "\n".join(lines)

func _respond(accepted: bool) -> void:
	if (%Accept.disabled if accepted else %Reject.disabled): return
	action_requested.emit("PRISONER_RESPOND", {"proposal_id":_proposal_id(), "accepted":accepted})

func show_result(outcome: OrderOutcome) -> void:
	%Status.text = Words.text(session.kernel.data, session.kernel.state,
		Msg.make("ui.prisoner.recorded") if outcome.ok else outcome.error)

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
	if visible and _view != null:
		show_view(_view)


## A proposal's kind by its authored label (prisoner_terms.csv).
func _kind_label(kind: String) -> String:
	var term: PrisonerTerm = session.kernel.data.prisoner_terms.get(kind)
	return Words.text(session.kernel.data, session.kernel.state, term.named()) if term != null else kind
