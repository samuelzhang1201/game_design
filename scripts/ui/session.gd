class_name Session
extends Node
## A session: the UI's end of one running kernel's queues
## (docs/architecture/KERNEL_INTERFACE.md §3). It holds the `Kernel`, the
## play clock and the model seam. It changes no state and decides no
## presentation.
##
## A view finds its session in the scene tree: `Session.of(node)` walks up
## to the nearest node that provides one (`Session.provide`). GameRoot
## provides the game's session; a test or a tool provides its own. Nothing is
## global: two sessions can run side by side.
##
## `send(kind, args, on_reply)` posts a command. `pump()` — once a frame, from
## `_process` — steps the kernel and routes the outbound queue: each reply to
## the callback sent with its command, each event to the handlers `on(kind,
## …)` registered, and a new `kernel.revision` to the `on(&"revision", …)`
## handlers. Nothing is delivered while the kernel is mid-step.
##
## `run(kind, args)` posts, pumps and returns the reply at once. It is for the
## play clock (a day's result decides whether the next day runs), tools and
## tests; a scan keeps every other scripts/ file on `send`
## (tests/kernel/test_kernel_isolation.gd).
##
## The four UI-to-UI notifications below are not the kernel's.

const PROVIDES := &"session"

## A headline for the news bar (NewsTicker, which GameRoot owns).
signal news_published(text: String)
## The TopBar's MENU button asks for the pause menu; GameRoot shows it.
signal menu_requested
## The TopBar's Crown asks for the realm's card in the facts column.
signal realm_card_requested
## An army's order menu asks for its regiment's battle view; GameRoot opens it.
signal battle_view_requested(regiment: String)

## The running kernel.
var kernel: Kernel
## The play clock: speed, holds, the day's progress (PlayClock).
var clock: PlayClock
## Where the pause menu's Save / Load Game keep the campaign. A test's
## session points it into the run's own directory (tests/session_test.gd).
var save_path := "user://save.json"

## Tests only (a test's session turns it on: tests/session_test.gd): every
## `send` pumps at once, so a screen's test can read the state right after a
## click, as before the queues.
## The game itself always pumps once a frame; tests of the queue's own timing
## turn this off (tests/ui/test_game_queue.gd). scripts/ never sets it.
var pump_on_send := false

## Read-only forwards to the kernel, for the views (removed when each view is
## handed the kernel). Writing through them is the write the kernel's seal
## catches.
var state: GameState:
	get: return kernel.state if kernel != null else null
var data: DataRepository:
	get: return kernel.data if kernel != null else null
var engine: TickEngine:
	get: return kernel.engine if kernel != null else null
var current_report: TickReport:
	get: return kernel.current_report if kernel != null else null
var last_error_detail: String:
	get: return kernel.last_error_detail if kernel != null else ""
## The test suite's campaign copier (tests/session_test.gd) goes to the kernel.
var campaign_maker: Callable:
	get: return kernel.campaign_maker
	set(value): kernel.campaign_maker = value

## The model seam (scripts/llm/court_voice.gd).
var __voice: CourtVoice
## Reply callbacks by command id.
var __on_reply: Dictionary = {}
## Handlers by event kind (and &"revision").
var __handlers: Dictionary = {}
var __seen_revision := 0
## LLM parse calls per month are capped (balance: prompt_calls_per_tick).
var __prompts_this_tick := 0
var __prompts_tick := -1


## A session on `repo` (the tables under data/ when null). Everything a view
## may need exists once this returns, before the session enters the tree.
func _init(repo: DataRepository = null) -> void:
	clock = PlayClock.new(self)
	__voice = CourtVoice.new()
	__voice.name = "CourtVoice"
	add_child(__voice)
	if repo == null:
		repo = DataRepository.load_all("res://data")
	assert(repo != null, "data load failed: " + DataRepository.last_error)
	kernel = Kernel.new(repo)


## Marks `node` as the provider of `session` for everything under it.
static func provide(node: Node, session: Session) -> void:
	node.set_meta(PROVIDES, session)

## A new session on `repo`, made a child of `node` and provided on it: how a
## tool's root node gets the session its views find.
static func make_on(node: Node, repo: DataRepository = null) -> Session:
	var s := Session.new(repo)
	s.name = "Session"
	node.add_child(s)
	provide(node, s)
	return s

