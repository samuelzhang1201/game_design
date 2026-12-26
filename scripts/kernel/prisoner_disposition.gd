class_name PrisonerDisposition
extends RefCounted
## A proposal freezes the exact custody and terms (PrisonerProposal). Consent is separate from
## fulfillment; only the latter moves money or releases civilian personnel.

const KINDS: Array[String] = ["ransom", "exchange", "release"]


## The terms an order asked for, read and checked for their shape.
class Asked:
	extends Answer
	var terms: PrisonerProposal.Terms


## Who and what the terms are about, now.
class Inspected:
	extends Answer
	var custody: PrisonerProposal.Custody


class Valued:
	extends Answer
	var valuation: PrisonerProposal.Valuation


## Done, and the lines of it for the order's ledger.
class Done:
	extends Answer
	var effects: Array[Effect] = []


## A captor's share of a ransom, in thousandths.
class __CaptorShare:
	extends Answer

	var permille := 0


	func _init(p_permille := 0) -> void:
		permille = p_permille


	static func refused(why: Variant) -> __CaptorShare:
		var share := __CaptorShare.new()
		share.error = why
		return share


## One part of a ransom, moved.
class __Moved:
	extends Answer
	var effect: Effect


static func propose(repo: DataRepository, state: GameState, raw: Dictionary) -> Answer:
	var asked := normalize(raw)
	if not asked.is_ok():
		return asked
	var terms := asked.terms
	var old: PrisonerProposal = state.prisoner_proposals.get(terms.id)
	if old != null:
		return Answer.new() if old.request.to_dict() == terms.to_dict() \
			else Answer.refused(Msg.make("order.refused.prisoner_id_reused"))
	var checked := inspect(repo, state, terms)
	if not checked.is_ok():
		return checked
	var proposal := PrisonerProposal.new()
	if terms.kind == "ransom":
		var valued := valuation_of(repo, state, terms, checked.custody)
		if not valued.is_ok():
			return valued
		proposal.valuation = valued.valuation
	proposal.request = terms
	proposal.frozen = checked.custody
	proposal.answer(terms.proposer, true)
	state.prisoner_proposals[terms.id] = proposal
	return Answer.new()


static func respond(state: GameState, id: String, party: String, accepted: bool) -> Answer:
	var proposal: PrisonerProposal = state.prisoner_proposals.get(id)
	if proposal == null:
		return Answer.refused(Msg.make("order.refused.prisoner_no_proposal"))
	if not party in proposal.frozen.required_parties:
		return Answer.refused(Msg.make("order.refused.prisoner_not_a_party"))
	if proposal.consents.has(party):
		return Answer.new() if proposal.consents[party] == accepted \
			else Answer.refused(Msg.make("order.refused.prisoner_response_recorded"))
	if proposal.status in ["rejected", "fulfilled"]:
		return Answer.refused(Msg.make("order.refused.prisoner_proposal_closed"))
	PrisonerProposal.edit_of(state, id).answer(party, accepted)
	return Answer.new()


