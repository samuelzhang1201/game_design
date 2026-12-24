class_name PrisonerProposal
extends StateRecord
## An agreement about captives that one realm has put to others: a row of `state.prisoner_proposals`.
## PrisonerDisposition makes it, takes the answers and carries it out; PrisonerCommunications rides
## its letters, and `communications` is what the king knows of it.

const ALWAYS: Array[String] = ["request", "frozen", "consents", "status"]
const SOMETIMES: Array[String] = ["valuation", "result", "communications", "answered"]

var request := Terms.new()
## The custody the terms were agreed on: they are carried out only while it stands.
var frozen := Custody.new()
## Realm -> whether it agreed. A realm that has not answered is not in it.
var consents: Dictionary[String, bool] = {}
## "proposed", "accepted", "rejected" or "fulfilled".
var status := ""
## Of a ransom; null for the rest.
var valuation: Valuation = null
## What was done; null until it is.
var result: Settlement = null
## Null for one that no letter was written about.
var communications: Letters = null
## The crown's paid orders about it, by their command: the same order again gets the same answer.
var answered: Dictionary[String, Paid] = {}


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"valuation":
			return Valuation.new()
		"result":
			return Settlement.new()
	return Letters.new()


static func edit_of(state: GameState, id: String) -> PrisonerProposal:
	var proposal: PrisonerProposal = StateRecord.edit(state.prisoner_proposals, id)
	proposal.touch()
	return proposal


## A realm's answer. One "no" ends it; it is accepted when every party has said yes.
func answer(realm: String, accepted: bool) -> void:
	touch()
	consents[realm] = accepted
	if not accepted:
		status = "rejected"
	elif consents.size() == frozen.required_parties.size():
		status = "accepted"
	else:
		status = "proposed"


## The letters about it, begun with the first one.
func letters() -> Letters:
	if communications == null:
		touch()
		communications = Letters.new()
		communications.visible_status = status
		communications.received_reason = request.reason
	return communications


## An older save kept the first answer whole beside the proposal, and the paid orders under another key.
func read(row: Dictionary) -> void:
	var now := row.duplicate()
	var first: Dictionary = row.get("proposal_result", {})
	now.erase("proposal_result")
	if not (first.get("valuation", {}) as Dictionary).is_empty():
		now["valuation"] = first["valuation"]
	if row.has("action_outcomes"):
		now["answered"] = row["action_outcomes"]
		now.erase("action_outcomes")
	super(now)


## What is asked for: who goes home, and on what terms.
class Terms:
	extends StateRecord

	const ALWAYS: Array[String] = ["id", "kind", "reason", "batches", "money", "proposer", "payer"]
	const SOMETIMES: Array[String] = ["no_fighting_until_day"]
	const NO_PROMISE := -1

	var id := ""
	## "ransom", "exchange" or "release" (prisoner_terms.csv).
	var kind := ""
	var reason := ""
	## In the order of their batches' ids.
	var batches: Array[PrisonerBatch.Selection] = []
	var money := 0
	var proposer := ""
	## The realm that pays a ransom, else "".
	var payer := ""
	## The last day on which those who go home may not fight; 0 for ever.
	var no_fighting_until_day := NO_PROMISE


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	## Whether those who go home promise not to fight.
	func binds_them() -> bool:
		return no_fighting_until_day != NO_PROMISE


	## An older save keeps the realms and the promise in groups of their own.
	func read(row: Dictionary) -> void:
		var flat := row.duplicate()
		for group: String in ["parties", "terms"]:
			flat.merge(row.get(group, {}))
			flat.erase(group)
		super(flat)


## The batches the terms are about, as they stood, and who has them.
class Custody:
	extends StateRecord

	const ALWAYS: Array[String] = ["batches", "holders", "required_parties"]

	## Batch id -> the batch as it was.
	var batches: Dictionary[String, PrisonerBatch] = {}
	var holders: Dictionary[String, Holder] = {}
	## The realms that must agree, in code order.
	var required_parties: Array[String] = []


	func _always() -> Array[String]:
		return ALWAYS


	func same_as(other: Custody) -> bool:
		return to_dict() == other.to_dict()


	func holder_codes() -> Array[String]:
		var codes := holders.keys()
		codes.sort()
		return codes


## A regiment that has some of them.
class Holder:
	extends StateRecord

	const ALWAYS: Array[String] = ["realm", "share", "count"]

	var realm := ""
	## Of its part of a ransom, what the regiment keeps, in thousandths.
	var share := 0
	## How many of its captives the terms are about.
	var count := 0


	func _always() -> Array[String]:
		return ALWAYS


## What the captives are worth, and how much of that the payer has.
class Valuation:
	extends StateRecord

	const ALWAYS: Array[String] = ["asking_gold", "affordable_gold"]

	var asking_gold := 0
	var affordable_gold := 0


	func _always() -> Array[String]:
		return ALWAYS


