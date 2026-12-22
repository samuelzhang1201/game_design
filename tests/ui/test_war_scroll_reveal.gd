extends GutTest
## The WAR ROOM comes down like a hanging scroll and rolls back up on close:
## an overlay that draws the share hung and frees itself.

func test_coming_down_goes_from_rolled_to_hanging_and_frees_itself() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var s := WarScrollReveal.play(host, Rect2(0, 0, 900, 600), null, true, 0.2, 16.0)
	assert_almost_eq(s.share(), 0.0, 0.0001, "starts rolled at the rod")
	assert_eq(s.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	# stepped by hand with a known delta, so a slow frame cannot finish it early
	s.set_process(false)
	s._process(0.05)
	assert_almost_eq(s.share(), 1.0 - pow(0.75, 3.0), 0.0001, "a quarter of the way, eased out")
	s._process(0.2)
	await wait_process_frames(1)
	assert_false(is_instance_valid(s), "freed when done")


func test_rolling_up_starts_hanging() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var s := WarScrollReveal.play(host, Rect2(0, 0, 900, 600), null, false, 0.2, 16.0)
	assert_almost_eq(s.share(), 1.0, 0.0001)


func test_no_capture_headless() -> void:
	assert_null(WarScrollReveal.capture(get_viewport(), Rect2(0, 0, 100, 100)))
