class_name Session
extends Node
## A session: the UI's end of one running kernel's queues
## (docs/architecture/KERNEL_INTERFACE.md §3). It holds the `Kernel`, the
## play clock and the model seam. It changes no state and decides no
## presentation.
##
## A view finds its session in the scene tree: `Session.of(node)` walks up
## to the nearest node that provides one (`Session.provide`). GameRoot
## provides the game's session; a test (tests/session_test.gd) or a tool
## (`make_on`) provides its own. Nothing is global: two sessions can run side
## by side.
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
## (tests/kernel/test_kernel_access.gd).
##
## The four UI-to-UI notifications below are not the kernel's.

const PROVIDES := &"session"

## A headline for the news bar (NewsTicker, which GameShell owns): a message (Msg),
## worded by whoever shows it, so it follows a change of language.
signal news_published(said: Dictionary)
## The TopBar's MENU button asks for the pause menu; GameRoot shows it.
signal menu_requested
## The TopBar's Crown asks for the realm's card in the facts column.
signal realm_card_requested
## An army's order menu asks for its regiment's battle view; ShellBattles opens it.
signal battle_view_requested(regiment: String)

## The running kernel.
var kernel: Kernel
## The play clock: speed, holds, the day's progress (PlayClock).
var clock: PlayClock
## What is left of each frame, shared out (GameRoot makes it); null under a tool or a test without
## one, where such work is done at once.
var frame_share: FrameShare
## The day a headline published now is dated (NewsDate.day): ShellDay pins the
## day that ended while it tells what that day's end brought; -1 otherwise.
var news_day := -1
## The title's last frame, kept as the reign begins for TableLanding (MainMenu
## sets it as its sweep ends; GameRoot takes it once, after the switch).
var landing_frame: Texture2D
## The title's live map, handed to the reign's first screen
## (TitleRealm.hand_over / take_handed); null once taken.
var handed_map: Map3DView
## Where the pause menu's Save / Load Game keep the campaign. A test's
## session points it into the run's own directory (tests/session_test.gd).
var save_path := "user://save.json"
## What the ministers have to explain of the king's orders (OrderLessons), oldest first, until a talk
## has said it (take_lessons). Not saved.
var __untold: Array[OrderLessons.Said] = []


## The answer to a typed order; refused where no answer came, or the month's orders are spent.
class OrderReply:
	extends Answer

	## What the kernel did; null when refused.
	var done: OrderPipeline.Done = null
	## Who answers, and what; null when nobody does.
	var said: CourtWords.Line = null


	static func none(why: Variant) -> OrderReply:
		var reply := OrderReply.new()
		reply.error = why
		return reply


## Tests only (a test's session turns it on: tests/session_test.gd): every
## `send` pumps at once, so a screen's test can read the state right after a
## click.
## The game itself always pumps once a frame; tests of the queue's own timing
## turn this off (tests/ui/test_game_queue.gd). scripts/ never sets it.
var pump_on_send := false

## The model seam (scripts/llm/court_voice.gd).
var __voice: CourtVoice
## Reply callbacks by command id.
var __on_reply: Dictionary = {}
## Handlers by event kind (and &"revision").
var __handlers: Dictionary = {}
var __seen_revision := 0
## Typed words sent to the model per month are capped (balance: prompt_calls_per_tick).
var __prompts_this_tick := 0
var __prompts_tick := -1
## The model's words for the council debate of day `__debate_day`, null before they come; whether
## they are asked for, and who waits for them ([callback, its object's id]).
var __debate_day := -1
var __debate_lines: DebateLines
var __debate_asked := false
var __debate_waits: Array = []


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

## The session `node` belongs to: the nearest provider at or above it, or
## null when there is none. There is no global session to fall back on: a view
## outside every provider's subtree has no session.
static func of(node: Node) -> Session:
	var at := node
	while at != null:
		if at.has_meta(PROVIDES):
			return at.get_meta(PROVIDES)
		at = at.get_parent()
	return null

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

## The kernel's events. The clock's part comes first (a decision holds it, a
## kernel error holds it, a reign resets it), then the registered handlers.
func __event(kind: StringName, payload: Variant) -> void:
	match kind:
		&"decision":
			clock.set_deciding(not (payload as Dictionary).is_empty())
		&"day_stopped":
			clock.hold("simulation_error")
		&"order_explained":
			__untold.append(payload)
		&"reign_began":
			clock.reset()
			__voice.reset()
			__prompts_this_tick = 0
			__untold.clear()
			__forget_debate(-1)
			if kernel.state != null and String(payload) == "loaded" and kernel.state.resume_speed > 0:
				# A loaded reign opens stopped; Space resumes at its saved speed.
				clock.set_resume_speed(kernel.state.resume_speed)
	__deliver(kind, [] if payload == null else [payload])


