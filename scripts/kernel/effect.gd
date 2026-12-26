@abstract
class_name Effect
extends StateRecord
## Something an order, an event or a month did, and why: one line of its list, in the order it
## happened. A Change moved a number; the kinds here moved none, and EventEffects has one more.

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
			{"field_lower": WorldField.label_of(data, "metrics." + metric)}), 0.0, reason)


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


## What an operation did besides moving a number: a flag set, a person gone from the court, a
## beat to come. `kind` is the operation's name.
class Deed:
	extends Effect
	const ALWAYS: Array[String] = ["kind"]
	const SOMETIMES: Array[String] = ["about", "character_id", "manor", "reason"]

	var kind := ""
	## The code of what it was done to or with: the flag, the event, the hazard, the building, the
	## fact, the faction, the seat left empty, the answer to a lender.
	var about := ""
	## Whom it befell.
	var character_id := ""
	## The manor it was done at, or to show; -1 for none.
	var manor := -1


	func _init(p_kind := "", p_about := "", p_character_id := "", p_reason: Variant = "", p_manor := -1) -> void:
		kind = p_kind
		about = p_about
		character_id = p_character_id
		reason = p_reason
		manor = p_manor


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	## Of these the ledger names only what became of a loan, who was bought out of a faction, who
	## took a seat at the council and whom the king sent away, locked up or let go.
	func line(_data: DataRepository) -> Variant:
		return reason if kind in ["loan", "departure", "seated", "exiled", "imprisoned", "freed"] else ""
