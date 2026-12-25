@abstract
class_name Effect
extends StateRecord
## Something an order, an event or a month did, and why: one line of its list, in the order it
## happened. A Change moved a number; the kinds here moved none, and EventEffects has two more.

## A message (Msg), or a text a table holds.
var reason: Variant = ""


## Whether the crown lost by it (OrderCosts).
func is_loss(_data: DataRepository) -> bool:
	return false


## Its line in the ledger, a message; "" where the ledger says nothing of it.
func line(_data: DataRepository) -> Variant:
	return ""


## The ledger's words for a number that moved.
static func numbered(what: Variant, delta: float, why: Variant) -> Dictionary:
	var num := (("%+d" % roundi(delta)) if delta == floorf(delta) else ("%+.1f" % delta)).replace("-", "−")
	return Msg.make("court.effect", {"what": what, "num": num}) if Msg.is_blank(why) \
		else Msg.make("court.effect_reason", {"what": what, "num": num, "reason": why})


## Something said under a word of its own: "army" that a courier rides, "law" what was decreed.
class Note:
	extends Effect
	const ALWAYS: Array[String] = ["metric", "reason"]

	## The word it stands under. A save holds it where a change has its metric.
	var metric := ""
	## The save writes a delta of 0 with a note, a whole number in an army's order.
	var whole := false


	func _init(p_metric := "", p_reason: Variant = "") -> void:
		metric = p_metric
		reason = p_reason


	func _always() -> Array[String]:
		return ALWAYS


	func _by_hand() -> Array[String]:
		return ["whole"]


	func to_dict() -> Dictionary:
		var row := super()   # its keys in a change's order: one that moved by 0 reads back as a note
		return {"metric": metric, "delta": 0 if whole else 0.0, "reason": row["reason"]}.merged(row)


	func read(row: Dictionary) -> void:
		var plain := row.duplicate()
		plain.erase("delta")
		super(plain)
		whole = row.get("delta") is int


	func clone() -> StateRecord:
		var note: Note = super()
		note.whole = whole
		return note


	## What is said of a law names the law and its value.
	func line(data: DataRepository) -> Variant:
		return reason if metric == "law" else numbered(Msg.make("court.effect_what.field",
			{"field_lower": WorldLedger.label_of(data, "metrics." + metric)}), 0.0, reason)


## The men a surrender gave up, unit by unit (BattleOrders).
class OfMen:
	extends Effect
	const ALWAYS: Array[String] = ["kind", "metric", "reason", "units", "personnel"]

	var kind := "personnel"
	var metric := "army"
	var units: Variant = null
	var personnel: Variant = null


	func _always() -> Array[String]:
		return ALWAYS