## Carries the terms out, once: the ransom is paid, the captives go home and their houses remember
## it. What was done stands in the proposal's `result`.
static func settle(repo: DataRepository, state: GameState, id: String) -> Done:
	var done := Done.new()
	var proposal: PrisonerProposal = state.prisoner_proposals.get(id)
	if proposal == null:
		done.error = Msg.make("order.refused.prisoner_no_proposal")
		return done
	if proposal.status == "fulfilled":
		return done
	if proposal.status != "accepted":
		done.error = Msg.make("order.refused.prisoner_all_must_accept")
		return done
	var checked := inspect(repo, state, proposal.request)
	if not checked.is_ok():
		done.error = checked.error
		return done
	if not checked.custody.same_as(proposal.frozen):
		done.error = Msg.make("order.refused.prisoner_terms_changed")
		return done
	var tx := StateTx.begin(state)
	var terms := proposal.request
	var result := PrisonerProposal.Settlement.new()
	result.id = id
	result.day = state.absolute_day()
	result.reason = terms.reason
	if terms.kind == "ransom":
		done.error = __pay_ransom(repo, tx.work, proposal, result, done.effects)
		if not done.is_ok():
			return done
	var released := PrisonerSystem.release(repo, tx.work, "disposition:" + id, terms.batches, terms.reason)
	if not released.is_ok():
		done.error = released.error
		return done
	for some in terms.batches:
		result.released += some.count
		result.civilians.append(__freed(some, tx.work.prisoner_batches[some.batch_id]))
	if terms.binds_them():
		__take_promise(tx.work, proposal)
	__tell_houses(repo, tx.work, proposal)
	var written := PrisonerProposal.edit_of(tx.work, id)
	written.status = "fulfilled"
	written.result = result
	tx.commit(["prisoner_batches", "prisoner_events", "prisoner_proposals", "unit_prize_gold",
		"military_cohorts", "military_rosters", "military_events", "metrics", "purse_month", "world", "world_log", "relationships"])
	# Retain character object identity for callers holding references.
	for person: String in tx.work.characters:
		(state.characters[person] as Character).opinion = (tx.work.characters[person] as Character).opinion
		(state.characters[person] as Character).opinion_log = (tx.work.characters[person] as Character).opinion_log
	return done


## The payer pays, and each holder's part is split between the regiment and its crown. The answer is
## why it cannot be, or Msg.ok().
static func __pay_ransom(repo: DataRepository, work: GameState, proposal: PrisonerProposal,
		result: PrisonerProposal.Settlement, effects: Array[Effect]) -> Variant:
	var terms := proposal.request
	if purse_of(repo, work, terms.payer) < terms.money:
		return Msg.make("order.refused.prisoner_ransom_unaffordable")
	var debit := __move(repo, work, terms.payer, -terms.money, terms)
	if not debit.is_ok():
		return debit.error
	effects.append(debit.effect)
	var codes := proposal.frozen.holder_codes()
	var weights: Array = codes.map(func(code: String) -> int: return proposal.frozen.holders[code].count)
	var gross := MilitaryRoster.apportion(weights, terms.money)
	for i in codes.size():
		var holder := proposal.frozen.holders[codes[i]]
		var payment := PrisonerProposal.Payment.new()
		payment.holder_code = codes[i]
		payment.realm = holder.realm
		payment.gross = int(gross[i])
		@warning_ignore("integer_division")
		payment.captor_gold = payment.gross * holder.share / 1000
		payment.crown_gold = payment.gross - payment.captor_gold
		payment.share_permille = holder.share
		payment.reason = terms.reason
		var credit := __move(repo, work, holder.realm, payment.crown_gold, terms)
		if not credit.is_ok():
			return credit.error
		effects.append(credit.effect)
		work.unit_prize_gold[codes[i]] = int(work.unit_prize_gold.get(codes[i], 0)) + payment.captor_gold
		result.payments.append(payment)
	return Msg.ok()


static func __freed(some: PrisonerBatch.Selection, batch: PrisonerBatch) -> PrisonerProposal.Freed:
	var freed := PrisonerProposal.Freed.new()
	freed.batch_id = some.batch_id
	freed.count = some.count
	freed.wounded_count = some.wounded_count
	freed.named_ids = some.named_ids.duplicate()
	freed.released_total = batch.released_count
	freed.remaining_count = batch.commoners + batch.nobles
	freed.remaining_wounded = batch.wounded_subset
	return freed


## Those who go home have given their word not to fight for a time.
static func __take_promise(work: GameState, proposal: PrisonerProposal) -> void:
	var terms := proposal.request
	for some in terms.batches:
		var source := proposal.frozen.batches[some.batch_id].source_cohort
		var cohort: MilitaryCohort = work.military_cohorts[source].clone()   # replaced, never edited in place
		work.military_cohorts[source] = cohort
		cohort.add_promise({"count": some.count, "until_day": terms.no_fighting_until_day,
			"reason": Msg.make("prisoner.agreed_not_to_fight", {"reason": terms.reason}), "proposal_id": terms.id})


