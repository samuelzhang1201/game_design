class_name BattleReport
extends RefCounted

## First entry owns the baseline even if a reinforcement leaves and rejoins.
static func enroll(state: GameState, battle: Battle, code: String, side: String) -> void:
	for id: String in UnitRoster.cohort_ids_of(state, code):
		if battle.book.personnel_entries.has(id):
			var previous := battle.book.personnel_entries[id]
			if not previous.exit_counts.is_empty():
				var outside := previous.outside_delta
				for status: String in ["dead", "captured_current", "released"]:
					outside[status] = int(previous.exit_counts[status]) - state.military_cohorts[id].count_of(status)
				# Off-field losses stay survivors of their earlier visit; healing can change live status.
				previous.away_survivors = maxi(0, int(previous.exit_counts.fit) + int(previous.exit_counts.wounded)
					- state.military_cohorts[id].fit - state.military_cohorts[id].wounded)
				previous.unset("exit_counts")
			continue
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage != "active":
			continue
		var entry := BattleRecord.PersonnelEntry.new()
		entry.unit_code = code
		entry.side = side
		for status: String in MilitaryRoster.PERSONNEL_STATES:
			entry.counts[status] = cohort.count_of(status)
		entry.identity = cohort.identity
		entry.person_id = cohort.person_id
		battle.book.personnel_entries[id] = entry
	if not battle.book.unit_entries.has(code):
		var who := identity(state, code)
		var unit := BattleRecord.UnitEntry.new()
		unit.code = code
		unit.side = side
		unit.label = who.label
		unit.realm = who.realm
		unit.commander_id = UnitRoster.commander_of(state, code)
		unit.supplies = __supplies(state, code)
		unit.day = state.absolute_day()
		battle.book.unit_entries[code] = unit
	else:
		battle.book.unit_entries[code].unset("exit_supplies")

## What `code` carries; 0 for a unit with no record.
static func __supplies(state: GameState, code: String) -> int:
	var r := Regiment.of(state, code)
	return r.supplies if r != null else 0

## Freeze a departing cohort so later fighting elsewhere cannot rewrite this battle.
static func leave(state: GameState, battle: Battle, code: String) -> void:
	if battle.book.unit_entries.has(code) and battle.book.unit_entries[code].exit_supplies == null:
		battle.book.unit_entries[code].exit_supplies = __supplies(state, code)
	for id: String in battle.book.personnel_entries:
		var entry := battle.book.personnel_entries[id]
		if entry.unit_code == code and entry.exit_counts.is_empty():
			entry.exit_counts = _counts(state, id, entry)

static func _counts(state: GameState, id: String, entry: BattleRecord.PersonnelEntry) -> Dictionary:
	if not entry.exit_counts.is_empty():
		return entry.exit_counts
	var counts := {}
	for status: String in MilitaryRoster.PERSONNEL_STATES:
		counts[status] = state.military_cohorts[id].count_of(status) + int(entry.outside_delta.get(status, 0))
	counts["fit"] += entry.away_survivors
	return counts

static func tally(state: GameState, battle: Battle, identity := "") -> BattleRecord.Tally:
	var out := BattleRecord.Tally.new()
	var ids: Array = battle.book.personnel_entries.keys()
	ids.sort()
	for id: String in ids:
		var entry := battle.book.personnel_entries[id]
		if identity != "" and entry.identity != identity:
			continue
		var baseline: Dictionary = entry.counts
		var cohort := _counts(state, id, entry)
		var counts := out.side(entry.side)
		counts.participants += int(baseline.fit) + int(baseline.wounded)
		counts.fit += int(cohort.fit)
		counts.wounded += int(cohort.wounded)
		counts.dead += int(cohort.dead) - int(baseline.dead)
		var captured_here := 0
		var released_captives := 0
		for batch: PrisonerBatch in state.prisoner_batches.values():
			if batch.source_cohort == id and BattleSystem.canonical(state, batch.battle_id) == battle.id:
				captured_here += batch.initial_count
				released_captives += batch.released_count
		counts.captured += captured_here
		counts.released += maxi(0, int(cohort.released) - int(baseline.released) - released_captives)
	return out

## Who a unit on the roster is, {label, realm}, for what outlives it there.
static func identity(state: GameState, code: String) -> Dictionary:
	var row: Unit = state.army_roster.get(code)
	if row == null:
		return {"label": code, "realm": ""}
	return {"label": row.label, "realm": row.kingdom_code}

