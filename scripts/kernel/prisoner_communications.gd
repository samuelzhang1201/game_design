class_name PrisonerCommunications
extends RefCounted
## Negotiation and fulfillment letters disclose only what has reached the king. A letter is an order
## in a courier's bag, {action_code, proposal_id, phase, realm}; what it says stands in the proposal's
## `communications` from the day it was written.
const ACTION := "PRISONER_LETTER"
## A letter's target when it is no holder: the king, or a kingdom's court (its code follows).
const TO_KING := "king"
const TO_REALM := "realm:"
## The letters that ride to the king.
const HOMEWARD: Array[String] = ["response", "offer_failure", "receipt"]


## What the king knows of a proposal.
class Known:
	extends RefCounted
	var status := ""
	## Realm -> whether it agreed; a realm whose answer has not come is not in it.
	var consents: Dictionary[String, bool] = {}
	## Null until he knows that the terms were carried out.
	var result: PrisonerProposal.Settlement
	var reason: Variant = ""


## A court's place, or why no letter can reach it.
class Court:
	extends Answer
	var at := Vector2i.ZERO


static func is_letter(c: Dictionary) -> bool:
	return String(CourierSystem.first_order(c).get("action_code", "")) == ACTION


## Null when there is no such proposal.
static func projection(state: GameState, id: String) -> Known:
	var proposal: PrisonerProposal = state.prisoner_proposals.get(id)
	if proposal == null:
		return null
	var known := Known.new()
	var told := proposal.communications
	known.status = proposal.status if told == null else told.visible_status
	known.reason = proposal.request.reason if told == null else told.received_reason
	known.consents[proposal.request.proposer] = true
	for realm in proposal.consents:
		if told == null or not told.offers.has(realm) or told.offers[realm].phase == "received":
			known.consents[realm] = proposal.consents[realm]
	if known.status == "fulfilled":
		known.result = proposal.result
	return known


static func propose(repo: DataRepository, state: GameState, raw: Dictionary) -> PrisonerDisposition.Done:
	var done := PrisonerDisposition.Done.new()
	done.error = PrisonerDisposition.propose(repo, state, raw).error
	if not done.is_ok():
		return done
	var id := String(raw["id"])
	var proposal := PrisonerProposal.edit_of(state, id)
	var letters := proposal.letters()
	for realm in proposal.frozen.required_parties:
		if proposal.consents.has(realm):
			continue
		var court := __court(repo, state, realm)
		if not court.is_ok():
			done.error = court.error
			return done
		__send(repo, state, TO_REALM + realm, court.at, __letter(id, "offer", realm), done)
		if not done.is_ok():
			return done
		letters.offers[realm] = PrisonerProposal.Offer.new()
		letters.offers[realm].reason = proposal.request.reason
	return done


## The crown's own answer to a proposal, which it knows at once.
static func respond(state: GameState, id: String, realm: String, accepted: bool) -> Answer:
	var answer := PrisonerDisposition.respond(state, id, realm, accepted)
	var proposal: PrisonerProposal = state.prisoner_proposals.get(id)
	if answer.is_ok() and proposal.communications != null and proposal.status != "fulfilled" \
			and proposal.communications.visible_status in ["proposed", "accepted"]:
		PrisonerProposal.edit_of(state, id).communications.visible_status = proposal.status
	return answer


## Sends the word to every holder the king cannot speak to, or carries the terms out when he can
## speak to them all.
static func fulfill(repo: DataRepository, state: GameState, id: String) -> PrisonerDisposition.Done:
	# Validate the entire candidate before issuing any command or postage.
	var done := PrisonerDisposition.Done.new()
	done.error = __would_settle(repo, state, id).error
	if not done.is_ok():
		return done
	var proposal: PrisonerProposal = state.prisoner_proposals[id]
	var remote: Array[String] = []
	var word := PrisonerProposal.Fulfillment.new()
	word.reason = proposal.request.reason
	for holder in proposal.frozen.holder_codes():
		if KingSystem.can_command(repo, state, holder):
			word.reach(holder)
		else:
			remote.append(holder)
	if remote.is_empty():
		done = PrisonerDisposition.settle(repo, state, id)
		if done.is_ok() and proposal.communications != null:
			PrisonerProposal.edit_of(state, id).communications.visible_status = "fulfilled"
		return done
	var letters := PrisonerProposal.edit_of(state, id).letters()
	letters.fulfillment = word
	letters.tell("fulfilling", Msg.make("prisoner.fulfillment_riding"))
	for holder in remote:
		var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, Units.row(repo, holder, state)))
		__send(repo, state, holder, at, __letter(id, "fulfill"), done)
		if not done.is_ok():
			return done
	# Postage cannot borrow money reserved for the ransom.
	done.error = __would_settle(repo, state, id).error
	return done


## Whether the terms could be carried out now: tried on a copy, and nothing of it is kept.
static func __would_settle(repo: DataRepository, state: GameState, id: String) -> Answer:
	return PrisonerDisposition.settle(repo, StateTx.trial(state), id)


