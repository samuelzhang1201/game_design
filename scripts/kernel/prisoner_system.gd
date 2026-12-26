class_name PrisonerSystem
extends RefCounted
## Who holds whom. The men stay in the personnel ledger, among their cohort's captives
## (MilitaryRoster.transition); `state.prisoner_batches` says in whose hands they are, and
## `state.prisoner_events` that a capture, a handover or a release has been made (CustodyEvent).

## Men to be taken, and who takes them.
class Capture:
	extends RefCounted

	## Its event's; the same capture asked for again changes nothing.
	var id := ""
	var battle_id := 0
	## unit -> its share among those who take them.
	var receivers: Dictionary[String, int] = {}
	var moves: Array[MenMove.OfCohort] = []
	## person -> the receiver that takes them, for those whose captor is known.
	var named_holders: Dictionary[String, String] = {}
	var reason: Variant = ""


	func _init(p_id: String, p_battle_id: int, p_receivers: Dictionary[String, int], p_moves: Array[MenMove.OfCohort],
			p_reason: Variant, p_named_holders: Dictionary[String, String] = {}) -> void:
		id = p_id
		battle_id = p_battle_id
		receivers = p_receivers
		moves = p_moves
		reason = p_reason
		named_holders = p_named_holders


	## The moves of each cohort's fit and of its wounded as one, in order; empty when one of them
	## does not take men captive.
	func gathered() -> Array[MenMove.OfCohort]:
		var by_source := {}
		for move in moves:
			if move.cohort_id == "" or not move.from in ["fit", "wounded"] or move.to != "captured_current" or move.count <= 0:
				return []
			var key := JSON.stringify([move.cohort_id, move.from])
			var so_far: int = by_source[key].count if by_source.has(key) else 0
			by_source[key] = MenMove.OfCohort.new(move.cohort_id, move.from, move.to, so_far + move.count)
		var keys := by_source.keys()
		keys.sort()
		var out: Array[MenMove.OfCohort] = []
		for key: String in keys:
			out.append(by_source[key])
		return out


	## What its event stands for (CustodyEvent.file).
	func request() -> Dictionary:
		return {"kind": "capture", "capture_id": id, "battle_id": battle_id, "participants": receivers,
			"changes": StateRecord.save_list(gathered()), "named_holders": named_holders, "reason": reason}


	## Why it cannot be asked for; Msg.ok() when it can.
	func refusal() -> Dictionary:
		if id.strip_edges().is_empty() or Msg.is_blank(reason):
			return Msg.diag("prisoner_system.capture_needs_stable_id_reason")
		if receivers.is_empty() or receivers.values().any(func(share: int) -> bool: return share <= 0) or receivers.has(""):
			return Msg.diag("prisoner_system.capture_weights_need_unit_codes")
		if gathered().is_empty():
			return Msg.diag("prisoner_system.capture_needs_whole_fit_wounded")
		return Msg.ok()


## They were taken, or why not.
class Captured:
	extends Answer

	var batch_ids: Array[String] = []
	var men := 0


	static func not_done(why: Variant) -> Captured:
		var captured := Captured.new()
		captured.error = why
		return captured


## The people a unit holds.
class Held:
	extends RefCounted

	var commoners := 0
	var nobles := 0
	## How many of them all are wounded.
	var wounded := 0


	func total() -> int:
		return commoners + nobles


## What became of the prisoners a unit lost.
class GivenUp:
	extends RefCounted

	var count := 0
	## The unit that took them from it, "" when nobody was left to guard them.
	var to := ""


## So many people of one cohort in a capture.
class __Source:
	extends RefCounted

	var realm := ""
	var count := 0
	var wounded := 0


## `count` people shared out among the receivers by their shares, in code order.
static func allocate(receivers: Dictionary[String, int], count: int) -> Dictionary[String, int]:
	var codes := receivers.keys()
	codes.sort()
	var weights: Array = []
	for code: String in codes:
		weights.append(receivers[code])
	var shares := MilitaryRoster.apportion(weights, count)
	var out: Dictionary[String, int] = {}
	for i: int in codes.size():
		out[codes[i]] = int(shares[i])
	return out


