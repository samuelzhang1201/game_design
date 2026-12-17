extends SessionTest
## PlayClock's day (docs/architecture/KERNEL_INTERFACE.md §3.2): a pause and a
## change of speed leave the day, and all the map draws from it, where it stands.

var _day_s := 0.0


func before_each() -> void:
	session.run(&"start_campaign", [7])
	_day_s = session.kernel.data.bal("time_day_seconds")


func after_each() -> void:
	session.run(&"restart")


func _run(seconds: float) -> void:
	session.clock.step(seconds, func() -> bool: return true, func(_out: Dictionary) -> void: pass)


## Where a piece on a 100 m march today is drawn now.
func _piece_at() -> float:
	return Map3DUnits.along_day({"from": Vector2.ZERO, "to": Vector2(100.0, 0.0), "s0": 0.0},
		session.clock.day_progress).x


func test_a_piece_on_the_march_stands_still_on_a_pause_and_a_resume() -> void:
	session.clock.set_speed(1)
	_run(_day_s * 0.6)
	assert_almost_eq(_piece_at(), 60.0, 0.001)
	session.clock.set_speed(0)
	assert_almost_eq(_piece_at(), 60.0, 0.001, "paused where it was")
	session.clock.set_speed(1)
	_run(0.0)
	assert_almost_eq(_piece_at(), 60.0, 0.001, "resumed from there")
	_run(_day_s * 0.2)
	assert_almost_eq(_piece_at(), 80.0, 0.001, "and walks on")


func test_a_hold_keeps_the_days_share() -> void:
	session.clock.set_speed(1)
	_run(_day_s * 0.6)
	session.clock.hold("war_room")
	session.clock.release("war_room")
	assert_almost_eq(_piece_at(), 60.0, 0.001)


func test_a_change_of_speed_moves_no_piece_and_runs_no_day() -> void:
	var day := session.kernel.state.absolute_day()
	session.clock.set_speed(1)
	_run(_day_s * 0.6)
	for speed: int in [4, 2, 1]:
		session.clock.set_speed(speed)
		_run(0.0)
		assert_almost_eq(_piece_at(), 60.0, 0.001, "at speed %d" % speed)
	session.clock.set_speed(0)
	session.clock.set_speed(4)
	_run(_day_s / 4.0 * 0.2)
	assert_almost_eq(_piece_at(), 80.0, 0.001, "a fifth of a day at 4x is a fifth of the way")
	assert_eq(session.kernel.state.absolute_day(), day)


## The guard behind the rule: days banked by a long frame never run in a burst
## after the stop.
func test_a_stop_forgets_whole_days_banked() -> void:
	var day := session.kernel.state.absolute_day()
	session.clock.set_speed(1)
	session.clock.set_banked(3.5)
	session.clock.set_speed(0)
	assert_eq(session.clock.banked(), 0.0)
	session.clock.set_speed(1)
	_run(0.0)
	assert_eq(session.kernel.state.absolute_day(), day)