static func __court(repo: DataRepository, state: GameState, realm: String) -> Court:
	var court := Court.new()
	var code := String((repo.kingdoms.get(realm, {}) as Dictionary).get("capital_burg", ""))
	var town: Dictionary = repo.burgs.get(code, {})
	if town.is_empty() or MapOwnership.owner_of(repo, state, String(town.get("province_code", ""))) != realm:
		court.error = Msg.make("order.refused.prisoner_no_capital")
	else:
		court.at = ArmyRoute.pack_to_metres(repo, Vector2(float(town["x"]), float(town["y"])))
	return court


static func __letter(id: String, phase: String, realm := "") -> Dictionary:
	var letter := {"action_code": ACTION, "proposal_id": id, "phase": phase}
	if realm != "":
		letter["realm"] = realm
	return letter


## Puts the letter in the bag of a rider who leaves for `target` today, or pays for one; the fee, or
## why there is no rider, goes into `done`.
static func __send(repo: DataRepository, state: GameState, target: String, at: Vector2i, letter: Dictionary,
		done: PrisonerDisposition.Done) -> void:
	for c: Dictionary in state.couriers:
		if is_letter(c) and c.target == target and int(c.days) == 0 and int(c.issued) == state.absolute_day() \
				and String(CourierSystem.first_order(c).phase) == letter.phase:
			c.orders.append(letter)
			return
	var fee := CourierSystem.fee_gold(repo, CourierSystem.ORDINARY)
	if BattleOrders.available_gold(state) < fee:
		done.error = Msg.make("order.refused.prisoner_postage_unaffordable")
		return
	var reason := Msg.make("world.reason.prisoner_postage")
	var paid := WorldLedger.apply(repo, state, "metrics.treasury", -fee, reason, ACTION, true)
	if not paid.moved() or paid.delta != -fee:
		done.error = Msg.make("order.refused.prisoner_postage_failed")
		return
	done.effects.append(paid.in_order(true))
	var from := ArmyRoute.pack_to_metres(repo, CourierSystem.origin(repo, state))
	state.next_courier_id += 1
	var c := {"id": state.next_courier_id, "kind": CourierSystem.ORDINARY,
		"x_m": from.x, "y_m": from.y, "target": target, "orders": [letter],
		"path": [], "aim_x_m": at.x, "aim_y_m": at.y, "issued": state.absolute_day(),
		"days": 0, "day_m": 0, "slow_spell": -1}
	route(repo, c, at)
	state.couriers.append(c)


static func route(repo: DataRepository, c: Dictionary, at: Vector2i) -> void:
	c.aim_x_m = at.x
	c.aim_y_m = at.y
	c.path = CourierSystem.path_between(repo, ArmyRoute.metres_to_pack(repo, Vector2i(c.x_m, c.y_m)),
		ArmyRoute.metres_to_pack(repo, at))


## Empty on a lost holder; responses and receipts always follow the king.
static func prepare(repo: DataRepository, state: GameState, c: Dictionary) -> Variant:
	var phase := String(CourierSystem.first_order(c).phase)
	if phase in HOMEWARD:
		var king := KingSystem.position(state)
		if king != Vector2i(c.aim_x_m, c.aim_y_m):
			route(repo, c, king)
	elif phase == "fulfill":
		var holder := String(c.target)
		if not PrisonerSystem.live_holder(repo, state, holder):
			return Msg.make("prisoner.holder_gone")
		var reg := Units.row(repo, holder, state)
		CourierSystem.reaim(repo, state, c, reg)
	return ""


static func ride(repo: DataRepository, state: GameState, c: Dictionary, today: int, events: Array) -> bool:
	var failure: Variant = prepare(repo, state, c)
	c.days = int(c.days) + 1
	if int(c.days) > int(repo.bal("courier_max_days")):
		failure = Msg.make("prisoner.courier_deadline")
	if Msg.is_blank(failure):
		CourierSystem.advance(repo, state, c, today, events)
		if not (c.path as Array).is_empty():
			return true
	if not Msg.is_blank(failure) and String(CourierSystem.first_order(c).phase) in HOMEWARD:
		# A lost return leg cannot tell the king the decision or execution result.
		for order: Dictionary in CourierSystem.orders_of(c):
			if not state.prisoner_proposals.has(order.proposal_id):
				continue
			var letters := PrisonerProposal.edit_of(state, order.proposal_id).communications
			letters.tell("unconfirmed", Msg.make("prisoner.courier_overdue"))
			if order.phase == "receipt":
				letters.fulfillment.phase = "failed"
			else:
				letters.offers[order.realm].phase = "failed"
		events.append(CourierSystem.event_of("fuse", c))
		return false
	var returning: Array = []
	for order: Dictionary in CourierSystem.orders_of(c):
		var reply := __arrive(repo, state, c, order, failure)
		if not reply.is_empty():
			returning.append(reply)
	events.append(CourierSystem.event_of("delivered", c))
	if returning.is_empty():
		return false
	c.orders = returning
	c.target = TO_KING
	c.days = 0
	c.day_m = 0
	route(repo, c, KingSystem.position(state))
	return true