static func capture(repo: DataRepository, state: GameState, taking: Capture) -> Captured:
	var wrong := taking.refusal()
	if not Msg.is_ok(wrong):
		return Captured.not_done(wrong)
	var request := taking.request()
	var repeated := CustodyEvent.repeated(state, taking.id, request)
	if repeated != null:
		return __captured(state, taking.id) if repeated.is_ok() else Captured.not_done(repeated.error)
	var codes := taking.receivers.keys()
	codes.sort()
	for code: String in codes:
		if not live_holder(repo, state, code):
			return Captured.not_done(Msg.diag("prisoner_system.receiver_live_land_unit_fit", {"detail": code}))
	var battle := Battle.by_id(state, taking.battle_id)
	# Somebody the story still needs is not taken: they get away, out of the war (StoryPeople).
	var escaped: Array[MenMove.OfCohort] = []
	var taken: Array[MenMove.OfCohort] = []
	for move in taking.gathered():
		if StoryPeople.moves_needed(repo, state, move):
			escaped.append(move)
		else:
			taken.append(move)
	var receiver_side := ""
	if battle != null:
		for code: String in codes:
			var side := "att" if code in battle.att.units else "def" if code in battle.def.units else ""
			if side.is_empty() or (receiver_side != "" and receiver_side != side):
				return Captured.not_done(Msg.diag("prisoner_system.capture_receivers_actually_share_one"))
			receiver_side = side
	var sources: Dictionary[String, __Source] = {}
	var people: Dictionary[String, String] = {}   # person -> cohort
	var total := 0
	for move in taken:
		var cohort: MilitaryCohort = state.military_cohorts.get(move.cohort_id)
		var refusal := __source_refusal(repo, state, taking, move, cohort)
		if not Msg.is_ok(refusal):
			return Captured.not_done(refusal)
		if receiver_side != "" and not cohort.unit_code in battle.side("def" if receiver_side == "att" else "att").units:
			return Captured.not_done(Msg.diag("prisoner_system.capture_sources_belong_opposing_battlefield"))
		if cohort.has_person():
			if people.has(cohort.person_id):
				return Captured.not_done(Msg.diag("prisoner_system.named_captive_cannot_occur_twice"))
			people[cohort.person_id] = cohort.id
		if not sources.has(cohort.id):
			sources[cohort.id] = __Source.new()
			sources[cohort.id].realm = Units.realm_of(repo, cohort.unit_code, state)
		sources[cohort.id].count += move.count
		if move.from == "wounded":
			sources[cohort.id].wounded += move.count
		total += move.count
	var pinned := taking.named_holders.duplicate()
	for move in escaped:
		pinned.erase(state.military_cohorts[move.cohort_id].person_id)
	for person: String in pinned:
		if not people.has(person) or not taking.receivers.has(pinned[person]):
			return Captured.not_done(Msg.diag("prisoner_system.named_custody_identify_captured_person"))
	# Those whose captor is known have their places there before the rest are shared out.
	var room := allocate(taking.receivers, total - pinned.size())
	var takers := pinned.duplicate()   # person -> who takes them
	var names := people.keys()
	names.sort()
	for person: String in names:
		if pinned.has(person):
			continue
		for code: String in codes:
			if room[code] > 0:
				takers[person] = code
				room[code] -= 1
				break
	var batches: Dictionary[String, PrisonerBatch] = {}
	var cohort_ids := sources.keys()
	cohort_ids.sort()
	for cohort_id: String in cohort_ids:
		var cohort: MilitaryCohort = state.military_cohorts[cohort_id]
		var source := sources[cohort_id]
		for code: String in codes:
			var count := 0
			if not cohort.has_person():
				count = mini(source.count, room[code])
				room[code] -= count
			elif takers.get(cohort.person_id) == code:
				count = 1
			if count == 0:
				continue
			var wounded := mini(source.wounded, count)
			var batch := PrisonerBatch.taken(taking.id, cohort, source.realm, code, count, wounded, taking.battle_id, taking.reason)
			batch.ransom_protected = Battle.binds(battle, "noble_ransom", "allow", state.absolute_day(), [code], cohort.unit_code)
			if state.prisoner_batches.has(batch.id):
				return Captured.not_done(Msg.diag("prisoner_system.capture_batch_id_already_exists"))
			batches[batch.id] = batch
			source.count -= count
			source.wounded -= wounded
		if source.count != 0 or source.wounded != 0:
			return Captured.not_done(Msg.diag("prisoner_system.capture_allocation_did_not_conserve"))
	if not taken.is_empty():
		var transition := MilitaryRoster.transition(repo, state, "prisoner_capture:" + taking.id, taken, taking.reason)
		if not transition.is_ok():
			return Captured.not_done(transition.error)
	for move in escaped:
		var person := state.military_cohorts[move.cohort_id].person_id
		var away := MilitaryRoster.transition(repo, state, "prisoner_escape:%s:%s" % [taking.id, person],
			[MenMove.OfCohort.new(move.cohort_id, move.from, "released", 1)],
			Msg.make("army.personnel.got_away", {"character": person}))
		if not away.is_ok():
			return Captured.not_done(away.error)
	# bare battle records carry no place
	var place: Variant = MapManors.field_label(repo, state, battle.town, battle.at()) if battle != null else Msg.make("prisoner.the_field")
	var loss_id := "capture:" + taking.id
	var charged := FamilyLosses.consume(repo, state, loss_id, taken, {"place": place, "order": Msg.make("battle.reason.capture")})
	if charged.is_ok() and battle != null and not battle.book.family_loss_ids.has(loss_id):
		battle = Battle.edit_of(state, taking.battle_id)
		battle.book.family_loss_ids.append(loss_id)
		battle.book.family_changes.append_array(charged.rows)
	state.prisoner_batches.merge(batches)
	CustodyEvent.file(state, taking.id, request, batches.keys())
	return __captured(state, taking.id)


