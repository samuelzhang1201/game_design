class_name BattleOrders
extends RefCounted

## The warrants of battle (BattleOrder): what one may ask, what it costs, and what it does when a
## courier brings it. A warrant survives the battlefield: retries never spend or inspire twice.

## A warrant asked for: the one given, now or by the same request before, or why there is none.
class Issued:
	extends Answer

	var order: BattleOrder = null


	func _init(given: BattleOrder = null) -> void:
		order = given


	static func refused(why: Variant) -> Issued:
		var issued := Issued.new()
		issued.error = why
		return issued


## What a warrant would cost if it were given now.
class Quote:
	extends Answer

	var reserved_gold := 0   ## kept for it until it is delivered
	var available_gold := 0


## What an offered surrender came to; `error`: nobody could take it, or nobody could give it.
class Surrendered:
	extends Answer

	var handoff: BattleOrder.Handoff = null


	func _init(p_handoff: BattleOrder.Handoff = null) -> void:
		handoff = p_handoff


	static func refused(why: Variant) -> Surrendered:
		var out := Surrendered.new()
		out.error = why
		return out


static func available_gold(state: GameState) -> int:
	var gold := int(state.metrics.get("treasury", 0))
	for order: BattleOrder in state.battle_orders.values():
		gold -= order.reserved_gold
	return gold

static func kind(battle: Battle, side: String) -> String:
	var order := battle.side(side).order
	return order.kind if order != null else "hold"

## How a unit is being fought this day (its combat context's kind): the words battle.phase.<kind>.
const PHASES := ["melee", "shock", "ranged", "pursuit", "withdrawal"]

## What a side or a unit does, by its label: a battle order's, a unit task's, or how it is being fought.
static func word(repo: DataRepository, action: String) -> Variant:
	if action in PHASES:
		return Msg.make("battle.phase." + action)
	if repo.battle_orders.has(action):
		return repo.battle_orders[action].named()
	return repo.battle_behaviors[action].named() if repo.battle_behaviors.has(action) else action

## What an order does; a blank one, which changes nothing, for a kind the table lacks.
static func rule_of(repo: DataRepository, action: String) -> BattleOrderRule:
	var rule: BattleOrderRule = repo.battle_orders.get(action)
	return rule if rule != null else BattleOrderRule.new()

## Why `request` may not be given, or may no longer be carried out.
static func refusal(repo: DataRepository, state: GameState, request: BattleOrder.Request) -> Dictionary:
	var battle := BattleSystem.battle_by_id(state, request.battle_id)
	var side := request.side
	var action := request.kind
	if request.id == "":
		return Msg.make("order.refused.warrant_no_request_id")
	if battle == null or not side in BattleSystem.SIDES:
		return Msg.make("order.refused.warrant_no_battle")
	if not repo.battle_orders.has(action):
		return Msg.make("order.refused.warrant_unknown_kind", {"kind": word(repo, action)})
	var code := request.regiment()
	if code == "" or not code in battle.side(side).units or Units.record_or_start(repo, state, code) == null:
		return Msg.make("order.refused.warrant_army_left")
	for member: String in battle.side(side).units:
		var entry := Units.record_or_start(repo, state, member)
		if entry == null or entry.tie.captured or (MilitaryRoster.fit(state, member) <= 0 and (action != "surrender" or MilitaryRoster.living(state, member) <= 0)):
			return Msg.make("order.refused.warrant_army_unable")
	if not action in BattleRules.legal_actions(repo, state, battle.id, side):
		return Msg.make("order.refused.warrant_forbidden", {"kind": word(repo, action)})
	if battle.conduct.tactics != null and action in ["hold", "attack"] and kind(battle, side) != "retreat":   # either still turns back a retreat
		return Msg.make("order.refused.warrant_tactics_set")
	if battle.flight.routed_side == side and action in ["hold", "attack"]:
		return Msg.make("order.refused.warrant_side_broken")
	if action == "inspire" and battle.side(side).inspire_cooldown > state.absolute_day():
		return Msg.make("order.refused.warrant_inspire_cooldown")
	return Msg.ok()

