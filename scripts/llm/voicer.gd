class_name Voicer
extends Node

# One call to the model at a time: each attaches a one-shot listener to
# client.completed, so of two in flight one completed() would answer both, the
# other's words with it. A call made while another is out waits in __queue, and
# each cb fires exactly once. A second typed order is refused instead of
# waiting: the screens wait for one answer before they send the next line.
var client: Node  # OpenAIClient or a test fake with the same surface
var _config: Dictionary
var __queue: Array[Callable] = []   ## the calls not yet answered, the first of them sent
var __ordering := false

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
func voice_event(event: PendingEvent, state: GameState, data: DataRepository, cb: Callable) -> void:
	cb.call_deferred({"ok": true, "degraded": false,
		"said": scene(event, state, data)})

## The authored scene for an event, or a visible marker when the story
## document has no entry for it — never invented text, and never silence.
static func scene(event: PendingEvent, state: GameState, data: DataRepository) -> Variant:
	var told: Variant = StorySource.scene_of(data, event.event_id)
	if not Msg.is_ok(told):
		return told
	# Legacy saves and hand-built test fixtures may carry a title_key whose
	# line still lives in templates.csv; fall back to it before giving up.
	if event.title_key != "":
		var line: Variant = TemplateVoicer.line(data, event.title_key, [], state.tick)
		if not (line is String and String(line).begins_with("[missing template")):
			return line
	return "[missing scene: %s]" % event.event_id

## The two-part order call: one request returns the
## speaker's narrative and the impacts. Busy or failing degrades — no state
## moves without a validated reply. `cb` gets a CourtAnswer.
func order(text: String, speaker_id: String, state: GameState,
		data: DataRepository, cb: Callable) -> void:
	if __ordering:
		cb.call(CourtAnswer.refused("voicer busy"))
		return
	__ordering = true
	var p := PromptBuilder.order_prompts(text, speaker_id, state, data)
	__ask(p, "model_order", func(ok: bool, raw: String) -> void:
		__ordering = false
		cb.call(ResponseValidator.parse_order(raw, data, state) if ok else CourtAnswer.refused("couriers unavailable")))


## Both speeches of a council debate in one call. `cb` gets a DebateLines, or null when no
## usable reply came: the template lines stand then.
func debate(quarrel: CouncilDebate, state: GameState, data: DataRepository, cb: Callable) -> void:
	__ask(PromptBuilder.debate_prompts(quarrel, state, data), "model_voice", func(ok: bool, raw: String) -> void:
		cb.call(ResponseValidator.parse_debate(raw, data) if ok else null))


## One call to the model of `tier` (a key of the config); `on_reply` gets whether it came, and it.
func __ask(prompts: Dictionary, tier: String, on_reply: Callable) -> void:
	__queue.append(func() -> void:
		client.completed.connect(func(ok: bool, raw: String) -> void:
			__queue.pop_front()
			if not __queue.is_empty():
				__queue[0].call()
			on_reply.call(ok, raw),
			CONNECT_ONE_SHOT)
		client.request_completion(prompts["system"], prompts["user"], String(_config[tier]), true))
	if __queue.size() == 1:
		__queue[0].call()
