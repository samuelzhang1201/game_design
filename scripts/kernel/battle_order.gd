class_name BattleOrder
extends StateRecord
## A warrant for one side of a battle, in GameState.battle_orders under its request's id: what was
## asked, the reward kept for it, and what came of it when a courier delivered it (BattleOrders).

const PENDING := "pending"
const DELIVERED := "delivered"
const REFUSED := "refused"   ## the enemy took no surrender
const INVALID := "invalid"

const ALWAYS: Array[String] = ["request", "status", "reserved_gold", "reason", "result", "targets", "target_counts"]
const SOMETIMES: Array[String] = ["merge_remap", "action_outcome"]


## What a warrant asks: `kind`, one of data/battle/battle_orders.csv, of `side` in battle `battle_id`.
class Request:
	extends StateRecord
	const ALWAYS: Array[String] = ["id", "battle_id", "side", "kind", "issued_day", "params"]

	var id := ""
	var battle_id := -1
	var side := ""
	var kind := ""
	var issued_day := 0
	var params := {}   ## the player's order as given (ActionRequest.params)


	func _init(p_id := "", p_battle_id := -1, p_side := "", p_kind := "", p_issued_day := 0, p_params := {}) -> void:
		id = p_id
		battle_id = p_battle_id
		side = p_side
		kind = p_kind
		issued_day = p_issued_day
		params = p_params.duplicate(true)


	func _always() -> Array[String]:
		return ALWAYS


	## The unit that carries it out for its side.
	func regiment() -> String:
		return String(params.get("regiment", ""))


## What came of it: `day` is -1 while it is on its way.
class Result:
	extends StateRecord
	const SOMETIMES: Array[String] = ["day", "reason", "effects", "capture_handoff"]

	var day := -1
	var reason: Variant = ""   ## why it lapsed
	var effects: Array[Effect] = []
	var capture_handoff: Handoff = null   ## a surrender's


	func _init(p_day := -1, p_reason: Variant = "") -> void:
		day = p_day
		reason = p_reason


	func _always() -> Array[String]:
		return []


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func _new_part(_field: String) -> StateRecord:
		return Handoff.new()


	func read(row: Dictionary) -> void:
		var plain := row.duplicate()
		plain.erase("effects")
		super(plain)
		effects = OrderOutcome.effects_of(row.get("effects", []))


## A surrender offered: `accepted`, and then who took whom.
class Handoff:
	extends StateRecord
	const ALWAYS: Array[String] = ["accepted"]
	const SOMETIMES: Array[String] = ["battle_id", "captor_side", "captor_unit", "captor_commander", "units",
		"personnel", "batch_ids", "king_departure", "reason"]

	var accepted := false
	var battle_id := -1
	var captor_side := ""
	var captor_unit := ""
	var captor_commander := ""
	var units: Array[Yielded] = []
	var personnel: Array[MenMove.OfCohort] = []
	var batch_ids: Array = []
	var king_departure: Departure = null   ## the king was with them
	var reason: Variant = ""


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func _new_part(_field: String) -> StateRecord:
		return Departure.new()


	func read(row: Dictionary) -> void:
		var known := row.duplicate()
		if (known.get("king_departure", {}) as Dictionary).is_empty():
			known.erase("king_departure")
		super(known)


## A unit that laid down its arms.
class Yielded:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit_code", "equipment", "cohort_ids", "commander_id", "equipment_sources"]

	var unit_code := ""
	var equipment := {}   ## arm -> men who bore it
	var cohort_ids: Array = []
	var commander_id := ""
	var equipment_sources: Array = []


	func _init(p_unit_code := "", p_equipment := {}, p_cohort_ids: Array = [], p_commander_id := "",
			sources: Array = []) -> void:
		unit_code = p_unit_code
		equipment = p_equipment
		cohort_ids = p_cohort_ids
		commander_id = p_commander_id
		equipment_sources = sources


	func _always() -> Array[String]:
		return ALWAYS


## The king's leaving as his men surrendered: "ok", or "error" with why he could not.
class Departure:
	extends StateRecord
	const ALWAYS: Array[String] = ["status"]
	const SOMETIMES: Array[String] = ["error"]

	var status := "ok"
	var error: Variant = Msg.ok()


	func _init(why: Variant = Msg.ok()) -> void:
		error = why
		status = "ok" if Msg.is_ok(why) else "error"


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


## Two battles became one while it rode: it now names the side its units stand on. `from_side` is
## the first, by which a repeated order is known.
class Remap:
	extends StateRecord
	const ALWAYS: Array[String] = ["from_battle", "from_side", "to_side", "reason"]

	var from_battle := -1
	var from_side := ""
	var to_side := ""
	var reason: Variant = ""


	func _init(p_from_battle := -1, p_from_side := "") -> void:
		from_battle = p_from_battle
		from_side = p_from_side


	func _always() -> Array[String]:
		return ALWAYS


var request := Request.new()
var status := PENDING
var reserved_gold := 0
var reason: Variant = ""   ## how it stands, a message; an older save's may be a sentence
var result := Result.new()
var targets: Array = []    ## the units of its side when it was given
var target_counts := {}    ## unit -> its living men then
var merge_remap: Remap = null
## The order's receipt (OrderOutcome.to_dict), {} until the order is through.
var action_outcome := {}


func _init(p_request: Request = null) -> void:
	if p_request != null:
		request = p_request


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Remap.new()


## The warrant `id`, for the one who writes it.
static func edit_of(state: GameState, id: String) -> BattleOrder:
	var order := edit(state.battle_orders, id) as BattleOrder
	order.touch()
	return order


## Whether it is for battle `battle_id`, or for one that has become part of it.
func is_of(state: GameState, battle_id: int) -> bool:
	return BattleSystem.canonical(state, request.battle_id) == BattleSystem.canonical(state, battle_id)


## It is over: the reward kept for it is free again.
func close(p_status: String, why: Variant, p_result: Result) -> void:
	touch()
	status = p_status
	reason = why
	result = p_result
	reserved_gold = 0