## The terms carried out.
class Settlement:
	extends StateRecord

	const ALWAYS: Array[String] = ["id", "day", "released", "payments", "civilians", "reason"]
	const NOT_KEPT: Array[String] = ["status", "effects", "family_changes", "forgone_ransom"]

	var id := ""
	var day := 0
	## How many went home.
	var released := 0
	var payments: Array[Payment] = []
	var civilians: Array[Freed] = []
	var reason := ""


	func _always() -> Array[String]:
		return ALWAYS


	## An older save says here again what the proposal, the ledger and the opinions' logs have.
	func read(row: Dictionary) -> void:
		var kept := row.duplicate()
		for key in NOT_KEPT:
			kept.erase(key)
		super(kept)


## One holder's part of a ransom.
class Payment:
	extends StateRecord

	const ALWAYS: Array[String] = ["holder_code", "realm", "gross", "captor_gold", "crown_gold", "share_permille", "reason"]

	var holder_code := ""
	var realm := ""
	var gross := 0
	var captor_gold := 0
	var crown_gold := 0
	var share_permille := 0
	var reason := ""


	func _always() -> Array[String]:
		return ALWAYS


## Captives of one batch who went home, and what was left of the batch then.
class Freed:
	extends PrisonerBatch.Selection

	const LEFT: Array[String] = ["released_total", "remaining_count", "remaining_wounded"]

	## How many of the batch have gone home so far, these included.
	var released_total := 0
	var remaining_count := 0
	var remaining_wounded := 0


	func _always() -> Array[String]:
		return super() + LEFT


	## An older save says here again what the frozen batch has.
	func read(row: Dictionary) -> void:
		var kept := {}
		for key in _always():
			if row.has(key):
				kept[key] = row[key]
		super(kept)


## The letters about a proposal, and what they have told the king.
class Letters:
	extends StateRecord

	const ALWAYS: Array[String] = ["offers", "visible_status", "received_reason"]
	const SOMETIMES: Array[String] = ["fulfillment"]

	## Realm -> the offer sent to its court.
	var offers: Dictionary[String, Offer] = {}
	## Null while no regiment has been told to let its captives go.
	var fulfillment: Fulfillment = null
	## The proposal's status, "fulfilling", "failed" or "unconfirmed" (a rider is lost).
	var visible_status := ""
	## A message, or the reason the crown wrote.
	var received_reason: Variant = ""


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func _new_part(_field: String) -> StateRecord:
		return Fulfillment.new()


	func tell(status: String, reason: Variant) -> void:
		touch()
		visible_status = status
		received_reason = reason


	## An older save has {} where nothing rode, and the result a second time.
	func read(row: Dictionary) -> void:
		var now := row.duplicate()
		now.erase("received_result")
		if (row.get("fulfillment", {}) as Dictionary).is_empty():
			now.erase("fulfillment")
		super(now)


## A letter to a realm's court, and its answer on the way back.
class Offer:
	extends StateRecord

	const ALWAYS: Array[String] = ["phase", "answer", "reason"]

	## "riding", "returning", then "received", or "failed" when the court was not reached or its
	## answer was lost.
	var phase := "riding"
	## The court's answer, "accepted" or "rejected", from the day it is on its way back; "" before.
	var answer := ""
	var reason: Variant = ""


	func _always() -> Array[String]:
		return ALWAYS


	func read(row: Dictionary) -> void:
		var now := row.duplicate()
		if row.get("decision") is bool:   # an older save's name for it, null before the answer
			now["answer"] = "accepted" if row["decision"] else "rejected"
		for key: String in ["decision", "courier_id", "received_day"]:
			now.erase(key)
		super(now)


## The word to the holders to let them go: all of them have it before anybody goes.
class Fulfillment:
	extends StateRecord

	const ALWAYS: Array[String] = ["phase", "delivered", "reason"]

	## "riding", then "executed" or "failed", and "received" when the king knows.
	var phase := "riding"
	## The holders that have the word, in code order.
	var delivered: Array[String] = []
	var reason: Variant = ""


	func _always() -> Array[String]:
		return ALWAYS


	func reach(holder: String) -> void:
		if not holder in delivered:
			touch()
			delivered.append(holder)
			delivered.sort()


	func read(row: Dictionary) -> void:
		var now := row.duplicate()
		for key: String in ["holders", "courier_ids", "received_day"]:
			now.erase(key)
		super(now)


## An order the crown paid for, and what it did.
class Paid:
	extends StateRecord

	const ALWAYS: Array[String] = ["request_digest", "outcome"]

	## Of the order (PersonnelReceipt.digest_of).
	var request_digest := ""
	var outcome := OrderOutcome.new()


	func _always() -> Array[String]:
		return ALWAYS


	static func of(order: ActionRequest, done: OrderOutcome) -> Paid:
		var paid := Paid.new()
		paid.request_digest = __digest(order.to_dict())
		paid.outcome = done.clone()
		return paid


	func is_for(order: ActionRequest) -> bool:
		return request_digest == __digest(order.to_dict())


	## Over whole numbers: 100 before a save and 100.0 after it are the same order.
	static func __digest(order: Dictionary) -> String:
		return PersonnelReceipt.digest_of(GameState.whole(order))


	## An older save holds the order whole.
	func read(row: Dictionary) -> void:
		var now := row.duplicate()
		if row.has("request"):
			now["request_digest"] = __digest(row["request"])
			now.erase("request")
		super(now)