## The kin of those who go home think better or worse of whoever held them.
static func __tell_houses(repo: DataRepository, work: GameState, proposal: PrisonerProposal) -> void:
	var held_by := {}   # [house, its realm] -> {the realms that held its people}
	for some in proposal.request.batches:
		var batch := proposal.frozen.batches[some.batch_id]
		var house := work.military_cohorts[batch.source_cohort].family_name
		if house != "":
			held_by.get_or_add([house, batch.origin_realm], {})[proposal.frozen.holders[batch.holder_code].realm] = true
	var term := repo.prisoner_terms[proposal.request.kind]
	var points := term.family_opinion
	var said := Msg.make("opinion.reason.prisoner_terms",
		{"label": term.explained(), "said": proposal.request.reason})
	var people := work.characters.keys()
	people.sort()
	for id: String in people:
		var person: Character = work.characters[id]
		var realms: Array = held_by.get([person.family_name, person.kingdom], {}).keys()
		realms.sort()
		for realm: String in realms:
			if realm == repo.resolve_realm("player_realm"):
				person.change_opinion(points, said, work.tick)
				continue
			var ruler := DevelopmentSystem.ruler_of(repo, work, realm)
			if ruler != null and ruler.id != id:
				RelationshipGraph.adjust(work, id, ruler.id, points, said, work.tick)


## The reference informs negotiation; a consensual price remains independent.
static func valuation_of(repo: DataRepository, state: GameState, terms: PrisonerProposal.Terms,
		custody: PrisonerProposal.Custody) -> Valued:
	var valued := Valued.new()
	var ransom := repo.prisoner_terms["ransom"]
	var asking := 0
	for some in terms.batches:
		var named := custody.batches[some.batch_id].named_ids
		var wealth := ransom.unnamed_wealth
		if not named.is_empty():
			var person := state.characters.get(named[0]) as Character
			if person == null:
				valued.error = Msg.make("order.refused.prisoner_captive_unknown")
				return valued
			wealth = int(person.attributes.get("wealth", wealth))
		asking += some.count * (ransom.base_gold + wealth * ransom.wealth_gold_per_point)
	if not __has_purse(repo, state, terms.payer):
		valued.error = Msg.make("order.refused.prisoner_no_treasury")
		return valued
	valued.valuation = PrisonerProposal.Valuation.new()
	valued.valuation.asking_gold = asking
	valued.valuation.affordable_gold = mini(asking, maxi(0, purse_of(repo, state, terms.payer)))
	return valued


## What `realm` could pay today, nothing where it has no purse; of the crown's gold, what no order has reserved.
static func purse_of(repo: DataRepository, state: GameState, realm: String) -> int:
	if realm == repo.resolve_realm("player_realm"):
		return Purses.available_gold(state)
	return floori(float(WorldLedger.value_of(repo, state, __treasury(repo, realm)))) if __has_purse(repo, state, realm) else 0


## Whether the world holds a treasury of `realm`; a purse below nothing is one too.
static func __has_purse(repo: DataRepository, state: GameState, realm: String) -> bool:
	return WorldLedger.value_of(repo, state, __treasury(repo, realm)) != null


static func __treasury(repo: DataRepository, realm: String) -> String:
	return "metrics.treasury" if realm == repo.resolve_realm("player_realm") else "economy.kingdoms.%s.treasury" % realm


static func __move(repo: DataRepository, work: GameState, realm: String, amount: int, terms: PrisonerProposal.Terms) -> __Moved:
	var moved := __Moved.new()
	var line := WorldLedger.apply(repo, work, __treasury(repo, realm), amount, terms.reason, "prisoner:" + terms.id, true)
	if not line.moved() or line.delta != amount:
		moved.error = Msg.make("order.refused.prisoner_transfer_failed")
	moved.effect = line.in_order(true)
	return moved