static func reward_gold(repo: DataRepository, heads: int) -> int:
	var rate := repo.battle_orders["inspire"].reserve_gold_per_1000
	@warning_ignore("integer_division")
	return (heads * rate + 999) / 1000

static func preview(repo: DataRepository, state: GameState, request: BattleOrder.Request) -> Quote:
	var quote := Quote.new()
	quote.error = refusal(repo, state, request)
	quote.available_gold = available_gold(state)
	if not quote.is_ok():
		return quote
	if request.kind == "inspire":
		var heads := 0
		for code: String in BattleSystem.battle_by_id(state, request.battle_id).side(request.side).units:
			heads += MilitaryRoster.living(state, code)
		quote.reserved_gold = reward_gold(repo, heads)
	if quote.reserved_gold > 0 and quote.available_gold < quote.reserved_gold:
		quote.error = Msg.make("order.refused.warrant_cannot_reserve")
	return quote


static func issue(repo: DataRepository, state: GameState, request: BattleOrder.Request) -> Issued:
	var old: BattleOrder = state.battle_orders.get(request.id)
	if old != null:
		var was := old.request.to_dict()
		if old.merge_remap != null:   # a merge moved the side; the courier's retry still names the original
			was["side"] = old.merge_remap.from_side
		return Issued.new(old) if was == request.to_dict() \
			else Issued.refused(Msg.make("order.refused.request_id_reused_warrant"))
	var quote := preview(repo, state, request)
	if not quote.is_ok():
		return Issued.refused(quote.error)
	var order := BattleOrder.new(request)
	order.reserved_gold = quote.reserved_gold
	order.reason = Msg.make("army.warrant.reward_reserved")
	order.targets = BattleSystem.battle_by_id(state, request.battle_id).side(request.side).codes()
	for code: String in order.targets:
		order.target_counts[code] = MilitaryRoster.living(state, code)
	state.battle_orders[request.id] = order
	return Issued.new(order)


## A warrant still on its way lapses for `reason`. The warrant `id` as it now stands, null for none.
static func invalidate(_repo: DataRepository, state: GameState, id: String, reason: Variant) -> BattleOrder:
	var order: BattleOrder = state.battle_orders.get(id)
	if order == null or order.status != BattleOrder.PENDING:
		return order
	order = BattleOrder.edit_of(state, id)
	order.close(BattleOrder.INVALID, reason, BattleOrder.Result.new(state.absolute_day(), reason))
	return order


static func end_battle(repo: DataRepository, state: GameState, battle_id: int, reason: Variant) -> void:
	for id: String in state.battle_orders:
		if (state.battle_orders[id] as BattleOrder).is_of(state, battle_id):
			invalidate(repo, state, id, reason)

