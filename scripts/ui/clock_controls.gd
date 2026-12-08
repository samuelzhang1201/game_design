class_name ClockControls
extends RefCounted
## The player's clock gestures, on a session's play clock (PlayClock).

## Space in play (owner 2026-09-30: 空格键可以暂停或者继续游戏): a running
## clock stops, a stopped one runs again at the speed it last ran
## (PlayClock.resume_speed). A held clock stays stopped (PlayClock.set_speed refuses).
static func toggle(clock: PlayClock) -> void:
	clock.set_speed(0 if clock.speed > 0 else clock.resume_speed)