## Why the men of `move` cannot be taken by `taking`; Msg.ok() when they can.
static func __source_refusal(repo: DataRepository, state: GameState, taking: Capture, move: MenMove.OfCohort,
		cohort: MilitaryCohort) -> Dictionary:
	if cohort == null:
		return Msg.diag("prisoner_system.capture_source_inactive_missing_insufficient", {"detail": move.cohort_id})
	if taking.receivers.has(cohort.unit_code):
		return Msg.diag("prisoner_system.capture_receiver_cannot_capture_own")
	if cohort.stage != "active" or Units.realm_of(repo, cohort.unit_code, state).is_empty() \
			or not cohort.identity in ["commoner", "noble"] \
			or not repo.provinces.has(cohort.source_province) \
			or not cohort.source_population_field in WorldField.PEOPLE \
			or cohort.count_of(move.from) < move.count:
		return Msg.diag("prisoner_system.capture_source_inactive_missing_insufficient", {"detail": move.cohort_id})
	if not cohort.id in UnitRoster.cohort_ids_of(state, cohort.unit_code):
		return Msg.diag("prisoner_system.capture_source_outside_military_roster")
	return Msg.ok() if __can_be_captive(state, cohort) else Msg.diag("prisoner_system.king_cannot_captured_named_captives")


## A person can be held who is known to the court and has a place of their own; the king cannot.
static func __can_be_captive(state: GameState, cohort: MilitaryCohort) -> bool:
	if not cohort.has_person():
		return true
	var character: Character = state.characters.get(cohort.person_id)
	return cohort.person_id != "you" and character != null and character.category != "player" \
		and cohort.identity == "noble" and cohort.initial == 1


## What the capture `id` brought in.
static func __captured(state: GameState, id: String) -> Captured:
	var captured := Captured.new()
	captured.batch_ids = state.prisoner_events[id].batch_ids.duplicate()
	for batch_id in captured.batch_ids:
		captured.men += state.prisoner_batches[batch_id].initial_count
	return captured