## Reads the terms an order asked for, {id, kind, reason, batches, money, parties, terms}: the
## player's or a model's words, so nothing in them is taken for granted.
static func normalize(raw: Dictionary) -> Asked:
	var asked := Asked.new()
	asked.error = __misshapen(raw)
	if not asked.is_ok():
		return asked
	var terms := PrisonerProposal.Terms.new()
	terms.id = raw["id"]
	terms.kind = raw["kind"]
	terms.reason = raw["reason"]
	terms.money = int(raw.get("money", 0))
	terms.proposer = raw["parties"].get("proposer", "")
	terms.payer = raw["parties"].get("payer", "")
	terms.no_fighting_until_day = int(raw.get("terms", {}).get("no_fighting_until_day", PrisonerProposal.Terms.NO_PROMISE))
	StateRecord.load_list(raw["batches"], terms.batches)
	for some in terms.batches:
		some.named_ids.sort()
		some.extra.clear()
	terms.batches.sort_custom(func(a: PrisonerBatch.Selection, b: PrisonerBatch.Selection) -> bool: return a.batch_id < b.batch_id)
	asked.terms = terms
	return asked


static func __misshapen(raw: Dictionary) -> Variant:
	for key: String in ["id", "kind", "reason"]:
		if not raw.get(key) is String or String(raw[key]).strip_edges().is_empty():
			return Msg.make("order.refused.prisoner_needs_id_kind_reason")
	if not raw["kind"] in KINDS or not raw.get("batches") is Array or raw["batches"].is_empty() \
			or not raw.get("parties") is Dictionary or not raw.get("terms", {}) is Dictionary:
		return Msg.make("order.refused.prisoner_needs_terms")
	for key: String in ["proposer", "payer"]:
		if not raw["parties"].get(key, "") is String:
			return Msg.make("order.refused.prisoner_parties_not_realms")
	var money: Variant = raw.get("money", 0)
	if not __whole(money) or (int(money) <= 0 if raw["kind"] == "ransom" else int(money) != 0):
		return Msg.make("order.refused.prisoner_price_only_ransom")
	var seen := {}
	for some: Variant in raw["batches"]:
		if not some is Dictionary or not some.get("batch_id") is String or seen.has(some["batch_id"]) \
				or not __whole(some.get("count")) or int(some["count"]) <= 0 \
				or not __whole(some.get("wounded_count", 0)) or not some.get("named_ids", []) is Array:
			return Msg.make("order.refused.prisoner_bad_batches")
		if not some.get("named_ids", []).all(func(id: Variant) -> bool: return id is String):
			return Msg.make("order.refused.prisoner_named_needs_ids")
		seen[some["batch_id"]] = true
	for key: Variant in raw.get("terms", {}):
		if key != "no_fighting_until_day" or not __whole(raw["terms"][key]):
			return Msg.make("order.refused.prisoner_bad_promise")
	return Msg.ok()


