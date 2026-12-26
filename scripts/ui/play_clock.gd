class_name PlayClock
extends RefCounted
## The play clock: the player's pacing, kept outside the
## kernel because the simulation never sees a second (invariant 2). It holds
## the speed, the holds and the days banked toward the next one, and
## runs whole days by posting `advance_day` to the kernel (Session.run) — the
## one place the UI advances time. Each session owns one (`Session.clock`); GameRoot
## steps it each frame while time may run; what a finished day means for the
## player (its news, its letters, the month's report) is ShellDay's, handed
## in as `on_day`.

## The session whose kernel this clock advances.
var __session: Session
## The day under way: the frame's share runs a part of it at a time (Session.frame_share).
var __day := FrameWork.new(FrameWork.For.DAY, __run_part)
var __on_day := Callable()

func _init(session: Session) -> void:
	__session = session

## The speed changed: 0 paused, 1, 2 or 4.
signal speed_changed(speed: int)
## The clock was held still, or let go.
signal held_changed(held: bool)

## 0 is paused, 1 a day per time_day_seconds, 2 and 4 that many times faster.
var speed: int:
	get: return __speed
var __speed := 0
## The speed a stopped clock resumes at (the Space bar, ClockControls.toggle):
## the last one that ran, 1 before any. Kept with a day the save interrupted.
var resume_speed: int:
	get: return __resume_speed
var __resume_speed := 1
## The share of the current day already gone, 0..1: the bank itself. The 3D
## map draws the marches, the couriers and the light from it, so a stop and a
## change of speed leave it where it stands. Presentation only.
var day_progress: float:
	get: return clampf(__banked, 0.0, 1.0)
## Who holds the clock still ("ledger", "war_room", "recruitment",
## "battle_decision", "story_event", "simulation_error"): while anyone does, nothing starts it.
var __holders: Dictionary = {}
## Whether anyone holds the clock still.
var held: bool:
	get: return not __holders.is_empty()
var __held_said := false
## Whether a battle decision is pending (the kernel's `decision` event).
var __deciding := false

## The days banked toward the next one: the share of the day already gone. Past 1
## while a long frame catches up or a day settles longer than expected, and a
## little under 0 when one settled sooner (__run_part). In days, not seconds, so a
## change of speed changes only how fast it grows.
var __banked := 0.0
## Whether a day is being run a part at a time (__run_part): the state is between
## two days, so what draws it live waits, while the day goes on on the map
## (Map3DGameView.settling).
var settling: bool:
	get: return __settling
var __settling := false
## Whether the day under way spends a banked day (one resumed after a decision does not).
var __spends := false
## Whether the last day begun stopped short.
var __stopped_short := false
## Real seconds the day under way has settled for, and the last one took: the
## next begins that much before its end, so it is done as the day is.
var __settled_s := 0.0
var __settle_takes_s := 0.0
## The couriers already said to set out (by id), in the reign `__said_state`.
var __said_set_out := 0
var __said_state: GameState

## Days run in one frame at most: a long frame catches up this far and no further.
const MAX_DAYS_PER_FRAME := 8
## A day begins to settle earlier than its end by this many times what the last one took:
## done a little early nothing waits, done late the pieces stand at the day's end.
const LEAD := 1.25
## The most of a day that may be, whatever the last one took.
const MAX_LEAD := 0.5

## `day_progress` unclamped: it runs on through a day's end, so what turns round
## with the day (the sun) never stops or steps back.
func banked() -> float:
	return __banked

## Sets the banked days outright (tests driving a catch-up).
func set_banked(days: float) -> void:
	__banked = days

## The day starts again at its dawn, and nothing banked runs behind it.
func forget_banked() -> void:
	__banked = 0.0
	__spends = false

## One frame of play. `may_run` is asked again before every day (a day's news
## can open a report that must stop the next one); `on_day(out)` gets each
## completed day's result (the kernel's advance_day). A due day begins here and is run by the
## frame's share, over as many frames as it needs, a pause or a menu meanwhile or not; with no
## share it is run whole at once. A day that stops short (a decision, an error) forgets the bank
## and ends the frame.
func step(delta: float, may_run: Callable, on_day: Callable) -> void:
	var days_per_s := float(__speed) / maxf(__session.kernel.data.bal("time_day_seconds"), 0.001)
	if settling:
		__settled_s += delta
	else:
		__say_couriers_setting_out()
	if __spends if settling else __session.kernel.state.day_resolution == null:
		__banked += delta * days_per_s
		if settling:
			__banked = minf(__banked, 2.0)   # a day slower to settle than to pass leaves one behind it, no more
	__on_day = on_day
	var steps := 0
	var due := 1.0 - minf(__settle_takes_s * LEAD * days_per_s, MAX_LEAD)
	while not settling and (__banked >= due or __session.kernel.state.day_resolution != null) \
			and steps < MAX_DAYS_PER_FRAME and __speed > 0 and may_run.call():
		__settling = true
		__settled_s = 0.0
		__spends = __session.kernel.state.day_resolution == null
		__stopped_short = false
		steps += 1
		FrameShare.soon(__session.frame_share, __day)
		if __stopped_short:
			return

