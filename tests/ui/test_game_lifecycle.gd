extends GutTest
## Game.__begin_reign (docs/architecture/ARCHITECTURE_CHANGES.md, step 12): a new
## campaign, a loaded one and a restart all start from the same clean kernel,
## whatever the reign before them left behind.

const PATH := "user://test_game_lifecycle.json"


func before_each() -> void:
	Game.restart()


func after_each() -> void:
	Game.restart()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## A reign left running, held, mid-day, with a report and a news date.
func _dirty_the_kernel() -> void:
	assert_eq(Game.start_campaign(7), Game.Result.OK)
	Game.next_tick()
	Game.set_clock_speed(1)
	Game.set_day_progress(0.6)
	Game.hold_clock("war_room")
	Game.news_dated_to(999)
	assert_eq(Game.news_day(), 999)
	assert_not_null(Game.current_report)


func _assert_clean(what: String) -> void:
	assert_eq(Game.clock_speed, 0, "%s: the clock is stopped" % what)
	assert_false(Game.clock_held, "%s: nobody holds it" % what)
	assert_eq(Game.day_progress, 0.0, "%s: the day starts at its dawn" % what)
	assert_null(Game.current_report, "%s: no report from the reign before" % what)
	if Game.state != null:
		assert_eq(Game.news_day(), Game.state.absolute_day(), "%s: news is dated by the running day" % what)


func test_a_new_campaign_starts_clean_after_another() -> void:
	_dirty_the_kernel()
	assert_eq(Game.start_campaign(8), Game.Result.OK)
	_assert_clean("start_campaign")


func test_a_loaded_campaign_starts_clean() -> void:
	_dirty_the_kernel()
	assert_true(Game.save_campaign(PATH))
	Game.set_clock_speed(0)
	Game.set_clock_speed(1)
	Game.set_day_progress(0.4)
	assert_eq(Game.load_campaign(PATH), Game.Result.OK)
	_assert_clean("load_campaign")


func test_a_restart_leaves_no_reign_and_a_clean_kernel() -> void:
	_dirty_the_kernel()
	Game.restart()
	assert_null(Game.state)
	assert_null(Game.engine)
	_assert_clean("restart")
