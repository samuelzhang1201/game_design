extends SessionTest
## The clock spreads a day's end over frames (time_settle_ms, KERNEL_INTERFACE.md §3.2).

var _ended: Array = []


func before_each() -> void:
	_ended = []
	session.run(&"start_campaign", [45])
	session.kernel.data.balance["time_settle_ms"] = 0.001   # one part a frame, however fast the machine
	session.clock.set_speed(1)


func after_each() -> void:
	session.kernel.data.balance["time_settle_ms"] = 0.0


func _hear(out: Dictionary) -> void:
	_ended.append(int(out["ended"]))


func _step(delta := 0.0) -> void:
	session.clock.step(delta, func() -> bool: return true, _hear)


func test_a_day_ends_over_several_frames_and_is_heard_once() -> void:
	var day := session.kernel.state.absolute_day()
	var revision := session.kernel.revision
	_step(session.kernel.data.bal("time_day_seconds") * 1.25)
	assert_true(session.clock.settling)
	assert_eq(session.clock.day_progress, 1.0, "the map holds the day's last moment")
	assert_eq(session.kernel.revision, revision, "no view redraws half a day")
	var frames := 1
	while session.clock.settling and frames < 100:
		_step(1.0)
		frames += 1
	assert_gt(frames, DayResolution.PHASES.size())
	assert_eq(_ended, [day])
	assert_eq(session.kernel.state.absolute_day(), day + 1)
	assert_almost_eq(session.clock.day_progress, 0.25, 0.001, "the next day goes on from the share left over")


func test_a_day_caught_by_a_stop_still_ends() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	session.clock.set_speed(0)
	var frames := 0
	while session.clock.settling and frames < 100:
		session.clock.settle(_hear)
		frames += 1
	assert_eq(_ended.size(), 1)
	assert_eq(session.clock.day_progress, 0.0)


func test_a_new_reign_drops_the_day_under_way() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	assert_true(session.clock.settling)
	session.run(&"start_campaign", [45])
	assert_false(session.clock.settling)
	assert_eq(session.run(&"advance_day")["ended"], session.kernel.state.absolute_day() - 1, "the new reign's own day")
