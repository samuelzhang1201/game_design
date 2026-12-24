class_name BattleReport
extends RefCounted

## First entry owns the baseline even if a reinforcement leaves and rejoins.
static func enroll(state: GameState, battle: Dictionary, code: String, side: String) -> void:
	if not battle.has("personnel_entries"):
		battle["personnel_entries"] = {}
	for id: String in UnitRoster.cohort_ids_of(state, code):
		if battle.personnel_entries.has(id):
			var previous: Dictionary = battle.personnel_entries[id]
			if previous.has("exit_counts"):
				var outside: Dictionary = previous.get("outside_delta", {})
				for status: String in ["dead", "captured_current", "released"]:
					outside[status] = int(previous.exit_counts[status]) - state.military_cohorts[id].count_of(status)
				previous["outside_delta"] = outside
				# Off-field losses stay survivors of their earlier visit; healing can change live status.
				previous["away_survivors"] = maxi(0, int(previous.exit_counts.fit) + int(previous.exit_counts.wounded)
					- state.military_cohorts[id].fit - state.military_cohorts[id].wounded)
				previous.erase("exit_counts")
			continue
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if cohort.stage != "active":
			continue
		var counts := {}
		for status: String in MilitaryRoster.PERSONNEL_STATES:
			counts[status] = cohort.count_of(status)
		battle.personnel_entries[id] = {"unit_code": code, "side": side, "counts": counts,
			"identity": cohort.identity, "person_id": cohort.person_id}
	if not battle.has("unit_entries"):
		battle["unit_entries"] = {}
	if not battle.unit_entries.has(code):
		var who := identity(state, code)
		battle.unit_entries[code] = {"code": code, "side": side, "label": who.label, "realm": who.realm,
			"commander_id": UnitRoster.commander_of(state, code),
			"supplies": __supplies(state, code),
			"day": state.absolute_day()}
	else:
		battle.unit_entries[code].erase("exit_supplies")

## What `code` carries; 0 for a unit with no record.
static func __supplies(state: GameState, code: String) -> int:
	var r := Regiment.of(state, code)
	return r.supplies if r != null else 0

## Freeze a departing cohort so later fighting elsewhere cannot rewrite this battle.
static func leave(state: GameState, battle: Dictionary, code: String) -> void:
	if battle.get("unit_entries", {}).has(code) and not battle.unit_entries[code].has("exit_supplies"):
		battle.unit_entries[code]["exit_supplies"] = __supplies(state, code)
	for id: String in battle.get("personnel_entries", {}):
		var entry: Dictionary = battle.personnel_entries[id]
		if entry.unit_code == code and not entry.has("exit_counts"):
			entry["exit_counts"] = _counts(state, id, entry)

static func _counts(state: GameState, id: String, entry: Dictionary) -> Dictionary:
	if entry.has("exit_counts"):
		return entry.exit_counts
	var counts := {}
	for status: String in MilitaryRoster.PERSONNEL_STATES:
		counts[status] = state.military_cohorts[id].count_of(status) + int(entry.get("outside_delta", {}).get(status, 0))
	counts["fit"] += int(entry.get("away_survivors", 0))
	return counts

static func tally(state: GameState, battle: Dictionary, identity := "") -> Dictionary:
	var out := {}
	for side: String in BattleSystem.SIDES:
		out[side] = {"participants": 0, "fit": 0, "wounded": 0, "dead": 0, "captured": 0, "released": 0}
	var ids: Array = battle.get("personnel_entries", {}).keys()
	ids.sort()
	for id: String in ids:
		var entry: Dictionary = battle.personnel_entries[id]
		if identity != "" and entry.identity != identity:
			continue
		var baseline: Dictionary = entry.counts
		var cohort := _counts(state, id, entry)
		var counts: Dictionary = out[entry.side]
		counts.participants += int(baseline.fit) + int(baseline.wounded)
		counts.fit += int(cohort.fit)
		counts.wounded += int(cohort.wounded)
		counts.dead += int(cohort.dead) - int(baseline.dead)
		var captured_here := 0
		var released_captives := 0
		for batch: PrisonerBatch in state.prisoner_batches.values():
			if batch.source_cohort == id and BattleSystem.canonical(state, batch.battle_id) == int(battle["id"]):
				captured_here += batch.initial_count
				released_captives += batch.released_count
		counts.captured += captured_here
		counts.released += maxi(0, int(cohort.released) - int(baseline.released) - released_captives)
	return out