## Runs one part of the day under way; true when the day completed and `on_day` heard it, or stopped
## short. Only a completed day spends the bank: one done before its time leaves it that much under 0,
## so no day is shorter for it.
func __run_part() -> bool:
	var out: DayReply = __session.run(&"advance_day", [1])
	if out.status == Progress.RUNNING:
		return false
	__settling = false
	if out.status != Progress.COMPLETE:
		__stopped_short = true
		forget_banked()
		return true
	if __speed > 0:   # one a stop caught took no time on the clock
		__settle_takes_s = __settled_s
	if __spends:
		__banked -= 1.0
	__on_day.call(out)
	return true

## A courier sets out as the clock starts the day he rides,
## so the news says so now — not at the day's
## end, when a one-day courier is already delivering. A decree's couriers are
## said as one line (CourierNews.news); a new reign counts afresh.
func __say_couriers_setting_out() -> void:
	if __said_state != __session.kernel.state:
		__said_state = __session.kernel.state
		__said_set_out = 0
	var leaving := CourierSystem.setting_out(__session.kernel.data, __session.kernel.state, __said_set_out)
	for said: Dictionary in CourierNews.news(__session.kernel.data, leaving):
		__session.publish_news(said)
	for e: Dictionary in leaving:
		__said_set_out = maxi(__said_set_out, int(e["courier"]))


# --- Speed and holds -----------------------------------------------------------

func __allowed() -> Array:
	return [1, int(__session.kernel.data.bal("time_speed_fast")), int(__session.kernel.data.bal("time_speed_faster"))]

## Sets the speed. False when refused: a speed not in the table, or a start
## while the clock is held (nothing starts a held clock).
func set_speed(value: int) -> bool:
	if value != 0 and not value in __allowed():
		return false
	if value > 0 and held:
		return false
	if value > 0:
		__resume_speed = value
	if __speed == value:
		return true
	__speed = value
	if value == 0 and __banked >= 1.0:
		# The day under way keeps its share; whole days a long frame banked
		# would all run in a burst once play goes on.
		forget_banked()
	speed_changed.emit(value)
	return true

## The speed a stopped clock resumes at; a load restores the saved one.
func set_resume_speed(value: int) -> void:
	if value in __allowed():
		__resume_speed = value

func set_day_progress(share: float) -> void:
	__banked = clampf(share, 0.0, 1.0)

## Holds the clock still (stopping it) on behalf of `who`. Letting go starts
## nothing; the player does.
func hold(who: String) -> void:
	set_speed(0)
	__holders[who] = true
	__say_held()

## Lets go of `who`'s hold. False when refused: "battle_decision" stays held
## while a decision is pending. `force` lets go of every hold except a
## pending decision's.
func release(who: String, force := false) -> bool:
	if force:
		__holders.clear()
		if __deciding:
			__holders["battle_decision"] = true
			set_speed(0)
		__say_held()
		return true
	if who == "battle_decision" and __deciding:
		return false
	__holders.erase(who)
	__say_held()
	return true

## Whether `who` holds the clock now.
func is_holding(who: String) -> bool:
	return __holders.has(who)

## The kernel's `decision` event (through the session): a pending decision holds the
## clock, none lets go; either way the day restarts at its dawn.
func set_deciding(deciding: bool) -> void:
	__deciding = deciding
	forget_banked()
	if deciding:
		hold("battle_decision")
	else:
		release("battle_decision")

## A decision the player answered (Kernel `resolve_battle_decision`'s reply):
## an accepted answer leaves the clock stopped; a face-off's notice runs it on
## at the remembered speed.
func decision_answered(reply: DecisionReply) -> void:
	if reply.status != DecisionReply.ACCEPTED:
		return
	forget_banked()
	set_speed(0)
	if reply.is_encounter():
		set_speed(__resume_speed)

## A new reign, a load or a restart: stopped, unheld, nothing banked.
func reset() -> void:
	__settling = false
	__day.drop()
	forget_banked()
	set_speed(0)
	release("", true)

func __say_held() -> void:
	if __held_said == held:
		return
	__held_said = held
	held_changed.emit(held)