## The session `node` belongs to: the nearest provider at or above it. During
## the migration away from the `Game` autoload (#508), the autoload is the
## fallback when no provider is found; the last step of B removes it.
static func of(node: Node) -> Session:
	var at := node
	while at != null:
		if at.has_meta(PROVIDES):
			return at.get_meta(PROVIDES)
		at = at.get_parent()
	if node.is_inside_tree():
		return node.get_tree().root.get_node_or_null(^"Game") as Session
	return Engine.get_main_loop().root.get_node_or_null(^"Game") as Session if Engine.get_main_loop() is SceneTree else null

func _process(_delta: float) -> void:
	pump()


# --- The queues ---------------------------------------------------------------

## Posts a command; `on_reply` gets its reply after the step that runs it,
## unless its object has been freed by then.
func send(kind: StringName, args: Array = [], on_reply := Callable()) -> int:
	var id := kernel.post(kind, args)
	if on_reply.is_valid():
		__on_reply[id] = [on_reply, on_reply.get_object_id()]
	if pump_on_send:
		pump()
	return id

## Posts a command and waits for its reply: `var out: T = await session.ask(kind,
## args)`. The reply comes on the next frame: the step runs then.
## The caller is a coroutine from here on: whatever it does after the await
## runs a frame later, and only if its node still exists.
func ask(kind: StringName, args: Array = []) -> Variant:
	var box := {}
	send(kind, args, func(reply: Variant) -> void: box["reply"] = reply)
	while not box.has("reply"):
		await get_tree().process_frame
		if not box.has("reply"):
			pump()   # this frame's pump may not have run yet: the reply is due now
	return box["reply"]

## Posts a command, pumps, and returns its reply. The play clock, tools and
## tests only (see the header).
func run(kind: StringName, args: Array = []) -> Variant:
	var id := kernel.post(kind, args)
	return pump().get(id)

## Tests and tools only: a new kernel on `repo` (a test's tuned data), with
## no reign; the campaign maker carries over. Replies still owed by the old
## kernel are dropped.
func use_data(repo: DataRepository) -> void:
	var maker := kernel.campaign_maker
	kernel = Kernel.new(repo)
	kernel.campaign_maker = maker
	__on_reply.clear()
	__seen_revision = 0

## Tests and tools only: runs `edit(state)` inside a kernel step (the
## `fixture` command), so a test's arrangement is a kernel write like any
## other. With no `edit`, the views just redraw. Returns what `edit` returned.
func fixture(edit := Callable()) -> Variant:
	return run(&"fixture", [edit])

## Steps the kernel if anything waits, then delivers what came out. Returns
## the replies by id.
func pump() -> Dictionary:
	if kernel == null:
		return {}
	if kernel.has_pending():
		kernel.step()
	var replies := {}
	for m: Dictionary in kernel.drain_outbox():
		var id := int(m["id"])
		if id != 0:
			replies[id] = m["reply"]
			if m["kind"] == &"resolve_battle_decision":
				clock.decision_answered(m["reply"])
			var entry: Array = __on_reply.get(id, [])
			__on_reply.erase(id)
			# a reply whose caller was freed meanwhile goes nowhere
			if not entry.is_empty() and __alive(entry):
				(entry[0] as Callable).call(m["reply"])
		else:
			__event(m["kind"], m["payload"])
	if kernel.revision != __seen_revision:
		__seen_revision = kernel.revision
		__deliver(&"revision", [])
	return replies

## Registers `handler` for an event kind, or &"revision". A handler whose
## object is freed is dropped: it is kept with its object's instance id, which
## is checked before each call (a freed lambda's Callable still reads valid).
func on(kind: StringName, handler: Callable) -> void:
	var list: Array = __handlers.get(kind, [])
	for entry: Array in list:
		if entry[0] == handler:
			return
	list.append([handler, handler.get_object_id()])
	__handlers[kind] = list

## Unregisters `handler`.
func off(kind: StringName, handler: Callable) -> void:
	var list: Array = __handlers.get(kind, [])
	for i in range(list.size() - 1, -1, -1):
		if list[i][0] == handler:
			list.remove_at(i)

## How many live handlers `kind` has (tests).
func handler_count(kind: StringName) -> int:
	return (__handlers.get(kind, []) as Array).filter(__alive).size()