## Whether the terms and the custody they were agreed on still stand, or why not.
static func __stands(repo: DataRepository, state: GameState, proposal: PrisonerProposal) -> Answer:
	var checked := PrisonerDisposition.inspect(repo, state, proposal.request)
	if checked.is_ok() and not checked.custody.same_as(proposal.frozen):
		return Answer.refused(Msg.make("order.refused.prisoner_frozen_changed"))
	return checked


## A foreign court's answer to an offer: yes, or no and why.
static func __decision(repo: DataRepository, state: GameState, proposal: PrisonerProposal, realm: String) -> Answer:
	var stands := __stands(repo, state, proposal)
	if not stands.is_ok():
		return stands
	var court := __court(repo, state, realm)
	if not court.is_ok():
		return court
	var terms := proposal.request
	if terms.kind == "ransom":
		if terms.money > proposal.valuation.asking_gold or PrisonerDisposition.purse_of(repo, state, terms.payer) < terms.money:
			return Answer.refused(Msg.make("prisoner.ransom_too_high"))
	elif terms.kind == "exchange":
		var counts := {}
		for holder: PrisonerProposal.Holder in proposal.frozen.holders.values():
			counts[holder.realm] = int(counts.get(holder.realm, 0)) + holder.count
		var amounts := counts.values()
		if amounts.size() != 2 or amounts[0] != amounts[1]:
			return Answer.refused(Msg.make("prisoner.unequal_exchange"))
	return Answer.new()


## What a letter does where it arrives, and the letter that goes back to the king with the same
## rider; {} when none does. `failure`: "" or why the letter fails, a message or (from an older
## save) a sentence.
static func __arrive(repo: DataRepository, state: GameState, c: Dictionary, order: Dictionary, failure: Variant) -> Dictionary:
	var id := String(order.proposal_id)
	if not state.prisoner_proposals.has(id):
		return {}
	match String(order.phase):
		"offer":
			return __reach_court(repo, state, id, order.realm, failure)
		"offer_failure":
			var letters := PrisonerProposal.edit_of(state, id).communications
			letters.offers[order.realm].phase = "failed"
			letters.tell("unconfirmed", Msg.make("order.refused.prisoner_offer_undelivered", {"reason": letters.offers[order.realm].reason}))
		"response":
			__hear_court(state, id, order.realm)
		"fulfill":
			return __reach_holder(repo, state, id, String(c.target), failure)
		"receipt":
			var letters := PrisonerProposal.edit_of(state, id).communications
			var executed := letters.fulfillment.phase == "executed"
			letters.fulfillment.phase = "received"
			letters.tell("fulfilled" if executed else "failed", letters.fulfillment.reason)
	return {}


static func __reach_court(repo: DataRepository, state: GameState, id: String, realm: String, failure: Variant) -> Dictionary:
	var proposal := PrisonerProposal.edit_of(state, id)
	var offer := proposal.communications.offers[realm]
	offer.phase = "returning"
	if Msg.is_ok(failure):
		failure = __court(repo, state, realm).error
	if not Msg.is_ok(failure):
		offer.reason = failure
		return __letter(id, "offer_failure", realm)
	var decision := __decision(repo, state, proposal, realm)
	offer.answer = "accepted" if decision.is_ok() else "rejected"
	offer.reason = Msg.make("prisoner.terms_accepted") if decision.is_ok() else decision.error
	return __letter(id, "response", realm)


static func __hear_court(state: GameState, id: String, realm: String) -> void:
	var offer := PrisonerProposal.edit_of(state, id).communications.offers[realm]
	offer.phase = "received"
	var heard := PrisonerDisposition.respond(state, id, realm, offer.answer == "accepted")
	var proposal := PrisonerProposal.edit_of(state, id)
	if proposal.communications.visible_status != "unconfirmed":
		proposal.communications.tell(proposal.status, offer.reason if heard.is_ok() else heard.error)


## The word reaches a holder. The last of them to have it lets everybody go, and writes to the king.
static func __reach_holder(repo: DataRepository, state: GameState, id: String, holder: String, failure: Variant) -> Dictionary:
	var proposal := PrisonerProposal.edit_of(state, id)
	var word := proposal.communications.fulfillment
	if word.phase != "riding":
		return {}
	if Msg.is_ok(failure):
		failure = __stands(repo, state, proposal).error
	if Msg.is_ok(failure):
		word.reach(holder)
		if word.delivered.size() != proposal.frozen.holders.size():
			return {}
		failure = PrisonerDisposition.settle(repo, state, id).error
	word = PrisonerProposal.edit_of(state, id).communications.fulfillment
	word.phase = "executed" if Msg.is_ok(failure) else "failed"
	word.reason = proposal.request.reason if Msg.is_ok(failure) else failure
	return __letter(id, "receipt")