## Who a unit on the roster is, {label, realm}, for what outlives it there.
static func identity(state: GameState, code: String) -> Dictionary:
	var row: Dictionary = state.army_roster.get(code, {})
	return {"label": String(row.get("label", code)), "realm": String(row.get("kingdom_code", ""))}

## A save from before a battle's entries said who its units are: told from the roster.
static func ensure(state: GameState) -> void:
	for battle: Dictionary in BattleSystem.edit_all(state):
		for code: String in battle.get("unit_entries", {}):
			battle.unit_entries[code].merge(identity(state, code))

## Who a unit of a battle is, {label, realm}: its roster row, else as it stood when
## it entered the battle. A militia is off the roster the day its siege ends, before
## that day's letters are written.
static func fighter(repo: DataRepository, state: GameState, battle_id: int, code: String) -> Dictionary:
	var row := Units.row(repo, code, state) if repo != null else {}
	if not row.is_empty():
		return {"label": String(row.get("label", code)), "realm": String(row.get("kingdom_code", ""))}
	var id := BattleSystem.canonical(state, battle_id)
	var entry: Dictionary = BattleSystem.battle_by_id(state, id).get("unit_entries", {}).get(code, {})
	if entry.is_empty():
		for unit: Dictionary in state.battle_records.get(str(id), {}).get("participants", []):
			if unit.code == code:
				entry = unit
	return {"label": String(entry.get("label", code)), "realm": String(entry.get("realm", ""))}

## Private kernel truth. Delivery/presentation never reads this storage directly.
static func snapshot(repo: DataRepository, state: GameState, battle_id: int) -> Dictionary:
	var key := str(battle_id)
	if state.battle_records.has(key):
		return (state.battle_records[key] as Dictionary).duplicate(true)
	var battle := BattleSystem.battle_by_id(state, battle_id)
	if battle.is_empty():
		return {"error": Msg.diag("battle_report.no_battle", {"battle_id": battle_id})}
	var record := {"battle_id": battle_id, "start_day": int(battle.get("start_day", state.absolute_day())),
		"end_day": state.absolute_day(), "rounds": int(battle.get("rounds", 0)),
		"place_x_m": int(battle.get("place_x_m", 0)), "place_y_m": int(battle.get("place_y_m", 0)),
		"town": String(battle.get("town", "")), "personnel": tally(state, battle),
		"identities": {"commoner": tally(state, battle, "commoner"), "noble": tally(state, battle, "noble")},
		"entries": battle.get("personnel_entries", {}).duplicate(true),
		"reinforcements": battle.get("reinforcement_evidence", []).duplicate(true), "prisoners": [],
		"custody": StateRecord.save_list(custody_batches(repo, state, battle_id))}
	for batch: PrisonerBatch in state.prisoner_batches.values():
		if BattleSystem.canonical(state, batch.battle_id) == battle_id:
			var captured := batch.to_dict()
			captured["holder_label"] = String(Units.row(repo, batch.holder_code, state).get("label", batch.holder_code)) if repo != null else batch.holder_code
			captured["named"] = []
			for person in batch.named_ids:
				var character: Character = state.characters.get(person) as Character
				captured.named.append({"id": person, "name": character.display_name if character != null else person})
			record.prisoners.append(captured)
	record["place"] = BattleSystem.place_label(repo, state, {"town": record.town, "place_x_m": record.place_x_m, "place_y_m": record.place_y_m}) if repo != null else Msg.make("battle.report.the_field")
	record["duration_days"] = maxi(1, int(record.end_day) - int(record.start_day) + 1)
	record["participants"] = []
	for unit: Dictionary in battle.get("unit_entries", {}).values():
		var participant := unit.duplicate(true)
		participant.merge(fighter(repo, state, battle_id, unit.code), true)
		var commander: Character = state.characters.get(unit.commander_id) as Character
		participant["fled"] = __fled(state, battle, String(unit.code))
		participant["commander"] = commander.display_name if commander != null else Msg.make("battle.report.field_officers")
		if BattleTacticUse.of(battle, unit.code) != "":
			participant["tactic"] = BattleTacticUse.of(battle, unit.code)
		record.participants.append(participant)
	record.participants.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.code) < String(b.code) if a.side == b.side else String(a.side) < String(b.side))
	record["formations"] = battle.get("formations", {}).duplicate(true)
	if battle.has("hint"):
		record["hint"] = battle["hint"].duplicate()
	record["orders"] = []
	record["equipment"] = []
	record["supplies"] = []
	for unit: Dictionary in record.participants:
		record.supplies.append({"unit_code": unit.code, "before": unit.supplies,
			"after": int(unit.get("exit_supplies", __supplies(state, String(unit.code))))})
	for id: String in state.battle_orders:
		var order: Dictionary = state.battle_orders[id]
		if BattleSystem.canonical(state, int(order.get("request", {}).get("battle_id", -1))) != battle_id: continue
		record.orders.append(order.duplicate(true))
		var handoff: Dictionary = order.get("result", {}).get("capture_handoff", {})
		if bool(handoff.get("accepted", false)):
			for unit: Dictionary in handoff.get("units", []):
				record.equipment.append({"unit_code": unit.unit_code, "equipment": unit.get("equipment", {}).duplicate(true), "reason": handoff.reason})
	record["events"] = battle.get("report_events", []).duplicate(true)
	for event: Dictionary in state.battle_events.values():
		if int(event.get("battle_id", -1)) == battle_id:
			record.events.append(event.duplicate(true))
	record["family_changes"] = battle.get("family_changes", []).duplicate(true)
	record["outcome"] = battle.get("report_outcome", {}).duplicate(true)
	state.battle_records[key] = record.duplicate(true)
	return record