## A save from before a battle's entries said who its units are: told from the roster.
static func ensure(state: GameState) -> void:
	for battle: Battle in BattleSystem.edit_all(state):
		for code: String in battle.book.unit_entries:
			var entry := battle.book.unit_entries[code]
			var who := identity(state, code)
			if not entry.holds("label"):
				entry.label = who.label
			if not entry.holds("realm"):
				entry.realm = who.realm

## Who a unit of a battle is, {label, realm}: its roster row, else as it stood when
## it entered the battle. A militia is off the roster the day its siege ends, before
## that day's letters are written.
static func fighter(repo: DataRepository, state: GameState, battle_id: int, code: String) -> Dictionary:
	var row := Units.row(repo, code, state) if repo != null else null
	if row != null:
		return {"label": row.label, "realm": row.kingdom_code}
	var id := BattleSystem.canonical(state, battle_id)
	var fighting := BattleSystem.battle_by_id(state, id)
	var entry: BattleRecord.UnitEntry = fighting.book.unit_entries.get(code) if fighting != null else null
	if entry == null and state.battle_records.has(str(id)):
		for unit in state.battle_records[str(id)].participants:
			if unit.code == code:
				entry = unit
	if entry == null:
		return {"label": code, "realm": ""}
	return {"label": entry.label if entry.holds("label") else code, "realm": entry.realm}

## Private kernel truth. Delivery/presentation never reads this storage directly. Null for no such
## battle.
static func snapshot(repo: DataRepository, state: GameState, battle_id: int) -> BattleRecord:
	var key := str(battle_id)
	if state.battle_records.has(key):
		return state.battle_records[key].clone() as BattleRecord
	var battle := BattleSystem.battle_by_id(state, battle_id)
	if battle == null:
		return null
	var record := BattleRecord.new()
	record.battle_id = battle_id
	record.start_day = battle.start_day
	record.end_day = state.absolute_day()
	record.rounds = battle.rounds
	record.place_x_m = battle.at().x
	record.place_y_m = battle.at().y
	record.town = battle.town
	record.personnel = tally(state, battle)
	record.identities = {"commoner": tally(state, battle, "commoner"), "noble": tally(state, battle, "noble")}
	for id: String in battle.book.personnel_entries:
		record.entries[id] = battle.book.personnel_entries[id].clone() as BattleRecord.PersonnelEntry
	for arrival in battle.happenings.reinforcement_evidence:
		record.reinforcements.append(arrival.clone() as Battle.Arrival)
	record.custody = custody_batches(repo, state, battle_id)
	record.keep("custody")
	for batch: PrisonerBatch in state.prisoner_batches.values():
		if BattleSystem.canonical(state, batch.battle_id) == battle_id:
			var captured := BattleRecord.Captive.new()
			captured.read(batch.to_dict())
			captured.holder_label = Units.label_of(repo, batch.holder_code, state, batch.holder_code) if repo != null else batch.holder_code
			for person in batch.named_ids:
				var named := BattleRecord.Named.new()
				named.id = person
				named.name = Msg.person(person)
				captured.named.append(named)
			record.prisoners.append(captured)
	record.place = BattleSystem.place_label(repo, state, record.town, battle.at()) if repo != null else Msg.make("battle.report.the_field")
	record.duration_days = maxi(1, record.end_day - record.start_day + 1)
	for unit: BattleRecord.UnitEntry in battle.book.unit_entries.values():
		var participant := BattleRecord.Participant.new()
		participant.read(unit.to_dict())
		var who := fighter(repo, state, battle_id, unit.code)
		participant.label = who.label
		participant.realm = who.realm
		participant.fled = __fled(state, battle, unit.code)
		participant.commander = Msg.person(unit.commander_id) if state.characters.has(unit.commander_id) else Msg.make("battle.report.field_officers")
		if BattleTacticUse.of(battle, unit.code) != "":
			participant.tactic = BattleTacticUse.of(battle, unit.code)
		record.participants.append(participant)
	record.participants.sort_custom(func(a: BattleRecord.Participant, b: BattleRecord.Participant) -> bool:
		return a.code < b.code if a.side == b.side else a.side < b.side)
	for side: String in BattleSystem.SIDES:
		if battle.side(side).formation != null:
			record.formations[side] = battle.side(side).formation.clone() as Battle.Formation
	record.hint = battle.conduct.hint.clone() as Battle.Hint if battle.conduct.hint != null else null
	for unit in record.participants:
		var stores := BattleRecord.Stores.new()
		stores.unit_code = unit.code
		stores.before = unit.supplies
		stores.after = int(unit.exit_supplies) if unit.exit_supplies != null else __supplies(state, unit.code)
		record.supplies.append(stores)
	for id: String in state.battle_orders:
		var order: BattleOrder = state.battle_orders[id]
		if not order.is_of(state, battle_id):
			continue
		record.orders.append(order.clone() as BattleOrder)
		var handoff := order.result.capture_handoff
		if handoff != null:
			for unit in handoff.units:
				var gear := BattleRecord.Gear.new()
				gear.unit_code = unit.unit_code
				gear.equipment = unit.equipment.duplicate(true)
				gear.reason = handoff.reason
				record.equipment.append(gear)
	record.events = battle.book.report_events.duplicate(true)
	for event: BattleEvent in state.battle_events.values():
		if event.battle_id == battle_id:
			record.events.append(event.to_dict())
	for change in battle.book.family_changes:
		record.family_changes.append(change.clone() as FamilyLosses.Grief)
	for parley: ParleyTerms in BattleRules.agreements(battle):
		if not parley.agreed.is_empty():
			record.agreements.append(parley.clone() as ParleyTerms)
	if battle.book.report_outcome != null:
		record.outcome = battle.book.report_outcome.clone() as BattleRecord.Outcome
	state.battle_records[key] = record
	return record.clone() as BattleRecord

