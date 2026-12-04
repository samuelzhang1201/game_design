class_name PlayClock
extends RefCounted
## The play clock (owner 2026-09-13): banks the frame's real seconds and runs
## whole days through the kernel (Game.advance_day) — the one place the UI
## advances time. GameRoot owns one and steps it each frame while time may
## run; what a finished day means for the player (its news, its letters, the
## month's report) is GameRoot's, handed in as `on_day`.

## The real seconds banked toward the next day.
var __banked := 0.0
## The couriers already said to set out (by id), in the reign `__said_state`.
var __said_set_out := 0
var __said_state: GameState

## Days run in one frame at most: a long frame catches up this far and no further.
const MAX_DAYS_PER_FRAME := 8

func banked() -> float:
	return __banked

## Sets the banked seconds outright (tests driving a catch-up).
func set_banked(seconds: float) -> void:
	__banked = seconds

## A stop banks no time (final review M6): whatever was banked is forgotten.
func forget_banked() -> void:
	__banked = 0.0

## One frame of play. `may_run` is asked again before every day (a day's news
## can open a report that must stop the next one); `on_day(out)` gets each
## completed day's Game.advance_day result. A day that stops short (a
## decision, an error) forgets the bank and ends the frame.
func step(delta: float, may_run: Callable, on_day: Callable) -> void:
	__say_couriers_setting_out()
	var per_day := maxf(Game.data.bal("time_day_seconds") / float(Game.clock_speed), 0.001)
	if Game.state.day_resolution.is_empty():
		__banked += delta
	var steps := 0
	while (__banked >= per_day or not Game.state.day_resolution.is_empty()) and steps < MAX_DAYS_PER_FRAME \
			and Game.clock_speed > 0 and may_run.call():
		if Game.state.day_resolution.is_empty():
			__banked -= per_day
		steps += 1
		var out := Game.advance_day()
		if out["status"] != "complete":
			__banked = 0.0
			Game.set_day_progress(0.0)
			break
		on_day.call(out)
	Game.set_day_progress(clampf(__banked / per_day, 0.0, 1.0) if Game.state.day_resolution.is_empty() else 0.0)

## A courier sets out as the clock starts the day he rides (owner 2026-10-02:
## 收到命令-》游戏开始信使出发), so the news says so now — not at the day's
## end, when a one-day courier is already delivering. A decree's couriers are
## said as one line (CourierSystem.news); a new reign counts afresh.
func __say_couriers_setting_out() -> void:
	if __said_state != Game.state:
		__said_state = Game.state
		__said_set_out = 0
	var leaving := CourierSystem.setting_out(Game.data, Game.state, __said_set_out)
	for line: String in CourierSystem.news(Game.data, leaving):
		Game.publish_news(line)
	for e: Dictionary in leaving:
		__said_set_out = maxi(__said_set_out, int(e["courier"]))