## The fit men of unit `code` who fled, 0 when it did not break. They live to fight again, so they are
## among the side's `fit` too.
static func __fled(state: GameState, battle: Dictionary, code: String) -> int:
	var out := 0
	if battle.get("broken", {}).has(code):
		for id: String in battle.get("personnel_entries", {}):
			if battle.personnel_entries[id].unit_code == code:
				out += int(_counts(state, id, battle.personnel_entries[id]).fit)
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
static func note(battle: Dictionary, events: Array) -> void:
	if not battle.has("report_events"): battle["report_events"] = []
	for event: Dictionary in events:
		if int(event.get("battle_id", -1)) == int(battle["id"]) and not event in battle.report_events:
			battle.report_events.append(event.duplicate(true))

## Only this filtered copy may leave kernel truth in a report courier. `king_there`: `realm`'s king saw
## the field himself.
static func for_realm(repo: DataRepository, record: Dictionary, realm: String, king_there := false) -> Dictionary:
	var out := {}
	for key: String in ["battle_id", "place", "start_day", "end_day", "duration_days", "rounds", "outcome"]:
		var value: Variant = record.get(key, {}) if key == "outcome" else record.get(key, "")
		out[key] = value.duplicate(true) if value is Dictionary or value is Array else value
	var side := ""
	out["participants"] = []
	var own_codes: Array[String] = []
	for unit: Dictionary in record.get("participants", []):
		if unit.get("realm", "") == realm:
			side = String(unit.side)
			own_codes.append(String(unit.code))
			out.participants.append(unit.duplicate(true))
	if side == "": return {}
	var other := "def" if side == "att" else "att"
	out.outcome.merge(end_words(out.outcome))
	out.outcome["winner_label"] = Msg.make("battle.report.our_side") if String(out.outcome.get("winner", "")) == side else Msg.make("battle.report.their_side") if String(out.outcome.get("winner", "")) == other else Msg.make("battle.report.neither_side")
	out.outcome["town_label"] = String(repo.burgs.get(String(out.outcome.get("town", "")), {}).get("label", ""))
	out["personnel"] = {"own": record.personnel[side].duplicate(true), "enemy": KnownStrength.of_record(repo, record, other)}
	if out.participants[0].has("fled"):
		out.personnel.own["fled"] = out.participants.reduce(func(men: int, unit: Dictionary) -> int: return men + int(unit.fled), 0)
	out["identities"] = {}
	for identity: String in record.get("identities", {}):
		out.identities[identity] = record.identities[identity][side].duplicate(true)
	out["formations"] = {side: record.get("formations", {}).get(side, {}).duplicate(true)}
	out["reinforcements"] = []
	for row: Dictionary in record.get("reinforcements", []):
		if row.get("side", "") == side: out.reinforcements.append(row.duplicate(true))
	out["orders"] = []
	for row: Dictionary in record.get("orders", []):
		if row.get("request", {}).get("side", "") == side: out.orders.append(row.duplicate(true))
	out["events"] = []
	for row: Dictionary in record.get("events", []):
		if row.has("event_id") and row.get("side", "") == side:
			out.events.append({"event_id": row.event_id, "title": StorySource.title_of(repo, String(row.event_id), Msg.make("battle.report.event")), "day": row.get("day", 0), "selected": row.get("selected", ""), "choice": _choice_label(repo, row), "receipt": row.get("receipt", {}).duplicate(true)})
		elif row.get("kind", "") == "end":
			out.events.append({"kind": "end", "why": row.get("why", ""), "winner": row.get("winner", "")}.merged(end_words(row)))
	out.merge(__tactics_seen(record, side, other, king_there))
	out["prisoners"] = []
	for row: Dictionary in record.get("prisoners", []):
		if row.get("holder_code", "") in own_codes or row.get("origin_realm", "") == realm:
			out.prisoners.append(row.duplicate(true))
	out["equipment"] = []
	for row: Dictionary in record.get("equipment", []):
		# Accepted surrendered equipment is seen by its recipients, including captured enemy kit.
		if row.get("unit_code", "") in own_codes or not out.prisoners.is_empty(): out.equipment.append(row.duplicate(true))
	out["supplies"] = []
	for row: Dictionary in record.get("supplies", []):
		if row.get("unit_code", "") in own_codes: out.supplies.append(row.duplicate(true))
	out["family_changes"] = record.get("family_changes", []).duplicate(true)
	return out


