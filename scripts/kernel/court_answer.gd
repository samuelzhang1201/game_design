class_name CourtAnswer
extends RefCounted
## What the court answers to a typed order: the speaker's words, and what the
## words do (PRD BG-4). ResponseValidator makes it of the model's text and lets in
## only what a rule allows; the kernel takes it as the `apply_order` command.

## Why the text could not be used, for the developer; "" when it could. The rest is then empty.
var error := ""
## The speaker's own words, which the screen prints; "" when nothing was said.
var narrative := ""
var actions: Array[ActionRequest] = []
## The event that waited as the king spoke, "" for none: his choice answers that one and no other.
var event_id := ""
var world: Array[Impact] = []
## How the ruler spoke (ActionSystem.TONE_DELTAS), and the characters he spoke to by id.
var tone := "neutral"
var addressed: Array[String] = []
var promises: Array[Promise] = []


## An answer that could not be had or read, and why.
static func refused(why: String) -> CourtAnswer:
	var answer := CourtAnswer.new()
	answer.error = why
	return answer


## One field of the realm moved by the court's words (world_schema.csv).
class Impact:
	var path := ""
	var delta := 0.0
	## The model's words, as written (I18N.md §6).
	var reason := ""


	func _init(p_path: String, p_delta: float, p_reason: String) -> void:
		path = p_path
		delta = p_delta
		reason = p_reason


## An order the ruler promised somebody he would give.
class Promise:
	var character_id := ""
	var code := ""
	## The month it falls due; 0 when none was named.
	var tick_due := 0


	func _init(p_character_id: String, p_code: String, p_tick_due := 0) -> void:
		character_id = p_character_id
		code = p_code
		tick_due = p_tick_due