## `holder` can guard its prisoners no more: those of a realm that controls the field go free, or all
## of them where nobody does, and the first of `controllers` takes over the others. A holder with no
## prisoners has nothing to give up. Without an `event_id` the event is told from what it holds.
static func holder_defeated(repo: DataRepository, state: GameState, holder: String, controllers: Array[String], event_id := "") -> Answer:
	var codes: Array[String] = []
	for code in controllers:
		if not code in codes:
			codes.append(code)
	codes.sort()
	var held: Array[String] = []
	for id: String in state.prisoner_batches:
		if state.prisoner_batches[id].held_by(holder):
			held.append(id)
	held.sort()
	if event_id.is_empty():
		event_id = "prisoner_holder_defeated:" + JSON.stringify([holder, codes, held.map(func(id: String) -> Array:
			return [id, "held", state.prisoner_batches[id].capture_id])])
	var request := {"kind": "holder_defeated", "holder": holder, "controllers": codes}
	var repeated := CustodyEvent.repeated(state, event_id, request)
	if repeated != null:
		return repeated
	if held.is_empty():
		return Answer.new()
	var in_source: Dictionary[String, int] = {}
	for id in held:
		var batch := state.prisoner_batches[id]
		if batch.held() <= 0 or not state.military_cohorts.has(batch.source_cohort):
			return Answer.refused(Msg.diag("prisoner_system.held_prisoner_batch_no_valid"))
		in_source[batch.source_cohort] = in_source.get(batch.source_cohort, 0) + batch.held()
		if in_source[batch.source_cohort] > state.military_cohorts[batch.source_cohort].captured_current:
			return Answer.refused(Msg.diag("prisoner_system.held_prisoner_batches_exceed_captured"))
	for code in codes:
		if code == holder or not live_holder(repo, state, code):
			return Answer.refused(Msg.diag("prisoner_system.battlefield_controller_another_fit_live"))
	var realms := codes.map(func(code: String) -> String: return Units.realm_of(repo, code, state))
	var reason := Msg.make("army.personnel.prisoners_unguarded" if codes.is_empty() else "army.personnel.prisoners_accounted", {"regiment": holder})
	var lost := CustodyEvent.Handover.new()
	lost.holder = holder
	lost.controllers = codes
	var rescued: Array[String] = []
	var moves: Array[MenMove.OfCohort] = []
	for id in held:
		var batch := state.prisoner_batches[id]
		if codes.is_empty() or batch.origin_realm in realms:
			rescued.append(id)
			moves.append(MenMove.OfCohort.new(batch.source_cohort, "captured_current", "released", batch.held()))
			lost.released += batch.held()
		else:
			lost.transferred += batch.held()
	if not moves.is_empty():
		var transition := MilitaryRoster.transition(repo, state, "prisoner_rescue:" + event_id, moves, reason)
		if not transition.is_ok():
			return transition
	for id in held:
		var batch := PrisonerBatch.edit_of(state, id)
		if id in rescued:
			batch.set_free(reason)
		else:
			batch.pass_to(codes[0], reason)
	CustodyEvent.file(state, event_id, request, held, lost)
	return Answer.new()


## All of `selections` go home in one personnel transition, both sides of an exchange together.
static func release(repo: DataRepository, state: GameState, event_id: String, selections: Array[PrisonerBatch.Selection],
		reason: Variant) -> Answer:
	var request := {"kind": "release", "selections": StateRecord.save_list(selections), "reason": reason}
	var repeated := CustodyEvent.repeated(state, event_id, request)
	if repeated != null:
		return repeated
	var moves: Array[MenMove.OfCohort] = []
	var batch_ids: Array[String] = []
	for some in selections:
		var batch: PrisonerBatch = state.prisoner_batches.get(some.batch_id)
		if some.batch_id in batch_ids or batch == null or not batch.has_people(some):
			return Answer.refused(Msg.diag("prisoner_system.release_needs_unique_currently_held"))
		batch_ids.append(some.batch_id)
		moves.append(MenMove.OfCohort.new(batch.source_cohort, "captured_current", "released", some.count))
	var transition := MilitaryRoster.transition(repo, state, event_id, moves, reason)
	if not transition.is_ok():
		return transition
	for some in selections:
		PrisonerBatch.edit_of(state, some.batch_id).send_home(some, reason)
	CustodyEvent.file(state, event_id, request, batch_ids)
	return Answer.new()


