class_name DayResolution
extends StateRecord
## The day under way: how far it has come, what it waits on, who marches and what has happened.
## GameState.day_resolution, null between days. TickEngine runs it; whoever writes it takes it with
## `edit_of` after every call into another part of the kernel, for a copy of the state shares it. A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).
##
## A day an older save began without a protocol (`is_legacy`) runs by its own four phases. A day
## this build cannot read (`refusal`) keeps its saved row as it is, in `extra`, and no phase.

## Stable phase names are part of the saved day-transaction protocol.
const PHASES: Array[String] = [
	"WORKS", "MARCH_ORDERS_AND_ROUTE_SETUP", "COURIERS", "AI_AND_SCOUT",
	"SIGHTING_AND_INTEL_REFRESH", "FIXED_TACTICAL_SUBSTEPS", "SIEGES", "RAIDS",
	"CAMPS_AND_SIGHTING", "SUPPLY_AND_CONDUCT", "DAILY_ECONOMY", "REPORTS",
	"MONTH_END_IF_NEEDED", "CALENDAR", "COMPLETE",
]
const DEFAULT_SUBSTEP_COUNT := 10
const LEGACY_SUBSTEP_ORDER: Array[String] = ["MARCH", "RECONCILE", "HOST_ARRIVAL", "CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]
const SUBSTEP_ORDER: Array[String] = ["MARCH", "RECONCILE", "KING", "HOST_ARRIVAL", "CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]
const DAY_BATTLE_ORDER: Array[String] = ["CONTACT", "ENCOUNTER_DECISION", "BATTLE_STEP"]
const LEGACY_PHASES: Array[String] = ["prepare", "encounters", "battles", "finish"]
const PROTOCOL := 4

const ALWAYS: Array[String] = ["day", "absolute_day", "month_end", "phase", "substep_index",
	"phase_cursor", "battle_ids", "battle_index", "battle_step", "substep_battle_ids",
	"processed_battle_ids", "decision_sequence", "pending_decision", "consumed_tokens", "journal",
	"substep_count", "substep_order", "day_battle_order", "substep_protocol_version",
	"protocol_version"]
const SOMETIMES: Array[String] = ["over_battle_ids", "acknowledged_encounters", "march_entries",
	"king_budget", "king_substep_index", "settle_month_compat"]

var day := 1  ## of its month
var absolute_day := 0
var month_end := false  ## it closes its month
## One of PHASES, `phase_cursor` its place there; in a legacy day one of LEGACY_PHASES.
var phase := ""
var phase_cursor := 0
var substep_index := 0
var substep_count := DEFAULT_SUBSTEP_COUNT
var battle_step := ""  ## in a substep: "contacted", then "fighting"; "" before its march
var battle_ids: Array[int] = []  ## the battles that fight in this substep, `battle_index` the next
var battle_index := 0
var substep_battle_ids: Array[int] = []  ## the battles that began in this substep
var processed_battle_ids: Array[int] = []  ## the battles that have fought today
var over_battle_ids: Array[int] = []  ## in an older save: battles that ended today
var acknowledged_encounters: Array[int] = []  ## the battles whose beginning the king has seen
## What the day waits on the king for, as the battle asks it (Progress.decision); {} for nothing.
var pending_decision := {}
var decision_sequence := 0
var consumed_tokens: Array[String] = []  ## the questions that were answered
var march_entries: Dictionary[String, DayColumn] = {}  ## the regiments on the march, by code
var king_budget := -1  ## what the king may travel today; -1 before his first substep
var king_substep_index := -1  ## the last substep he travelled in
var journal := DayJournal.new()
var settle_month_compat := false  ## in an older save: it closes its month although `month_end` is not set
## The order things are done in, saved so that a build with another order does not go on with the day.
var substep_order: Array[String] = []
var day_battle_order: Array[String] = []
var protocol_version := 0  ## 0 in a legacy day
var substep_protocol_version := 0


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func to_dict() -> Dictionary:
	return extra.duplicate(true) if phase == "" else super()


static func begin(p_day: int, p_month_end: bool, p_absolute_day := -1,
		p_substep_count := DEFAULT_SUBSTEP_COUNT) -> DayResolution:
	var begun := DayResolution.new()
	begun.day = p_day
	begun.absolute_day = p_day if p_absolute_day < 0 else p_absolute_day
	begun.month_end = p_month_end
	begun.phase = PHASES[0]
	begun.substep_count = maxi(p_substep_count, 1)
	begun.substep_order.assign(SUBSTEP_ORDER)
	begun.day_battle_order.assign(DAY_BATTLE_ORDER)
	begun.substep_protocol_version = PROTOCOL
	begun.protocol_version = PROTOCOL
	return begun


## The day a save left under way; null for none.
static func of_saved(d: Dictionary) -> DayResolution:
	if d.is_empty():
		return null
	var saved := DayResolution.new()
	if not __error_of(d).is_empty():
		saved.extra = d.duplicate(true)
		return saved
	var row := d.duplicate()
	if not row.has("absolute_day"):
		row["absolute_day"] = row.get("day", 1)
	row.erase("marching_codes")   # the keys of march_entries
	row.erase("march_budgets")
	saved.read(row)
	for code: String in d.get("march_budgets", {}):
		if saved.march_entries.has(code):
			saved.march_entries[code].day_budget_m = int(d["march_budgets"][code])
	return saved


## The day under way, to write.
static func edit_of(state: GameState) -> DayResolution:
	state.day_resolution = state.day_resolution.to_write() as DayResolution
	state.day_resolution.touch()
	return state.day_resolution


func is_legacy() -> bool:
	return protocol_version == 0


## Every battle of the substep has fought.
func end_substep() -> void:
	touch()
	battle_ids = []
	battle_index = 0
	battle_step = ""
	substep_battle_ids = []
	substep_index += 1


## The king has travelled today, or begun to.
func king_has_gone() -> bool:
	return journal.king_advanced or king_substep_index >= 0 or phase in ["encounters", "battles", "finish"]


func closes_month() -> bool:
	return month_end or settle_month_compat


## Why this build cannot go on with a day a save left under way: "" when it can. Never silently run
## it with today's phase ordering.
func refusal() -> Variant:
	return __error_of(extra) if phase == "" else ""


# --- Reading a saved row -----------------------------------------------------------

static func __error_of(tx: Dictionary) -> Variant:
	if not tx.get("protocol_version", 0):
		return "" if String(tx.get("phase", "")) in LEGACY_PHASES else Msg.diag("day_resolution.unsupported_legacy_day_phase")
	for field: String in ["protocol_version", "substep_protocol_version", "substep_count", "phase_cursor", "substep_index", "battle_index"]:
		if not __whole_cursor(tx.get(field, -1)):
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
	return __battle_cursor_error(tx)

static func __whole_cursor(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0 and float(value) == floor(float(value))

static func __battle_cursor_error(tx: Dictionary) -> Variant:
	for field: String in ["battle_ids", "substep_battle_ids", "processed_battle_ids", "over_battle_ids", "acknowledged_encounters"]:
		var listed: Variant = tx.get(field) if field in ["battle_ids", "substep_battle_ids", "processed_battle_ids"] else tx.get(field, [])
		if not listed is Array:
			return Msg.diag("day_resolution.saved_battle_ids_not_array", {"detail": field})
		var seen: Dictionary = {}
		for id: Variant in listed:
			if not __whole_cursor(id) or seen.has(id):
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
		if step == "" or not __whole_cursor(pending.get("battle_id", -1)):
			return Msg.diag("day_resolution.saved_decision_no_active_battle")
		if step == "fighting" and (index >= ids.size() or pending["battle_id"] != ids[index]):
			return Msg.diag("day_resolution.saved_decision_disagrees_current_battle")
		if step == "contacted" and not pending["battle_id"] in tx.get("substep_battle_ids", []):
			return Msg.diag("day_resolution.saved_contact_decision_no_encounter")
	return ""


# --- What the day waits on ---------------------------------------------------------

## Accept a current legal decision once. Stale and duplicate acknowledgements
## are observable outcomes and never change the day.
func acknowledge(token: String, choice: String) -> DecisionReply:
	if token in consumed_tokens:
		return DecisionReply.new(DecisionReply.DUPLICATE)
	if pending_decision.is_empty() or String(pending_decision.get("token", "")) != token:
		return DecisionReply.new(DecisionReply.STALE)
	if not choice in (pending_decision.get("choices", []) as Array):
		return DecisionReply.new(DecisionReply.INVALID)
	touch()
	consumed_tokens.append(token)
	var reply := DecisionReply.new()
	reply.kind = String(pending_decision.get("kind", ""))
	if reply.kind == "encounter":
		var battle_id := int(pending_decision.get("battle_id", 0))
		if not battle_id in acknowledged_encounters:
			acknowledged_encounters.append(battle_id)
	pending_decision = {}
	return reply


## An answer the battle took although the question did not name it.
func allow(choice: String) -> void:
	touch()
	if not choice in pending_decision["choices"]:
		pending_decision["choices"].append(choice)


func block_on_encounter(battle_id: int) -> Dictionary:
	touch()
	decision_sequence += 1
	pending_decision = {"token": "%d:%d:%d:%d" % [absolute_day, substep_index, battle_id, decision_sequence],
		"kind": "encounter", "battle_id": battle_id, "substep_index": substep_index,
		"choices": ["continue"], "selected": ""}
	return pending_decision