## Hands over what the ministers have to explain, once: the lessons of whoever `speaks` (an id ->
## bool) lets speak now, the oldest first.
func take_lessons(speaks: Callable) -> Array[OrderLessons.Said]:
	var out: Array[OrderLessons.Said] = []
	for lesson in __untold.duplicate():
		if speaks.call(lesson.speaker):
			out.append(lesson)
			__untold.erase(lesson)
	return out


# --- Campaign helpers -----------------------------------------------------------

## Writes the campaign to `path` with the clock's resume speed; `on_reply`
## gets whether it was written.
func save_campaign(path: String, on_reply := Callable()) -> int:
	return send(&"save_campaign", [path, clock.resume_speed], on_reply)

## Headlines are UI to UI: empty ones are dropped.
func publish_news(said: Dictionary) -> void:
	if Msg.is_ok(said):
		return
	news_published.emit(said)


# --- The model ------------------------------------------------------------------

## Voices a pending event's scene through the Voicer (Voicer.voice_event).
func voice_event_scene(event: PendingEvent, cb: Callable) -> void:
	__voice.voicer().voice_event(event, kernel.state, kernel.data, cb)

## The words of a council debate, from one model call for both voices, which every opening of
## its scene shares while the game runs. `cb` gets a DebateLines, or null when none came
## (offline, a bad reply): the scene has its template lines. The call is not one of the
## month's typed words: a debate has one, and the council rests between debates.
func voice_debate(debate: CouncilDebate, cb: Callable) -> void:
	if __debate_day != debate.since_day:
		__forget_debate(debate.since_day)
	if __debate_lines != null:
		cb.call(__debate_lines)
		return
	__debate_waits.append([cb, cb.get_object_id()])
	if __debate_asked:
		return
	__debate_asked = true
	var day := debate.since_day
	__voice.voicer().debate(debate, kernel.state, kernel.data, func(lines: DebateLines) -> void:
		if day != __debate_day:
			return
		__debate_asked = false
		__debate_lines = lines
		var waits := __debate_waits
		__debate_waits = []
		for entry: Array in waits:
			if __alive(entry):
				(entry[0] as Callable).call(lines))


## Makes ready for the debate of `day`, -1 for none.
func __forget_debate(day: int) -> void:
	__debate_day = day
	__debate_lines = null
	__debate_asked = false
	__debate_waits = []

## Test-only seam: a fake client for the voicer (CourtVoice.use_client).
func use_client_for_tests(fake: Node) -> void:
	__voice.use_client(fake)

## A typed order: ONE model call (invariant 8). The words heard and the
## model's answer go to the kernel as commands (`hear`, `apply_order`).
## `speaker_hint`: the character the player faces; `audience`: everyone the
## words reach (empty: whoever is at the player's location). `cb` gets an OrderReply.
func submit_free_text(text: String, cb: Callable, speaker_hint: String = "",
		audience: Array = []) -> void:
	if __prompts_tick != kernel.state.tick:
		__prompts_tick = kernel.state.tick
		__prompts_this_tick = 0
	if __prompts_this_tick >= int(kernel.data.bal("prompt_calls_per_tick")):
		cb.call(OrderReply.none(Msg.make("ui.court.prompt_cap")))
		return
	__prompts_this_tick += 1
	var heard_by := CourtSpeech.listeners(kernel.data, kernel.state, audience)
	run(&"hear", ["you", text, heard_by])
	# One call, two parts: the kernel picks who answers
	# BEFORE the call so the model speaks in one persona.
	var speaker := CourtSpeech.speaker_for(kernel.data, kernel.state, text, speaker_hint, heard_by)
	var event_id := PendingEvent.id_of(kernel.state.pending_event)
	__voice.voicer().order(text, speaker, kernel.state, kernel.data,
		func(answer: CourtAnswer) -> void:
			if answer.error != "":
				cb.call(OrderReply.none(answer.error))
				return
			var result := OrderReply.new()
			answer.event_id = event_id
			result.done = run(&"apply_order", [answer])
			if CourtSpeech.addressed_absent(kernel.state, answer.addressed, heard_by):
				# The player named someone who is NOT here:
				# the herald's note replaces the model's voice.
				result.said = CourtWords.nobody_here(kernel.data, kernel.state)
			elif answer.narrative != "":
				run(&"hear", [speaker, answer.narrative, heard_by])
				result.said = CourtWords.said_by(kernel.state, speaker, answer.narrative)
			cb.call(result))