## The regiment `code` is about to change over to `realm`: whom it holds of that realm, and whom that realm
## holds of it, go free. What a third side holds of it stays held.
static func make_peace(repo: DataRepository, state: GameState, code: String, realm: String, reason: Variant) -> Answer:
	var out: Array[PrisonerBatch.Selection] = []
	var ids := state.prisoner_batches.keys()
	ids.sort()
	for id: String in ids:
		var batch := state.prisoner_batches[id]
		if not batch.is_held():
			continue
		var source: MilitaryCohort = state.military_cohorts.get(batch.source_cohort)
		if (batch.holder_code == code and batch.origin_realm == realm) \
				or (source != null and source.unit_code == code and Units.realm_of(repo, batch.holder_code, state) == realm):
			var some := PrisonerBatch.Selection.new()
			some.batch_id = id
			some.count = batch.held()
			some.wounded_count = batch.wounded_subset
			some.named_ids = batch.named_ids.duplicate()
			out.append(some)
	if out.is_empty():
		return Answer.new()
	return release(repo, state, "peace:%d:%s" % [state.absolute_day(), code], out, reason)


## Closes the batch of every named captive whose own place on the roster is dead:
## nobody holds him any more ("dead", with no holder). A death off the field asks
## it in the step that kills him (MilitaryRoster.person_died), and a loaded save
## once (Kernel.load_campaign), for one that still holds such a captive. `reason`:
## of the death; null keeps the batch's own.
static func close_dead(state: GameState, reason: Variant = null) -> void:
	for id: String in state.prisoner_batches:
		var batch := state.prisoner_batches[id]
		if not batch.is_held() or batch.named_ids.is_empty():
			continue
		var place: MilitaryCohort = state.military_cohorts.get(batch.source_cohort)
		if place != null and place.dead > 0:
			PrisonerBatch.edit_of(state, id).died(reason)


static func held_counts(state: GameState, holder: String) -> Held:
	var counts := Held.new()
	if state == null:
		return counts
	for batch: PrisonerBatch in state.prisoner_batches.values():
		if batch.held_by(holder):
			counts.commoners += batch.commoners
			counts.nobles += batch.nobles
			counts.wounded += batch.wounded_subset
	return counts


## What became of the prisoners `holder` lost with its last fit man or as it stood down.
static func given_up(state: GameState, holder: String) -> GivenUp:
	var out := GivenUp.new()
	for event: CustodyEvent in state.prisoner_events.values():
		var lost := event.handover
		if lost == null or lost.holder != holder or lost.released + lost.transferred == 0:
			continue
		out.count += lost.released + lost.transferred
		out.to = "" if lost.controllers.is_empty() else lost.controllers[0]
	return out


## Noncombat losses have no battlefield controller to inherit custody.
static func settle_unguarded(repo: DataRepository, state: GameState) -> Answer:
	var holders := {}
	for batch: PrisonerBatch in state.prisoner_batches.values():
		if batch.is_held():
			holders[batch.holder_code] = true
	var codes := holders.keys()
	codes.sort()
	for code: String in codes:
		if MilitaryRoster.fit(state, code) > 0 or Battle.of(state, code) != null:
			continue
		var result := holder_defeated(repo, state, code, [], "unguarded:%d:%s" % [state.absolute_day(), code])
		if not result.is_ok():
			return result
	return Answer.new()


## The unit of `codes` nearest to `holder` (ties in code order), which takes over its prisoners: as
## holder_defeated's `controllers`, [] for none.
static func nearest(repo: DataRepository, state: GameState, holder: String, codes: Array) -> Array[String]:
	var origin := Units.at_m(repo, state, holder)
	var out: Array[String] = []
	var best := 0
	for code: String in codes:
		var far := origin.distance_squared_to(Units.at_m(repo, state, code))
		if out.is_empty() or far < best or (far == best and code < out[0]):
			out = [code]
			best = far
	return out


static func live_holder(repo: DataRepository, state: GameState, code: String) -> bool:
	var unit := Units.row(repo, code, state)
	return unit != null and not unit.is_naval \
		and (state.regiments.has(code) or state.foes.has(code)) and MilitaryRoster.fit(state, code) > 0


# --- Older saves -----------------------------------------------------------------

