class_name ClockControls
extends RefCounted
## The player's clock gestures, built on the kernel's clock (Game.set_clock_speed).

## Space in play (owner 2026-09-30: 空格键可以暂停或者继续游戏): a running
## clock stops, a stopped one runs again at the speed it last ran
## (Game.clock.resume_speed). A held clock stays stopped (Game.set_clock_speed refuses).
static func toggle() -> void:
	Game.clock.set_speed(0 if Game.clock.speed > 0 else Game.clock.resume_speed)