static func __alive(entry: Array) -> bool:
	var oid: int = entry[1]
	return (oid == 0 or is_instance_id_valid(oid)) and (entry[0] as Callable).is_valid()

func __deliver(kind: StringName, args: Array) -> void:
	var list: Array = __handlers.get(kind, [])
	for entry: Array in list.duplicate():
		if __alive(entry):
			(entry[0] as Callable).callv(args)
		else:
			list.erase(entry)

## The kernel's events. The clock's part comes first (a decision holds it, an
## engine error holds it, a reign resets it), then the registered handlers.
func __event(kind: StringName, payload: Variant) -> void:
	match kind:
		&"decision":
			clock.set_deciding(not (payload as Dictionary).is_empty())
		&"day_stopped":
			clock.hold("simulation_error")
		&"reign_began":
			clock.reset()
			__voice.reset()
			__prompts_this_tick = 0
			if state != null and String(payload) == "loaded" and state.resume_speed > 0:
				# A loaded reign opens stopped; Space resumes at its saved speed.
				clock.set_resume_speed(state.resume_speed)
	__deliver(kind, [] if payload == null else [payload])


# --- Campaign helpers -----------------------------------------------------------

## Writes the campaign to `path` with the clock's resume speed; `on_reply`
## gets whether it was written.
func save_campaign(path: String, on_reply := Callable()) -> int:
	return send(&"save_campaign", [path, clock.resume_speed], on_reply)

## Headlines are UI to UI: empty ones are dropped.
func publish_news(text: String) -> void:
	if text.strip_edges() == "":
		return
	news_published.emit(text)


# --- The model ------------------------------------------------------------------

## Voices a pending event's scene through the Voicer (Voicer.voice_event).
func voice_event_scene(ev: Dictionary, cb: Callable) -> void:
	__voice.voicer().voice_event(ev, state, data, cb)

## Test-only seam: a fake client for the voicer (CourtVoice.use_client).
func use_client_for_tests(fake: Node) -> void:
	__voice.use_client(fake)

## A typed order: ONE model call (invariant 8). The words heard and the
## model's answer go to the kernel as commands (`hear`, `apply_order`).
## `speaker_hint`: the character the player faces; `audience`: everyone the
## words reach (empty: whoever is at the player's location). `cb` gets {ok,
## executed, rejected, error, refusal ("prompt_cap" when the month's typed
## orders are spent), ledger, world_effects, world_rejected, reply:
## {speaker_id, text, absent}}; CourtWords and Words write the words.
func submit_free_text(text: String, cb: Callable, speaker_hint: String = "",
		audience: Array = []) -> void:
	if __prompts_tick != state.tick:
		__prompts_tick = state.tick
		__prompts_this_tick = 0
	if __prompts_this_tick >= int(data.bal("prompt_calls_per_tick")):
		cb.call({"ok": false, "executed": [], "rejected": [], "error": "", "refusal": "prompt_cap"})
		return
	__prompts_this_tick += 1
	var heard_by := CourtSpeech.listeners(data, state, audience)
	run(&"hear", ["you", text, heard_by])
	# One call, two parts (spec 2026-09-09 §4): the engine picks who answers
	# BEFORE the call so the model speaks in one persona.
	var speaker := CourtSpeech.speaker_for(data, state, text, speaker_hint, heard_by)
	__voice.voicer().order(text, speaker, current_report, state, data,
		func(res: Dictionary):
			if not res["ok"]:
				cb.call({"ok": false, "executed": [], "rejected": [], "error": res["error"]})
				return
			var out: Dictionary = run(&"apply_order", [res["actions"], res["world"], res["court_reaction"]])
			var result := {"ok": true, "executed": out["executed"], "rejected": out["rejected"],
				"error": "", "ledger": out["ledger"], "world_effects": out["world_effects"],
				"world_rejected": out["world_rejected"]}
			var narrative := String(res.get("narrative", ""))
			if CourtSpeech.addressed_absent(state, res["court_reaction"], heard_by):
				# The player named someone who is NOT here (user ruling
				# 2026-08-30): the herald's note replaces the model's voice.
				result["reply"] = {"speaker_id": "", "text": "", "absent": true}
			elif narrative != "":
				run(&"hear", [speaker, narrative, heard_by])
				result["reply"] = {"speaker_id": speaker, "text": narrative, "absent": false}
			cb.call(result))
