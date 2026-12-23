class_name Voicer
extends Node

# The screens wait for one answer before they send the next line, but this
# class must not rely on that. Each call to the model (order) attaches a
# one-shot listener to client.completed; if a second call arrived while a
# first was still in flight, one completed() emission would resolve the wrong
# cb, and the other cb would never fire. _busy defends the "cb fires exactly
# once" contract directly instead of trusting the caller.
var client: Node  # OpenAIClient or a test fake with the same surface
var _config: Dictionary
var _busy := false

func _init(c: Node) -> void:
	client = c
	_config = OpenAIClient.load_config()

## Delivers an event's scene; `cb` fires deferred with it as `said`, a message. NO MODEL IS INVOLVED, ever:
## every event story is fixed, authored prose. The text is the
## author's own, read from the story documents via StorySource; templates.csv
## keeps only the per-choice outcome lines.
##
## This makes the guarantee structural rather than a data value: there is no
## branch a CSV edit could take to reach the client, and no event prompt
## exists to send. `degraded` is always false because nothing can degrade —
## the authored text either exists or the story document is missing a scene,
## which the suite catches.
func voice_event(ev: Dictionary, state: GameState, data: DataRepository, cb: Callable) -> void:
	cb.call_deferred({"ok": true, "degraded": false,
		"said": scene(ev, state, data)})

## The authored scene for an event, or a visible marker when the story
## document has no entry for it — never invented text, and never silence.
static func scene(ev: Dictionary, state: GameState, data: DataRepository) -> Variant:
	var id := String(ev.get("event_id", ""))
	var told: Variant = StorySource.scene_of(data, id)
	if not Msg.is_ok(told):
		return told
	# Legacy saves and hand-built test fixtures may carry a title_key whose
	# line still lives in templates.csv; fall back to it before giving up.
	var key := String(ev.get("title_key", ""))
	if key != "":
		var line: Variant = TemplateVoicer.line(data, key, [], state.tick)
		if not (line is String and String(line).begins_with("[missing template")):
			return line
	return "[missing scene: %s]" % id

## The two-part order call: one request returns the
## speaker's narrative and the impacts. Busy or failing degrades — no state
## moves without a validated reply.
func order(text: String, speaker_id: String, report: TickReport, state: GameState,
		data: DataRepository, cb: Callable) -> void:
	if _busy:
		cb.call({"ok": false, "error": "voicer busy", "narrative": "", "actions": [],
			"world": [], "world_rejected": [], "court_reaction": {}, "degraded": true})
		return
	_busy = true
	var p := PromptBuilder.order_prompts(text, speaker_id, report, state, data)
	client.completed.connect(func(ok: bool, raw: String):
		_busy = false
		if not ok:
			cb.call({"ok": false, "error": "couriers unavailable", "narrative": "", "actions": [],
				"world": [], "world_rejected": [], "court_reaction": {}, "degraded": true})
			return
		var out := ResponseValidator.parse_order(raw, data, state)
		out["degraded"] = false
		cb.call(out),
		CONNECT_ONE_SHOT)
	client.request_completion(p["system"], p["user"], String(_config["model_order"]), true)