## The fit men of unit `code` who fled, 0 when it did not break. They live to fight again, so they are
## among the side's `fit` too.
static func __fled(state: GameState, battle: Battle, code: String) -> int:
	var out := 0
	if battle.flight.broken.has(code):
		for id: String in battle.book.personnel_entries:
			if battle.book.personnel_entries[id].unit_code == code:
				out += int(_counts(state, id, battle.book.personnel_entries[id]).fit)
	return out

## Captives as a battle's record tells of them: with the realms that held them until its fighting
## took them away.
class Custody:
	extends PrisonerBatch

	var previous_holder_realms: Array[String] = []


	func _always() -> Array[String]:
		return super() + (["previous_holder_realms"] as Array[String])


## The captives taken in the battle, and those who changed hands in it: a later defeat changes who
## holds them, not the battle they were taken in.
static func custody_batches(repo: DataRepository, state: GameState, battle_id: int) -> Array[Custody]:
	var changed: Dictionary[String, Array] = {}   # batch -> the realms that lost it
	for event_id: String in state.prisoner_events:
		if not event_id.begins_with("battle_holder:%d:" % battle_id): continue
		var event := state.prisoner_events[event_id]
		var realm := ArmySystem.realm_of(repo, event.handover.holder, state) if repo != null else ""
		for id in event.batch_ids:
			if not changed.has(id): changed[id] = []
			if not realm in changed[id]: changed[id].append(realm)
	var out: Array[Custody] = []
	var ids := state.prisoner_batches.keys()
	ids.sort()
	for id: String in ids:
		var batch := state.prisoner_batches[id]
		if BattleSystem.canonical(state, batch.battle_id) != battle_id and not changed.has(id):
			continue
		var custody := Custody.new()
		custody.read(batch.to_dict())
		custody.previous_holder_realms.assign(changed.get(id, []))
		out.append(custody)
	return out

## The daily journal is saved with the active battle; terminal truth freezes once.
static func note(battle: Battle, events: Array) -> void:
	if battle.book.report_events.is_empty(): battle.book.report_events = []
	for event: Dictionary in events:
		if int(event.get("battle_id", -1)) == battle.id and not event in battle.book.report_events:
			battle.book.report_events.append(event.duplicate(true))