## An older save's surrender moved the men and put them in nobody's hands. Their batches are made
## from its receipt, where that leaves no doubt; the men are not moved again.
static func migrate_legacy(repo: DataRepository, state: GameState) -> Answer:
	var held: Dictionary[String, int] = {}
	for batch: PrisonerBatch in state.prisoner_batches.values():
		if batch.is_held():
			held[batch.source_cohort] = held.get(batch.source_cohort, 0) + batch.held()
	var missing: Dictionary[String, int] = {}
	for id: String in state.military_cohorts:
		var count := state.military_cohorts[id].captured_current
		var accounted: int = held.get(id, 0)
		if accounted > count:
			return Answer.refused(Msg.diag("prisoner_system.prisoner_batches_exceed_current_captured", {"detail": id}))
		if accounted < count:
			if accounted != 0:
				return Answer.refused(Msg.diag("prisoner_system.legacy_capture_ambiguous_partial_custody", {"detail": id}))
			missing[id] = count
	for id: String in held:
		if not state.military_cohorts.has(id):
			return Answer.refused(Msg.diag("prisoner_system.prisoner_custody_no_source_cohort", {"detail": id}))
	if missing.is_empty():
		return Answer.new()
	var found: Dictionary[String, PrisonerBatch] = {}   # by their cohort
	var orders := state.battle_orders.keys()
	orders.sort()
	for order_id: String in orders:
		var taking := __legacy_capture(state, order_id)
		if taking == null:
			continue
		var holder: String = taking.receivers.keys()[0]
		var sources: Dictionary[String, __Source] = {}
		for move in taking.gathered():
			if not missing.has(move.cohort_id):
				continue
			if not sources.has(move.cohort_id):
				sources[move.cohort_id] = __Source.new()
			sources[move.cohort_id].count += move.count
			if move.from == "wounded":
				sources[move.cohort_id].wounded += move.count
		for id: String in sources:
			if found.has(id) or sources[id].count != missing[id]:
				return Answer.refused(Msg.diag("prisoner_system.legacy_capture_ambiguous_surviving_custody", {"detail": id}))
			if not live_holder(repo, state, holder):
				return Answer.refused(Msg.diag("prisoner_system.legacy_capture_holder_no_longer"))
			var cohort := state.military_cohorts[id]
			var unit := Units.row(repo, cohort.unit_code, state)
			if unit == null or cohort.stage != "active" or not cohort.identity in ["commoner", "noble"] \
					or not __can_be_captive(state, cohort):
				return Answer.refused(Msg.diag("prisoner_system.legacy_capture_invalid_source_provenance"))
			var batch := PrisonerBatch.taken(taking.id, cohort, unit.kingdom_code, holder, sources[id].count,
				sources[id].wounded, taking.battle_id, taking.reason)
			if state.prisoner_batches.has(batch.id):
				return Answer.refused(Msg.diag("prisoner_system.legacy_capture_batch_id_conflicts"))
			found[id] = batch
	for id: String in missing:
		if not found.has(id):
			return Answer.refused(Msg.diag("prisoner_system.current_captured_personnel_no_unambiguous", {"detail": id}))
	for batch: PrisonerBatch in found.values():
		state.prisoner_batches[batch.id] = batch
	return Answer.new()


## The capture that the surrender under `order_id` was; null for an order that was none, or whose own
## account of the men is not its receipt's.
static func __legacy_capture(state: GameState, order_id: String) -> Capture:
	var order: BattleOrder = state.battle_orders[order_id]
	var handoff := order.result.capture_handoff
	var id := "legacy_surrender:" + order_id
	if order.status != BattleOrder.DELIVERED or handoff == null or not handoff.accepted or state.prisoner_events.has(id):
		return null
	var taking := Capture.new(id, handoff.battle_id, {handoff.captor_unit: 1}, handoff.personnel, handoff.reason)
	var receipt: PersonnelReceipt = state.military_events.get("battle_surrender:" + order_id)
	if not Msg.is_ok(taking.refusal()) or receipt == null or receipt.reason != taking.reason:
		return null
	var filed := Capture.new(id, taking.battle_id, taking.receivers, receipt.moves, taking.reason)
	return taking if filed.request() == taking.request() else null
