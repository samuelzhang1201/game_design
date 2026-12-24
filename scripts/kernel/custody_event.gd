class_name CustodyEvent
extends StateRecord
## That captives were taken, passed on or sent home: a row of `state.prisoner_events`, under its
## event's id, so that none of it is done twice. PrisonerSystem files it and never writes it again.

const ALWAYS: Array[String] = ["request_digest", "batch_ids"]
const SOMETIMES: Array[String] = ["handover"]

## What was asked for (PersonnelReceipt.digest_of).
var request_digest := ""
## The batches it made, or those a beaten holder lost.
var batch_ids: Array[String] = []
## Of a holder that lost its captives; null for a capture and for captives sent home.
var handover: Handover = null


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Handover.new()


## What a holder that could guard no more lost, and to whom.
class Handover:
	extends StateRecord

	const ALWAYS: Array[String] = ["holder", "controllers", "released", "transferred"]

	var holder := ""
	## Who controlled the field, in code order: the first took over those who did not go free.
	var controllers: Array[String] = []
	var released := 0
	var transferred := 0


	func _always() -> Array[String]:
		return ALWAYS


## Files the event `id`; `lost` for a holder that lost its captives.
static func file(state: GameState, id: String, request: Dictionary, batches: Array[String], lost: Handover = null) -> void:
	var event := CustodyEvent.new()
	event.request_digest = PersonnelReceipt.digest_of(request)
	event.batch_ids.assign(batches)
	event.handover = lost
	state.prisoner_events[id] = event


## The answer to `request` where the event `id` has happened: done, or refused when the id stood for
## something else. Null where it has not.
static func repeated(state: GameState, id: String, request: Dictionary) -> Answer:
	var event: CustodyEvent = state.prisoner_events.get(id)
	if event == null:
		return null
	if event.request_digest != PersonnelReceipt.digest_of(request):
		return Answer.refused(Msg.diag("custody_event.id_stands_for_another", {"id": id}))
	return Answer.new()


## An older save's event holds the request and the result whole.
func read(row: Dictionary) -> void:
	super(__from_result(row) if row.get("request") is Dictionary and row.get("result") is Dictionary else row)


static func __from_result(row: Dictionary) -> Dictionary:
	var request: Dictionary = row["request"].duplicate()
	var result: Dictionary = row["result"]
	for key: String in ["after", "round"]:   # were in the request, and nothing asks them
		request.erase(key)
	var batches: Array = result.get("batch_ids", [])
	if request.get("kind") == "release":   # its result did not name them
		batches = request["selections"].map(func(some: Dictionary) -> String: return some["batch_id"])
	var out := {"request_digest": PersonnelReceipt.digest_of(request), "batch_ids": batches}
	if request.get("kind") == "holder_defeated":
		out["handover"] = {"holder": request["holder"], "controllers": request["controllers"],
			"released": result.get("released", 0), "transferred": result.get("transferred", 0)}
	return out