## The warrant `id` reaches the field: it is carried out, refused or found void. The warrant as it
## then stands, null for none.
static func deliver(repo: DataRepository, state: GameState, id: String) -> BattleOrder:
	var order: BattleOrder = state.battle_orders.get(id)
	if order == null or order.status != BattleOrder.PENDING:
		return order
	var request := order.request
	var why := refusal(repo, state, request)
	var live := BattleSystem.battle_by_id(state, request.battle_id)
	for code: String in order.targets:
		if live == null or not code in live.side(request.side).units:
			why = Msg.make("order.refused.warrant_named_army_left")
	if not Msg.is_ok(why):
		return invalidate(repo, state, id, why)
	var battle := BattleSystem.edit_by_id(state, request.battle_id)
	var side := request.side
	var action := request.kind
	var rule := repo.battle_orders[action]
	var result := BattleOrder.Result.new(state.absolute_day())
	if action == "surrender":
		var capture := surrender(repo, state, battle, side, id)
		if not capture.is_ok():
			return invalidate(repo, state, id, capture.error)
		battle = BattleSystem.edit_by_id(state, request.battle_id)   # the commit may have moved the record
		result.capture_handoff = capture.handoff
		if not capture.handoff.accepted:
			order = BattleOrder.edit_of(state, id)
			order.close(BattleOrder.REFUSED, Msg.make("army.warrant.surrender_refused"), result)
			return order
		var men := Effect.OfMen.new()
		men.reason = capture.handoff.reason
		men.units = StateRecord.save_list(capture.handoff.units)
		men.personnel = StateRecord.save_list(capture.handoff.personnel)
		result.effects.append(men)
	if action == "inspire":
		var heads := 0
		for code: String in order.targets:
			heads += mini(MilitaryRoster.living(state, code), int(order.target_counts[code]))
		var price := mini(reward_gold(repo, heads), order.reserved_gold)
		if int(state.metrics["treasury"]) < price:
			return invalidate(repo, state, id, Msg.make("army.warrant.reward_gone"))
		Purses.move(state, "treasury", -price, Msg.make("army.warrant.reward_paid"), true)
		result.effects.append(Change.OfMetric.new("treasury", -price, Msg.make("army.warrant.reward_paid"), true))
		var bonus := rule.morale_gain
		if KingSystem.present(repo, state, battle.id):
			bonus += rule.king_morale_bonus
		for code: String in order.targets:
			var entry := Regiment.edit_of(state, code)
			if entry == null:
				entry = Units.record_or_start(repo, state, code)   # not stored: nothing to keep
			var before := entry.morale
			entry.morale = clampi(before + bonus, 0, 100)
			var cheered := Change.OfMetric.new("morale", entry.morale - before, Msg.make("army.warrant.reward_received"), true)
			cheered.regiment = code
			result.effects.append(cheered)
		battle.side(side).inspire_cooldown = state.absolute_day() + rule.cooldown_days
		battle.side(side).inspire_until = state.absolute_day() + rule.inspire_duration_days
	else:
		if action in ["hold", "attack"]:
			for code: String in battle.side(side).units:
				if not battle.flight.broken.has(code):   # no order turns back a unit that broke
					BattleRetreat.stop_withdrawal(state, code)
		if action == "attack":
			for code: String in battle.side(side).units:
				battle.ground.reserves.erase(code)
		battle.side(side).order = Battle.Order.new(action,
			Msg.make("army.warrant.orders", {"action": word(repo, action)}), id, state.absolute_day())
	order = BattleOrder.edit_of(state, id)
	order.close(BattleOrder.DELIVERED, Msg.make("army.warrant.executed", {"action": word(repo, action)}), result)
	return order


static func _equipment(repo: DataRepository, reg: Unit) -> Dictionary:
	var equipment := {}
	for arm: String in repo.arms:
		equipment[arm] = reg.men(arm)
	return equipment

