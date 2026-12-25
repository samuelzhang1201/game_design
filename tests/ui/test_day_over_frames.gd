extends SessionTest
## The clock spreads a day's end over frames (FrameShare, KERNEL_INTERFACE.md §3.2).

var _ended: Array = []


func before_each() -> void:
	_ended = []
	session.run(&"start_campaign", [45])
	session.kernel.data.balance["frame_share_ms"] = 6.0
	session.frame_share = autofree(FrameShare.new(session.kernel.data))
	session.frame_share.steps_a_frame = 1   # one part a frame, however fast the machine
	session.clock.set_speed(1)


func after_each() -> void:
	session.kernel.data.balance["frame_share_ms"] = 0.0
	session.frame_share = null


func _hear(out: DayReply) -> void:
	_ended.append(out.ended)


func _step(delta := 0.0) -> void:
	session.clock.step(delta, func() -> bool: return true, _hear)
	session.frame_share.share_out()


func test_a_day_ends_over_several_frames_and_is_heard_once() -> void:
	var day := session.kernel.state.absolute_day()
	var revision := session.kernel.revision
	_step(session.kernel.data.bal("time_day_seconds") * 1.25)
	assert_true(session.clock.settling)
	assert_eq(session.clock.day_progress, 1.0, "the pieces are at the day's end")
	assert_eq(session.kernel.revision, revision, "no view redraws half a day")
	var frames := 1
	while session.clock.settling and frames < 100:
		_step(0.0)
		frames += 1
	assert_gt(frames, DayResolution.PHASES.size())
	assert_eq(_ended, [day])
	assert_eq(session.kernel.state.absolute_day(), day + 1)
	assert_almost_eq(session.clock.day_progress, 0.25, 0.001, "the next day goes on from the share left over")


## Steps until the day under way has ended; the frames it took.
func _settle(delta: float) -> int:
	var frames := 0
	while session.clock.settling and frames < 100:
		_step(delta)
		frames += 1
	return frames


func test_the_day_runs_on_while_it_settles() -> void:
	var day_s := session.kernel.data.bal("time_day_seconds")
	_step(day_s)
	var before := session.clock.banked()
	_step(day_s * 0.001)
	assert_true(session.clock.settling)
	assert_almost_eq(session.clock.banked(), before + 0.001, 1e-6, "time does not stop for it")


func test_the_next_day_settles_ahead_and_is_done_as_it_ends() -> void:
	var day_s := session.kernel.data.bal("time_day_seconds")
	var frame := day_s * 0.002
	_step(day_s)
	var took := _settle(frame) * 0.002
	_step(day_s * (1.0 - took * PlayClock.LEAD - 0.01) - session.clock.banked() * day_s)
	assert_false(session.clock.settling, "not before its time")
	while not session.clock.settling:
		_step(frame)
	assert_lt(session.clock.banked(), 1.0, "begun before the day's end")
	_settle(frame)
	assert_eq(_ended.size(), 2)
	assert_almost_eq(session.clock.banked(), 0.0, took * (PlayClock.LEAD - 1.0) + 0.01, "and done as it ended")


func test_a_day_slower_to_settle_than_to_pass_leaves_one_day_behind_it() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	for i in 5:
		_step(session.kernel.data.bal("time_day_seconds"))
	assert_true(session.clock.settling)
	assert_eq(session.clock.banked(), 2.0)


func test_a_day_put_back_to_its_dawn_while_it_settles_owes_nothing() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	session.clock.forget_banked()
	_settle(0.0)
	assert_eq(session.clock.banked(), 0.0)


func test_a_day_caught_by_a_stop_still_ends() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	session.clock.set_speed(0)
	var frames := 0
	while session.clock.settling and frames < 100:
		session.frame_share.share_out()
		frames += 1
	assert_eq(_ended.size(), 1)
	assert_eq(session.clock.day_progress, 0.0)


func test_a_new_reign_drops_the_day_under_way() -> void:
	_step(session.kernel.data.bal("time_day_seconds"))
	assert_true(session.clock.settling)
	session.run(&"start_campaign", [45])
	assert_false(session.clock.settling)
	assert_eq(session.run(&"advance_day").ended, session.kernel.state.absolute_day() - 1, "the new reign's own day")