## What `side` saw of the foe's tactics, nothing when no round was fought: `foe_tactics`, each once, and
## the commander's word beside the truth, `hint` `{name, tactic, did}`. A king on the field saw every
## unit; without him, only those his men met (KnownStrength.met_in_record) are told of.
static func __tactics_seen(record: Dictionary, side: String, other: String, king_there: bool) -> Dictionary:
	if int(record.get("rounds", 0)) == 0:
		return {}
	var met := KnownStrength.met_in_record(record, other)
	var used := {}
	var names := {}
	for unit: Dictionary in record.get("participants", []):
		if unit.side == other:
			if unit.has("tactic") and (king_there or met.has(unit.code)):
				used[unit.code] = unit.tactic
		else:
			names[unit.get("commander_id", "")] = unit.get("commander", "")
	if used.is_empty():
		return {}
	var seen := {}
	for code: String in used:
		seen[used[code]] = true
	var out := {"foe_tactics": seen.keys()}
	var hint: Dictionary = record.get("hint", {})
	if used.has(hint.get("unit", "")):
		out["hint"] = {"name": names.get(hint["by"], Msg.make("battle.report.field_officers")), "tactic": hint["tactic"], "did": used[hint["unit"]]}
	return out


## The label of the choice a battle event was answered with, "" for one not answered.
static func _choice_label(repo: DataRepository, event: Dictionary) -> Variant:
	for row: Dictionary in repo.battle_event_choices:
		if row["event_id"] == event["event_id"] and row["choice_id"] == event.get("selected", ""):
			return DataRepository.authored(row, "label")
	return ""


## How a battle ended, in words: {reason} (BattleSystem.ENDS), {} for a code with none.
static func end_words(row: Dictionary) -> Dictionary:
	var why := String(row.get("why", ""))
	return {"reason": Msg.make(String(BattleSystem.ENDS[why]))} if BattleSystem.ENDS.has(why) else {}
