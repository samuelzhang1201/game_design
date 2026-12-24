class_name OrderOutcome
extends StateRecord
## What an order did, line by line, or why it did nothing (`ok`, `error`). The month's laws and
## the development of the realm file theirs the same way. state.recent_outcomes holds those of
## the month that runs; a receipt that answers a repeated order keeps the saved row
## (to_dict, of_row). Only here a row becomes an effect again (effects_of).

const ALWAYS: Array[String] = ["action_code", "ok", "effects", "notes", "target", "params", "drift"]
const SOMETIMES: Array[String] = ["prisoner_result", "error"]

var action_code := ""
var ok := true
## What it did, in order; the ledger reads it out.
var effects: Array[Effect] = []
## The order's name, a message.
var notes: Variant = ""
var target := ""
var params := {}
## What the council thinks of it.
var drift: Array[Change.OfOpinion] = []
## What became of a prisoner proposal, as its receipt says it.
var prisoner_result := {}
## Why nothing was done, a message; Msg.ok() when it was. A refused order is not kept, so no save has it.
var error := Msg.ok()


func _init(p_action_code := "", p_notes: Variant = "", p_target := "", p_params := {}) -> void:
	action_code = p_action_code
	notes = p_notes
	target = p_target
	params = p_params


static func refused(p_action_code: String, why: Dictionary) -> OrderOutcome:
	var outcome := OrderOutcome.new(p_action_code)
	outcome.ok = false
	outcome.error = why
	return outcome


static func of_row(row: Dictionary) -> OrderOutcome:
	var outcome := OrderOutcome.new()
	outcome.read(row)
	return outcome


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## The effects saved rows tell, each its own kind. A metric that moved by 0 is a note.
static func effects_of(rows: Array) -> Array[Effect]:
	var effects: Array[Effect] = []
	for row: Dictionary in rows:
		var effect: Effect
		if row.has("personnel"):
			effect = Effect.OfMen.new()
		elif row.has("metric"):
			var said: bool = row["delta"] == 0 and row.has("reason") and not row.has("kind") and not row.has("regiment")
			effect = Effect.Note.new() if said else Change.OfMetric.new()
		elif row.has("path"):
			effect = Change.OfWorld.new()
		elif row.has("attribute"):
			effect = Change.OfAttribute.new()
		elif row.has("from"):
			effect = Change.OfRelationship.new()
		elif row.get("kind") == "commitment":
			effect = Change.OfCommitment.new()
		elif not row.has("delta"):
			effect = EventEffects.Deed.new()
		else:
			effect = Change.OfOpinion.new()
		effect.read(row)
		effects.append(effect)
	return effects


func read(row: Dictionary) -> void:
	var plain := row.duplicate()
	plain.erase("effects")
	super(plain)
	effects = effects_of(row.get("effects", []))


## The same outcome with every number in it a whole one: an army's orders count so.
func in_whole_numbers() -> OrderOutcome:
	return of_row(GameState.whole(to_dict()))


## More lines for one that is filed already (LawEffects gathers a month's).
func add(lines: Array[Change.OfMetric]) -> void:
	touch()
	effects.append_array(lines)


## What moved under one metric.
func under(metric: String) -> Array[Change.OfMetric]:
	var lines: Array[Change.OfMetric] = []
	for effect in effects:
		var line := effect as Change.OfMetric
		if line != null and line.metric == metric:
			lines.append(line)
	return lines


## The reasons of what moved, or was said, under one word.
func reasons_under(word: String) -> Array:
	var reasons: Array = []
	for effect in effects:
		if (effect is Change.OfMetric and (effect as Change.OfMetric).metric == word) \
				or (effect is Effect.Note and (effect as Effect.Note).metric == word):
			reasons.append(effect.reason)
	return reasons


## A council's choice, answered (EventSystem.apply_choice).
class OfEvent:
	extends OrderOutcome
	const OF_EVENT: Array[String] = ["event_id", "choice_id", "pose"]

	var event_id := ""
	var choice_id := ""
	## The presenter's pose after the answer (talk_poses.csv), "" when the row names none.
	var pose := ""


	func _always() -> Array[String]:
		return ALWAYS + OF_EVENT
