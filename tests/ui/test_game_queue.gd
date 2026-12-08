extends SessionTest
## The session, the UI's end of the kernel's queues (KERNEL_INTERFACE.md §3), with
## the game's own timing: a write sent now runs on the next pump, its reply
## comes back to the caller then, and handlers hear only after the step.

var _was: bool


func before_each() -> void:
	_was = session.pump_on_send
	session.pump_on_send = false
	session.run(&"start_campaign", [44])


func after_each() -> void:
	session.pump_on_send = _was


func test_a_send_runs_on_the_next_pump_and_replies_then() -> void:
	var got := []
	var treasury := float(session.kernel.state.metrics["treasury"])
	session.send(&"fixture", [func(s: GameState) -> void: s.metrics["treasury"] = treasury + 7.0],
		func(r: Variant) -> void: got.append(r))
	assert_eq(float(session.kernel.state.metrics["treasury"]), treasury, "not yet: nothing runs on send")
	assert_eq(got, [])
	session.pump()
	assert_eq(float(session.kernel.state.metrics["treasury"]), treasury + 7.0)
	assert_eq(got.size(), 1, "the reply came back once")


func test_ask_waits_a_frame_for_its_reply() -> void:
	var moved: bool = await session.ask(&"move_to", ["nowhere"])
	assert_false(moved, "the kernel's answer, a frame later")


func test_a_revision_handler_hears_once_per_pump() -> void:
	var tally := EventTally.new(session).watch(&"revision", false)
	session.send(&"fixture")
	session.send(&"fixture")
	session.pump()
	assert_eq(tally.count(&"revision"), 1, "two changes, one step, one redraw")


func test_a_freed_handler_is_dropped() -> void:
	var node := Node.new()
	session.on(&"revision", node.get_child_count)
	var before := session.handler_count(&"revision")
	node.free()
	assert_eq(session.handler_count(&"revision"), before - 1, "its object is gone")
	session.fixture()   # and delivering skips it
