class_name OrderOffer
extends RefCounted
## An order the kernel offers the player, on a card, a house's or a realm's
## page or in a letter: the request it would send, its words, and why the crown
## may not give it now.

var request: ActionRequest
var label: Dictionary        ## what the order says, a message
var short: Dictionary        ## the same for a narrow button, a message; the label where it has no shorter one
var error := Msg.ok()        ## why it is refused now, Msg.ok() when it may be given (check)


func _init(p_request: ActionRequest, p_label: Dictionary) -> void:
	request = p_request
	label = p_label
	short = p_label


static func make(code: String, params: Dictionary, p_label: Dictionary) -> OrderOffer:
	return OrderOffer.new(ActionRequest.make(code, params), p_label)


## One of its own to check, of an offer that others hold.
func copy() -> OrderOffer:
	return make(request.action_code, request.params.duplicate(true), label.duplicate(true))


func allowed() -> bool:
	return Msg.is_ok(error)


## Its `error`, by the kernel's own validation against `state`.
func check(system: ActionSystem, state: GameState) -> void:
	error = system.validate(request, state)


static func check_all(offers: Array[OrderOffer], repo: DataRepository, state: GameState) -> void:
	var system := ActionSystem.new(repo)
	for offer in offers:
		offer.check(system, state)


## A letter keeps the request and the words: whether it may be given is asked
## when the letter is read.
func to_dict() -> Dictionary:
	return {"action_code": request.action_code, "params": request.params.duplicate(true), "label": label.duplicate(true)}


static func from_dict(d: Dictionary) -> OrderOffer:
	return make(String(d["action_code"]), (d["params"] as Dictionary).duplicate(true), d["label"])
