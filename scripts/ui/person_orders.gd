class_name PersonOrders
extends RefCounted
## What the king can order about the person whose page stands open (SpeakerDossier): to set the
## Spymaster on them, to put them in a cell or send them into exile, or to let them go; and on the
## Spymaster's own, to send out his whisperers. Under each
## stands what it costs, or why it is refused. A cell and exile make enemies for life, so they
## take a second press on the same button.

## The button of each order, by what it asks for: the mode of CHARACTER_PUNISH, or CHARACTER_FREE.
const BUTTONS := {Punishments.IMPRISON: "%ImprisonButton", Punishments.EXILE: "%ExileButton",
	Punishments.FREE: "%FreeButton"}

## The scene whose nodes this fills (and whose session it reads).
var __host: ConversationScene
var __who := ""
## Which of BUTTONS has had its first press, "" for none.
var __asked := ""


func _init(scene: ConversationScene) -> void:
	__host = scene
	(scene.get_node("%InquiryButton") as Button).pressed.connect(__order_inquiry)
	(scene.get_node("%WhispersButton") as Button).pressed.connect(__send_whisperers)
	for what: String in BUTTONS:
		(scene.get_node(BUTTONS[what]) as Button).pressed.connect(__press.bind(what))


## The orders about `who`, "" for nobody.
func show_for(who: String) -> void:
	if who != __who:
		__asked = ""
	__who = who
	refresh()


## Asked again whenever the kernel's state has moved (the host's `revision`).
func refresh() -> void:
	var state := __host.session.kernel.state
	var known := state != null and state.characters.has(__who)
	var here := known and FactionSystem.at_kings_court(__host.session.kernel.data, state, __who)
	var held := known and (state.characters[__who] as Character).is_held()
	(__host.get_node("%PersonOrders") as Control).visible = here or held
	(__host.get_node("%InquiryButton") as Control).visible = here
	(__host.get_node("%InquiryNote") as Control).visible = here
	var spymaster := here and String(state.council.get(Inquiries.SEAT, "")) == __who
	(__host.get_node("%WhispersButton") as Control).visible = spymaster
	(__host.get_node("%WhispersNote") as Control).visible = spymaster
	if spymaster:
		__fill_whispers()
	if here:
		__fill_inquiry()
	if here or held:
		__fill_removals(held)


func __fill_inquiry() -> void:
	var data := __host.session.kernel.data
	var state := __host.session.kernel.state
	var order := Inquiries.offer(__who)
	ActionSystem.check_offers([order], data, state)
	var under := order.error
	if order.allowed():
		under = Msg.make("ui.dossier.inquiry", {"gold": roundi(OrderCost.gold_of(data, Inquiries.ORDER)),
			"days": int(data.bal("inquiry_days"))})
	elif state.inquiry != null and state.inquiry.who == __who:
		under = Inquiries.begun(state)
	var button := __host.get_node("%InquiryButton") as Button
	button.text = UiPalette.command_label(Words.text(data, state, order.label))
	button.disabled = not order.allowed()
	(__host.get_node("%InquiryNote") as Label).text = Words.text(data, state, under)


func __fill_whispers() -> void:
	var data := __host.session.kernel.data
	var state := __host.session.kernel.state
	var order := RealmOrders.whispers()
	ActionSystem.check_offers([order], data, state)
	var button := __host.get_node("%WhispersButton") as Button
	button.text = UiPalette.command_label(Words.text(data, state, order.label))
	button.disabled = not order.allowed()
	(__host.get_node("%WhispersNote") as Label).text = Words.text(data, state,
		RealmOrders.whispers_hint(data) if order.allowed() else order.error)


## One held has the way out, anybody else the cell and exile. What refuses one of the two refuses
## the other, so one note stands under both.
func __fill_removals(held: bool) -> void:
	var data := __host.session.kernel.data
	var state := __host.session.kernel.state
	var offers := Punishments.offers(__who, held)
	ActionSystem.check_offers(offers, data, state)
	for what: String in BUTTONS:
		(__host.get_node(BUTTONS[what]) as Control).visible = false
	for offer in offers:
		var button := __host.get_node(BUTTONS[__asked_by(offer)]) as Button
		button.visible = true
		button.disabled = not offer.allowed()
		var words := UiPalette.command_label(Words.text(data, state, offer.label))
		button.text = Words.say(data, state, "ui.dossier.press_again", {"order": words}) if __asked == __asked_by(offer) else words
	var lines: Array[Dictionary] = [offers[0].error]
	if offers[0].allowed():
		lines = __price_of_freeing() if held else __price_of_removal()
	(__host.get_node("%RemovalNote") as Label).text = "\n".join(lines.map(func(line: Dictionary) -> String:
		return Words.text(data, state, line)))


func __price_of_freeing() -> Array[Dictionary]:
	return [Msg.make("ui.dossier.free", {"name": Msg.person(__who),
		"legitimacy": absi(int(__host.session.kernel.data.bal("free_legitimacy")))})]


func __price_of_removal() -> Array[Dictionary]:
	var data := __host.session.kernel.data
	var state := __host.session.kernel.state
	var costs := {"cell": absi(Punishments.legitimacy_of(data, state, __who, Punishments.IMPRISON)),
		"exile": absi(Punishments.legitimacy_of(data, state, __who, Punishments.EXILE))}
	var out: Array[Dictionary] = [Msg.make("ui.dossier.removal_proven" if Punishments.is_proven(data, state, __who)
		else "ui.dossier.removal", costs)]
	var kin := Punishments.kin_of(data, state, __who).size()
	if kin > 0:
		out.append(Msg.make("ui.dossier.feud", {"n": kin}))
	return out


static func __asked_by(offer: OrderOffer) -> String:
	return String(offer.request.params.get("mode", offer.request.action_code))


func __press(what: String) -> void:
	if what != Punishments.FREE and __asked != what:
		__asked = what
		refresh()
		return
	__asked = ""
	var state := __host.session.kernel.state
	for offer in Punishments.offers(__who, (state.characters[__who] as Character).is_held()):
		if __asked_by(offer) == what:
			await __host.session.ask(&"try_execute", [offer.request])
	__host.dossier.reword()   # what they think of the king has moved as well


func __send_whisperers() -> void:
	await __host.session.ask(&"try_execute", [RealmOrders.whispers().request])
	refresh()


func __order_inquiry() -> void:
	await __host.session.ask(&"try_execute", [Inquiries.offer(__who).request])
	refresh()