## Only this filtered copy may leave kernel truth in a report courier; null for a realm that did not
## fight. `king_there`: `realm`'s king saw the field himself.
static func for_realm(repo: DataRepository, record: BattleRecord, realm: String, king_there := false) -> KingReport.Told:
	var out := KingReport.Told.new()
	var side := ""
	var own_codes: Array[String] = []
	for unit in record.participants:
		if unit.realm == realm:
			side = unit.side
			own_codes.append(unit.code)
			out.participants.append(unit.clone() as BattleRecord.Participant)
	if side == "":
		return null
	var other := "def" if side == "att" else "att"
	out.battle_id = record.battle_id
	out.start_day = record.start_day
	out.end_day = record.end_day
	out.duration_days = record.duration_days
	out.rounds = record.rounds
	out.place = record.place.duplicate(true) if record.place is Dictionary else record.place
	__tell_outcome(repo, record.outcome, side, other, out.outcome)
	out.personnel.own.read(record.personnel.side(side).to_dict())
	out.personnel.enemy.read(KnownStrength.of_record(repo, record, other))
	if out.participants[0].fled != null:
		out.personnel.own.fled = out.participants.reduce(func(men: int, unit: BattleRecord.Participant) -> int: return men + int(unit.fled), 0)
	for identity: String in record.identities:
		out.identities[identity] = record.identities[identity].side(side).clone() as BattleRecord.Count
	if record.formations.has(side):
		out.formations[side] = record.formations[side].clone() as Battle.Formation
	for arrival in record.reinforcements:
		if arrival.side == side:
			out.reinforcements.append(arrival.clone() as Battle.Arrival)
	for order in record.orders:
		if order.request.side == side:
			out.orders.append(order.clone() as BattleOrder)
	for row: Dictionary in record.events:
		if row.has("event_id") and row.get("side", "") == side:
			out.events.append(__choice(repo, row))
	__tactics_seen(record, side, other, king_there, out)
	for captive in record.prisoners:
		if captive.holder_code in own_codes or captive.origin_realm == realm:
			out.prisoners.append(captive.clone() as BattleRecord.Captive)
	for gear in record.equipment:
		# Accepted surrendered equipment is seen by its recipients, including captured enemy kit.
		if gear.unit_code in own_codes or not out.prisoners.is_empty():
			out.equipment.append(gear.clone() as BattleRecord.Gear)
	for stores in record.supplies:
		if stores.unit_code in own_codes:
			out.supplies.append(stores.clone() as BattleRecord.Stores)
	for change in record.family_changes:
		out.family_changes.append(change.clone() as FamilyLosses.Grief)
	return out


## How it ended, in the words of the realm on `side`.
static func __tell_outcome(repo: DataRepository, ended: BattleRecord.Outcome, side: String, other: String,
		out: KingReport.Outcome) -> void:
	if ended != null:
		out.read(ended.to_dict())
		var words: Variant = end_words(out.why)
		if words != null:
			out.reason = words
	out.winner_label = Msg.make("battle.report.our_side") if out.winner == side else Msg.make("battle.report.their_side") \
		if out.winner == other else Msg.make("battle.report.neither_side")
	out.town_label = repo.burg_label(out.town)


static func __choice(repo: DataRepository, row: Dictionary) -> KingReport.Choice:
	var out := KingReport.Choice.new()
	out.event_id = String(row.event_id)
	out.title = StorySource.title_of(repo, out.event_id, Msg.make("battle.report.event"))
	out.day = int(row.get("day", 0))
	out.selected = String(row.get("selected", ""))
	out.choice = _choice_label(repo, row)
	var receipt: Dictionary = row.get("receipt", {})
	if not receipt.is_empty():
		out.receipt = BattleEvent.Receipt.new()
		out.receipt.read(receipt)
	return out


## What `side` saw of the foe's tactics, nothing when no round was fought: each once, and the
## commander's word beside the truth. A king on the field saw every unit; without him, only those
## his men met (KnownStrength.met_in_record) are told of.
static func __tactics_seen(record: BattleRecord, side: String, other: String, king_there: bool,
		out: KingReport.Told) -> void:
	if record.rounds == 0:
		return
	var met := KnownStrength.met_in_record(record, other)
	var used := {}
	var names := {}
	for unit in record.participants:
		if unit.side == other:
			if unit.tactic != "" and (king_there or met.has(unit.code)):
				used[unit.code] = unit.tactic
		else:
			names[unit.commander_id] = unit.commander
	if used.is_empty():
		return
	var seen := {}
	for code: String in used:
		seen[used[code]] = true
	out.foe_tactics.assign(seen.keys())
	var hint := record.hint
	if hint != null and used.has(hint.unit):
		out.hint = KingReport.Hint.new()
		out.hint.name = names.get(hint.by, Msg.make("battle.report.field_officers"))
		out.hint.tactic = hint.tactic
		out.hint.did = String(used[hint.unit])


## The label of the choice a battle event was answered with, "" for one not answered.
static func _choice_label(repo: DataRepository, event: Dictionary) -> Variant:
	for row: Dictionary in repo.battle_event_choices:
		if row["event_id"] == event["event_id"] and row["choice_id"] == event.get("selected", ""):
			return DataRepository.authored(row, "label")
	return ""


## How a battle ended, in words (BattleSystem.ENDS); null for a code with none.
static func end_words(why: String) -> Variant:
	return Msg.make(String(BattleSystem.ENDS[why])) if BattleSystem.ENDS.has(why) else null
