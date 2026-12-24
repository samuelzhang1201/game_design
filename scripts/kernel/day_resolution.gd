class_name DayResolution
extends RefCounted

## Stable phase names are part of the saved day-transaction protocol.
const PHASES: Array[String] = [
	"WORKS", "MARCH_ORDERS_AND_ROUTE_SETUP", "COURIERS", "AI_AND_SCOUT",
	"SIGHTING_AND_INTEL_REFRESH", "FIXED_TACTICAL_SUBSTEPS", "SIEGES", "RAIDS",
	"CAMPS_AND_SIGHTING", "SUPPLY_AND_CONDUCT", "DAILY_ECONOMY", "REPORTS",
	"MONTH_END_IF_NEEDED", "CALENDAR", "COMPLETE",
]
const DEFAULT_SUBSTEP_COUNT := 10
const LEGACY_SUBSTEP_ORDER := ["MARCH", "RECONCILE", "HOST_ARRIVAL", "CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]
const SUBSTEP_ORDER := ["MARCH", "RECONCILE", "KING", "HOST_ARRIVAL", "CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]
const DAY_BATTLE_ORDER := ["CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]

static func begin(day: int, month_end: bool, absolute_day := -1,
		substep_count := DEFAULT_SUBSTEP_COUNT) -> Dictionary:
	return {
		"day": day,
		"absolute_day": day if absolute_day < 0 else absolute_day,
		"month_end": month_end,
		"phase": PHASES[0],
		"substep_index": 0,
		"phase_cursor": 0,
		"battle_ids": [],
		"battle_index": 0,
		"battle_step": "",
		"substep_battle_ids": [],
		"processed_battle_ids": [],
		"decision_sequence": 0,
		"pending_decision": {},
		"consumed_tokens": [],
		"journal": {
			"works": [], "arrivals": [], "couriers": [], "battles": [], "sieges": [],
			"raids": [], "supply": [], "conduct": [], "reports": [],
		},
		"substep_count": maxi(substep_count, 1),
		"substep_order": SUBSTEP_ORDER.duplicate(),
		"day_battle_order": DAY_BATTLE_ORDER.duplicate(),
		"substep_protocol_version": 4,
		"protocol_version": 4,
	}


## Refuse to resume a transaction whose saved execution protocol this build
## cannot interpret. Never silently run it with today's phase ordering.
static func incompatibility_reason(tx: Dictionary) -> Variant:
	return _protocol_error(tx)

static func _protocol_error(tx: Dictionary) -> Variant:
	if not tx.has("protocol_version"):
		return "" if String(tx.get("phase", "")) in ["prepare", "encounters", "battles", "finish"] else Msg.diag("day_resolution.unsupported_legacy_day_phase")
	for field: String in ["protocol_version", "substep_protocol_version", "substep_count", "phase_cursor", "substep_index", "battle_index"]:
		if not _whole_cursor(tx.get(field, -1)):
			return Msg.diag("day_resolution.saved_day_cursor_not_whole", {"detail": field})
	var version := int(tx.get("protocol_version", -1))
	if not version in [3, 4] or int(tx.get("substep_protocol_version", -1)) != version:
		return Msg.diag("day_resolution.unsupported_day_transaction_protocol_version")
	var order: Array = LEGACY_SUBSTEP_ORDER if version == 3 else SUBSTEP_ORDER
	if tx.get("substep_order", []) != order:
		return Msg.diag("day_resolution.saved_tactical_substep_order_mismatch")
	if tx.get("day_battle_order", []) != DAY_BATTLE_ORDER:
		return Msg.diag("day_resolution.saved_daily_battle_order_mismatch")
	if int(tx.get("substep_count", 0)) < 1:
		return Msg.diag("day_resolution.saved_tactical_substep_count_invalid")
	var cursor := int(tx.get("phase_cursor", -1))
	if cursor < 0 or cursor >= PHASES.size() or String(tx.get("phase", "")) != PHASES[cursor]:
		return Msg.diag("day_resolution.saved_day_phase_cursor_invalid")
	if int(tx.get("substep_index", -1)) < 0 or int(tx["substep_index"]) > int(tx["substep_count"]):
		return Msg.diag("day_resolution.saved_tactical_substep_cursor_invalid")
	return _battle_cursor_error(tx)

static func _whole_cursor(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0 and float(value) == floor(float(value))

static func _battle_cursor_error(tx: Dictionary) -> Variant:
	for field: String in ["battle_ids", "substep_battle_ids", "processed_battle_ids", "over_battle_ids", "acknowledged_encounters"]:
		var listed: Variant = tx.get(field) if field in ["battle_ids", "substep_battle_ids", "processed_battle_ids"] else tx.get(field, [])
		if not listed is Array:
			return Msg.diag("day_resolution.saved_battle_ids_not_array", {"detail": field})
		var seen: Dictionary = {}
		for id: Variant in listed:
			if not _whole_cursor(id) or seen.has(id):
				return Msg.diag("day_resolution.saved_battle_ids_not_unique_whole", {"detail": field})
			seen[id] = true
	if not tx.get("pending_decision", null) is Dictionary or not tx.get("battle_step", null) is String:
		return Msg.diag("day_resolution.saved_battle_decision_step_invalid")
	var step: String = tx["battle_step"]
	var ids: Array = tx["battle_ids"]
	var index := int(tx["battle_index"])
	if not step in ["", "contacted", "fighting"] or index > ids.size():
		return Msg.diag("day_resolution.saved_battle_step_cursor_invalid")
	if step != "fighting" and (index != 0 or not ids.is_empty()):
		return Msg.diag("day_resolution.saved_battle_cursor_no_fighting")
	if step != "" and (tx["phase"] != "FIXED_TACTICAL_SUBSTEPS" or int(tx["substep_index"]) >= int(tx["substep_count"])):
		return Msg.diag("day_resolution.saved_battle_step_outside_substeps")
	if step == "fighting":
		var processed: Array = tx.get("processed_battle_ids", [])
		for i: int in ids.size():
			if (ids[i] in processed) != (i < index):
				return Msg.diag("day_resolution.saved_battle_cursor_disagrees_processed")
	var pending: Dictionary = tx["pending_decision"]
	if not pending.is_empty():
		if step == "" or not _whole_cursor(pending.get("battle_id", -1)):
			return Msg.diag("day_resolution.saved_decision_no_active_battle")
		if step == "fighting" and (index >= ids.size() or pending["battle_id"] != ids[index]):
			return Msg.diag("day_resolution.saved_decision_disagrees_current_battle")
		if step == "contacted" and not pending["battle_id"] in tx.get("substep_battle_ids", []):
			return Msg.diag("day_resolution.saved_contact_decision_no_encounter")
	return ""

## Accept a current legal decision once. Stale and duplicate acknowledgements
## are observable outcomes and never change the saved transaction.
static func acknowledge(tx: Dictionary, token: String, choice: String) -> DecisionReply:
	var consumed: Array = tx.get("consumed_tokens", [])
	if token in consumed:
		return DecisionReply.new(DecisionReply.DUPLICATE)
	var pending: Dictionary = tx.get("pending_decision", {})
	if pending.is_empty() or String(pending.get("token", "")) != token:
		return DecisionReply.new(DecisionReply.STALE)
	if not choice in (pending.get("choices", []) as Array):
		return DecisionReply.new(DecisionReply.INVALID)
	pending["selected"] = choice
	consumed.append(token)
	tx["consumed_tokens"] = consumed
	if String(pending.get("kind", "")) == "encounter":
		var acknowledged: Array = tx.get("acknowledged_encounters", [])
		var battle_id := int(pending.get("battle_id", 0))
		if not battle_id in acknowledged:
			acknowledged.append(battle_id)
		tx["acknowledged_encounters"] = acknowledged
	tx["pending_decision"] = {}
	var reply := DecisionReply.new()
	reply.kind = String(pending.get("kind", ""))
	return reply

static func block_on_encounter(tx: Dictionary, battle_id: int) -> Dictionary:
	var sequence := int(tx.get("decision_sequence", 0)) + 1
	tx["decision_sequence"] = sequence
	var token := "%d:%d:%d:%d" % [int(tx.get("absolute_day", tx["day"])),
		int(tx["substep_index"]), battle_id, sequence]
	var pending := {"token": token, "kind": "encounter", "battle_id": battle_id,
		"substep_index": int(tx["substep_index"]), "choices": ["continue"], "selected": ""}
	tx["pending_decision"] = pending
	return pending
