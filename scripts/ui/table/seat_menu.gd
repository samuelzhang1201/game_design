class_name SeatMenu
extends PopupMenu
## Who can be asked to an empty chair of the council (CouncilSeats.offers): a row for each, with
## the gold it takes. One who will not come, or whom the crown cannot pay, stands greyed with the
## reason. A click asks them. Lives in council_seal.tscn as %SeatMenu.

## This view's session, found as the view enters the tree (Session.of).
var session: Session
var __offers: Array[OrderOffer] = []


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	# The menu hides before it says what was chosen: the offers stand until it opens again.
	id_pressed.connect(__ask)


## `at` in global px.
func open_for(seat: String, at: Vector2) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	__offers = CouncilSeats.offers(data, state, seat)
	ActionSystem.check_offers(__offers, data, state)
	clear()
	for i in __offers.size():
		var offer := __offers[i]
		add_item(Words.text(data, state, offer.label), i)
		set_item_disabled(i, not offer.allowed())
		set_item_tooltip(i, Words.text(data, state, Msg.make("ui.seal.ask_hint") if offer.allowed() else offer.error))
	popup_on_parent(Rect2i(Vector2i(at.round()), Vector2i.ONE))


func __ask(id: int) -> void:
	var request := __offers[id].request
	var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
	session.publish_news(CourtWords.done(session.kernel.data, session.kernel.state, request.action_code) if outcome.ok else outcome.error)