static func __whole(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0 and value == floor(value)


## Whether the terms can be carried out today, and the custody they are about.
static func inspect(repo: DataRepository, state: GameState, terms: PrisonerProposal.Terms) -> Inspected:
	var found := Inspected.new()
	found.custody = PrisonerProposal.Custody.new()
	found.error = __look(repo, state, terms, found.custody)
	return found


static func __look(repo: DataRepository, state: GameState, terms: PrisonerProposal.Terms,
		custody: PrisonerProposal.Custody) -> Variant:
	if not repo.prisoner_terms.has(terms.kind):
		return Msg.make("order.refused.prisoner_no_terms")
	if terms.no_fighting_until_day > 0 and terms.no_fighting_until_day < state.absolute_day():
		return Msg.make("order.refused.prisoner_promise_expired")
	var holding := {}
	var origins := {}
	for some in terms.batches:
		var batch: PrisonerBatch = state.prisoner_batches.get(some.batch_id)
		if batch == null or not batch.has_people(some):
			return Msg.make("order.refused.prisoner_people_gone")
		var names := batch.named_ids.duplicate()
		names.sort()
		if names != some.named_ids or (not names.is_empty() and (some.count != batch.held() or some.count != names.size())):
			return Msg.make("order.refused.prisoner_named_once")
		var source: MilitaryCohort = state.military_cohorts.get(batch.source_cohort)
		if source == null or source.captured_current < some.count:
			return Msg.make("order.refused.prisoner_source_gone")
		var code := batch.holder_code
		if not PrisonerSystem.live_holder(repo, state, code):
			return Msg.make("order.refused.prisoner_holder_cannot")
		var realm := ArmySystem.realm_of(repo, code, state)
		if not repo.kingdoms.has(realm) or not repo.kingdoms.has(batch.origin_realm) or realm == batch.origin_realm:
			return Msg.make("order.refused.prisoner_same_realm")
		var refusal := prisoner_refusal(repo, state, batch, terms.kind)
		if not Msg.is_ok(refusal):
			return refusal
		var share := prisoner_share(repo, state, code)
		if not share.is_ok():
			return share.error
		custody.batches[some.batch_id] = batch.clone()
		if not custody.holders.has(code):
			custody.holders[code] = PrisonerProposal.Holder.new()
		custody.holders[code].realm = realm
		custody.holders[code].share = share.permille
		custody.holders[code].count += some.count
		holding[realm] = true
		origins[batch.origin_realm] = true
	var required := holding.duplicate()
	if terms.kind == "ransom":
		if origins.size() != 1 or not origins.has(terms.payer):
			return Msg.make("order.refused.prisoner_wrong_payer")
		required[terms.payer] = true
	elif terms.payer != "":
		return Msg.make("order.refused.prisoner_no_payer_needed")
	if terms.kind == "exchange" and (holding.size() != 2 or holding != origins):
		return Msg.make("order.refused.prisoner_exchange_one_sided")
	if terms.binds_them():
		required.merge(origins)
	if not holding.has(terms.proposer):
		return Msg.make("order.refused.prisoner_not_holder")
	custody.required_parties.assign(required.keys())
	custody.required_parties.sort()
	return Msg.ok()


## The captor follows the division delivered to its own column.
static func prisoner_share(repo: DataRepository, state: GameState, holder: String) -> __CaptorShare:
	var d := LawSystem.def(repo, "ransom_captor_share")
	if d == null or not d.is_range() or not d.for_camps or d.lowest != 0 or d.highest != 1000:
		return __CaptorShare.refused(Msg.diag("law_system.ransom_share_law_invalid"))
	var told := CampLaws.received(repo, state, "ransom_captor_share", holder).value
	if not LawSystem.allowed(repo, "ransom_captor_share", told):
		return __CaptorShare.refused(Msg.diag("law_system.ransom_share_unlawful", {"value": told}))
	return __CaptorShare.new(int(told))


## Execution is never a disposition; an accepted ransom protection remains binding.
## Msg.ok() when the holder may dispose of `batch` by `kind`, else why not.
static func prisoner_refusal(repo: DataRepository, state: GameState, batch: PrisonerBatch, kind: String) -> Dictionary:
	if not kind in ["ransom", "exchange", "release"]:
		return Msg.make("order.refused.prisoner_kind_unavailable")
	if kind != "ransom":
		return Msg.ok()
	if batch.commoners > 0 or batch.nobles <= 0:
		return Msg.make("order.refused.prisoner_ransom_nobles_only")
	if batch.ransom_protected:
		return Msg.ok()
	var battle_id := Battle.canonical(state, batch.battle_id)
	var battle := Battle.by_id(state, battle_id)
	var agreed := BattleRules.agreements(battle)
	if battle == null and state.battle_records.has(str(battle_id)):
		agreed = state.battle_records[str(battle_id)].agreements
	var cohort: MilitaryCohort = state.military_cohorts.get(batch.source_cohort)
	var source := cohort.unit_code if cohort != null else ""
	if source != "" and BattleRules.binds_in(agreed, "noble_ransom", "allow", state.absolute_day(),
			[batch.holder_code], source):
		return Msg.ok()
	if CampLaws.received(repo, state, "ransom", batch.holder_code).value != "ransom":
		return Msg.make("order.refused.prisoner_law_forbids_ransom")
	return Msg.ok()
