@abstract
class_name Change
extends Effect
## Something moved by so much, and why. Its kinds say what moved.

var delta := 0.0
## The number is counted in whole ones and saved so: gold paid, men lost, an opinion.
var whole := false


func is_loss(_data: DataRepository) -> bool:
	return delta < 0.0


## What moved, for the ledger's line: a message.
func what(_data: DataRepository) -> Variant:
	return ""


func line(data: DataRepository) -> Variant:
	return numbered(what(data), delta, reason)


func _by_hand() -> Array[String]:
	return ["whole"]


func to_dict() -> Dictionary:
	var row := super()
	if whole:
		row["delta"] = int(delta)
	return row


func read(row: Dictionary) -> void:
	super(row)
	whole = row.get("delta") is int


func clone() -> StateRecord:
	var change: Change = super()
	change.whole = whole
	return change


## A line of a log (ChangeLog): in which month something changed, by how much and why. Never written
## again once it stands in its log.
class Entry:
	extends Change
	const ALWAYS: Array[String] = ["tick", "delta", "reason"]
	const SOMETIMES: Array[String] = ["about", "kind", "from", "to", "source"]

	var tick := 0
	## What changed: a field of the world, a province, a manor's cell, a trait; "" where the log is
	## about one thing alone.
	var about := ""
	## What happened to it, in a log where more than one thing can.
	var kind := ""
	## What it was and what it became: its holder, its tier, a building, the regiments of an army.
	var from := ""
	var to := ""
	## Who moved it: an order's code, an event, a warrant.
	var source := ""


	func _init(p_tick := 0, p_delta := 0.0, p_reason: Variant = "", p_whole := false) -> void:
		tick = p_tick
		delta = p_delta
		reason = p_reason
		whole = p_whole


	## A line about `p_about`, one of several things the log follows.
	static func of(p_tick: int, p_about: String, p_kind: String, p_reason: Variant) -> Entry:
		var entry := Entry.new(p_tick, 0.0, p_reason)
		entry.about = p_about
		entry.kind = p_kind
		return entry


	## The same line with what it was and what it became.
	func between(p_from: String, p_to: String) -> Entry:
		from = p_from
		to = p_to
		return self


	## The same line with how much: days, gold, points.
	func by(p_delta: float, p_whole := false) -> Entry:
		delta = p_delta
		whole = p_whole
		return self


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