static func surrender(repo: DataRepository, state: GameState, battle: Battle, side: String, id: String) -> Surrendered:
	var enemy := "def" if side == "att" else "att"
	for receiver: String in battle.side(enemy).units:
		if LawSystem.received(repo, state, "quarter", receiver).value == "give":
			continue
		for unit: String in battle.side(side).units:
			if not BattleRules.binds(battle, "surrender", "accept", state.absolute_day(), [receiver], unit):
				return Surrendered.new(BattleOrder.Handoff.new())
	var moves: Array[MenMove.OfCohort] = []
	var given_up: Array[BattleOrder.Yielded] = []
	var captors: Array = battle.side(enemy).units.filter(func(code: String) -> bool:
		return MilitaryRoster.fit(state, code) > 0 and not Units.record_or_start(repo, state, code).tie.captured)
	captors.sort_custom(func(a: String, b: String) -> bool:
		var origin := Units.at_m(repo, state, String(battle.side(side).units[0]))
		var da := origin.distance_squared_to(Units.at_m(repo, state, a))
		var db := origin.distance_squared_to(Units.at_m(repo, state, b))
		return a < b if da == db else da < db)
	if captors.is_empty():
		return Surrendered.refused(Msg.make("army.warrant.surrender_no_captor"))
	var captor := String(captors[0])
	var commander := UnitRoster.commander_of(state, captor)
	var codes: Array = battle.side(side).codes()
	for code: String in codes:
		var fielded: Array = UnitRoster.cohort_ids_of(state, code).filter(func(id: String) -> bool:
			return (state.military_cohorts[id] as MilitaryCohort).stage == "active")   # recruits still muster in their town
		for cohort_id: String in fielded:
			var cohort: MilitaryCohort = state.military_cohorts[cohort_id]
			var person := cohort.person_id
			var character: Character = state.characters.get(person) as Character
			if person == "you" or (character != null and character.category == "player"):
				return Surrendered.refused(Msg.make("army.warrant.surrender_king"))
			for from: String in ["fit", "wounded"]:
				var count := cohort.count_of(from)
				if count > 0:
					moves.append(MenMove.OfCohort.new(cohort_id, from, "captured_current", count))
		var reg := Units.row(repo, code, state)
		given_up.append(BattleOrder.Yielded.new(code, _equipment(repo, reg), fielded,
			UnitRoster.commander_of(state, code), StateRecord.save_list(reg.source_parts)))
	if moves.is_empty():
		return Surrendered.refused(Msg.make("army.warrant.surrender_nobody"))
	var reason := Msg.make("army.personnel.surrender_captured")
	# Surrender and custody of previously held people commit together.
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var candidate_battle := BattleSystem.edit_by_id(candidate, battle.id)
	for entry_side: String in BattleSystem.SIDES:
		for member: String in battle.side(entry_side).units:
			BattleReport.enroll(candidate, candidate_battle, member, entry_side)
	var moved := PrisonerSystem.capture(repo, candidate, PrisonerSystem.Capture.new("battle_surrender:" + id,
		battle.id, {captor: 1}, moves, reason))
	if not moved.is_ok():
		return Surrendered.refused(moved.error)
	var controllers: Array[String] = [captor]
	for code: String in codes:
		var custody := PrisonerSystem.holder_defeated(repo, candidate, code, controllers, "surrender_custody:" + id + ":" + code)
		if not custody.is_ok():
			return Surrendered.refused(custody.error)
	var king_departure: BattleOrder.Departure = null
	if KingSystem.present(repo, candidate, battle.id) and side == BattleRules.side_of(battle, String(codes[0])) \
			and ArmySystem.realm_of(repo, String(codes[0]), state) == repo.resolve_realm("player_realm"):
		var left := KingSystem.safe_departure(repo, candidate, battle.id)
		king_departure = BattleOrder.Departure.new(left.error)
	# Of what the work wrote on the battle only the book's personnel entries and family losses
	# are taken, below. The capture moves the opinion of the captives' houses (FamilyLosses).
	candidate.battles.assign(state.battles)
	tx.commit(["military_cohorts", "military_rosters", "military_events", "prisoner_batches",
		"prisoner_events", "king_state", "characters"])
	battle = BattleSystem.edit_by_id(state, battle.id)   # the commit may have moved the record
	var taken: Array[MenMove.OfCohort] = moves.filter(func(move: MenMove.OfCohort) -> bool: return not StoryPeople.moves_needed(repo, state, move))
	battle.book.personnel_entries.clear()
	for cohort_id: String in candidate_battle.book.personnel_entries:
		battle.book.personnel_entries[cohort_id] = candidate_battle.book.personnel_entries[cohort_id].clone() as BattleRecord.PersonnelEntry
	battle.book.family_loss_ids.assign(candidate_battle.book.family_loss_ids)
	battle.book.family_changes.clear()
	for grief: BattleRecord.Grief in candidate_battle.book.family_changes:
		battle.book.family_changes.append(grief.clone() as BattleRecord.Grief)
	for code: String in codes:
		var kept := __kept_row(repo, state, code)
		if kept != null:
			kept.tie.captured = true
		BattleReport.leave(state, battle, code)
		battle.side(side).units.erase(code)
	var handoff := BattleOrder.Handoff.new()
	handoff.accepted = true
	handoff.battle_id = battle.id
	handoff.captor_side = enemy
	handoff.captor_unit = captor
	handoff.captor_commander = commander
	handoff.units = given_up
	handoff.personnel = taken
	handoff.batch_ids = moved.batch_ids
	handoff.king_departure = king_departure
	handoff.reason = reason
	return Surrendered.new(handoff)


## The stored row of `code`, put in its table first when a crown unit has none yet, so that what is
## written into it is kept; null for a unit that is neither the crown's nor a foe's.
static func __kept_row(repo: DataRepository, state: GameState, code: String) -> Regiment:
	if Units.record(state, code) == null:
		var start := Units.record_or_start(repo, state, code)
		if start == null:
			return null
		state.regiments[code] = start
	return Regiment.edit_of(state, code)
