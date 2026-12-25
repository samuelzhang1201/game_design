class_name PersonnelReceipt
extends StateRecord
## That a change of the men was made: `state.military_events` holds one under the id of its event.
## The same request coming again changes nothing, another one under the id is refused.
## MilitaryRoster files one for each change of a roster, BattleRounds for a round, FamilyLosses for
## what a house was charged, ArmyPay for a month's wages; MilitaryRoster.forget_spent drops them.
##
## A request is a dictionary of plain values. The receipt keeps its digest: a mobilization names
## every cohort of the realm.

const ALWAYS: Array[String] = ["request_digest"]
const SOMETIMES: Array[String] = ["reason", "moves", "losses"]

## What was asked for (digest_of).
var request_digest := ""
## Why, a message; "" for a request that gives none.
var reason: Variant = ""
## The men who went from one condition to another; empty for an event that moved none.
var moves: Array[MenMove.OfCohort] = []
## What a battle's round cost, unit code -> {dead, wounded, morale, reason} (BattleRounds.apply_round):
## a round whose day stopped after it is told of when the day goes on. Empty for any other event.
var losses: Dictionary = {}


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


static func file(state: GameState, id: String, request: Dictionary, moved: Array[MenMove.OfCohort] = [],
		lost: Dictionary = {}) -> void:
	var receipt := PersonnelReceipt.new()
	receipt.request_digest = digest_of(request)
	receipt.reason = request.get("reason", "")
	for move in moved:   # the request's own moves stay with whoever asked
		receipt.moves.append(move.clone())
	receipt.losses = lost.duplicate(true)
	state.military_events[id] = receipt


## The answer to `request` where event `id` has happened: done, or refused when the id stood for
## something else. Null where it has not.
static func repeated(state: GameState, id: String, request: Dictionary) -> Answer:
	var receipt: PersonnelReceipt = state.military_events.get(id)
	if receipt == null:
		return null
	if receipt.request_digest != digest_of(request):
		return Answer.refused(Msg.diag("personnel_receipt.id_stands_for_another", {"id": id}))
	return Answer.new()


## sha256 of the request's canonical JSON (sorted keys), stable across builds.
static func digest_of(request: Dictionary) -> String:
	return JSON.stringify(request, "", true, true).sha256_text()


# --- Older saves -----------------------------------------------------------------

## An older save's receipt holds the request and the result whole.
func read(row: Dictionary) -> void:
	super(row if not row.has("result") and row.has("request_digest") else __from_result(row))


static func __from_result(row: Dictionary) -> Dictionary:
	var request: Dictionary = row["request"] if row.get("request") is Dictionary else __request_of_main(row)
	var result: Dictionary = row["result"] if row.get("result") is Dictionary else {}
	var out := {"request_digest": row.get("request_digest", digest_of(request))}
	var why: Variant = request.get("reason", "")
	if not Msg.is_blank(why):
		out["reason"] = why
	var moved := __rows_in(result.get("changes", request.get("changes") if request.get("kind") == "transition" else null))
	if not moved.is_empty():
		out["moves"] = moved
	if request.get("kind") == "battle_round" and not result.is_empty():
		out["losses"] = result
	return out


## A receipt of main's version seven holds the request's own fields, and its men as `payload`.
static func __request_of_main(row: Dictionary) -> Dictionary:
	if row.get("kind") != "transition":
		return row
	return {"kind": "transition", "reason": row.get("reason", ""),
		"changes": StateRecord.save_list(MenMove.OfCohort.of_rows(__rows_in(row.get("payload"))))}


static func __rows_in(list: Variant) -> Array:
	return (list as Array).filter(func(row: Variant) -> bool: return row is Dictionary) if list is Array else []