## A metric of the realm, or a count under a word of its own ("manor", "promise").
class OfMetric:
	extends Change
	const ALWAYS: Array[String] = ["metric", "delta"]
	const SOMETIMES: Array[String] = ["reason", "kind", "regiment"]

	var metric := ""
	## "metric" where an operation of a table made it (EventEffects); saved as it was.
	var kind := ""
	## Whose, where the metric is a regiment's own (its morale).
	var regiment := ""


	func _init(p_metric := "", p_delta := 0.0, p_reason: Variant = "", p_whole := false) -> void:
		metric = p_metric
		delta = p_delta
		reason = p_reason
		whole = p_whole


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func is_loss(data: DataRepository) -> bool:
		return int(data.metric_polarity.get(metric, 0)) * delta < 0.0


	func what(data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.field", {"field_lower": WorldLedger.label_of(data, "metrics." + metric)})


	## A kept promise has a voice of its own (the screens).
	func line(data: DataRepository) -> Variant:
		return "" if metric == "promise" else super(data)


## What one person thinks of the king, or of the ruler named.
class OfOpinion:
	extends Change
	const ALWAYS: Array[String] = ["character_id", "delta", "reason"]
	const SOMETIMES: Array[String] = ["kind", "to"]

	var character_id := ""
	## "opinion" where an operation of a table made it (EventEffects); saved as it was.
	var kind := ""
	## Of whom, where it is another realm's ruler (PrisonerDisposition); "" for the king.
	var to := ""


	func _init(p_character_id := "", p_delta := 0, p_reason: Variant = "") -> void:
		character_id = p_character_id
		delta = p_delta
		reason = p_reason
		whole = true


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func what(_data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.opinion", {"character": character_id})


## A trait of a person: prestige, influence, wealth.
class OfAttribute:
	extends Change
	const ALWAYS: Array[String] = ["kind", "character_id", "attribute", "delta", "reason"]

	var kind := "attribute"
	var character_id := ""
	var attribute := ""


	func _init(p_character_id := "", p_attribute := "", p_delta := 0, p_reason: Variant = "") -> void:
		character_id = p_character_id
		attribute = p_attribute
		delta = p_delta
		reason = p_reason
		whole = true


	func _always() -> Array[String]:
		return ALWAYS


	func what(data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.attribute", {"character": character_id,
			"attribute_lower": WorldLedger.label_of(data, "attribute.%s.%s" % [character_id, attribute])})


## What one person feels for another.
class OfRelationship:
	extends Change
	const ALWAYS: Array[String] = ["kind", "from", "to", "delta", "reason"]

	var kind := "relationship"
	var from := ""
	var to := ""


	func _init(p_from := "", p_to := "", p_delta := 0.0, p_reason: Variant = "", p_whole := false) -> void:
		from = p_from
		to = p_to
		delta = p_delta
		reason = p_reason
		whole = p_whole


	func _always() -> Array[String]:
		return ALWAYS


	func what(_data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.relationship", {"character_from": from, "character_to": to})


## How far a member goes with his faction.
class OfCommitment:
	extends Change
	const ALWAYS: Array[String] = ["kind", "character_id", "delta", "reason"]

	var kind := "commitment"
	var character_id := ""


	func _init(p_character_id := "", p_delta := 0, p_reason: Variant = "") -> void:
		character_id = p_character_id
		delta = p_delta
		reason = p_reason
		whole = true


	func _always() -> Array[String]:
		return ALWAYS


	## A member who cools costs the crown nothing.
	func is_loss(_data: DataRepository) -> bool:
		return false


	func what(_data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.commitment", {"character": character_id})


## A field of the world (WorldLedger).
class OfWorld:
	extends Change
	const ALWAYS: Array[String] = ["path", "delta", "reason"]
	const SOMETIMES: Array[String] = ["kind", "value", "source", "refused"]

	var path := ""
	## "world" in the list of what an order did.
	var kind := ""
	## What the field holds now: a number, or one of its listed words.
	var value: Variant = null
	## Who moved it: an order's code, an event, a warrant.
	var source := ""
	## Why nothing moved, a message: the ledger refused it. A refusal is no change, so no save has it.
	var refused := Msg.ok()


	static func refusal(why: Dictionary) -> OfWorld:
		var none := OfWorld.new()
		none.refused = why
		return none


	func _init(p_path := "", p_delta := 0.0, p_reason: Variant = "", p_whole := false) -> void:
		path = p_path
		delta = p_delta
		reason = p_reason
		whole = p_whole


	func _always() -> Array[String]:
		return ALWAYS


	func _sometimes() -> Array[String]:
		return SOMETIMES


	func moved() -> bool:
		return Msg.is_ok(refused)


	## The same change counted in whole ones, with the value it leaves (a receipt's line).
	func counted() -> OfWorld:
		delta = float(int(delta))
		value = int(value)
		whole = true
		return self


	## The same change as a line of what an order did, which keeps neither the value nor who moved it.
	## `in_whole`: counted in whole ones.
	func in_order(in_whole := false) -> OfWorld:
		var line := OfWorld.new(path, delta, reason, in_whole)
		line.kind = "world"
		return line


	func is_loss(data: DataRepository) -> bool:
		return WorldLedger.polarity_of(data, path) * delta < 0.0


	func what(data: DataRepository) -> Variant:
		return Msg.make("court.effect_what.field", {"field_lower": WorldLedger.label_of(data, path)})
